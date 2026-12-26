package com.bayaan.nativeapp.data.download

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.DownloadCommitAction
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadRetryDecision
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okio.Buffer
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Live host-JNI tests verifying the thin Kotlin [BayaanDownloadExecutor] + [ResumableFileDownloader]
 * driven strictly by Rust's `DownloadCoordinator` (`crates/bayaan-content/src/downloads.rs`).
 */
@OptIn(ExperimentalCoroutinesApi::class)
class BayaanDownloadExecutorTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private lateinit var server: MockWebServer

    @Before
    fun setUp() {
        server = MockWebServer()
        server.start()
    }

    @After
    fun tearDown() {
        DownloadWorkerBridge.bridge = null
        server.shutdown()
    }

    private data class RecordedEnqueue(
        val spec: DownloadSpec,
        val title: String,
        val subtitle: String,
        val requireUnmetered: Boolean,
        val initialDelayMs: Long,
        val policy: DownloadEnqueuePolicy,
    )

    private class FakeScheduler : DownloadWorkScheduler {
        val enqueued = CopyOnWriteArrayList<DownloadSpec>()
        val records = CopyOnWriteArrayList<RecordedEnqueue>()
        val cancelled = CopyOnWriteArrayList<String>()

        override fun enqueue(
            spec: DownloadSpec,
            title: String,
            requireUnmetered: Boolean,
            initialDelayMs: Long,
            policy: DownloadEnqueuePolicy,
            subtitle: String,
        ) {
            enqueued += spec
            records += RecordedEnqueue(
                spec = spec,
                title = title,
                subtitle = subtitle,
                requireUnmetered = requireUnmetered,
                initialDelayMs = initialDelayMs,
                policy = policy,
            )
        }

        override fun cancel(taskId: String) {
            cancelled += taskId
        }
    }

    private fun testOkHttp(): OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(3, TimeUnit.SECONDS)
        .readTimeout(3, TimeUnit.SECONDS)
        .build()

    private fun sha256Hex(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256")
            .digest(bytes)
            .joinToString("") { "%02x".format(it) }

    @Test
    fun rustDownloadCoordinatorPlansQcfFontsSurahsAndTilawaAndExecutesAtomicCommitWithSha256() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val scope = CoroutineScope(SupervisorJob() + dispatcher)
        val docsDir = tempFolder.newFolder("docs")
        val cacheDir = tempFolder.newFolder("cache")
        val scheduler = FakeScheduler()

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val committed = CopyOnWriteArrayList<Pair<String, String>>()
            val executor = BayaanDownloadExecutor(
                engineProvider = { engine.engine },
                documentsDir = docsDir,
                cachesDir = cacheDir,
                scheduler = scheduler,
                okHttpClient = testOkHttp(),
                engineEvents = engine.engineEvents,
                onFileCommitted = { spec, finalPath -> committed += spec.taskId to finalPath },
                ioDispatcher = dispatcher,
                scope = scope,
            )

            // 1. Rust QCF V4 font plan carries canonical CDN URL & qcf-fonts/p1-v4.ttf path.
            val qcfPlan = engine.engine.downloadPlanQcfFont(1u, docsDir.absolutePath)
            assertEquals(1, qcfPlan.specs.size)
            val qcfSpec = qcfPlan.specs.first()
            assertEquals(DownloadKind.QCF_FONT, qcfSpec.kind)
            assertTrue("Expected HTTPS QCF CDN URL in ${qcfSpec.url}", qcfSpec.url.startsWith("https://"))
            assertTrue("Expected /p1.ttf in ${qcfSpec.url}", qcfSpec.url.endsWith("/p1.ttf"))
            assertTrue(qcfSpec.finalPath.endsWith("qcf-fonts/p1-v4.ttf"))
            assertTrue(qcfSpec.partPath.endsWith(".part"))

            // 2. Execute direct download against MockWebServer with pinned SHA-256 verified inside Rust.
            val payload = "BAYAAN-VERIFIED-QCF-FONT-BYTES-0123456789".toByteArray(Charsets.UTF_8)
            val expectedSha = sha256Hex(payload)
            server.enqueue(
                MockResponse()
                    .setResponseCode(200)
                    .setBody(Buffer().write(payload))
                    .setHeader("Content-Length", payload.size.toString()),
            )

            val localFinal = File(docsDir, "qcf-fonts/p1-v4.ttf")
            val localPart = File(docsDir, "qcf-fonts/p1-v4.ttf.part")
            val testSpec = qcfSpec.copy(
                url = server.url("/qcf/p1-v4.ttf").toString(),
                partPath = localPart.absolutePath,
                finalPath = localFinal.absolutePath,
                expectedBytes = payload.size.toULong(),
                expectedSha256 = expectedSha,
            )

            val action = executor.executeSpecDirectly(testSpec)
            assertTrue("Expected CommitAtomicRename, got $action", action is DownloadCommitAction.CommitAtomicRename)
            val commit = action as DownloadCommitAction.CommitAtomicRename
            assertEquals(expectedSha, commit.sha256Hex)
            assertEquals(payload.size.toULong(), commit.verifiedBytes)
            assertTrue("Final committed file must exist", localFinal.isFile)
            assertFalse("Staged .part file must be promoted away", localPart.exists())
            assertArrayEquals(payload, localFinal.readBytes())
            assertEquals(1, committed.size)
            assertEquals(DownloadState.COMPLETED, executor.tasks.value[testSpec.taskId]?.state)

            // 3. Corrupt SHA-256 payload is rejected by Rust DownloadCoordinator (DeleteCorruptAndFail).
            val badPayload = "CORRUPTED-PAYLOAD".toByteArray(Charsets.UTF_8)
            server.enqueue(
                MockResponse()
                    .setResponseCode(200)
                    .setBody(Buffer().write(badPayload))
                    .setHeader("Content-Length", badPayload.size.toString()),
            )
            val corruptFinal = File(docsDir, "qcf-fonts/p2-v4.ttf")
            val corruptPart = File(docsDir, "qcf-fonts/p2-v4.ttf.part")
            val corruptSpec = testSpec.copy(
                taskId = "qcf_font:p2",
                url = server.url("/qcf/p2-v4.ttf").toString(),
                partPath = corruptPart.absolutePath,
                finalPath = corruptFinal.absolutePath,
                expectedBytes = badPayload.size.toULong(),
                expectedSha256 = "0".repeat(64),
            )
            val corruptAction = executor.executeSpecDirectly(corruptSpec)
            assertTrue(
                "Expected Rust to reject corrupt SHA-256, got $corruptAction",
                corruptAction is DownloadCommitAction.DeleteCorruptAndFail,
            )
            assertFalse("Corrupt file must NEVER be promoted to finalPath", corruptFinal.exists())
            assertEquals(DownloadState.FAILED, executor.tasks.value[corruptSpec.taskId]?.state)
        }
    }

    @Test
    fun resumableFileDownloaderContinuesFromExistingPartViaHttp206AndRustEvaluatesRetryPolicy() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val scope = CoroutineScope(SupervisorJob() + dispatcher)
        val docsDir = tempFolder.newFolder("resume_docs")
        val cacheDir = tempFolder.newFolder("resume_cache")

        val fullPayload = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ".toByteArray(Charsets.UTF_8)
        val prefix = fullPayload.copyOfRange(0, 10)
        val remainder = fullPayload.copyOfRange(10, fullPayload.size)

        val partFile = File(docsDir, "audio/001.mp3.part").apply {
            parentFile?.mkdirs()
            writeBytes(prefix)
        }

        server.enqueue(
            MockResponse()
                .setResponseCode(206)
                .setHeader("Content-Range", "bytes 10-${fullPayload.size - 1}/${fullPayload.size}")
                .setHeader("Content-Length", remainder.size.toString())
                .setBody(Buffer().write(remainder)),
        )

        val downloader = ResumableFileDownloader(okHttpClient = testOkHttp(), ioDispatcher = dispatcher)
        val transfer = downloader.downloadToPart(
            url = server.url("/audio/001.mp3").toString(),
            partFile = partFile,
        )
        assertTrue(transfer is TransferResult.Staged)
        val staged = transfer as TransferResult.Staged
        assertEquals(fullPayload.size.toLong(), staged.bytesWritten)
        assertEquals(fullPayload.size.toLong(), staged.headerExpectedBytes)
        assertArrayEquals(fullPayload, partFile.readBytes())

        val recorded = server.takeRequest()
        assertEquals("bytes=10-", recorded.getHeader("Range"))

        // Verify Rust retry decision on transient HTTP 503 vs permanent HTTP 404.
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = BayaanDownloadExecutor(
                engineProvider = { engine.engine },
                documentsDir = docsDir,
                cachesDir = cacheDir,
                scheduler = FakeScheduler(),
                okHttpClient = testOkHttp(),
                ioDispatcher = dispatcher,
                scope = scope,
            )
            val plan = engine.engine.downloadPlanTranslation("en.sahih", docsDir.absolutePath)
            executor.enqueuePlan(plan)
            val taskId = plan.specs.first().taskId

            val transientDecision = executor.onWorkerFailed(
                taskId = taskId,
                errorCode = "http_503",
                errorMessage = "Service Unavailable",
                httpStatusCode = 503,
            )
            assertTrue("Expected Retry on HTTP 503, got $transientDecision", transientDecision is DownloadRetryDecision.Retry)

            val permanentDecision = executor.onWorkerFailed(
                taskId = taskId,
                errorCode = "http_404",
                errorMessage = "Not Found",
                httpStatusCode = 404,
            )
            assertTrue("Expected GiveUp on HTTP 404, got $permanentDecision", permanentDecision is DownloadRetryDecision.GiveUp)

            // Orphan sweep cleans up legacy QCF2 files while preserving active/protected files.
            val legacyQcf = File(docsDir, "qcf-fonts/QCF2001.ttf").apply {
                parentFile?.mkdirs()
                writeBytes(byteArrayOf(1, 2, 3))
            }
            val validQcf = File(docsDir, "qcf-fonts/p1-v4.ttf").apply {
                writeBytes(byteArrayOf(4, 5, 6))
            }
            val swept = executor.sweepOrphans()
            assertTrue("Expected orphan sweep to remove legacy QCF2001.ttf", swept >= 1)
            assertFalse(legacyQcf.exists())
            assertTrue("Valid p1-v4.ttf must be preserved by orphan sweep", validQcf.isFile)
        }
    }

    /** A backup restored on a new phone holds the records, not the audio. */
    @Test
    fun recordsOfDownloadsThatAreNotOnThisPhoneAreForgotten() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val docsDir = tempFolder.newFolder("restored_docs")
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = BayaanDownloadExecutor(
                engineProvider = { engine.engine },
                documentsDir = docsDir,
                cachesDir = tempFolder.newFolder("restored_cache"),
                scheduler = FakeScheduler(),
                okHttpClient = testOkHttp(),
                ioDispatcher = dispatcher,
                scope = CoroutineScope(SupervisorJob() + dispatcher),
            )
            fun record(surah: Int, localPath: String) = engine.engine.upsertDownloadedSurah(
                FfiDownloadedSurah(
                    reciterId = "reciter",
                    rewayatId = "rewayah",
                    surahNumber = surah.toUShort(),
                    localPath = localPath,
                    fileSizeBytes = 3uL,
                    downloadedAtMs = 1_000L,
                ),
            )
            File(docsDir, "reciter_001.mp3").writeBytes(byteArrayOf(1, 2, 3))
            File(docsDir, "reciter_002.mp3").writeBytes(byteArrayOf(1, 2, 3))
            record(1, "reciter_001.mp3")
            record(2, "file:///data/user/0/of.an.older.install/files/reciter_002.mp3")
            record(3, "reciter_003.mp3")
            record(4, "/data/user/0/of.an.older.install/files/reciter_004.mp3")

            assertEquals(2, executor.forgetDownloadsWithoutFile())
            assertEquals(listOf(1, 2), engine.engine.listDownloadedSurahs().map { it.surahNumber.toInt() }.sorted())
            assertEquals(0, executor.forgetDownloadsWithoutFile())
        }
    }

    @Test
    fun scheduleRetryUsesAppendOrReplacePolicySoActiveWorkerNeverSelfCancels() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val scope = CoroutineScope(SupervisorJob() + dispatcher)
        val docsDir = tempFolder.newFolder("retry_policy_docs")
        val cacheDir = tempFolder.newFolder("retry_policy_cache")
        val scheduler = FakeScheduler()

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = BayaanDownloadExecutor(
                engineProvider = { engine.engine },
                documentsDir = docsDir,
                cachesDir = cacheDir,
                scheduler = scheduler,
                okHttpClient = testOkHttp(),
                ioDispatcher = dispatcher,
                scope = scope,
            )
            val plan = engine.engine.downloadPlanQcfFont(1u, docsDir.absolutePath)
            executor.enqueuePlan(plan, labelsByTaskId = mapOf(plan.specs.first().taskId to ("Page 1" to "QCF V4")))
            val taskId = plan.specs.first().taskId
            assertEquals(DownloadEnqueuePolicy.KEEP, scheduler.records.last().policy)

            executor.onWorkerStarted(taskId)
            val decision = executor.onWorkerFailed(
                taskId = taskId,
                errorCode = "http_503",
                errorMessage = "Service Unavailable",
                httpStatusCode = 503,
            )
            assertTrue(decision is DownloadRetryDecision.Retry)
            val delayMs = (decision as DownloadRetryDecision.Retry).delayMs.toLong()

            executor.scheduleRetry(taskId, delayMs)
            assertTrue(executor.isRetryScheduled(taskId))
            assertEquals(DownloadEnqueuePolicy.APPEND_OR_REPLACE, scheduler.records.last().policy)
            assertEquals(delayMs, scheduler.records.last().initialDelayMs)
            assertEquals("QCF V4", scheduler.records.last().subtitle)

            executor.onWorkerStarted(taskId)
            assertFalse(executor.isRetryScheduled(taskId))
            executor.close()
        }
    }

    @Test
    fun processRestartReRegistersSerializedDownloadSpecAndRunsPostCommitHooks() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val scope = CoroutineScope(SupervisorJob() + dispatcher)
        val docsDir = tempFolder.newFolder("restart_docs")
        val cacheDir = tempFolder.newFolder("restart_cache")

        val payload = "VERIFIED-POST-RESTART-QCF-BYTES-9876543210".toByteArray(Charsets.UTF_8)
        val expectedSha = sha256Hex(payload)
        val localFinal = File(docsDir, "qcf-fonts/p7-v4.ttf")
        val localPart = File(docsDir, "qcf-fonts/p7-v4.ttf.part")

        // Process 1: plan via Rust and serialize full DownloadSpec into WorkManager Data.
        val serializedInputData = UniFfiBayaanNativeEngine.inMemory().use { engine1 ->
            val planned = engine1.engine.downloadPlanQcfFont(7u, docsDir.absolutePath).specs.first()
            val testSpec = planned.copy(
                url = server.url("/qcf/p7-v4.ttf").toString(),
                partPath = localPart.absolutePath,
                finalPath = localFinal.absolutePath,
                expectedBytes = payload.size.toULong(),
                expectedSha256 = expectedSha,
            )
            AssetDownloadWorker.buildInputData(
                spec = testSpec,
                title = "Mushaf Page 7",
                subtitle = "QCF V4 Font",
                requireUnmetered = true,
            )
        }

        // Process 2: brand-new BayaanEngine + brand-new BayaanDownloadExecutor (empty in-memory maps).
        val restoredSpec = AssetDownloadWorker.readDownloadSpec(serializedInputData)
        assertNotNull("Expected full DownloadSpec to deserialize cleanly", restoredSpec)
        restoredSpec!!
        assertEquals(payload.size.toULong(), restoredSpec.expectedBytes)
        assertEquals(expectedSha, restoredSpec.expectedSha256)
        assertEquals(DownloadKind.QCF_FONT, restoredSpec.kind)
        assertEquals(localFinal.absolutePath, restoredSpec.finalPath)

        server.enqueue(
            MockResponse()
                .setResponseCode(200)
                .setBody(Buffer().write(payload))
                .setHeader("Content-Length", payload.size.toString()),
        )

        UniFfiBayaanNativeEngine.inMemory().use { engine2 ->
            val committed = CopyOnWriteArrayList<Pair<DownloadSpec, String>>()
            val scheduler2 = FakeScheduler()
            val executor2 = BayaanDownloadExecutor(
                engineProvider = { engine2.engine },
                documentsDir = docsDir,
                cachesDir = cacheDir,
                scheduler = scheduler2,
                okHttpClient = testOkHttp(),
                engineEvents = engine2.engineEvents,
                onFileCommitted = { spec, path -> committed += spec to path },
                ioDispatcher = dispatcher,
                scope = scope,
            )

            // Re-register spec cleanly after restart (no BayaanException::NotFound crash!).
            executor2.ensureTaskRegistered(
                spec = restoredSpec,
                title = "Mushaf Page 7",
                subtitle = "QCF V4 Font",
                requireUnmetered = true,
            )
            executor2.onWorkerStarted(restoredSpec.taskId)

            val downloader = ResumableFileDownloader(okHttpClient = testOkHttp(), ioDispatcher = dispatcher)
            val transfer = downloader.downloadToPart(
                url = restoredSpec.url,
                partFile = File(restoredSpec.partPath),
            )
            assertTrue(transfer is TransferResult.Staged)
            val action = executor2.onWorkerStaged(
                restoredSpec.taskId,
                (transfer as TransferResult.Staged).headerExpectedBytes,
            )
            assertTrue("Expected CommitAtomicRename after restart, got $action", action is DownloadCommitAction.CommitAtomicRename)
            assertTrue("Committed file must exist at finalPath", localFinal.isFile)
            assertArrayEquals(payload, localFinal.readBytes())
            assertEquals("Post-commit hook must fire after restart", 1, committed.size)
            assertEquals(restoredSpec.taskId, committed.first().first.taskId)
            assertEquals(DownloadState.COMPLETED, executor2.tasks.value[restoredSpec.taskId]?.state)

            // Also verify failure callback & retry scheduling work cleanly after restart on a fresh task.
            val retrySpec = restoredSpec.copy(
                taskId = "qcf_font:p8",
                partPath = File(docsDir, "qcf-fonts/p8-v4.ttf.part").absolutePath,
                finalPath = File(docsDir, "qcf-fonts/p8-v4.ttf").absolutePath,
            )
            executor2.ensureTaskRegistered(retrySpec, title = "Mushaf Page 8", subtitle = "QCF V4 Font", requireUnmetered = true)
            executor2.onWorkerStarted(retrySpec.taskId)
            val retryDecision = executor2.onWorkerFailed(retrySpec.taskId, "http_503", "Service Unavailable", 503)
            assertTrue(retryDecision is DownloadRetryDecision.Retry)
            executor2.scheduleRetry(retrySpec.taskId, (retryDecision as DownloadRetryDecision.Retry).delayMs.toLong())
            assertEquals(1, scheduler2.records.size)
            assertEquals(DownloadEnqueuePolicy.APPEND_OR_REPLACE, scheduler2.records.first().policy)
            executor2.close()
        }
    }

    @Test
    fun corruptTranslationAndTafseerJsonImportFailsTaskDeletesCorruptFileAndSkipsCommitHook() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val scope = CoroutineScope(SupervisorJob() + dispatcher)
        val assetsDir = tempFolder.newFolder("import_assets")
        val docsDir = tempFolder.newFolder("import_docs")
        val cacheDir = tempFolder.newFolder("import_cache")
        val userDbFile = File(tempFolder.root, "import_user.db")

        val engine = UniFfiBayaanNativeEngine(
            initialEngine = BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = com.bayaan.core.models.LanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
            assetsRootDir = assetsDir,
        )
        try {
            val committed = CopyOnWriteArrayList<String>()
            val executor = BayaanDownloadExecutor(
                engineProvider = { engine.engine },
                documentsDir = docsDir,
                cachesDir = cacheDir,
                scheduler = FakeScheduler(),
                okHttpClient = testOkHttp(),
                engineEvents = engine.engineEvents,
                onFileCommitted = { spec, _ -> committed += spec.taskId },
                ioDispatcher = dispatcher,
                scope = scope,
            )

            // 1. Corrupt translation JSON payload (valid SHA-256 so transfer succeeds, SQLite import fails).
            val corruptTranslationBytes = "{corrupt-translation-json".toByteArray(Charsets.UTF_8)
            server.enqueue(
                MockResponse()
                    .setResponseCode(200)
                    .setBody(Buffer().write(corruptTranslationBytes))
                    .setHeader("Content-Length", corruptTranslationBytes.size.toString()),
            )
            val trPlan = engine.engine.downloadPlanTranslation("en.sahih", docsDir.absolutePath)
            val trSpec = trPlan.specs.first().copy(
                url = server.url("/translations/en.sahih.json").toString(),
                expectedBytes = corruptTranslationBytes.size.toULong(),
                expectedSha256 = sha256Hex(corruptTranslationBytes),
            )
            val trAction = executor.executeSpecDirectly(trSpec)
            assertTrue(
                "Corrupt translation JSON MUST return DeleteCorruptAndFail, got $trAction",
                trAction is DownloadCommitAction.DeleteCorruptAndFail,
            )
            assertFalse("Corrupt translation file must be deleted", File(trSpec.finalPath).exists())
            assertEquals(DownloadState.FAILED, executor.tasks.value[trSpec.taskId]?.state)
            assertTrue("onFileCommitted must NOT fire on failed SQLite import", committed.isEmpty())

            // 2. Corrupt tafseer chapter JSON payload.
            val corruptTafseerBytes = "not-even-json".toByteArray(Charsets.UTF_8)
            server.enqueue(
                MockResponse()
                    .setResponseCode(200)
                    .setBody(Buffer().write(corruptTafseerBytes))
                    .setHeader("Content-Length", corruptTafseerBytes.size.toString()),
            )
            val tfPlan = engine.engine.downloadPlanTafseerChapter("169", 1u, docsDir.absolutePath)
            val tfSpec = tfPlan.specs.first().copy(
                url = server.url("/tafseer/169/1.json").toString(),
                expectedBytes = corruptTafseerBytes.size.toULong(),
                expectedSha256 = sha256Hex(corruptTafseerBytes),
            )
            val tfAction = executor.executeSpecDirectly(tfSpec)
            assertTrue(
                "Corrupt tafseer JSON MUST return DeleteCorruptAndFail, got $tfAction",
                tfAction is DownloadCommitAction.DeleteCorruptAndFail,
            )
            assertFalse("Corrupt tafseer file must be deleted", File(tfSpec.finalPath).exists())
            assertEquals(DownloadState.FAILED, executor.tasks.value[tfSpec.taskId]?.state)
            assertTrue("onFileCommitted must NOT fire on failed tafseer import", committed.isEmpty())
            executor.close()
        } finally {
            engine.close()
        }
    }

    @Test
    fun resumeReEnqueuesFailedTaskToPendingAndSchedulesWork() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val scope = CoroutineScope(SupervisorJob() + dispatcher)
        val docsDir = tempFolder.newFolder("resume_failed_docs")
        val cacheDir = tempFolder.newFolder("resume_failed_cache")
        val scheduler = FakeScheduler()

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val executor = BayaanDownloadExecutor(
                engineProvider = { engine.engine },
                documentsDir = docsDir,
                cachesDir = cacheDir,
                scheduler = scheduler,
                okHttpClient = testOkHttp(),
                engineEvents = engine.engineEvents,
                ioDispatcher = dispatcher,
                scope = scope,
            )
            val plan = engine.engine.downloadPlanTranslation("en.sahih", docsDir.absolutePath)
            executor.enqueuePlan(plan)
            val taskId = plan.specs.first().taskId
            scheduler.records.clear()

            executor.onWorkerStarted(taskId)
            val decision = executor.onWorkerFailed(
                taskId = taskId,
                errorCode = "not_found",
                errorMessage = "HTTP 404 Not Found",
                httpStatusCode = 404,
            )
            assertTrue("Expected GiveUp on HTTP 404, got $decision", decision is DownloadRetryDecision.GiveUp)
            assertEquals(DownloadState.FAILED, executor.tasks.value[taskId]?.state)

            val resumed = executor.resume(taskId)
            assertNotNull(resumed)
            assertEquals(
                "resume() on a FAILED task MUST re-enqueue it to PENDING in Rust",
                DownloadState.PENDING,
                resumed?.state,
            )
            assertEquals(DownloadState.PENDING, executor.tasks.value[taskId]?.state)
            assertEquals("resume() on a FAILED task MUST schedule WorkManager work", 1, scheduler.records.size)
            assertEquals(taskId, scheduler.records.first().spec.taskId)
            executor.close()
        }
    }
}
