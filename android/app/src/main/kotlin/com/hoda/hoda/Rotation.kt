package com.hoda.hoda

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone

/** The order is exactly the Dart deck. Only Flutter advances shuffle_state. */
internal object Rotation {
    val tables = listOf("verses", "hadiths", "nahj_wisdoms", "martyrs")
    val names = listOf("آیه", "حدیث", "حکمت", "وصیت")
    data class Item(val uid: String, val text: String)

    fun slot(now: Calendar) = now.get(Calendar.HOUR_OF_DAY) / 6

    fun next(now: Calendar): Long = (now.clone() as Calendar).apply {
        set(Calendar.MILLISECOND, 0)
        set(Calendar.SECOND, 0)
        set(Calendar.MINUTE, 0)
        set(Calendar.HOUR_OF_DAY, (slot(now) + 1) * 6)
    }.timeInMillis

    // Match DatabaseHelper._dayIndex: local anchor, elapsed civil days in UTC.
    fun index(now: Calendar): Long {
        fun date(zone: TimeZone, y: Int, m: Int, d: Int) =
            GregorianCalendar(zone, Locale.US).apply { clear(); set(y,m,d) }.timeInMillis / 86400000L
        val utc = TimeZone.getTimeZone("UTC")
        return date(now.timeZone,2024,0,1) - date(utc,2024,0,1) +
            date(utc,now.get(Calendar.YEAR),now.get(Calendar.MONTH),now.get(Calendar.DAY_OF_MONTH))
    }

    fun label(now: Calendar): String {
        if (android.os.Build.VERSION.SDK_INT >= 24) {
            return android.icu.text.SimpleDateFormat("d MMMM yyyy",
                Locale.forLanguageTag("fa-IR-u-ca-persian")).apply {
                timeZone = android.icu.util.TimeZone.getTimeZone(now.timeZone.id)
            }.format(now.time)
        }
        return java.text.SimpleDateFormat("yyyy/MM/dd", Locale("fa")).apply {
            timeZone = now.timeZone
        }.format(now.time)
    }

    fun read(context: Context, now: Calendar): Item? {
        val table = tables[slot(now)]
        val packed = context.getSharedPreferences("portion", 0).getString(table, null) ?: return null
        val path = context.getDatabasePath("hoda.db")
        if (!path.isFile) return null
        return try {
            SQLiteDatabase.openDatabase(path.path, null, SQLiteDatabase.OPEN_READONLY or
                SQLiteDatabase.NO_LOCALIZED_COLLATORS).use { db ->
                val state = db.rawQuery("SELECT last_index,shown_ids FROM shuffle_state WHERE table_name=?",
                    arrayOf(table)).use { c ->
                    if (!c.moveToFirst()) return null
                    c.getString(0) to c.getString(1)
                }
                if (state.first != packed.substringBefore('|')) return null
                val deck = packed.substringAfter('|').split(',')
                val epoch = state.second.substringBefore('|').toLongOrNull() ?: return null
                val stamp = state.second.substringAfter('|', "").toLongOrNull() ?: return null
                val offset = epoch + (index(now) - stamp).coerceAtLeast(0)
                val id = deck[(offset % deck.size).toInt()].toIntOrNull() ?: return null
                // A placed widget can run before Flutter has migrated the database.
                // Inspect one selected row without assuming the new columns exist.
                val column = if (table == "martyrs") "*" else "farsi"
                db.rawQuery("SELECT $column FROM $table WHERE id=?", arrayOf(id.toString())).use { c ->
                    if (!c.moveToFirst()) return null
                    val uid = "$table:$id"
                    val will = table == "martyrs"
                    val credit = if (will) c.getColumnIndex("attribution") else -1
                    if (will && c.getColumnIndex("publisher") < 0) {
                        // An older quote may be replaced or archived on first open.
                        // Preserve the tap UID, but never display an obsolete quote.
                        return Item(uid, "برای مشاهدهٔ وصیت، هُدا را باز کنید")
                    }
                    val field = if (will) c.getColumnIndexOrThrow("excerpt") else 0
                    val body = c.getString(field)?.trim()?.replace(Regex("\\s+"), " ").orEmpty()
                    val label = if (credit >= 0) c.getString(credit).orEmpty() else ""
                    val display = if (label.isBlank()) body else "$label — $body"
                    if (body.isBlank()) null else Item(uid, display)
                }
            }
        } catch (_: Exception) { null } // Unavailable during migration: never substitute yesterday.
    }
}
