package com.hoda.hoda

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class Portion : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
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
            val uid = prefs.getString(day + "uid", null)
            // Always show an absolute date, even if the launcher misses midnight.
            val body = if (uid == null) "برای دریافت لقمه، هُدا را باز کنید"
                else prefs.getString(day + "label", day) + "\n" + prefs.getString(day + "text", "")
            val views = RemoteViews(context.packageName, R.layout.portion)
            views.setTextViewText(R.id.portion, body)
            val open = Intent(context, MainActivity::class.java).setAction(OPEN)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra("verse", uid)
            val tap = PendingIntent.getActivity(context, uid?.hashCode() ?: 0, open,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            views.setOnClickPendingIntent(R.id.portion, tap)
            manager.updateAppWidget(ids, views)
            return true
        }
    }
}
