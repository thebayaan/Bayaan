// @ai-generated
package com.bayaan.nativeapp.data.download

import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import androidx.test.core.app.ApplicationProvider
import androidx.work.ForegroundInfo
import androidx.work.ForegroundUpdater
import androidx.work.ListenableWorker
import androidx.work.WorkInfo
import androidx.work.testing.TestListenableWorkerBuilder
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadRetryDecision
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.LanguageCode
import com.bayaan.nativeapp.R
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import java.io.File
import java.util.UUID
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Queueing, replaced runs and the shared notification of [AssetDownloadWorker]. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = BayaanApplication::class)
class DownloadWorkerQueueTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private lateinit var server: MockWebServer
    private lateinit var context: Context
    private lateinit var docsDir: File
    private lateinit var engine: UniFfiBayaanNativeEngine
    private lateinit var executor: BayaanDownloadExecutor
    private var previousBridge: DownloadCoordinatorBridge? = null
    private val shown = CopyOnWriteArrayList<ForegroundInfo>()

    private object NoOpScheduler : DownloadWorkScheduler {
        override fun enqueue(
            spec: DownloadSpec,
            title: String,
            requireUnmetered: Boolean,
            initialDelayMs: Long,
            policy: DownloadEnqueuePolicy,
            subtitle: String,
        ) = Unit

        override fun cancel(taskId: String) = Unit
    }

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        previousBridge = DownloadWorkerBridge.bridge
        server = MockWebServer()
        server.start()
        val client = OkHttpClient.Builder().readTimeout(30, TimeUnit.SECONDS).build()
        DownloadWorkerBridge.configureClient(client)
        docsDir = tempFolder.newFolder("queue_docs")
        engine = UniFfiBayaanNativeEngine.inMemory()
        executor = BayaanDownloadExecutor(
            engineProvider = { engine.engine },
            documentsDir = docsDir,
            cachesDir = tempFolder.newFolder("queue_cache"),
            scheduler = NoOpScheduler,
            okHttpClient = client,
            engineEvents = engine.engineEvents,
        )
        DownloadWorkerBridge.bridge = executor
    }

    @After
    fun tearDown() {
        DownloadWorkerBridge.bridge = previousBridge
        executor.close()
        engine.close()
        server.shutdown()
    }

    private fun surahSpec(surah: Int) = DownloadSpec(
        taskId = "surah:reciter:%03d".format(surah),
        kind = DownloadKind.SURAH_AUDIO,
        url = server.url("/$surah.mp3").toString(),
        partPath = File(docsDir, "$surah.mp3.part").absolutePath,
        finalPath = File(docsDir, "$surah.mp3").absolutePath,
        relativePath = "$surah.mp3",
        expectedBytes = null,
        expectedSha256 = null,
        allowCellular = true,
        metadataJson = """{"reciter_id":"reciter","surah":$surah}""",
    )

    private fun worker(
        spec: DownloadSpec,
        title: String = "Surah ${spec.taskId}",
    ): AssetDownloadWorker {
        val updater = object : ForegroundUpdater {
            override fun setForegroundAsync(
                context: Context,
                id: UUID,
                foregroundInfo: ForegroundInfo,
            ): ListenableFuture<Void> {
                shown += foregroundInfo
                @Suppress("UNCHECKED_CAST")
                return Futures.immediateVoidFuture() as ListenableFuture<Void>
            }
        }
        return TestListenableWorkerBuilder<AssetDownloadWorker>(context)
            .setInputData(AssetDownloadWorker.buildInputData(spec, title = title))
            .setForegroundUpdater(updater)
            .build()
    }

    private suspend fun waitUntil(condition: () -> Boolean) = withTimeout(10_000L) {
        while (!condition()) delay(10L)
    }

    private fun slowBody() = MockResponse()
        .setHeader("Content-Length", "1000")
        .setBody("x".repeat(1000))
        .throttleBody(500L, 1_000L, TimeUnit.MILLISECONDS)

    @Test
    fun recitationsAreTransferredOneAfterAnother() = runBlocking {
        server.enqueue(slowBody())
        server.enqueue(MockResponse().setBody("second"))
        val first = async(Dispatchers.Default) { worker(surahSpec(1)).doWork() }
        waitUntil { server.requestCount == 1 }
        val second = async(Dispatchers.Default) { worker(surahSpec(2)).doWork() }
        waitUntil { executor.tasks.value.containsKey(surahSpec(2).taskId) }

        assertEquals(DownloadState.PENDING, executor.tasks.value[surahSpec(2).taskId]?.state)
        assertEquals(1, server.requestCount)

        assertTrue(first.await() is ListenableWorker.Result.Success)
        assertTrue(second.await() is ListenableWorker.Result.Success)
        assertEquals(2, server.requestCount)
        assertEquals(DownloadState.COMPLETED, executor.tasks.value[surahSpec(2).taskId]?.state)
    }

    private fun enqueue(vararg surahs: Int, isBatch: Boolean) {
        val plan = engine.engine.downloadPlanTranslation("en.sahih", docsDir.absolutePath)
        executor.enqueuePlan(plan.copy(specs = surahs.map(::surahSpec)), isBatch = isBatch)
    }

    @Test
    fun aSurahChosenByItselfDoesNotWaitForTheBatch() = runBlocking {
        val requested = CopyOnWriteArrayList<String>()
        val gate = CountDownLatch(1)
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                requested += request.path.orEmpty()
                if (request.path == "/1.mp3") gate.await(20, TimeUnit.SECONDS)
                return MockResponse().setBody("audio")
            }
        }
        enqueue(1, 2, 3, isBatch = true)
        val batch = listOf(1, 2, 3).map { surah ->
            async(Dispatchers.Default) { worker(surahSpec(surah)).doWork() }.also {
                waitUntil { if (surah == 1) requested.size == 1 else shown.size == surah }
            }
        }
        assertTrue(executor.tasks.value.getValue(surahSpec(3).taskId).waitsInBatch)

        // A new one, and one that already waits with the batch.
        enqueue(18, isBatch = false)
        assertTrue(worker(surahSpec(18)).doWork() is ListenableWorker.Result.Success)
        enqueue(3, isBatch = false)
        assertFalse(executor.tasks.value.getValue(surahSpec(3).taskId).waitsInBatch)
        assertTrue(batch[2].await() is ListenableWorker.Result.Success)
        assertEquals(listOf("/1.mp3", "/18.mp3", "/3.mp3"), requested.toList())

        // The batch itself still goes one by one, and frees its place for the next.
        gate.countDown()
        assertTrue(batch.all { it.await() is ListenableWorker.Result.Success })
        assertEquals("/2.mp3", requested.last())
    }

    @Test
    fun aDownloadCancelledWhileItWaitsLeavesTheQueueUsable() = runBlocking {
        server.enqueue(slowBody())
        server.enqueue(MockResponse().setBody("third"))
        enqueue(1, 2, 3, isBatch = true)
        val first = async(Dispatchers.Default) { worker(surahSpec(1)).doWork() }
        waitUntil { server.requestCount == 1 }
        val second = async(Dispatchers.Default) { worker(surahSpec(2)).doWork() }
        waitUntil { shown.size >= 2 }
        delay(100L)
        second.cancelAndJoin()
        val third = async(Dispatchers.Default) { worker(surahSpec(3)).doWork() }

        assertTrue(first.await() is ListenableWorker.Result.Success)
        assertTrue(withTimeout(10_000L) { third.await() } is ListenableWorker.Result.Success)
        assertEquals(2, server.requestCount)
    }

    @Test
    fun allWorkersShareOneNotificationThatOpensTheApp() = runBlocking {
        server.enqueue(MockResponse().setBody("first"))
        server.enqueue(MockResponse().setBody("second"))
        worker(surahSpec(1)).doWork()
        worker(surahSpec(2)).doWork()

        assertEquals(
            listOf(AssetDownloadWorker.NOTIFICATION_ID),
            shown.map { it.notificationId }.distinct(),
        )
        val notification = shown.first().notification
        assertNotNull(notification.contentIntent)
        assertEquals(
            context.getString(R.string.download_in_progress),
            notification.extras.getCharSequence(Notification.EXTRA_TEXT).toString(),
        )
    }

    @Test
    fun notificationTextsFollowTheAppLanguageNotTheSystems() = runBlocking {
        engine.engine.setLanguage(LanguageCode.AR)
        server.enqueue(MockResponse().setBody("first"))
        worker(surahSpec(1), title = "الفاتحة").doWork()

        val extras = shown.first().notification.extras
        assertEquals("الفاتحة", extras.getCharSequence(Notification.EXTRA_TITLE).toString())
        assertEquals("جارٍ التنزيل…", extras.getCharSequence(Notification.EXTRA_TEXT).toString())
        val channel = context.getSystemService(NotificationManager::class.java)
            .getNotificationChannel(AssetDownloadWorker.CHANNEL_ID)
        assertEquals("التنزيلات", channel.name.toString())
        assertEquals("تنزيل التلاوات والترجمات والتفاسير", channel.description)
    }

    @Test
    fun aDownloadWithoutATitleDoesNotShowItsTaskId() = runBlocking {
        server.enqueue(MockResponse().setBody("first"))
        val spec = surahSpec(1)
        worker(spec, title = spec.taskId).doWork()

        val extras = shown.first().notification.extras
        assertEquals(
            context.getString(R.string.download_in_progress),
            extras.getCharSequence(Notification.EXTRA_TITLE).toString(),
        )
        assertTrue(extras.getCharSequence(Notification.EXTRA_TEXT).isNullOrEmpty())
    }

    @Test
    fun notificationUpdatesAreLimitedToOneASecond() {
        val now = System.currentTimeMillis() + 60_000L
        assertTrue(DownloadWorkerBridge.tryClaimNotificationUpdate(now))
        assertFalse(DownloadWorkerBridge.tryClaimNotificationUpdate(now + 999L))
        assertTrue(DownloadWorkerBridge.tryClaimNotificationUpdate(now + 1_000L))
    }

    @Test
    fun aReplacedWorkerLeavesTheResumedDownloadAlone() = runBlocking {
        server.enqueue(slowBody().throttleBody(500L, 4L, TimeUnit.SECONDS))
        val spec = surahSpec(1)
        val part = File(spec.partPath)
        val oldWorker = worker(spec).apply {
            stopReasonOverride = WorkInfo.STOP_REASON_CANCELLED_BY_APP
        }
        val running = async(Dispatchers.Default) { oldWorker.doWork() }
        waitUntil { (executor.tasks.value[spec.taskId]?.bytesDone ?: 0L) > 0L }

        executor.pause(spec.taskId)
        executor.resume(spec.taskId)
        withTimeout(2_000L) { running.cancelAndJoin() }

        assertEquals(DownloadState.PENDING, executor.tasks.value[spec.taskId]?.state)
        assertTrue("The new run continues from these bytes", part.length() > 0L)
    }

    @Test
    fun aFailureOfAReplacedWorkerIsNotReported() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(404))
        val spec = surahSpec(1)
        val part = File(spec.partPath).apply { writeBytes(ByteArray(8)) }
        val token = AtomicLong(1L)
        val failures = AtomicInteger(0)
        DownloadWorkerBridge.bridge = object : DownloadCoordinatorBridge by executor {
            override fun runToken(taskId: String): Long = token.get()

            override fun onWorkerStarted(taskId: String) {
                executor.onWorkerStarted(taskId)
                token.incrementAndGet()
            }

            override fun onWorkerFailed(
                taskId: String,
                errorCode: String,
                errorMessage: String,
                httpStatusCode: Int?,
            ): DownloadRetryDecision {
                failures.incrementAndGet()
                return executor.onWorkerFailed(taskId, errorCode, errorMessage, httpStatusCode)
            }
        }

        val result = worker(spec).doWork()

        assertTrue("Got $result", result is ListenableWorker.Result.Success)
        assertEquals(0, failures.get())
        assertTrue("The new run continues from these bytes", part.isFile)
    }
}
