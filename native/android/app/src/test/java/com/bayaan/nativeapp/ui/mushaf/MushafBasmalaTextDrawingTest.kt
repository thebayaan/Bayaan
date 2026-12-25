// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import android.app.Application
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import androidx.compose.ui.graphics.toArgb
import com.bayaan.core.models.MushafLineType
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** How Android 11 and older draw the basmala that opens a surah: as text, not from Rust's glyphs. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class)
class MushafBasmalaTextDrawingTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Test
    fun theNameOfAllahKeepsItsColour() = StagedRustTestHarness.openHydratedSession(
        tempRoot = tempFolder.newFolder(),
        seedSampleTranslationsAndTafseer = false,
    ).use { session ->
        // Page 50 opens Al Imran.
        val shaped = runBlocking {
            session.repository.shapeMushafPageForRenderer(
                renderer = MushafRenderer.DK_V2,
                rewayah = RewayahId.HAFS,
                pageNumber = 50,
                viewportWidth = 400f,
                viewportHeight = 700f,
                darkMode = false,
                tajweedEnabled = true,
            )!!.page
        }
        val basmala = shaped.lines.single { it.lineType == MushafLineType.BASMALLAH }
        val spans = runBlocking {
            session.repository.getPageAllahNameSpansColored(
                script = MushafScript.MADANI_1421,
                rewayah = RewayahId.HAFS,
                pageNumber = 50,
                colorKey = "red",
                darkMode = false,
            )
        }
        val name = MushafVisualTokens.parseHexColor(spans.single { it.lineNumber == basmala.lineNumber }.colorHex)!!.toArgb()
        val font = File(session.assetsDir, "fonts").walkTopDown()
            .first { it.name == "DigitalKhattFont.otf" }
        val typeface = Typeface.createFromFile(font)
        val page = prepareDkPage(
            shapedPage = shaped,
            widthPx = 1200f,
            heightPx = 2100f,
            padHPx = 0f,
            padTopPx = 0f,
            padBottomPx = 0f,
            density = 3f,
            fontHandle = DkNativeFontHandle(typeface, platformFont = null, sourceKey = "test"),
            hasMarkFont = false,
            defaultTextArgb = TEXT,
            tajweedAllowed = true,
            showRewayahDiffs = false,
            rewayahDiffs = null,
            allahNameSpans = spans,
            centerOpeningPages = true,
            lineSlots = 15,
            recitationInk = emptyMap(),
        )
        val line = page.lines.single { it.lineType == MushafLineType.BASMALLAH }
        assertEquals(3, line.lineRuns.size)

        val bitmap = Bitmap.createBitmap(1200, 2100, Bitmap.Config.ARGB_8888)
        drawTextWords(Canvas(bitmap), line, page, TEXT, 0f, typeface, Paint())
        val pixels = IntArray(1200 * 2100).also { bitmap.getPixels(it, 0, 1200, 0, 0, 1200, 2100) }
        assertTrue("the name", pixels.count { it == name } > 100)
        assertTrue("the rest", pixels.count { it == TEXT } > 100)
    }

    private companion object {
        const val TEXT = 0xFF000000.toInt()
    }
}
