// @ai-generated
package com.bayaan.nativeapp.data.download

import com.bayaan.core.models.DownloadCommitAction
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import java.io.File
import java.io.IOException
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withTimeout
import okhttp3.Cache
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Restarts, batch controls and error paths of [BayaanDownloadExecutor] and its byte transport. */
@OptIn(ExperimentalCoroutinesApi::class)
class DownloadControlTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private class RecordingScheduler : DownloadWorkScheduler {
        val enqueued = CopyOnWriteArrayList<Pair<String, DownloadEnqueuePolicy>>()

        override fun enqueue(
            spec: DownloadSpec,
            title: String,
            requireUnmetered: Boolean,
            initialDelayMs: Long,
            policy: DownloadEnqueuePolicy,
            subtitle: String,
        ) {
            enqueued += spec.taskId to policy
        }

        override fun cancel(taskId: String) = Unit
    }

    private fun TestScope.executor(
        engine: UniFfiBayaanNativeEngine,
        docsDir: File,
        scheduler: DownloadWorkScheduler = RecordingScheduler(),
        onSurahDownloadStarted: ((surahId: Int, reciterId: String) -> Unit)? = null,
        onEngineCall: () -> Unit = {},
        hasNoNetwork: () -> Boolean = { false },
    ): BayaanDownloadExecutor {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        return BayaanDownloadExecutor(
            engineProvider = {
                onEngineCall()
                engine.engine
            },
            documentsDir = docsDir,
            cachesDir = docsDir,
            scheduler = scheduler,
            okHttpClient = OkHttpClient(),
            ioDispatcher = dispatcher,
            scope = CoroutineScope(SupervisorJob() + dispatcher),
            onSurahDownloadStarted = onSurahDownloadStarted,
            hasNoNetwork = hasNoNetwork,
        )
    }

    private fun surahSpec(docsDir: File, finalPath: File = File(docsDir, "001_reciter.mp3")) = DownloadSpec(
        taskId = "surah:reciter:001",
        kind = DownloadKind.SURAH_AUDIO,
        url = "https://example.com/001.mp3",
        partPath = "${finalPath.absolutePath}.part",
        finalPath = finalPath.absolutePath,
        relativePath = finalPath.name,
        expectedBytes = null,
        expectedSha256 = null,
        allowCellular = true,
        metadataJson = """{"reciter_id":"reciter","surah":1}""",
    )

    private fun BayaanDownloadExecutor.enqueue(engine: UniFfiBayaanNativeEngine, spec: DownloadSpec) {
        val plan = engine.engine.downloadPlanTranslation("en.sahih", documentsDir.absolutePath)
        enqueuePlan(
            plan.copy(specs = listOf(spec)),
            labelsByTaskId = mapOf(spec.taskId to ("Al-Fatihah" to "Reciter")),
        )
    }

    @Test
    fun aPausedDownloadAndItsBytesSurviveProcessDeath() = runTest {
        val docsDir = tempFolder.newFolder("restart")
        val spec = surahSpec(docsDir)
        val part = File(spec.partPath).apply { writeBytes(ByteArray(80)) }

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = executor(engine, docsDir)
            executor.enqueue(engine, spec)
            executor.onWorkerStarted(spec.taskId)
            executor.onWorkerProgress(spec.taskId, 80L, 100L)
            executor.pause(spec.taskId)
            executor.close()
        }

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val scheduler = RecordingScheduler()
            val executor = executor(engine, docsDir, scheduler)
            executor.sweepOrphans()

            val restored = executor.tasks.value[spec.taskId]
            assertEquals(DownloadState.PAUSED, restored?.state)
            assertEquals("Al-Fatihah", restored?.title)
            assertEquals(0.8f, restored?.progress ?: 0f, 0.001f)
            assertTrue("The .part file of a paused download must be kept", part.isFile)
            assertTrue("A paused download must not start by itself", scheduler.enqueued.isEmpty())

            executor.resume(spec.taskId)
            assertEquals(listOf(spec.taskId), scheduler.enqueued.map { it.first })
            executor.cancel(spec.taskId)
            executor.close()
        }

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = executor(engine, docsDir)
            assertTrue("A cancelled download must not come back", executor.tasks.value.isEmpty())
            executor.close()
        }
    }

    @Test
    fun aQueuedDownloadIsListedAgainAfterProcessDeath() = runTest {
        val docsDir = tempFolder.newFolder("restart_queued")
        val spec = surahSpec(docsDir)
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = executor(engine, docsDir)
            executor.enqueue(engine, spec)
            executor.close()
        }
        val part = File(spec.partPath).apply { writeBytes(ByteArray(80)) }

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val scheduler = RecordingScheduler()
            val executor = executor(engine, docsDir, scheduler)
            executor.sweepOrphans()

            assertEquals(DownloadState.PENDING, executor.tasks.value[spec.taskId]?.state)
            assertEquals(listOf(spec.taskId to DownloadEnqueuePolicy.KEEP), scheduler.enqueued.toList())
            assertTrue(part.isFile)
            executor.close()
        }
    }

    @Test
    fun theBatchADownloadBelongsToSurvivesProcessDeathResumeAndRetry() = runTest {
        val docsDir = tempFolder.newFolder("restart_batch")
        val specs = (1..3).map { surah ->
            surahSpec(docsDir, File(docsDir, "$surah.mp3")).copy(taskId = "surah:reciter:00$surah")
        }
        fun BayaanDownloadExecutor.marks() = specs.map { isInBatch(it.taskId) }
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = executor(engine, docsDir)
            val plan = engine.engine.downloadPlanTranslation("en.sahih", docsDir.absolutePath)
            executor.enqueuePlan(plan.copy(specs = specs), isBatch = true)
            executor.pause(specs[0].taskId)
            executor.resume(specs[0].taskId)
            executor.onWorkerStarted(specs[0].taskId)
            executor.onWorkerFailed(specs[0].taskId, "timeout", "timeout", null)
            executor.enqueuePlan(plan.copy(specs = listOf(specs[1])))
            // "Download all" once more does not send the chosen one back.
            executor.enqueuePlan(plan.copy(specs = specs), isBatch = true)
            assertEquals(listOf(true, false, true), executor.marks())
            executor.close()
        }

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = executor(engine, docsDir)
            // As a worker that Android starts first does.
            executor.ensureTaskRegistered(specs[2])
            assertEquals(listOf(true, false, true), executor.marks())
            executor.close()
        }
    }

    @Test
    fun theSweepKeepsAPageFontThatIsBeingDownloaded() = runTest {
        val docsDir = tempFolder.newFolder("fonts")
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = executor(engine, docsDir)
            val fontDir = File(docsDir, "qcf-fonts").apply { mkdirs() }
            val current = File(fontDir, "p3-v4.ttf.part").apply { writeBytes(ByteArray(8)) }
            val stale = File(fontDir, "p4-v4.ttf.part").apply {
                writeBytes(ByteArray(8))
                setLastModified(System.currentTimeMillis() - 86_400_000L)
            }

            executor.sweepOrphans()

            assertTrue(current.isFile)
            assertFalse(stale.exists())
            executor.close()
        }
    }

    @Test
    fun downloadOnAPausedTaskResumesItAsANewRun() = runTest {
        val docsDir = tempFolder.newFolder("paused_again")
        val spec = surahSpec(docsDir)
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val scheduler = RecordingScheduler()
            val executor = executor(engine, docsDir, scheduler)
            executor.enqueue(engine, spec)
            val firstRun = executor.runToken(spec.taskId)
            executor.pause(spec.taskId)

            executor.enqueue(engine, spec)

            assertEquals(DownloadState.PENDING, executor.tasks.value[spec.taskId]?.state)
            assertFalse(executor.isPaused(spec.taskId))
            assertEquals(2, scheduler.enqueued.size)
            assertNotEquals(firstRun, executor.runToken(spec.taskId))
            executor.close()
        }
    }

    @Test
    fun resumeDuringATransferKeepsItsWorkerInCharge() = runTest {
        val docsDir = tempFolder.newFolder("resume_running")
        val spec = surahSpec(docsDir)
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = executor(engine, docsDir)
            executor.enqueue(engine, spec)
            executor.onWorkerStarted(spec.taskId)
            val run = executor.runToken(spec.taskId)

            executor.resume(spec.taskId)

            assertEquals(run, executor.runToken(spec.taskId))
            executor.close()
        }
    }

    @Test
    fun progressThatArrivesAfterAPauseDoesNotUndoIt() = runTest {
        val docsDir = tempFolder.newFolder("late_progress")
        val spec = surahSpec(docsDir)
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val scheduler = RecordingScheduler()
            val executor = executor(engine, docsDir, scheduler)
            executor.enqueue(engine, spec)
            executor.onWorkerStarted(spec.taskId)
            executor.pause(spec.taskId)

            executor.onWorkerProgress(spec.taskId, 50L, 100L)
            assertEquals(DownloadState.PAUSED, executor.refreshFromRust().single().state)

            executor.resume(spec.taskId)
            assertEquals(2, scheduler.enqueued.size)
            executor.close()
        }
    }

    @Test
    fun batchControlsRefreshTheTaskListOnce() = runTest {
        val docsDir = tempFolder.newFolder("batch")
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val calls = AtomicInteger(0)
            val executor = executor(engine, docsDir, onEngineCall = { calls.incrementAndGet() })
            executor.enqueueTafseerEdition("15")
            val ids = executor.tasks.value.keys.toList()
            assertEquals(114, ids.size)

            calls.set(0)
            executor.pauseAll(ids)
            assertEquals(115, calls.get())
            assertTrue(executor.tasks.value.values.all { it.state == DownloadState.PAUSED })

            executor.resumeAll(ids)
            assertTrue(executor.tasks.value.values.all { it.state == DownloadState.PENDING })

            calls.set(0)
            executor.cancelAll(ids)
            assertEquals(115, calls.get())
            assertTrue(executor.tasks.value.values.all { it.state == DownloadState.CANCELLED })
            executor.close()
        }
    }

    @Test
    fun aCommitErrorFailsTheTaskSoItCanBeStartedAgain() = runTest {
        val docsDir = tempFolder.newFolder("commit_error")
        // The parent of the final path is a file, so the staged file cannot be moved there.
        val notADirectory = File(docsDir, "blocked").apply { writeText("x") }
        val spec = surahSpec(docsDir, finalPath = File(notADirectory, "001.mp3"))
            .copy(partPath = File(docsDir, "001.mp3.part").absolutePath)
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val scheduler = RecordingScheduler()
            val executor = executor(engine, docsDir, scheduler)
            val failed = CopyOnWriteArrayList<String>()
            backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
                executor.failures.collect { failed += it.title }
            }
            executor.enqueue(engine, spec)
            executor.onWorkerStarted(spec.taskId)
            File(spec.partPath).writeBytes(ByteArray(16))

            val action = executor.onWorkerStaged(spec.taskId, 16L)

            assertTrue("Got $action", action is DownloadCommitAction.DeleteCorruptAndFail)
            assertEquals(DownloadState.FAILED, executor.tasks.value[spec.taskId]?.state)
            assertEquals(listOf("Al-Fatihah"), failed.toList())
            executor.enqueue(engine, spec)
            assertEquals(2, scheduler.enqueued.size)
            executor.close()
        }
    }

    @Test
    fun aDownloadThatCannotBeQueuedFailsInsteadOfWaitingForever() = runTest {
        val docsDir = tempFolder.newFolder("full-disk")
        val scheduler = object : DownloadWorkScheduler {
            private var report: (String, Throwable) -> Unit = { _, _ -> }

            override fun enqueue(
                spec: DownloadSpec,
                title: String,
                requireUnmetered: Boolean,
                initialDelayMs: Long,
                policy: DownloadEnqueuePolicy,
                subtitle: String,
            ) = report(spec.taskId, IllegalStateException("database or disk is full"))

            override fun cancel(taskId: String) = Unit

            override fun onEnqueueFailed(listener: (taskId: String, error: Throwable) -> Unit) {
                report = listener
            }
        }
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = executor(engine, docsDir, scheduler)
            val failed = CopyOnWriteArrayList<String?>()
            backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
                executor.failures.collect { failed += it.errorCode }
            }
            val spec = surahSpec(docsDir)
            executor.enqueue(engine, spec)

            assertEquals(DownloadState.FAILED, executor.tasks.value[spec.taskId]?.state)
            assertEquals(listOf<String?>("disk_full"), failed.toList())
            executor.close()
        }
    }

    @Test
    fun aFullDiskIsToldFromALostNetwork() {
        assertTrue(isDiskFull(IOException("write failed: ENOSPC (No space left on device)")))
        assertTrue(isDiskFull(RuntimeException(IOException("write failed: ENOSPC (No space left on device)"))))
        assertFalse(isDiskFull(IOException("unexpected end of stream")))
    }

    // @ai-start
    @Test
    fun aSurahStartedWithoutANetworkFailsAtOnceAndCanBeStartedAgain() = runTest {
        val docsDir = tempFolder.newFolder("offline")
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("offline_session"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine
            val reciterId = engine.engine.listRecitersSortedByName(false).first().id
            val scheduler = RecordingScheduler()
            val started = CopyOnWriteArrayList<String>()
            var offline = true
            val executor = executor(
                engine,
                docsDir,
                scheduler,
                onSurahDownloadStarted = { _, id -> started += id },
                hasNoNetwork = { offline },
            )
            val failed = CopyOnWriteArrayList<String?>()
            backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
                executor.failures.collect { failed += it.errorCode }
            }

            val refused = executor.enqueueSurah(reciterId, rewayatId = null, surah = 1).single()

            assertEquals(DownloadState.FAILED, refused.state)
            assertEquals(DownloadState.FAILED, executor.tasks.value[refused.taskId]?.state)
            assertEquals(listOf<String?>("offline"), failed.toList())
            assertEquals(
                engine.engine.translate("sheets:options.downloadOfflineHint"),
                executor.tasks.value[refused.taskId]?.errorMessage,
            )
            assertTrue("No work may wait for a network", scheduler.enqueued.isEmpty())
            assertTrue(started.isEmpty())

            executor.resume(refused.taskId)

            assertEquals(DownloadState.FAILED, executor.tasks.value[refused.taskId]?.state)
            assertEquals(listOf<String?>("offline", "offline"), failed.toList())
            assertTrue("A retry may not wait for a network either", scheduler.enqueued.isEmpty())

            offline = false
            val accepted = executor.enqueueSurah(reciterId, rewayatId = null, surah = 1).single()

            assertEquals(DownloadState.PENDING, accepted.state)
            assertEquals(1, scheduler.enqueued.size)
            assertEquals(1, started.size)
            executor.close()
        }
    }
    // @ai-end

    @Test
    fun onlyFinalFailuresAreReported() = runTest {
        val docsDir = tempFolder.newFolder("failures")
        val spec = surahSpec(docsDir)
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = executor(engine, docsDir)
            val failed = CopyOnWriteArrayList<String>()
            backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
                executor.failures.collect { failed += it.title }
            }
            executor.enqueue(engine, spec)
            executor.onWorkerStarted(spec.taskId)
            executor.onWorkerFailed(spec.taskId, "http_503", "Service Unavailable", 503)
            assertTrue(failed.isEmpty())

            executor.onWorkerFailed(spec.taskId, "not_found", "Not Found", 404)
            assertEquals(listOf("Al-Fatihah"), failed.toList())

            executor.enqueue(engine, spec)
            executor.cancel(spec.taskId)
            executor.onWorkerFailed(spec.taskId, "network_io", "closed", null)
            assertEquals(1, failed.size)
            executor.close()
        }
    }

    @Test
    fun everyStartOfASurahDownloadByTheUserIsReportedOnce() = runTest {
        val docsDir = tempFolder.newFolder("started")
        val spec = surahSpec(docsDir)
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val started = CopyOnWriteArrayList<Pair<Int, String>>()
            val executor = executor(
                engine,
                docsDir,
                onSurahDownloadStarted = { surahId, reciterId -> started += surahId to reciterId },
            )
            executor.enqueue(engine, spec)
            assertEquals(listOf(1 to "reciter"), started.toList())

            // Neither a second tap, a resume nor an automatic retry starts another download.
            executor.enqueue(engine, spec)
            executor.pause(spec.taskId)
            executor.resume(spec.taskId)
            executor.pause(spec.taskId)
            executor.enqueue(engine, spec)
            executor.onWorkerStarted(spec.taskId)
            executor.onWorkerFailed(spec.taskId, "http_503", "Service Unavailable", 503)
            executor.scheduleRetry(spec.taskId, 1_000L)
            executor.enqueueTranslation("en.sahih")
            assertEquals(1, started.size)

            executor.onWorkerFailed(spec.taskId, "not_found", "Not Found", 404)
            executor.resume(spec.taskId)
            assertEquals(2, started.size)
            executor.cancel(spec.taskId)
            executor.enqueue(engine, spec)
            assertEquals(3, started.size)
            executor.close()
        }
    }

    @Test
    fun theNotificationNamesTheOnlyActiveDownload() = runTest {
        val docsDir = tempFolder.newFolder("notification")
        val spec = surahSpec(docsDir)
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = executor(engine, docsDir)
            executor.enqueue(engine, spec)
            assertEquals(
                DownloadNotificationSummary(title = "Al-Fatihah", hasOtherDownloads = false),
                executor.notificationSummary(spec.taskId),
            )

            executor.enqueueTafseerEdition("15", titlePrefix = "Al-Tabari")
            val chapterId = executor.tasks.value.values.first { it.kind == DownloadKind.TAFSEER_CHAPTER }.taskId
            assertEquals(true, executor.notificationSummary(spec.taskId)?.hasOtherDownloads)
            executor.cancel(spec.taskId)
            assertEquals(
                "An edition counts as one item",
                DownloadNotificationSummary(title = "Al-Tabari", hasOtherDownloads = false, percent = 0),
                executor.notificationSummary(chapterId),
            )
            executor.close()
        }
    }

    @Test
    fun cancellationAbortsAReadThatWaitsForTheNetwork() = runBlocking {
        val server = MockWebServer()
        server.start()
        try {
            server.enqueue(
                MockResponse()
                    .setHeader("Content-Length", "1000")
                    .setBody("x".repeat(1000))
                    .throttleBody(10L, 4L, TimeUnit.SECONDS),
            )
            val downloader = ResumableFileDownloader(
                okHttpClient = OkHttpClient.Builder().readTimeout(60, TimeUnit.SECONDS).build(),
            )
            val part = File(tempFolder.newFolder("stalled"), "a.mp3.part")
            val job = launch(Dispatchers.Default, start = CoroutineStart.UNDISPATCHED) {
                downloader.downloadToPart(url = server.url("/a.mp3").toString(), partFile = part)
            }
            withTimeout(10_000L) {
                while (part.length() == 0L) delay(10L)
            }
            withTimeout(2_000L) { job.cancelAndJoin() }
            assertTrue("The received bytes stay for a later Range request", part.length() > 0L)
        } finally {
            server.shutdown()
        }
    }

    @Test
    fun downloadedFilesAreNotWrittenToTheHttpCache() = runBlocking {
        val server = MockWebServer()
        server.start()
        val cache = Cache(tempFolder.newFolder("http_cache"), 1024L * 1024L)
        try {
            server.enqueue(MockResponse().setHeader("Cache-Control", "max-age=3600").setBody("audio"))
            val downloader = ResumableFileDownloader(OkHttpClient.Builder().cache(cache).build())
            val part = File(tempFolder.newFolder("uncached"), "a.mp3.part")

            val result = downloader.downloadToPart(server.url("/a.mp3").toString(), part)

            assertTrue("Got $result", result is TransferResult.Staged)
            assertEquals(0, cache.writeSuccessCount())
            assertEquals(0, cache.writeAbortCount())
        } finally {
            cache.close()
            server.shutdown()
        }
    }
}
