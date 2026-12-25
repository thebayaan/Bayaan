// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import android.app.Application
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.fonts.Font
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.RewayahId
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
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
class GlyphFontTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private val context: Context = ApplicationProvider.getApplicationContext()

    /** Both ways exist on the newest Android, so there the old one can be held against the new one. */
    @Test
    fun aPageOfCharactersLooksLikeThePageOfGlyphs() = StagedRustTestHarness.openHydratedSession(
        tempRoot = tempFolder.newFolder(),
        seedSampleTranslationsAndTafseer = false,
    ).use { session ->
        runBlocking { session.repository.updateAppSettings(appSettingsPatch(tajweedEnabled = true)) }
        val fonts = mapOf(
            MushafRenderer.DK_V1 to "DigitalKhattQuranicV1.otf",
            MushafRenderer.DK_V2 to "DigitalKhattFont.otf",
            MushafRenderer.DK_INDOPAK to "DigitalKhattIndoPak.otf",
        )
        for ((renderer, name) in fonts) {
            val file = File(session.assetsDir, "fonts/$name")
            val glyphTypeface = checkNotNull(GlyphFont.load(context, name) { file.readBytes() }) { name }
            val shaped = runBlocking {
                session.repository.shapeMushafPageForRenderer(
                    renderer = renderer,
                    rewayah = RewayahId.HAFS,
                    pageNumber = 50,
                    viewportWidth = WIDTH.toFloat(),
                    viewportHeight = HEIGHT.toFloat(),
                    darkMode = false,
                    tajweedEnabled = true,
                )!!.page
            }
            val page = prepareDkPage(
                shapedPage = shaped,
                widthPx = WIDTH.toFloat(),
                heightPx = HEIGHT.toFloat(),
                padHPx = 0f,
                padTopPx = 0f,
                padBottomPx = 0f,
                density = 1f,
                fontHandle = DkNativeFontHandle(Typeface.createFromFile(file), Font.Builder(file).build(), name),
                hasMarkFont = false,
                defaultTextArgb = 0xFF000000.toInt(),
                tajweedAllowed = true,
                showRewayahDiffs = false,
                rewayahDiffs = null,
                allahNameSpans = emptyList(),
                centerOpeningPages = true,
                lineSlots = 15,
                recitationInk = emptyMap(),
            )
            val platformFont = Font.Builder(file).build()
            fun draw(line: (Canvas, PreparedDkLine, Paint) -> Unit) = IntArray(WIDTH * HEIGHT).also { pixels ->
                val bitmap = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
                val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG)
                page.lines.forEach { line(Canvas(bitmap), it, paint) }
                bitmap.getPixels(pixels, 0, WIDTH, 0, 0, WIDTH, HEIGHT)
            }
            val glyphs = draw { canvas, line, paint ->
                drawGlyphBatchesApi31(canvas, line.glyphBatches, line.fontSizePx, 0f, platformFont, paint)
            }
            val characters = draw { canvas, line, paint ->
                drawGlyphBatchesAsCharacters(canvas, line.glyphBatches, line.fontSizePx, 0f, glyphTypeface, paint)
            }
            assertTrue("$name is drawn", glyphs.count { it != 0 } > 5_000)
            assertTrue("$name: colours", glyphs.toSet().size > 100)
            assertEquals("$name: pixels that differ", 0, glyphs.indices.count { glyphs[it] != characters[it] })
        }
    }

    @Test
    fun whatIsNoFontIsLeftAlone() {
        assertNull(GlyphFont.withGlyphCodes(ByteArray(0)))
        assertNull(GlyphFont.withGlyphCodes("not a font at all".toByteArray()))
        assertNull(GlyphFont.load(context, "broken.otf") { ByteArray(100) })
        assertNull(GlyphFont.load(context, "missing.otf") { null })
    }

    @Test
    fun aDamagedCopyIsMadeAgain() = StagedRustTestHarness.openHydratedSession(
        tempRoot = tempFolder.newFolder(),
        seedSampleTranslationsAndTafseer = false,
    ).use { session ->
        val file = File(session.assetsDir, "fonts/DigitalKhattFont.otf")
        assertNotNull(GlyphFont.load(context, file.name) { file.readBytes() })
        val copies = File(context.cacheDir, "glyph-fonts").listFiles().orEmpty()
        assertEquals(listOf("${file.length()}-${file.name}"), copies.map { it.name })
        copies.single().writeBytes(ByteArray(10))
        assertNotNull(GlyphFont.load(context, file.name) { file.readBytes() })
    }

    private companion object {
        const val WIDTH = 800
        const val HEIGHT = 1_400
    }
}
