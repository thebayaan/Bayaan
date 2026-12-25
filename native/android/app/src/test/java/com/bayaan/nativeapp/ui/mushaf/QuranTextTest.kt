// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import android.app.Application
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Typeface
import androidx.activity.ComponentActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.study.RustTajweedFormatter
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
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
@Config(sdk = [30, 34], application = Application::class, qualifiers = "w411dp-h915dp-xhdpi")
class QuranTextTest {

    @get:Rule
    val compose = createMainThreadAndroidComposeRule<ComponentActivity>()

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private var shown by mutableStateOf<@Composable () -> Unit>({})

    @Test
    fun coloursMoveNoMarkAndDropNone() = StagedRustTestHarness.openHydratedSession(
        tempRoot = tempFolder.newFolder(),
        seedSampleTranslationsAndTafseer = false,
    ).use { session ->
        compose.setContent {
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                Box(Modifier.fillMaxSize().background(Color.White).padding(16.dp)) { shown() }
            }
        }
        val verses = runBlocking {
            (3..4).map { session.repository.getVerseArabicText(RewayahId.HAFS, VerseKey(3, it)) }.joinToString(" ")
        }
        for (font in listOf("DigitalKhattFont.otf", "DigitalKhattQuranicV1.otf")) {
            val family = FontFamily(Typeface.createFromFile(File(session.assetsDir, "fonts/$font")))
            val coloured = RustTajweedFormatter.formatText(
                text = verses,
                defaultColor = Color.Black,
                isDarkMode = false,
                tajweedEnabled = true,
                rewayah = RewayahId.HAFS,
            )
            assertTrue("the verses have tajweed colours", inkRuns(coloured) { it.color }.size > 10)
            for (weight in MushafTextWeight.entries) {
                @Composable
                fun Verses(text: AnnotatedString) = QuranText(
                    text = text,
                    color = Color.Black,
                    fontSizeSp = 28f,
                    textWeight = weight,
                    fontFamily = family,
                    lineHeight = 46.sp,
                )
                val plain = draw { Verses(AnnotatedString(verses)) }
                val inColours = draw { Verses(coloured) }
                assertTrue("$font is drawn", plain.count(::isInk) > 3_000)
                assertTrue("$font has colours", inColours.toSet().size > 100)
                assertEquals("$font $weight: ink that is lost or moved", 0, misplaced(plain, inColours))
            }
            val spans = draw { Text(coloured, fontSize = 28.sp, fontFamily = family, lineHeight = 46.sp, color = Color.Black) }
            val plain = draw { Text(verses, fontSize = 28.sp, fontFamily = family, lineHeight = 46.sp, color = Color.Black) }
            assertTrue("coloured by spans, $font moves its marks", misplaced(plain, spans) > 100)
        }
    }

    /** 2:3: the waw of "as-salah" is silent and grey, the small alef over it is recited and has its own colour. */
    @Test
    fun aMarkKeepsItsOwnColourOverASilentLetter() = StagedRustTestHarness.openHydratedSession(
        tempRoot = tempFolder.newFolder(),
        seedSampleTranslationsAndTafseer = false,
    ).use { session ->
        compose.setContent {
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                Box(Modifier.fillMaxSize().background(Color.White).padding(16.dp)) { shown() }
            }
        }
        val verse = runBlocking { session.repository.getVerseArabicText(RewayahId.HAFS, VerseKey(2, 3)) }
        val word = verse.split(' ').single { "\u0648\u0670" in it }
        val alef = word.indexOf('\u0670')
        val coloured = buildAnnotatedString {
            append(word)
            addStyle(SpanStyle(color = Color.Red), alef - 1, alef)
            addStyle(SpanStyle(color = Color.Blue), alef, alef + 1)
        }
        val fonts = File(compose.activity.filesDir, "bayaan_data/fonts").apply { mkdirs() }
        for ((script, name) in listOf(
            MushafScript.MADANI_1405 to "DigitalKhattQuranicV1.otf",
            MushafScript.MADANI_1421 to "DigitalKhattFont.otf",
            MushafScript.INDO_PAK to "DigitalKhattIndoPak.otf",
        )) {
            val font = File(session.assetsDir, "fonts/$name").copyTo(File(fonts, name), overwrite = true)
            val family = FontFamily(Typeface.createFromFile(font))

            @Composable
            fun Word(text: AnnotatedString) = QuranText(text = text, color = Color.Black, fontSizeSp = 60f, fontFamily = family)
            val plain = draw { Word(AnnotatedString(word)) }
            val withoutMarksFont = draw { Word(coloured) }
            assertEquals("$name: no colour that is not the mark's", 0, withoutMarksFont.count(::isRed))
            MarksFont.remember(family, script)
            draw { Text("") }
            draw { Word(coloured) }
            // The copy is made in the background, and the text on the screen takes it up by itself.
            compose.waitUntil(60_000) { MarksFont.ready(compose.activity.applicationContext, family) != null }
            compose.waitUntil(60_000) { pictureOfNow().any(::isBlue) }
            // A text that comes after that has its colours from the start.
            val inColours = draw { Word(coloured) }
            assertTrue("$name: the alef is blue", inColours.count(::isBlue) > 40)
            assertTrue("$name: the waw is red", inColours.count(::isRed) > 150)
            assertEquals("$name: ink that is lost or moved", 0, plain.indices.count { isPaper(plain[it]) && !isPaper(inColours[it]) })
        }
    }

    private fun isRed(pixel: Int): Boolean = (pixel shr 16 and 0xFF) > 200 && (pixel and 0xFF) < 80 && (pixel shr 8 and 0xFF) < 80

    private fun isBlue(pixel: Int): Boolean = (pixel and 0xFF) > 200 && (pixel shr 16 and 0xFF) < 80 && (pixel shr 8 and 0xFF) < 80

    // @ai-start
    @Test
    fun theBasmalaStaysOnOneLineWithoutRoom() {
        val fonts = StagedRustTestHarness.resolveStagedAssetsDir().resolve("fonts")
        val family = FontFamily(Typeface.createFromFile(fonts.resolve("DigitalKhattQuranicV1.otf")))
        val text = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ"
        compose.setContent {
            Column {
                listOf(400.dp to 1f, 120.dp to 1f, 121.dp to 2f).forEach { (width, fontScale) ->
                    CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, fontScale)) {
                        MushafBasmalaText(
                            text = text,
                            fontFamily = family,
                            fontSizeSp = 26f,
                            textColor = Color.Black,
                            textWeight = MushafTextWeight.NORMAL,
                            modifier = Modifier.width(width).testTag("basmala_${width.value.toInt()}"),
                        )
                    }
                }
            }
        }
        val wide = compose.onNodeWithTag("basmala_400").getUnclippedBoundsInRoot()
        val narrow = compose.onNodeWithTag("basmala_120").getUnclippedBoundsInRoot()
        assertTrue("$narrow $wide", narrow.bottom - narrow.top < (wide.bottom - wide.top) * 0.8f)
        for (which in 1..2) {
            val layouts = mutableListOf<TextLayoutResult>()
            compose.onAllNodesWithText(text)[which]
                .performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
            val layout = layouts.single()
            assertEquals(1, layout.lineCount)
            val needed = layout.multiParagraph.maxIntrinsicWidth
            assertTrue("a word is cut: $needed of ${layout.size.width}", needed <= layout.size.width)
        }
    }
    // @ai-end

    @Test
    fun aLaterSpanLiesOverAnEarlierOne() {
        val text = buildAnnotatedString {
            append("abcdef")
            addStyle(SpanStyle(color = Color.Black), 0, 6)
            addStyle(SpanStyle(color = Color.Red), 1, 4)
            addStyle(SpanStyle(color = Color.Blue, fontWeight = FontWeight.Bold), 3, 5)
        }
        assertEquals(
            listOf(
                InkRun(0, 1, Color.Black),
                InkRun(1, 3, Color.Red),
                InkRun(3, 5, Color.Blue),
                InkRun(5, 6, Color.Black),
            ),
            inkRuns(text) { it.color },
        )
        val rest = withoutInk(text)
        assertEquals("abcdef", rest.text)
        assertEquals(listOf(AnnotatedString.Range(SpanStyle(fontWeight = FontWeight.Bold), 3, 5)), rest.spanStyles)
        assertEquals(emptyList<InkRun>(), inkRuns(AnnotatedString("")) { it.color })
    }

    private fun draw(content: @Composable () -> Unit): IntArray {
        shown = content
        return pictureOfNow()
    }

    private fun pictureOfNow(): IntArray {
        compose.waitForIdle()
        val view = compose.activity.window.decorView
        val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
        compose.runOnUiThread { view.draw(Canvas(bitmap)) }
        return IntArray(view.width * view.height).also {
            bitmap.getPixels(it, 0, view.width, 0, 0, view.width, view.height)
        }
    }

    private fun isInk(pixel: Int): Boolean = pixel and 0xFF < 100 && pixel shr 8 and 0xFF < 100

    private fun isPaper(pixel: Int): Boolean = pixel == Color.White.toArgb()

    /** Pixels full of ink in one picture and empty in the other. */
    private fun misplaced(plain: IntArray, coloured: IntArray): Int =
        plain.indices.count { (isInk(plain[it]) && isPaper(coloured[it])) || (isPaper(plain[it]) && !isPaper(coloured[it])) }
}
