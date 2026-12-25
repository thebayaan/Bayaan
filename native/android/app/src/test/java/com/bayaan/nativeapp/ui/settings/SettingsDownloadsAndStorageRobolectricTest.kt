// @ai-generated
package com.bayaan.nativeapp.ui.settings

import android.app.Application
import android.content.Context
import android.net.ConnectivityManager
import android.os.Looper
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** Translations, tafasir, and the storage page. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SettingsDownloadsAndStorageRobolectricTest : SettingsRobolectricTestBase() {

    @Test
    fun storagePageErrorStateAndConfirmationDialogRenderCleanlyWithoutLiteralPlaceholders() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("storage_ui_test"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val i18n = BayaanLocalizationController(
                UniFfiRustI18nBridge { session.nativeEngine.engine },
                LanguageCode.EN,
            )
            val catalog = session.repository.getReadingThemeCatalog()

            // Verify error state renders cleanly when snapshot fails to load (engine == null, snapshot == null)
            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        StoragePage(
                            downloads = null,
                            onBack = {},
                            engine = null,
                            initialSnapshot = null,
                        )
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithTag("storage_load_error").assertIsDisplayed()
            composeRule.onNodeWithTag("storage_clear_cache_row").performClick()
            composeRule.waitForIdle()
            // Confirmation dialog opens cleanly
            composeRule.onNodeWithText("Cancel").assertIsDisplayed()
        }
    }

    @Test
    fun removingDownloadsSaysSoWhenAFileCouldNotBeDeleted() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("storage_failed_delete"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val catalog = session.repository.getReadingThemeCatalog()
            // A file that nobody may delete, not even root.
            val undeletable = "../".repeat(session.documentsDir.canonicalFile.toPath().nameCount) + "proc/version"
            engine.upsertDownloadedSurah(
                FfiDownloadedSurah("reciter", "rewayat", 1.toUShort(), undeletable, 1uL, 1_700_000_000_000L),
            )
            val paths = SafeStorageManager.buildPaths(
                filesDir = session.documentsDir,
                cacheDir = tempFolder.newFolder("storage_failed_delete_cache"),
            )
            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        StoragePage(
                            downloads = null,
                            onBack = {},
                            engine = engine,
                            storagePathsOverride = paths,
                            initialSnapshot = SafeStorageManager.loadUsageSummary(paths, engine),
                            onStopAndResetPlayer = {},
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("storage_remove_downloads_row").performClick()
            composeRule.waitForIdle()
            composeRule.onNode(hasText("Remove") and hasAnyAncestor(isDialog())).performClick()

            composeRule.waitUntil(10_000L) {
                composeRule.onAllNodesWithText("Failed to remove downloads.").fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.onAllNodesWithText("All downloads have been removed.").assertCountEquals(0)
            assertEquals(1, engine.listDownloadedSurahs().size)
        }
    }

    @Test
    fun contentManagerDefaultsToTafaseerInArabicAndHandlesPrefixedDownloadTaskIds() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("content_mgr_ar_rtl"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18nAr = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.AR)
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val catalog = session.repository.getReadingThemeCatalog()
            val remoteArabicTafseer = engine.listTafseerCatalog(FfiLanguageCode.AR).first { entry ->
                normalizeEditionLanguageCode(entry.language) == "ar" &&
                    entry.installState == FfiEditionInstallState.AVAILABLE
            }
            val fakeDownloads = object : DownloadsController {
                override val tasks: StateFlow<List<DownloadTask>> = MutableStateFlow(
                    listOf(
                        DownloadTask(
                            id = "tafseer_group:${remoteArabicTafseer.identifier}",
                            title = "Tafseer ${remoteArabicTafseer.identifier}",
                            subtitle = "1/114",
                            category = StorageCategory.TRANSLATIONS,
                            bytesDownloaded = 512,
                            totalBytes = 1024,
                            state = DownloadState.RUNNING,
                        ),
                    ),
                )
                override val installed: StateFlow<Set<String>> = MutableStateFlow(emptySet())
                override fun enqueueEdition(identifier: String) = Unit
                override fun removeEdition(identifier: String) = Unit
                override fun pause(id: String) = Unit
                override fun resume(id: String) = Unit
                override fun cancel(id: String) = Unit
            }

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
                    BayaanLocalizationProvider(controller = i18nAr) {
                        BayaanTheme(readingTheme = catalog.defaultLight, language = LanguageCode.AR, themeCatalog = catalog) {
                            ContentManagerPage(
                                repository = session.repository,
                                bridge = bridge,
                                downloads = fakeDownloads,
                                onBack = {},
                                engine = engine,
                                ioDispatcher = Dispatchers.Unconfined,
                            )
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_content_manager_page").assertIsDisplayed()
            composeRule.onNodeWithTag("content_manager_tabs").assertIsDisplayed()
            composeRule.onNodeWithTag("edition_downloading_spinner").assertIsDisplayed()
            // Language headings and rows name languages in Arabic, never by their raw English names.
            composeRule.onAllNodesWithText("العربية").onFirst().assertIsDisplayed()
            composeRule.onAllNodesWithText("الإنجليزية").onFirst().assertIsDisplayed()
            // @ai-start
            composeRule.onNodeWithTag("language_chip_all").assertIsSelected()
            val headings = composeRule.onAllNodesWithText("الإنجليزية").fetchSemanticsNodes().size
            composeRule.onNodeWithTag("language_chip_ar").performClick().assertIsSelected()
            composeRule.waitForIdle()
            assertTrue(composeRule.onAllNodesWithText("الإنجليزية").fetchSemanticsNodes().size < headings)
            composeRule.onNodeWithTag("language_chip_all").performClick().assertIsSelected()
            // @ai-end
            assertTrue(composeRule.onAllNodesWithText("Arabic").fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("English").fetchSemanticsNodes().isEmpty())
            bridge.close()
        }
    }

    private class RecordingDownloads(installedIds: Set<String> = emptySet()) : DownloadsController {
        override val tasks = MutableStateFlow<List<DownloadTask>>(emptyList())
        override val installed: StateFlow<Set<String>> = MutableStateFlow(installedIds)
        override val enqueueFailures = MutableSharedFlow<String>(extraBufferCapacity = 4)
        val enqueued = mutableListOf<String>()
        override fun enqueueEdition(identifier: String) {
            enqueued += identifier
        }
        override fun removeEdition(identifier: String) = Unit

        /** `<action> <id>` of each row action, and whether any ran on the main thread. */
        val rowActions = CopyOnWriteArrayList<String>()

        @Volatile
        var actedOnMain = false

        /** Runs before an action is recorded, so a test can hold it. */
        @Volatile
        var beforeAct: (String) -> Unit = {}
        private fun act(action: String) {
            if (Looper.myLooper() == Looper.getMainLooper()) actedOnMain = true
            beforeAct(action)
            rowActions += action
        }
        override fun pause(id: String) = act("pause $id")
        override fun resume(id: String) = act("resume $id")
        override fun cancel(id: String) = act("cancel $id")

        fun emit(id: String, state: DownloadState, done: Long = 1, total: Long = 2) {
            tasks.value = listOf(
                DownloadTask(id, id, "", StorageCategory.TRANSLATIONS, done, total, state),
            )
        }
    }

    private fun showContentManager(
        session: StagedRustSession,
        downloads: DownloadsController,
        language: LanguageCode,
    ) {
        val engine = session.nativeEngine.engine
        val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, language)
        val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
        val catalog = session.repository.getReadingThemeCatalog()
        composeRule.setContent {
            CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, language = language, themeCatalog = catalog) {
                        ContentManagerPage(
                            repository = session.repository,
                            bridge = bridge,
                            downloads = downloads,
                            onBack = {},
                            engine = engine,
                            ioDispatcher = Dispatchers.Unconfined,
                        )
                    }
                }
            }
        }
        composeRule.waitForIdle()
    }

    private fun countInRow(rowTag: String, matcher: SemanticsMatcher): Int =
        composeRule.onAllNodes(matcher and hasAnyAncestor(hasTestTag(rowTag)), useUnmergedTree = true)
            .fetchSemanticsNodes().size

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun aTafsirWithOneSurahStaysAmongTheDownloadsUntilAllAreThere() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("tafsir_incomplete"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            val downloads = RecordingDownloads(installedIds = setOf("16"))
            downloads.emit("tafseer_group:16", DownloadState.RUNNING)
            showContentManager(session, downloads, LanguageCode.AR)
            val strings = BayaanLocalizationController(
                UniFfiRustI18nBridge { session.nativeEngine.engine },
                LanguageCode.AR,
            ).strings.value
            val delete = hasContentDescription(strings.get("common:actions.delete"))
            val download = hasContentDescription(strings.get("common:actions.download"))
            val spinner = hasTestTag("edition_downloading_spinner")

            composeRule.onNodeWithTag("installed_edition_16").assertDoesNotExist()
            assertEquals(1, countInRow("remote_edition_16", spinner))
            assertEquals(1, countInRow("remote_edition_16", hasText(strings.localizeDigits("50%"))))
            assertEquals(0, countInRow("remote_edition_16", delete))

            downloads.emit("tafseer_group:16", DownloadState.FAILED)
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("installed_edition_16").assertDoesNotExist()
            assertEquals(0, countInRow("remote_edition_16", spinner))
            assertEquals(1, countInRow("remote_edition_16", download))
            // Nothing was asked for on this visit, so an old failure stays quiet.
            composeRule.onNodeWithText(strings.get("home:translations.downloadFailedTitle")).assertDoesNotExist()

            downloads.emit("tafseer_group:16", DownloadState.COMPLETED)
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("installed_edition_16").assertExists()
            composeRule.onNodeWithTag("remote_edition_16").assertDoesNotExist()
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun aDownloadThatFailsOrCannotStartSaysSo() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("download_failure"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val downloads = RecordingDownloads()
            showContentManager(session, downloads, LanguageCode.EN)
            val row = composeRule.onAllNodes(hasTestTagPrefix("remote_edition_"))[0]
            val tag = row.fetchSemanticsNode().config[SemanticsProperties.TestTag]
            val id = tag.removePrefix("remote_edition_")
            val spinner = hasTestTag("edition_downloading_spinner")

            fun expectFailureMessage() {
                composeRule.waitForIdle()
                composeRule.onNodeWithText("Download Failed").assertExists()
                composeRule.onNodeWithText("Unable to download this translation", substring = true).assertExists()
                composeRule.onNodeWithText("OK").performClick()
                composeRule.waitForIdle()
                composeRule.onNodeWithText("Download Failed").assertDoesNotExist()
            }

            // The spinner shows before any task exists, and a second tap does not enqueue again.
            row.performClick()
            composeRule.waitForIdle()
            row.performClick()
            composeRule.waitForIdle()
            assertEquals(listOf(id), downloads.enqueued)
            assertEquals(1, countInRow(tag, spinner))

            downloads.emit("translation:$id", DownloadState.RUNNING)
            composeRule.waitForIdle()
            downloads.emit("translation:$id", DownloadState.FAILED)
            expectFailureMessage()
            assertEquals(0, countInRow(tag, spinner))

            // Retrying over the old FAILED task spins again; no download could be started.
            row.performClick()
            composeRule.waitForIdle()
            assertEquals(1, countInRow(tag, spinner))
            composeRule.onNodeWithText("Download Failed").assertDoesNotExist()
            assertTrue(downloads.enqueueFailures.tryEmit(id))
            expectFailureMessage()
            assertEquals(0, countInRow(tag, spinner))

            val connectivity = ApplicationProvider.getApplicationContext<Context>()
                .getSystemService(ConnectivityManager::class.java)
            shadowOf(connectivity).setDefaultNetworkActive(false)
            row.performClick()
            expectFailureMessage()
            assertEquals(listOf(id, id), downloads.enqueued)
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun aDownloadShowsItsPercentageBesideTheSpinner() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("download_progress"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val downloads = RecordingDownloads()
            showContentManager(session, downloads, LanguageCode.EN)
            val row = composeRule.onAllNodes(hasTestTagPrefix("remote_edition_"))[0]
            val tag = row.fetchSemanticsNode().config[SemanticsProperties.TestTag]
            val id = tag.removePrefix("remote_edition_")
            fun assertShown(percent: String) {
                composeRule.waitForIdle()
                assertEquals(1, countInRow(tag, hasText(percent)))
            }

            // Asked for, but no task yet.
            row.performClick()
            assertShown("0%")
            downloads.emit("translation:$id", DownloadState.RUNNING, done = 2, total = 5)
            assertShown("40%")
            // The size is not always known.
            downloads.emit("translation:$id", DownloadState.RUNNING, done = 9, total = 0)
            assertShown("0%")
            downloads.emit("translation:$id", DownloadState.FAILED, done = 2, total = 5)
            composeRule.waitForIdle()
            assertEquals(0, countInRow(tag, hasText("40%")))
            composeRule.onNodeWithText("OK").performClick()
            composeRule.waitForIdle()

            // A retry does not show what the failed attempt had reached.
            row.performClick()
            assertShown("0%")
        }
    }

    @Test
    fun aTafsirPercentageCountsChaptersNotTheEstimatedBytes() {
        fun group(subtitle: String, state: DownloadState = DownloadState.RUNNING) = listOf(
            // Two thirds of the estimated bytes are in while only the first chapter is done.
            DownloadTask("tafseer_group:16", "", subtitle, StorageCategory.TRANSLATIONS, 2, 3, state),
        )

        assertEquals(1, editionProgressPercent("16", true, group("1/114")))
        assertEquals(50, editionProgressPercent("16", true, group("57/114")))
        assertEquals(0, editionProgressPercent("16", true, group("57/114", DownloadState.FAILED)))
    }

    @Test
    fun storageRowActionsRunOffTheMainThreadAndAFailedDownloadCanBeRetried() =
        withSettingsHarness("storage_row_actions") {
            val downloads = RecordingDownloads()
            fun task(id: String, state: DownloadState) =
                DownloadTask(id, id, "", StorageCategory.AUDIO, 1, 2, state)
            show {
                StoragePageContent(
                    snapshot = null,
                    isLoading = false,
                    isClearingDownloads = false,
                    isClearingCache = false,
                    feedbackBanner = null,
                    activeDownloads = listOf(
                        task("running", DownloadState.RUNNING),
                        task("failed", DownloadState.FAILED),
                    ),
                    downloads = downloads,
                    engine = engine,
                    hideBackButton = false,
                    onBack = {},
                    onRequestRemoveDownloads = {},
                    onRequestClearCache = {},
                )
            }
            fun acts(node: androidx.compose.ui.test.SemanticsNodeInteraction, expected: String) {
                node.performScrollTo().performClick()
                composeRule.waitUntil(20_000) {
                    composeRule.waitForIdle()
                    expected in downloads.rowActions
                }
            }
            // A second action waits for the first, as it did when both ran in the click handler.
            val release = CountDownLatch(1)
            downloads.beforeAct = { if (it == "pause running") release.await(10, TimeUnit.SECONDS) }
            composeRule.onNodeWithContentDescription(text("common:actions.pause")).performScrollTo().performClick()
            composeRule.onNodeWithContentDescription(text("common:actions.retry")).performScrollTo().performClick()
            composeRule.waitForIdle()
            Thread.sleep(300)
            assertEquals(emptyList<String>(), downloads.rowActions.toList())
            release.countDown()
            composeRule.waitUntil(20_000) {
                composeRule.waitForIdle()
                downloads.rowActions.size == 2
            }
            assertEquals(listOf("pause running", "resume failed"), downloads.rowActions.toList())
            acts(composeRule.onAllNodesWithContentDescription(text("common:actions.cancel"))[1], "cancel failed")
            assertFalse(downloads.actedOnMain)
        }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun aPausedEditionSaysSoAndATapResumesIt() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("paused_edition"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val downloads = RecordingDownloads()
            showContentManager(session, downloads, LanguageCode.EN)
            val row = composeRule.onAllNodes(hasTestTagPrefix("remote_edition_"))[0]
            val tag = row.fetchSemanticsNode().config[SemanticsProperties.TestTag]
            val id = tag.removePrefix("remote_edition_")

            downloads.emit("translation:$id", DownloadState.PAUSED)
            composeRule.waitForIdle()
            assertEquals(1, countInRow(tag, hasContentDescription("Play")))
            assertEquals(0, countInRow(tag, hasContentDescription("Download")))

            row.performClick()
            composeRule.waitForIdle()
            // The spinner holds until the resumed task is seen.
            assertEquals(listOf(id), downloads.enqueued)
            assertEquals(1, countInRow(tag, hasTestTag("edition_downloading_spinner")))
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun aTapThatNothingAnswersStopsSpinning() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("download_unanswered"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val downloads = RecordingDownloads()
            showContentManager(session, downloads, LanguageCode.EN)
            val row = composeRule.onAllNodes(hasTestTagPrefix("remote_edition_"))[0]
            val tag = row.fetchSemanticsNode().config[SemanticsProperties.TestTag]
            val spinner = hasTestTag("edition_downloading_spinner")

            row.performClick()
            composeRule.waitForIdle()
            assertEquals(1, countInRow(tag, spinner))

            composeRule.mainClock.advanceTimeBy(DOWNLOAD_ANSWER_TIMEOUT_MS + 500)
            composeRule.waitForIdle()
            assertEquals(0, countInRow(tag, spinner))
            composeRule.onNodeWithText("Download Failed").assertDoesNotExist()
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun aDownloadThatFailedWhileThePageWasClosedIsReportedWhenItOpensAgain() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("download_failed_closed"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val downloads = RecordingDownloads()
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val bridge = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
            val catalog = session.repository.getReadingThemeCatalog()
            val open = mutableStateOf(true)
            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            if (open.value) {
                                ContentManagerPage(
                                    repository = session.repository,
                                    bridge = bridge,
                                    downloads = downloads,
                                    onBack = {},
                                    engine = engine,
                                    ioDispatcher = Dispatchers.Unconfined,
                                )
                            }
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            val row = composeRule.onAllNodes(hasTestTagPrefix("remote_edition_"))[0]
            val id = row.fetchSemanticsNode().config[SemanticsProperties.TestTag].removePrefix("remote_edition_")
            row.performClick()
            composeRule.waitForIdle()
            downloads.emit("translation:$id", DownloadState.RUNNING)
            composeRule.waitForIdle()

            open.value = false
            composeRule.waitForIdle()
            downloads.emit("translation:$id", DownloadState.FAILED)
            open.value = true
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Download Failed").assertExists()
            composeRule.onNodeWithText("OK").performClick()
            // Reported once: the next visit says nothing.
            open.value = false
            composeRule.waitForIdle()
            open.value = true
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Download Failed").assertDoesNotExist()
            bridge.close()
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun aFailedOrUnsizedDownloadSaysSoOnTheStoragePage() = withSettingsHarness("storage_row_states") {
        fun task(id: String, state: DownloadState, done: Long, total: Long) =
            DownloadTask(id, id, "", StorageCategory.AUDIO, done, total, state)
        val strings = i18n.strings.value
        show {
            StoragePageContent(
                snapshot = null,
                isLoading = false,
                isClearingDownloads = false,
                isClearingCache = false,
                feedbackBanner = null,
                activeDownloads = listOf(
                    task("failed", DownloadState.FAILED, 1, 2),
                    task("waiting", DownloadState.QUEUED, 0, 0),
                ),
                downloads = RecordingDownloads(),
                engine = engine,
                hideBackButton = false,
                onBack = {},
                onRequestRemoveDownloads = {},
                onRequestClearCache = {},
            )
        }
        composeRule.onNodeWithText("Download Failed").assertExists()
        composeRule.onNodeWithContentDescription(text("common:actions.retry")).assertExists()
        // Only the waiting row has a bar, and it names no size.
        composeRule.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.ProgressBarRangeInfo))
            .assertCountEquals(1)
        composeRule.onAllNodesWithText("/", substring = true).assertCountEquals(0)

        val unsized = downloadTaskByteLabel(task("a", DownloadState.RUNNING, 1_258_291, 0), engine, strings)
        assertTrue(unsized.isNotEmpty())
        assertFalse(unsized, "/" in unsized)
        assertEquals("", downloadTaskByteLabel(task("b", DownloadState.QUEUED, 0, 0), engine, strings))
        assertTrue("/" in downloadTaskByteLabel(task("c", DownloadState.RUNNING, 1, 2), engine, strings))
    }
}
