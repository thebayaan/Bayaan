package com.bayaan.nativeapp.hifz

import android.app.Application
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.AudioRecord
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.AndroidAudioFocusCoordinator
import com.bayaan.nativeapp.core.AudioFocusEvent
import com.bayaan.nativeapp.core.AudioSessionMode
import com.bayaan.nativeapp.core.NoOpAudioFocusCoordinator
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import org.robolectric.annotation.Config
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference

/**
 * Opt-in recitation tests (`src/recitationOptInTest/`, compiled ONLY when
 * `-PbayaanEnableAndroidRecitation=true`) directly exercising production opt-in classes:
 * - [DirectOnnxRecitationInferenceBackend] bidirectional `tilawaLock` vs `judgeLock` isolation
 *   and idle-unload timer arming/eviction (ZERO reflection, ZERO dummy local locks).
 * - [AndroidAudioRecordCapture] fail-closed availability/permission/init handling, concurrent
 *   `stop()` during blocking `read()` (zero concurrent `release()`, strictly single `release()`),
 *   rapid `stop() -> start()` session generation safety, odd-byte carry framing, lifecycle auto-stop,
 *   standalone superseded-safe focus release, and dual-ownership rejection with [HifzRecitationController].
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class RecitationOptInCaptureAndOrtTest {

    @get:Rule
    val tempFolder = TemporaryFolder()

    private class ScriptedPcmRecorder(
        private val readBehavior: (
            recorder: ScriptedPcmRecorder,
            buffer: ByteArray,
            offset: Int,
            size: Int,
        ) -> Int,
        private val onStopHook: ((ScriptedPcmRecorder) -> Unit)? = null,
    ) : PcmRecorderHandle {
        val startCount = AtomicInteger(0)
        val stopCount = AtomicInteger(0)
        val releaseCount = AtomicInteger(0)
        val inRead = AtomicBoolean(false)
        val concurrentReleaseDuringRead = AtomicBoolean(false)
        val readEntered = CountDownLatch(1)
        val releasedLatch = CountDownLatch(1)

        override fun startRecording() {
            startCount.incrementAndGet()
        }

        override fun read(buffer: ByteArray, offset: Int, size: Int): Int {
            inRead.set(true)
            readEntered.countDown()
            return try {
                readBehavior(this, buffer, offset, size)
            } finally {
                inRead.set(false)
            }
        }

        override fun stop() {
            stopCount.incrementAndGet()
            onStopHook?.invoke(this)
        }

        override fun release() {
            if (inRead.get()) {
                concurrentReleaseDuringRead.set(true)
            }
            releaseCount.incrementAndGet()
            releasedLatch.countDown()
        }
    }

    @Test
    fun directOnnxBackendIsolatesTilawaAndJudgeLocksBidirectionally() {
        val backend = DirectOnnxRecitationInferenceBackend(
            initialIdleUnloadMs = TilawaTensorSpec.DEFAULT_IDLE_UNLOAD_MS,
        )
        val pool = Executors.newFixedThreadPool(2)
        try {
            // Direction 1: Holding real `judgeLock` MUST NOT block real Tilawa operations (`tilawaLock`).
            val judgeHeld = CountDownLatch(1)
            val releaseJudge = CompletableDeferred<Unit>()
            val tilawaCompleted = CountDownLatch(1)
            pool.submit {
                backend.withJudgeLockForTest {
                    judgeHeld.countDown()
                    runBlocking { releaseJudge.await() }
                }
            }
            assertTrue("Judge thread must acquire real judgeLock", judgeHeld.await(2L, TimeUnit.SECONDS))
            pool.submit {
                assertFalse(backend.isTilawaLoaded)
                backend.resetTilawaStates()
                backend.unloadTilawa()
                tilawaCompleted.countDown()
            }
            assertTrue(
                "Real DirectOnnxRecitationInferenceBackend Tilawa operations must stay unblocked while judgeLock is held",
                tilawaCompleted.await(1L, TimeUnit.SECONDS),
            )
            releaseJudge.complete(Unit)

            // Direction 2: Holding real `tilawaLock` MUST NOT block real Judge operations (`judgeLock`).
            val tilawaHeld = CountDownLatch(1)
            val releaseTilawa = CompletableDeferred<Unit>()
            val judgeCompleted = CountDownLatch(1)
            pool.submit {
                backend.withTilawaLockForTest {
                    tilawaHeld.countDown()
                    runBlocking { releaseTilawa.await() }
                }
            }
            assertTrue("Tilawa thread must acquire real tilawaLock", tilawaHeld.await(2L, TimeUnit.SECONDS))
            pool.submit {
                assertFalse(backend.isJudgeLoaded)
                backend.unloadJudge()
                judgeCompleted.countDown()
            }
            assertTrue(
                "Real DirectOnnxRecitationInferenceBackend Judge operations must stay unblocked while tilawaLock is held",
                judgeCompleted.await(1L, TimeUnit.SECONDS),
            )
            releaseTilawa.complete(Unit)

            // Idle-unload timer arming & memory pressure eviction on real DirectOnnxRecitationInferenceBackend.
            backend.scheduleIdleUnload(5_000L)
            assertTrue(backend.hasScheduledIdleUnload())
            backend.handleMemoryPressure()
            assertFalse(backend.hasScheduledIdleUnload())
        } finally {
            backend.close()
            pool.shutdownNow()
        }
    }

    @Test
    fun androidAudioRecordCaptureFailsClosedWhenUnavailableOrPermissionDeniedOrHardwareError() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val factoryCalls = AtomicInteger(0)
        val micCalls = AtomicInteger(0)

        // 1. Unavailable gate fails closed without checking permission, touching hardware, or calling setMicActive.
        val unavailableCapture = AndroidAudioRecordCapture(
            context = context,
            audioFocusCoordinator = null,
            onSetMicActive = {
                micCalls.incrementAndGet()
                null
            },
            isRecitationAvailable = { false },
            ioDispatcher = Dispatchers.IO,
            permissionChecker = { true },
            minBufferBytesProvider = { AndroidAudioRecordCapture.FRAME_BYTES },
            recorderFactory = {
                factoryCalls.incrementAndGet()
                null
            },
        )
        try {
            assertFalse(unavailableCapture.hasPermission())
            assertEquals(
                AudioCaptureStartResult.Unavailable,
                unavailableCapture.start(onFrameLe = {}, onError = {}),
            )
            assertFalse(unavailableCapture.isCapturing)
            assertEquals(0, factoryCalls.get())
            assertEquals(0, micCalls.get())
        } finally {
            unavailableCapture.close()
        }

        // 2. Permission denied fails closed without creating AudioRecord.
        val deniedCapture = AndroidAudioRecordCapture(
            context = context,
            audioFocusCoordinator = null,
            onSetMicActive = null,
            isRecitationAvailable = { true },
            ioDispatcher = Dispatchers.IO,
            permissionChecker = { false },
            minBufferBytesProvider = { AndroidAudioRecordCapture.FRAME_BYTES },
            recorderFactory = {
                factoryCalls.incrementAndGet()
                null
            },
        )
        try {
            assertFalse(deniedCapture.hasPermission())
            assertEquals(
                AudioCaptureStartResult.PermissionDenied,
                deniedCapture.start(onFrameLe = {}, onError = {}),
            )
            assertFalse(deniedCapture.isCapturing)
            assertEquals(0, factoryCalls.get())
        } finally {
            deniedCapture.close()
        }

        // 3. Unsupported sample rate / recorder init failure returns HardwareError cleanly.
        val badBufCapture = AndroidAudioRecordCapture(
            context = context,
            audioFocusCoordinator = null,
            onSetMicActive = null,
            isRecitationAvailable = { true },
            ioDispatcher = Dispatchers.IO,
            permissionChecker = { true },
            minBufferBytesProvider = { AudioRecord.ERROR_BAD_VALUE },
            recorderFactory = { null },
        )
        try {
            assertTrue(
                badBufCapture.start(onFrameLe = {}, onError = {}) is AudioCaptureStartResult.HardwareError,
            )
            assertFalse(badBufCapture.isCapturing)
        } finally {
            badBufCapture.close()
        }

        val nullRecorderCapture = AndroidAudioRecordCapture(
            context = context,
            audioFocusCoordinator = null,
            onSetMicActive = null,
            isRecitationAvailable = { true },
            ioDispatcher = Dispatchers.IO,
            permissionChecker = { true },
            minBufferBytesProvider = { AndroidAudioRecordCapture.FRAME_BYTES },
            recorderFactory = { null },
        )
        try {
            assertTrue(
                nullRecorderCapture.start(onFrameLe = {}, onError = {}) is AudioCaptureStartResult.HardwareError,
            )
            assertFalse(nullRecorderCapture.isCapturing)
        } finally {
            nullRecorderCapture.close()
        }
    }

    @Test
    fun androidAudioRecordCaptureNeverReleasesConcurrentlyWithBlockingReadAndReleasesOnce() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val ioExecutor = Executors.newFixedThreadPool(2)
        val ioDispatcher = ioExecutor.asCoroutineDispatcher()
        val allowReadExit = CountDownLatch(1)
        val recorder = ScriptedPcmRecorder(
            readBehavior = { _, _, _, _ ->
                allowReadExit.await(5L, TimeUnit.SECONDS)
                0
            },
        )
        val capture = AndroidAudioRecordCapture(
            context = context,
            audioFocusCoordinator = null,
            onSetMicActive = null,
            isRecitationAvailable = { true },
            ioDispatcher = ioDispatcher,
            permissionChecker = { true },
            minBufferBytesProvider = { AndroidAudioRecordCapture.FRAME_BYTES },
            recorderFactory = { recorder },
        )

        try {
            assertEquals(
                AudioCaptureStartResult.Started,
                capture.start(onFrameLe = {}, onError = {}),
            )
            assertTrue("Reader thread must enter blocking read()", recorder.readEntered.await(2L, TimeUnit.SECONDS))
            assertTrue(capture.isCapturing)

            // Call stop() while readerJob is actively blocked inside read():
            // stop() MUST call recorder.stop() ONLY and NEVER call recorder.release() concurrently!
            capture.stop()
            assertFalse(capture.isCapturing)
            assertEquals("stop() must unblock via recorder.stop()", 1, recorder.stopCount.get())
            assertEquals(
                "stop() must NEVER call release() while read() is still in flight",
                0,
                recorder.releaseCount.get(),
            )
            assertFalse(recorder.concurrentReleaseDuringRead.get())

            // Allow read() to return -> readerJob finally must release strictly once.
            allowReadExit.countDown()
            assertTrue("Recorder must be released after read() exits", recorder.releasedLatch.await(2L, TimeUnit.SECONDS))
            Thread.sleep(50L)
            assertFalse(
                "AudioRecord.release() must NEVER overlap with AudioRecord.read()",
                recorder.concurrentReleaseDuringRead.get(),
            )
            assertEquals("AudioRecord.release() must be called strictly once", 1, recorder.releaseCount.get())
        } finally {
            allowReadExit.countDown()
            capture.close()
            ioDispatcher.close()
            ioExecutor.shutdownNow()
        }
    }

    @Test
    fun androidAudioRecordCaptureRapidStopRestartNeverClobbersNewSessionAndHandlesOddByteCarry() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val ioExecutor = Executors.newFixedThreadPool(3)
        val ioDispatcher = ioExecutor.asCoroutineDispatcher()
        val coordinator = NoOpAudioFocusCoordinator()
        val micStates = CopyOnWriteArrayList<Boolean>()

        // Session 1 stays blocked inside read() until we explicitly release it AFTER Session 2 is live!
        val allowSession1ReadExit = CountDownLatch(1)
        val recorder1 = ScriptedPcmRecorder(
            readBehavior = { _, _, _, _ ->
                allowSession1ReadExit.await(5L, TimeUnit.SECONDS)
                0
            },
        )

        // Session 2 emits two reads: 3 bytes (odd -> 2 bytes emitted + 1 carried) then 3 bytes (1 + 3 = 4 bytes emitted).
        val session2AllowSecondRead = CountDownLatch(1)
        val session2ReadStep = AtomicInteger(0)
        val recorder2 = ScriptedPcmRecorder(
            readBehavior = { _, buffer, offset, _ ->
                when (session2ReadStep.getAndIncrement()) {
                    0 -> {
                        buffer[offset] = 0x11
                        buffer[offset + 1] = 0x22
                        buffer[offset + 2] = 0x33
                        3
                    }
                    1 -> {
                        session2AllowSecondRead.await(5L, TimeUnit.SECONDS)
                        buffer[offset] = 0x44
                        buffer[offset + 1] = 0x55
                        buffer[offset + 2] = 0x66
                        3
                    }
                    else -> {
                        Thread.sleep(10L)
                        0
                    }
                }
            },
        )

        val nextRecorderIndex = AtomicInteger(0)
        val capture = AndroidAudioRecordCapture(
            context = context,
            audioFocusCoordinator = coordinator,
            onSetMicActive = { active ->
                micStates.add(active)
                null
            },
            isRecitationAvailable = { true },
            ioDispatcher = ioDispatcher,
            permissionChecker = { true },
            minBufferBytesProvider = { AndroidAudioRecordCapture.FRAME_BYTES },
            recorderFactory = {
                if (nextRecorderIndex.getAndIncrement() == 0) recorder1 else recorder2
            },
        )

        try {
            // 1. Start Session 1 and wait until recorder1.read() is actively blocked.
            assertEquals(
                AudioCaptureStartResult.Started,
                capture.start(onFrameLe = {}, onError = {}),
            )
            assertTrue(recorder1.readEntered.await(2L, TimeUnit.SECONDS))
            assertEquals(listOf(true), micStates)
            assertEquals(AudioSessionMode.MIC_CAPTURE, coordinator.currentMode.value)

            // 2. Rapid stop() -> start() (simulating retryPractice() or mode switch while Session 1 is still in read()).
            capture.stop()
            val session2Frames = CopyOnWriteArrayList<ByteArray>()
            val session2Events = CopyOnWriteArrayList<AudioCaptureEvent>()
            val firstFrameLatch = CountDownLatch(1)
            val secondFrameLatch = CountDownLatch(2)

            assertEquals(
                AudioCaptureStartResult.Started,
                capture.start(
                    onFrameLe = { frame ->
                        session2Frames.add(frame)
                        firstFrameLatch.countDown()
                        secondFrameLatch.countDown()
                    },
                    onError = {},
                    onEvent = { session2Events.add(it) },
                ),
            )
            assertTrue("Session 2 must deliver first packed-LE frame", firstFrameLatch.await(2L, TimeUnit.SECONDS))
            assertEquals(2, session2Frames[0].size)

            // 3. Now unblock Session 1's read() so Session 1's readerJob finally runs while Session 2 is active!
            allowSession1ReadExit.countDown()
            assertTrue("Session 1 recorder must release cleanly", recorder1.releasedLatch.await(2L, TimeUnit.SECONDS))
            Thread.sleep(50L)

            // Session 1's exiting finally MUST NOT clobber Session 2!
            assertEquals(1, recorder1.releaseCount.get())
            assertFalse(recorder1.concurrentReleaseDuringRead.get())
            assertTrue("Session 2 must remain actively capturing", capture.isCapturing)
            assertEquals("Session 2 recorder must NOT be released", 0, recorder2.releaseCount.get())
            assertEquals(
                "Session 2 standalone focus must NOT be abandoned by Session 1 finally",
                AudioSessionMode.MIC_CAPTURE,
                coordinator.currentMode.value,
            )
            assertEquals(
                "Session 1 finally must NOT invoke setMicActive(false) on Session 2",
                listOf(true, false, true),
                micStates,
            )
            assertFalse(
                "Session 1 finally must NOT emit Stopped onto Session 2",
                AudioCaptureEvent.Stopped in session2Events,
            )

            // 4. Verify Session 2 still receives standalone focus events AND continues delivering carried odd-byte frames!
            val focusEventLatch = CountDownLatch(1)
            coordinator.emitTestEvent(AudioFocusEvent.FocusLostTransient)
            val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(2L)
            while (System.nanoTime() < deadline && AudioCaptureEvent.FocusLostTransient !in session2Events) {
                Thread.sleep(10L)
            }
            if (AudioCaptureEvent.FocusLostTransient in session2Events) {
                focusEventLatch.countDown()
            }
            assertTrue("Session 2 focusEventsJob must remain alive", focusEventLatch.count == 0L)

            session2AllowSecondRead.countDown()
            assertTrue("Session 2 must deliver carried second frame", secondFrameLatch.await(2L, TimeUnit.SECONDS))
            assertEquals(
                "Carried byte 0x33 + next 3 bytes must form a clean 4-byte even packed-LE frame",
                4,
                session2Frames[1].size,
            )
            assertEquals(0x33.toByte(), session2Frames[1][0])
            assertEquals(0x44.toByte(), session2Frames[1][1])
            assertEquals(0x55.toByte(), session2Frames[1][2])
            assertEquals(0x66.toByte(), session2Frames[1][3])

            // 5. Stop Session 2 cleanly.
            capture.stop()
            assertTrue("Session 2 recorder must release strictly once on stop", recorder2.releasedLatch.await(2L, TimeUnit.SECONDS))
            assertEquals(1, recorder2.releaseCount.get())
            assertEquals(listOf(true, false, true, false), micStates)
        } finally {
            allowSession1ReadExit.countDown()
            session2AllowSecondRead.countDown()
            capture.close()
            ioDispatcher.close()
            ioExecutor.shutdownNow()
        }
    }

    @Test
    fun standaloneCaptureReleaseIsSupersededSafeAndStopsOnLifecycleBackground() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val ioExecutor = Executors.newSingleThreadExecutor()
        val ioDispatcher = ioExecutor.asCoroutineDispatcher()
        val coordinator = NoOpAudioFocusCoordinator()
        val micStates = CopyOnWriteArrayList<Boolean>()
        val stopWait = CountDownLatch(1)
        val recorder = ScriptedPcmRecorder(
            readBehavior = { _, _, _, _ ->
                stopWait.await(5L, TimeUnit.SECONDS)
                0
            },
            onStopHook = { stopWait.countDown() },
        )

        val capture = AndroidAudioRecordCapture(
            context = context,
            audioFocusCoordinator = coordinator,
            onSetMicActive = { active ->
                micStates.add(active)
                null
            },
            isRecitationAvailable = { true },
            ioDispatcher = ioDispatcher,
            permissionChecker = { true },
            minBufferBytesProvider = { AndroidAudioRecordCapture.FRAME_BYTES },
            recorderFactory = { recorder },
        )

        try {
            assertTrue(capture.managesAudioSession)
            // Dual-ownership guard: standalone capture managing audio session MUST NOT be double-wired
            // with HifzRecitationController's own AudioFocusCoordinator.
            assertThrows(IllegalArgumentException::class.java) {
                HifzRecitationController(
                    audioCapture = capture,
                    engine = UniFfiHifzEngineAdapter(),
                    inference = DisabledRecitationInferenceBackend,
                    audioFocusCoordinator = coordinator,
                )
            }

            assertEquals(AudioCaptureStartResult.Started, capture.start(onFrameLe = {}, onError = {}))
            assertTrue(recorder.readEntered.await(2L, TimeUnit.SECONDS))
            assertEquals(AudioSessionMode.MIC_CAPTURE, coordinator.currentMode.value)
            assertEquals(listOf(true), micStates)

            // Simulate Quran playback preempting AudioFocusCoordinator out of MIC_CAPTURE -> PLAYBACK.
            coordinator.applyMode(AudioSessionMode.PLAYBACK)

            // Stopping via DefaultLifecycleObserver.onStop must stop capture WITHOUT calling
            // onSetMicActive(false) or clobbering the incoming PLAYBACK focus mode!
            val dummyOwner = object : LifecycleOwner {
                override val lifecycle: Lifecycle = LifecycleRegistry(this)
            }
            capture.onStop(dummyOwner)

            assertTrue(recorder.releasedLatch.await(2L, TimeUnit.SECONDS))
            assertFalse(capture.isCapturing)
            assertEquals(1, recorder.releaseCount.get())
            assertEquals(
                "Superseded standalone stop must NOT invoke onSetMicActive(false)",
                listOf(true),
                micStates,
            )
            assertEquals(
                "Superseded standalone stop must preserve incoming PLAYBACK focus mode",
                AudioSessionMode.PLAYBACK,
                coordinator.currentMode.value,
            )
        } finally {
            stopWait.countDown()
            capture.close()
            ioDispatcher.close()
            ioExecutor.shutdownNow()
        }
    }

    // @ai-start
    @Test
    fun aRecorderThatDeliversNothingEndsInAnErrorInsteadOfSpinning() {
        for (result in listOf(0, AudioRecord.ERROR)) {
            val reads = AtomicInteger(0)
            val failed = CountDownLatch(1)
            val recorder = ScriptedPcmRecorder(readBehavior = { _, _, _, _ ->
                reads.incrementAndGet()
                result
            })
            val ioExecutor = Executors.newSingleThreadExecutor()
            val ioDispatcher = ioExecutor.asCoroutineDispatcher()
            val capture = AndroidAudioRecordCapture(
                context = ApplicationProvider.getApplicationContext(),
                audioFocusCoordinator = null,
                onSetMicActive = null,
                isRecitationAvailable = { true },
                ioDispatcher = ioDispatcher,
                permissionChecker = { true },
                minBufferBytesProvider = { AndroidAudioRecordCapture.FRAME_BYTES },
                recorderFactory = { recorder },
            )
            try {
                capture.start(onFrameLe = {}, onError = { failed.countDown() })
                assertTrue("read() == $result must be reported", failed.await(5L, TimeUnit.SECONDS))
                assertTrue("no more than a few reads", reads.get() <= 10)
            } finally {
                capture.close()
                ioDispatcher.close()
            }
        }
    }
    // @ai-end

    @Test
    fun androidAudioRecordCaptureConcurrentStopAndRestartDuringInitializingNeverReturnsFalseStarted() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val ioExecutor = Executors.newFixedThreadPool(3)
        val ioDispatcher = ioExecutor.asCoroutineDispatcher()
        val firstFactoryEntered = CountDownLatch(1)
        val allowFirstFactoryExit = CountDownLatch(1)
        val recorder1 = ScriptedPcmRecorder(readBehavior = { _, _, _, _ -> 0 })
        val recorder2StopWait = CountDownLatch(1)
        val recorder2 = ScriptedPcmRecorder(
            readBehavior = { _, buffer, offset, _ ->
                buffer[offset] = 0x01
                buffer[offset + 1] = 0x02
                recorder2StopWait.await(5L, TimeUnit.SECONDS)
                2
            },
            onStopHook = { recorder2StopWait.countDown() },
        )
        val factoryIndex = AtomicInteger(0)
        val capture = AndroidAudioRecordCapture(
            context = context,
            audioFocusCoordinator = null,
            onSetMicActive = null,
            isRecitationAvailable = { true },
            ioDispatcher = ioDispatcher,
            permissionChecker = { true },
            minBufferBytesProvider = { AndroidAudioRecordCapture.FRAME_BYTES },
            recorderFactory = {
                if (factoryIndex.getAndIncrement() == 0) {
                    firstFactoryEntered.countDown()
                    allowFirstFactoryExit.await(5L, TimeUnit.SECONDS)
                    recorder1
                } else {
                    recorder2
                }
            },
        )

        val threadAResult = AtomicReference<AudioCaptureStartResult?>(null)
        val threadADone = CountDownLatch(1)
        try {
            // Thread A enters start() and pauses inside recorderFactory (startingGeneration = 1).
            ioExecutor.submit {
                try {
                    threadAResult.set(capture.start(onFrameLe = {}, onError = {}))
                } finally {
                    threadADone.countDown()
                }
            }
            assertTrue("Thread A must enter recorderFactory", firstFactoryEntered.await(2L, TimeUnit.SECONDS))

            // Thread B calls stop() (bumping sessionGeneration = 2) and immediately calls start()
            // BEFORE Thread A finishes unwinding. It MUST NOT falsely return Started!
            capture.stop()
            val concurrentRestartResult = capture.start(onFrameLe = {}, onError = {})
            assertTrue(
                "Concurrent start() while an aborted prior start() is unwinding must return HardwareError, not Started",
                concurrentRestartResult is AudioCaptureStartResult.HardwareError,
            )

            // Let Thread A finish unwinding; it must abort cleanly, never startRecording(), and release recorder1 once.
            allowFirstFactoryExit.countDown()
            assertTrue("Thread A must finish unwinding", threadADone.await(2L, TimeUnit.SECONDS))
            assertTrue(
                "Aborted Thread A start() must return HardwareError",
                threadAResult.get() is AudioCaptureStartResult.HardwareError,
            )
            assertEquals("Aborted Thread A must not call startRecording()", 0, recorder1.startCount.get())
            assertEquals("Aborted Thread A must release recorder1 strictly once", 1, recorder1.releaseCount.get())
            assertFalse(capture.isCapturing)

            // Once Thread A has unwound, a fresh start() succeeds cleanly with recorder2!
            assertEquals(
                AudioCaptureStartResult.Started,
                capture.start(onFrameLe = {}, onError = {}),
            )
            assertTrue(recorder2.readEntered.await(2L, TimeUnit.SECONDS))
            assertTrue(capture.isCapturing)

            capture.stop()
            assertTrue(recorder2.releasedLatch.await(2L, TimeUnit.SECONDS))
            assertEquals(1, recorder2.releaseCount.get())
            assertFalse(capture.isCapturing)
        } finally {
            allowFirstFactoryExit.countDown()
            recorder2StopWait.countDown()
            capture.close()
            ioDispatcher.close()
            ioExecutor.shutdownNow()
        }
    }

    @Test
    fun standaloneCaptureWithLiveRustSetMicActiveAndAndroidAudioFocusCoordinatorAbandonsCleanly() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val shadowAudioManager = Shadows.shadowOf(audioManager)
        shadowAudioManager.setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_GRANTED)

        val root = tempFolder.newFolder("standalone_live_rust_focus")
        val assetsDir = File(root, "assets").apply { mkdirs() }
        val userDb = File(root, "bayaan_user.db")
        val rustCore = BayaanEngine.openFast(
            assetsDir = assetsDir.absolutePath,
            userDbPath = userDb.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        val coordinator = AndroidAudioFocusCoordinator(context)
        val ioExecutor = Executors.newSingleThreadExecutor()
        val ioDispatcher = ioExecutor.asCoroutineDispatcher()
        val stopWait = CountDownLatch(1)
        val recorder = ScriptedPcmRecorder(
            readBehavior = { _, _, _, _ ->
                stopWait.await(5L, TimeUnit.SECONDS)
                0
            },
            onStopHook = { stopWait.countDown() },
        )
        val capture = AndroidAudioRecordCapture(
            context = context,
            audioFocusCoordinator = coordinator,
            onSetMicActive = { active -> rustCore.setMicActive(active) },
            isRecitationAvailable = { true },
            ioDispatcher = ioDispatcher,
            permissionChecker = { true },
            minBufferBytesProvider = { AndroidAudioRecordCapture.FRAME_BYTES },
            recorderFactory = { recorder },
        )

        try {
            assertEquals(AudioCaptureStartResult.Started, capture.start(onFrameLe = {}, onError = {}))
            assertTrue(recorder.readEntered.await(2L, TimeUnit.SECONDS))
            assertEquals(AudioSessionMode.MIC_CAPTURE, coordinator.currentMode.value)
            assertTrue(coordinator.hasAudioFocus.value)
            val micReq = shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest
            assertNotNull(micReq)
            assertEquals(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE, micReq!!.focusGain)
            assertEquals(AudioAttributes.USAGE_VOICE_COMMUNICATION, micReq.audioAttributes.usage)

            // Stopping standalone capture invokes real rustCore.setMicActive(false) -> applyTransition -> INACTIVE!
            capture.stop()
            assertTrue(recorder.releasedLatch.await(2L, TimeUnit.SECONDS))
            assertEquals(AudioSessionMode.INACTIVE, coordinator.currentMode.value)
            assertFalse(coordinator.hasAudioFocus.value)
            assertSame(
                "Standalone stop with live Rust setMicActive(false) must abandon exact MIC_CAPTURE focus request",
                micReq,
                shadowAudioManager.lastAbandonedAudioFocusRequest,
            )
            assertSame(
                "Standalone stop must NEVER issue a subsequent AUDIOFOCUS_GAIN request while IDLE",
                micReq,
                shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest,
            )
        } finally {
            stopWait.countDown()
            capture.close()
            rustCore.close()
            ioDispatcher.close()
            ioExecutor.shutdownNow()
        }
    }
}
