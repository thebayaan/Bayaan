package com.bayaan.nativeapp.ui.reciters

import android.app.Application
import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiBrowseRecitersFilter
import com.bayaan.core.ffi.FfiReciterBrowseSortMode
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadCategory
import com.bayaan.core.ffi.FfiUserUploadType
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadEnqueuePolicy
import com.bayaan.nativeapp.data.download.DownloadWorkScheduler
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.uploads.UserUpload
import com.github.takahirom.roborazzi.captureRoboImage
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowLooper

/**
 * Deterministic Roborazzi 1.59.0 + Robolectric 4.16.1 Native Graphics visual snapshot & deep-link
 * verification suite for Android Browse Reciters & Reciter Profile (Light, Dark, Arabic RTL,
 * Phone flat solid `ReciterHeader`, Tablet pinned 448dp `TabletReciterHero` + table columns,
 * and `?t=<seconds>` deep-link seek verification).
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class RecitersVisualSnapshotTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun snapshotPath(name: String): String = "build/outputs/roborazzi/$name"

    private fun stageReciterImagesIntoContext(context: Context, assetsDir: File) {
        ReciterPortraitAssets.clearCache()
        val src = File(assetsDir, "reciter-images")
        if (!src.isDirectory) return
        val dst = File(context.filesDir, "bayaan_data/reciter-images").apply { mkdirs() }
        src.listFiles()?.forEach { file ->
            if (file.isFile && file.length() > 0L) {
                val target = File(dst, file.name)
                if (!target.isFile || target.length() != file.length()) {
                    file.copyTo(target, overwrite = true)
                }
            }
        }
    }

    private fun withHydratedHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        block: (StagedRustSession, BayaanLocalizationController, LocaleFontProvider) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        MushafFontLoader.clearCache()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(testName),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            stageReciterImagesIntoContext(context, session.assetsDir)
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
            block(session, i18n, fontProvider)
        }
    }

    @Composable
    private fun SnapshotShell(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        themeSpec: ReadingThemeSpec,
        language: LanguageCode = LanguageCode.EN,
        content: @Composable () -> Unit,
    ) {
        val catalog = session.repository.getReadingThemeCatalog()
        CompositionLocalProvider(
            LocalBayaanRepository provides session.repository,
            LocalReciterSyncImageLoad provides true,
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

    private class RecordingPlayerBridge : PlayerBridge {
        private val delegate = InMemoryPlayerBridge()
        val recordedCommands = mutableListOf<AudioCommand>()

        override val uiState: StateFlow<PlayerUiState> get() = delegate.uiState
        override val miniPlayerState: StateFlow<MiniPlayerState> get() = delegate.miniPlayerState
        override val activeVerseKey: StateFlow<VerseKey?> get() = delegate.activeVerseKey

        override fun dispatch(command: AudioCommand) {
            recordedCommands += command
            delegate.dispatch(command)
        }
    }

    @Test
    fun recitersBrowseLightPhone() {
        withHydratedHarness("reciters_browse_light") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val firstReciter = engine.listRecitersSortedByName(false).first()
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    RecitersScreen(
                        repository = session.repository,
                        onOpenReciter = {},
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(firstReciter.name, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("reciters_browse_light.png"))
        }
    }

    @Test
    fun recitersBrowseDarkPhone() {
        withHydratedHarness("reciters_browse_dark") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val firstReciter = engine.listRecitersSortedByName(false).first()
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("dark-default") ?: catalog.defaultDark

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    RecitersScreen(
                        repository = session.repository,
                        onOpenReciter = {},
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(firstReciter.name, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("reciters_browse_dark.png"))
        }
    }

    @Test
    fun recitersBrowseArabicRtlPhone() {
        withHydratedHarness("reciters_browse_rtl_ar", language = LanguageCode.AR) { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val firstArabic = engine.listRecitersSortedByName(true).first()
            val expectedName = firstArabic.nameArabic ?: firstArabic.name
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec, language = LanguageCode.AR) {
                    RecitersScreen(
                        repository = session.repository,
                        onOpenReciter = {},
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(expectedName, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("reciters_browse_rtl_ar.png"))
        }
    }

    @Test
    fun reciterProfilePhoneFlatHeaderLightDarkAndRtl() {
        withHydratedHarness("reciter_profile_light") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val targetReciter = engine.listRecitersSortedByName(false).first { it.rewayat.isNotEmpty() }
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    ReciterDetailScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        reciterId = targetReciter.id,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(targetReciter.name, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("reciter_profile_phone_light.png"))
        }
    }

    @Test
    fun reciterProfilePhoneDark() {
        withHydratedHarness("reciter_profile_dark") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val targetReciter = engine.listRecitersSortedByName(false).first { it.rewayat.isNotEmpty() }
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("dark-default") ?: catalog.defaultDark
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    ReciterDetailScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        reciterId = targetReciter.id,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(targetReciter.name, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("reciter_profile_phone_dark.png"))
        }
    }

    @Test
    fun reciterProfilePhoneArabicRtl() {
        withHydratedHarness("reciter_profile_rtl_ar", language = LanguageCode.AR) { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val targetReciter = engine.listRecitersSortedByName(true).first { it.rewayat.isNotEmpty() }
            val expectedName = targetReciter.nameArabic ?: targetReciter.name
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec, language = LanguageCode.AR) {
                    ReciterDetailScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        reciterId = targetReciter.id,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(expectedName, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("reciter_profile_phone_rtl_ar.png"))
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun reciterProfileTabletPinnedHeroSplit() {
        withHydratedHarness("reciter_profile_tablet_split") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val targetReciter = engine.listRecitersSortedByName(false).first { it.rewayat.isNotEmpty() }
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    ReciterDetailScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        reciterId = targetReciter.id,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(targetReciter.name, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("reciter_profile_tablet_split.png"))
        }
    }

    @Test
    fun reciterProfileDeepLinkTimestampDispatchesLoadQueueAndSeekTo() {
        withHydratedHarness("reciter_deeplink_seek") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val targetReciter = engine.listRecitersSortedByName(false).first { rec ->
                rec.rewayat.any { stream -> stream.surahList.any { it.toInt() == 1 } }
            }
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val recordingBridge = RecordingPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    ReciterDetailScreen(
                        repository = session.repository,
                        playerBridge = recordingBridge,
                        reciterId = targetReciter.slug,
                        onBack = {},
                        initialSurahId = 1,
                        initialStartSeconds = 42,
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(targetReciter.name, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.waitForIdle()
                recordingBridge.recordedCommands.any { it is AudioCommand.SeekTo }
            }

            val loadCmd = recordingBridge.recordedCommands.filterIsInstance<AudioCommand.LoadQueue>().first()
            val seekCmd = recordingBridge.recordedCommands.filterIsInstance<AudioCommand.SeekTo>().first()
            // @ai-start
            assertEquals("A recitation link queues only the linked surah", 1, loadCmd.tracks.size)
            assertEquals(0, loadCmd.startIndex)
            // @ai-end
            assertEquals(1, loadCmd.tracks[loadCmd.startIndex].surah)
            assertEquals(42_000L, seekCmd.positionMs)
        }
    }

    // ── Behavioral Parity Tests (R2 Remediation) ──────────────────────────────

    @Test
    fun recitersScreenInitialStudentOnlyResolvesTeacherAndFiltersToStudent() {
        withHydratedHarness("reciters_behav_initial_student_warsh") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight

            // Resolve canonical Warsh reciters from Rust so warshReciter is guaranteed index 0 in the grid
            val ts = engine.resolveRewayatInput("Warsh")
            assertNotNull("Rust must resolve 'Warsh' to canonical teacher/student", ts)
            val warshFiltered = engine.browseReciters(
                filter = FfiBrowseRecitersFilter(
                    surahId = null,
                    query = null,
                    teacher = ts!!.teacher,
                    student = ts.student,
                    styles = emptyList(),
                    rewayatChipKeys = emptyList(),
                    sortBy = FfiReciterBrowseSortMode.ALPHABETICAL,
                ),
                arabic = false,
                cancel = null,
            )
            assertTrue("Expected >= 1 Warsh reciter from Rust", warshFiltered.isNotEmpty())
            val warshReciter = warshFiltered.first()
            val warshIds = warshFiltered.map { it.id }.toSet()
            val hafsOnlyReciter = engine.listRecitersSortedByName(false).first { rec ->
                rec.rewayat.isNotEmpty() && rec.id !in warshIds
            }

            var openedReciterId: String? = null
            var openedRewayatId: String? = null

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    RecitersScreen(
                        repository = session.repository,
                        onOpenReciter = { id -> openedReciterId = id },
                        onOpenReciterWithRewayah = { id, rw ->
                            openedReciterId = id
                            openedRewayatId = rw
                        },
                        initialTeacher = null,
                        initialStudent = "Warsh",
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            // B-04: initialStudent-only ("Warsh") resolves teacher ("Nafi'") in Rust before querying
            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(warshReciter.name, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()

            // Search for the Hafs-only reciter -> must NOT appear under Warsh student filter!
            composeRule.onNodeWithTag("reciters_search_input").performTextReplacement(hafsOnlyReciter.name)
            composeRule.waitForIdle()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodes(hasText(warshReciter.name, substring = true) and !hasSetTextAction())
                    .fetchSemanticsNodes().isEmpty()
            }
            assertTrue(
                "Hafs-only reciter '${hafsOnlyReciter.name}' must be excluded when initialStudent=Warsh (B-04)",
                composeRule.onAllNodes(hasText(hafsOnlyReciter.name, substring = true) and !hasSetTextAction())
                    .fetchSemanticsNodes().isEmpty(),
            )

            // M-02: Search for the Warsh reciter and tap -> forwards matching Warsh rewayatId & persists pref!
            composeRule.onNodeWithTag("reciters_search_input").performTextReplacement(warshReciter.name)
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodes(hasText(warshReciter.name, substring = true) and !hasSetTextAction())
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.onAllNodes(hasText(warshReciter.name, substring = true) and !hasSetTextAction())[0].performClick()
            composeRule.waitForIdle()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                ShadowLooper.idleMainLooper()
                openedReciterId == warshReciter.id && openedRewayatId != null
            }
            assertEquals(warshReciter.id, openedReciterId)
            assertNotNull("Filtered navigation must forward matching Warsh rewayatId (M-02)", openedRewayatId)
            assertEquals(
                "Filtered navigation must persist reciterPreferences:<id> in Rust UserDb (M-02)",
                openedRewayatId,
                // @ai-start
                engine.getPreference("reciterPreferences:${warshReciter.id}"),
                // @ai-end
            )
        }
    }

    @Test
    fun reciterDetailSearchStartsHiddenAndTogglesViaTopBarSearchButton() {
        withHydratedHarness("reciter_behav_search_toggle") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val targetReciter = engine.listRecitersSortedByName(false).first { rec ->
                rec.rewayat.any { stream -> stream.surahList.any { it.toInt() == 18 } }
            }
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    ReciterDetailScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        reciterId = targetReciter.id,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(targetReciter.name, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()

            // A5B-V03: Inline search bar must be HIDDEN by default on phone
            assertTrue(
                "Inline search bar must be hidden by default until top-bar Search button is tapped (A5B-V03)",
                composeRule.onAllNodesWithTag("reciter_profile_search_input")
                    .fetchSemanticsNodes().isEmpty(),
            )
            assertEquals(
                1,
                composeRule.onAllNodesWithTag("reciter_profile_search_button")
                    .fetchSemanticsNodes().size,
            )

            // Tap top-bar Search icon -> reveals inline search bar and filters surahs via Rust
            composeRule.onNodeWithTag("reciter_profile_search_button").performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodesWithTag("reciter_profile_search_input")
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.onNodeWithTag("reciter_profile_search_input").performTextReplacement("kahf")
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodesWithText("Al-Kahf", substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
        }
    }

    @Test
    fun reciterDetailPlayAllHonorsVisibleDescSortOrder() {
        withHydratedHarness("reciter_behav_playall_desc") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val targetReciter = engine.listRecitersSortedByName(false).first { rec ->
                rec.rewayat.any { stream ->
                    stream.surahList.any { it.toInt() == 1 } && stream.surahList.any { it.toInt() == 114 }
                }
            }
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val recordingBridge = RecordingPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    ReciterDetailScreen(
                        repository = session.repository,
                        playerBridge = recordingBridge,
                        reciterId = targetReciter.id,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText("Al-Fatihah", substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }

            val surah114Name = engine.surah(114u).name
            // Switch visible surah sort to DESC (114 down to 1) then tap Play
            composeRule.onNodeWithTag("surah_sort_desc").performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodesWithText(surah114Name, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.onNodeWithText("Play all").performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                recordingBridge.recordedCommands.any { it is AudioCommand.LoadQueue }
            }
            val loadCmd = recordingBridge.recordedCommands.filterIsInstance<AudioCommand.LoadQueue>().first()
            assertEquals(
                "playAll(shuffle=false) must honor visible DESC sort order (Surah 114 first, M-06)",
                114,
                loadCmd.tracks.first().surah,
            )
            assertFalse(loadCmd.tracks.isEmpty())
        }
    }

    // ── Round 3 Behavioral Parity Tests (R2-M1, R2-M3, R2-m1, R2-m2, R2-m5) ───

    @Test
    fun reciterDetailDownloadDeleteClearsBadgeAndAllowsRedownload() {
        withHydratedHarness("reciter_behav_dl_delete_redl") { session, i18n, fontProvider ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val engine = session.nativeEngine.engine
            val targetReciter = engine.listRecitersSortedByName(false).first { rec ->
                rec.rewayat.any { stream ->
                    stream.surahList.size >= 2 && stream.surahList.any { it.toInt() == 1 }
                }
            }
            val targetStream = engine.sortReciterRewayatForProfile(targetReciter.id).first { stream ->
                stream.surahList.size >= 2 && stream.surahList.any { it.toInt() == 1 }
            }

            val enqueuedSpecs = CopyOnWriteArrayList<DownloadSpec>()
            val scheduler = object : DownloadWorkScheduler {
                override fun enqueue(
                    spec: DownloadSpec,
                    title: String,
                    requireUnmetered: Boolean,
                    initialDelayMs: Long,
                    policy: DownloadEnqueuePolicy,
                    subtitle: String,
                ) {
                    enqueuedSpecs += spec
                }

                override fun cancel(taskId: String) = Unit
            }

            BayaanDownloadExecutor(
                engineProvider = { engine },
                documentsDir = context.filesDir,
                cachesDir = context.cacheDir,
                scheduler = scheduler,
                okHttpClient = OkHttpClient(),
                engineEvents = session.nativeEngine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
            ).use { executor ->
                // Complete Surah 1 in Rust so BOTH UserDb and executor.tasks hold DownloadState.COMPLETED
                val plan = engine.downloadPlanSurah(
                    reciterId = targetReciter.id,
                    rewayatId = targetStream.id,
                    surah = 1u,
                    docsDir = context.filesDir.absolutePath,
                )
                val spec = plan.specs.first()
                engine.downloadEnqueue(spec)
                val payload = "BAYAAN-RECITER-SURAH-001-BYTES".toByteArray(Charsets.UTF_8)
                val partFile = File(spec.partPath).apply {
                    parentFile?.mkdirs()
                    writeBytes(payload)
                }
                engine.downloadOnCompleted(spec.taskId, payload.size.toULong())
                val finalFile = File(spec.finalPath).apply { parentFile?.mkdirs() }
                if (partFile.exists()) partFile.renameTo(finalFile)
                executor.refreshFromRust()

                assertEquals(DownloadState.COMPLETED, executor.tasks.value[spec.taskId]?.state)

                val catalog = session.repository.getReadingThemeCatalog()
                val themeSpec = catalog.byId("default") ?: catalog.defaultLight
                val playerBridge = InMemoryPlayerBridge()

                composeRule.setContent {
                    SnapshotShell(session, i18n, fontProvider, themeSpec) {
                        ReciterDetailScreen(
                            repository = session.repository,
                            playerBridge = playerBridge,
                            reciterId = targetReciter.id,
                            initialRewayatId = targetStream.id,
                            onBack = {},
                            engine = engine,
                            downloadExecutor = executor,
                        )
                    }
                }

                val downloadedBadge = i18n.strings.value.get("common:status.downloaded")
                val removeLabel = i18n.strings.value.get("sheets:downloadOptions.removeTitle")
                val downloadLabel = i18n.strings.value.get("common:actions.download")

                composeRule.waitUntil(timeoutMillis = 10_000L) {
                    composeRule.onAllNodesWithText("1. Al-Fatihah").fetchSemanticsNodes().isNotEmpty() &&
                        composeRule.onAllNodesWithContentDescription(downloadedBadge, substring = true)
                            .fetchSemanticsNodes().isNotEmpty()
                }

                // Long-press Surah 1 -> delete download -> row badge clears despite stale COMPLETED executor task (R2-M1)
                composeRule.onNodeWithText("1. Al-Fatihah").performTouchInput { longClick() }
                composeRule.waitUntil(timeoutMillis = 20_000L) {
                    composeRule.onAllNodesWithTag("surah_option_download_or_remove")
                        .fetchSemanticsNodes().isNotEmpty()
                }
                composeRule.onNodeWithTag("surah_option_download_or_remove").assertTextContains(removeLabel)
                composeRule.onNodeWithTag("surah_option_download_or_remove").performClick()

                // @ai-start
                // The file is removed only after a confirmation; Cancel keeps it.
                val removeMessage = i18n.strings.value.get("sheets:downloadOptions.removeMessage")
                composeRule.waitUntil(timeoutMillis = 20_000L) {
                    composeRule.onAllNodesWithText(removeMessage).fetchSemanticsNodes().isNotEmpty()
                }
                assertTrue(finalFile.exists())
                composeRule.onNodeWithText(i18n.strings.value.get("common:actions.cancel")).performClick()
                composeRule.waitForIdle()
                assertTrue(composeRule.onAllNodesWithText(removeMessage).fetchSemanticsNodes().isEmpty())
                assertTrue(finalFile.exists())
                composeRule.onNodeWithText("1. Al-Fatihah").performTouchInput { longClick() }
                composeRule.waitUntil(timeoutMillis = 20_000L) {
                    composeRule.onAllNodesWithTag("surah_option_download_or_remove")
                        .fetchSemanticsNodes().isNotEmpty()
                }
                composeRule.onNodeWithTag("surah_option_download_or_remove").performClick()
                composeRule.waitUntil(timeoutMillis = 20_000L) {
                    composeRule.onAllNodesWithText(removeMessage).fetchSemanticsNodes().isNotEmpty()
                }
                composeRule.onNodeWithText(i18n.strings.value.get("common:actions.remove")).performClick()
                // @ai-end

                composeRule.waitUntil(timeoutMillis = 20_000L) {
                    engine.downloadsForReciterSorted(targetReciter.id).none {
                        it.surahNumber.toInt() == 1 && it.rewayatId == targetStream.id
                    } &&
                        composeRule.onAllNodesWithTag("surah_option_download_or_remove")
                            .fetchSemanticsNodes().isEmpty() &&
                        composeRule.onAllNodesWithContentDescription(downloadedBadge, substring = true)
                            .fetchSemanticsNodes().isEmpty()
                }
                assertEquals(DownloadState.COMPLETED, executor.tasks.value[spec.taskId]?.state)
                assertFalse(finalFile.exists())

                // Re-open Surah 1 options -> must show "Download" and enqueue via executor (R2-M1)
                composeRule.onNodeWithText("1. Al-Fatihah").performTouchInput { longClick() }
                composeRule.waitUntil(timeoutMillis = 20_000L) {
                    composeRule.onAllNodesWithTag("surah_option_download_or_remove")
                        .fetchSemanticsNodes().isNotEmpty()
                }
                composeRule.onNodeWithTag("surah_option_download_or_remove").assertTextContains(downloadLabel)
                composeRule.onNodeWithTag("surah_option_download_or_remove").performClick()

                composeRule.waitUntil(timeoutMillis = 20_000L) {
                    enqueuedSpecs.any { it.taskId == spec.taskId }
                }
                assertTrue(
                    "Deleted surah on ReciterDetailScreen must re-enqueue on Download click (R2-M1)",
                    enqueuedSpecs.any { it.taskId == spec.taskId },
                )
            }
        }
    }

    @Test
    fun reciterDetailPlayAllShuffleLoadsCanonicalOrderAndRustUnshuffleRestoresIt() {
        withHydratedHarness("reciter_behav_shuffle_unshuffle") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val targetReciter = engine.listRecitersSortedByName(false).first { rec ->
                rec.rewayat.any { stream ->
                    stream.surahList.size >= 4 && stream.surahList.any { it.toInt() == 1 }
                }
            }
            val targetStream = engine.sortReciterRewayatForProfile(targetReciter.id).first { stream ->
                stream.surahList.size >= 4 && stream.surahList.any { it.toInt() == 1 }
            }
            val canonicalOrder = targetStream.surahList.map { it.toInt() }.sorted()
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val recordingBridge = RecordingPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    ReciterDetailScreen(
                        repository = session.repository,
                        playerBridge = recordingBridge,
                        reciterId = targetReciter.id,
                        initialRewayatId = targetStream.id,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText("Al-Fatihah", substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }

            val shuffleLabel = i18n.strings.value.get("common:actions.shuffle")
            composeRule.onNodeWithText(shuffleLabel).performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                recordingBridge.recordedCommands.any { it is AudioCommand.ShuffleQueue }
            }

            val loadCmd = recordingBridge.recordedCommands.filterIsInstance<AudioCommand.LoadQueue>().first()
            assertEquals(
                "ReciterDetail Shuffle must load canonical unshuffled order so Rust original_order stays intact (R2-M3)",
                canonicalOrder,
                loadCmd.tracks.map { it.surah },
            )
            assertTrue(loadCmd.startIndex in loadCmd.tracks.indices)

            // Drive live Rust PlaybackQueue: LoadQueue -> ShuffleQueue -> UnshuffleQueue
            session.nativeEngine.audioUnifiedDispatch(loadCmd)
            session.nativeEngine.audioUnifiedDispatch(
                AudioCommand.ShuffleQueue(source = AudioSourceKind.MAIN, seed = 42L),
            )
            val shuffledSnap = session.nativeEngine.audioQueueSnapshot(AudioSourceKind.MAIN)
            assertTrue("Rust queue must report shuffled=true", shuffledSnap.shuffled)
            assertEquals(canonicalOrder.size, shuffledSnap.tracks.size)

            session.nativeEngine.audioUnifiedDispatch(
                AudioCommand.UnshuffleQueue(source = AudioSourceKind.MAIN),
            )
            val unshuffledSnap = session.nativeEngine.audioQueueSnapshot(AudioSourceKind.MAIN)
            assertFalse("Rust queue must report shuffled=false after UnshuffleQueue", unshuffledSnap.shuffled)
            assertEquals(
                "Rust UnshuffleQueue must losslessly restore canonical reciter order (R2-M3)",
                canonicalOrder,
                unshuffledSnap.tracks.map { it.surah?.toInt() },
            )
        }
    }

    @Test
    fun reciterDetailMultiRewayahTabSwitchPersistsPreferenceAndSwitchesStream() {
        withHydratedHarness("reciter_behav_rewayah_switch") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val enStrings = i18n.strings.value
            val pair = engine.listRecitersSortedByName(false).firstNotNullOfOrNull { rec ->
                val sorted = engine.sortReciterRewayatForProfile(rec.id)
                if (sorted.size >= 2) {
                    val label0 = localizedRewayahTabLabel(sorted[0], engine, enStrings)
                    val label1 = localizedRewayahTabLabel(sorted[1], engine, enStrings)
                    if (label0 != label1 && sorted[1].surahList.isNotEmpty()) {
                        Triple(rec, sorted, label1)
                    } else {
                        null
                    }
                } else {
                    null
                }
            }
            assertNotNull("Expected >= 1 multi-rewayah reciter with distinct tab labels", pair)
            val (reciter, streams, secondTabLabel) = pair!!
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val recordingBridge = RecordingPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    ReciterDetailScreen(
                        repository = session.repository,
                        playerBridge = recordingBridge,
                        reciterId = reciter.id,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(secondTabLabel).fetchSemanticsNodes().isNotEmpty()
            }

            composeRule.onNodeWithText(secondTabLabel).performClick()
            composeRule.waitUntil(timeoutMillis = 15_000L) {
                engine.getPreference("reciterPreferences:${reciter.id}") == streams[1].id
            }
            assertEquals(streams[1].id, engine.getPreference("reciterPreferences:${reciter.id}"))

            // Verify Play All now builds tracks from streams[1]
            val playAllLabel = enStrings.get("player:reciterProfile.playAll")
            composeRule.onNodeWithText(playAllLabel).performClick()
            composeRule.waitUntil(timeoutMillis = 15_000L) {
                recordingBridge.recordedCommands.any { it is AudioCommand.LoadQueue }
            }
            val loadCmd = recordingBridge.recordedCommands.filterIsInstance<AudioCommand.LoadQueue>().first()
            assertEquals(streams[1].id, loadCmd.tracks.first().rewayahId)
        }
    }

    @Test
    fun reciterDetailUploadsTabHidesSortPillsTogglesViewPlaysUploadAndOpensEditDetails() {
        withHydratedHarness("reciter_behav_uploads_tab") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val enStrings = i18n.strings.value
            val targetReciter = engine.listRecitersSortedByName(false).first { it.rewayat.isNotEmpty() }
            val audioFile = File(tempFolder.newFolder("reciter_upload_audio"), "custom_tilawah.mp3").apply {
                writeBytes("FAKE-MP3-HEADER-DATA".toByteArray(Charsets.UTF_8))
            }
            val seededUpload = FfiUserUpload(
                id = "upload-test-001",
                localPath = audioFile.absolutePath,
                originalFilename = audioFile.name,
                title = "My Custom Tilawah",
                reciterId = targetReciter.id,
                customReciterId = null,
                surahNumber = null,
                startVerse = null,
                endVerse = null,
                durationMs = 95_000uL,
                uploadType = FfiUserUploadType.OTHER,
                category = FfiUserUploadCategory.OTHER,
                rewayah = null,
                style = null,
                recordingType = null,
                isPersonal = false,
                createdAtMs = 1_000L,
                updatedAtMs = 1_000L,
            )
            engine.upsertUserUpload(seededUpload)
            engine.setPreference("reciterProfileViewMode", "list", 1_000L)

            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val recordingBridge = RecordingPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    ReciterDetailScreen(
                        repository = session.repository,
                        playerBridge = recordingBridge,
                        reciterId = targetReciter.id,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            val myUploadsLabel = enStrings.get("player:reciterProfile.myUploads")
            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(myUploadsLabel).fetchSemanticsNodes().isNotEmpty()
            }

            // Switch to Tab 0 ("My Uploads") -> sort pills MUST be hidden while view toggle remains (R2-m1)
            composeRule.onNodeWithText(myUploadsLabel).performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodesWithText("My Custom Tilawah").fetchSemanticsNodes().isNotEmpty()
            }
            assertTrue(
                "Uploads tab must hide Asc sort pill (R2-m1)",
                composeRule.onAllNodesWithTag("surah_sort_asc").fetchSemanticsNodes().isEmpty(),
            )
            assertTrue(
                "Uploads tab must hide Desc sort pill (R2-m1)",
                composeRule.onAllNodesWithTag("surah_sort_desc").fetchSemanticsNodes().isEmpty(),
            )
            assertTrue(
                "Uploads tab must hide Revelation sort pill (R2-m1)",
                composeRule.onAllNodesWithTag("surah_sort_revelation").fetchSemanticsNodes().isEmpty(),
            )
            assertEquals(
                1,
                composeRule.onAllNodesWithTag("surah_controls_view_toggle").fetchSemanticsNodes().size,
            )

            // Toggle list -> card view and persist to Rust UserDb
            composeRule.onNodeWithTag("surah_controls_view_toggle").performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                engine.getPreference("reciterProfileViewMode") == "card"
            }
            assertEquals("card", engine.getPreference("reciterProfileViewMode"))

            // Tap upload card -> dispatches LoadQueue with upload-<id>
            composeRule.onNodeWithText("My Custom Tilawah").performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                recordingBridge.recordedCommands.any { it is AudioCommand.LoadQueue }
            }
            val loadCmd = recordingBridge.recordedCommands.filterIsInstance<AudioCommand.LoadQueue>().first()
            assertEquals(UserUpload.trackIdFor(seededUpload.id), loadCmd.tracks.first().id)

            // Long-press upload -> "Edit Details" opens OrganizeRecitationSheet (R2-m1)
            val editDetailsLabel = enStrings.get("player:uploadPlaceholder.editDetails")
            val saveLabel = enStrings.get("common:actions.save")
            composeRule.onNodeWithText("My Custom Tilawah").performTouchInput { longClick() }
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodesWithText(editDetailsLabel).fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.onNodeWithText(editDetailsLabel).performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodesWithText(saveLabel).fetchSemanticsNodes().isNotEmpty()
            }
            assertTrue(
                "Edit Details in UploadOptionsSheet must present OrganizeRecitationSheet (R2-m1)",
                composeRule.onAllNodesWithText(saveLabel).fetchSemanticsNodes().isNotEmpty(),
            )
        }
    }

    @Test
    fun recitersScreenFilterModalApplyResetAndInitialStudentNotReappliedAfterClear() {
        withHydratedHarness("reciters_behav_filter_modal_clear") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val enStrings = i18n.strings.value
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    RecitersScreen(
                        repository = session.repository,
                        onOpenReciter = {},
                        initialTeacher = null,
                        initialStudent = "Warsh",
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            val clearAllLabel = enStrings.get("home:browse.clearAll")
            val murattalLabel = enStrings.get("common:styles.murattal")
            val applyLabel = enStrings.get("common:actions.apply")
            val resetLabel = enStrings.get("common:actions.reset")

            // Initial student filter ("Warsh") applies once on mount -> Clear All bar visible
            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(clearAllLabel).fetchSemanticsNodes().isNotEmpty()
            }

            // Clearing all filters must NOT re-apply initialStudent (R2-m2)
            composeRule.onNodeWithText(clearAllLabel).performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodesWithText(clearAllLabel).fetchSemanticsNodes().isEmpty()
            }
            composeRule.waitForIdle()
            assertTrue(
                "User-cleared filters must stay cleared instead of re-applying initialStudent (R2-m2)",
                composeRule.onAllNodesWithText(clearAllLabel).fetchSemanticsNodes().isEmpty(),
            )

            // Open ReciterFilterModal -> select Murattal -> Apply -> Clear All reappears (R2-m5)
            composeRule.onNodeWithTag("reciters_filter_button").performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodesWithText(murattalLabel).fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.onNodeWithText(murattalLabel).performClick()
            composeRule.onNodeWithText(applyLabel).performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodesWithText(clearAllLabel).fetchSemanticsNodes().isNotEmpty()
            }

            // Re-open ReciterFilterModal -> Reset -> Apply -> Clear All disappears (R2-m5)
            composeRule.onNodeWithTag("reciters_filter_button").performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodesWithText(resetLabel).fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.onNodeWithText(resetLabel).performClick()
            composeRule.onNodeWithText(applyLabel).performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodesWithText(clearAllLabel).fetchSemanticsNodes().isEmpty()
            }
        }
    }
}
