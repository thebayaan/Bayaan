package com.bayaan.nativeapp.data.download

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkInfo
import androidx.test.core.app.ApplicationProvider
import androidx.work.ListenableWorker
import androidx.work.WorkInfo
import androidx.work.testing.TestListenableWorkerBuilder
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.DownloadCommitAction
import com.bayaan.core.models.DownloadRetryDecision
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okio.Buffer
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowNetworkInfo

/**
 * Robolectric + AndroidX WorkManager tests exercising real [AssetDownloadWorker.doWork]
 * against live Rust `DownloadCoordinator` + [MockWebServer]:
 * - Verifies `DownloadRetryDecision.Retry` uses `APPEND_OR_REPLACE`, never triggers
 *   `onWorkerCancelled`, keeps Rust state `PENDING`, and preserves `.part` bytes for HTTP `Range` resume.
 * - Verifies retry handoff cancellation never invokes `onWorkerCancelled` or deletes `.part`.
 * - Verifies process-death restart with serialized `DownloadSpec` inputData re-registers into a
 *   brand-new Rust engine, runs post-commit hooks, and rejects corrupt translation JSON cleanly.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = BayaanApplication::class)
class AssetDownloadWorkerTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private lateinit var server: MockWebServer
    private lateinit var context: Context
    private var previousBridge: DownloadCoordinatorBridge? = null

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        previousBridge = DownloadWorkerBridge.bridge
        server = MockWebServer()
        server.start()
        DownloadWorkerBridge.configureClient(
            OkHttpClient.Builder()
                .connectTimeout(3, TimeUnit.SECONDS)
                .readTimeout(3, TimeUnit.SECONDS)
                .build(),
        )
    }

    @After
    fun tearDown() {
        DownloadWorkerBridge.bridge = previousBridge
        server.shutdown()
    }

    private data class ScheduledWork(
        val spec: DownloadSpec,
        val delayMs: Long,
        val policy: DownloadEnqueuePolicy,
    )

    private class RecordingScheduler : DownloadWorkScheduler {
        val scheduled = CopyOnWriteArrayList<ScheduledWork>()
        val cancelled = CopyOnWriteArrayList<String>()

        override fun enqueue(
            spec: DownloadSpec,
            title: String,
            requireUnmetered: Boolean,
            initialDelayMs: Long,
            policy: DownloadEnqueuePolicy,
            subtitle: String,
        ) {
            scheduled += ScheduledWork(spec = spec, delayMs = initialDelayMs, policy = policy)
        }

        override fun cancel(taskId: String) {
            cancelled += taskId
        }
    }

    private fun sha256Hex(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256")
            .digest(bytes)
            .joinToString("") { "%02x".format(it) }

    @Test
    fun workerRetryHandoffPreservesPartFileAndNeverCallsOnWorkerCancelled() = runBlocking {
        val docsDir = tempFolder.newFolder("worker_retry_docs")
        val cacheDir = tempFolder.newFolder("worker_retry_cache")
        val scheduler = RecordingScheduler()
        val cancelCalls = AtomicInteger(0)

        val partialPrefix = "PARTIAL-BYTES-FOR-RANGE-RESUME".toByteArray(Charsets.UTF_8)
        val partFile = File(docsDir, "qcf-fonts/p5-v4.ttf.part").apply {
            parentFile?.mkdirs()
            writeBytes(partialPrefix)
        }
        val finalFile = File(docsDir, "qcf-fonts/p5-v4.ttf")

        server.enqueue(MockResponse().setResponseCode(503).setBody("Temporarily Unavailable"))

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = BayaanDownloadExecutor(
                engineProvider = { engine.engine },
                documentsDir = docsDir,
                cachesDir = cacheDir,
                scheduler = scheduler,
                okHttpClient = DownloadWorkerBridge.okHttpClient(context),
                engineEvents = engine.engineEvents,
            )
            val spyingBridge = object : DownloadCoordinatorBridge by executor {
                override fun onWorkerCancelled(taskId: String) {
                    cancelCalls.incrementAndGet()
                    executor.onWorkerCancelled(taskId)
                }
            }
            DownloadWorkerBridge.bridge = spyingBridge

            val basePlan = engine.engine.downloadPlanQcfFont(5u, docsDir.absolutePath)
            val baseSpec = basePlan.specs.first()
            val spec = baseSpec.copy(
                url = server.url("/qcf/p5-v4.ttf").toString(),
                partPath = partFile.absolutePath,
                finalPath = finalFile.absolutePath,
            )
            executor.enqueuePlan(basePlan.copy(specs = listOf(spec)))
            scheduler.scheduled.clear()

            val worker = TestListenableWorkerBuilder<AssetDownloadWorker>(context)
                .setInputData(
                    AssetDownloadWorker.buildInputData(
                        spec = spec,
                        title = "Mushaf Page 5",
                        subtitle = "QCF V4 Font",
                        requireUnmetered = false,
                    ),
                )
                .build()

            val result = worker.doWork()
            assertTrue("Expected Result.Success on retry handoff, got $result", result is ListenableWorker.Result.Success)
            assertTrue(
                "Expected KEY_RETRY_SCHEDULED=true",
                result.outputData.getBoolean(AssetDownloadWorker.KEY_RETRY_SCHEDULED, false),
            )
            assertEquals("onWorkerCancelled MUST NOT be called on retry handoff", 0, cancelCalls.get())
            assertEquals("Expected one chained retry enqueue", 1, scheduler.scheduled.size)
            assertEquals(
                "Retry MUST enqueue with APPEND_OR_REPLACE so active worker never self-cancels",
                DownloadEnqueuePolicy.APPEND_OR_REPLACE,
                scheduler.scheduled.first().policy,
            )
            assertTrue("Retry delay must be > 0 ms", scheduler.scheduled.first().delayMs > 0L)
            assertEquals(
                "Rust task state must stay PENDING for retry (NOT CANCELLED)",
                DownloadState.PENDING,
                executor.tasks.value[spec.taskId]?.state,
            )
            assertTrue("Resumable .part file MUST be preserved for Range resume", partFile.isFile)
            assertArrayEquals(partialPrefix, partFile.readBytes())
            executor.close()
        }
    }

    @Test
    fun workerCancellationDuringRetryHandoffPreservesPartFileAndSkipsCancelCallback() = runBlocking {
        val docsDir = tempFolder.newFolder("worker_retry_cancel_docs")
        val partialPrefix = "KEEP-PART-DURING-RETRY-CANCEL".toByteArray(Charsets.UTF_8)
        val partFile = File(docsDir, "qcf-fonts/p6-v4.ttf.part").apply {
            parentFile?.mkdirs()
            writeBytes(partialPrefix)
        }
        val finalFile = File(docsDir, "qcf-fonts/p6-v4.ttf")
        val cancelCalls = AtomicInteger(0)

        server.enqueue(MockResponse().setResponseCode(503).setBody("Service Unavailable"))

        val spec = DownloadSpec(
            taskId = "qcf_font:p6",
            kind = com.bayaan.core.models.DownloadKind.QCF_FONT,
            url = server.url("/qcf/p6-v4.ttf").toString(),
            partPath = partFile.absolutePath,
            finalPath = finalFile.absolutePath,
            relativePath = "qcf-fonts/p6-v4.ttf",
            expectedBytes = null,
            expectedSha256 = null,
            allowCellular = true,
            metadataJson = """{"page":6}""",
        )

        DownloadWorkerBridge.bridge = object : DownloadCoordinatorBridge {
            override fun isPaused(taskId: String): Boolean = false
            override fun isRetryScheduled(taskId: String): Boolean = true
            override fun ensureTaskRegistered(
                spec: DownloadSpec,
                title: String,
                subtitle: String,
                requireUnmetered: Boolean,
            ) = Unit
            override fun onWorkerStarted(taskId: String) = Unit
            override fun onWorkerProgress(taskId: String, bytesDone: Long, bytesTotal: Long?) = Unit
            override fun onWorkerStaged(taskId: String, headerExpectedBytes: Long?): DownloadCommitAction =
                error("unexpected stage")
            override fun onWorkerPaused(taskId: String) = Unit
            override fun onWorkerFailed(
                taskId: String,
                errorCode: String,
                errorMessage: String,
                httpStatusCode: Int?,
            ): DownloadRetryDecision = DownloadRetryDecision.Retry(delayMs = 1_000uL, nextAttempt = 2u)
            override fun onWorkerCancelled(taskId: String) {
                cancelCalls.incrementAndGet()
            }
            override fun scheduleRetry(taskId: String, delayMs: Long) {
                throw CancellationException("Simulated cancellation during retry scheduling")
            }
        }

        val worker = TestListenableWorkerBuilder<AssetDownloadWorker>(context)
            .setInputData(AssetDownloadWorker.buildInputData(spec, title = "Mushaf Page 6"))
            .build()

        var threwCancellation = false
        try {
            worker.doWork()
        } catch (_: CancellationException) {
            threwCancellation = true
        }
        assertTrue("CancellationException must still propagate", threwCancellation)
        assertEquals("onWorkerCancelled must NOT run when retryScheduled is true", 0, cancelCalls.get())
        assertTrue("Resumable .part file MUST survive retry-handoff cancellation", partFile.isFile)
        assertArrayEquals(partialPrefix, partFile.readBytes())
    }

    @Test
    fun workerExecutesAcrossProcessDeathAndFailsCleanlyOnCorruptTranslationJson() = runBlocking {
        val assetsDir = tempFolder.newFolder("worker_restart_assets")
        val docsDir = tempFolder.newFolder("worker_restart_docs")
        val cacheDir = tempFolder.newFolder("worker_restart_cache")
        val userDb = File(tempFolder.root, "worker_restart_user.db")

        val validBytes = "VALID-QCF-AFTER-PROCESS-DEATH".toByteArray(Charsets.UTF_8)
        val validSpec = DownloadSpec(
            taskId = "qcf_font:p9",
            kind = com.bayaan.core.models.DownloadKind.QCF_FONT,
            url = server.url("/qcf/p9-v4.ttf").toString(),
            partPath = File(docsDir, "qcf-fonts/p9-v4.ttf.part").absolutePath,
            finalPath = File(docsDir, "qcf-fonts/p9-v4.ttf").absolutePath,
            relativePath = "qcf-fonts/p9-v4.ttf",
            expectedBytes = validBytes.size.toULong(),
            expectedSha256 = sha256Hex(validBytes),
            allowCellular = true,
            metadataJson = """{"page":9}""",
        )
        val validData = AssetDownloadWorker.buildInputData(validSpec, title = "Mushaf Page 9")

        val corruptJsonBytes = "{invalid-json-payload".toByteArray(Charsets.UTF_8)
        val corruptTranslationSpec = DownloadSpec(
            taskId = "translation:en.sahih",
            kind = com.bayaan.core.models.DownloadKind.TRANSLATION,
            url = server.url("/translations/en.sahih.json").toString(),
            partPath = File(docsDir, "translations/en.sahih.json.part").absolutePath,
            finalPath = File(docsDir, "translations/en.sahih.json").absolutePath,
            relativePath = "translations/en.sahih.json",
            expectedBytes = corruptJsonBytes.size.toULong(),
            expectedSha256 = sha256Hex(corruptJsonBytes),
            allowCellular = true,
            metadataJson = """{"edition_id":"en.sahih"}""",
        )
        val corruptData = AssetDownloadWorker.buildInputData(corruptTranslationSpec, title = "Saheeh")

        server.enqueue(
            MockResponse()
                .setResponseCode(200)
                .setHeader("Content-Length", validBytes.size.toString())
                .setBody(Buffer().write(validBytes)),
        )
        server.enqueue(
            MockResponse()
                .setResponseCode(200)
                .setHeader("Content-Length", corruptJsonBytes.size.toString())
                .setBody(Buffer().write(corruptJsonBytes)),
        )

        // Fresh engine + fresh executor (never called enqueuePlan — simulating cold process restart).
        val engine = UniFfiBayaanNativeEngine(
            initialEngine = BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDb.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
            assetsRootDir = assetsDir,
        )
        try {
            val committedIds = CopyOnWriteArrayList<String>()
            val executor = BayaanDownloadExecutor(
                engineProvider = { engine.engine },
                documentsDir = docsDir,
                cachesDir = cacheDir,
                scheduler = RecordingScheduler(),
                okHttpClient = DownloadWorkerBridge.okHttpClient(context),
                engineEvents = engine.engineEvents,
                onFileCommitted = { spec, _ -> committedIds += spec.taskId },
            )
            DownloadWorkerBridge.bridge = executor

            val okWorker = TestListenableWorkerBuilder<AssetDownloadWorker>(context)
                .setInputData(validData)
                .build()
            val okResult = okWorker.doWork()
            assertTrue("Expected Result.Success after restart, got $okResult", okResult is ListenableWorker.Result.Success)
            assertArrayEquals(validBytes, File(validSpec.finalPath).readBytes())
            assertEquals(listOf("qcf_font:p9"), committedIds.toList())

            val badWorker = TestListenableWorkerBuilder<AssetDownloadWorker>(context)
                .setInputData(corruptData)
                .build()
            val badResult = badWorker.doWork()
            assertTrue(
                "Corrupt translation JSON MUST return Result.Failure, got $badResult",
                badResult is ListenableWorker.Result.Failure,
            )
            assertFalse("Corrupt translation file must not remain on disk", File(corruptTranslationSpec.finalPath).exists())
            assertEquals(DownloadState.FAILED, executor.tasks.value[corruptTranslationSpec.taskId]?.state)
            assertEquals("onFileCommitted must not run for failed import", listOf("qcf_font:p9"), committedIds.toList())
            executor.close()
        } finally {
            engine.close()
        }
    }

    @Test
    fun workerOsConstraintPreemptionPreservesPartFileKeepsTaskNonTerminalAndResumesViaRange() = runBlocking {
        // @ai-start
        val connectivity = ApplicationProvider.getApplicationContext<Context>()
            .getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        shadowOf(connectivity).setActiveNetworkInfo(
            ShadowNetworkInfo.newInstance(
                NetworkInfo.DetailedState.CONNECTED,
                ConnectivityManager.TYPE_WIFI,
                0,
                true,
                NetworkInfo.State.CONNECTED,
            ),
        )
        // @ai-end
        val docsDir = tempFolder.newFolder("worker_preempt_docs")
        val cacheDir = tempFolder.newFolder("worker_preempt_cache")
        val scheduler = RecordingScheduler()
        val cancelCalls = AtomicInteger(0)
        val preemptCalls = AtomicInteger(0)

        val fullPayload = ByteArray(128 * 1024) { (it % 251).toByte() }
        val expectedSha = sha256Hex(fullPayload)
        val partFile = File(docsDir, "qcf-fonts/p12-v4.ttf.part")
        val finalFile = File(docsDir, "qcf-fonts/p12-v4.ttf")

        // Stream 16 KB chunks so the worker reliably fires onWorkerProgress mid-transfer before completion.
        server.enqueue(
            MockResponse()
                .setResponseCode(200)
                .setHeader("Content-Length", fullPayload.size.toString())
                .setBody(Buffer().write(fullPayload))
                .throttleBody(16L * 1024L, 50L, TimeUnit.MILLISECONDS),
        )

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = BayaanDownloadExecutor(
                engineProvider = { engine.engine },
                documentsDir = docsDir,
                cachesDir = cacheDir,
                scheduler = scheduler,
                okHttpClient = DownloadWorkerBridge.okHttpClient(context),
                engineEvents = engine.engineEvents,
            )

            val basePlan = engine.engine.downloadPlanQcfFont(12u, docsDir.absolutePath)
            val spec = basePlan.specs.first().copy(
                url = server.url("/qcf/p12-v4.ttf").toString(),
                partPath = partFile.absolutePath,
                finalPath = finalFile.absolutePath,
                expectedBytes = fullPayload.size.toULong(),
                expectedSha256 = expectedSha,
            )
            executor.enqueuePlan(basePlan.copy(specs = listOf(spec)))

            val worker1 = TestListenableWorkerBuilder<AssetDownloadWorker>(context)
                .setInputData(
                    AssetDownloadWorker.buildInputData(
                        spec = spec,
                        title = "Mushaf Page 12",
                        subtitle = "QCF V4 Font",
                        requireUnmetered = true,
                    ),
                )
                .build()

            val cancelledOnce = AtomicBoolean(false)
            val workerJobRef = AtomicReference<Job?>(null)

            val spyingBridge = object : DownloadCoordinatorBridge by executor {
                override fun onWorkerProgress(taskId: String, bytesDone: Long, bytesTotal: Long?) {
                    executor.onWorkerProgress(taskId, bytesDone, bytesTotal)
                    if (bytesDone > 0L && cancelledOnce.compareAndSet(false, true)) {
                        worker1.stopReasonOverride = WorkInfo.STOP_REASON_CONSTRAINT_CONNECTIVITY
                        workerJobRef.get()?.cancel(CancellationException("Simulated Wi-Fi constraint loss"))
                    }
                }

                override fun onWorkerPreempted(taskId: String) {
                    preemptCalls.incrementAndGet()
                    executor.onWorkerPreempted(taskId)
                }

                override fun onWorkerCancelled(taskId: String) {
                    cancelCalls.incrementAndGet()
                    executor.onWorkerCancelled(taskId)
                }
            }
            DownloadWorkerBridge.bridge = spyingBridge

            val workerJob = launch(Dispatchers.Default, start = CoroutineStart.LAZY) {
                worker1.doWork()
            }
            workerJobRef.set(workerJob)
            workerJob.start()
            workerJob.join()

            assertTrue("Expected preemption to cancel worker mid-transfer", cancelledOnce.get())
            assertEquals("OS preemption MUST NOT call onWorkerCancelled", 0, cancelCalls.get())
            assertEquals("OS preemption MUST call onWorkerPreempted", 1, preemptCalls.get())
            assertEquals(
                "Rust task MUST stay non-terminal PENDING after OS preemption",
                DownloadState.PENDING,
                executor.tasks.value[spec.taskId]?.state,
            )
            assertTrue("Resumable .part file MUST survive OS constraint loss", partFile.isFile)
            val preservedBytes = partFile.length()
            assertTrue(
                "Expected partial bytes preserved (0 < $preservedBytes < ${fullPayload.size})",
                preservedBytes in 1L until fullPayload.size.toLong(),
            )
            assertEquals(
                "Rust downloadPlanOrphanSweep MUST protect non-terminal .part file",
                0,
                executor.sweepOrphans(),
            )
            assertTrue(partFile.isFile)

            // Drain initial request and verify WorkManager auto-resume continues via HTTP 206 Range.
            server.takeRequest(5, TimeUnit.SECONDS)
            val remainder = fullPayload.copyOfRange(preservedBytes.toInt(), fullPayload.size)
            server.enqueue(
                MockResponse()
                    .setResponseCode(206)
                    .setHeader("Content-Range", "bytes $preservedBytes-${fullPayload.size - 1}/${fullPayload.size}")
                    .setHeader("Content-Length", remainder.size.toString())
                    .setBody(Buffer().write(remainder)),
            )

            DownloadWorkerBridge.bridge = executor
            val worker2 = TestListenableWorkerBuilder<AssetDownloadWorker>(context)
                .setInputData(
                    AssetDownloadWorker.buildInputData(
                        spec = spec,
                        title = "Mushaf Page 12",
                        subtitle = "QCF V4 Font",
                        requireUnmetered = true,
                    ),
                )
                .build()
            val resumedResult = worker2.doWork()
            assertTrue("Expected Result.Success on Range resume, got $resumedResult", resumedResult is ListenableWorker.Result.Success)
            val resumedReq = server.takeRequest(5, TimeUnit.SECONDS)
            assertEquals("bytes=$preservedBytes-", resumedReq?.getHeader("Range"))
            assertTrue("Final committed file must exist", finalFile.isFile)
            assertFalse("Staged .part file must be renamed away", partFile.exists())
            assertArrayEquals(fullPayload, finalFile.readBytes())
            assertEquals(DownloadState.COMPLETED, executor.tasks.value[spec.taskId]?.state)
            executor.close()
        }
    }

    // @ai-start
    private fun useNetwork(type: Int?) {
        val connectivity = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        shadowOf(connectivity).setDefaultNetworkActive(type != null)
        shadowOf(connectivity).setActiveNetworkInfo(
            type?.let {
                ShadowNetworkInfo.newInstance(
                    NetworkInfo.DetailedState.CONNECTED,
                    it,
                    0,
                    true,
                    NetworkInfo.State.CONNECTED,
                )
            },
        )
    }

    /** Runs the worker of a queued download where it may not use the network, then changes the network. */
    private fun withoutAUsableNetwork(
        requireUnmetered: Boolean,
        check: (ListenableWorker.Result, RecordingScheduler, BayaanDownloadExecutor) -> Unit,
    ) = runBlocking {
        val docsDir = tempFolder.newFolder()
        val scheduler = RecordingScheduler()
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = BayaanDownloadExecutor(
                engineProvider = { engine.engine },
                documentsDir = docsDir,
                cachesDir = tempFolder.newFolder(),
                scheduler = scheduler,
                okHttpClient = OkHttpClient(),
                engineEvents = engine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
            )
            DownloadWorkerBridge.bridge = executor
            val plan = engine.engine.downloadPlanQcfFont(12u, docsDir.absolutePath)
            executor.enqueuePlan(plan, wifiOnlyOverride = requireUnmetered)
            scheduler.scheduled.clear()
            val result = TestListenableWorkerBuilder<AssetDownloadWorker>(context)
                .setInputData(
                    AssetDownloadWorker.buildInputData(
                        spec = plan.specs.first(),
                        title = "Mushaf Page 12",
                        subtitle = "QCF V4 Font",
                        requireUnmetered = requireUnmetered,
                    ),
                )
                .build()
                .doWork()
            assertEquals("Nothing was fetched", 0, server.requestCount)
            assertEquals(DownloadState.PENDING, executor.tasks.value.values.single().state)
            check(result, scheduler, executor)
            executor.close()
        }
    }

    @Test
    fun aWifiOnlyDownloadOnMobileDataWaitsAndStartsWithTheNextNetwork() {
        useNetwork(ConnectivityManager.TYPE_MOBILE)
        withoutAUsableNetwork(requireUnmetered = true) { result, scheduler, executor ->
            assertTrue("$result", result is ListenableWorker.Result.Retry)
            assertTrue(scheduler.scheduled.isEmpty())

            executor.onNetworkChanged(waitsInVain = false)
            assertEquals(listOf(DownloadEnqueuePolicy.REPLACE), scheduler.scheduled.map { it.policy })
            executor.onNetworkChanged(waitsInVain = false)
            assertEquals("It waits no longer", 1, scheduler.scheduled.size)
        }
    }

    @Test
    @Config(sdk = [27])
    fun beforeAndroid9AWorkerWithoutANetworkLeavesTheWaitingToAndroid() {
        useNetwork(null)
        withoutAUsableNetwork(requireUnmetered = false) { result, scheduler, executor ->
            assertTrue("$result", result is ListenableWorker.Result.Success)
            val again = scheduler.scheduled.single()
            assertEquals(DownloadEnqueuePolicy.APPEND_OR_REPLACE, again.policy)
            assertEquals(0L, again.delayMs)

            // The network that comes back fails Android's check: each network starts it again.
            executor.onNetworkChanged(waitsInVain = true)
            executor.onNetworkChanged(waitsInVain = true)
            assertEquals(3, scheduler.scheduled.size)
        }
    }
    // @ai-end

    @Test
    fun workerExplicitUserCancelCancelsRustTaskAndDeletesPartFile() = runBlocking {
        val docsDir = tempFolder.newFolder("worker_user_cancel_docs")
        val cacheDir = tempFolder.newFolder("worker_user_cancel_cache")
        val scheduler = RecordingScheduler()
        val cancelCalls = AtomicInteger(0)
        val preemptCalls = AtomicInteger(0)

        val fullPayload = ByteArray(128 * 1024) { (it % 239).toByte() }
        val partFile = File(docsDir, "qcf-fonts/p13-v4.ttf.part")
        val finalFile = File(docsDir, "qcf-fonts/p13-v4.ttf")

        server.enqueue(
            MockResponse()
                .setResponseCode(200)
                .setHeader("Content-Length", fullPayload.size.toString())
                .setBody(Buffer().write(fullPayload))
                .throttleBody(16L * 1024L, 50L, TimeUnit.MILLISECONDS),
        )

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = BayaanDownloadExecutor(
                engineProvider = { engine.engine },
                documentsDir = docsDir,
                cachesDir = cacheDir,
                scheduler = scheduler,
                okHttpClient = DownloadWorkerBridge.okHttpClient(context),
                engineEvents = engine.engineEvents,
            )

            val basePlan = engine.engine.downloadPlanQcfFont(13u, docsDir.absolutePath)
            val spec = basePlan.specs.first().copy(
                url = server.url("/qcf/p13-v4.ttf").toString(),
                partPath = partFile.absolutePath,
                finalPath = finalFile.absolutePath,
                expectedBytes = fullPayload.size.toULong(),
            )
            executor.enqueuePlan(basePlan.copy(specs = listOf(spec)))

            val worker = TestListenableWorkerBuilder<AssetDownloadWorker>(context)
                .setInputData(AssetDownloadWorker.buildInputData(spec, title = "Mushaf Page 13"))
                .build()

            val cancelledOnce = AtomicBoolean(false)
            val workerJobRef = AtomicReference<Job?>(null)

            val spyingBridge = object : DownloadCoordinatorBridge by executor {
                override fun onWorkerProgress(taskId: String, bytesDone: Long, bytesTotal: Long?) {
                    executor.onWorkerProgress(taskId, bytesDone, bytesTotal)
                    if (bytesDone > 0L && cancelledOnce.compareAndSet(false, true)) {
                        // Simulate API 24-30 STOP_REASON_UNKNOWN to prove coordinator.isCancelled()
                        // alone handles explicit user cancellation across all API levels.
                        worker.stopReasonOverride = WorkInfo.STOP_REASON_UNKNOWN
                        executor.cancel(taskId)
                        workerJobRef.get()?.cancel(CancellationException("User cancelled download"))
                    }
                }

                override fun onWorkerPreempted(taskId: String) {
                    preemptCalls.incrementAndGet()
                    executor.onWorkerPreempted(taskId)
                }

                override fun onWorkerCancelled(taskId: String) {
                    cancelCalls.incrementAndGet()
                    executor.onWorkerCancelled(taskId)
                }
            }
            DownloadWorkerBridge.bridge = spyingBridge

            val workerJob = launch(Dispatchers.Default, start = CoroutineStart.LAZY) {
                worker.doWork()
            }
            workerJobRef.set(workerJob)
            workerJob.start()
            workerJob.join()

            assertTrue(cancelledOnce.get())
            assertEquals("Explicit user cancel MUST invoke onWorkerCancelled", 1, cancelCalls.get())
            assertEquals("Explicit user cancel MUST NOT call onWorkerPreempted", 0, preemptCalls.get())
            assertEquals(DownloadState.CANCELLED, executor.tasks.value[spec.taskId]?.state)
            assertFalse("Explicit user cancel MUST delete .part file", partFile.exists())
            assertTrue(spec.taskId in scheduler.cancelled)
            assertFalse("cancelledTaskIds must be cleared after cleanup", executor.isCancelled(spec.taskId))
            executor.close()
        }
    }

    @Test
    fun workerCancelledByAppStopReasonCancelsRustTaskAndDeletesPartFile() = runBlocking {
        val docsDir = tempFolder.newFolder("worker_app_cancel_docs")
        val cacheDir = tempFolder.newFolder("worker_app_cancel_cache")
        val cancelCalls = AtomicInteger(0)
        val preemptCalls = AtomicInteger(0)

        val fullPayload = ByteArray(128 * 1024) { (it % 233).toByte() }
        val partFile = File(docsDir, "qcf-fonts/p14-v4.ttf.part")
        val finalFile = File(docsDir, "qcf-fonts/p14-v4.ttf")

        server.enqueue(
            MockResponse()
                .setResponseCode(200)
                .setHeader("Content-Length", fullPayload.size.toString())
                .setBody(Buffer().write(fullPayload))
                .throttleBody(16L * 1024L, 50L, TimeUnit.MILLISECONDS),
        )

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = BayaanDownloadExecutor(
                engineProvider = { engine.engine },
                documentsDir = docsDir,
                cachesDir = cacheDir,
                scheduler = RecordingScheduler(),
                okHttpClient = DownloadWorkerBridge.okHttpClient(context),
                engineEvents = engine.engineEvents,
            )

            val basePlan = engine.engine.downloadPlanQcfFont(14u, docsDir.absolutePath)
            val spec = basePlan.specs.first().copy(
                url = server.url("/qcf/p14-v4.ttf").toString(),
                partPath = partFile.absolutePath,
                finalPath = finalFile.absolutePath,
                expectedBytes = fullPayload.size.toULong(),
            )
            executor.enqueuePlan(basePlan.copy(specs = listOf(spec)))

            val worker = TestListenableWorkerBuilder<AssetDownloadWorker>(context)
                .setInputData(AssetDownloadWorker.buildInputData(spec, title = "Mushaf Page 14"))
                .build()

            val cancelledOnce = AtomicBoolean(false)
            val workerJobRef = AtomicReference<Job?>(null)

            val spyingBridge = object : DownloadCoordinatorBridge by executor {
                override fun onWorkerProgress(taskId: String, bytesDone: Long, bytesTotal: Long?) {
                    executor.onWorkerProgress(taskId, bytesDone, bytesTotal)
                    if (bytesDone > 0L && cancelledOnce.compareAndSet(false, true)) {
                        // Direct WorkManager app cancellation without executor.cancel() pre-marking.
                        worker.stopReasonOverride = WorkInfo.STOP_REASON_CANCELLED_BY_APP
                        workerJobRef.get()?.cancel(CancellationException("WorkManager cancelled by app"))
                    }
                }

                override fun onWorkerPreempted(taskId: String) {
                    preemptCalls.incrementAndGet()
                    executor.onWorkerPreempted(taskId)
                }

                override fun onWorkerCancelled(taskId: String) {
                    cancelCalls.incrementAndGet()
                    executor.onWorkerCancelled(taskId)
                }
            }
            DownloadWorkerBridge.bridge = spyingBridge

            val workerJob = launch(Dispatchers.Default, start = CoroutineStart.LAZY) {
                worker.doWork()
            }
            workerJobRef.set(workerJob)
            workerJob.start()
            workerJob.join()

            assertTrue(cancelledOnce.get())
            assertEquals("STOP_REASON_CANCELLED_BY_APP MUST invoke onWorkerCancelled", 1, cancelCalls.get())
            assertEquals(0, preemptCalls.get())
            assertEquals(DownloadState.CANCELLED, executor.tasks.value[spec.taskId]?.state)
            assertFalse("STOP_REASON_CANCELLED_BY_APP MUST delete .part file", partFile.exists())
            executor.close()
        }
    }
}
