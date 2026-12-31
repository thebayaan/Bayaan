// @ai-generated
package com.bayaan.nativeapp.ui.study

import android.app.Application
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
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
import org.junit.Assert.assertTrue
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
    fun theSmallWawTheIndoPakFontLacksComesFromTheMadaniFont() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val fonts = File(session.assetsDir, "fonts")
            val both = indoPakTypeface(ApplicationProvider.getApplicationContext<Context>(), fonts)
            assertNotNull(both)
            val indoPak = Typeface.createFromFile(File(fonts, "DigitalKhattIndoPak.otf"))
            val madani = Typeface.createFromFile(File(fonts, "DigitalKhattFont.otf"))
            // The small waw has a width of its own.
            assertEquals(width(madani, "\u06E5"), width(both!!, "\u06E5"), 0.01f)
            assertEquals(width(indoPak, "\u0628\u0650\u0633\u0652\u0645"), width(both, "\u0628\u0650\u0633\u0652\u0645"), 0.01f)
        }
    }

    private fun drawn(typeface: Typeface, text: String): Bitmap {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.typeface = typeface
            textSize = 100f
        }
        return Bitmap.createBitmap(1200, 600, Bitmap.Config.ARGB_8888).also {
            Canvas(it).drawTextRun(text, 0, text.length, 0, text.length, 1100f, 400f, true, paint)
        }
    }

    /** The first row of [bitmap] with ink. */
    private fun top(bitmap: Bitmap): Int = (0 until bitmap.height).first { y ->
        (0 until bitmap.width).any { x -> bitmap.getPixel(x, y) != 0 }
    }

    /**
     * A mark has no height of its own in the Madani font: taken from there it was drawn on the baseline, inside its
     * letter, along with the vowel under it.
     */
    @Test
    fun theOtherMarksAreNotDrawnInsideTheirLetters() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val fonts = File(session.assetsDir, "fonts")
            val both = indoPakTypeface(context, fonts)!!
            val indoPak = Typeface.createFromFile(File(fonts, "DigitalKhattIndoPak.otf"))
            // 17:105, 2:258, 12:11, 2:61, 11:41, 52:37 and 17:7.
            val words = listOf(
                "\u0646\u064E\u0632\u064E\u0644\u064E\u06D7",
                "\u0627\u0654\u064E\u0646\u064E\u0627\u06E0",
                "\u062A\u064E\u0627\u0654\u0652\u0645\u064E\u06EC\u0646\u0651\u064E\u0627",
                "\u0646\u0651\u064E\u0628\u0650\u064A\u0651\u0650\u0640\u06E7\u0646\u064E",
                "\u0645\u064E\u062C\u0652\u0631\u065C\u0649\u0670\u0647\u064E\u0627",
                "\u0635\u06E3\u064E\u064A\u0652\u0637\u0650",
                "\u0633\u064F\u034F\u08F3\u0653\u0640\u0654\u064F",
            )
            for (word in words) {
                assertTrue(word, drawn(both, word).sameAs(drawn(indoPak, word)))
            }
            // The pause mark stands over the lam and its fatha.
            assertTrue(top(drawn(both, words[0])) < top(drawn(both, words[0].dropLast(1))))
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
        assertNull(indoPakTypeface(ApplicationProvider.getApplicationContext<Context>(), tempFolder.newFolder()))
    }
}
