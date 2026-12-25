package com.bayaan.nativeapp.hifz

import com.bayaan.core.ffi.FfiHifzLineWordCharSpan
import com.bayaan.core.ffi.FfiHifzWordMarkKind
import com.bayaan.core.ffi.FfiHifzWordMarkStatus
import com.bayaan.nativeapp.BuildConfig
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayState
import com.bayaan.nativeapp.ui.hifz.MushafRecitationStatus
import com.bayaan.nativeapp.ui.hifz.MushafRecitationWordMark
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import com.bayaan.nativeapp.ui.hifz.resolveTappedRecitationMark
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/**
 * Verifies the authoritative Android recitation availability gate (`BuildConfig.ENABLE_ANDROID_RECITATION`
 * <-> [RecitationAvailability]), compile-time sourceSet factories (`recitationOff` vs `recitationOptIn`),
 * all 3 UI entry-point predicates, and fail-closed session rejection when unavailable.
 *
 * Runs cleanly under BOTH default production builds (`ENABLE_ANDROID_RECITATION = false`) AND
 * opt-in recitation builds (`-PbayaanEnableAndroidRecitation=true`).
 */
@OptIn(ExperimentalCoroutinesApi::class)
class RecitationAvailabilityGateTest {

    @get:Rule
    val tempFolder = TemporaryFolder()

    private val fatiha1 = listOf(
        HifzPassageWord(1, 1, 0, "بِسْمِ"),
        HifzPassageWord(1, 1, 1, "ٱللَّهِ"),
        HifzPassageWord(1, 1, 2, "ٱلرَّحْمَـٰنِ"),
        HifzPassageWord(1, 1, 3, "ٱلرَّحِيمِ"),
    )

    @Test
    fun availabilityFlagMatchesBuildConfigAndCompileTimeFactories() {
        assertEquals(BuildConfig.ENABLE_ANDROID_RECITATION, RecitationAvailability.isRecitationAvailable)
        assertEquals(BuildConfig.ENABLE_ANDROID_RECITATION, RecitationAvailability.isAvailable)
        assertEquals(BuildConfig.ENABLE_ANDROID_RECITATION, PlatformRecitationInferenceFactory.IS_OPT_IN_COMPILED)
        assertEquals(BuildConfig.ENABLE_ANDROID_RECITATION, PlatformAudioCaptureFactory.IS_OPT_IN_COMPILED)

        val backend = PlatformRecitationInferenceFactory.create()
        try {
            if (!BuildConfig.ENABLE_ANDROID_RECITATION) {
                assertSame(DisabledRecitationInferenceBackend, backend)
                assertFalse(backend.isAvailable)
            } else {
                assertTrue(backend !== DisabledRecitationInferenceBackend)
            }
        } finally {
            backend.close()
        }
    }

    @Test
    fun allThreeUiEntryPointsAreHiddenWhenUnavailableAndRespectHafsAndContextWhenEnabled() {
        // Production Android default (recitationAvailable = false): ALL 3 entry points strictly hidden.
        assertFalse(RecitationAvailability.isMushafMicVisible("hafs", recitationAvailable = false))
        assertFalse(RecitationAvailability.isMushafMicVisible("HAFS", recitationAvailable = false))
        assertFalse(RecitationAvailability.isMushafMicVisible("warsh", recitationAvailable = false))
        assertFalse(RecitationAvailability.isReciteToSearchVisible(recitationAvailable = false))
        assertFalse(RecitationAvailability.isMushafRecitationSettingsVisible(isPlayerContext = false, recitationAvailable = false))
        assertFalse(RecitationAvailability.isMushafRecitationSettingsVisible(isPlayerContext = true, recitationAvailable = false))

        // Opt-in enabled (recitationAvailable = true): Hafs-only mic, Search row visible, Mushaf-only settings.
        assertTrue(RecitationAvailability.isMushafMicVisible("hafs", recitationAvailable = true))
        assertTrue(RecitationAvailability.isMushafMicVisible("HAFS", recitationAvailable = true))
        assertFalse(RecitationAvailability.isMushafMicVisible("warsh", recitationAvailable = true))
        assertFalse(RecitationAvailability.isMushafMicVisible("qaloon", recitationAvailable = true))
        assertFalse(RecitationAvailability.isMushafMicVisible("doori", recitationAvailable = true))
        assertTrue(RecitationAvailability.isReciteToSearchVisible(recitationAvailable = true))
        assertTrue(RecitationAvailability.isMushafRecitationSettingsVisible(isPlayerContext = false, recitationAvailable = true))
        assertFalse(RecitationAvailability.isMushafRecitationSettingsVisible(isPlayerContext = true, recitationAvailable = true))

        // Live BuildConfig-wired overloads match current build mode strictly.
        assertEquals(BuildConfig.ENABLE_ANDROID_RECITATION, RecitationAvailability.isMushafMicVisible("hafs"))
        assertFalse(RecitationAvailability.isMushafMicVisible("warsh"))
        assertEquals(BuildConfig.ENABLE_ANDROID_RECITATION, RecitationAvailability.isReciteToSearchVisible)
        assertEquals(BuildConfig.ENABLE_ANDROID_RECITATION, RecitationAvailability.isMushafRecitationSettingsVisible(isPlayerContext = false))
        assertFalse(RecitationAvailability.isMushafRecitationSettingsVisible(isPlayerContext = true))
    }

    @Test
    fun overlayAndTapResolutionFailClosedInDefaultBuild() {
        val activeState = MushafRecitationOverlayState(
            status = MushafRecitationStatus.LISTENING,
            hideText = true,
            statusLabel = "Listening",
        )
        assertEquals(BuildConfig.ENABLE_ANDROID_RECITATION, activeState.isOverlayActive)
        assertFalse(MushafRecitationOverlayState.Dormant.isOverlayActive)

        val spans = listOf(
            FfiHifzLineWordCharSpan(
                startChar = 0u,
                wordEndChar = 5u,
                surah = 1u,
                ayah = 1u,
                wordPosition1based = 1u,
            ),
        )
        val marks = listOf(
            MushafRecitationWordMark(
                surah = 1,
                ayah = 1,
                wordIndex0Based = 0,
                totalWords = 4,
                kind = FfiHifzWordMarkKind.WRONG,
                status = FfiHifzWordMarkStatus.MISTAKE,
            ),
        )
        val hit = resolveTappedRecitationMark(
            lineSpans = spans,
            charIndex = 2,
            marks = marks,
        )
        if (!BuildConfig.ENABLE_ANDROID_RECITATION) {
            assertNull("Tap hit-testing must fail closed when RECITATION_AVAILABLE=false", hit)
        } else {
            assertNotNull("Opt-in tap hit-testing must delegate to live Rust hifzMarkAtChar", hit)
            assertEquals(1, hit!!.surah)
            assertEquals(1, hit.ayah)
            assertEquals(0, hit.wordIndex0Based)
            assertEquals(FfiHifzWordMarkKind.WRONG, hit.kind)
            assertEquals(FfiHifzWordMarkStatus.MISTAKE, hit.status)
            assertNull(
                "Out-of-range charIndex must return null in opt-in mode",
                resolveTappedRecitationMark(lineSpans = spans, charIndex = 99, marks = marks),
            )
        }
    }

    @Test
    fun disabledCaptureAndInferenceBackendsFailClosedCleanly() {
        assertFalse(DisabledAudioCaptureSource.isCapturing)
        assertFalse(DisabledAudioCaptureSource.hasPermission())
        assertEquals(
            AudioCaptureStartResult.Unavailable,
            DisabledAudioCaptureSource.start(onFrameLe = {}, onError = {}),
        )
        DisabledAudioCaptureSource.stop()
        DisabledAudioCaptureSource.close()

        assertFalse(DisabledRecitationInferenceBackend.isAvailable)
        assertFalse(DisabledRecitationInferenceBackend.isTilawaLoaded)
        assertFalse(DisabledRecitationInferenceBackend.isJudgeLoaded)
        assertFalse(DisabledRecitationInferenceBackend.loadTilawa("/tmp/model.onnx"))
        assertFalse(DisabledRecitationInferenceBackend.loadJudge("/tmp/judge.onnx"))
        assertNull(DisabledRecitationInferenceBackend.inferTilawaLe(ByteArray(TilawaTensorSpec.TILAWA_WINDOW_BYTES), 1))
        assertNull(DisabledRecitationInferenceBackend.inferJudgeLe(ByteArray(TilawaTensorSpec.judgeFeatureBytes(16)), 16))
        DisabledRecitationInferenceBackend.resetTilawaStates()
        DisabledRecitationInferenceBackend.scheduleIdleUnload()
        DisabledRecitationInferenceBackend.handleMemoryPressure()
        DisabledRecitationInferenceBackend.close()
    }

    @Test
    fun startingAnySessionFailsClosedWithoutTouchingAudioEngineOrInferenceWhenUnavailable() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val dir = tempFolder.newFolder("unavailable_gate")
        val refFile = File(dir, "ref.json").apply { writeBytes(ByteArray(16) { 1 }) }
        val modelFile = File(dir, "tilawa.onnx").apply { writeBytes(ByteArray(16) { 2 }) }
        val paths = TilawaAssetPaths(
            referencePath = refFile.absolutePath,
            tilawaModelPath = modelFile.absolutePath,
        )

        var capturePermChecked = 0
        var captureStartCalls = 0
        val spyCapture = object : AudioCaptureSource {
            override val isCapturing: Boolean = false
            override fun hasPermission(): Boolean {
                capturePermChecked += 1
                return true
            }
            override fun start(
                onFrameLe: (ByteArray) -> Unit,
                onError: (String) -> Unit,
                onEvent: (AudioCaptureEvent) -> Unit,
            ): AudioCaptureStartResult {
                captureStartCalls += 1
                return AudioCaptureStartResult.Started
            }
            override fun stop() = Unit
        }

        var engineLoadCalls = 0
        val spyEngine = NoOpSpyEngineAdapter { engineLoadCalls += 1 }
        var micExclusionCalls = 0
        var downloadRequestCalls = 0

        val controller = HifzRecitationController(
            audioCapture = spyCapture,
            engine = spyEngine,
            inference = DisabledRecitationInferenceBackend,
            assetPathsProvider = { paths },
            setMicActive = {
                micExclusionCalls += 1
                null
            },
            isRecitationAvailable = { false },
            // @ai-start
            modelDownload = {
                downloadRequestCalls += 1
                emptyFlow()
            },
            // @ai-end
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
        )

        controller.preparePassage("Al-Fatihah 1:1", fatiha1, hideText = true)

        assertFalse(controller.startRecitation())
        assertEquals(HifzRecitationPhase.UNAVAILABLE, controller.uiState.value.phase)
        assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)

        assertFalse(controller.startWhichAyah(HifzVerseRef(1, 1)))
        assertEquals(IdentifyStatus.STOPPED, controller.identifyState.value.status)
        assertFalse(controller.identifyState.value.isListening)

        assertFalse(controller.startPractice(PracticeTarget(fromSurah = 1, fromAyah = 1, toSurah = 1, toAyah = 1), fatiha1))
        assertFalse(controller.practiceState.value.isListening)
        assertFalse(controller.retryPractice())

        controller.openModelDownloadSheet()
        assertFalse(controller.uiState.value.showModelDownloadSheet)
        assertFalse(controller.startRecitation(allowDownload = true)) // @ai

        advanceUntilIdle()

        assertEquals("Must never query mic permission when unavailable", 0, capturePermChecked)
        assertEquals("Must never start AudioRecord when unavailable", 0, captureStartCalls)
        assertEquals("Must never touch Rust Hifz reference when unavailable", 0, engineLoadCalls)
        assertEquals("Must never touch Rust setMicActive when unavailable", 0, micExclusionCalls)
        assertEquals("Must never schedule model downloads when unavailable", 0, downloadRequestCalls)

        controller.close()
    }

    private class NoOpSpyEngineAdapter(
        private val onLoad: () -> Unit,
    ) : HifzEngineAdapter {
        override val isLoaded: Boolean = false
        override fun loadReference(refPath: String): Boolean {
            onLoad()
            return false
        }
        override fun loadReferenceBytes(refBytes: ByteArray): Boolean {
            onLoad()
            return false
        }
        override fun loadSecondLookAlternativesJson(json: String): Int = error("should not be called")
        override fun loadFollowerConstantsJson(v1ConstantsJson: String, followerConstantsNplJson: String) =
            error("should not be called")
        override fun referenceResidentBytes(): Long = 0L
        override fun startFollowSessionV1(
            passageWords: List<HifzPassageWord>,
            hideText: Boolean,
            enableSecondLook: Boolean,
            checkMistakes: Boolean,
        ): List<HifzWordState> = error("should not be called")
        // @ai-start
        override fun startFreeFollowSessionV1(
            pageWords: List<HifzPassageWord>,
            hint: HifzVerseRef?,
            hideText: Boolean,
            enableSecondLook: Boolean,
            checkMistakes: Boolean,
        ): List<HifzWordState> = error("should not be called")
        override fun isFollowLocked(): Boolean = error("should not be called")
        // @ai-end
        override fun feedPcmChunkLe(pcmI16Le: ByteArray): HifzPcmStepLe = error("should not be called")
        override fun feedPcmChunkLeAt(pcmI16Le: ByteArray, nowMs: Long): HifzPcmStepLe = error("should not be called")
        override fun drainTailWindows(): HifzTailWindowsLe = error("should not be called")
        override fun feedCtcLogitsLe(logitsF32Le: ByteArray, frames: Int, vocab: Int): HifzStepDiffLe =
            error("should not be called")
        override fun feedCtcLogitsLeAt(logitsF32Le: ByteArray, frames: Int, vocab: Int, nowMs: Long): HifzStepDiffLe =
            error("should not be called")
        override fun finishSessionLe(): HifzStepDiffLe = error("should not be called")
        override fun submitJudgeLogitsLe(wordIndex: Int, logProbsF32Le: ByteArray, frames: Int): HifzStepDiffLe =
            error("should not be called")
        override fun submitJudgeLogitsStepLe(wordIndex: Int, logProbsF32Le: ByteArray, frames: Int): HifzJudgeStepLe =
            error("should not be called")
        override fun submitJudgeLogitsStepLeAt(
            wordIndex: Int,
            logProbsF32Le: ByteArray,
            frames: Int,
            nowMs: Long,
        ): HifzJudgeStepLe = error("should not be called")
        override fun submitJudgeLogitsStepForCheckLe(
            wordIndex: Int,
            checkId: Long,
            isAdded: Boolean,
            logProbsF32Le: ByteArray,
            frames: Int,
            nowMs: Long,
        ): HifzJudgeStepLe = error("should not be called")
        override fun submitPaddedJudgeLogitsLe(wordIndex: Int, logProbsF32Le: ByteArray, frames: Int): HifzStepDiffLe =
            error("should not be called")
        override fun submitPaddedJudgeLogitsForCheckLe(
            wordIndex: Int,
            checkId: Long,
            logProbsF32Le: ByteArray,
            frames: Int,
        ): HifzStepDiffLe = error("should not be called")
        override fun judgeFailOpenLe(wordIndex: Int): HifzStepDiffLe = error("should not be called")
        override fun judgeFailOpenForCheckLe(wordIndex: Int, checkId: Long, isAdded: Boolean): HifzStepDiffLe =
            error("should not be called")
        override fun tickJudgeTimeoutsLe(elapsedMs: Long): HifzStepDiffLe = error("should not be called")
        override fun failOpenAllPendingJudgesLe(): HifzStepDiffLe = error("should not be called")
        override fun judgeStats(): HifzJudgeStats = HifzJudgeStats()
        override fun setHideText(hidden: Boolean): List<HifzWordState> = error("should not be called")
        override fun isCheckMistakes(): Boolean = false
        override fun peekNextWord(): List<HifzWordState> = error("should not be called")
        override fun peekNextAyah(): List<HifzWordState> = error("should not be called")
        override fun snapshot(): List<HifzWordState> = emptyList()
        override fun summary(): HifzSessionSummary = HifzSessionSummary()
        override fun revealedThrough(): HifzRevealedThrough? = null
        override fun isWordRevealed(surah: Int, ayah: Int, position1Based: Int): Boolean = false
        override fun activeMarks(): List<HifzWordMark> = emptyList()
        override fun dismissMistake(wordIndex: Int): HifzStepDiffLe = error("should not be called")
        override fun dismissMistakeWithKind(wordIndex: Int, added: Boolean): HifzStepDiffLe = error("should not be called")
        override fun dismissedMistakes(): List<HifzMistakeEntry> = emptyList()
        override fun setCurrentMushafPage(page: Int) = Unit
        override fun setPageHint(hint: HifzVerseRef?, pageAyat: List<HifzVerseRef>) = Unit
        override fun checkAutoPageTurn(script: MushafScript): HifzAutoPageTurn? = null
        override fun identicalAyatOf(surah: Int, ayah: Int): List<HifzVerseRef> = emptyList()
        override fun markAtChar(
            spans: List<HifzLineWordCharSpan>,
            charIndex: Int,
            marks: List<HifzWordMark>,
        ): HifzWordMark? = null
        override fun onInterruptionBegan(nowMs: Long): Boolean = false
        override fun onInterruptionEnded(nowMs: Long, micResumed: Boolean): HifzStopReason? = null
        override fun holdSession(): Boolean = false
        override fun releaseSession(nowMs: Long): Boolean = false
        override fun checkWatchdog(nowMs: Long): HifzStopReason? = null
        override fun sessionLifecycleState(): HifzLifecycleState = HifzLifecycleState.IDLE
        override fun startIdentifySession(config: IdentifyConfig) = error("should not be called")
        override fun identifyFeedPcmChunkLe(pcmI16Le: ByteArray): HifzPcmStepLe = error("should not be called")
        override fun identifyFeedPcmChunkLeAt(pcmI16Le: ByteArray, nowMs: Long): HifzPcmStepLe = error("should not be called")
        override fun identifyDrainTailWindows(): HifzTailWindowsLe = error("should not be called")
        override fun identifyFeedCtcLogitsLe(logitsF32Le: ByteArray, frames: Int, vocab: Int): IdentifyUpdate =
            error("should not be called")
        override fun finishIdentifySession(): IdentifySummary = error("should not be called")
        override fun startPracticeSession(target: PracticeTarget, passageWords: List<HifzPassageWord>): List<HifzWordState> =
            error("should not be called")
        override fun practiceFeedPcmChunkLe(pcmI16Le: ByteArray): HifzPcmStepLe = error("should not be called")
        override fun practiceFeedPcmChunkLeAt(pcmI16Le: ByteArray, nowMs: Long): HifzPcmStepLe = error("should not be called")
        override fun practiceDrainTailWindows(): HifzTailWindowsLe = error("should not be called")
        override fun practiceFeedCtcLogitsLe(logitsF32Le: ByteArray, frames: Int, vocab: Int): PracticeUpdate =
            error("should not be called")
        override fun practiceRetryAttempt(): List<HifzWordState> = error("should not be called")
        override fun practiceAttempt(): Int = 1
        override fun finishPracticeSession(): PracticeSummary = error("should not be called")
        override fun close() = Unit
    }
}
