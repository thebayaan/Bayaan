// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import android.app.Application
import android.content.Context
import android.content.ContextWrapper
import android.content.res.AssetManager
import android.content.res.Resources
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
import com.bayaan.nativeapp.core.model.VerseKey
import java.io.File
import kotlin.math.abs
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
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
            val glyphTypeface = checkNotNull(GlyphFont.load(context, file)) { name }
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

    /** The text in a list is shaped from these copies, so they must shape and draw it as the font itself does. */
    @Test
    fun aStaticCopyLooksLikeTheVariableFont() = StagedRustTestHarness.openHydratedSession(
        tempRoot = tempFolder.newFolder(),
        seedSampleTranslationsAndTafseer = false,
    ).use { session ->
        val verses = runBlocking {
            listOf(VerseKey(2, 255), VerseKey(3, 3), VerseKey(18, 1), VerseKey(114, 1))
                .map { session.repository.getVerseArabicText(RewayahId.HAFS, it) }
        }
        for (name in listOf("DigitalKhattQuranicV1.otf", "DigitalKhattFont.otf", "DigitalKhattIndoPak.otf")) {
            val file = File(session.assetsDir, "fonts/$name")
            val copy = checkNotNull(FontCopies.copy(context, "static-$name", file, StaticFont::of)) { name }
            // Robolectric shapes as a new Android does. Android 8 and 9 misplace every mark when this says 1.3.
            val definitions = checkNotNull(OpenTypeFile.tables(copy.readBytes())?.get("GDEF"))
            assertEquals("$name: version of GDEF", 0x00010002, definitions.getInt(0))
            assertEquals("the font itself has variations", 0x00010003, OpenTypeFile.tables(file.readBytes())!!["GDEF"]!!.getInt(0))
            fun draw(font: File) = Bitmap.createBitmap(WIDTH * 3, HEIGHT, Bitmap.Config.ARGB_8888).let { bitmap ->
                val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
                    typeface = Typeface.createFromFile(font)
                    textSize = 40f
                    textAlign = Paint.Align.RIGHT
                }
                val lines = verses.flatMap { it.split(' ').chunked(12) }
                lines.forEachIndexed { index, words ->
                    Canvas(bitmap).drawText(words.joinToString(" "), WIDTH * 3 - 40f, 100f * (index + 1), paint)
                }
                IntArray(WIDTH * 3 * HEIGHT).also { bitmap.getPixels(it, 0, WIDTH * 3, 0, 0, WIDTH * 3, HEIGHT) }
            }
            val variable = draw(file)
            val static = draw(copy)
            assertTrue("$name is drawn", variable.count { it != 0 } > 5_000)
            val far = variable.indices.count { abs((variable[it] ushr 24) - (static[it] ushr 24)) > 40 }
            assertEquals("$name: pixels that differ", 0, far)
        }
    }

    @Test
    fun whatIsNoFontIsLeftAlone() {
        val text = "not a font at all".toByteArray()
        assertNull(GlyphFont.withGlyphCodes(ByteArray(0)))
        assertNull(GlyphFont.withGlyphCodes(text))
        assertArrayEquals(text, StaticFont.of(text))
        val broken = tempFolder.newFile("broken.otf").apply { writeBytes(ByteArray(100)) }
        assertNull(GlyphFont.load(context, broken))
        assertNull(GlyphFont.load(context, File(broken.parentFile, "missing.otf")))
    }

    @Test
    fun aDamagedCopyIsMadeAgain() = StagedRustTestHarness.openHydratedSession(
        tempRoot = tempFolder.newFolder(),
        seedSampleTranslationsAndTafseer = false,
    ).use { session ->
        val file = File(session.assetsDir, "fonts/DigitalKhattFont.otf")
        assertNotNull(GlyphFont.load(context, file))
        val copy = File(context.cacheDir, "font-copies-2").listFiles().orEmpty().single()
        val whole = copy.length()
        copy.writeBytes(copy.readBytes().copyOf(5_000))
        assertNotNull(GlyphFont.load(context, file))
        assertEquals(whole, copy.length())
    }

    /** Rust numbers the glyphs of the Digital Khatt font; another font has other letters at those numbers. */
    @Test
    fun anotherFontIsNeverDrawnByGlyphNumbers() = StagedRustTestHarness.openHydratedSession(
        tempRoot = tempFolder.newFolder(),
        seedSampleTranslationsAndTafseer = false,
    ).use { session ->
        val fonts = File(context.filesDir, "bayaan_data/fonts").apply { mkdirs() }
        File(session.assetsDir, "fonts/UthmanicHafs1Ver18.ttf").copyTo(File(fonts, "UthmanicHafs1Ver18.ttf"), overwrite = true)
        // Android's own assets: the app's hold the fonts when they were staged for the build.
        val withoutFontAssets = object : ContextWrapper(context) {
            override fun getAssets(): AssetManager = Resources.getSystem().assets
            override fun getApplicationContext(): Context = this
        }
        // No page of the app has this font name, so nothing is kept for it from other tests.
        val handle = MushafFontLoader.loadDkNativeFont(withoutFontAssets, MushafRenderer.DK_V1, RewayahId.HAFS, "v1-missing")
        assertTrue(handle.sourceKey, "UthmanicHafs" in handle.sourceKey)
        assertFalse(handle.drawsGlyphs)
    }

    private companion object {
        const val WIDTH = 800
        const val HEIGHT = 1_400
    }
}
