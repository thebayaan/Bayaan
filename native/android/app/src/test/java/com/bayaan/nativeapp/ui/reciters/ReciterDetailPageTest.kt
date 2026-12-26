// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import android.app.Application
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertHasClickAction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeLeft
import androidx.compose.ui.test.swipeRight
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadEnqueuePolicy
import com.bayaan.nativeapp.data.download.DownloadWorkScheduler
import com.bayaan.nativeapp.ui.components.assertIsNamed
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowNetworkCapabilities
import org.robolectric.shadows.ShadowToast

/** Reciter page tabs, scrolling, live updates and downloads against the live Rust engine. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class ReciterDetailPageTest {
    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private val context: Context get() = ApplicationProvider.getApplicationContext()

    private class Target(
        val reciter: FfiCatalogReciter,
        val streams: List<FfiCatalogRewayahStream>,
        val secondLabel: String,
    )

    private class RecordingScheduler : DownloadWorkScheduler {
        val enqueued = CopyOnWriteArrayList<Pair<DownloadSpec, DownloadEnqueuePolicy>>()
        val cancelled = CopyOnWriteArrayList<String>()

        /** While set, queueing stops after each recorded enqueue. */
        @Volatile
        var gate: CountDownLatch? = null

        override fun enqueue(
            spec: DownloadSpec,
            title: String,
            requireUnmetered: Boolean,
            initialDelayMs: Long,
            policy: DownloadEnqueuePolicy,
            subtitle: String,
        ) {
            enqueued += spec to policy
            gate?.await(10, TimeUnit.SECONDS)
        }

        override fun cancel(taskId: String) {
            cancelled += taskId
        }

        fun spec(taskId: String): DownloadSpec = enqueued.first { it.first.taskId == taskId }.first
    }

    private fun withShell(name: String, language: LanguageCode = LanguageCode.EN, block: ReciterUiTestShell.() -> Unit) {
        ReciterUiTestShell.use(tempFolder.newFolder(name), language) { shell ->
            shell.engine.setPreference("reciterProfileViewMode", "list", 1_000L)
            shell.block()
        }
    }

    /** A reciter whose first two tabs each have every surah and a label of its own. */
    private fun ReciterUiTestShell.target(): Target =
        engine.listRecitersSortedByName(false).firstNotNullOf { reciter ->
            val streams = engine.sortReciterRewayatForProfile(reciter.id)
            if (streams.size < 2 || streams.take(2).any { it.surahList.size != 114 }) return@firstNotNullOf null
            val first = localizedRewayahTabLabel(streams[0], engine, strings)
            val second = localizedRewayahTabLabel(streams[1], engine, strings)
            Target(reciter, streams, second).takeIf { first != second }
        }

    @Composable
    private fun ReciterUiTestShell.Page(
        target: Target,
        bridge: RecordingPlayerBridge = RecordingPlayerBridge(),
        executor: BayaanDownloadExecutor? = null,
    ) {
        ReciterDetailScreen(
            repository = session.repository,
            playerBridge = bridge,
            reciterId = target.reciter.id,
            onBack = {},
            engine = engine,
            downloadExecutor = executor,
        )
    }

    private fun ReciterUiTestShell.withExecutor(
        hasNoNetwork: () -> Boolean = { false },
        block: (BayaanDownloadExecutor, RecordingScheduler) -> Unit,
    ) {
        val scheduler = RecordingScheduler()
        BayaanDownloadExecutor(
            engineProvider = { engine },
            documentsDir = context.filesDir,
            cachesDir = context.cacheDir,
            scheduler = scheduler,
            okHttpClient = OkHttpClient(),
            engineEvents = session.nativeEngine.engineEvents,
            ioDispatcher = Dispatchers.Unconfined,
            hasNoNetwork = hasNoNetwork,
        ).use { block(it, scheduler) }
    }

    private fun waitFor(condition: () -> Boolean) = composeRule.waitUntil(timeoutMillis = 10_000L) {
        composeRule.waitForIdle()
        condition()
    }

    private fun shows(text: String) = composeRule.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()

    private fun waitForText(text: String) = waitFor { shows(text) }

    private fun tap(text: String) {
        waitForText(text)
        composeRule.onNodeWithText(text).performClick()
    }

    private fun list() = composeRule.onNodeWithTag("reciter_profile_list")

    private fun ReciterUiTestShell.savedRewayah(target: Target) =
        engine.getPreference("reciterPreferences:${target.reciter.id}")

    private fun ReciterUiTestShell.love(target: Target, vararg surahs: Int) {
        for (surah in surahs) {
            engine.toggleLovedRecitation(surah.toUShort(), target.reciter.id, target.streams[0].id, null, 1_000L)
        }
    }

    private fun ReciterUiTestShell.taskId(target: Target, surah: Int) =
        canonicalSurahTaskId(target.reciter.id, target.streams[0].id, surah)

    private fun ReciterUiTestShell.complete(executor: BayaanDownloadExecutor, spec: DownloadSpec) {
        val payload = ByteArray(32) { 1 }
        val part = File(spec.partPath).apply {
            parentFile?.mkdirs()
            writeBytes(payload)
        }
        engine.downloadOnCompleted(spec.taskId, payload.size.toULong())
        val final = File(spec.finalPath).apply { parentFile?.mkdirs() }
        if (part.exists()) part.renameTo(final)
        executor.refreshFromRust()
    }

    /** Chooses the second tab and runs [press] while nothing can be read in the background yet. */
    private fun beforeTheListIsBuilt(target: Target, press: () -> Unit) {
        waitForText(target.secondLabel)
        waitFor { composeRule.onAllNodesWithTag("reciter_profile_list").fetchSemanticsNodes().isNotEmpty() }
        val hold = CountDownLatch(1)
        // More than Dispatchers.IO has threads.
        repeat(BLOCKERS) { CoroutineScope(Dispatchers.IO).launch { hold.await(20, TimeUnit.SECONDS) } }
        try {
            composeRule.onNodeWithText(target.secondLabel).performClick()
            press()
            composeRule.waitForIdle()
        } finally {
            hold.countDown()
        }
    }

    // ── Tabs ─────────────────────────────────────────────────────────────────

    @Test
    fun myUploadsKeepsTheRewayahForPlayAllAndSearch() = withShell("tabs_uploads") {
        val target = target()
        val bridge = RecordingPlayerBridge()
        composeRule.setContent { Content { Page(target, bridge) } }
        tap(target.secondLabel)
        waitFor { savedRewayah(target) == target.streams[1].id }
        tap(strings.get("player:reciterProfile.myUploads"))
        waitForText(strings.get("player:uploads.addRecitation"))

        tap(strings.get("player:reciterProfile.playAll"))
        waitFor { bridge.commands.isNotEmpty() }
        val queue = bridge.commands.filterIsInstance<AudioCommand.LoadQueue>().first()
        assertTrue(queue.tracks.all { it.rewayahId == target.streams[1].id })

        composeRule.onNodeWithTag("reciter_profile_search_button").performClick()
        waitFor { composeRule.onAllNodesWithTag("reciter_profile_search_input").fetchSemanticsNodes().isNotEmpty() }
        assertTrue(!shows(strings.get("player:uploads.addRecitation")))
    }

    @Test
    fun playAllRightAfterATabChangePlaysThatRewayah() = withShell("tabs_early_play") {
        val target = target()
        val bridge = RecordingPlayerBridge()
        composeRule.setContent { Content { Page(target, bridge) } }
        beforeTheListIsBuilt(target) {
            composeRule.onNodeWithText(strings.get("player:reciterProfile.playAll")).performClick()
            assertTrue(bridge.commands.isEmpty())
        }

        waitFor { bridge.commands.isNotEmpty() }
        val queue = bridge.commands.filterIsInstance<AudioCommand.LoadQueue>().single()
        assertEquals(114, queue.tracks.size)
        assertTrue(queue.tracks.all { it.rewayahId == target.streams[1].id })
    }

    @Test
    fun anEarlyPlayAllIsForgottenWhenAnotherTabFollows() = withShell("tabs_early_play_left") {
        val target = target()
        val bridge = RecordingPlayerBridge()
        composeRule.setContent { Content { Page(target, bridge) } }
        beforeTheListIsBuilt(target) {
            composeRule.onNodeWithText(strings.get("player:reciterProfile.playAll")).performClick()
            composeRule.onNodeWithText(localizedRewayahTabLabel(target.streams[0], engine, strings)).performClick()
        }

        waitFor { savedRewayah(target) == target.streams[0].id }
        composeRule.waitForIdle()
        assertTrue(bridge.commands.isEmpty())
    }

    @Test
    fun downloadAllRightAfterATabChangeDownloadsThatRewayah() = withShell("tabs_early_download") {
        val target = target()
        withExecutor { executor, scheduler ->
            composeRule.setContent { Content { Page(target, executor = executor) } }
            beforeTheListIsBuilt(target) {
                composeRule.onNodeWithText(strings.get("common:actions.download")).performClick()
            }

            waitFor { scheduler.enqueued.isNotEmpty() }
            val task = scheduler.enqueued.first().first.taskId
            assertTrue(task, target.streams[1].id in task)
        }
    }

    @Test
    fun swipingTheListChangesTheTab() = withShell("tabs_swipe") { assertSwipes(target()) }

    @Test
    fun swipingGoesTheSameWayInArabic() = withShell("tabs_swipe_ar", LanguageCode.AR) { assertSwipes(target()) }

    private fun ReciterUiTestShell.assertSwipes(target: Target) {
        composeRule.setContent { Content { Page(target) } }
        waitForText(target.secondLabel)

        list().performTouchInput { swipeLeft() }
        waitFor { savedRewayah(target) == target.streams[1].id }

        list().performTouchInput { swipeRight() }
        waitFor { savedRewayah(target) == target.streams[0].id }
        list().performTouchInput { swipeRight() }
        waitForText(strings.get("player:uploads.addRecitation"))
    }

    // ── Scrolling ────────────────────────────────────────────────────────────

    private fun ReciterUiTestShell.rowText(surah: Int) = "$surah. ${engine.surah(surah.toUShort()).name}"

    @Test
    fun returningToThePageKeepsTheScrollPositionAndThePinnedControls() = withShell("scroll_restore") {
        engine.setPreference("reciterProfileSortOption", "revelation", 1_000L)
        val target = target()
        // Hero and pinned section come before the rows.
        val row = rowText(engine.surahs().sortedBy { it.revelationOrder.toInt() }[61].id.toInt())
        val none = strings.get("player:reciterProfile.noSurahsAvailable")
        var visible by mutableStateOf(true)
        composeRule.setContent {
            Content {
                val holder = rememberSaveableStateHolder()
                if (visible) holder.SaveableStateProvider("reciter") { Page(target) }
            }
        }
        val playAll = strings.get("player:reciterProfile.playAll")
        waitFor {
            assertTrue(!shows(none))
            shows(playAll)
        }
        assertTrue(composeRule.onAllNodesWithTag("reciter_profile_top_title").fetchSemanticsNodes().isEmpty())

        list().performScrollToIndex(60)
        composeRule.onNodeWithText(row).assertIsDisplayed()
        composeRule.onNodeWithTag("reciter_profile_search_button").assertIsDisplayed()
        composeRule.onNodeWithTag("surah_sort_desc").assertIsDisplayed()
        composeRule.onNodeWithText(target.secondLabel).assertIsDisplayed()
        composeRule.onNodeWithTag("reciter_profile_top_title").assertIsDisplayed()

        visible = false
        waitFor { composeRule.onAllNodesWithTag("reciter_profile_list").fetchSemanticsNodes().isEmpty() }
        visible = true
        waitFor {
            assertTrue(!shows(none))
            shows(row)
        }
        composeRule.onNodeWithText(row).assertIsDisplayed()

        composeRule.onNodeWithTag("reciter_profile_search_button").performClick()
        composeRule.onNodeWithTag("reciter_profile_search_input").assertIsDisplayed().assertIsNamed()
    }

    @Test
    fun anotherTabChosenWhileScrolledStartsAtItsTop() = withShell("scroll_tab") {
        val target = target()
        composeRule.setContent { Content { Page(target) } }
        waitForText(rowText(1))
        list().performScrollToIndex(60)
        composeRule.onNodeWithText(target.secondLabel).performClick()
        waitForText(rowText(1))
        composeRule.onNodeWithText(rowText(1)).assertIsDisplayed()
        composeRule.onNodeWithText(target.secondLabel).assertIsDisplayed()
    }

    @Test
    @Config(qualifiers = "w1280dp-h800dp-xhdpi")
    fun theSplitLayoutKeepsItsControlsOnScreen() = withShell("scroll_split") {
        val target = target()
        composeRule.setContent { Content { Page(target) } }
        waitForText(rowText(1))
        list().performScrollToIndex(40)
        composeRule.onNodeWithTag("surah_sort_desc").assertIsDisplayed()
        composeRule.onNodeWithText(target.secondLabel).assertIsDisplayed()
        composeRule.onNodeWithTag("reciter_profile_search_button").performClick()
        composeRule.onNodeWithTag("reciter_profile_search_input").assertIsDisplayed()
    }

    // ── Playing and live updates ─────────────────────────────────────────────

    @Test
    fun tappingASurahPlaysOnThroughTheRestOfTheList() = withShell("play_from") {
        val target = target()
        val bridge = RecordingPlayerBridge()
        composeRule.setContent { Content { Page(target, bridge) } }
        waitForText(rowText(1))
        list().performScrollToNode(hasText(rowText(114)))
        composeRule.onNodeWithText(rowText(114)).performClick()
        waitFor { bridge.commands.isNotEmpty() }

        val queue = bridge.commands.filterIsInstance<AudioCommand.LoadQueue>().single()
        assertEquals(0, queue.startIndex)
        assertEquals(listOf(114, 1, 2), queue.tracks.take(3).map { it.surah })
        assertEquals(114, queue.tracks.size)
    }

    @Test
    fun lovedRowsAndTheStarFollowChangesMadeElsewhere() = withShell("live_loved") {
        val target = target()
        composeRule.setContent { Content { Page(target) } }
        waitForText(rowText(1))
        composeRule.onNodeWithTag("surah_controls_loved_filter").performClick()
        waitForText(strings.get("player:reciterProfile.noSurahsFound"))

        love(target, 1)
        waitForText(rowText(1))

        engine.toggleFavoriteReciter(target.reciter.id, target.streams[0].id, 1_000L)
        waitForText(strings.get("player:reciterProfile.favorited"))
    }

    // ── Downloads ────────────────────────────────────────────────────────────

    /** Opens the page filtered to the loved [surahs], so that "Download" acts on those alone. */
    private fun ReciterUiTestShell.openLoved(target: Target, executor: BayaanDownloadExecutor, vararg surahs: Int) {
        love(target, *surahs)
        composeRule.setContent { Content { Page(target, executor = executor) } }
        showLovedOnly(*surahs)
    }

    /** Turns the filter on and waits for the list to follow: the loved rows were there before as well. */
    private fun ReciterUiTestShell.showLovedOnly(vararg surahs: Int) {
        val other = rowText((1..114).first { it !in surahs })
        waitForText(other)
        composeRule.onNodeWithTag("surah_controls_loved_filter").performClick()
        waitFor { !shows(other) && shows(rowText(surahs.first())) }
    }

    private fun ReciterUiTestShell.dismiss(title: String) {
        tap(strings.get("common:actions.ok"))
        waitFor { !shows(title) }
    }

    @Test
    fun downloadAllJoinsARunningDownloadAndStopsOnTheSecondTap() = withShell("download_stop") {
        val target = target()
        withExecutor { executor, scheduler ->
            executor.enqueueSurah(target.reciter.id, target.streams[0].id, 1)
            openLoved(target, executor, 1, 2, 3)
            val cancel = "${strings.get("common:actions.cancel")} ${strings.get("common:actions.download")}"
            val ids = listOf(1, 2, 3).map { taskId(target, it) }
            val stopped = strings.get("player:reciterProfile.downloadAll.stoppedTitle")
            fun ringShown() =
                composeRule.onAllNodesWithContentDescription(cancel).fetchSemanticsNodes().isNotEmpty()

            tap(strings.get("common:actions.download"))
            waitFor { ringShown() }
            assertEquals(ids, scheduler.enqueued.map { it.first.taskId })
            assertTrue(scheduler.cancelled.isEmpty())

            composeRule.onNodeWithContentDescription(cancel).performClick()
            waitForText(stopped)
            // The surah started on its own before goes on.
            assertEquals(ids.drop(1).toSet(), scheduler.cancelled.toSet())
            assertTrue(executor.tasks.value[ids[0]]?.isActive == true)
            assertTrue(
                shows(
                    strings.plural(
                        "player:reciterProfile.downloadAll.stoppedMessage",
                        0L,
                        mapOf("count" to strings.formatNumber(0)),
                    ),
                ),
            )
            dismiss(stopped)

            // The cancelled states of the first run must not end the next one before it starts.
            tap(strings.get("common:actions.download"))
            waitFor { ringShown() }
            assertTrue(!shows(stopped))
        }
    }

    @Test
    fun aBatchStillBeingQueuedWhenThePageIsLeftIsKept() = withShell("download_left") {
        val target = target()
        love(target, 1, 2, 3)
        withExecutor { executor, scheduler ->
            var visible by mutableStateOf(true)
            composeRule.setContent {
                Content {
                    val holder = rememberSaveableStateHolder()
                    if (visible) holder.SaveableStateProvider("reciter") { Page(target, executor = executor) }
                }
            }
            showLovedOnly(1, 2, 3)

            val gate = CountDownLatch(1)
            scheduler.gate = gate
            tap(strings.get("common:actions.download"))
            waitFor { scheduler.enqueued.size == 1 }
            visible = false
            waitFor { composeRule.onAllNodesWithTag("reciter_profile_list").fetchSemanticsNodes().isEmpty() }
            gate.countDown()
            waitFor { scheduler.enqueued.size == 3 }
            visible = true

            val cancel = "${strings.get("common:actions.cancel")} ${strings.get("common:actions.download")}"
            waitFor { composeRule.onAllNodesWithContentDescription(cancel).fetchSemanticsNodes().isNotEmpty() }
        }
    }

    @Test
    fun downloadAllTellsWhenItIsCompleteAndWhenThereIsNothingLeft() = withShell("download_complete") {
        val target = target()
        withExecutor { executor, scheduler ->
            openLoved(target, executor, 1, 2)
            tap(strings.get("common:actions.download"))
            waitFor { scheduler.enqueued.size == 2 }
            scheduler.enqueued.map { it.first }.forEach { complete(executor, it) }

            val done = strings.get("player:reciterProfile.downloadAll.completeTitle")
            waitForText(done)
            assertTrue(
                shows(
                    strings.format(
                        "player:reciterProfile.downloadAll.completeMessage",
                        mapOf("reciter" to target.reciter.name),
                    ),
                ),
            )
            dismiss(done)

            tap(strings.get("player:reciterProfile.downloaded"))
            val already = strings.get("player:reciterProfile.downloadAll.alreadyTitle")
            waitForText(already)
            assertTrue(shows(strings.get("player:reciterProfile.downloadAll.alreadyMessage")))
            dismiss(already)

            // With every surah shown, "Downloaded" no longer holds.
            composeRule.onNodeWithTag("surah_controls_loved_filter").performClick()
            waitForText(strings.get("common:actions.download"))
        }
    }

    @Test
    fun downloadAllTellsHowManyFailed() = withShell("download_failed") {
        val target = target()
        withExecutor { executor, scheduler ->
            openLoved(target, executor, 1, 2)
            tap(strings.get("common:actions.download"))
            waitFor { scheduler.enqueued.size == 2 }
            complete(executor, scheduler.spec(taskId(target, 1)))
            executor.onWorkerFailed(taskId(target, 2), "http", "Not found", 404)

            waitForText(strings.get("player:reciterProfile.downloadAll.finishedTitle"))
            assertTrue(
                shows(
                    strings.format(
                        "player:reciterProfile.downloadAll.finishedMessage",
                        mapOf("downloaded" to strings.formatNumber(1), "failed" to strings.formatNumber(1)),
                    ),
                ),
            )
        }
    }

    private fun tapDownloadInOptions(row: String) {
        composeRule.onNodeWithText(row).performTouchInput { longClick() }
        waitFor {
            composeRule.onAllNodesWithTag("surah_option_download_or_remove").fetchSemanticsNodes().isNotEmpty()
        }
        composeRule.onNodeWithTag("surah_option_download_or_remove").performClick()
    }

    @Test
    fun aSurahThatWaitsWithItsBatchCanStillBeChosenByItself() = withShell("download_ahead") {
        val target = target()
        withExecutor { executor, _ ->
            openLoved(target, executor, 1, 2, 3)
            tap("Download")
            val ids = listOf(1, 2, 3).map { taskId(target, it) }
            waitFor { ids.all { executor.isInBatch(it) } }

            tapDownloadInOptions(rowText(3))
            waitFor { !executor.isInBatch(ids[2]) }
            assertEquals(listOf(true, true, false), ids.map(executor::isInBatch))
        }
    }

    @Test
    fun downloadResumesAPausedSurah() = withShell("download_paused") {
        val target = target()
        withExecutor { executor, scheduler ->
            val id = taskId(target, 1)
            executor.enqueueSurah(target.reciter.id, target.streams[0].id, 1)
            executor.pause(id)
            assertEquals(DownloadState.PAUSED, executor.tasks.value[id]?.state)
            composeRule.setContent { Content { Page(target, executor = executor) } }
            waitForText(rowText(1))

            tapDownloadInOptions(rowText(1))
            // The state changes just before the download is scheduled.
            waitFor { scheduler.enqueued.last().second == DownloadEnqueuePolicy.APPEND_OR_REPLACE }
            assertEquals(DownloadState.PENDING, executor.tasks.value[id]?.state)
        }
    }

    private fun goOffline() {
        shadowOf(context.getSystemService(ConnectivityManager::class.java)).setDefaultNetworkActive(false)
    }

    @Test
    fun aDownloadThatCannotStartOfflineIsAnnouncedOnce() = withShell("download_offline") {
        val target = target()
        goOffline()
        withExecutor(hasNoNetwork = { true }) { executor, scheduler ->
            // The activity shows a message for each of these.
            val announced = CopyOnWriteArrayList<String>()
            val collecting = CoroutineScope(Dispatchers.Unconfined).launch {
                executor.failures.collect { announced += it.taskId }
            }
            composeRule.setContent { Content { Page(target, executor = executor) } }
            waitForText(rowText(1))
            ShadowToast.reset()

            tapDownloadInOptions(rowText(1))
            waitFor { announced.isNotEmpty() }
            composeRule.waitForIdle()
            collecting.cancel()

            assertEquals(listOf(taskId(target, 1)), announced.toList())
            assertEquals("messages of the page itself", 0, ShadowToast.shownToastCount())
            assertTrue(scheduler.enqueued.isEmpty())
        }
    }

    @Test
    fun aPausedDownloadThatWaitsForAConnectionSaysWhy() = withShell("download_offline_paused") {
        val target = target()
        var isOffline = false
        withExecutor(hasNoNetwork = { isOffline }) { executor, scheduler ->
            executor.enqueueSurah(target.reciter.id, target.streams[0].id, 1)
            executor.pause(taskId(target, 1))
            isOffline = true
            goOffline()
            composeRule.setContent { Content { Page(target, executor = executor) } }
            waitForText(rowText(1))
            ShadowToast.reset()

            tapDownloadInOptions(rowText(1))
            waitFor { scheduler.enqueued.last().second == DownloadEnqueuePolicy.APPEND_OR_REPLACE }
            composeRule.waitForIdle()
            assertEquals(strings.get("common:status.offline"), ShadowToast.getTextOfLatestToast())
            assertEquals(1, ShadowToast.shownToastCount())
        }
    }

    @Test
    fun aDownloadStartedOnlineSaysNothing() = withShell("download_online") {
        val target = target()
        val connectivity = context.getSystemService(ConnectivityManager::class.java)
        val capabilities = ShadowNetworkCapabilities.newInstance()
        shadowOf(capabilities).addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        shadowOf(capabilities).addCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
        shadowOf(capabilities).addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
        shadowOf(connectivity).setNetworkCapabilities(connectivity.activeNetwork, capabilities)
        withExecutor { executor, scheduler ->
            composeRule.setContent { Content { Page(target, executor = executor) } }
            waitForText(rowText(1))
            ShadowToast.reset()

            tapDownloadInOptions(rowText(1))
            waitFor { scheduler.enqueued.size == 1 }
            assertEquals(0, ShadowToast.shownToastCount())
        }
    }

    // @ai-start
    // ── Catalogue ────────────────────────────────────────────────────────────

    private fun ReciterUiTestShell.publishCatalogue(vararg rewayat: Triple<String, String, List<Int>>) {
        val streams = rewayat.joinToString(",") { (id, name, surahs) ->
            """{"id":"$id","name":"$name","style":"Murattal","server":"https://cdn.thebayaan.com/$id","surah_list":$surahs}"""
        }
        engine.replaceRecitersFromApiPages(
            listOf("""[{"id":"cat-reciter","name":"Catalogue Reciter","slug":"cat-reciter","rewayat":[$streams]}]"""),
        )
    }

    @Test
    fun aDownloadedCatalogueUpdatesTheOpenPageAndKeepsTheRewayah() = withShell("catalogue_update") {
        val hafs = "cat-hafs" to "Hafs A'n Assem"
        val warsh = "cat-warsh" to "Warsh A'n Nafi'"
        publishCatalogue(Triple(warsh.first, warsh.second, listOf(1)))
        val bridge = RecordingPlayerBridge()
        composeRule.setContent {
            Content {
                ReciterDetailScreen(
                    repository = session.repository,
                    playerBridge = bridge,
                    reciterId = "cat-reciter",
                    onBack = {},
                    engine = engine,
                )
            }
        }
        waitForText(rowText(1))
        assertTrue(!shows(rowText(2)))

        // Hafs now comes first, so the chosen Warsh moves to the second tab.
        publishCatalogue(
            Triple(hafs.first, hafs.second, listOf(1, 2, 3)),
            Triple(warsh.first, warsh.second, listOf(1, 2)),
        )
        val streams = engine.sortReciterRewayatForProfile("cat-reciter")
        assertEquals(listOf(hafs.first, warsh.first), streams.map { it.id })
        session.nativeEngine.dispatchEngineEvent(FfiEngineEvent.CatalogUpdated("api"))

        waitForText(rowText(2))
        waitForText(localizedRewayahTabLabel(streams[0], engine, strings))
        assertTrue("still Warsh, which has no surah 3", !shows(rowText(3)))
        composeRule.onNodeWithText(rowText(2)).performClick()
        waitFor { bridge.commands.any { it is AudioCommand.LoadQueue } }
        val queue = bridge.commands.filterIsInstance<AudioCommand.LoadQueue>().last()
        assertEquals(listOf(warsh.first, warsh.first), queue.tracks.map { it.rewayahId })
        assertEquals(listOf(2, 1), queue.tracks.map { it.surah })
    }
    // @ai-end

    // @ai-start
    @Test
    fun playAllAndShuffleDoNothingWhileNoSurahIsListed() = withShell("play_empty") {
        val target = target()
        val bridge = RecordingPlayerBridge()
        composeRule.setContent { Content { Page(target, bridge) } }
        waitForText(rowText(1))
        composeRule.onNodeWithTag("surah_controls_loved_filter").performClick()
        waitForText(strings.get("player:reciterProfile.noSurahsFound"))

        tap(strings.get("player:reciterProfile.playAll"))
        tap(strings.get("common:actions.shuffle"))
        composeRule.waitForIdle()

        assertTrue(bridge.commands.isEmpty())
    }

    @Test
    fun theActiveRewayahTabIsAnnouncedAsSelected() = withShell("tab_selected") {
        val target = target()
        composeRule.setContent { Content { Page(target) } }
        waitForText(rowText(1))

        composeRule.onNodeWithText(target.secondLabel).assertIsNotSelected().performClick()
        composeRule.waitForIdle()

        composeRule.onNodeWithText(target.secondLabel).assertIsSelected()
    }

    @Test
    @Config(qualifiers = "w1280dp-h900dp-xhdpi")
    fun theTabletDownloadButtonKeepsItsNameWhileABatchRuns() = withShell("hero_download_name") {
        val target = target()
        withExecutor { executor, _ ->
            composeRule.setContent { Content { Page(target, executor = executor) } }
            val download = strings.get("common:actions.download")
            val cancel = "${strings.get("common:actions.cancel")} $download"
            fun shown(label: String) =
                composeRule.onAllNodesWithContentDescription(label).fetchSemanticsNodes().isNotEmpty()
            waitFor { shown(download) }

            composeRule.onNodeWithContentDescription(download).performClick()
            waitFor { shown(cancel) }

            composeRule.onNodeWithContentDescription(cancel).assertHasClickAction()
        }
    }
    // @ai-end

    private companion object {
        const val BLOCKERS = 80
    }
}
