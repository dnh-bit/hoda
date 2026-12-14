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
        assertEquals("این جمله است. …", Portion.excerpt("این جمله است. شروع بند بعدی") { it.length <= 22 })
        assertEquals("یک دو …", Portion.excerpt("یک دو ناق…") { true })
        assertEquals("متن آیه", Portion.excerpt("واژه") { false })
    }

    @Test fun renderAndTap() {
        val context = RuntimeEnvironment.getApplication()
        val density = context.resources.displayMetrics.density
        val full = "و انسان را درباره پدر و مادرش به نیکی سفارش کردیم. مادرش او را با تحمل رنج و زحمت باردار شد و با رنج و زحمت او را زایید. و دوران بارداری و باز گرفتنش از شیر سی ماه است، تا زمانی که به رشد و نیرومندی خود و به چهل سالگی برسد، گوید: پروردگارا! به من الهام کن تا نعمتت را که بر من و پدر و مادرم عطا کرده ای سپاس گزارم، و کار شایسته ای که آن را می پسندی انجام دهم و ذریه و نسل مرا برای من صالح و شایسته گردان که من به سوی تو بازگشتم و به یقین از تسلیم شدگان [به فرمان ها و احکام] توام"
        for ((width, height, uid) in listOf(Triple(230,120,"verses:124"),
                Triple(340,210,"verses:124"), Triple(210,110,null), Triple(288,150,"verses:12"))) {
            val text = if (uid == "verses:12") "شب قدر، بهتر از هزار ماه است" else full
            val views = Portion.render(context, width, height, uid, "۲۲ آذر ۱۴۰۵", text)
            val root = views.apply(context, FrameLayout(context))
            fun spec(dp: Int) = View.MeasureSpec.makeMeasureSpec((dp*density).toInt(), View.MeasureSpec.EXACTLY)
            root.measure(spec(width), spec(height))
            root.layout(0,0,root.measuredWidth,root.measuredHeight)
            val bitmap = Bitmap.createBitmap(root.width,root.height,Bitmap.Config.ARGB_8888)
            root.draw(Canvas(bitmap))
            System.getenv("HODA_WIDGET_DIR")?.let { folder ->
                File(folder,"portion-$width.png").outputStream().use {
                    bitmap.compress(Bitmap.CompressFormat.PNG,100,it)
                }
            }
            val body = root.findViewById<TextView>(R.id.portion_body)
            assertTrue(body.layout.height <= body.height)
            if (uid == null) assertEquals("هُدا را باز کنید",body.text.toString())
            else {
                assertTrue(text.startsWith(body.text.toString().removeSuffix(" …")))
                assertTrue(root.findViewById<TextView>(R.id.portion_date).text.contains("۱۴۰۵"))
            }
            if (uid == "verses:12") assertEquals(text,body.text.toString())
            assertTrue(root.performClick())
            val intent = shadowOf(context).nextStartedActivity
            assertEquals(Portion.OPEN,intent.action)
            assertEquals(uid,intent.getStringExtra("verse"))
        }
    }
}
