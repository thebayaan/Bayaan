// @ai-generated
package com.bayaan.nativeapp.ui.study

import android.app.Application
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Paint
import android.graphics.Typeface
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.share.ShareCardTypefaces
import java.io.File
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class)
class IndoPakFontFallbackTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    /** Typeface cannot start on its own here when no test before this one has drawn anything. */
    @Before
    fun startNativeGraphics() {
        Bitmap.createBitmap(1, 1, Bitmap.Config.ARGB_8888)
        Paint().measureText("a")
    }

    private fun width(typeface: Typeface, text: String): Float = Paint().run {
        this.typeface = typeface
        textSize = 100f
        measureText(text)
    }

    @Test
    fun aMarkTheIndoPakFontLacksComesFromTheMadaniFont() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val fonts = File(session.assetsDir, "fonts")
            val both = indoPakTypeface(fonts)
            assertNotNull(both)
            val indoPak = Typeface.createFromFile(File(fonts, "DigitalKhattIndoPak.otf"))
            val madani = Typeface.createFromFile(File(fonts, "DigitalKhattFont.otf"))
            // The small waw has a width of its own.
            assertEquals(width(madani, "\u06E5"), width(both!!, "\u06E5"), 0.01f)
            assertEquals(width(indoPak, "\u0628\u0650\u0633\u0652\u0645"), width(both, "\u0628\u0650\u0633\u0652\u0645"), 0.01f)
        }
    }

    @Test
    fun aShareCardHasThoseMarksToo() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        ShareCardTypefaces.clearCache()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            val card = ShareCardTypefaces.load(
                context = context,
                script = MushafScript.INDO_PAK,
                engine = session.nativeEngine.engine,
            )
            assertEquals("DigitalKhattIndoPak.otf", card.resolvedArabicFontName)
            val madani = Typeface.createFromFile(File(session.assetsDir, "fonts/DigitalKhattFont.otf"))
            assertEquals(width(madani, "\u06E5"), width(card.arabicVerse, "\u06E5"), 0.01f)
            assertEquals(width(madani, "\u06E5"), width(card.basmallah, "\u06E5"), 0.01f)
        }
        ShareCardTypefaces.clearCache()
    }

    @Test
    fun withoutTheFontsThereIsNoFallback() {
        assertNull(indoPakTypeface(tempFolder.newFolder()))
    }
}
