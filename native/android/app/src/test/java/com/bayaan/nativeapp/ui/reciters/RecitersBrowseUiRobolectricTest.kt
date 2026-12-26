// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import android.app.Application
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.SaverScope
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotFocused
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiBrowseRecitersFilter
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiReciterBrowseSortMode
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.ui.components.assertIsNamed
import java.util.concurrent.CopyOnWriteArrayList
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Picking a reciter for a surah, and what the grid keeps, in Browse Reciters. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class RecitersBrowseUiRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private val abdulbasitId = "2821b3d7-ef99-49b2-9f45-bac57f8c3235"

    private fun pickAbdulbasit(
        shell: ReciterUiTestShell,
        initialTeacher: String? = null,
    ): List<Pair<String, String>> {
        val reciter = shell.engine.getReciter(abdulbasitId)!!
        val picks = CopyOnWriteArrayList<Pair<String, String>>()
        composeRule.setContent {
            shell.Content {
                RecitersScreen(
                    repository = shell.session.repository,
                    onOpenReciter = {},
                    surahId = 1,
                    initialTeacher = initialTeacher,
                    onPickReciterForSurah = { picked, stream -> picks += picked.id to stream.id },
                    engine = shell.engine,
                )
            }
        }
        composeRule.onNodeWithTag("reciters_search_input").performTextReplacement(reciter.name)
        val card = hasText(reciter.name, substring = true) and !hasSetTextAction()
        composeRule.waitUntil(10_000L) { composeRule.onAllNodes(card).fetchSemanticsNodes().size == 1 }
        composeRule.onNode(card).performClick()
        composeRule.waitUntil(20_000L) {
            // The pick arrives on the main looper, outside composition.
            composeRule.waitForIdle()
            picks.isNotEmpty()
        }
        return picks
    }

    @Test
    fun theSavedRewayahIsPicked() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val hafs = shell.engine.getReciter(abdulbasitId)!!.rewayat
            .first { it.rawName.contains("Hafs") && it.rawStyle == "murattal" }
        saveRewayatIdForReciter(shell.engine, abdulbasitId, hafs.id)

        assertEquals(listOf(abdulbasitId to hafs.id), pickAbdulbasit(shell))
    }

    @Test
    fun aTeacherFilterWinsAndIsSaved() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val streams = shell.engine.getReciter(abdulbasitId)!!.rewayat
        val warsh = streams.first { it.rawName.contains("Warsh") }
        saveRewayatIdForReciter(shell.engine, abdulbasitId, streams.first { it.rawName.contains("Hafs") }.id)
        val teacher = shell.engine.resolveRewayatTeacherStudent(warsh.rawName)!!.teacher

        assertEquals(listOf(abdulbasitId to warsh.id), pickAbdulbasit(shell, initialTeacher = teacher))
        assertEquals(warsh.id, savedRewayatIdForReciter(shell.engine, abdulbasitId))
    }

    // @ai-start
    private val showBrowse = mutableStateOf(true)

    private fun setBrowseContent(shell: ReciterUiTestShell) {
        composeRule.setContent {
            shell.Content {
                val holder = rememberSaveableStateHolder()
                val show by showBrowse
                if (show) {
                    holder.SaveableStateProvider("browse") {
                        RecitersScreen(
                            repository = shell.session.repository,
                            onOpenReciter = {},
                            engine = shell.engine,
                        )
                    }
                }
            }
        }
    }

    /** What the NavHost does when a reciter page covers the screen and is then left again. */
    private fun leaveAndReturn() {
        showBrowse.value = false
        composeRule.waitForIdle()
        showBrowse.value = true
        composeRule.waitForIdle()
    }

    private fun alphabetical(
        shell: ReciterUiTestShell,
        styles: List<String> = emptyList(),
    ): List<FfiCatalogReciter> = shell.engine.browseReciters(
        filter = FfiBrowseRecitersFilter(
            surahId = null,
            query = null,
            teacher = null,
            student = null,
            styles = styles,
            rewayatChipKeys = emptyList(),
            sortBy = FfiReciterBrowseSortMode.ALPHABETICAL,
        ),
        arabic = false,
        cancel = null,
    )

    private fun card(reciter: FfiCatalogReciter) =
        hasText(reciterLocalizedName(reciter, false)) and !hasSetTextAction()

    private fun countOf(text: String): Int =
        composeRule.onAllNodes(hasText(text)).fetchSemanticsNodes().size

    private fun waitForText(text: String) {
        composeRule.waitUntil(10_000L) { countOf(text) > 0 }
    }

    private fun waitForCard(reciter: FfiCatalogReciter) {
        composeRule.waitUntil(10_000L) {
            composeRule.onAllNodes(card(reciter)).fetchSemanticsNodes().isNotEmpty()
        }
    }

    @Test
    fun theFilterSaverRoundTripsAndDefaultsAnUnknownSort() {
        val filters = ReciterAdvancedFilters(
            styles = setOf("murattal", "mojawwad"),
            rewayatKeys = setOf("warsh-an-nafi"),
            sortBy = FfiReciterBrowseSortMode.FAVORITES,
        )
        val saved = with(ReciterAdvancedFiltersSaver) { SaverScope { true }.save(filters) }!!
        assertEquals(filters, ReciterAdvancedFiltersSaver.restore(saved))

        val unknownSort = (saved as List<*>).toMutableList().also { it[2] = "NEWEST" }
        assertEquals(
            filters.copy(sortBy = ReciterAdvancedFilters().sortBy),
            ReciterAdvancedFiltersSaver.restore(unknownSort),
        )
    }

    @Test
    fun aStyleFilterSurvivesLeavingTheScreen() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val all = alphabetical(shell)
        val styled = alphabetical(shell, styles = listOf("mojawwad"))
        val found = shell.strings.plural("home:browse.recitersFound", styled.size.toLong())
        val apply = shell.strings.get("common:actions.apply")
        setBrowseContent(shell)
        waitForCard(all.first())

        composeRule.onNodeWithTag("reciters_filter_button").performClick()
        composeRule.onNodeWithText(shell.strings.get("common:styles.mojawwad")).performClick()
        composeRule.onNodeWithText(apply).performClick()
        waitForText(found)
        composeRule.waitUntil(10_000L) { countOf(apply) == 0 }
        assertEquals("badge", 1, countOf("1"))

        leaveAndReturn()

        waitForText(found)
        assertEquals("badge after returning", 1, countOf("1"))
        composeRule.onNode(card(styled.first())).assertIsDisplayed()
    }

    @Test
    fun clearingASearchStartsAtTheTop() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val all = alphabetical(shell)
        val mishary = all.first { it.name.contains("Mishary", ignoreCase = true) }
        setBrowseContent(shell)
        waitForCard(all.first())

        composeRule.onNodeWithTag("reciters_search_input").assertIsNamed().performTextReplacement("mishary")
        composeRule.waitUntil(10_000L) {
            composeRule.onAllNodes(card(all.first())).fetchSemanticsNodes().isEmpty() &&
                composeRule.onAllNodes(card(mishary)).fetchSemanticsNodes().isNotEmpty()
        }
        composeRule.onNodeWithTag("reciters_search_input").performTextReplacement("")

        // Without the scroll the grid stays at the old first card and this one is never composed.
        waitForCard(all.first())
        composeRule.onNode(card(all.first())).assertIsDisplayed()
    }

    @Test
    fun theScrollPositionSurvivesLeavingTheScreen() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val all = alphabetical(shell)
        val index = all.size / 2
        setBrowseContent(shell)
        waitForCard(all.first())
        composeRule.onNode(hasScrollToIndexAction()).performScrollToIndex(index)
        composeRule.waitForIdle()
        composeRule.onNode(card(all[index])).assertIsDisplayed()

        leaveAndReturn()

        waitForCard(all[index])
        composeRule.onNode(card(all[index])).assertIsDisplayed()
        assertEquals(0, composeRule.onAllNodes(card(all.first())).fetchSemanticsNodes().size)
    }
    // @ai-end

    // @ai-start
    private fun publishCatalogue(shell: ReciterUiTestShell, vararg names: String) {
        val reciters = names.joinToString(",") { name ->
            val id = name.lowercase().replace(' ', '-')
            """{"id":"$id","name":"$name","slug":"$id","rewayat":[{"id":"$id-hafs","name":"Hafs A'n Assem",""" +
                """"style":"Murattal","server":"https://cdn.thebayaan.com/$id","surah_list":[1]}]}"""
        }
        shell.engine.replaceRecitersFromApiPages(listOf("[$reciters]"))
    }

    @Test
    fun aDownloadedCatalogueUpdatesTheOpenList() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val name = { text: String -> hasText(text) and !hasSetTextAction() }
        publishCatalogue(shell, "First Reciter")
        setBrowseContent(shell)
        composeRule.waitUntil(10_000L) {
            composeRule.onAllNodes(name("First Reciter")).fetchSemanticsNodes().isNotEmpty()
        }

        publishCatalogue(shell, "First Reciter", "Second Reciter")
        shell.session.nativeEngine.dispatchEngineEvent(FfiEngineEvent.CatalogUpdated("api"))

        composeRule.waitUntil(10_000L) {
            composeRule.waitForIdle()
            composeRule.onAllNodes(name("Second Reciter")).fetchSemanticsNodes().isNotEmpty()
        }
    }
    // @ai-end

    // @ai-start
    @Test
    fun aFilterChipSaysWhetherItIsOn() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        setBrowseContent(shell)
        waitForCard(alphabetical(shell).first())
        composeRule.onNodeWithTag("reciters_filter_button").performClick()
        val chip = composeRule.onNodeWithText(shell.strings.get("common:styles.mojawwad"))

        chip.assertIsOff().performClick()

        chip.assertIsOn()
    }

    @Test
    fun theKeyboardIsLeftBySearchByAScrollAndByAChip() =
        ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
            composeRule.setContent {
                shell.Content {
                    // Without touch mode Android gives a cleared focus to the first item, which must not be the field.
                    Box(Modifier.size(1.dp).focusable())
                    RecitersScreen(repository = shell.session.repository, onOpenReciter = {}, engine = shell.engine)
                }
            }
            waitForCard(alphabetical(shell).first())
            val field = composeRule.onNodeWithTag("reciters_search_input")

            field.performClick().assertIsFocused()
            field.performImeAction()
            field.assertIsNotFocused()

            field.performClick().assertIsFocused()
            composeRule.onNode(hasScrollToIndexAction()).performTouchInput { swipeUp() }
            field.assertIsNotFocused()

            field.performClick().assertIsFocused()
            composeRule.onNodeWithText(shell.strings.get("home:browse.allChip")).performClick()
            field.assertIsNotFocused()
        }

    @Test
    fun aCardDoesNotRepeatTheNameForItsPortrait() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val url = "https://example.invalid/pictured.jpg"
        val reciter = """{"id":"pictured","name":"Pictured Reciter","slug":"pictured","image_url":"$url",""" +
            """"rewayat":[{"id":"pictured-hafs","name":"Hafs A'n Assem","style":"Murattal",""" +
            """"server":"https://cdn.thebayaan.com/pictured","surah_list":[1]}]}"""
        shell.engine.replaceRecitersFromApiPages(listOf("[$reciter]"))
        assertEquals(url, shell.engine.getReciter("pictured")?.imageUrl)
        setBrowseContent(shell)
        val card = hasText("Pictured Reciter") and !hasSetTextAction()
        composeRule.waitUntil(10_000L) { composeRule.onAllNodes(card).fetchSemanticsNodes().isNotEmpty() }

        composeRule.onNode(card)
            .assert(SemanticsMatcher.keyNotDefined(SemanticsProperties.ContentDescription))
    }
    // @ai-end
}
