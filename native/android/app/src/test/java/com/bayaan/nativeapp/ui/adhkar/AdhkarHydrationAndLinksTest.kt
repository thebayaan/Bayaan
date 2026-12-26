// @ai-generated
package com.bayaan.nativeapp.ui.adhkar

import android.app.Application
import android.content.Context
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.BayaanException
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Loading, errors, and links that open a list or a dhikr. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class AdhkarHydrationAndLinksTest : AdhkarUiTestBase() {

    private fun findStagedAdhkarJson(stagedAssetsDir: File): File =
        listOf(
            File(stagedAssetsDir, "data/adhkar.json"),
            File(stagedAssetsDir, "catalogs/adhkar.json"),
            File(stagedAssetsDir, "adhkar.json"),
        ).firstOrNull { it.isFile }
            ?: error("Staged adhkar.json not found under ${stagedAssetsDir.absolutePath}")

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
}
