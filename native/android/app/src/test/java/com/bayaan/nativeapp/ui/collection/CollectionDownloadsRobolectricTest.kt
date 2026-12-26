// @ai-generated
package com.bayaan.nativeapp.ui.collection

import android.app.Application
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.onAllNodesWithTag
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import org.junit.Assert.assertNull
import org.robolectric.Shadows
import org.robolectric.shadows.ShadowNetworkCapabilities
import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadEnqueuePolicy
import com.bayaan.nativeapp.data.download.DownloadWorkScheduler
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.StandardTestDispatcher
import okhttp3.OkHttpClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowToast

/** Downloads in the collection and their messages. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class CollectionDownloadsRobolectricTest : CollectionRobolectricTestBase() {

    @Test
    fun activeDownloadTaskCardDispatchesPauseResumeCancelWithoutStorageBar() {
        withHarness("ui_downloads_active_controls") { session, controller, i18n, fontProvider ->
            val reciter = controller.uiState.value.catalogReciters.first { it.rewayat.isNotEmpty() }
            val rw = reciter.rewayat.first()
            val rel = "downloads/${reciter.id}_${rw.id}_001.mp3"
            File(session.documentsDir, rel).apply { parentFile?.mkdirs(); writeBytes(ByteArray(2_048) { 1 }) }
            session.nativeEngine.engine.upsertDownloadedSurah(
                FfiDownloadedSurah(reciter.id, rw.id, 1u, rel, 2_048uL, 1_700_000_005_000L),
            )
            runBlocking { controller.refreshAll() }

            val pausedIds = mutableListOf<String>()
            val resumedIds = mutableListOf<String>()
            val cancelledIds = mutableListOf<String>()
            val activeDownloading = ActiveSurahDownloadTask(
                taskId = "surah:alafasy:hafs:18",
                title = "Al-Kahf",
                subtitle = "Mishary Alafasy",
                reciterId = "alafasy",
                surahNumber = 18,
                state = DownloadState.DOWNLOADING,
                bytesDone = 4_000_000L,
                bytesTotal = 10_000_000L,
                errorMessage = null,
            )
            val activePaused = activeDownloading.copy(
                taskId = "surah:alafasy:hafs:36",
                title = "Ya-Sin",
                surahNumber = 36,
                state = DownloadState.PAUSED,
            )

            val downloadsState = controller.uiState.value.copy(
                activeDownloads = listOf(activeDownloading, activePaused),
            )
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    DownloadsScreen(
                        state = downloadsState,
                        showBack = true,
                        onBack = {},
                        onPlayAll = {},
                        onShuffleAll = {},
                        onPlayReciterAll = {},
                        onPlaySingleDownload = {},
                        onQueueDownload = {},
                        onOpenReciterDownloads = {},
                        onOpenReciter = {},
                        onPauseTask = { pausedIds.add(it) },
                        onResumeTask = { resumedIds.add(it) },
                        onCancelTask = { cancelledIds.add(it) },
                        onDeleteSingleDownload = {},
                        onDeleteReciterDownloads = {},
                        onDeleteAllDownloads = {},
                    )
                }
            }
            composeRule.waitForIdle()

            // Verify zero `{{value}}` placeholder, zero storage bar, canonical `•` separator,
            // and paused task uses noun label ("Download Stopped")
            assertEquals(0, composeRule.onAllNodesWithText("{{", substring = true).fetchSemanticsNodes().size)
            assertEquals(0, composeRule.onAllNodesWithText("Storage", substring = true, ignoreCase = true).fetchSemanticsNodes().size)
            assertEquals(0, composeRule.onAllNodesWithText("Other Apps", substring = true).fetchSemanticsNodes().size)
            assertEquals(0, composeRule.onAllNodesWithText(" · ", substring = true).fetchSemanticsNodes().size)
            assertEquals(2, composeRule.onAllNodesWithText("Mishary Alafasy • ", substring = true).fetchSemanticsNodes().size)
            composeRule.onNodeWithText("Mishary Alafasy • Downloading", substring = true).assertIsDisplayed()
            composeRule.onNodeWithText("Mishary Alafasy • Download Stopped", substring = true).assertIsDisplayed()

            composeRule.onNodeWithContentDescription("Pause").performClick()
            composeRule.onNodeWithContentDescription("Resume").performClick()
            composeRule.onAllNodesWithContentDescription("Cancel").onFirst().performClick()
            composeRule.waitForIdle()

            assertEquals(listOf("surah:alafasy:hafs:18"), pausedIds)
            assertEquals(listOf("surah:alafasy:hafs:36"), resumedIds)
            assertEquals(listOf("surah:alafasy:hafs:18"), cancelledIds)
        }
    }

    @Test
    fun reciterDownloadsShowsItsRowsOnTheFirstFrame() {
        withHarness("ui_reciter_downloads_first_frame") { session, controller, i18n, fontProvider ->
            val reciter = controller.uiState.value.catalogReciters.first { it.rewayat.isNotEmpty() }
            val rel = "downloads/first_frame_001.mp3"
            File(session.documentsDir, rel).apply { parentFile?.mkdirs(); writeBytes(ByteArray(2_048) { 1 }) }
            session.nativeEngine.engine.upsertDownloadedSurah(
                FfiDownloadedSurah(reciter.id, reciter.rewayat.first().id, 1u, rel, 2_048uL, 1_700_000_005_000L),
            )
            val dispatcher = StandardTestDispatcher()
            val slow = RustCollectionController(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                ioDispatcher = dispatcher,
            )
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, slow, CollectionDestination.ReciterDownloads(reciter.id))
                }
            }
            composeRule.waitForIdle()
            // Runs the state refresh only: the reciter query it triggers stays queued.
            dispatcher.scheduler.runCurrent()
            composeRule.waitForIdle()

            assertEquals(0, countOf("No downloads for this reciter"))
            composeRule.onNodeWithText("1. Al-Fatihah").assertIsDisplayed()
            slow.close()
        }
    }

    @Test
    fun reciterDownloadsStayOpenWhenTheirQueryFails() {
        withHarness("ui_reciter_downloads_failure") { session, _, i18n, fontProvider ->
            var failing = false
            val flaky = RustCollectionController(
                engineProvider = { if (failing) error("engine closed") else session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                ioDispatcher = Dispatchers.Unconfined,
            )
            val reciterId = runBlocking { flaky.refreshAll() }.catalogReciters.first().id
            failing = true
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, flaky, CollectionDestination.ReciterDownloads(reciterId))
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("No downloads for this reciter").assertIsDisplayed()
            flaky.close()
        }
    }

    private class CountingScheduler : DownloadWorkScheduler {
        val enqueued = mutableListOf<String>()

        override fun enqueue(
            spec: DownloadSpec,
            title: String,
            requireUnmetered: Boolean,
            initialDelayMs: Long,
            policy: DownloadEnqueuePolicy,
            subtitle: String,
        ) {
            enqueued += spec.taskId
        }

        override fun cancel(taskId: String) = Unit
    }

    private fun executorFor(session: StagedRustSession, scheduler: DownloadWorkScheduler) = BayaanDownloadExecutor(
        engineProvider = { session.nativeEngine.engine },
        documentsDir = session.documentsDir,
        cachesDir = File(session.documentsDir, "test-cache").apply { mkdirs() },
        scheduler = scheduler,
        okHttpClient = OkHttpClient(),
        engineEvents = session.nativeEngine.engineEvents,
        ioDispatcher = Dispatchers.Unconfined,
    )

    private fun goOnline() {
        val manager = ApplicationProvider.getApplicationContext<Context>()
            .getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val capabilities = ShadowNetworkCapabilities.newInstance()
        Shadows.shadowOf(capabilities).addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        Shadows.shadowOf(capabilities).addCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
        Shadows.shadowOf(capabilities).addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
        Shadows.shadowOf(manager).setNetworkCapabilities(manager.activeNetwork, capabilities)
    }

    private fun openPlaylistMenu(name: String) {
        composeRule.onNodeWithContentDescription("More options for $name").performClick()
        composeRule.waitForIdle()
    }

    @Test
    fun leavingCollectionDuringAPlaylistDownloadStillQueuesEverySurah() {
        withHarness("ui_download_leave") { session, controller, i18n, fontProvider ->
            val scheduler = CountingScheduler()
            val executor = executorFor(session, scheduler)
            val dispatcher = StandardTestDispatcher()
            val slow = RustCollectionController(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                downloadExecutor = executor,
                ioDispatcher = dispatcher,
            )
            val (playlistId, _) = controller.playlistOf("Ten", 1..10)
            var shown by mutableStateOf(true)
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    if (shown) Screen(session, slow, CollectionDestination.PlaylistDetail(playlistId))
                }
            }
            composeRule.waitForIdle()
            settle(dispatcher)
            openPlaylistMenu("Ten")
            composeRule.onNodeWithText("Download Playlist").performClick()
            composeRule.waitForIdle()
            assertEquals(0, scheduler.enqueued.size)

            shown = false
            composeRule.waitForIdle()
            settle(dispatcher)

            assertEquals(10, scheduler.enqueued.size)
            slow.close()
            executor.close()
        }
    }

    @Test
    fun aPlaylistDownloadShowsItsProgressAndReportsFailure() {
        withHarness("ui_download_feedback") { session, controller, i18n, fontProvider ->
            goOnline()
            val scheduler = CountingScheduler()
            val executor = executorFor(session, scheduler)
            val downloading = RustCollectionController(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                downloadExecutor = executor,
                engineEvents = session.nativeEngine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
            )
            val (playlistId, _) = controller.playlistOf("One", 1..1)
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, downloading, CollectionDestination.PlaylistDetail(playlistId))
                }
            }
            composeRule.waitForIdle()
            openPlaylistMenu("One")
            composeRule.onNodeWithText("Download Playlist").performClick()
            composeRule.waitForIdle()
            assertEquals("Downloading playlist...", ShadowToast.getTextOfLatestToast())
            openPlaylistMenu("One")
            composeRule.onNodeWithText("0 of 1 item").assertIsDisplayed().assertIsNotEnabled()

            executor.onWorkerFailed(scheduler.enqueued.single(), "http_error", "HTTP 422", 422)
            composeRule.waitForIdle()

            assertTrue(ShadowToast.getTextOfLatestToast().startsWith("Download Failed\n"))
            assertEquals(0, countOf("0 of 1 item"))
            downloading.close()
            executor.close()
        }
    }

    @Test
    fun downloadingASurahAgainResumesItsPausedTask() {
        withHarness("ui_download_resume") { session, controller, i18n, fontProvider ->
            goOnline()
            val scheduler = CountingScheduler()
            val executor = executorFor(session, scheduler)
            val downloading = RustCollectionController(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                downloadExecutor = executor,
                engineEvents = session.nativeEngine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
            )
            val (playlistId, _) = controller.playlistOf("Paused", 1..1)
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, downloading, CollectionDestination.PlaylistDetail(playlistId))
                }
            }
            composeRule.waitForIdle()
            fun downloadRow() {
                composeRule.onNodeWithText("1. Al-Fatihah").performTouchInput { longClick() }
                composeRule.waitForIdle()
                composeRule.onNodeWithText("Download").performClick()
                composeRule.waitForIdle()
            }
            downloadRow()
            executor.pause(scheduler.enqueued.single())
            composeRule.waitForIdle()

            downloadRow()

            assertEquals(2, scheduler.enqueued.size)
            assertEquals(DownloadState.PENDING, executor.tasks.value.values.single().state)
            downloading.close()
            executor.close()
        }
    }

    @Test
    fun downloadMessagesFollowTheOutcome() {
        withHarness("ui_download_messages") { session, _, i18n, fontProvider ->
            lateinit var strings: BayaanStrings
            composeRule.setContent { TestShell(session, i18n, fontProvider) { strings = LocalBayaanStrings.current } }
            composeRule.waitForIdle()
            fun title(downloaded: Int, failed: Int, cancelled: Int, kind: CollectionDownloadKind) = messageFor(
                DownloadBatchOutcome.Finished(downloaded, failed, cancelled),
                kind,
                "Al-Kahf",
                offline = false,
                strings = strings,
            )?.title
            val playlist = CollectionDownloadKind.PLAYLIST
            val loved = CollectionDownloadKind.LOVED
            val single = CollectionDownloadKind.SINGLE
            assertEquals("Download Complete", title(2, 0, 0, playlist))
            assertEquals("Download Incomplete", title(1, 1, 0, playlist))
            assertEquals("Download Failed", title(0, 2, 0, playlist))
            assertEquals("Download Complete", title(2, 0, 0, loved))
            assertEquals("Download Finished", title(1, 1, 0, loved))
            assertEquals("Download Error", title(0, 1, 0, loved))
            assertEquals("Couldn't download Al-Kahf", title(0, 1, 0, single))
            assertNull(title(1, 0, 0, single))
            assertNull(title(0, 0, 2, playlist))
            assertNull(title(1, 0, 1, loved))
        }
    }

    private fun failedTask() = ActiveSurahDownloadTask(
        taskId = "surah:r:w:018", title = "Al-Kahf", subtitle = "Reciter", reciterId = "r", surahNumber = 18,
        state = DownloadState.FAILED, bytesDone = 0L, bytesTotal = null,
        errorMessage = "exhausted 3 attempts (network_io)",
    )

    private fun assertCardText(testName: String, language: LanguageCode, task: ActiveSurahDownloadTask, offline: Boolean, text: String) {
        withHarness(testName, language) { session, _, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider, language = language) {
                    ActiveDownloadTaskCard(task = task, onPause = {}, onResume = {}, onCancel = {}, isOffline = offline)
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText(text, substring = true).assertIsDisplayed()
            assertEquals(0, composeRule.onAllNodesWithText("network_io", substring = true).fetchSemanticsNodes().size)
        }
    }

    @Test
    fun aFailedDownloadShowsAHintNotTheEngineError() = assertCardText(
        "ui_failed_card", LanguageCode.EN, failedTask(), false, "Check your internet connection and try again.",
    )

    @Test
    fun aFailedDownloadShowsTheHintInArabic() {
        withHarness("ui_failed_card_ar", LanguageCode.AR) { session, _, i18n, fontProvider ->
            lateinit var hint: String
            composeRule.setContent {
                TestShell(session, i18n, fontProvider, language = LanguageCode.AR) {
                    hint = LocalBayaanStrings.current.get("sheets:options.downloadFailedHint")
                    ActiveDownloadTaskCard(task = failedTask(), onPause = {}, onResume = {}, onCancel = {})
                }
            }
            composeRule.waitForIdle()
            assertFalse(hint.startsWith("Check"))
            composeRule.onNodeWithText(hint, substring = true).assertIsDisplayed()
            assertEquals(0, composeRule.onAllNodesWithText("network_io", substring = true).fetchSemanticsNodes().size)
        }
    }

    @Test
    fun aWaitingDownloadSaysOfflineWithoutANetwork() = assertCardText(
        "ui_offline_card", LanguageCode.EN, failedTask().copy(state = DownloadState.PENDING), true, "You're offline",
    )

    @Test
    fun aRowMenuShowsTheRunningDownload() {
        withHarness("ui_row_progress") { session, controller, i18n, fontProvider ->
            val (playlistId, reciterId) = controller.playlistOf("Busy", 1..1)
            val tracks = runBlocking { controller.loadPlaylistTracks(playlistId) }
            val task = failedTask().copy(
                reciterId = reciterId,
                surahNumber = 1,
                state = DownloadState.DOWNLOADING,
                bytesDone = 40L,
                bytesTotal = 100L,
                errorMessage = null,
            )
            val state = controller.uiState.value.copy(activeDownloads = listOf(task))
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    PlaylistDetailScreen(
                        playlistId = playlistId, state = state, tracks = tracks, showBack = true, onBack = {},
                        onPlayTracks = { _, _ -> }, onShuffleTracks = {}, onQueueTrack = {},
                        onAddTrack = { _, _, _ -> }, onRemoveTrack = {}, onReorderTracks = {},
                        onDownloadTrack = {}, onDownloadPlaylist = {}, onUpdatePlaylist = { _, _ -> },
                        onDeletePlaylist = {}, onOpenReciter = {},
                    )
                }
            }
            composeRule.waitForIdle()
            assertEquals(1, composeRule.onAllNodesWithTag("track_download_progress", useUnmergedTree = true).fetchSemanticsNodes().size)
            composeRule.onNodeWithText("1. Al-Fatihah").performTouchInput { longClick() }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Downloading 40%").assertIsNotEnabled()
            assertEquals(0, countOf("Download"))
        }
    }

    @Test
    fun aDownloadedRowMenuHasNoShareAndNoDownload() {
        withHarness("ui_downloaded_menu") { session, controller, i18n, fontProvider ->
            val reciter = controller.uiState.value.catalogReciters.first { it.rewayat.isNotEmpty() }
            File(session.documentsDir, "a.mp3").writeBytes(ByteArray(16) { 1 })
            session.nativeEngine.engine.upsertDownloadedSurah(
                FfiDownloadedSurah(reciter.id, reciter.rewayat.first().id, 1u, "a.mp3", 16uL, 1L),
            )
            runBlocking { controller.refreshAll() }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.ReciterDownloads(reciter.id))
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("1. Al-Fatihah").performTouchInput { longClick() }
            composeRule.waitForIdle()

            listOf("Add to Loved", "Add to Queue", "Add to Collection", "Learn About Surah", "Remove Download")
                .forEach { assertEquals(it, 1, countOf(it)) }
            assertEquals(0, countOf("Share"))
            assertEquals(0, countOf("Download"))
        }
    }

    private fun downloadFirstSurah(session: StagedRustSession, controller: RustCollectionController): String {
        val reciter = controller.uiState.value.catalogReciters.first { it.rewayat.isNotEmpty() }
        File(session.documentsDir, "row.mp3").writeBytes(ByteArray(16) { 1 })
        session.nativeEngine.engine.upsertDownloadedSurah(
            FfiDownloadedSurah(reciter.id, reciter.rewayat.first().id, 1u, "row.mp3", 16uL, 1L),
        )
        runBlocking { controller.refreshAll() }
        return reciter.id
    }

    @Test
    fun aReciterDownloadRowShowsTheMeaningAndTheBadge() {
        withHarness("ui_reciter_row_meaning") { session, controller, i18n, fontProvider ->
            val reciterId = downloadFirstSurah(session, controller)
            val meaning = controller.uiState.value.surahs.first { it.id.toInt() == 1 }.translatedNameEnglish
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.ReciterDownloads(reciterId))
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("1. Al-Fatihah").assertTextContains(meaning)
            composeRule.onNodeWithTag("reciter_download_badge", useUnmergedTree = true).assertExists()
        }
    }

    @Test
    fun aReciterDownloadRowShowsTheVerseCountAndTheGlyphInArabic() {
        withHarness("ui_reciter_row_arabic", LanguageCode.AR) { session, controller, i18n, fontProvider ->
            val reciterId = downloadFirstSurah(session, controller)
            lateinit var verses: String
            composeRule.setContent {
                TestShell(session, i18n, fontProvider, language = LanguageCode.AR) {
                    val strings = LocalBayaanStrings.current
                    verses = strings.plural("home:surahItem.verses", 7L, mapOf("count" to strings.formatNumber(7)))
                    Screen(session, controller, CollectionDestination.ReciterDownloads(reciterId))
                }
            }
            composeRule.waitForIdle()

            assertEquals(1, composeRule.onAllNodesWithText(verses, useUnmergedTree = true).fetchSemanticsNodes().size)
            composeRule.onNodeWithTag("reciter_download_glyph", useUnmergedTree = true).assertExists()
        }
    }

    @Test
    fun aDownloadOfAReciterWhoLeftTheCatalogueShowsAWordAndNotTheId() {
        withHarness("ui_reciter_gone") { session, controller, i18n, fontProvider ->
            File(session.documentsDir, "gone.mp3").writeBytes(ByteArray(16) { 1 })
            session.nativeEngine.engine.upsertDownloadedSurah(
                FfiDownloadedSurah("0f0f-gone", "0f0f-stream", 1u, "gone.mp3", 16uL, 1L),
            )
            runBlocking { controller.refreshAll() }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Downloads)
                }
            }
            composeRule.waitForIdle()

            composeRule.onAllNodesWithText("Reciter", useUnmergedTree = true).onFirst().assertExists()
            assertEquals(0, composeRule.onAllNodesWithText("0f0f", substring = true).fetchSemanticsNodes().size)
        }
    }

    @Test
    fun theEmptyPageOfAReciterWhoLeftTheCatalogueIsNotTitledWithTheId() {
        withHarness("ui_reciter_gone_empty") { session, controller, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.ReciterDownloads("0f0f-gone"))
                }
            }
            composeRule.waitForIdle()

            assertEquals(1, countOf("Reciter"))
            assertEquals(0, composeRule.onAllNodesWithText("0f0f", substring = true).fetchSemanticsNodes().size)
        }
    }

    @Test
    fun theEmptyPageKeepsTheNameOfAShippedReciterWhoLeftTheCatalogue() {
        withHarness("ui_reciter_shipped_gone") { session, controller, i18n, fontProvider ->
            val gone = controller.uiState.value.catalogReciters.first()
            session.nativeEngine.engine.replaceRecitersFromApiPages(
                listOf("""{"data":[{"id":"else","slug":"else","name":"Someone Else","rewayat":[]}]}"""),
            )
            runBlocking { controller.refreshAll() }
            assertEquals(listOf("else"), controller.uiState.value.catalogReciters.map { it.id })
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.ReciterDownloads(gone.id))
                }
            }
            composeRule.waitForIdle()

            assertEquals(1, countOf(gone.name))
            assertEquals(0, countOf("Reciter"))
        }
    }

    @Test
    fun emptyDownloadsShowNoLargeHeader() {
        withHarness("ui_downloads_no_hero") { session, controller, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Downloads)
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("No downloads yet").assertIsDisplayed()
            assertEquals(1, countOf("Downloads"))
            assertEquals(0, composeRule.onAllNodesWithText("downloaded", substring = true).fetchSemanticsNodes().size)
        }
    }

    @Test
    fun aReciterWithNoDownloadsShowsNoLargeHeader() {
        withHarness("ui_reciter_no_hero") { session, controller, i18n, fontProvider ->
            val reciter = controller.uiState.value.catalogReciters.first()
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.ReciterDownloads(reciter.id))
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("No downloads for this reciter").assertIsDisplayed()
            assertEquals(1, countOf(reciter.name))
            assertEquals(0, composeRule.onAllNodesWithText("downloaded", substring = true).fetchSemanticsNodes().size)
        }
    }
}
