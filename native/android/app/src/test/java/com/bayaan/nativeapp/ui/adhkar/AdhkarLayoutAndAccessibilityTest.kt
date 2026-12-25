// @ai-generated
package com.bayaan.nativeapp.ui.adhkar

import android.app.Application
import android.content.Context
import android.graphics.Bitmap
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.style.ResolvedTextDirection
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId as AppRewayahId
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.MenuAnchorPoint
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.mushaf.QuranInk
import com.bayaan.nativeapp.ui.theme.BayaanSemantic
import java.io.File
import kotlin.math.abs
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Placement, text direction, fonts and what a screen reader says. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class AdhkarLayoutAndAccessibilityTest : AdhkarUiTestBase() {

    // ── 14. Geometry Verification: TopBar True Screen Center (`A6-R2-V01`) ───

    @Test
    fun adhkarCategoryDetailTopBarCentersTitleAcrossFullViewportWithAsymmetricActions() {
        withHydratedAdhkarHarness("ui_topbar_center", LanguageCode.EN) { session, store, i18n, fontProvider ->
            val bundle = store.loadSuperCategory("morning-adhkar")!!
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    val uiState by store.state.collectAsState()
                    AdhkarCategoryDetailScreen(
                        bundle = bundle,
                        uiState = uiState,
                        store = store,
                        assetsRootDir = session.assetsDir,
                        onBack = {},
                        onOpenDhikr = {},
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()

            val rootBounds = composeRule.onRoot().getUnclippedBoundsInRoot()
            val titleBounds = composeRule.onNodeWithTag("adhkar_top_bar_title").getUnclippedBoundsInRoot()
            val viewportCenterX = (rootBounds.left.value + rootBounds.right.value) / 2f
            val titleCenterX = (titleBounds.left.value + titleBounds.right.value) / 2f
            assertTrue(
                "Category detail TopBar title 'Morning' must be horizontally centered within 1.5dp of viewport center (viewport=$viewportCenterX, title=$titleCenterX)",
                abs(titleCenterX - viewportCenterX) <= 1.5f,
            )
        }
    }

    private fun scrollToTheEnd() {
        repeat(3) {
            composeRule
                .onNode(SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange))
                .performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, 100_000f) }
            composeRule.waitForIdle()
        }
    }

    @Test
    fun theEndOfEveryAdhkarScreenClearsTheFloatingChrome() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_bottom_chrome", playerBridge = bridge) { session, store, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val bundle = store.loadSuperCategory("morning-adhkar")!!
            val items = bundle.categoryGroups.flatMap { it.adhkar }
            val withReference = items.first { it.reference.isNotBlank() }
            val saved = items.take(8)
            val chrome = 106.dp
            val screen = mutableStateOf("hub")
            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    CompositionLocalProvider(LocalFloatingChromeBottomPadding provides chrome) {
                        val uiState by store.state.collectAsState()
                        when (screen.value) {
                            "hub" -> AdhkarHubContent(
                                uiState = uiState,
                                assetsRootDir = session.assetsDir,
                                onBack = {},
                                onOpenSaved = {},
                                onOpenSuperCategory = {},
                                onOpenPlayingSession = {},
                                onToggleSessionPlayPause = {},
                                onStopSession = {},
                            )
                            "detail" -> AdhkarCategoryDetailScreen(
                                bundle = bundle,
                                uiState = uiState,
                                store = store,
                                assetsRootDir = session.assetsDir,
                                onBack = {},
                                onOpenDhikr = {},
                            )
                            "saved" -> SavedAdhkarScreen(
                                savedItems = saved,
                                uiState = uiState,
                                store = store,
                                assetsRootDir = session.assetsDir,
                                onBack = {},
                                onOpenDhikr = {},
                            )
                            else -> DhikrReaderScreen(
                                items = items,
                                initialDhikrId = withReference.id,
                                superCategory = bundle.superCategory,
                                listId = "morning-adhkar",
                                isSavedList = false,
                                uiState = uiState,
                                playerState = PlayerUiState(),
                                store = store,
                                assetsRootDir = session.assetsDir,
                                onBack = {},
                            )
                        }
                    }
                }
            }
            val lastTags = listOf(
                "hub" to "adhkar_bento_card_${store.state.value.otherCategories.last().id}",
                "detail" to "dhikr_list_card_${items.last().id}",
                "saved" to "dhikr_list_card_${saved.last().id}",
                "reader" to "dhikr_instruction_toggle",
            )
            for ((name, tag) in lastTags) {
                screen.value = name
                composeRule.waitForIdle()
                scrollToTheEnd()
                val bottom = composeRule.onNodeWithTag(tag).getUnclippedBoundsInRoot().bottom
                val limit = composeRule.onRoot().getUnclippedBoundsInRoot().bottom - chrome
                assertTrue("$name ends at $bottom, under the chrome from $limit", bottom <= limit)
            }
        }
    }

    @Test
    @Config(qualifiers = "w800dp-h1280dp-mdpi")
    fun theReadingColumnIsCappedOnTablets() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_tablet_cap", playerBridge = bridge) { session, store, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val bundle = store.loadSuperCategory("morning-adhkar")!!
            val items = bundle.categoryGroups.flatMap { it.adhkar }
            val withReference = items.first { it.reference.isNotBlank() }
            val screen = mutableStateOf("detail")
            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    val uiState by store.state.collectAsState()
                    when (screen.value) {
                        "detail" -> AdhkarCategoryDetailScreen(
                            bundle = bundle,
                            uiState = uiState,
                            store = store,
                            assetsRootDir = session.assetsDir,
                            onBack = {},
                            onOpenDhikr = {},
                        )
                        "saved" -> SavedAdhkarScreen(
                            savedItems = items.take(2),
                            uiState = uiState,
                            store = store,
                            assetsRootDir = session.assetsDir,
                            onBack = {},
                            onOpenDhikr = {},
                        )
                        else -> DhikrReaderScreen(
                            items = items,
                            initialDhikrId = withReference.id,
                            superCategory = bundle.superCategory,
                            listId = "morning-adhkar",
                            isSavedList = false,
                            uiState = uiState,
                            playerState = PlayerUiState(),
                            store = store,
                            assetsRootDir = session.assetsDir,
                            onBack = {},
                        )
                    }
                }
            }
            val tags = listOf(
                "detail" to "dhikr_list_card_${items.first().id}",
                "saved" to "dhikr_list_card_${items.first().id}",
                "reader" to "dhikr_instruction_toggle",
            )
            for ((name, tag) in tags) {
                screen.value = name
                composeRule.waitForIdle()
                val root = composeRule.onRoot().getUnclippedBoundsInRoot()
                val column = composeRule.onNodeWithTag(tag).getUnclippedBoundsInRoot()
                assertTrue("$name is ${column.right - column.left} wide", column.right - column.left <= 720.dp)
                assertEquals("$name is centred", column.left.value, (root.right - column.right).value, 1f)
            }
        }
    }

    private fun assertLeftToRightOnTheRightEdge(text: String) {
        val node = composeRule.onNodeWithText(text)
        val layouts = mutableListOf<TextLayoutResult>()
        node.performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
        val layout = layouts.single()
        assertEquals(ResolvedTextDirection.Ltr, layout.getParagraphDirection(0))
        val width = node.fetchSemanticsNode().size.width.toFloat()
        val rightmost = (0 until layout.lineCount).maxOf { layout.getLineRight(it) }
        assertEquals("The text starts at the layout's side", width, rightmost, 2f)
        if (layout.lineCount == 1) {
            assertTrue(layout.getBoundingBox(text.length - 1).left > layout.getBoundingBox(0).left)
        }
    }

    @Test
    fun englishTextKeepsItsOwnDirectionInTheArabicUi() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_ar_latin", LanguageCode.AR, playerBridge = bridge) { session, store, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val bundle = store.loadSuperCategory("morning-adhkar")!!
            val items = bundle.categoryGroups.flatMap { it.adhkar }
            val dhikr = items.first { it.reference.trim().firstOrNull()?.let { c -> c in 'A'..'Z' } == true }
            val sentence = "Praise be to Allah."
            val screen = mutableStateOf("translation")
            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.AR) {
                    val uiState by store.state.collectAsState()
                    if (screen.value == "translation") {
                        AdhkarLatinText(
                            text = sentence,
                            variant = AdhkarLatinVariant.TRANSLATION,
                            fontSizeSp = 14f,
                            color = Color.Black,
                            backend = store.backend,
                        )
                    } else {
                        DhikrReaderScreen(
                            items = items,
                            initialDhikrId = dhikr.id,
                            superCategory = bundle.superCategory,
                            listId = "morning-adhkar",
                            isSavedList = false,
                            uiState = uiState,
                            playerState = PlayerUiState(),
                            store = store,
                            assetsRootDir = session.assetsDir,
                            onBack = {},
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            assertLeftToRightOnTheRightEdge(sentence)

            screen.value = "reader"
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("dhikr_instruction_toggle").performScrollTo().performClick()
            composeRule.waitForIdle()
            assertLeftToRightOnTheRightEdge(dhikr.reference.trim())
        }
    }

    @Test
    fun illustrationCacheIsBoundedBySizeAndTrimmable() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        AdhkarAssets.clearCaches()
        val root = tempFolder.newFolder("illustrations")
        val images = File(root, "adhkar-images").apply { mkdirs() }
        val card = Bitmap.createBitmap(900, 600, Bitmap.Config.ARGB_8888)
        val keys = (0 until 30).map { "card-$it" }
        keys.forEach { key ->
            File(images, "$key.png").outputStream().use { card.compress(Bitmap.CompressFormat.PNG, 100, it) }
            AdhkarAssets.loadIllustrationBitmapSync(context, key, root)
        }

        fun cached() = keys.count { AdhkarAssets.cachedIllustrationBitmap(context, it, root) != null }
        val held = cached()
        assertTrue("$held cards are held", held > 0 && held * 900L * 600L * 4L <= 32L * 1024L * 1024L)
        AdhkarAssets.trimMemory()
        assertEquals(0, cached())
    }

    @Test
    fun dhikrCardSpeaksItsCleanLabelOnTheClickableNode() {
        withHydratedAdhkarHarness("ui_card_a11y") { session, store, i18n, fontProvider ->
            val dhikr = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }
                .first { it.translation.isNotBlank() }
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme) {
                    DhikrListItemCard(
                        dhikr = dhikr,
                        index = 0,
                        backend = store.backend,
                        assetsRootDir = session.assetsDir,
                        isCurrent = false,
                        isPlaying = false,
                        showTranslation = false,
                        onClick = {},
                    )
                }
            }
            composeRule.waitForIdle()
            val label = store.backend.cardLabel(dhikr.arabic, dhikr.translation)
            val config = composeRule.onNode(hasClickAction()).fetchSemanticsNode().config
            assertEquals(Role.Button, config.getOrNull(SemanticsProperties.Role))
            assertEquals(listOf(label), config.getOrNull(SemanticsProperties.ContentDescription))
            composeRule.onAllNodes(hasContentDescription(label)).assertCountEquals(1)
        }
    }

    @Test
    fun cardNumbersStartAgainInEachSection() {
        withHydratedAdhkarHarness("ui_section_numbers") { _, store, i18n, _ ->
            val categories = store.state.value.allCategories
            val bundle = categories.firstNotNullOf { category ->
                store.loadSuperCategory(category.id)?.takeIf { it.categoryGroups.size > 1 }
            }
            fun rows(paired: Boolean) = buildCategoryDetailRows(
                groups = bundle.categoryGroups,
                isMultiCategory = true,
                usePairedRows = paired,
                strings = i18n.strings.value,
                superCategory = bundle.superCategory,
                allCategories = categories,
            )

            val single = rows(paired = false)
            assertEquals(
                bundle.categoryGroups.flatMap { it.adhkar.indices },
                single.filterIsInstance<DetailListRow.SingleCard>().map { it.displayIndex },
            )
            val paired = rows(paired = true)
            assertEquals(
                bundle.categoryGroups.flatMap { it.adhkar.indices },
                paired.filterIsInstance<DetailListRow.PairedCards>()
                    .flatMap { listOfNotNull(it.leftIndex, it.rightIndex) },
            )
            assertEquals(single.size, single.map { it.key }.toSet().size)
        }
    }

    @Test
    fun layoutSheetControlsAreNamedForScreenReaders() {
        withHydratedAdhkarHarness("ui_layout_a11y") { session, store, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme) {
                    val uiState by store.state.collectAsState()
                    AdhkarLayoutSheetContent(
                        settings = uiState.layoutSettings,
                        assetsRootDir = session.assetsDir,
                        onSettingsChange = { transform -> store.updateLayoutSettings(transform) },
                    )
                }
            }
            composeRule.waitForIdle()
            val strings = i18n.strings.value
            val step = store.state.value.layoutSettings.arabicFontStep
            val prefix = "${strings.get("sheets:adhkarLayout.arabicText")}, " +
                "${strings.get("sheets:adhkarLayout.fontSize")}, "
            for ((tag, size) in listOf("arabic_font_minus" to step - 1, "arabic_font_plus" to step + 1)) {
                val config = composeRule.onNodeWithTag(tag).fetchSemanticsNode().config
                assertEquals(Role.Button, config.getOrNull(SemanticsProperties.Role))
                assertEquals(
                    listOf(prefix + strings.formatNumber(size)),
                    config.getOrNull(SemanticsProperties.ContentDescription),
                )
            }
            assertEquals(
                LiveRegionMode.Polite,
                composeRule.onNodeWithTag("arabic_font_value").fetchSemanticsNode()
                    .config.getOrNull(SemanticsProperties.LiveRegion),
            )

            val toggle = composeRule.onNodeWithTag("toggle_show_transliteration")
            toggle.performScrollTo()
                .assertIsOn()
                .assertTextContains(strings.get("sheets:adhkarLayout.showTransliteration"))
            toggle.performClick()
            composeRule.waitForIdle()
            toggle.assertIsOff()
        }
    }

    @Test
    @Config(qualifiers = "w1280dp-h800dp-mdpi")
    fun tabletSheetsUseTheSharedMenuAndCard() {
        withHydratedAdhkarHarness("ui_tablet_sheets") { session, store, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val dhikr = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.first().adhkar.first()
            val copy = mutableStateOf(true)
            val layoutSettings = store.state.value.layoutSettings
            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme) {
                    if (copy.value) {
                        AdhkarCopyOptionsSheet(
                            dhikr = dhikr,
                            backend = store.backend,
                            onDismiss = {},
                            menuAnchor = MenuAnchorPoint(120f, 140f),
                        )
                    } else {
                        AdhkarLayoutSheet(
                            settings = layoutSettings,
                            assetsRootDir = session.assetsDir,
                            onSettingsChange = {},
                            onDismiss = {},
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            val menu = composeRule.onNodeWithTag("adaptive_sheet_tablet_menu")
                .assertIsDisplayed()
                .getUnclippedBoundsInRoot()
            assertEquals(340f, (menu.right - menu.left).value, 1f)
            assertEquals(120f, menu.left.value, 1f)
            assertEquals(164f, menu.top.value, 1f)

            copy.value = false
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adaptive_sheet_tablet_card").assertIsDisplayed()
        }
    }

    @Test
    fun quotedPassagesFollowTheMushafFontAndAllahHighlight() {
        withHydratedAdhkarHarness("ui_quran_look") { session, store, i18n, fontProvider ->
            runBlocking {
                session.repository.updatePreferences {
                    it.copy(mushafScript = MushafScript.INDO_PAK, allahNameHighlightColorKey = "gold")
                }
            }
            val context = ApplicationProvider.getApplicationContext<Context>()
            val dhikr = store.backend.getAdhkarByIds(listOf("75")).single()
            val passages = AdhkarQuranPassagesCache().apply { prefetchBlocking(listOf(dhikr.id), store.backend) }
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme) {
                    CompositionLocalProvider(LocalAdhkarQuranPassagesCache provides passages) {
                        AdhkarArabicText(
                            dhikrId = dhikr.id,
                            arabic = dhikr.arabic,
                            fontSizeSp = 18f,
                            backend = store.backend,
                            assetsRootDir = session.assetsDir,
                            labelsPassages = true,
                        )
                    }
                }
            }
            composeRule.waitForIdle()

            // Read aloud in the dhikr's own spelling.
            val quoted = dhikr.arabic.substringAfter('﴿').take(20)
            composeRule.onNode(hasContentDescription(quoted, substring = true)).assertExists()
            val gold = BayaanSemantic.AllahHighlight.Gold.light
            val texts = composeRule
                .onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true)
            val highlighted = texts.fetchSemanticsNodes().indices.map { texts[it] }.filter { node ->
                node.fetchSemanticsNode().config.getOrNull(QuranInk)?.spanStyles.orEmpty().any { it.item.color == gold }
            }
            assertTrue("The passage highlights the name of Allah", highlighted.isNotEmpty())
            val layouts = mutableListOf<TextLayoutResult>()
            highlighted.first().performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
            assertEquals(
                MushafFontLoader.loadMushafFontFamily(context, MushafScript.INDO_PAK, AppRewayahId.HAFS),
                layouts.single().layoutInput.style.fontFamily,
            )
        }
    }
}
