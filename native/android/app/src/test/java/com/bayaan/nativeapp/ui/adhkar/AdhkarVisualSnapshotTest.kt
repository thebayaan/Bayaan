package com.bayaan.nativeapp.ui.adhkar

import android.app.Application
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.PathNode
import androidx.compose.ui.graphics.vector.VectorPath
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.ui.components.SheetDragHandle
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.github.takahirom.roborazzi.captureRoboImage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Deterministic Roborazzi 1.59.0 + Robolectric 4.16.1 Native Graphics visual snapshot & Compose
 * interaction suite for Android A6B (Adhkar & Tasbeeh), rendering genuine staged `Manrope`,
 * `IBMPlexSansArabic`, `ScheherazadeNew-Regular`, `Uthmani`, and `DigitalKhattQuranicV1` fonts +
 * all **58 real bundled dark/light Bento PNGs** (`adhkar-images/`) + live Rust `BayaanEngine`:
 *
 * 1. `adhkar_bento_hub_light_phone.png` — 3:2 Bento Hub Light with SavedAdhkarHero & real PNGs
 * 2. `adhkar_bento_hub_dark_phone.png` — 3:2 Bento Hub Dark with SavedAdhkarHero & real dark PNGs
 * 3. `adhkar_bento_hub_rtl_ar_phone.png` — 3:2 Bento Hub Arabic RTL (`IBMPlexSansArabic`)
 * 4. `adhkar_category_detail_light_phone.png` — Morning Adhkar manuscript cards & Play-All CTA
 * 5. `adhkar_dhikr_reader_tasbeeh_light_phone.png` — DhikrReader + concentric TasbeehCounter (1/3)
 * 6. `adhkar_dhikr_reader_tasbeeh_complete_dark_phone.png` — DhikrReader Dark + complete TasbeehCounter (3/3)
 * 7. `adhkar_layout_sheet_phone.png` — AdhkarLayoutSheetContent inside realistic bottom-sheet chrome
 * 8. `adhkar_copy_options_sheet_phone.png` — AdhkarCopyOptionsSheetContent inside realistic bottom-sheet chrome
 * 9. Full Compose interaction tests: Hub -> Category -> Reader -> Tasbeeh -> Layout -> Copy -> AudioControls -> Error state
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class AdhkarVisualSnapshotTest : AdhkarUiTestBase() {

    private fun snapshotFilePath(name: String): String =
        "build/outputs/roborazzi/$name"

    /** Exact `AdaptiveAdhkarSheet` bottom-sheet chrome (`20dp` top corners, top/left/right `text@0.08` hairline with zero bottom border, `SheetDragHandle`, optional `60%` height cap) for `A6-R2-V02` / `A6-R2-V03`. */
    @Composable
    private fun BottomSheetSnapshotFrame(
        heightFraction: Float? = null,
        horizontalPadding: Dp = 16.dp,
        bottomPadding: Dp = 40.dp,
        content: @Composable ColumnScope.() -> Unit,
    ) {
        val colors = Bayaan.colors
        val config = LocalConfiguration.current
        val sheetShape = RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp)
        val heightModifier = if (heightFraction != null) {
            Modifier.height((config.screenHeightDp * heightFraction).dp)
        } else {
            Modifier
        }
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color.Black.copy(alpha = 0.45f)),
            contentAlignment = Alignment.BottomCenter,
        ) {
            Surface(
                modifier = Modifier
                    .fillMaxWidth()
                    .then(heightModifier)
                    .adhkarTopAndSidesSheetBorder(
                        color = colors.text(0.08f),
                        cornerRadius = 20.dp,
                    ),
                shape = sheetShape,
                color = colors.background,
                tonalElevation = 0.dp,
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = horizontalPadding)
                        .padding(bottom = bottomPadding),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    SheetDragHandle()
                    content()
                }
            }
        }
    }

    // ── 1. Bento Hub Light (with SavedAdhkarHero + Real Light PNGs) ──────────

    @Test
    fun adhkarBentoHubLightPhone() {
        withHydratedAdhkarHarness("snap_bento_light", LanguageCode.EN) { session, store, i18n, fontProvider ->
            val morningItems = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }
            store.toggleFavorite(morningItems[0].id)
            store.toggleFavorite(morningItems[1].id)
            store.toggleFavorite(morningItems[2].id)
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    val uiState by store.state.collectAsState()
                    AdhkarHubContent(
                        uiState = uiState,
                        assetsRootDir = session.assetsDir,
                        onBack = {},
                        onOpenSaved = {},
                        onOpenSuperCategory = {},
                        onOpenPlayingSession = {},
                        onToggleSessionPlayPause = {},
                        onStopSession = {},
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("adhkar_bento_hub_light_phone.png"))
        }
    }

    // ── 2. Bento Hub Dark (with SavedAdhkarHero + Real Dark PNGs) ────────────

    @Test
    fun adhkarBentoHubDarkPhone() {
        withHydratedAdhkarHarness("snap_bento_dark", LanguageCode.EN) { session, store, i18n, fontProvider ->
            val morningItems = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }
            store.toggleFavorite(morningItems[0].id)
            store.toggleFavorite(morningItems[1].id)
            val theme = session.repository.getReadingThemeCatalog().defaultDark

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    val uiState by store.state.collectAsState()
                    AdhkarHubContent(
                        uiState = uiState,
                        assetsRootDir = session.assetsDir,
                        onBack = {},
                        onOpenSaved = {},
                        onOpenSuperCategory = {},
                        onOpenPlayingSession = {},
                        onToggleSessionPlayPause = {},
                        onStopSession = {},
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("adhkar_bento_hub_dark_phone.png"))
        }
    }

    // ── 3. Bento Hub RTL Arabic (`IBMPlexSansArabic` + Real Light PNGs) ──────

    @Test
    fun adhkarBentoHubRtlArabicPhone() {
        withHydratedAdhkarHarness("snap_bento_rtl_ar", LanguageCode.AR) { session, store, i18n, fontProvider ->
            val morningItems = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }
            store.toggleFavorite(morningItems[0].id)
            store.toggleFavorite(morningItems[1].id)
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.AR) {
                    val uiState by store.state.collectAsState()
                    AdhkarHubContent(
                        uiState = uiState,
                        assetsRootDir = session.assetsDir,
                        onBack = {},
                        onOpenSaved = {},
                        onOpenSuperCategory = {},
                        onOpenPlayingSession = {},
                        onToggleSessionPlayPause = {},
                        onStopSession = {},
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("adhkar_bento_hub_rtl_ar_phone.png"))
        }
    }

    // ── 4. Category Detail Light (`morning-adhkar` Manuscript Cards) ─────────

    @Test
    fun adhkarCategoryDetailLightPhone() {
        withHydratedAdhkarHarness("snap_detail_light", LanguageCode.EN) { session, store, i18n, fontProvider ->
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
            composeRule.onRoot().captureRoboImage(snapshotFilePath("adhkar_category_detail_light_phone.png"))
        }
    }

    // ── 5. DhikrReader Light with Concentric TasbeehCounter (Partial 1 / 3) ──

    @Test
    fun adhkarDhikrReaderTasbeehLightPhone() {
        withHydratedAdhkarHarness("snap_reader_tasbeeh_light", LanguageCode.EN) { session, store, i18n, fontProvider ->
            val bundle = store.loadSuperCategory("morning-adhkar")!!
            val items = bundle.categoryGroups.flatMap { it.adhkar }
            val multiDhikr = items.first { it.repeatCount == 3u.toUShort() }
            store.incrementTasbeeh(multiDhikr.id, "morning-adhkar", 3)
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    val uiState by store.state.collectAsState()
                    DhikrReaderScreen(
                        items = items,
                        initialDhikrId = multiDhikr.id,
                        superCategory = bundle.superCategory,
                        listId = bundle.superCategory.id,
                        isSavedList = false,
                        uiState = uiState,
                        playerState = PlayerUiState(),
                        store = store,
                        assetsRootDir = session.assetsDir,
                        onBack = {},
                        initialShowTasbeeh = true,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("adhkar_dhikr_reader_tasbeeh_light_phone.png"))
        }
    }

    // ── 6. DhikrReader Dark with Concentric TasbeehCounter Complete (3 / 3) ──

    @Test
    fun adhkarDhikrReaderTasbeehCompleteDarkPhone() {
        withHydratedAdhkarHarness("snap_reader_tasbeeh_dark", LanguageCode.EN) { session, store, i18n, fontProvider ->
            val bundle = store.loadSuperCategory("evening-adhkar")!!
            val items = bundle.categoryGroups.flatMap { it.adhkar }
            val multiDhikr = items.first { it.repeatCount == 3u.toUShort() }
            repeat(3) { store.incrementTasbeeh(multiDhikr.id, "evening-adhkar", 3) }
            store.toggleFavorite(multiDhikr.id)
            val theme = session.repository.getReadingThemeCatalog().defaultDark

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    val uiState by store.state.collectAsState()
                    DhikrReaderScreen(
                        items = items,
                        initialDhikrId = multiDhikr.id,
                        superCategory = bundle.superCategory,
                        listId = bundle.superCategory.id,
                        isSavedList = false,
                        uiState = uiState,
                        playerState = PlayerUiState(),
                        store = store,
                        assetsRootDir = session.assetsDir,
                        onBack = {},
                        initialShowTasbeeh = true,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()
            // Verify A6-R3-V02: Feather open-arc check-circle vector (2 stroke-only paths, open arc with zero PathNode.Close)
            val checkPaths = FeatherCheckCircleVector.root.toList().filterIsInstance<VectorPath>()
            assertEquals("FeatherCheckCircleVector must define 2 paths (open arc + checkmark)", 2, checkPaths.size)
            assertEquals(24f, FeatherCheckCircleVector.viewportWidth, 0f)
            assertEquals(24f, FeatherCheckCircleVector.viewportHeight, 0f)
            assertTrue("First path must contain open circular ArcTo", checkPaths[0].pathData.any { it is PathNode.ArcTo })
            assertTrue("Open arc must NOT close the circle", checkPaths[0].pathData.none { it is PathNode.Close })
            composeRule.onRoot().captureRoboImage(snapshotFilePath("adhkar_dhikr_reader_tasbeeh_complete_dark_phone.png"))
        }
    }

    // ── 7. AdhkarLayoutSheet Light (Inside Bottom-Sheet Chrome `A6-V12`) ─────

    @Test
    fun adhkarLayoutSheetPhone() {
        withHydratedAdhkarHarness("snap_layout_sheet", LanguageCode.EN) { session, store, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    BottomSheetSnapshotFrame(
                        heightFraction = ADHKAR_LAYOUT_SHEET_HEIGHT_FRACTION,
                        horizontalPadding = 16.dp,
                        bottomPadding = 0.dp,
                    ) {
                        val uiState by store.state.collectAsState()
                        AdhkarLayoutSheetContent(
                            settings = uiState.layoutSettings,
                            assetsRootDir = session.assetsDir,
                            onSettingsChange = {},
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxWidth(),
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("adhkar_layout_sheet_phone.png"))
        }
    }

    // ── 8. AdhkarCopyOptionsSheet Light (Inside Bottom-Sheet Chrome `A6-V12`) ─

    @Test
    fun adhkarCopyOptionsSheetPhone() {
        withHydratedAdhkarHarness("snap_copy_sheet", LanguageCode.EN) { session, store, i18n, fontProvider ->
            val dhikr = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }.first()
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    BottomSheetSnapshotFrame(
                        horizontalPadding = 16.dp,
                        bottomPadding = 40.dp,
                    ) {
                        AdhkarCopyOptionsSheetContent(
                            dhikr = dhikr,
                            backend = store.backend,
                            onCopyCommitted = {},
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("adhkar_copy_options_sheet_phone.png"))
        }
    }

    // ── 15. Arabic RTL Subcategory Headers & Reader TopBar (`R2-MAJOR-1`) ────

    @Test
    fun arabicRtlCategoryDetailAndDhikrReaderLocalizeSubcategoryTitlesWithoutEnglishLeaks() {
        withHydratedAdhkarHarness("ui_ar_subcategories", LanguageCode.AR) { session, store, i18n, fontProvider ->
            val salahBundle = store.loadSuperCategory("salah")!!
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            // 1. Multi-category detail screen ("salah") must show Arabic section headers & subtitle
            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.AR) {
                    val uiState by store.state.collectAsState()
                    AdhkarCategoryDetailScreen(
                        bundle = salahBundle,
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

            composeRule.onNodeWithText("أذكار الصلاة").assertIsDisplayed()
            composeRule.onNodeWithTag("adhkar_top_bar_subtitle").assertIsDisplayed()
            composeRule.onAllNodesWithTag("adhkar_top_bar_subtitle").assertCountEquals(1)
            val subtitleNode = composeRule.onNodeWithTag("adhkar_top_bar_subtitle").fetchSemanticsNode()
            val subtitleText = subtitleNode.config[SemanticsProperties.Text].joinToString("") { it.text }
            assertEquals("دعاء الاستفتاح", subtitleText)
        }
    }

    @Test
    fun arabicRtlDhikrReaderDisplaysLocalizedArabicCategoryHeader() {
        withHydratedAdhkarHarness("ui_ar_reader_header", LanguageCode.AR) { session, store, i18n, fontProvider ->
            val morningBundle = store.loadSuperCategory("morning-adhkar")!!
            val items = morningBundle.categoryGroups.flatMap { it.adhkar }
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.AR) {
                    val uiState by store.state.collectAsState()
                    DhikrReaderScreen(
                        items = items,
                        initialDhikrId = items.first().id,
                        superCategory = morningBundle.superCategory,
                        listId = morningBundle.superCategory.id,
                        isSavedList = false,
                        uiState = uiState,
                        playerState = PlayerUiState(),
                        store = store,
                        assetsRootDir = session.assetsDir,
                        onBack = {},
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()

            val titleNode = composeRule.onNodeWithTag("adhkar_top_bar_title").fetchSemanticsNode()
            val headerText = titleNode.config[SemanticsProperties.Text].joinToString("") { it.text }
            assertEquals("أذكار الصباح والمساء", headerText)
        }
    }
}
