// @ai-generated
package com.bayaan.nativeapp.ui.study

import android.app.Application
import android.graphics.Paint
import android.graphics.Typeface
import com.bayaan.nativeapp.core.StagedRustTestHarness
import java.io.File
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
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
    fun withoutTheFontsThereIsNoFallback() {
        assertNull(indoPakTypeface(tempFolder.newFolder()))
    }
}
