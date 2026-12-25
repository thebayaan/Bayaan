package com.bayaan.nativeapp.ui.adhkar

import android.app.Application
import android.content.Context
import android.graphics.Bitmap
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
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.MutableIntState
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.PathNode
import androidx.compose.ui.graphics.vector.VectorPath
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.style.ResolvedTextDirection
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAdhkarPlayAllItem
import com.bayaan.core.ffi.FfiAdhkarPlaybackMode
import com.bayaan.core.ffi.FfiAdhkarPlaybackSession
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.core.ffi.FfiHeroColorTheme
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.BayaanException
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId as AppRewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.MenuAnchorPoint
import com.bayaan.nativeapp.ui.components.SheetDragHandle
import com.bayaan.nativeapp.ui.home.HomeSession
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanSemantic
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.github.takahirom.roborazzi.captureRoboImage
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.runBlocking
import org.junit.After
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
class AdhkarVisualSnapshotTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createComposeRule()

    @After
    fun tearDown() {
        AdhkarSessionRuntime.clearForTesting()
    }

    private fun snapshotFilePath(name: String): String =
        "build/outputs/roborazzi/$name"

    private class CapturingPlayerBridge : PlayerBridge {
        private val _uiState = MutableStateFlow(PlayerUiState())
        override val uiState: StateFlow<PlayerUiState> = _uiState.asStateFlow()
        private val _miniPlayerState = MutableStateFlow(MiniPlayerState())
        override val miniPlayerState: StateFlow<MiniPlayerState> = _miniPlayerState.asStateFlow()
        private val _activeVerseKey = MutableStateFlow<VerseKey?>(null)
        override val activeVerseKey: StateFlow<VerseKey?> = _activeVerseKey.asStateFlow()
        val commands = mutableListOf<AudioCommand>()

        override fun dispatch(command: AudioCommand) {
            commands += command
        }
    }

    private fun withHydratedAdhkarHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        playerBridge: PlayerBridge = InMemoryPlayerBridge(),
        block: (
            session: StagedRustSession,
            store: AdhkarStore,
            i18n: BayaanLocalizationController,
            fontProvider: LocaleFontProvider,
        ) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        AdhkarAssets.clearCaches()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(testName),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            if (language != LanguageCode.EN) {
                runBlocking {
                    session.repository.updatePreferences { it.copy(language = language) }
                }
            }
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = language,
            )
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val store = AdhkarStore(
                backend = backend,
                playerBridge = playerBridge,
                clockMs = { 1_760_000_000_000L },
                ioDispatcher = Dispatchers.Unconfined,
            )
            runBlocking {
                store.hydrate(language = language, heroSeed = 42L)
            }

            // Guardrail: verify real bundled fonts & PNGs are staged on disk (never Roboto fallback).
            assertTrue(
                "ScheherazadeNew-Regular.ttf must exist in staged fonts",
                File(context.filesDir, "bayaan_data/fonts/ScheherazadeNew-Regular.ttf").isFile,
            )
            assertTrue(
                "morning-adhkar-light.png must exist in staged adhkar-images",
                File(session.assetsDir, "adhkar-images/morning-adhkar-light.png").isFile,
            )

            try {
                block(session, store, i18n, fontProvider)
            } finally {
                store.disposeUiMirror()
            }
        }
    }

    @Composable
    private fun AdhkarRepoShell(
        repository: BayaanRepository,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        themeSpec: ReadingThemeSpec,
        language: LanguageCode = LanguageCode.EN,
        content: @Composable () -> Unit,
    ) {
        val catalog = repository.getReadingThemeCatalog()
        CompositionLocalProvider(
            LocalBayaanRepository provides repository,
            LocalAdhkarSyncImageLoad provides true,
        ) {
            BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
                BayaanTheme(
                    readingTheme = themeSpec,
                    language = language,
                    themeCatalog = catalog,
                ) {
                    content()
                }
            }
        }
    }

    @Composable
    private fun AdhkarSnapshotShell(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        themeSpec: ReadingThemeSpec,
        language: LanguageCode = LanguageCode.EN,
        content: @Composable () -> Unit,
    ) {
        AdhkarRepoShell(
            repository = session.repository,
            i18n = i18n,
            fontProvider = fontProvider,
            themeSpec = themeSpec,
            language = language,
            content = content,
        )
    }

    private fun findStagedAdhkarJson(stagedAssetsDir: File): File =
        listOf(
            File(stagedAssetsDir, "data/adhkar.json"),
            File(stagedAssetsDir, "catalogs/adhkar.json"),
            File(stagedAssetsDir, "adhkar.json"),
        ).firstOrNull { it.isFile }
            ?: error("Staged adhkar.json not found under ${stagedAssetsDir.absolutePath}")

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

    // ── 9. Compose Interaction: Hub -> Category -> Reader -> Tasbeeh (`R1-MAJOR-5`) ─

    @Test
    fun adhkarScreenNavigationAndTasbeehCounterInteractionsPersistInUserDb() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_nav_tasbeeh", LanguageCode.EN, playerBridge = bridge) { session, store, i18n, fontProvider ->
            val morningItems = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }
            val multiDhikr = morningItems.first { it.repeatCount == 3u.toUShort() }
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    AdhkarScreen(
                        repository = session.repository,
                        playerBridge = bridge,
                        onNavigateBack = {},
                        backend = store.backend,
                        assetsRootDir = session.assetsDir,
                        ioDispatcher = Dispatchers.Unconfined,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()

            // 1. Hub -> click Morning Adhkar Bento card -> Category Detail opens
            composeRule.onNodeWithTag("adhkar_bento_card_morning-adhkar").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adhkar_category_detail_morning-adhkar").assertIsDisplayed()

            // 2. Category Detail -> scroll to multi-repeat dhikr card -> click -> Reader opens
            composeRule.onNodeWithTag("adhkar_detail_list")
                .performScrollToNode(hasTestTag("dhikr_list_card_${multiDhikr.id}"))
            composeRule.onNodeWithTag("dhikr_list_card_${multiDhikr.id}").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("dhikr_reader_screen").assertIsDisplayed()

            // 3. Open TasbeehCounter via repeat badge, assert zero `-1` button, tap to 3/3 Complete, then Reset
            composeRule.onNodeWithTag("dhikr_reader_repeat_badge").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("tasbeeh_counter").assertIsDisplayed()
            composeRule.onAllNodesWithTag("tasbeeh_decrement_button").assertCountEquals(0)

            repeat(3) {
                composeRule.onNodeWithTag("tasbeeh_tap_circle").performClick()
                composeRule.waitForIdle()
            }
            composeRule.onNodeWithText("Complete").assertIsDisplayed()
            val morningKey = store.countKeyFor(multiDhikr.id, "morning-adhkar")
            val completedSummary = store.backend.getAdhkarDailySummary(AdhkarLocalTime.now(System.currentTimeMillis()))
            assertEquals(3u, completedSummary.entries.firstOrNull { it.dhikrKey == morningKey }?.count)

            composeRule.onNodeWithTag("tasbeeh_reset_button").performClick()
            composeRule.waitForIdle()
            val resetSummary = store.backend.getAdhkarDailySummary(AdhkarLocalTime.now(System.currentTimeMillis()))
            assertEquals(0u, resetSummary.entries.firstOrNull { it.dhikrKey == morningKey }?.count ?: 0u)
        }
    }

    // ── 10. Compose Interaction: Layout Sheet Persistence (`R1-MAJOR-5`) ─────

    @Test
    fun adhkarLayoutSheetSteppersAndTogglesPersistCanonicalSchemaInUserDb() {
        withHydratedAdhkarHarness("ui_layout_sheet", LanguageCode.EN) { session, store, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    val uiState by store.state.collectAsState()
                    AdhkarLayoutSheetContent(
                        settings = uiState.layoutSettings,
                        assetsRootDir = session.assetsDir,
                        onSettingsChange = { transform -> store.updateLayoutSettings(transform) },
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("arabic_font_plus").performScrollTo().performClick()
            composeRule.onNodeWithTag("toggle_show_transliteration").performScrollTo().performClick()
            composeRule.waitForIdle()

            val persistedLayout = AdhkarLayoutSettingsPersistence.load(store.backend, LanguageCode.EN)
            assertEquals(6, persistedLayout.arabicFontStep)
            assertFalse(persistedLayout.showTransliteration)
            assertTrue(persistedLayout.showTranslation)
        }
    }

    // ── 11. Compose Interaction: Copy Options Sheet (`R1-MAJOR-5`) ───────────

    @Test
    fun adhkarCopyOptionsSheetBuildsExactRustCleanedPayload() {
        withHydratedAdhkarHarness("ui_copy_sheet", LanguageCode.EN) { session, store, i18n, fontProvider ->
            val dhikr = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }.first()
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            var copiedPayload = ""

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    AdhkarCopyOptionsSheetContent(
                        dhikr = dhikr,
                        backend = store.backend,
                        onCopyCommitted = { copiedPayload = it },
                    )
                }
            }
            composeRule.waitForIdle()
            // @ai-start
            composeRule.onNodeWithTag("copy_option_arabic").assertIsOn()
            composeRule.onNodeWithTag("copy_option_translation").assertIsOff()
            // @ai-end
            composeRule.onNodeWithTag("copy_option_translation").performClick()
            // @ai-start
            composeRule.onNodeWithTag("copy_option_translation").assertIsOn()
            // @ai-end
            composeRule.onNodeWithTag("copy_to_clipboard_button").performClick()
            composeRule.waitForIdle()

            val expectedArabic = store.backend.copyText(dhikr.arabic)
            val expectedTrans = store.backend.translationCopyText(dhikr.translation)
            assertEquals("$expectedArabic\n\n$expectedTrans", copiedPayload)
        }
    }

    // ── 12. Compose Interaction: Audio Controls & Per-Dhikr Repeat (`R1-MAJOR-5`) ─

    @Test
    fun adhkarAudioControlsReserveProgressRowAndIsolatePerDhikrRepeat() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_audio_controls", LanguageCode.EN, playerBridge = bridge) { session, store, i18n, fontProvider ->
            val bundle = store.loadSuperCategory("morning-adhkar")!!
            val items = bundle.categoryGroups.flatMap { it.adhkar }
            val dhikr = items.first()
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    val uiState by store.state.collectAsState()
                    DhikrReaderScreen(
                        items = items,
                        initialDhikrId = dhikr.id,
                        superCategory = bundle.superCategory,
                        listId = bundle.superCategory.id,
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
            composeRule.onNodeWithTag("adhkar_progress_row_${dhikr.id}").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithTag("adhkar_repeat_button").performScrollTo().performClick()
            composeRule.onNodeWithTag("adhkar_bookmark_button").performScrollTo().performClick()
            composeRule.onNodeWithTag("adhkar_card_play_button").performScrollTo().performClick()
            composeRule.waitForIdle()

            assertTrue("Bookmark tap must persist in Rust UserDb", store.backend.isFavoriteDhikr(dhikr.id))
            assertTrue("Play tap must dispatch StartAdhkarSession", bridge.commands.any { it is AudioCommand.StartAdhkarSession })
            assertTrue("Armed repeat must carry onto active card", store.isRepeatActive(bundle.superCategory.id, dhikr.id))
            assertFalse("Repeat must not bleed onto adjacent card", store.isRepeatActive(bundle.superCategory.id, items[1].id))
        }
    }

    // ── 13. Compose Interaction: Localized Hub Error State (`R1-MINOR-3` + `R3-MAJOR-1`) ────

    @Test
    fun adhkarHubRendersLocalizedErrorStateWhenLoadFails() {
        withHydratedAdhkarHarness("ui_hub_error", LanguageCode.EN) { session, _, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            var retryClicks = 0

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    AdhkarHubContent(
                        uiState = AdhkarUiState(
                            isLoaded = true,
                            hasLoadError = true,
                            errorMessage = "DatabaseNotOpen: adhkar.json",
                        ),
                        assetsRootDir = session.assetsDir,
                        onBack = {},
                        onOpenSaved = {},
                        onOpenSuperCategory = {},
                        onOpenPlayingSession = {},
                        onToggleSessionPlayPause = {},
                        onStopSession = {},
                        onRetry = { retryClicks += 1 },
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adhkar_hub_error").assertIsDisplayed()
            composeRule.onNodeWithText("Something went wrong").assertIsDisplayed()
            composeRule.onAllNodesWithText("DatabaseNotOpen", substring = true).assertCountEquals(0)
            composeRule.onNodeWithText("Retry").assertIsDisplayed()
            composeRule.onNodeWithTag("adhkar_hub_retry_button").performClick()
            composeRule.waitForIdle()
            assertEquals(1, retryClicks)
        }
    }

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

    // ── 16. Restored Paused Card Progress Bar (`R2-MAJOR-3`) ─────────────────

    @Test
    fun adhkarAudioControlsDisplaysSavedProgressWhenRestoredPausedOrBackgrounded() {
        withHydratedAdhkarHarness("ui_restored_progress", LanguageCode.EN) { session, store, i18n, fontProvider ->
            val morningBundle = store.loadSuperCategory("morning-adhkar")!!
            val dhikr = morningBundle.categoryGroups.flatMap { it.adhkar }.first()
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            val restoredSession = FfiAdhkarPlaybackSession(
                listId = "morning-adhkar",
                listTitle = "Morning",
                items = listOf(
                    FfiAdhkarPlayAllItem(
                        index = 0u,
                        dhikrId = dhikr.id,
                        categoryId = dhikr.categoryId,
                        audioFile = dhikr.audioFile,
                        remoteUrl = dhikr.audioUrl,
                        playable = true,
                        repeatCount = dhikr.repeatCount,
                        preview = "Ayat al-Kursi",
                    ),
                ),
                index = 0u,
                mode = FfiAdhkarPlaybackMode.ALL,
                loopSingle = false,
                status = FfiAdhkarPlaybackStatus.PAUSED,
                error = false,
                trackToken = 7uL,
                positionSec = 18.0,
                durationSec = 45.0,
                lastActiveAtMs = 1_760_000_000_000L,
            )

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    // Simulate cold-start idle player (`activeSource == null`) AND Quran takeover (`MAIN`)
                    AdhkarAudioControls(
                        dhikr = dhikr,
                        listId = "morning-adhkar",
                        session = restoredSession,
                        playerState = PlayerUiState(activeSource = AudioSourceKind.MAIN, positionMs = 0L, durationMs = 0L),
                        repeatSingle = false,
                        isBookmarked = false,
                        onPlayPause = {},
                        onToggleRepeat = {},
                        onSeekMs = {},
                        onCopy = {},
                        onToggleBookmark = {},
                        onShare = {},
                        onOpenLayout = {},
                    )
                }
            }
            composeRule.waitForIdle()

            val sliderNode = composeRule.onNodeWithTag("adhkar_progress_slider_${dhikr.id}").fetchSemanticsNode()
            val rangeInfo: ProgressBarRangeInfo = sliderNode.config[SemanticsProperties.ProgressBarRangeInfo]
            assertEquals(
                "Restored paused card progress bar must reflect saved 18s / 45s = 40% instead of 0%",
                0.40f,
                rangeInfo.current,
                0.02f,
            )
        }
    }

    // ── 17. Arabic RTL Hub Error Suppresses Raw English Exception (`R3-MAJOR-1`) ─

    @Test
    fun adhkarHubErrorStateInArabicRtlSuppressesRawEnglishExceptionAndDisplaysLocalizedRetry() {
        withHydratedAdhkarHarness("ui_hub_error_ar", LanguageCode.AR) { session, _, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            var retryClicks = 0

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.AR) {
                    AdhkarHubContent(
                        uiState = AdhkarUiState(
                            isLoaded = true,
                            hasLoadError = true,
                            errorMessage = "DatabaseNotOpen: adhkar.json",
                        ),
                        assetsRootDir = session.assetsDir,
                        onBack = {},
                        onOpenSaved = {},
                        onOpenSuperCategory = {},
                        onOpenPlayingSession = {},
                        onToggleSessionPlayPause = {},
                        onStopSession = {},
                        onRetry = { retryClicks += 1 },
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adhkar_hub_error").assertIsDisplayed()
            composeRule.onNodeWithText("حدث خطأ ما").assertIsDisplayed()
            composeRule.onNodeWithText("إعادة المحاولة").assertIsDisplayed()
            composeRule.onAllNodesWithText("DatabaseNotOpen", substring = true).assertCountEquals(0)
            composeRule.onAllNodesWithText("adhkar.json", substring = true).assertCountEquals(0)
            composeRule.onAllNodesWithText("Something went wrong", substring = true).assertCountEquals(0)
            composeRule.onAllNodesWithText("Retry", substring = true).assertCountEquals(0)

            composeRule.onNodeWithTag("adhkar_hub_retry_button").performClick()
            composeRule.waitForIdle()
            assertEquals(1, retryClicks)
        }
    }

    // ── 18. Phase 1 openFast -> Phase 2 isHydrated Auto-Recovery & Category Deep Link (`R3-MAJOR-1`) ─

    @Test
    fun phase1ColdLaunchRecoversAutomaticallyOnReloadAssetsDirAndConsumesCategoryDeepLink() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val stagedAssetsDir = StagedRustTestHarness.resolveStagedAssetsDir()
        StagedRustTestHarness.stageFontsIntoContext(context, stagedAssetsDir)
        AdhkarAssets.clearCaches()

        val phase1Dir = tempFolder.newFolder("ui_phase1_cat_assets")
        val docsDir = tempFolder.newFolder("ui_phase1_cat_docs")
        val userDbFile = File(docsDir, "bayaan_user.db")
        val rawEngine = BayaanEngine.openFast(
            assetsDir = phase1Dir.absolutePath,
            userDbPath = userDbFile.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        val nativeEngine = UniFfiBayaanNativeEngine(initialEngine = rawEngine, assetsRootDir = phase1Dir)
        val repository = RustBayaanRepository(
            nativeEngine = nativeEngine,
            documentsDir = docsDir,
            ioDispatcher = Dispatchers.Unconfined,
        )
        try {
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            val theme = repository.getReadingThemeCatalog().defaultLight
            val backend = RustAdhkarBackend { nativeEngine.engine }
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                AdhkarRepoShell(repository, i18n, fontProvider, theme, LanguageCode.EN) {
                    AdhkarScreen(
                        repository = repository,
                        playerBridge = playerBridge,
                        onNavigateBack = {},
                        initialCategoryId = "morning",
                        backend = backend,
                        assetsRootDir = stagedAssetsDir,
                        ioDispatcher = Dispatchers.Unconfined,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()

            // Phase 1 (`isHydrated == false`, adhkar.json not extracted yet):
            // Must stay loading, NEVER flash error screen, and NEVER drop pending category deep link.
            assertFalse(repository.isHydrated.value)
            composeRule.onNodeWithTag("adhkar_hub_loading").assertIsDisplayed()
            composeRule.onAllNodesWithTag("adhkar_hub_error").assertCountEquals(0)
            composeRule.onAllNodesWithTag("adhkar_category_detail_morning-adhkar").assertCountEquals(0)

            // Phase 2: AssetBootstrapManager extracts data/adhkar.json and calls reloadAssetsDir().
            val targetAdhkar = File(phase1Dir, "data/adhkar.json")
            targetAdhkar.parentFile?.mkdirs()
            findStagedAdhkarJson(stagedAssetsDir).copyTo(targetAdhkar, overwrite = true)
            nativeEngine.reloadAssetsDir(null)
            composeRule.waitForIdle()

            assertTrue(repository.isHydrated.value)
            composeRule.onAllNodesWithTag("adhkar_hub_error").assertCountEquals(0)
            composeRule.onNodeWithTag("adhkar_category_detail_morning-adhkar").assertIsDisplayed()
        } finally {
            runCatching { repository.close() }
            runCatching { nativeEngine.close() }
        }
    }

    // ── 19. Phase 1 openFast -> Phase 2 isHydrated Auto-Recovery & Saved Deep Link (`R3-MAJOR-1`) ─

    @Test
    fun phase1ColdLaunchRecoversAutomaticallyOnReloadAssetsDirAndConsumesSavedDeepLink() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val stagedAssetsDir = StagedRustTestHarness.resolveStagedAssetsDir()
        StagedRustTestHarness.stageFontsIntoContext(context, stagedAssetsDir)
        AdhkarAssets.clearCaches()

        val phase1Dir = tempFolder.newFolder("ui_phase1_saved_assets")
        val docsDir = tempFolder.newFolder("ui_phase1_saved_docs")
        val userDbFile = File(docsDir, "bayaan_user.db")
        val rawEngine = BayaanEngine.openFast(
            assetsDir = phase1Dir.absolutePath,
            userDbPath = userDbFile.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        // Pre-seed favorite dhikr #75 directly in Phase 1 WAL UserDb (matching RN v2 upgrade / pinned widget).
        rawEngine.toggleFavoriteDhikr("75", 1_760_000_000_000L)
        val nativeEngine = UniFfiBayaanNativeEngine(initialEngine = rawEngine, assetsRootDir = phase1Dir)
        val repository = RustBayaanRepository(
            nativeEngine = nativeEngine,
            documentsDir = docsDir,
            ioDispatcher = Dispatchers.Unconfined,
        )
        try {
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            val theme = repository.getReadingThemeCatalog().defaultLight
            val backend = RustAdhkarBackend { nativeEngine.engine }
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                AdhkarRepoShell(repository, i18n, fontProvider, theme, LanguageCode.EN) {
                    AdhkarScreen(
                        repository = repository,
                        playerBridge = playerBridge,
                        onNavigateBack = {},
                        openSavedInitially = true,
                        backend = backend,
                        assetsRootDir = stagedAssetsDir,
                        ioDispatcher = Dispatchers.Unconfined,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()

            // Phase 1 must NOT prematurely push an empty Saved screen while catalog is unhydrated.
            assertFalse(repository.isHydrated.value)
            composeRule.onNodeWithTag("adhkar_hub_loading").assertIsDisplayed()
            composeRule.onAllNodesWithTag("adhkar_hub_error").assertCountEquals(0)
            composeRule.onAllNodesWithTag("saved_adhkar_screen").assertCountEquals(0)

            // Phase 2 reloadAssetsDir() recovers and opens Saved Adhkar populated with dhikr #75.
            val targetAdhkar = File(phase1Dir, "data/adhkar.json")
            targetAdhkar.parentFile?.mkdirs()
            findStagedAdhkarJson(stagedAssetsDir).copyTo(targetAdhkar, overwrite = true)
            nativeEngine.reloadAssetsDir(null)
            composeRule.waitForIdle()

            assertTrue(repository.isHydrated.value)
            composeRule.onNodeWithTag("saved_adhkar_screen").assertIsDisplayed()
            composeRule.onNodeWithTag("dhikr_list_card_75").assertIsDisplayed()
        } finally {
            runCatching { repository.close() }
            runCatching { nativeEngine.close() }
        }
    }

    // ── 20. Post-Hydration Retry Recovery & External UserDataChanged Live Sync (`R3-MAJOR-1`) ─

    @Test
    fun postHydrationFailureRetryRecoversAndExternalUserDataChangedRefreshesLive() {
        withHydratedAdhkarHarness("ui_retry_userdata_sync", LanguageCode.EN) { session, store, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val playerBridge = InMemoryPlayerBridge()
            val failNextLoad = AtomicBoolean(true)
            val gatedBackend = object : AdhkarBackend by store.backend {
                override fun listSuperCategories(): List<FfiAdhkarSuperCategory> {
                    if (failNextLoad.get()) {
                        throw BayaanException.DatabaseNotOpen("adhkar.json")
                    }
                    return store.backend.listSuperCategories()
                }
            }

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    AdhkarScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onNavigateBack = {},
                        backend = gatedBackend,
                        assetsRootDir = session.assetsDir,
                        ioDispatcher = Dispatchers.Unconfined,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()

            // 1. Post-hydration failure shows strictly localized error + Retry button (never raw exception)
            composeRule.onNodeWithTag("adhkar_hub_error").assertIsDisplayed()
            composeRule.onNodeWithText("Something went wrong").assertIsDisplayed()
            composeRule.onAllNodesWithText("DatabaseNotOpen", substring = true).assertCountEquals(0)
            composeRule.onNodeWithTag("adhkar_hub_retry_button").assertIsDisplayed()

            // 2. Retry recovers cleanly to full Bento Hub
            failNextLoad.set(false)
            composeRule.onNodeWithTag("adhkar_hub_retry_button").performClick()
            composeRule.waitForIdle()
            composeRule.onAllNodesWithTag("adhkar_hub_error").assertCountEquals(0)
            composeRule.onNodeWithTag("adhkar_bento_card_morning-adhkar").assertIsDisplayed()
            composeRule.onAllNodesWithTag("saved_adhkar_hero").assertCountEquals(0)

            // 3. External Rust UserDb mutation emits FfiEngineEvent.UserDataChanged(ADHKAR) -> live UI refresh
            session.nativeEngine.engine.toggleFavoriteDhikr("75", System.currentTimeMillis())
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("saved_adhkar_hero").assertIsDisplayed()
        }
    }

    // ── 21. Category Detail Play All Opens Reader When Idle, Toggles In-Place When Active (`R3-MINOR-2`) ─

    @Test
    fun categoryDetailPlayAllFromIdlePushesDhikrReaderAndActiveToggleStaysInPlace() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_play_all_nav", LanguageCode.EN, playerBridge = bridge) { session, store, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    AdhkarScreen(
                        repository = session.repository,
                        playerBridge = bridge,
                        onNavigateBack = {},
                        initialCategoryId = "morning-adhkar",
                        backend = store.backend,
                        assetsRootDir = session.assetsDir,
                        ioDispatcher = Dispatchers.Unconfined,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adhkar_category_detail_morning-adhkar").assertIsDisplayed()

            // 1. Tapping Play All from idle starts session AND pushes DhikrReader at first playable dhikr
            composeRule.onNodeWithTag("adhkar_play_all_button").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            assertTrue(
                "Idle Play All must dispatch AudioCommand.StartAdhkarSession",
                bridge.commands.any { it is AudioCommand.StartAdhkarSession },
            )
            composeRule.onNodeWithTag("dhikr_reader_screen").assertIsDisplayed()

            // 2. Navigate back to Category Detail while session is active -> tapping Play All toggles in-place
            composeRule.onNodeWithTag("adhkar_back_button").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adhkar_category_detail_morning-adhkar").assertIsDisplayed()

            composeRule.onNodeWithTag("adhkar_play_all_button").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adhkar_category_detail_morning-adhkar").assertIsDisplayed()
            composeRule.onAllNodesWithTag("dhikr_reader_screen").assertCountEquals(0)
        }
    }

    // @ai-start
    private fun morningIds(store: AdhkarStore): List<String> =
        store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }.map { it.id }

    @Composable
    private fun ScreenUnderTest(
        session: StagedRustSession,
        store: AdhkarStore,
        bridge: PlayerBridge,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        backend: AdhkarBackend = store.backend,
        initialCategoryId: String? = null,
        initialDhikrId: String? = null,
        focusDhikrInList: Boolean = false,
    ) {
        val theme = session.repository.getReadingThemeCatalog().defaultLight
        AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
            AdhkarScreen(
                repository = session.repository,
                playerBridge = bridge,
                onNavigateBack = {},
                initialCategoryId = initialCategoryId,
                initialDhikrId = initialDhikrId,
                focusDhikrInList = focusDhikrInList,
                backend = backend,
                assetsRootDir = session.assetsDir,
                ioDispatcher = Dispatchers.Unconfined,
                modifier = Modifier.fillMaxSize(),
            )
        }
    }

    private fun clickTag(tag: String) {
        composeRule.onNodeWithTag(tag).performClick()
        composeRule.waitForIdle()
    }

    @Test
    fun backFromReaderKeepsListScrollAndReopenedCategoryStartsAtTop() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_scroll_kept", playerBridge = bridge) { session, store, i18n, fontProvider ->
            val ids = morningIds(store)
            composeRule.setContent { ScreenUnderTest(session, store, bridge, i18n, fontProvider) }
            composeRule.waitForIdle()
            clickTag("adhkar_bento_card_morning-adhkar")

            val late = "dhikr_list_card_${ids[ids.size - 3]}"
            composeRule.onNodeWithTag("adhkar_detail_list").performScrollToNode(hasTestTag(late))
            clickTag(late)
            composeRule.onNodeWithTag("dhikr_reader_screen").assertIsDisplayed()
            clickTag("adhkar_back_button")
            composeRule.onNodeWithTag(late).assertIsDisplayed()

            clickTag("adhkar_back_button")
            clickTag("adhkar_bento_card_morning-adhkar")
            composeRule.onNodeWithTag("dhikr_list_card_${ids[0]}").assertIsDisplayed()
        }
    }

    @Test
    fun dhikrUnsavedInTheReaderIsGoneFromTheSavedListOnBack() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_saved_back", playerBridge = bridge) { session, store, i18n, fontProvider ->
            val ids = morningIds(store).take(2)
            ids.forEach { session.nativeEngine.engine.toggleFavoriteDhikr(it, 1_760_000_000_000L) }
            var savedLoads = 0
            val counting = object : AdhkarBackend by store.backend {
                override fun getAdhkarByIds(ids: List<String>): List<FfiDhikrEntry> {
                    savedLoads += 1
                    return store.backend.getAdhkarByIds(ids)
                }
            }
            val restoration = StateRestorationTester(composeRule)
            restoration.setContent {
                ScreenUnderTest(
                    session, store, bridge, i18n, fontProvider,
                    backend = counting,
                    initialCategoryId = "saved",
                )
            }
            composeRule.waitForIdle()
            clickTag("dhikr_list_card_${ids[0]}")
            composeRule.onNodeWithTag("dhikr_reader_screen").assertIsDisplayed()
            composeRule.onNodeWithTag("adhkar_audio_controls_${ids[0]}").assertExists()
            session.nativeEngine.engine.toggleFavoriteDhikr(ids[0], 1_760_000_001_000L)
            composeRule.waitForIdle()

            // The restored reader still shows the dhikr that is no longer saved.
            restoration.emulateSavedInstanceStateRestore()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adhkar_audio_controls_${ids[0]}").assertExists()

            val loadsBeforeBack = savedLoads
            clickTag("adhkar_back_button")
            composeRule.onNodeWithTag("saved_adhkar_screen").assertIsDisplayed()
            assertEquals("Back must not load the list again", loadsBeforeBack, savedLoads)
            composeRule.onAllNodesWithTag("dhikr_list_card_${ids[0]}").assertCountEquals(0)
            composeRule.onNodeWithTag("dhikr_list_card_${ids[1]}").assertIsDisplayed()
        }
    }

    @Test
    fun openReaderSurvivesSavedInstanceStateRestoreWithoutRerunningTheDeepLink() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_restore", playerBridge = bridge) { session, store, i18n, fontProvider ->
            val ids = morningIds(store)
            val restoration = StateRestorationTester(composeRule)
            restoration.setContent {
                ScreenUnderTest(session, store, bridge, i18n, fontProvider, initialCategoryId = "morning-adhkar")
            }
            composeRule.waitForIdle()
            val late = ids[ids.size - 3]
            composeRule.onNodeWithTag("adhkar_detail_list")
                .performScrollToNode(hasTestTag("dhikr_list_card_$late"))
            clickTag("dhikr_list_card_$late")
            composeRule.onNodeWithTag("dhikr_reader_screen").assertIsDisplayed()

            restoration.emulateSavedInstanceStateRestore()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("dhikr_reader_screen").assertIsDisplayed()
            composeRule.onNodeWithTag("adhkar_audio_controls_$late").assertExists()
            clickTag("adhkar_back_button")
            composeRule.onNodeWithTag("adhkar_category_detail_morning-adhkar").assertIsDisplayed()
            composeRule.onNodeWithTag("dhikr_list_card_$late").assertIsDisplayed()
        }
    }

    @Test
    fun hubSessionPillOpensTheReaderAboveItsList() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_pill_back", playerBridge = bridge) { session, store, i18n, fontProvider ->
            store.pressPlayAll(listId = "morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            composeRule.setContent { ScreenUnderTest(session, store, bridge, i18n, fontProvider) }
            composeRule.waitForIdle()
            clickTag("adhkar_session_player")
            composeRule.onNodeWithTag("dhikr_reader_screen").assertIsDisplayed()
            clickTag("adhkar_back_button")
            composeRule.onNodeWithTag("adhkar_category_detail_morning-adhkar").assertIsDisplayed()
        }
    }

    @Test
    fun savedHeroUsesOneSeedPerProcess() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_hero_seed", playerBridge = bridge) { session, store, i18n, fontProvider ->
            val seeds = mutableListOf<Long>()
            val recording = object : AdhkarBackend by store.backend {
                override fun pickHeroTheme(sessionSeed: Long): FfiHeroColorTheme {
                    seeds += sessionSeed
                    return store.backend.pickHeroTheme(sessionSeed)
                }
            }
            val visit = mutableIntStateOf(0)
            composeRule.setContent {
                key(visit.intValue) {
                    ScreenUnderTest(session, store, bridge, i18n, fontProvider, backend = recording)
                }
            }
            composeRule.waitForIdle()
            val firstVisit = seeds.size
            visit.intValue = 1
            composeRule.waitForIdle()
            assertTrue(firstVisit > 0 && seeds.size > firstVisit)
            assertEquals(setOf(HomeSession.seed), seeds.toSet())
        }
    }

    @Test
    fun focusLinkOpensTheListAtTheDhikr() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_focus_link", playerBridge = bridge) { session, store, i18n, fontProvider ->
            val ids = morningIds(store)
            val late = ids[ids.size - 3]
            composeRule.setContent {
                ScreenUnderTest(
                    session, store, bridge, i18n, fontProvider,
                    initialCategoryId = "morning-adhkar",
                    initialDhikrId = late,
                    focusDhikrInList = true,
                )
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adhkar_category_detail_morning-adhkar").assertIsDisplayed()
            composeRule.onNodeWithTag("dhikr_list_card_$late").assertIsDisplayed()

            // A saved scroll position wins over the link when the reader closes.
            composeRule.onNodeWithTag("adhkar_detail_list")
                .performScrollToNode(hasTestTag("dhikr_list_card_${ids[0]}"))
            clickTag("dhikr_list_card_${ids[0]}")
            clickTag("adhkar_back_button")
            composeRule.onNodeWithTag("dhikr_list_card_${ids[0]}").assertIsDisplayed()
        }
    }

    @Test
    fun dhikrLinkWithoutFocusFlagOpensTheReader() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_reader_link", playerBridge = bridge) { session, store, i18n, fontProvider ->
            val late = morningIds(store).last()
            composeRule.setContent {
                ScreenUnderTest(
                    session, store, bridge, i18n, fontProvider,
                    initialCategoryId = "morning-adhkar",
                    initialDhikrId = late,
                )
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("dhikr_reader_screen").assertIsDisplayed()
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
    // @ai-end

    // @ai-start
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
    fun readerShowsNoPositionLineForASingleDhikr() {
        withHydratedAdhkarHarness("ui_single_position") { session, store, i18n, fontProvider ->
            val bundle = store.loadSuperCategory("morning-adhkar")!!
            val items = bundle.categoryGroups.flatMap { it.adhkar }
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val count = mutableIntStateOf(1)
            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme) {
                    val uiState by store.state.collectAsState()
                    key(count.intValue) {
                        DhikrReaderScreen(
                            items = items.take(count.intValue),
                            initialDhikrId = items.first().id,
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
            composeRule.onAllNodesWithTag("adhkar_top_bar_subtitle").assertCountEquals(0)
            count.intValue = 2
            composeRule.waitForIdle()
            composeRule.onAllNodesWithTag("adhkar_top_bar_subtitle").assertCountEquals(1)
        }
    }

    @Test
    fun readerCatchesUpAfterASwipeThatReturnsToItsPage() {
        withHydratedAdhkarHarness("ui_mid_swipe") { session, store, i18n, fontProvider ->
            val sessionIndex = mutableIntStateOf(0)
            showReaderInPlayAll(session, store, i18n, fontProvider, sessionIndex)
            composeRule.waitForIdle()
            val screen = composeRule.onNodeWithTag("dhikr_reader_screen")
            // At the page's edge, clear of the progress slider, which takes horizontal drags of its own.
            screen.performTouchInput {
                down(Offset(width - 4f, centerY))
                moveBy(Offset(-200f, 0f), 200)
                moveBy(Offset(40f, 0f), 500)
            }
            composeRule.waitForIdle()
            sessionIndex.intValue = 1
            composeRule.waitForIdle()
            screen.performTouchInput { up() }
            composeRule.waitForIdle()

            assertReaderPosition(i18n, current = 2, total = 3)
        }
    }

    @Test
    fun readerFollowsAgainAfterAFingerCatchesThePlayAllScroll() {
        withHydratedAdhkarHarness("ui_caught_scroll") { session, store, i18n, fontProvider ->
            val sessionIndex = mutableIntStateOf(0)
            showReaderInPlayAll(session, store, i18n, fontProvider, sessionIndex)
            composeRule.waitForIdle()
            composeRule.mainClock.autoAdvance = false
            sessionIndex.intValue = 1
            // Only a few frames, so the finger lands while the scroll is still on its way.
            repeat(4) { composeRule.mainClock.advanceTimeByFrame() }
            val screen = composeRule.onNodeWithTag("dhikr_reader_screen")
            screen.performTouchInput {
                down(Offset(4f, centerY))
                moveBy(Offset(width.toFloat(), 0f))
            }
            repeat(3) { composeRule.mainClock.advanceTimeByFrame() }
            screen.performTouchInput { up() }
            composeRule.mainClock.autoAdvance = true
            composeRule.waitForIdle()

            assertReaderPosition(i18n, current = 2, total = 3)
        }
    }

    /** The reader opened on the first of three dhikr, with a Play All session on [sessionIndex]. */
    private fun showReaderInPlayAll(
        session: StagedRustSession,
        store: AdhkarStore,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        sessionIndex: MutableIntState,
    ) {
        val bundle = store.loadSuperCategory("morning-adhkar")!!
        val items = bundle.categoryGroups.flatMap { it.adhkar }.take(3)
        val theme = session.repository.getReadingThemeCatalog().defaultLight
        val playAll = FfiAdhkarPlaybackSession(
            listId = "morning-adhkar",
            listTitle = "Morning",
            items = items.mapIndexed { index, dhikr ->
                FfiAdhkarPlayAllItem(
                    index = index.toUInt(),
                    dhikrId = dhikr.id,
                    categoryId = dhikr.categoryId,
                    audioFile = dhikr.audioFile,
                    remoteUrl = dhikr.audioUrl,
                    playable = true,
                    repeatCount = dhikr.repeatCount,
                    preview = "",
                )
            },
            index = 0u,
            mode = FfiAdhkarPlaybackMode.ALL,
            loopSingle = false,
            status = FfiAdhkarPlaybackStatus.PLAYING,
            error = false,
            trackToken = 1uL,
            positionSec = 0.0,
            durationSec = 0.0,
            lastActiveAtMs = 1_760_000_000_000L,
        )
        composeRule.setContent {
            AdhkarSnapshotShell(session, i18n, fontProvider, theme) {
                val uiState by store.state.collectAsState()
                DhikrReaderScreen(
                    items = items,
                    initialDhikrId = items.first().id,
                    superCategory = bundle.superCategory,
                    listId = "morning-adhkar",
                    isSavedList = false,
                    uiState = uiState.copy(session = playAll.copy(index = sessionIndex.intValue.toUInt())),
                    playerState = PlayerUiState(),
                    store = store,
                    assetsRootDir = session.assetsDir,
                    onBack = {},
                )
            }
        }
    }

    private fun assertReaderPosition(i18n: BayaanLocalizationController, current: Int, total: Int) {
        val strings = i18n.strings.value
        composeRule.onNodeWithTag("adhkar_top_bar_subtitle").assertTextEquals(
            strings.format(
                "home:adhkar.position",
                mapOf("current" to strings.formatNumber(current), "total" to strings.formatNumber(total)),
            ),
        )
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
                            settings = store.state.value.layoutSettings,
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
                        )
                    }
                }
            }
            composeRule.waitForIdle()

            val gold = BayaanSemantic.AllahHighlight.Gold.light
            val texts = composeRule
                .onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true)
            val highlighted = texts.fetchSemanticsNodes().indices.map { texts[it] }.filter { node ->
                node.fetchSemanticsNode().config[SemanticsProperties.Text]
                    .any { text -> text.spanStyles.any { it.item.color == gold } }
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
    // @ai-end
}
