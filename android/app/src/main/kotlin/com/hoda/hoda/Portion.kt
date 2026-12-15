package com.hoda.hoda

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Typeface
import android.view.View
import android.os.Bundle
import android.text.Layout
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import android.util.TypedValue
import android.widget.RemoteViews
import android.app.AlarmManager
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.concurrent.Executors
import java.util.Locale

class Portion : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            AppWidgetManager.ACTION_APPWIDGET_UPDATE, AppWidgetManager.ACTION_APPWIDGET_ENABLED,
            AppWidgetManager.ACTION_APPWIDGET_OPTIONS_CHANGED, Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED, Intent.ACTION_LOCALE_CHANGED, TICK -> {
                val pending = goAsync()
                worker.execute {
                    try { refresh(context.applicationContext) } finally { pending?.finish() }
                }
            }
            else -> super.onReceive(context, intent)
        }
    }

    override fun onDisabled(context: Context) {
        schedule(context, null)
    }

    companion object {
        // Preserve the installed widget action and extra through upgrades.
        const val OPEN = "com.hoda.hoda.OPEN_VERSE"
        internal const val TICK = "com.hoda.hoda.NEXT_PORTION"
        internal val worker = Executors.newSingleThreadExecutor()

        fun publish(context: Context, data: Map<*, *>) {
            worker.execute {
                val prefs = context.getSharedPreferences("portion", 0)
                if (Rotation.tables.any { prefs.getString(it, null) != data[it] }) {
                    val edit = prefs.edit().clear()
                    for (table in Rotation.tables) edit.putString(table, data[table] as? String)
                    edit.apply()
                }
                refresh(context)
            }
        }

        internal fun schedule(context: Context, now: Calendar?) {
            val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val tick = PendingIntent.getBroadcast(context, 0,
                Intent(context, Portion::class.java).setAction(TICK), PendingIntent.FLAG_IMMUTABLE)
            if (now == null) alarms.cancel(tick)
            else alarms.set(AlarmManager.RTC, Rotation.next(now), tick)
        }

        internal fun refresh(context: Context, now: Calendar = GregorianCalendar(Locale.US)) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, Portion::class.java))
            schedule(context, if (ids.isEmpty()) null else now)
            if (ids.isEmpty()) return
            val item = Rotation.read(context, now)
            val date = Rotation.label(now)
            for (id in ids) {
                val options = manager.getAppWidgetOptions(id)
                val landscape = context.resources.configuration.orientation ==
                    android.content.res.Configuration.ORIENTATION_LANDSCAPE
                val width = options.getInt(if (landscape) AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH
                    else AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 210).coerceIn(180, 640)
                val height = options.getInt(if (landscape) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT
                    else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,
                    options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 110)).coerceIn(100, 480)
                try {
                    manager.updateAppWidget(id, render(context,width,height,item?.uid,date,item?.text.orEmpty()))
                } catch (_: RuntimeException) {
                    // Launcher bitmap budget or font error: switch to genuine text views.
                    runCatching { manager.updateAppWidget(id,
                        render(context,width,height,item?.uid,date,item?.text.orEmpty(),false)) }
                }
            }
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
                            date: String, text: String, ink: Boolean = true): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.portion)
            views.setImageViewBitmap(R.id.portion_mark, widgetMark(context))
            val metrics = context.resources.displayMetrics
            val dp = metrics.density
            val roomy = height >= 166 && width >= 260
            val size = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP,
                if (roomy) 18f else 15f, metrics).coerceAtMost(dp * (if (roomy) 27f else 21f))
            val kind = Rotation.tables.indexOf(uid?.substringBefore(':') ?: "")
            val category = Rotation.names.getOrNull(kind) ?: "لقمه"
            val label = if (uid == null) "چهار لقمهٔ روز" else "$category  ·  $date"
            val title = "یک لقمهٔ امروز"
            val native = ink && android.os.Build.VERSION.SDK_INT >= 26
            fun face(bold: Boolean): Typeface {
                if (android.os.Build.VERSION.SDK_INT < 26 || !ink) {
                    return if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
                }
                val font = context.resources.getFont(if (bold) R.font.vazirmatn_bold else R.font.vazirmatn_regular)
                return if (android.os.Build.VERSION.SDK_INT >= 28)
                    Typeface.create(font, if (bold) 600 else 500, false) else font
            }
            val regular = face(false)
            fun pen(px: Float, rgb: Int, font: Typeface = regular) =
                TextPaint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                    textSize = px
                    color = rgb
                    typeface = font
                }
            val paint = pen(size, 0xff123935.toInt())
            val available = ((width - 36) * dp).toInt().coerceAtLeast(1)
            fun lines(value: String, brush: TextPaint, pixels: Int) =
                StaticLayout.Builder.obtain(value, 0, value.length, brush, pixels)
                    .setTextDirection(TextDirectionHeuristics.RTL)
                    .setIncludePad(false).setBreakStrategy(Layout.BREAK_STRATEGY_SIMPLE)
                    .setHyphenationFrequency(Layout.HYPHENATION_FREQUENCY_NONE).build()
            val maxHeight = (height - 67) * dp
            fun fits(value: String) = lines(value, paint, available).height <= maxHeight
            val body = if (uid == null) "هُدا را باز کنید" else
                excerpt(text, "متن $category", ::fits)
            views.setTextViewText(R.id.portion_date, label)
            views.setTextViewTextSize(R.id.portion_body, TypedValue.COMPLEX_UNIT_PX, size)
            views.setTextViewText(R.id.portion_body, body)
            views.setContentDescription(R.id.portion, "$title، $label، $body")
            // A launcher can inflate XML in a restricted context. A TypefaceSpan
            // also cannot transport an app font to another process. Render just
            // the glyphs, leaving the panel, logo and click target as native views.
            var painted = false
            if (native) {
                val heading = pen(14f * dp, 0xff073d39.toInt(), face(true))
                val meta = pen(12f * dp, 0xff74551c.toInt())
                val headWidth = kotlin.math.ceil(maxOf(heading.measureText(title),
                    meta.measureText(label)) + 3 * dp).toInt()
                val line1 = lines(title, heading, headWidth)
                val line2 = lines(label, meta, headWidth)
                val headHeight = line1.height + line2.height
                val paragraph = lines(body, paint, available)
                val pixels = headWidth.toLong() * headHeight + available.toLong() * paragraph.height
                // Cap IPC cost even at xxxhdpi. Preserve the intrinsic dp dimensions.
                val scale = minOf(1f, kotlin.math.sqrt(145000.0 / pixels).toFloat())
                if (scale >= 0.4f && headWidth <= (width - 92) * dp &&
                    headHeight <= 42 * dp && paragraph.height <= maxHeight) {
                    fun sheet(w: Int, h: Int) = Bitmap.createBitmap(metrics,
                        kotlin.math.ceil(w * scale).toInt(), kotlin.math.ceil(h * scale).toInt(),
                        Bitmap.Config.ARGB_8888).apply { density = (metrics.densityDpi * scale).toInt() }
                    val head = sheet(headWidth, headHeight)
                    val content = sheet(available, paragraph.height)
                    val canvas = Canvas(head).apply { scale(scale, scale) }
                    line1.draw(canvas)
                    canvas.translate(0f, line1.height.toFloat())
                    line2.draw(canvas)
                    paragraph.draw(Canvas(content).apply { scale(scale, scale) })
                    views.setImageViewBitmap(R.id.ink_head, head)
                    views.setImageViewBitmap(R.id.ink_body, content)
                    val gap = (height - 63) * dp - paragraph.height
                    views.setViewPadding(R.id.ink_body, 0, (gap * 0.32f).toInt(), 0, 0)
                    painted = true
                }
            }
            for (id in listOf(R.id.ink_head, R.id.ink_body))
                views.setViewVisibility(id, if (painted) View.VISIBLE else View.GONE)
            for (id in listOf(R.id.text_head, R.id.portion_body))
                views.setViewVisibility(id, if (painted) View.INVISIBLE else View.VISIBLE)
            val open = Intent(context, MainActivity::class.java).setAction(OPEN)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra("verse", uid)
            val tap = PendingIntent.getActivity(context, uid?.hashCode() ?: 0, open,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            views.setOnClickPendingIntent(R.id.portion, tap)
            return views
        }

        internal fun excerpt(text: String, fallback: String = "متن آیه", fits: (String) -> Boolean): String {
            // Older caches may already end in a sliced word.
            val clean = if (text.endsWith("…")) text.substringBeforeLast(' ', "") else text
            if (clean == text && fits(text)) return text
            var sentence = ""
            var words = ""
            for (match in Regex("""\S+""").findAll(clean)) {
                val prefix = clean.substring(0, match.range.last + 1)
                val candidate = "$prefix\u00a0…"
                if (!fits(candidate)) break
                if (prefix.last() in ".؟!") sentence = candidate
                words = candidate
            }
            return sentence.ifEmpty { words.ifEmpty { fallback } }
        }
    }
}
