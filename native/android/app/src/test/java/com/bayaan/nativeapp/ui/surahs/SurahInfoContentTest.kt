// @ai-generated
package com.bayaan.nativeapp.ui.surahs

import android.app.Application
import android.content.Context
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.StagedRustTestHarness
import java.io.File
import java.io.FileNotFoundException
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class SurahInfoContentTest {

    private fun texts(html: String) = parseSurahInfoHtml(html).map { it.text.text }

    @Test
    fun allStagedSurahTextsParseWithoutLeftoverMarkup() {
        val json = JSONObject(stagedSurahInfoFile().readText())
        assertEquals(114, json.length())
        for (id in 1..114) {
            val blocks = parseSurahInfoHtml(json.getJSONObject(id.toString()).getString("text"))
            assertTrue("surah $id heading", blocks.any { it.kind == SurahInfoBlockKind.H2 })
            assertTrue("surah $id paragraph", blocks.any { it.kind == SurahInfoBlockKind.PARAGRAPH })
            blocks.forEach { block ->
                val text = block.text.text
                assertTrue("surah $id blank block", text.isNotBlank())
                listOf("<", "</", "&nbsp;", "&amp;", "&gt;", "href").forEach { leftover ->
                    assertFalse("surah $id has '$leftover' in: $text", leftover in text)
                }
            }
        }
    }

    @Test
    fun headingsParagraphsAndEmphasis() {
        val blocks = parseSurahInfoHtml(
            "<h2>Name</h2>\n<p>The <em>Kahf</em> and <strong>cave</strong>.</p><h3>Part</h3><p>  End </p>",
        )
        assertEquals(
            listOf(
                SurahInfoBlockKind.H2 to "Name",
                SurahInfoBlockKind.PARAGRAPH to "The Kahf and cave.",
                SurahInfoBlockKind.H3 to "Part",
                SurahInfoBlockKind.PARAGRAPH to "End",
            ),
            blocks.map { it.kind to it.text.text },
        )
        val paragraph = blocks[1].text
        val italic = paragraph.spanStyles.single { it.item.fontStyle == FontStyle.Italic }
        val bold = paragraph.spanStyles.single { it.item.fontWeight == FontWeight.Bold }
        assertEquals("Kahf", paragraph.text.substring(italic.start, italic.end))
        assertEquals("cave", paragraph.text.substring(bold.start, bold.end))
    }

    @Test
    fun orderedListsCountAndIndentedItemsNumberSeparately() {
        val blocks = parseSurahInfoHtml(
            "<ol><li>A</li><li>B</li><li class=\"ql-indent-1\">B1</li><li class=\"ql-indent-1\">B2</li>" +
                "<li>C</li></ol><ol><li>D</li></ol><ul><li><p>E</p></li></ul>",
        )
        assertTrue(blocks.all { it.kind == SurahInfoBlockKind.LIST_ITEM })
        assertEquals(listOf("A", "B", "B1", "B2", "C", "D", "E"), blocks.map { it.text.text })
        assertEquals(listOf(1, 2, 1, 2, 3, 1, null), blocks.map { it.ordinal })
        assertEquals(listOf(0, 0, 1, 1, 0, 0, 0), blocks.map { it.indent })
    }

    @Test
    fun nestedListsIndentAndTheOuterCountContinues() {
        val blocks = parseSurahInfoHtml("<ol><li>A<ul><li>a</li></ul></li><li>B</li></ol>")
        assertEquals(listOf("A", "a", "B"), blocks.map { it.text.text })
        assertEquals(listOf(1, null, 2), blocks.map { it.ordinal })
        assertEquals(listOf(0, 1, 0), blocks.map { it.indent })
    }

    @Test
    fun entitiesLinksAndUnknownTags() {
        assertEquals(listOf("A & B > C\u00A0D ' \u2014 &x; & e"), texts("<p>A &amp; B &gt; C&nbsp;D &#39; &#x2014; &x; & e</p>"))
        assertEquals(listOf("see v. 9 and v. 10 end"), texts("<p>see <a href=/18/9>v. 9</a> and <a href=\"/18/10\">v. 10 end</p>"))
        assertEquals(listOf("one\ntwo"), texts("<p><span style=\"color: red;\">one</span> <br/> two</p>"))
        assertEquals(listOf("a < b"), texts("<p>a < b</p>"))
        assertEquals("stray punctuation is no paragraph", listOf("a", "b"), texts("<p>a</p>;<p>b</p>"))
        assertTrue(parseSurahInfoHtml("").isEmpty())
    }

    @Test
    fun loaderReadsOneEntryAndReturnsNullWithoutTheFile() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<Context>()
        // The APK of a test build can hold the staged file, so its absence is spelled out.
        assertNull(loadSurahInfoHtml(context, 18) { throw FileNotFoundException(it) })

        stageSurahInfo(context)
        val expected = JSONObject(stagedSurahInfoFile().readText())
        for (id in listOf(1, 18, 114)) {
            assertEquals(expected.getJSONObject(id.toString()).getString("text"), loadSurahInfoHtml(context, id))
        }
        assertNull(loadSurahInfoHtml(context, 115))
    }

    @Test
    fun loaderReturnsNullForABrokenFile() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<Context>()
        File(context.filesDir, "bayaan_data/data").apply { mkdirs() }
            .resolve("surahInfo.json").writeText("{\"2\": {\"text\": 5}, \"3\"")
        assertNull(loadSurahInfoHtml(context, 2))
        assertNull(loadSurahInfoHtml(context, 3))
    }
}

internal fun stagedSurahInfoFile(): File =
    File(StagedRustTestHarness.resolveStagedAssetsDir(), "data/surahInfo.json")

internal fun stageSurahInfo(context: Context) {
    stagedSurahInfoFile().copyTo(File(context.filesDir, "bayaan_data/data/surahInfo.json"), overwrite = true)
}
