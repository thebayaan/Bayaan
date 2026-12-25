// @ai-generated
package com.bayaan.nativeapp.ui.surahs

import android.app.Application
import android.content.Context
import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertContentDescriptionEquals
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiSurahSortMode
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.ui.components.BayaanMenuGroup
import com.bayaan.nativeapp.ui.components.BayaanMenuItem
import com.bayaan.nativeapp.ui.reciters.ReciterUiTestShell
import com.bayaan.nativeapp.ui.theme.Bayaan
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SurahDisplayComponentsTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun withShell(language: LanguageCode = LanguageCode.EN, block: ReciterUiTestShell.() -> Unit) =
        ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
            shell.i18n.setLanguage(language)
            shell.block()
        }

    private fun ReciterUiTestShell.surah(id: Int): SurahMeta = engine.surah(id.toUShort()).toAppSurahMeta()

    private fun ReciterUiTestShell.show(content: @Composable () -> Unit) {
        composeRule.setContent { Content(content) }
        composeRule.waitForIdle()
    }

    private fun row() = composeRule.onNodeWithTag("row")
    private fun node(tag: String): SemanticsNode = composeRule.onNodeWithTag(tag).fetchSemanticsNode()

    private fun textLayout(text: String): TextLayoutResult {
        val results = mutableListOf<TextLayoutResult>()
        val node = composeRule.onNode(hasText(text), useUnmergedTree = true).fetchSemanticsNode()
        node.config[SemanticsActions.GetTextLayoutResult].action!!.invoke(results)
        return results.single()
    }

    // --- TalkBack label and actions ---

    @Test
    fun rowLabelJoinsOnlyThePartsItHas() {
        assertEquals("A, m, 3 verses", surahRowA11yLabel("A", "m", "3 verses", null, null, ", "))
        assertEquals("A; v; p; d", surahRowA11yLabel("A", null, "v", "p", "d", "; "))
    }

    @Test
    fun rowSpeaksNameMeaningVersesAndReadHint() = withShell {
        show {
            SurahListRow(
                surah = surah(2),
                paletteHexColors = emptyList(),
                onClick = {},
                onLongClick = {},
                pressAction = SurahRowPressAction.READ,
                modifier = Modifier.testTag("row"),
            )
        }
        row().assertContentDescriptionEquals("Surah Al-Baqarah, The Cow, 286 verses")
        val config = node("row").config
        assertEquals("Opens the surah in the reader", config[SemanticsActions.OnClick].label)
        assertEquals("Play", config[SemanticsActions.OnLongClick].label)
        composeRule.onNodeWithText("2. Al-Baqarah").assertExists()
        val glyph = composeRule.onNode(hasText(SurahGlyphMap.glyphFor(2)), useUnmergedTree = true)
            .fetchSemanticsNode()
        assertNotNull(glyph.parent!!.config.getOrNull(SemanticsProperties.HideFromAccessibility))
    }

    @Test
    fun rowDefaultsToThePlayHintAndHasNoLongPressWithoutAHandler() = withShell {
        show {
            SurahListRow(
                surah = surah(2),
                paletteHexColors = emptyList(),
                onClick = {},
                isCurrentTrack = true,
                isCurrentlyPlaying = true,
                isDownloaded = true,
                modifier = Modifier.testTag("row"),
            )
        }
        row().assertContentDescriptionEquals(
            "Surah Al-Baqarah, The Cow, 286 verses, currently playing, Downloaded",
        )
        val config = node("row").config
        assertEquals("Plays the surah", config[SemanticsActions.OnClick].label)
        assertNull(config.getOrNull(SemanticsActions.OnLongClick))
    }

    @Test
    fun cardHasTheSameLabelAsTheRow() = withShell {
        show {
            SurahCard(
                surah = surah(2),
                paletteHexColors = emptyList(),
                onClick = {},
                isDownloaded = true,
                modifier = Modifier.testTag("row"),
            )
        }
        row().assertContentDescriptionEquals("Surah Al-Baqarah, The Cow, 286 verses, Downloaded")
        val config = node("row").config
        assertEquals("Plays the surah", config[SemanticsActions.OnClick].label)
        assertNull(config.getOrNull(SemanticsActions.OnLongClick))
    }

    @Test
    fun arabicRowHasTheVerseCountAndNoMeaning() = withShell(LanguageCode.AR) {
        show {
            SurahListRow(
                surah = surah(2),
                paletteHexColors = emptyList(),
                onClick = {},
                modifier = Modifier.testTag("row"),
            )
        }
        val label = node("row").config[SemanticsProperties.ContentDescription].single()
        assertFalse(label, "Cow" in label)
        assertTrue(label, strings.plural("home:surahItem.verses", 286L) in label)
    }

    @Test
    fun optionsButtonIsNamedOnceWhetherOrNotTheSurahIsPlaying() = withShell {
        val target = surah(2)
        show {
            Column {
                listOf(true, false).forEach { current ->
                    SurahListRow(
                        surah = target,
                        paletteHexColors = emptyList(),
                        onClick = {},
                        onOptionsClick = {},
                        isCurrentTrack = current,
                    )
                    SurahCard(
                        surah = target,
                        paletteHexColors = emptyList(),
                        onClick = {},
                        onOptionsClick = {},
                        isCurrentTrack = current,
                    )
                }
            }
        }
        val named = composeRule.onAllNodes(hasContentDescription("More options") and hasClickAction())
            .fetchSemanticsNodes()
        assertEquals(4, named.size)
        named.forEach {
            assertEquals(listOf("More options"), it.config[SemanticsProperties.ContentDescription])
        }
    }

    // --- Title and glyph ---

    @Test
    fun titleGradientHasTwoDifferentColorsForEverySurah() {
        for (id in 1..114) {
            val (first, second) = activeSurahTitleColors(id)
            assertNotEquals("surah $id", first, second)
        }
        assertNotNull(activeSurahTitleStyle(TextStyle(), 1).brush)
    }

    @Test
    fun onlyTheCurrentTitleIsAGradientAndTheGlyphKeepsTheTextColor() = withShell {
        var textColor = Color.Unspecified
        val current = surah(2)
        val other = surah(3)
        val currentCard = surah(4)
        val otherCard = surah(5)
        show {
            textColor = Bayaan.colors.text
            Column {
                SurahListRow(surah = current, paletteHexColors = emptyList(), onClick = {}, isCurrentTrack = true)
                SurahListRow(surah = other, paletteHexColors = emptyList(), onClick = {})
                SurahCard(surah = currentCard, paletteHexColors = emptyList(), onClick = {}, isCurrentTrack = true)
                SurahCard(surah = otherCard, paletteHexColors = emptyList(), onClick = {})
            }
        }
        assertNotNull(textLayout("2. ${current.name}").layoutInput.style.brush)
        assertNull(textLayout("3. ${other.name}").layoutInput.style.brush)
        assertNotNull(textLayout(currentCard.name).layoutInput.style.brush)
        assertNull(textLayout(otherCard.name).layoutInput.style.brush)
        assertEquals(textColor, textLayout(SurahGlyphMap.glyphFor(2)).layoutInput.style.color)
        assertEquals(textColor, textLayout(SurahGlyphMap.glyphFor(3)).layoutInput.style.color)
    }

    @Test
    fun glyphDoesNotGrowWithTheFontScale() = withShell {
        val target = surah(29)
        val density = Density(2f, fontScale = 1.5f)
        show {
            CompositionLocalProvider(LocalDensity provides density) {
                SurahListRow(surah = target, paletteHexColors = emptyList(), onClick = {})
            }
        }
        val fontSize = textLayout(SurahGlyphMap.glyphFor(29)).layoutInput.style.fontSize
        assertEquals(with(density) { 20.dp.toPx() }, with(density) { fontSize.toPx() }, 0.01f)
    }

    // --- View toggle ---

    @Test
    fun viewToggleNamesTheViewItSwitchesTo() = withShell {
        show { TogglePair() }
        composeRule.onNode(hasTestTag("list") and hasAnyToggle("Switch to card grid")).assertExists()
        composeRule.onNode(hasTestTag("cards") and hasAnyToggle("Switch to list view")).assertExists()
    }

    @Test
    fun viewToggleIsNamedInArabic() = withShell(LanguageCode.AR) {
        show { TogglePair() }
        composeRule.onNode(hasTestTag("list") and hasAnyToggle("التبديل إلى عرض البطاقات")).assertExists()
        composeRule.onNode(hasTestTag("cards") and hasAnyToggle("التبديل إلى عرض القائمة")).assertExists()
    }

    @Composable
    private fun TogglePair() {
        Column {
            listOf("list" to true, "cards" to false).forEach { (tag, isList) ->
                SurahControlsBar(
                    sortMode = FfiSurahSortMode.ASC,
                    isListView = isList,
                    onSelectSort = {},
                    onToggleViewMode = {},
                    modifier = Modifier.testTag(tag),
                )
            }
        }
    }

    private fun hasAnyToggle(label: String): SemanticsMatcher =
        hasAnyDescendant(
            hasTestTag("surah_controls_view_toggle") and hasContentDescription(label) and hasClickAction(),
        )

    // --- Options: download state ---

    private fun ReciterUiTestShell.showOptions(
        isDownloaded: Boolean = false,
        progress: Float?,
        onDownload: () -> Unit = {},
    ) = show {
        SurahOptionsModalSheet(
            surah = surah(18),
            onDismiss = {},
            onPlayNow = {},
            isDownloaded = isDownloaded,
            isDownloading = true,
            onDownloadOrRemove = onDownload,
            downloadProgress = progress,
        )
    }

    private val downloadRow get() = composeRule.onNodeWithTag("surah_option_download_or_remove")

    @Test
    fun runningDownloadShowsItsPercentageAndCannotBeTapped() = withShell {
        showOptions(progress = 0.42f)
        composeRule.onNodeWithText("Downloading 42%").assertExists()
        downloadRow.assertIsNotEnabled()
    }

    @Test
    fun runningDownloadWithoutProgressKeepsThePlainLabel() = withShell {
        showOptions(progress = null)
        composeRule.onNodeWithText(strings.get("common:status.downloading")).assertExists()
        downloadRow.assertIsNotEnabled()
    }

    @Test
    fun downloadedWinsOverARunningTask() = withShell {
        var taps = 0
        showOptions(isDownloaded = true, progress = 0.42f) { taps++ }
        composeRule.onNodeWithText(strings.get("sheets:downloadOptions.removeTitle")).assertExists()
        downloadRow.assertIsEnabled().performClick()
        composeRule.runOnIdle { assertEquals(1, taps) }
    }

    private fun ReciterUiTestShell.menuItems(
        hasLearnAbout: Boolean? = null,
        isDownloading: Boolean = false,
        progress: Float? = null,
    ): List<BayaanMenuItem> {
        val entries = if (hasLearnAbout == null) {
            buildSurahDropdownEntries(
                strings, true, true, true, true, false, true, true, false, isDownloading, true,
                downloadProgress = progress,
            )
        } else {
            buildSurahDropdownEntries(
                strings, true, true, true, true, false, true, true, false, isDownloading, true,
                hasLearnAbout = hasLearnAbout,
            )
        }
        return entries.flatMap { (it as BayaanMenuGroup).items }
    }

    @Test
    fun dropdownEntriesForDownloadAndLearnAbout() = withShell {
        // RN's rows in RN's order, then what only this app offers.
        assertEquals(
            listOf("love", "download", "add_queue", "playlist", "share", "info", "play", "mushaf", "play_next"),
            menuItems(hasLearnAbout = true).map { it.id },
        )
        assertTrue(menuItems().none { it.id == "info" })

        val running = menuItems(isDownloading = true, progress = 0.42f).single { it.id == "download" }
        assertFalse(running.enabled)
        assertEquals("Downloading 42%", running.title)
        assertTrue(menuItems().single { it.id == "download" }.enabled)
    }

    // @ai-start
    @Test
    fun goToReciterDismissesTheSheetAndOpensTheReciter() = withShell {
        val events = mutableListOf<String>()
        show {
            SurahOptionsModalSheet(
                surah = surah(18),
                onDismiss = { events += "dismiss" },
                onPlayNow = {},
                onShare = {},
                onGoToReciter = { events += "reciter" },
            )
        }
        val label = strings.get("sheets:options.goToReciter")
        fun top(text: String) = composeRule.onNodeWithText(text).fetchSemanticsNode().positionInRoot.y
        // RN's order: Share, Go to Reciter, Learn About.
        assertTrue(top(strings.get("common:actions.share")) < top(label))
        assertTrue(top(label) < top(strings.get("sheets:options.learnAboutSurah")))

        composeRule.onNodeWithText(label).performScrollTo().performClick()
        composeRule.runOnIdle { assertEquals(listOf("dismiss", "reciter"), events) }
    }

    @Test
    fun goToReciterIsNotOfferedWithoutAHandler() = withShell {
        show { SurahOptionsModalSheet(surah = surah(18), onDismiss = {}, onPlayNow = {}) }
        composeRule.onNodeWithText(strings.get("sheets:options.goToReciter")).assertDoesNotExist()
    }
    // @ai-end

    // --- Learn About Surah ---

    /** The text is loaded off the main thread, where the test clock does not publish state writes itself. */
    private fun waitFor(condition: () -> Boolean) = composeRule.waitUntil(10_000L) {
        Snapshot.sendApplyNotifications()
        condition()
    }

    private fun ReciterUiTestShell.openLearnAbout(onDismiss: () -> Unit) {
        show { SurahOptionsModalSheet(surah = surah(18), onDismiss = onDismiss, onPlayNow = {}) }
        composeRule.onNodeWithTag("surah_option_learn_about").performScrollTo().performClick()
        composeRule.waitForIdle()
    }

    @Test
    fun learnAboutSurahShowsTheTextInsteadOfTheMenu() = withShell {
        stageSurahInfo(ApplicationProvider.getApplicationContext<Context>())
        var dismissed = 0
        openLearnAbout { dismissed++ }
        composeRule.onNodeWithText("About Al-Kahf").assertExists()
        waitFor { composeRule.onAllNodesWithText("Period of Revelation").fetchSemanticsNodes().isNotEmpty() }
        composeRule.onNodeWithText("The Cave").assertExists()
        assertTrue(composeRule.onAllNodesWithTag("surah_option_learn_about").fetchSemanticsNodes().isEmpty())
        assertEquals(0, dismissed)
    }

    @Test
    fun learnAboutSurahWithoutTheTextKeepsNameAndMeaning() = withShell {
        openLearnAbout {}
        waitFor { composeRule.onAllNodesWithTag("surah_info_loading").fetchSemanticsNodes().isEmpty() }
        composeRule.onNodeWithText("Al-Kahf").assertExists()
        composeRule.onNodeWithText("The Cave").assertExists()
    }
}
