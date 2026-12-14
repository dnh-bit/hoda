package com.hoda.hoda

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Bundle
import android.text.Layout
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import android.util.TypedValue
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class Portion : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        refresh(context)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager,
            appWidgetId: Int, newOptions: Bundle) {
        refresh(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action in listOf(Intent.ACTION_DATE_CHANGED, Intent.ACTION_TIME_CHANGED,
                Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_BOOT_COMPLETED)) refresh(context)
    }

    companion object {
        const val OPEN = "com.hoda.hoda.OPEN_VERSE"

        fun save(context: Context, rows: List<*>, replace: Boolean): Boolean {
            val edit = context.getSharedPreferences("portion", 0).edit()
            if (replace) edit.clear()
            for (raw in rows) {
                val row = raw as? Map<*, *> ?: continue
                val day = row["day"] as? String ?: continue
                for (key in listOf("uid", "label", "text")) {
                    edit.putString(day + key, row[key] as? String)
                }
            }
            edit.apply()
            return refresh(context)
        }

        fun refresh(context: Context): Boolean {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, Portion::class.java))
            if (ids.isEmpty()) return false
            val prefs = context.getSharedPreferences("portion", 0)
            val day = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
            val text = prefs.getString(day + "text", null).orEmpty().trim()
            val uid = prefs.getString(day + "uid", null)?.takeIf {
                it.matches(Regex("verses:[0-9]+")) && text.isNotBlank()
            }
            val date = prefs.getString(day + "label", null) ?: day
            for (id in ids) {
                val options = manager.getAppWidgetOptions(id)
                // Both minima are safe across launcher orientation changes.
                val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 210)
                val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 110)
                manager.updateAppWidget(id, render(context, width, height, uid, date, text))
            }
            return true
        }

        // One tiny ARGB bitmap per density. Cut the four corners in the
        // bitmap itself so even older RemoteViews hosts show the panel below.
        @Volatile private var cachedMark: Bitmap? = null

        private fun widgetMark(context: Context): Bitmap {
            val resources = context.resources
            cachedMark?.let { if (it.density == resources.displayMetrics.densityDpi) return it }
            val options = BitmapFactory.Options().apply {
                inMutable = true
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            val mark = requireNotNull(BitmapFactory.decodeResource(resources, R.mipmap.ic_launcher, options))
            mark.setHasAlpha(true)
            val cut = (minOf(mark.width, mark.height) + 5) / 10
            for (x in 0 until cut) {
                for (y in 0 until cut - x) {
                    // Half coverage where the diagonal bisects a pixel.
                    val mask = if (x + y == cut - 1) 0x7fffffff else 0x00ffffff
                    for (i in intArrayOf(x, mark.width - 1 - x)) {
                        for (j in intArrayOf(y, mark.height - 1 - y)) {
                            mark.setPixel(i, j, mark.getPixel(i, j) and mask)
                        }
                    }
                }
            }
            cachedMark = mark
            return mark
        }

        internal fun render(context: Context, width: Int, height: Int, uid: String?,
                            date: String, text: String): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.portion)
            views.setImageViewBitmap(R.id.portion_mark, widgetMark(context))
            val metrics = context.resources.displayMetrics
            val dp = metrics.density
            val roomy = height >= 166 && width >= 260
            val size = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP,
                if (roomy) 17f else 14f, metrics).coerceAtMost(dp * (if (roomy) 23f else 19f))
            val paint = TextPaint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                textSize = size
                if (android.os.Build.VERSION.SDK_INT >= 26) {
                    typeface = context.resources.getFont(R.font.vazirmatn_regular)
                }
            }
            val available = ((width - 36) * dp).toInt().coerceAtLeast(1)
            fun fits(value: String): Boolean {
                val layout = StaticLayout.Builder.obtain(value, 0, value.length, paint, available)
                    .setTextDirection(TextDirectionHeuristics.RTL)
                    .setIncludePad(false).setBreakStrategy(Layout.BREAK_STRATEGY_SIMPLE)
                    .setHyphenationFrequency(Layout.HYPHENATION_FREQUENCY_NONE).build()
                return layout.height <= (height - 67) * dp
            }
            val body = if (uid == null) "هُدا را باز کنید" else excerpt(text, ::fits)
            // Absolute date remains visible even if midnight updates are delayed.
            val label = if (uid == null) "آیهٔ قرآن" else "آیه  ·  $date"
            views.setTextViewText(R.id.portion_date, label)
            views.setTextViewTextSize(R.id.portion_body, TypedValue.COMPLEX_UNIT_PX, size)
            views.setTextViewText(R.id.portion_body, body)
            val open = Intent(context, MainActivity::class.java).setAction(OPEN)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra("verse", uid)
            val tap = PendingIntent.getActivity(context, uid?.hashCode() ?: 0, open,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            views.setOnClickPendingIntent(R.id.portion, tap)
            return views
        }

        internal fun excerpt(text: String, fits: (String) -> Boolean): String {
            // Older caches may already end in a sliced word.
            val clean = if (text.endsWith("…")) text.substringBeforeLast(' ', "") else text
            if (clean == text && fits(text)) return text
            var sentence = ""
            var words = ""
            for (match in Regex("""\S+""").findAll(clean)) {
                val prefix = clean.substring(0, match.range.last + 1)
                val candidate = "$prefix …"
                if (!fits(candidate)) break
                if (prefix.last() in ".؟!") sentence = candidate
                words = candidate
            }
            return sentence.ifEmpty { words.ifEmpty { "متن آیه" } }
        }
    }
}
