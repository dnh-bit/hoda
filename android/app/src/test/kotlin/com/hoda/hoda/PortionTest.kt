package com.hoda.hoda

import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.View
import android.widget.FrameLayout
import android.widget.TextView
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [33], qualifiers = "fa-rIR-xhdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class PortionTest {
    @Test fun boundaries() {
        assertEquals("این جمله است.\u00a0…", Portion.excerpt("این جمله است. شروع بند بعدی") { it.length <= 22 })
        assertEquals("یک دو\u00a0…", Portion.excerpt("یک دو ناق…") { true })
        assertEquals("متن آیه", Portion.excerpt("واژه") { false })
    }

    @Test fun renderAndTap() = exercise(false)

    @Test fun largerArabic() {
        RuntimeEnvironment.setFontScale(1.3f)
        try { exercise(true) } finally { RuntimeEnvironment.setFontScale(1f) }
    }

    @Test @Config(sdk = [25])
    @GraphicsMode(GraphicsMode.Mode.LEGACY)
    fun legacyTextAndTap() {
        val context = RuntimeEnvironment.getApplication()
        val root = Portion.render(context, 340, 210, "verses:12", "۲۲ آذر ۱۴۰۵",
            "شب قدر، بهتر از هزار ماه است").apply(context, FrameLayout(context))
        assertTrue(root.findViewById<TextView>(R.id.portion_body).text.isNotEmpty())
        assertTrue(root.performClick())
        assertEquals("verses:12", shadowOf(context).nextStartedActivity.getStringExtra("verse"))
    }

    private fun exercise(arabic: Boolean) {
        val context = RuntimeEnvironment.getApplication()
        val density = context.resources.displayMetrics.density
        val full = "و انسان را درباره پدر و مادرش به نیکی سفارش کردیم. مادرش او را با تحمل رنج و زحمت باردار شد و با رنج و زحمت او را زایید. و دوران بارداری و باز گرفتنش از شیر سی ماه است، تا زمانی که به رشد و نیرومندی خود و به چهل سالگی برسد، گوید: پروردگارا! به من الهام کن تا نعمتت را که بر من و پدر و مادرم عطا کرده ای سپاس گزارم، و کار شایسته ای که آن را می پسندی انجام دهم و ذریه و نسل مرا برای من صالح و شایسته گردان که من به سوی تو بازگشتم و به یقین از تسلیم شدگان [به فرمان ها و احکام] توام"
        for ((width, height, uid) in listOf(Triple(230,120,"verses:124"),
                Triple(340,210,"verses:124"), Triple(210,110,null), Triple(288,150,"verses:12"))) {
            val text = if (arabic && uid == "verses:124")
                "وَوَصَّيْنَا الْإِنْسَانَ بِوَالِدَيْهِ إِحْسَانًا حَمَلَتْهُ أُمُّهُ كُرْهًا وَوَضَعَتْهُ كُرْهًا وَحَمْلُهُ وَفِصَالُهُ ثَلَاثُونَ شَهْرًا ".repeat(3).trim()
            else if (uid == "verses:12") "شب قدر، بهتر از هزار ماه است" else full
            val views = Portion.render(context, width, height, uid, "۲۲ آذر ۱۴۰۵", text)
            val root = views.apply(context, FrameLayout(context))
            fun spec(dp: Int) = View.MeasureSpec.makeMeasureSpec((dp*density).toInt(), View.MeasureSpec.EXACTLY)
            root.measure(spec(width), spec(height))
            root.layout(0,0,root.measuredWidth,root.measuredHeight)
            val mark = root.findViewById<android.widget.ImageView>(R.id.portion_mark)
            assertEquals((36 * density).toInt(), mark.width - mark.paddingLeft - mark.paddingRight)
            assertEquals((36 * density).toInt(), mark.height - mark.paddingTop - mark.paddingBottom)
            assertEquals((42 * density).toInt(), (mark.parent as View).height)
            assertFalse(mark.clipToOutline)
            assertNotNull(mark.drawable)
            val bitmap = Bitmap.createBitmap(root.width,root.height,Bitmap.Config.ARGB_8888)
            root.draw(Canvas(bitmap))
            // RemoteViews.apply returns a detached tree. The bitmap uses root coordinates.
            val bounds = android.graphics.Rect()
            mark.getDrawingRect(bounds)
            (root as android.view.ViewGroup).offsetDescendantRectToMyCoords(mark, bounds)
            assertEquals(root.width - (16 * density).toInt(), bounds.right - mark.paddingRight)
            assertEquals((11 * density).toInt(), bounds.top + mark.paddingTop)
            assertNull(mark.background)
            val pixels = (mark.drawable as android.graphics.drawable.BitmapDrawable).bitmap
            val original = android.graphics.BitmapFactory.decodeResource(context.resources, R.mipmap.ic_launcher)
            assertEquals(original.width, pixels.width)
            val cut = (pixels.width + 5) / 10
            for (x in 0 until pixels.width) {
                for (y in 0 until pixels.height) {
                    val d = minOf(x, pixels.width - 1 - x) + minOf(y, pixels.height - 1 - y)
                    val actual = pixels.getPixel(x, y)
                    if (d < cut - 1) assertEquals(0, android.graphics.Color.alpha(actual))
                    if (d >= cut) assertEquals(original.getPixel(x, y), actual)
                }
            }
            for (y in listOf(bounds.top, bounds.bottom - 1)) {
                val cream = bitmap.getPixel(bounds.right + 2, y)
                assertNotEquals(android.graphics.Color.WHITE, cream)
                for (x in listOf(bounds.left, bounds.right - 1)) {
                    assertEquals(cream, bitmap.getPixel(x, y))
                }
            }
            System.getenv("HODA_WIDGET_DIR")?.let { folder ->
                File(folder,if (arabic) "portion-scaled-$width.png" else "portion-$width.png").outputStream().use {
                    bitmap.compress(Bitmap.CompressFormat.PNG,100,it)
                }
            }
            assertEquals(View.VISIBLE,root.findViewById<View>(R.id.ink_body).visibility)
            assertEquals(View.VISIBLE,root.findViewById<View>(R.id.ink_head).visibility)
            val body = root.findViewById<TextView>(R.id.portion_body)
            for ((id, font) in listOf(R.id.portion_title to R.font.vazirmatn_bold,
                    R.id.portion_date to R.font.vazirmatn_regular,
                    R.id.portion_body to R.font.vazirmatn_regular)) {
                val view = root.findViewById<TextView>(id)
                assertTrue("height $width / $id", view.layout.height <= view.height)
                val sample = "هُدا، یک لقمهٔ امروز ۱۲۳۴۵۶۷۸۹۰"
                val expected = android.text.TextPaint(view.paint).apply {
                    typeface = context.resources.getFont(font)
                }
                assertEquals("font $width / $id", expected.measureText(sample),
                    view.paint.measureText(sample), 0.1f)
            }
            if (uid == null) assertEquals("هُدا را باز کنید",body.text.toString())
            else {
                assertTrue(text.startsWith(body.text.toString().removeSuffix("\u00a0…")))
                assertTrue(root.findViewById<TextView>(R.id.portion_date).text.contains("۱۴۰۵"))
            }
            if (uid == "verses:12") assertEquals(text,body.text.toString())
            assertTrue(root.performClick())
            val intent = shadowOf(context).nextStartedActivity
            assertEquals(Portion.OPEN,intent.action)
            assertEquals(uid,intent.getStringExtra("verse"))
        }
    }

    private fun clock(hour: Int, minute: Int = 0, zone: String = "Asia/Tehran") =
        java.util.GregorianCalendar(java.util.TimeZone.getTimeZone(zone), java.util.Locale.US).apply {
            clear()
            set(2026, 11, 13, hour, minute)
        }

    @Test fun civilBoundariesAndZoneChange() {
        for (hour in 0..23) {
            val instant = clock(hour,59)
            assertEquals(hour / 6, Rotation.slot(instant))
            val expected = clock((hour / 6 + 1) * 6)
            assertEquals(expected.timeInMillis, Rotation.next(instant))
            assertEquals((hour / 6 + 1) % 4, Rotation.slot(expected))
        }
        val local = clock(1)
        val utc = clock(0,0,"UTC").apply { timeInMillis = local.timeInMillis }
        assertEquals(3, Rotation.slot(utc))
        assertEquals(0, Rotation.slot(local))
        assertTrue(Rotation.label(local).contains("۱۴۰۵"))
        assertEquals(Rotation.index(local) + 1, Rotation.index(clock(24)))
    }

    @Test fun oldWidgetBeforeFirstLaunchAndAfterUpgrade() {
        val context = RuntimeEnvironment.getApplication()
        val file = context.getDatabasePath("hoda.db")
        file.parentFile!!.mkdirs()
        val now = clock(19)
        val stamp = Rotation.index(now)
        val prefs = context.getSharedPreferences("portion", 0)
        fun select(id: Int) {
            prefs.edit().putString("martyrs", "17|$id").commit()
            android.database.sqlite.SQLiteDatabase.openDatabase(file.path, null, 0).use {
                it.execSQL("INSERT OR REPLACE INTO shuffle_state VALUES('martyrs','0|$stamp',17)")
            }
        }
        try {
            val old = System.getenv("HODA_STABLE_DB")
            if (old != null) {
                File(old).copyTo(file, overwrite = true)
            } else {
                context.openOrCreateDatabase("hoda.db", 0, null).use {
                    it.execSQL("CREATE TABLE shuffle_state(table_name TEXT PRIMARY KEY, shown_ids TEXT, last_index INTEGER)")
                    it.execSQL("CREATE TABLE martyrs(id INTEGER PRIMARY KEY, excerpt TEXT)")
                    it.execSQL("INSERT INTO martyrs VALUES (246,'خلاصهٔ بخشی'),(92,'قدیمی')")
                }
            }
            for (id in listOf(246, 92)) {
                select(id)
                val item = requireNotNull(Rotation.read(context, now))
                assertEquals("martyrs:$id", item.uid)
                assertEquals("برای مشاهدهٔ وصیت، هُدا را باز کنید", item.text)
                val v = Portion.render(context, 340, 210, item.uid, Rotation.label(now), item.text)
                    .apply(context, FrameLayout(context))
                assertTrue(v.performClick())
                assertEquals(item.uid, shadowOf(context).nextStartedActivity.getStringExtra("verse"))
            }
            context.deleteDatabase("hoda.db")
            File("../../assets/hoda.db").copyTo(file, overwrite = true)
            select(92)
            assertNull(Rotation.read(context, now))
            select(246)
            assertEquals(Rotation.Item("martyrs:246","گزیده به نقل از نوید شاهد — از شما میخواهم که مسجد را ترک نکنید."),
                Rotation.read(context, now))
            select(42)
            assertNull(Rotation.read(context, now))
            select(523)
            val replacement = requireNotNull(Rotation.read(context, now))
            assertEquals("martyrs:523", replacement.uid)
            assertTrue(replacement.text.contains("حضور در مسجد"))
            val view = Portion.render(context, 340, 210, replacement.uid,
                Rotation.label(now), replacement.text).apply(context, FrameLayout(context))
            assertTrue(view.performClick())
            assertEquals("martyrs:523", shadowOf(context).nextStartedActivity.getStringExtra("verse"))
        } finally {
            context.deleteDatabase("hoda.db")
            prefs.edit().clear().commit()
        }
    }

    @Test fun realDatabaseRotationAfterExitAndShuffle() {
        val c = RuntimeEnvironment.getApplication()
        val file = c.getDatabasePath("hoda.db")
        file.parentFile!!.mkdirs()
        assertNull(Rotation.read(c,clock(0)))
        File("../../assets/hoda.db").copyTo(file, overwrite = true)
        val prefs = c.getSharedPreferences("portion", 0)
        val stamp = Rotation.index(clock(0))
        val ids = listOf("12,124", "167,186", "77,186", "297,358")
        fun setCursor(index: Int) {
            android.database.sqlite.SQLiteDatabase.openDatabase(file.path,null,0).use { db ->
                for ((i, table) in Rotation.tables.withIndex()) {
                    db.execSQL("INSERT OR REPLACE INTO shuffle_state VALUES(?,?,?)",
                        arrayOf<Any>(table, "$index|$stamp", 17))
                    prefs.edit().putString(table,"17|" + ids[i]).commit()
                }
            }
        }
        setCursor(0)
        for (i in 0..3) {
            val item = Rotation.read(c,clock(i*6))!!
            assertEquals(Rotation.tables[i] + ":" + ids[i].substringBefore(','),item.uid)
            assertEquals(item,Rotation.read(c,clock(i*6+5,59)))
            assertEquals(Rotation.tables[i] + ":" + ids[i].substringAfter(','),
                Rotation.read(c,clock(i*6+24))!!.uid)
            val views = Portion.render(c,340,210,item.uid,"۲۲ آذر ۱۴۰۵",item.text)
            val v = views.apply(c, FrameLayout(c))
            assertTrue(v.contentDescription.toString().contains(Rotation.names[i]))
            assertTrue(v.performClick())
            assertEquals(item.uid,shadowOf(c).nextStartedActivity.getStringExtra("verse"))
            val w = (340*c.resources.displayMetrics.density).toInt()
            val h = (210*c.resources.displayMetrics.density).toInt()
            v.measure(View.MeasureSpec.makeMeasureSpec(w,View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(h,View.MeasureSpec.EXACTLY))
            v.layout(0,0,w,h)
            val bitmap = Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888)
            v.draw(Canvas(bitmap))
            System.getenv("HODA_WIDGET_DIR")?.let { dir ->
                File(dir,"portion-slot-$i.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG,100,it) }
            }
        }
        setCursor(1)
        assertEquals("hadiths:186", Rotation.read(c,clock(6))!!.uid)
        assertEquals("hadiths:167", Rotation.read(c,clock(30))!!.uid)
        prefs.edit().putString("hadiths","23|167,186").commit()
        assertNull(Rotation.read(c,clock(6)))
    }

    @Test fun scheduleOnlyForInstalledWidget() {
        val c = RuntimeEnvironment.getApplication()
        val alarms = shadowOf(c.getSystemService(android.content.Context.ALARM_SERVICE) as android.app.AlarmManager)
        val manager = android.appwidget.AppWidgetManager.getInstance(c)
        Portion.refresh(c,clock(5))
        assertTrue(alarms.scheduledAlarms.none { shadowOf(it.operation).savedIntent.action == Portion.TICK })
        val id = shadowOf(manager).createWidget(Portion::class.java,R.layout.portion)
        Portion.worker.submit { Portion.refresh(c,clock(5)) }.get()
        assertTrue(android.appwidget.AppWidgetManager.getInstance(c)
            .getAppWidgetIds(android.content.ComponentName(c,Portion::class.java)).contains(id))
        assertTrue(alarms.scheduledAlarms.any { it.triggerAtTime == clock(6).timeInMillis })
        assertNotNull(shadowOf(manager).getViewFor(id))
        Portion().onDisabled(c)
        assertTrue(alarms.scheduledAlarms.none { shadowOf(it.operation).savedIntent.action == Portion.TICK })
    }

    @Test fun textFallbackAndParcel() {
        val c = RuntimeEnvironment.getApplication()
        val input = android.text.SpannableString("فقط متن")
        input.setSpan(android.text.style.TypefaceSpan(c.resources.getFont(R.font.vazirmatn_regular)),
            0,input.length,android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        val parcel = android.os.Parcel.obtain()
        try {
            android.text.TextUtils.writeToParcel(input,parcel,0)
            parcel.setDataPosition(0)
            assertEquals(input.toString(),android.text.TextUtils.CHAR_SEQUENCE_CREATOR.createFromParcel(parcel).toString())
        } finally { parcel.recycle() }
        val v = Portion.render(c,230,120,"hadiths:167","۲۲ آذر ۱۴۰۵",input.toString(),false)
            .apply(c,FrameLayout(c))
        assertEquals(View.VISIBLE,v.findViewById<View>(R.id.portion_body).visibility)
        assertEquals(View.GONE,v.findViewById<View>(R.id.ink_body).visibility)
        assertTrue(v.contentDescription.toString().contains(input.toString()))
    }

    @Test @Config(qualifiers = "fa-rIR-xxxhdpi")
    fun denseDisplay() {
        val c = RuntimeEnvironment.getApplication()
        val v = Portion.render(c,340,210,"hadiths:167","۲۲ آذر ۱۴۰۵",
            "سخن نیکو ".repeat(50)).apply(c,FrameLayout(c))
        val bytes = listOf(R.id.ink_body,R.id.ink_head).sumOf {
            val image = v.findViewById<android.widget.ImageView>(it)
            assertEquals(View.VISIBLE,image.visibility)
            (image.drawable as android.graphics.drawable.BitmapDrawable).bitmap.byteCount
        }
        assertTrue(bytes < 600000)
    }
}
