import BayaanCoreModels
import Foundation
import Observation
import os

#if os(iOS)
import UIKit
#endif

// MARK: - Rust `FfiHifzEngine` Backend Seam (Packed LE `Data` Hot Paths, Zero Swift DSP/Alignment)

/// Adapter seam over Rust `BayaanFFI.FfiHifzEngine` covering Follow-Along, 2-pass `secondLook`,
/// `drain_tail_windows`, `AyahIdentifyEngine` ("Which Ayah?"), `PracticeEngine`, `RevealedThrough`,
/// `markAtChar`, auto page-turn, and session interruption/watchdog lifecycle.
public protocol HifzEngineBackend: AnyObject, Sendable {
    func loadReference(path: String) -> Bool
    @discardableResult
    func loadReference(bytes: Data) -> Bool
    @discardableResult
    func loadSecondLookAlternatives(json: String) -> UInt32
    @discardableResult
    func loadFollowerConstants(v1ConstantsJson: String, followerConstantsNplJson: String) -> Bool

    // Follow-Along (`origin/develop` single `recitationHideText` boolean + cross-surah ranges)
    func startFollowSessionV1(
        passageWords: [HifzPassageWord],
        hideText: Bool,
        enableSecondLook: Bool
    ) -> [HifzWordState]
    func startFollowSessionV1(
        passageWords: [HifzPassageWord],
        hideText: Bool,
        enableSecondLook: Bool,
        checkMistakes: Bool
    ) -> [HifzWordState]
    func startFreeFollowSessionV1(
        hint: VerseKey?,
        pageAyat: [VerseKey],
        hideText: Bool,
        enableSecondLook: Bool,
        checkMistakes: Bool
    ) -> [HifzWordState]
    func isFollowLocked() -> Bool
    func followSnapshot() -> [HifzWordState]
    func feedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe
    func feedPcmChunkLe(_ pcmI16Le: Data, nowMs: UInt64) -> HifzPcmStepLe
    func drainTailWindows() -> HifzTailWindows
    func feedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> HifzStepDiffLe
    func feedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32, nowMs: UInt64) -> HifzStepDiffLe
    func feedRecognizedText(_ arabicText: String) -> HifzStepDiffLe

    // Full 2-pass `secondLook` (`CHECK_TIMEOUT_MS = 2000`, `CHECK_QUEUE_CAP = 4`, fail-open)
    func submitJudgeLogitsStepLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32) -> HifzJudgeStep
    func submitJudgeLogitsStepLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32, nowMs: UInt64) -> HifzJudgeStep
    func submitJudgeLogitsStepForCheckLe(
        wordIndex: UInt32,
        checkId: UInt64,
        isAdded: Bool,
        logProbsF32Le: Data,
        frames: UInt32,
        nowMs: UInt64
    ) -> HifzJudgeStep
    func submitPaddedJudgeLogitsLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32) -> HifzStepDiffLe
    func submitPaddedJudgeLogitsForCheckLe(
        wordIndex: UInt32,
        checkId: UInt64,
        logProbsF32Le: Data,
        frames: UInt32
    ) -> HifzStepDiffLe
    func judgeFailOpenLe(wordIndex: UInt32) -> HifzStepDiffLe
    func judgeFailOpenForCheckLe(wordIndex: UInt32, checkId: UInt64, isAdded: Bool) -> HifzStepDiffLe
    func tickJudgeTimeoutsLe(elapsedMs: UInt64) -> HifzStepDiffLe
    func failOpenAllPendingJudgesLe() -> HifzStepDiffLe
    func judgeStats() -> HifzJudgeStats

    // Hide/Reveal, Marks, Dismissal, Auto Page-Turn & Identical Ayat
    func setHideText(_ hidden: Bool) -> [HifzWordState]
    func peekNextWord() -> [HifzWordState]
    func peekNextAyah() -> [HifzWordState]
    func revealedThrough() -> HifzRevealedThrough?
    func isWordRevealed(surah: UInt16, ayah: UInt16, position1Based: UInt16) -> Bool
    func activeMarks() -> [HifzWordMark]
    func dismissMistake(wordIndex: UInt32) -> HifzStepDiffLe
    func dismissMistake(wordIndex: UInt32, added: Bool) -> HifzStepDiffLe
    func dismissedMistakes() -> [HifzMistakeEntry]
    func setCurrentMushafPage(_ page: UInt16)
    func checkAutoPageTurn(script: MushafScript) -> HifzAutoPageTurn?
    func identicalAyatOf(surah: UInt16, ayah: UInt16) -> [VerseKey]
    func markAtChar(spans: [HifzLineWordCharSpan], charIndex: UInt32, marks: [HifzWordMark]) -> HifzWordMark?
    func finishSessionLe() -> HifzStepDiffLe

    // Interruption / Hold / Watchdog Lifecycle (`sessionRunner.ts`)
    @discardableResult
    func onInterruptionBegan(nowMs: UInt64) -> Bool
    func onInterruptionEnded(nowMs: UInt64, micResumed: Bool) -> HifzStopReason?
    @discardableResult
    func holdSession() -> Bool
    @discardableResult
    func releaseSession(nowMs: UInt64) -> Bool
    func checkWatchdog(nowMs: UInt64) -> HifzStopReason?
    func sessionLifecycleState() -> HifzLifecycleState

    // Whole-Quran "Which Ayah?" Identify Streaming
    func startIdentifySession(
        hintSurah: UInt16?,
        hintAyah: UInt16?,
        timeoutMs: UInt64,
        engineVersion: TilawaEngineVersion
    ) -> Bool
    func identifyFeedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe
    func identifyFeedPcmChunkLe(_ pcmI16Le: Data, nowMs: UInt64) -> HifzPcmStepLe
    func identifyDrainTailWindows() -> HifzTailWindows
    func identifyFeedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> IdentifyUpdateModel
    func finishIdentifySession() -> IdentifySummaryModel

    // Targeted Ayah Practice Streaming (`PracticeService.ts`)
    func startPracticeSession(target: PracticeTargetModel) -> [HifzWordState]
    func practiceFeedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe
    func practiceFeedPcmChunkLe(_ pcmI16Le: Data, nowMs: UInt64) -> HifzPcmStepLe
    func practiceDrainTailWindows() -> HifzTailWindows
    func practiceFeedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> PracticeUpdateModel
    func practiceRetryAttempt() -> [HifzWordState]
    func retryPracticeAttempt() -> (words: [HifzWordState], attempt: UInt32)?
    func practiceAttempt() -> UInt32?
    func finishPracticeSession() -> PracticeSummaryModel
}

public extension HifzEngineBackend {
    func startFollowSessionV1(
        passageWords: [HifzPassageWord],
        hideText: Bool,
        enableSecondLook: Bool,
        checkMistakes: Bool
    ) -> [HifzWordState] {
        _ = checkMistakes
        return startFollowSessionV1(
            passageWords: passageWords,
            hideText: hideText,
            enableSecondLook: enableSecondLook
        )
    }

    func startFreeFollowSessionV1(
        hint: VerseKey?,
        pageAyat: [VerseKey],
        hideText: Bool,
        enableSecondLook: Bool,
        checkMistakes: Bool
    ) -> [HifzWordState] {
        _ = hint
        _ = pageAyat
        _ = hideText
        _ = enableSecondLook
        _ = checkMistakes
        return []
    }

    func isFollowLocked() -> Bool {
        true
    }

    func followSnapshot() -> [HifzWordState] {
        []
    }

    func feedPcmChunkLe(_ pcmI16Le: Data, nowMs: UInt64) -> HifzPcmStepLe {
        _ = nowMs
        return feedPcmChunkLe(pcmI16Le)
    }

    func feedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32, nowMs: UInt64) -> HifzStepDiffLe {
        _ = nowMs
        return feedCtcLogitsLe(logitsF32Le, frames: frames, vocab: vocab)
    }

    func submitJudgeLogitsStepLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32, nowMs: UInt64) -> HifzJudgeStep {
        _ = nowMs
        return submitJudgeLogitsStepLe(wordIndex: wordIndex, logProbsF32Le: logProbsF32Le, frames: frames)
    }

    func submitJudgeLogitsStepForCheckLe(
        wordIndex: UInt32,
        checkId: UInt64,
        isAdded: Bool,
        logProbsF32Le: Data,
        frames: UInt32,
        nowMs: UInt64
    ) -> HifzJudgeStep {
        _ = checkId
        _ = isAdded
        return submitJudgeLogitsStepLe(
            wordIndex: wordIndex,
            logProbsF32Le: logProbsF32Le,
            frames: frames,
            nowMs: nowMs
        )
    }

    func submitPaddedJudgeLogitsForCheckLe(
        wordIndex: UInt32,
        checkId: UInt64,
        logProbsF32Le: Data,
        frames: UInt32
    ) -> HifzStepDiffLe {
        _ = checkId
        return submitPaddedJudgeLogitsLe(
            wordIndex: wordIndex,
            logProbsF32Le: logProbsF32Le,
            frames: frames
        )
    }

    func judgeFailOpenForCheckLe(wordIndex: UInt32, checkId: UInt64, isAdded: Bool) -> HifzStepDiffLe {
        _ = checkId
        _ = isAdded
        return judgeFailOpenLe(wordIndex: wordIndex)
    }

    func dismissMistake(wordIndex: UInt32, added: Bool) -> HifzStepDiffLe {
        _ = added
        return dismissMistake(wordIndex: wordIndex)
    }

    func dismissedMistakes() -> [HifzMistakeEntry] {
        []
    }

    func identifyFeedPcmChunkLe(_ pcmI16Le: Data, nowMs: UInt64) -> HifzPcmStepLe {
        _ = nowMs
        return identifyFeedPcmChunkLe(pcmI16Le)
    }

    func practiceFeedPcmChunkLe(_ pcmI16Le: Data, nowMs: UInt64) -> HifzPcmStepLe {
        _ = nowMs
        return practiceFeedPcmChunkLe(pcmI16Le)
    }

    func retryPracticeAttempt() -> (words: [HifzWordState], attempt: UInt32)? {
        let words = practiceRetryAttempt()
        if let attempt = practiceAttempt() {
            return (words, attempt)
        }
        return words.isEmpty ? nil : (words, 2)
    }

    func practiceAttempt() -> UInt32? {
        nil
    }
}

/// Shared localization helper for Recitation UI & Controller (`bayaan_data/locales/{en,ar}/*.json`).
internal enum RecitationL10n {
    static func tr(
        _ key: String,
        params: [TranslationParam] = [],
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let value = params.isEmpty
                ? engine.translate(key)
                : engine.translateWith(key: key, params: params)
            if !value.isEmpty && value != key {
                return value
            }
        }
        var fallback = (language == .ar) ? ar : en
        for param in params {
            fallback = fallback.replacingOccurrences(of: "{{\(param.key)}}", with: param.value)
        }
        return fallback
    }

    static func formatNumber(_ value: Int, engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        if let engine, engine.currentLanguage() == language {
            let formatted = engine.formatNumber(Int64(value))
            if !formatted.isEmpty {
                return formatted
            }
        }
        return language == .ar ? arabicIndicDigits(String(value)) : String(value)
    }

    static func localizeDigits(_ raw: String, language: LanguageCode) -> String {
        language == .ar ? arabicIndicDigits(raw) : raw
    }

    static func arabicIndicDigits(_ value: String) -> String {
        let map: [Character: Character] = [
            "0": "٠", "1": "١", "2": "٢", "3": "٣", "4": "٤",
            "5": "٥", "6": "٦", "7": "٧", "8": "٨", "9": "٩",
        ]
        return String(value.map { map[$0] ?? $0 })
    }

    static func surahDisplayName(
        _ surah: UInt16,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        if let meta = try? engine?.surah(number: surah) {
            if language == .ar, !meta.nameArabic.isEmpty {
                return meta.nameArabic
            }
            return meta.name
        }
        let num = formatNumber(Int(surah), engine: engine, language: language)
        return tr(
            "common:labels.surahNumber",
            params: [TranslationParam(key: "number", value: num)],
            engine: engine,
            language: language,
            en: "Surah {{number}}",
            ar: "سورة {{number}}"
        )
    }

    static func identifyErrorMessage(
        _ code: IdentifyErrorCode,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        switch code {
        case .permission:
            return tr(
                "sheets:whichAyah.errors.permission",
                engine: engine,
                language: language,
                en: "Allow microphone access for Bayaan in Settings.",
                ar: "اسمح لبيان باستخدام الميكروفون من الإعدادات."
            )
        case .download:
            return tr(
                "sheets:whichAyah.errors.download",
                engine: engine,
                language: language,
                en: "The recognition model didn't download. Check your connection and try again.",
                ar: "لم يكتمل تنزيل نموذج التعرّف. تحقّق من الاتصال وحاول مرة أخرى."
            )
        case .mic:
            return tr(
                "sheets:whichAyah.errors.mic",
                engine: engine,
                language: language,
                en: "The microphone stopped.",
                ar: "توقف الميكروفون."
            )
        case .interrupted:
            return tr(
                "sheets:whichAyah.errors.interrupted",
                engine: engine,
                language: language,
                en: "Listening stopped because another app used audio.",
                ar: "توقف الاستماع لأن تطبيقًا آخر استخدم الصوت."
            )
        case .other:
            return tr(
                "sheets:whichAyah.errors.other",
                engine: engine,
                language: language,
                en: "Something went wrong while starting to listen.",
                ar: "حدث خطأ أثناء بدء الاستماع."
            )
        }
    }

    static func markKindMessage(
        kind: RecitationMarkKind,
        status: RecitationWordMarkStatusKind,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        if status == .corrected {
            return tr(
                "sheets:recitationSummary.markKinds.corrected",
                engine: engine,
                language: language,
                en: "You went back and recited it correctly.",
                ar: "رجعت إليها وقرأتها صحيحة."
            )
        }
        switch kind {
        case .missed:
            return tr(
                "sheets:recitationSummary.markKinds.missed",
                engine: engine,
                language: language,
                en: "You may have missed this word.",
                ar: "ربما فاتتك هذه الكلمة."
            )
        case .wrong:
            return tr(
                "sheets:recitationSummary.markKinds.wrong",
                engine: engine,
                language: language,
                en: "You may have said a different word here.",
                ar: "ربما قلت كلمة مختلفة هنا."
            )
        case .added:
            return tr(
                "sheets:recitationSummary.markKinds.added",
                engine: engine,
                language: language,
                en: "An extra word may have been heard here.",
                ar: "ربما سُمعت كلمة زائدة هنا."
            )
        case .tashkeel:
            return tr(
                "sheets:recitationSummary.markKinds.tashkeel",
                engine: engine,
                language: language,
                en: "A vowel or shadda may have sounded different here.",
                ar: "ربما اختلفت حركة أو شدّة في هذه الكلمة."
            )
        case .tajweed:
            return tr(
                "sheets:recitationSummary.markKinds.tajweed",
                engine: engine,
                language: language,
                en: "A tajweed rule or letter sound may have sounded off here.",
                ar: "ربما احتاج حكم تجويد أو مخرج حرف إلى مراجعة هنا."
            )
        }
    }

    static func shownFlagMessage(
        _ kind: RecitationShownFlagKind?,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        switch kind {
        case .skippedAyah:
            return tr(
                "sheets:recitationSummary.kinds.skippedAyah",
                engine: engine,
                language: language,
                en: "You may have skipped this ayah.",
                ar: "ربما تجاوزت هذه الآية."
            )
        case .skippedWord:
            return tr(
                "sheets:recitationSummary.kinds.skippedWord",
                engine: engine,
                language: language,
                en: "A word here may have been skipped.",
                ar: "ربما فاتتك كلمة هنا."
            )
        case .similarAyah:
            return tr(
                "sheets:recitationSummary.kinds.similarAyah",
                engine: engine,
                language: language,
                en: "This may have turned into a similar ayah.",
                ar: "ربما انتقلت هنا إلى آية مشابهة."
            )
        case .differentWord:
            return tr(
                "sheets:recitationSummary.kinds.differentWord",
                engine: engine,
                language: language,
                en: "A word here may have been different.",
                ar: "ربما اختلفت كلمة هنا."
            )
        case nil:
            return tr(
                "sheets:recitationSummary.worthChecking",
                engine: engine,
                language: language,
                en: "Worth checking this ayah.",
                ar: "تستحق المراجعة."
            )
        }
    }

    static func practiceOutcomeMessage(
        _ outcome: PracticeOutcomeKind,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        switch outcome {
        case .clean:
            return tr(
                "sheets:practice.verdict.clean",
                engine: engine,
                language: language,
                en: "Clean this time.",
                ar: "سليمة هذه المرة."
            )
        case .flagged:
            return tr(
                "sheets:practice.verdict.flagged",
                engine: engine,
                language: language,
                en: "Still worth checking:",
                ar: "ما زال يستحق المراجعة:"
            )
        case .partial:
            return tr(
                "sheets:practice.verdict.partial",
                engine: engine,
                language: language,
                en: "You stopped before the end.",
                ar: "توقفت قبل النهاية."
            )
        case .other:
            return tr(
                "sheets:practice.verdict.other",
                engine: engine,
                language: language,
                en: "That sounded like a different ayah.",
                ar: "بدت هذه آية أخرى."
            )
        case .nothing:
            return tr(
                "sheets:practice.verdict.nothing",
                engine: engine,
                language: language,
                en: "Bayaan didn't hear the ayah.",
                ar: "لم يسمع بيان الآية."
            )
        }
    }
}

// MARK: - ONNX Runtime Packed-LE Inference Seam (Zero CoreML Fallback)

public struct OnnxInferenceConfig: Sendable {
    public let intraOpThreads: Int
    public let tilawaVocabSize: Int

    public init(intraOpThreads: Int = 2, tilawaVocabSize: Int = 38) {
        self.intraOpThreads = intraOpThreads
        self.tilawaVocabSize = tilawaVocabSize
    }
}

/// Packed Little-Endian `Data` neural inference seam backed strictly by dual-mutex
/// `BayaanOrtSessionManager` (zero `[Float]` intermediate copies, zero CoreML fallback).
public protocol RecitationInferenceBackend: AnyObject, Sendable {
    var isAvailable: Bool { get }
    var isTilawaLoaded: Bool { get }
    var isJudgeLoaded: Bool { get }
    var lastError: String? { get }

    func loadTilawa(modelURL: URL, config: OnnxInferenceConfig) -> Bool
    func resetTilawaStates()
    /// Infers packed LE `f32` CTC log-probabilities (`[frames, 38]`) from packed LE `f32` fbank windows (`[windowCount, 45, 80]`).
    func inferTilawaLe(fbankWindowsLe: Data, windowCount: Int) -> (logitsLe: Data, frames: Int)?

    /// Loads `quran-asr-small.int8.onnx` strictly on CPU EP (1 intra/inter thread, no CPU arena/mem pattern).
    func loadJudge(modelURL: URL) -> Bool
    /// Infers packed LE `f32` judge log-probabilities (`[outputFrames, 31]`) from packed LE `f32` fbank features (`[frames, 80]`).
    func inferJudgeLe(fbankFeaturesLe: Data, frames: Int) -> (logProbsLe: Data, outputFrames: Int)?

    func scheduleIdleUnload(afterSeconds seconds: TimeInterval)
    func handleMemoryWarning()
    func close()
}

public extension RecitationInferenceBackend {
    var lastError: String? { nil }

    func scheduleIdleUnload(afterSeconds seconds: TimeInterval) {
        _ = seconds
    }
}

// MARK: - Active Session Kind & UI State

public enum ActiveRecitationMode: Equatable, Sendable {
    case none
    case followAlong
    case identify
    case practice
}

public struct HifzUiState: Sendable {
    public static let waveformBarCount = 24

    public var phase: HifzRecitationPhase = .idle
    public var lifecycleState: HifzLifecycleState = .idle
    public var passageTitle: String = ""
    public var hideText: Bool = false
    public var checkMistakesEnabled: Bool = true
    /// Experimental Tashkeel (Beta) checking preference (`recitationCheckTashkeel`).
    public var checkTashkeelEnabled: Bool = false
    /// Experimental Tajweed (Alpha) checking preference (`recitationCheckTajweed`).
    public var checkTajweedEnabled: Bool = false
    /// Snapshotted `checkMistakesEnabled` for the active/last follow-along take (`origin/develop` `memo.check`).
    public var activeTakeChecksMistakes: Bool = true
    public var mistakeHapticsEnabled: Bool = true
    public var temporaryPractice: Bool = false
    public var words: [HifzWordState] = []
    public var revealedThrough: HifzRevealedThrough? = nil
    public var activeMarks: [HifzWordMark] = []
    public var isSpeechActive: Bool = false
    public var micLevel: Float = 0
    public var waveformBars: [Float] = Array(repeating: 0, count: HifzUiState.waveformBarCount)
    public var activeBanner: HifzMistakeBanner?
    public var summary: HifzSessionSummary = HifzSessionSummary()
    public var summaryPayload: RecitationSummaryPayload? = nil
    public var lastTakeId: String? = nil
    public var judgeStats: HifzJudgeStats = HifzJudgeStats()
    public var statusText: String = "Tap microphone to recite"
    public var errorMessage: String?
    public var showModelDownloadSheet: Bool = false
    public var showSummarySheet: Bool = false
    public var isJudgeEnabled: Bool = false
    public var isHeld: Bool = false
    /// `true` once follow-along has locked onto the reader's starting ayah (`false` while in
    /// whole-Quran free-recitation "Finding your place…" phase).
    public var isLocked: Bool = false

    public init() {}
}

/// Isolated high-frequency (~23 Hz) microphone meter state so waveform pill animations
/// update without invalidating `HifzUiState` observers such as `MushafReaderView.body`.
@MainActor
@Observable
public final class HifzAudioMeterState {
    public var isSpeechActive: Bool = false
    public var micLevel: Float = 0
    public var waveformBars: [Float] = Array(repeating: 0, count: HifzUiState.waveformBarCount)

    public init() {}

    public func update(level: Float, isSpeech: Bool) {
        if isSpeechActive != isSpeech {
            isSpeechActive = isSpeech
        }
        micLevel = level
        var bars = waveformBars
        if !bars.isEmpty {
            bars.removeFirst()
            bars.append(min(max(level, 0.05), 1.0))
            waveformBars = bars
        }
    }

    public func reset() {
        if isSpeechActive { isSpeechActive = false }
        if micLevel != 0 { micLevel = 0 }
        if waveformBars.contains(where: { $0 != 0 }) {
            waveformBars = Array(repeating: 0, count: HifzUiState.waveformBarCount)
        }
    }
}

// MARK: - Priority Judge Queue (`CHECK_QUEUE_CAP = 4`, Pass-2 Head Priority)

private final class SecondLookPriorityQueue: @unchecked Sendable {
    static let pass1Cap = 4

    private let lock = NSLock()
    private var queue: [HifzJudgeRequestLe] = []
    private var isProcessing = false
    private var isActive = false

    func activate() {
        lock.withLock {
            queue.removeAll(keepingCapacity: false)
            isActive = true
        }
    }

    func deactivate() -> [HifzJudgeRequestLe] {
        lock.withLock {
            isActive = false
            let drained = queue
            queue.removeAll(keepingCapacity: false)
            return drained
        }
    }

    /// Enqueues Pass 1 at tail (enforcing `CHECK_QUEUE_CAP = 4`, returning any dropped request for fail-open)
    /// or Pass 2 at head (`jobs.unshift({look})` per `checkWord.ts`).
    func enqueue(_ request: HifzJudgeRequestLe) -> (shouldStartWorker: Bool, droppedForFailOpen: HifzJudgeRequestLe?) {
        lock.withLock {
            guard isActive else { return (false, request) }
            var dropped: HifzJudgeRequestLe? = nil
            if request.pass == .paddedWord {
                // Pass 2 jumps ahead of queued Pass-1 slots
                queue.insert(request, at: 0)
            } else {
                let waitingPass1Count = queue.filter { $0.pass == .firstPass }.count
                if waitingPass1Count >= Self.pass1Cap {
                    dropped = request
                } else {
                    queue.append(request)
                }
            }
            if dropped != nil {
                return (false, dropped)
            }
            if !isProcessing {
                isProcessing = true
                return (true, nil)
            }
            return (false, nil)
        }
    }

    func popNext() -> HifzJudgeRequestLe? {
        lock.withLock {
            guard isActive, !queue.isEmpty else {
                isProcessing = false
                return nil
            }
            return queue.removeFirst()
        }
    }

    func clearPending() {
        lock.withLock {
            queue.removeAll(keepingCapacity: false)
        }
    }

    var isIdle: Bool {
        lock.withLock { queue.isEmpty && !isProcessing }
    }
}

private final class CaptureStateBox: @unchecked Sendable {
    private let lock = NSLock()
    private var mode: ActiveRecitationMode = .none
    private var isHeld: Bool = false
    private var script: MushafScript = .madani1421
    private var referencesLoaded: Bool = false
    private var sessionMonotonicStartNs: UInt64 = 0
    private var judgeModelURL: URL? = nil
    private var bootGeneration: UInt64 = 0
    private var activeEngineSessionGen: UInt64 = 0
    private var currentLockedAnchor: (surah: UInt16, ayah: UInt16, wordInAyah: UInt16)? = nil

    func snapshot() -> (mode: ActiveRecitationMode, isHeld: Bool, script: MushafScript) {
        lock.withLock { (mode, isHeld, script) }
    }

    func setBootGeneration(_ generation: UInt64) {
        lock.withLock { self.bootGeneration = generation }
    }

    func currentBootGeneration() -> UInt64 {
        lock.withLock { bootGeneration }
    }

    func setActiveEngineSessionGen(_ generation: UInt64) {
        lock.withLock { self.activeEngineSessionGen = generation }
    }

    func clearActiveEngineSessionIfMatching(_ generation: UInt64) -> Bool {
        lock.withLock {
            guard activeEngineSessionGen == generation else { return false }
            activeEngineSessionGen = 0
            return true
        }
    }

    func clearActiveEngineSession() {
        lock.withLock { activeEngineSessionGen = 0 }
    }

    func setScript(_ script: MushafScript) {
        lock.withLock { self.script = script }
    }

    func setMode(_ mode: ActiveRecitationMode, isHeld: Bool? = nil) {
        lock.withLock {
            self.mode = mode
            if let isHeld { self.isHeld = isHeld }
        }
    }

    func setHeld(_ held: Bool) {
        lock.withLock { self.isHeld = held }
    }

    func resetSessionClock() {
        lock.withLock {
            self.sessionMonotonicStartNs = DispatchTime.now().uptimeNanoseconds
        }
    }

    func elapsedSessionMs() -> UInt64 {
        let start = lock.withLock { sessionMonotonicStartNs }
        guard start > 0 else { return 0 }
        let now = DispatchTime.now().uptimeNanoseconds
        guard now >= start else { return 0 }
        return (now - start) / 1_000_000
    }

    func setJudgeModelURL(_ url: URL?) {
        lock.withLock { self.judgeModelURL = url }
    }

    func getJudgeModelURL() -> URL? {
        lock.withLock { judgeModelURL }
    }

    func areReferencesLoaded() -> Bool {
        lock.withLock { referencesLoaded }
    }

    func markReferencesLoaded() {
        lock.withLock { referencesLoaded = true }
    }

    func resetReferencesLoaded() {
        lock.withLock { referencesLoaded = false }
    }

    func setLockedAnchor(_ anchor: (surah: UInt16, ayah: UInt16, wordInAyah: UInt16)?) {
        lock.withLock { currentLockedAnchor = anchor }
    }

    func lockedAnchor() -> (surah: UInt16, ayah: UInt16, wordInAyah: UInt16)? {
        lock.withLock { currentLockedAnchor }
    }
}

private final class ControllerTransitionCleanupBox: @unchecked Sendable {
    var coordinator: BayaanAudioSessionCoordinator?
    var token: UUID?
    deinit {
        if let coordinator, let token {
            coordinator.removeTransitionListener(token)
        }
    }
}

// MARK: - Live Observable Recitation Controller (Follow-Along, Which Ayah & Practice)

@MainActor
@Observable
public final class IosRecitationController {
    public nonisolated static let checkTimeoutMs: UInt64 = 2_000
    public nonisolated static let v1SettleChecksMs: UInt64 = 3_000
    public nonisolated static let leaveMushafUnloadSeconds: TimeInterval = 60.0
    public nonisolated static let defaultIdleUnloadSeconds: TimeInterval = 300.0
    public nonisolated static let watchdogPollNs: UInt64 = 1_000_000_000
    public nonisolated static let identifyTimeoutMs: UInt64 = 20_000
    public nonisolated static let practiceTimeoutMs: UInt64 = 25_000
    public nonisolated static let practiceMaxMs: UInt64 = 180_000
    public nonisolated static let practiceCompleteGraceMs: UInt64 = 1_200

    /// Weak reference to the most recently initialized app-level controller so `BayaanUI`
    /// surfaces (such as `SearchView`'s "Recite to search" row and pushed `MushafSettingsSheetView`)
    /// can access the live Rust-backed Tilawa controller without requiring plumbing through root views.
    public private(set) static weak var activeShared: IosRecitationController?

    public let modelManager: TilawaModelManager
    public let audioCapture: any AudioCaptureSource
    public nonisolated let engine: any HifzEngineBackend
    public nonisolated let inference: any RecitationInferenceBackend
    public nonisolated let config: OnnxInferenceConfig
    public nonisolated let appEngine: (any BayaanEngineProtocol)?
    public let audioSessionCoordinator: BayaanAudioSessionCoordinator?
    public nonisolated let recitationLog: (any RecitationLogDataSource)?

    public private(set) var activeMode: ActiveRecitationMode = .none
    public private(set) var uiState = HifzUiState()
    public let audioMeter = HifzAudioMeterState()
    public private(set) var identifyState = IdentifyUiState()
    public private(set) var practiceState = PracticeUiState()
    public private(set) var recentTakes: [RecitationTakeSummaryModel] = []
    public private(set) var analyticsSummary: RecitationAnalyticsSummaryModel = RecitationAnalyticsSummaryModel()

    /// Invoked on `@MainActor` when Rust's `check_auto_page_turn` signals that recitation crossed onto another Mushaf page.
    public var onAutoPageTurn: (@MainActor (_ turn: HifzAutoPageTurn) -> Void)?

    private nonisolated static let logger = Logger(
        subsystem: "com.bayaan.app",
        category: "RecitationController"
    )

    private var bootGeneration: UInt64 = 0
    private var activeBootTask: Task<Void, Never>?
    private var activePassage: [HifzPassageWord] = []
    private var isFreeRecitationMode: Bool = false
    private var freeRecitationHint: VerseKey?
    private var freeRecitationPageAyat: [VerseKey] = []
    private var activeMushafPage: UInt16?
    private var activeScript: MushafScript = .madani1421
    private var bannerCounter: UInt64 = 0
    private var sessionStartedAtMs: Int64 = 0
    private var sessionMonotonicStartNs: UInt64 = 0
    public private(set) var recordedPeeks: [RecitationTakePeekModel] = []
    private var dismissedMarkIds: Set<String> = []
    private var liveDismissedMarks: [RecitationMistakeSelection] = []
    private var isStoppingFollowAlong: Bool = false
    private var isStoppingIdentify: Bool = false
    private var isStoppingPractice: Bool = false
    private var checkMistakesForTake: Bool = true
    private var checkTashkeelForTake: Bool = false
    private var checkTajweedForTake: Bool = false
    private var hapticNotifiedMarkIds: Set<String> = []
    private var watchdogTask: Task<Void, Never>?
    private var practiceGraceTask: Task<Void, Never>?
    private var identifyTimeoutTask: Task<Void, Never>?
    private var practiceMaxTask: Task<Void, Never>?
    private let transitionCleanup = ControllerTransitionCleanupBox()

    /// Embedded Tilawa v5 (`@tilawa/core@2.5.1`) engine used for Follow-Along, Which Ayah?, and Practice on live iOS ORT runtimes.
    private nonisolated let tilawaV5Engine: TilawaV5Engine?
    private nonisolated let v5ActiveFlag = TilawaV5AtomicFlag()
    private var v5MarkBook = TilawaV5MarkBook()
    private var v5RecitedAyahOrder: [VerseKey] = []
    private var v5RecitedAyahSet: Set<VerseKey> = []
    private var v5WordsByAyah: [VerseKey: [HifzWordState]] = [:]
    private var v5CurrentCursor: (surah: UInt16, ayah: UInt16, word0: UInt16)?
    private var v5LastSpeechAtMs: UInt64 = 0
    private var v5HeardSpeech: Bool = false
    private var v5PracticeTarget: PracticeTargetModel?
    private var v5PracticeAttempt: UInt32 = 1
    private var v5PracticeReachedWords: Set<String> = []
    private var v5PracticeGraceArmed: Bool = false

    /// Isolated serial queues guaranteeing Tilawa streaming NEVER waits on 2-pass `secondLook` judge inference.
    private nonisolated let pipelineQueue = DispatchQueue(label: "com.bayaan.hifz.pipeline", qos: .userInitiated)
    private nonisolated let judgeQueue = DispatchQueue(label: "com.bayaan.hifz.judge", qos: .utility)
    private nonisolated let secondLookQueue = SecondLookPriorityQueue()
    private nonisolated let captureState = CaptureStateBox()

    public init(
        modelManager: TilawaModelManager,
        audioCapture: any AudioCaptureSource = HifzAudioCapture(),
        engine: any HifzEngineBackend,
        inference: any RecitationInferenceBackend,
        config: OnnxInferenceConfig = OnnxInferenceConfig(),
        appEngine: (any BayaanEngineProtocol)? = nil,
        audioSessionCoordinator: BayaanAudioSessionCoordinator? = nil,
        recitationLog: (any RecitationLogDataSource)? = nil
    ) {
        self.modelManager = modelManager
        self.audioCapture = audioCapture
        self.engine = engine
        self.inference = inference
        self.config = config
        self.appEngine = appEngine
        self.audioSessionCoordinator = audioSessionCoordinator
        self.recitationLog = recitationLog
        if let ortRuntime = inference as? any TilawaOrtRuntime {
            self.tilawaV5Engine = TilawaV5Engine(runtime: ortRuntime)
        } else {
            self.tilawaV5Engine = nil
        }
        if let audioSessionCoordinator {
            transitionCleanup.coordinator = audioSessionCoordinator
            transitionCleanup.token = audioSessionCoordinator.addTransitionListener { [weak self] transition in
                guard let self else { return }
                if transition.effects.contains(where: {
                    if case .stopRecitation = $0 { return true }
                    return false
                }) {
                    self.stopActiveSessionForSystemReason(.superseded)
                }
            }
        }
        refreshRecitationHistory()
        uiState.statusText = localized(
            en: "Tap microphone to recite",
            ar: "اضغط على الميكروفون للتلاوة"
        )
        Self.activeShared = self
    }

    private var activeLanguage: LanguageCode {
        appEngine?.currentLanguage() ?? .en
    }

    private func localized(
        _ key: String? = nil,
        params: [TranslationParam] = [],
        en: String,
        ar: String
    ) -> String {
        let lang = activeLanguage
        if let key {
            return RecitationL10n.tr(
                key,
                params: params,
                engine: appEngine,
                language: lang,
                en: en,
                ar: ar
            )
        }
        return lang == .ar ? ar : en
    }

    @discardableResult
    private func advanceBootGeneration() -> UInt64 {
        bootGeneration &+= 1
        captureState.setBootGeneration(bootGeneration)
        activeBootTask?.cancel()
        activeBootTask = nil
        return bootGeneration
    }

    private func resetFollowAlongBootStateToIdle() {
        guard activeMode != .followAlong, uiState.phase == .loadingEngine else { return }
        uiState.phase = .idle
        uiState.lifecycleState = .idle
        uiState.isSpeechActive = false
        uiState.micLevel = 0
        uiState.isHeld = false
        uiState.waveformBars = Array(repeating: 0, count: HifzUiState.waveformBarCount)
        audioMeter.reset()
        uiState.statusText = localized(
            en: "Tap microphone to recite",
            ar: "اضغط على الميكروفون للتلاوة"
        )
    }

    private func resetIdentifyBootStateIfNeeded() {
        guard activeMode != .identify else { return }
        identifyState.micOn = false
        if identifyState.status == .loading || identifyState.status == .downloading {
            identifyState.status = .stopped
        }
    }

    private func resetPracticeBootStateIfNeeded() {
        guard activeMode != .practice else { return }
        if practiceState.status == .loading || practiceState.status == .downloading {
            practiceState.status = .idle
        }
    }

    private func resetAllPendingBootStatesIfNeeded() {
        resetFollowAlongBootStateToIdle()
        resetIdentifyBootStateIfNeeded()
        resetPracticeBootStateIfNeeded()
    }

    private func cleanupCancelledFollowAlongEngineSession(generation myGen: UInt64) async {
        let engineRef = engine
        let stateBox = captureState
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            pipelineQueue.async {
                if stateBox.clearActiveEngineSessionIfMatching(myGen) {
                    _ = engineRef.finishSessionLe()
                    _ = engineRef.failOpenAllPendingJudgesLe()
                }
                continuation.resume()
            }
        }
    }

    private func cleanupCancelledIdentifyEngineSession(generation myGen: UInt64) async {
        let engineRef = engine
        let stateBox = captureState
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            pipelineQueue.async {
                if stateBox.clearActiveEngineSessionIfMatching(myGen) {
                    _ = engineRef.finishIdentifySession()
                }
                continuation.resume()
            }
        }
    }

    private func cleanupCancelledPracticeEngineSession(generation myGen: UInt64) async {
        let engineRef = engine
        let stateBox = captureState
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            pipelineQueue.async {
                if stateBox.clearActiveEngineSessionIfMatching(myGen) {
                    _ = engineRef.finishPracticeSession()
                }
                continuation.resume()
            }
        }
    }

    private func localizedModelLoadErrorMessage(detail: String?) -> String {
        if let detail, !detail.isEmpty {
            Self.logger.error("Recitation offline model load error: \(detail, privacy: .public)")
        } else {
            Self.logger.error("Recitation offline model load error: unknown failure")
        }
        return RecitationL10n.identifyErrorMessage(
            .other,
            engine: appEngine,
            language: activeLanguage
        )
    }

    private func localizedAudioCaptureErrorMessage(_ error: Error) -> String {
        Self.logger.error("Recitation audio capture error: \(error.localizedDescription, privacy: .public)")
        if let capErr = error as? HifzAudioCaptureError {
            switch capErr {
            case .permissionDenied:
                return RecitationL10n.identifyErrorMessage(
                    .permission,
                    engine: appEngine,
                    language: activeLanguage
                )
            case .invalidHardwareFormat, .converterUnavailable, .engineStartFailed:
                return localized(
                    "reader:recitation.errorMicSilent",
                    en: "The microphone stopped. Tap the mic to start again.",
                    ar: "توقف الميكروفون. اضغط على الميكروفون للبدء من جديد."
                )
            }
        }
        return RecitationL10n.identifyErrorMessage(
            .other,
            engine: appEngine,
            language: activeLanguage
        )
    }

    private func localizedModelDownloadErrorMessage(_ error: Error) -> String {
        Self.logger.error("Recitation model download error: \(error.localizedDescription, privacy: .public)")
        return RecitationL10n.identifyErrorMessage(
            .download,
            engine: appEngine,
            language: activeLanguage
        )
    }

    // MARK: - Follow-Along Passage Preparation & Single `recitationHideText` Toggle

    public func preparePassage(
        title: String,
        passageWords: [HifzPassageWord],
        hideText: Bool? = nil,
        currentPage: UInt16? = nil,
        script: MushafScript = .madani1421
    ) {
        _ = advanceBootGeneration()
        let resolvedHide = hideText ?? uiState.hideText
        isFreeRecitationMode = false
        freeRecitationHint = nil
        freeRecitationPageAyat = []
        activePassage = passageWords
        activeScript = script
        captureState.setScript(script)

        if let currentPage {
            activeMushafPage = currentPage
            engine.setCurrentMushafPage(currentPage)
        }

        let initialWords = passageWords.enumerated().map { idx, w in
            HifzWordState(
                index: idx,
                surah: w.surah,
                ayah: w.ayah,
                wordInAyah: w.wordInAyah,
                arabicText: w.arabicText,
                status: .pending,
                visibility: resolvedHide ? .hidden : .visible,
                peeked: false
            )
        }

        uiState.phase = .idle
        uiState.lifecycleState = .idle
        uiState.passageTitle = title
        uiState.hideText = resolvedHide
        uiState.activeTakeChecksMistakes = uiState.checkMistakesEnabled
        checkMistakesForTake = uiState.checkMistakesEnabled
        uiState.words = initialWords
        uiState.isLocked = true
        uiState.revealedThrough = nil
        uiState.activeMarks = []
        uiState.summary = HifzSessionSummary(totalWords: passageWords.count)
        uiState.activeBanner = nil
        uiState.errorMessage = nil
        uiState.showSummarySheet = false
        uiState.isHeld = false
        uiState.statusText = localized(
            en: "Tap microphone to recite",
            ar: "اضغط على الميكروفون للتلاوة"
        )
        dismissedMarkIds.removeAll()
        liveDismissedMarks.removeAll()
        hapticNotifiedMarkIds.removeAll()
        recordedPeeks.removeAll()
    }

    /// Prepares whole-Quran Free-Recitation follow-along matching `origin/develop`
    /// (`services/recitation/v1/engine.ts::startFreeRecitation`): starts unlocked ("Finding your
    /// place…") using the open page's ayahs strictly as a soft tie-breaker, emits zero mistakes
    /// before lock, and auto-turns to the locked Surah/page once placed.
    public func prepareFreeRecitation(
        title: String,
        hint: VerseKey?,
        pageAyat: [VerseKey],
        fallbackPassageWords: [HifzPassageWord] = [],
        hideText: Bool? = nil,
        currentPage: UInt16? = nil,
        script: MushafScript = .madani1421
    ) {
        _ = advanceBootGeneration()
        let resolvedHide = hideText ?? uiState.hideText
        isFreeRecitationMode = true
        freeRecitationHint = hint ?? pageAyat.first
        freeRecitationPageAyat = pageAyat
        activePassage = fallbackPassageWords
        activeScript = script
        captureState.setScript(script)

        if let currentPage {
            activeMushafPage = currentPage
            engine.setCurrentMushafPage(currentPage)
        }

        uiState.phase = .idle
        uiState.lifecycleState = .idle
        uiState.passageTitle = title
        uiState.hideText = resolvedHide
        uiState.activeTakeChecksMistakes = uiState.checkMistakesEnabled
        checkMistakesForTake = uiState.checkMistakesEnabled
        uiState.words = []
        uiState.isLocked = false
        uiState.revealedThrough = nil
        uiState.activeMarks = []
        uiState.summary = HifzSessionSummary(totalWords: 0)
        uiState.activeBanner = nil
        uiState.errorMessage = nil
        uiState.showSummarySheet = false
        uiState.isHeld = false
        uiState.statusText = localized(
            "reader:recitation.findingPlace",
            en: "Finding your place…",
            ar: "جارٍ تحديد موضعك…"
        )
        dismissedMarkIds.removeAll()
        liveDismissedMarks.removeAll()
        hapticNotifiedMarkIds.removeAll()
        recordedPeeks.removeAll()
    }

    public func setCurrentMushafPage(_ page: UInt16) {
        activeMushafPage = page
        engine.setCurrentMushafPage(page)
    }

    public func setCheckMistakesEnabled(_ enabled: Bool) {
        uiState.checkMistakesEnabled = enabled
    }

    public func setCheckTashkeelEnabled(_ enabled: Bool) {
        uiState.checkTashkeelEnabled = enabled
    }

    public func setCheckTajweedEnabled(_ enabled: Bool) {
        uiState.checkTajweedEnabled = enabled
    }

    public func setMistakeHapticsEnabled(_ enabled: Bool) {
        uiState.mistakeHapticsEnabled = enabled
    }

    /// True when recitation runs on the official embedded Tilawa v5 (`@tilawa/core@2.5.1`) engine.
    public var usesTilawaV5Engine: Bool {
        guard let ort = inference as? any TilawaOrtRuntime else { return false }
        return tilawaV5Engine != nil && ort.isRawOrtAvailable
    }

    /// True when the active engine's required offline bundle is verified on disk.
    public var isActiveModelBundleReady: Bool {
        usesTilawaV5Engine
            ? modelManager.state.isV5BundleReady(for: modelManager.v5Tier)
            : modelManager.state.isV1BundleReady
    }

    /// Refreshes disk state and returns whether the active engine's offline bundle is ready.
    @discardableResult
    public func refreshActiveModelBundleReady() -> Bool {
        let models = modelManager.refresh()
        return usesTilawaV5Engine
            ? models.isV5BundleReady(for: modelManager.v5Tier)
            : models.isV1BundleReady
    }

    /// Expected download size (MB) for the active engine's offline bundle (79 MB full / 36 MB lite on Tilawa v5).
    public var activeBundleDownloadMB: Int {
        usesTilawaV5Engine ? modelManager.v5Tier.downloadMB : HifzModelArtifact.v1TotalDownloadMB
    }

    public func startRecitation() {
        let myGen = advanceBootGeneration()
        uiState.errorMessage = nil
        guard refreshActiveModelBundleReady() else {
            uiState.phase = .modelsRequired
            uiState.showModelDownloadSheet = true
            uiState.statusText = localized(
                en: "Download offline recitation model to begin",
                ar: "نزّل نموذج التلاوة دون اتصال للبدء"
            )
            return
        }

        guard isFreeRecitationMode || !activePassage.isEmpty else {
            uiState.phase = .error
            uiState.errorMessage = localized(
                en: "No passage selected.",
                ar: "لم يُحدَّد مقطع للتلاوة."
            )
            return
        }

        activeBootTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if !self.audioCapture.hasPermission() {
                let granted = await self.audioCapture.requestPermission()
                guard self.bootGeneration == myGen, !Task.isCancelled else { return }
                guard granted else {
                    self.uiState.phase = .error
                    self.uiState.lifecycleState = .error
                    self.uiState.errorMessage = RecitationL10n.identifyErrorMessage(
                        .permission,
                        engine: self.appEngine,
                        language: self.activeLanguage
                    )
                    return
                }
            }
            guard self.bootGeneration == myGen, !Task.isCancelled else { return }
            await self.bootFollowAlongSession(generation: myGen)
        }
    }

    private func bootFollowAlongSession(generation myGen: UInt64) async {
        guard bootGeneration == myGen, !Task.isCancelled else { return }

        // Supersede any competing Identify/Practice/Follow-Along take cleanly without invalidating `myGen`
        if activeMode == .identify {
            await stopWhichAyahInternal(reason: .superseded)
        } else if activeMode == .practice {
            await stopPracticeInternal(reason: .superseded)
        } else if activeMode == .followAlong {
            await stopFollowAlongInternal(reason: .superseded)
        }
        guard bootGeneration == myGen, !Task.isCancelled else { return }

        uiState.phase = .loadingEngine
        uiState.lifecycleState = .loading
        uiState.errorMessage = nil
        uiState.activeBanner = nil
        uiState.showSummarySheet = false
        uiState.statusText = localized(
            "reader:recitation.gettingReady",
            en: "Getting ready…",
            ar: "جارٍ التجهيز…"
        )

        let checkMistakes = uiState.checkMistakesEnabled
        checkMistakesForTake = checkMistakes
        checkTashkeelForTake = checkMistakes && uiState.checkTashkeelEnabled
        checkTajweedForTake = checkMistakes && uiState.checkTajweedEnabled
        uiState.activeTakeChecksMistakes = checkMistakes

        if usesTilawaV5Engine, let v5 = tilawaV5Engine {
            await bootTilawaV5FollowAlong(v5: v5, generation: myGen)
            return
        }

        let loadResult = await ensureOfflineModelsLoadedIntoEngine(loadJudge: checkMistakes)
        guard bootGeneration == myGen, !Task.isCancelled else { return }
        guard loadResult.ready else {
            uiState.phase = .error
            uiState.lifecycleState = .error
            uiState.errorMessage = localizedModelLoadErrorMessage(detail: loadResult.errorDetail)
            return
        }

        let passage = activePassage
        let freeMode = isFreeRecitationMode
        let freeHint = freeRecitationHint
        let freePageAyat = freeRecitationPageAyat
        let currentPageSnap = activeMushafPage
        let hideText = uiState.hideText
        let judgeLoaded = checkMistakes
            && modelManager.state.isJudgeReady
            && inference.isJudgeLoaded
        let engineRef = engine
        let stateBox = captureState

        let (initialSnapshot, startedLocked, startedOk): ([HifzWordState], Bool, Bool) = await withCheckedContinuation { continuation in
            pipelineQueue.async {
                guard stateBox.currentBootGeneration() == myGen else {
                    continuation.resume(returning: ([], false, false))
                    return
                }
                if let currentPageSnap {
                    engineRef.setCurrentMushafPage(currentPageSnap)
                }
                let snapshot: [HifzWordState]
                let locked: Bool
                let ok: Bool
                if freeMode {
                    snapshot = engineRef.startFreeFollowSessionV1(
                        hint: freeHint,
                        pageAyat: freePageAyat,
                        hideText: hideText,
                        enableSecondLook: judgeLoaded,
                        checkMistakes: checkMistakes
                    )
                    locked = engineRef.isFollowLocked()
                    ok = true
                } else {
                    snapshot = engineRef.startFollowSessionV1(
                        passageWords: passage,
                        hideText: hideText,
                        enableSecondLook: judgeLoaded,
                        checkMistakes: checkMistakes
                    )
                    locked = !snapshot.isEmpty
                    ok = !snapshot.isEmpty
                }
                if ok {
                    let initialAnchor = locked
                        ? snapshot.first.map { (surah: $0.surah, ayah: $0.ayah, wordInAyah: $0.wordInAyah) }
                        : nil
                    stateBox.setLockedAnchor(initialAnchor)
                    stateBox.setActiveEngineSessionGen(myGen)
                    if stateBox.currentBootGeneration() != myGen {
                        if stateBox.clearActiveEngineSessionIfMatching(myGen) {
                            _ = engineRef.finishSessionLe()
                            _ = engineRef.failOpenAllPendingJudgesLe()
                        }
                        continuation.resume(returning: ([], false, false))
                        return
                    }
                }
                continuation.resume(returning: (snapshot, locked, ok))
            }
        }

        guard bootGeneration == myGen, !Task.isCancelled else {
            if startedOk {
                await cleanupCancelledFollowAlongEngineSession(generation: myGen)
            }
            return
        }

        guard startedOk else {
            Self.logger.error("Follow-along session start returned empty word snapshot.")
            uiState.phase = .error
            uiState.lifecycleState = .error
            uiState.errorMessage = RecitationL10n.identifyErrorMessage(
                .other,
                engine: appEngine,
                language: activeLanguage
            )
            return
        }

        let initialRevealed = engine.revealedThrough()
        uiState.isLocked = startedLocked
        if startedLocked {
            let sanitizedInitial = suppressPreLockCurrentIfNeeded(initialSnapshot, revealedThrough: initialRevealed)
            uiState.words = mergeWordStates(current: uiState.words, updates: sanitizedInitial)
        } else {
            uiState.words = []
        }
        uiState.revealedThrough = initialRevealed
        uiState.activeMarks = checkMistakes ? engine.activeMarks() : []
        uiState.isJudgeEnabled = judgeLoaded
        recordedPeeks.removeAll()
        dismissedMarkIds.removeAll()
        liveDismissedMarks.removeAll()
        hapticNotifiedMarkIds.removeAll()

        // Lock Hierarchy Invariant (`FFI_SPEC.md` §1.4 Rule 7):
        // Call `setMicActive(true)` strictly outside any `FfiHifzEngine` call.
        if let coord = audioSessionCoordinator, let appEngine {
            _ = try? coord.setMicActive(true, engine: appEngine)
        }

        do {
            activeMode = .followAlong
            sessionStartedAtMs = Self.currentUnixMs()
            captureState.resetSessionClock()
            sessionMonotonicStartNs = DispatchTime.now().uptimeNanoseconds
            captureState.setMode(.followAlong, isHeld: false)
            secondLookQueue.activate()

            try audioCapture.startCapture(
                onChunkLe: { [weak self] pcmLe in
                    self?.handleIncomingPcmLe(pcmLe)
                },
                onEvent: { [weak self] event in
                    Task { @MainActor [weak self] in
                        self?.handleAudioCaptureEvent(event)
                    }
                }
            )
            uiState.phase = .listening
            uiState.lifecycleState = .listening
            uiState.statusText = startedLocked
                ? localized(
                    "sheets:whichAyah.listening",
                    en: "Listening…",
                    ar: "جارٍ الاستماع…"
                )
                : localized(
                    "reader:recitation.findingPlace",
                    en: "Finding your place…",
                    ar: "جارٍ تحديد موضعك…"
                )
            startWatchdogTimer()
        } catch {
            activeMode = .none
            captureState.setMode(.none, isHeld: false)
            _ = secondLookQueue.deactivate()
            await cleanupCancelledFollowAlongEngineSession(generation: myGen)
            if let coord = audioSessionCoordinator, let appEngine {
                _ = try? coord.setMicActive(false, engine: appEngine)
            }
            guard bootGeneration == myGen else { return }
            uiState.phase = .error
            uiState.lifecycleState = .error
            uiState.errorMessage = localizedAudioCaptureErrorMessage(error)
        }
    }

    public func stopRecitation(reason: HifzStopReason = .user) {
        _ = advanceBootGeneration()
        resetFollowAlongBootStateToIdle()
        Task { @MainActor [weak self] in
            await self?.stopFollowAlongInternal(reason: reason)
        }
    }

    public func stopFollowAlongAsync(reason: HifzStopReason = .user) async {
        _ = advanceBootGeneration()
        resetFollowAlongBootStateToIdle()
        await stopFollowAlongInternal(reason: reason)
    }

    private func stopFollowAlongInternal(reason: HifzStopReason) async {
        let wasActive = activeMode == .followAlong || uiState.phase == .listening || uiState.phase == .paused
        guard wasActive, !isStoppingFollowAlong else {
            resetFollowAlongBootStateToIdle()
            return
        }

        beginStopFollowAlongSync()
        await finishFollowAlongStopAsync(reason: reason)
    }

    private func beginStopFollowAlongSync() {
        stopWatchdogTimer()
        activeMode = .none
        isStoppingFollowAlong = true
        captureState.setMode(.none, isHeld: false)
        audioCapture.stopCapture()
    }

    private func finishFollowAlongStopAsync(reason: HifzStopReason) async {
        if v5ActiveFlag.take() {
            await finishTilawaV5FollowAlongStopAsync(reason: reason)
            return
        }
        defer { isStoppingFollowAlong = false }

        let engineRef = engine
        let inferenceRef = inference
        let stateBox = captureState
        let vocab = UInt32(max(1, config.tilawaVocabSize))
        let stopNowMs = captureState.elapsedSessionMs()
        let shouldSettleJudges = checkMistakesForTake && reason.triggersSummary && uiState.isJudgeEnabled

        // 1. Drain final ~320–450 ms of speech (`drain_tail_windows`) and call `finishSessionLe()`
        //    serially after queued PCM chunks so final-word suspects are emitted BEFORE failing open!
        let (tailDiff, finalDiff): (HifzStepDiffLe?, HifzStepDiffLe) =
            await withCheckedContinuation { continuation in
                pipelineQueue.async {
                    var tDiff: HifzStepDiffLe? = nil
                    let tail = engineRef.drainTailWindows()
                    if tail.windowCount > 0,
                       inferenceRef.isTilawaLoaded,
                       let out = inferenceRef.inferTilawaLe(
                        fbankWindowsLe: tail.fbankWindowsF32Le,
                        windowCount: tail.windowCount
                       ) {
                        tDiff = engineRef.feedCtcLogitsLe(
                            out.logitsLe,
                            frames: UInt32(out.frames),
                            vocab: vocab,
                            nowMs: stopNowMs
                        )
                    }
                    let finished = engineRef.finishSessionLe()
                    stateBox.setLockedAnchor(nil)
                    stateBox.clearActiveEngineSession()
                    continuation.resume(returning: (tDiff, finished))
                }
            }

        if let tailDiff {
            applyDiff(tailDiff, emitHaptics: false)
        }
        applyDiff(finalDiff, emitHaptics: false)

        // 2. For `SUMMARY_REASONS` (`user`, `mic_silent`, `interruption`), run remaining and
        //    newly-emitted final-word 2-pass `secondLook` checks up to `V1_SETTLE_CHECKS_MS` (3000 ms),
        //    matching `origin/develop` `RecitationTrackingService.ts:1014-1019`.
        if shouldSettleJudges {
            let stopJudgeRequests = (tailDiff?.judgeRequests ?? []) + finalDiff.judgeRequests
            for req in stopJudgeRequests {
                enqueueSecondLookRequest(req)
            }
            let settleDeadlineNs = DispatchTime.now().uptimeNanoseconds + (Self.v1SettleChecksMs * 1_000_000)
            while DispatchTime.now().uptimeNanoseconds < settleDeadlineNs {
                if secondLookQueue.isIdle && engineRef.judgeStats().pendingCount == 0 {
                    break
                }
                try? await Task.sleep(nanoseconds: 25_000_000)
            }
        }

        // 3. Deactivate queue, drain any in-flight `judgeQueue` execution, then ALWAYS call
        //    `failOpenAllPendingJudgesLe()` AFTER `finishSessionLe()` and settle so zero held
        //    final-word mistakes are ever silently dropped!
        _ = secondLookQueue.deactivate()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            judgeQueue.async {
                continuation.resume()
            }
        }

        let (pendingDiff, finalMarks, finalDismissed, finalStats): (HifzStepDiffLe, [HifzWordMark], [HifzMistakeEntry], HifzJudgeStats) =
            await withCheckedContinuation { continuation in
                pipelineQueue.async {
                    let pending = engineRef.failOpenAllPendingJudgesLe()
                    let marks = engineRef.activeMarks()
                    let dismissed = engineRef.dismissedMistakes()
                    let stats = engineRef.judgeStats()
                    continuation.resume(returning: (pending, marks, dismissed, stats))
                }
            }

        // Release mic exclusion AFTER `FfiHifzEngine` calls complete (Lock Hierarchy Rule 7).
        if let coord = audioSessionCoordinator, let appEngine {
            if reason != .superseded || coord.currentMode == .micCapture {
                _ = try? coord.setMicActive(false, engine: appEngine)
            }
        }

        applyDiff(pendingDiff, emitHaptics: false)
        let authoritativeSummary = pendingDiff.summary.totalWords > 0 ? pendingDiff.summary : finalDiff.summary
        uiState.summary = authoritativeSummary
        uiState.activeMarks = checkMistakesForTake ? filterDismissedMarks(finalMarks) : []
        uiState.judgeStats = finalStats
        uiState.isSpeechActive = false
        uiState.micLevel = 0
        uiState.isHeld = false
        uiState.waveformBars = Array(repeating: 0, count: HifzUiState.waveformBarCount)
        audioMeter.reset()
        uiState.phase = .completed
        uiState.lifecycleState = .idle
        uiState.statusText = localized(
            en: "Session complete",
            ar: "اكتملت الجلسة"
        )

        let takeId = persistFollowAlongTakeIfNeeded(
            finalSummary: authoritativeSummary,
            marks: uiState.activeMarks,
            dismissedEntries: checkMistakesForTake ? finalDismissed : [],
            reason: reason
        )
        uiState.lastTakeId = takeId

        let summaryPayload = buildSummaryPayload(
            takeId: takeId ?? UUID().uuidString,
            summary: authoritativeSummary,
            marks: uiState.activeMarks,
            reason: reason
        )
        uiState.summaryPayload = summaryPayload

        let hasContent = !summaryPayload.ayat.isEmpty || !summaryPayload.marks.isEmpty || !summaryPayload.flags.isEmpty
        if checkMistakesForTake && reason.triggersSummary && hasContent {
            uiState.showSummarySheet = true
        }
    }

    // MARK: - Single `recitationHideText` Toggle, Peeks, Hold/Release & Mark Dismissal

    public func setHideText(_ hidden: Bool) {
        uiState.hideText = hidden
        if v5ActiveFlag.isActive {
            for (vk, words) in v5WordsByAyah {
                v5WordsByAyah[vk] = words.map { w in
                    let vis: HifzWordVisibility = (w.status == .revealed || w.peeked || !hidden) ? .visible : .hidden
                    return HifzWordState(
                        index: w.index,
                        surah: w.surah,
                        ayah: w.ayah,
                        wordInAyah: w.wordInAyah,
                        arabicText: w.arabicText,
                        status: w.status,
                        visibility: vis,
                        peeked: w.peeked
                    )
                }
            }
            uiState.words = v5RecitedAyahOrder.flatMap { v5WordsByAyah[$0] ?? [] }
            return
        }
        let updates = engine.setHideText(hidden)
        let revealed = engine.revealedThrough()
        if !updates.isEmpty {
            let sanitized = suppressPreLockCurrentIfNeeded(updates, revealedThrough: revealed)
            uiState.words = mergeWordStates(current: uiState.words, updates: sanitized)
        }
        uiState.revealedThrough = revealed
    }

    /// Suppresses premature `.current` highlights on word 0 before the speech recognizer locks
    /// onto actual recitation (`useRecitationLineHighlights.ts:45`: `s.wordIndex !== null`).
    private func suppressPreLockCurrentIfNeeded(
        _ updates: [HifzWordState],
        revealedThrough: HifzRevealedThrough?
    ) -> [HifzWordState] {
        guard revealedThrough == nil && uiState.summary.attempted == 0 else { return updates }
        return updates.map { word in
            guard word.status == .current else { return word }
            return HifzWordState(
                index: word.index,
                surah: word.surah,
                ayah: word.ayah,
                wordInAyah: word.wordInAyah,
                arabicText: word.arabicText,
                status: .pending,
                visibility: word.visibility,
                peeked: word.peeked
            )
        }
    }

    public func peekNextWord() {
        if v5ActiveFlag.isActive {
            let cur = uiState.revealedThrough
                ?? freeRecitationHint.map { HifzRevealedThrough(surah: $0.surah, ayah: $0.ayah, position: 0) }
                ?? activePassage.first.map { HifzRevealedThrough(surah: $0.surah, ayah: $0.ayah, position: 0) }
            guard let base = cur else { return }
            let vk = VerseKey(surah: base.surah, ayah: base.ayah)
            let total = max(1, Int(tilawaV5Engine?.wordCount(surah: base.surah, ayah: base.ayah) ?? 0))
            let nextPos = min(UInt16(total), base.position + 1)
            uiState.revealedThrough = HifzRevealedThrough(surah: base.surah, ayah: base.ayah, position: nextPos)
            if var words = v5WordsByAyah[vk], Int(nextPos) >= 1, Int(nextPos) <= words.count {
                let idx = Int(nextPos) - 1
                words[idx].visibility = .visible
                words[idx].peeked = true
                v5WordsByAyah[vk] = words
                uiState.words = v5RecitedAyahOrder.flatMap { v5WordsByAyah[$0] ?? [] }
            }
            recordedPeeks.append(
                RecitationTakePeekModel(
                    surah: base.surah,
                    ayah: base.ayah,
                    kind: "word",
                    atMs: Self.currentUnixMs()
                )
            )
            return
        }
        let wasLocked = uiState.isLocked
        let previousRevealed = uiState.revealedThrough
        let updates = engine.peekNextWord()
        let nowLocked = engine.isFollowLocked()
        if !wasLocked && nowLocked {
            let fullSnap = engine.followSnapshot()
            let rawWords = fullSnap.isEmpty ? updates : fullSnap
            uiState.isLocked = true
            uiState.words = rawWords
            scheduleArabicTextHydration(for: rawWords)
        } else if !updates.isEmpty {
            uiState.words = mergeWordStates(current: uiState.words, updates: updates)
        }
        let nextRevealed = engine.revealedThrough()
        uiState.revealedThrough = nextRevealed
        if let next = nextRevealed, next != previousRevealed {
            recordedPeeks.append(
                RecitationTakePeekModel(
                    surah: next.surah,
                    ayah: next.ayah,
                    kind: "word",
                    atMs: Self.currentUnixMs()
                )
            )
        } else if let last = updates.last {
            recordedPeeks.append(
                RecitationTakePeekModel(
                    surah: last.surah,
                    ayah: last.ayah,
                    kind: "word",
                    atMs: Self.currentUnixMs()
                )
            )
        }
    }

    public func peekNextAyah() {
        if v5ActiveFlag.isActive {
            let cur = uiState.revealedThrough
                ?? freeRecitationHint.map { HifzRevealedThrough(surah: $0.surah, ayah: $0.ayah, position: 0) }
                ?? activePassage.first.map { HifzRevealedThrough(surah: $0.surah, ayah: $0.ayah, position: 0) }
            guard let base = cur else { return }
            let vk = VerseKey(surah: base.surah, ayah: base.ayah)
            let total = max(1, Int(tilawaV5Engine?.wordCount(surah: base.surah, ayah: base.ayah) ?? 0))
            uiState.revealedThrough = HifzRevealedThrough(surah: base.surah, ayah: base.ayah, position: UInt16(total))
            if var words = v5WordsByAyah[vk] {
                for i in 0..<words.count {
                    words[i].visibility = .visible
                    words[i].peeked = true
                }
                v5WordsByAyah[vk] = words
                uiState.words = v5RecitedAyahOrder.flatMap { v5WordsByAyah[$0] ?? [] }
            }
            recordedPeeks.append(
                RecitationTakePeekModel(
                    surah: base.surah,
                    ayah: base.ayah,
                    kind: "ayah",
                    atMs: Self.currentUnixMs()
                )
            )
            return
        }
        let wasLocked = uiState.isLocked
        let previousRevealed = uiState.revealedThrough
        let updates = engine.peekNextAyah()
        let nowLocked = engine.isFollowLocked()
        if !wasLocked && nowLocked {
            let fullSnap = engine.followSnapshot()
            let rawWords = fullSnap.isEmpty ? updates : fullSnap
            uiState.isLocked = true
            uiState.words = rawWords
            scheduleArabicTextHydration(for: rawWords)
        } else if !updates.isEmpty {
            uiState.words = mergeWordStates(current: uiState.words, updates: updates)
        }
        let nextRevealed = engine.revealedThrough()
        uiState.revealedThrough = nextRevealed
        if let next = nextRevealed, next != previousRevealed {
            recordedPeeks.append(
                RecitationTakePeekModel(
                    surah: next.surah,
                    ayah: next.ayah,
                    kind: "ayah",
                    atMs: Self.currentUnixMs()
                )
            )
        } else if let last = updates.last {
            recordedPeeks.append(
                RecitationTakePeekModel(
                    surah: last.surah,
                    ayah: last.ayah,
                    kind: "ayah",
                    atMs: Self.currentUnixMs()
                )
            )
        }
    }

    /// Holds mic open without audio-session churn while `RecitationMistakeSheet` is presented
    /// (`holdRecitationTracking()` in `RecitationTrackingService.ts`).
    @discardableResult
    public func holdRecitationTracking() -> Bool {
        guard activeMode == .followAlong, uiState.phase == .listening else { return false }
        let held = v5ActiveFlag.isActive ? true : engine.holdSession()
        if held {
            captureState.setHeld(true)
            uiState.isHeld = true
            uiState.phase = .paused
            uiState.lifecycleState = .held
            uiState.statusText = localized(
                en: "Paused",
                ar: "متوقف مؤقتًا"
            )
        }
        return held
    }

    /// Releases a held follow-along session after `RecitationMistakeSheet` closes.
    public func releaseRecitationTracking() {
        guard uiState.isHeld else { return }
        if !v5ActiveFlag.isActive {
            let nowMs = elapsedSessionMs()
            _ = engine.releaseSession(nowMs: nowMs)
        }
        captureState.setHeld(false)
        uiState.isHeld = false
        if activeMode == .followAlong {
            uiState.phase = .listening
            uiState.lifecycleState = .listening
            uiState.statusText = localized(
                "sheets:whichAyah.listening",
                en: "Listening…",
                ar: "جارٍ الاستماع…"
            )
        }
    }

    /// Dismisses a word mark ("I read it correctly"):
    /// 1. Removes immediately from live UI marks & word state.
    /// 2. Dismisses inside Rust `FfiHifzEngine` during an active take.
    /// 3. Persists dismissal in Rust `RecitationLog` v4 (`PRIMARY KEY (take_id, surah, ayah, word, added)`)
    ///    with exact `added: (mark.kind == .added)`!
    public func dismissRecitationMark(_ mark: RecitationMistakeSelection) {
        dismissedMarkIds.insert(mark.id)
        let alreadyRecorded = liveDismissedMarks.contains {
            $0.surah == mark.surah
                && $0.ayah == mark.ayah
                && $0.wordPosition == mark.wordPosition
                && $0.isAddedMark == mark.isAddedMark
        }
        if !alreadyRecorded {
            liveDismissedMarks.append(mark)
        }
        uiState.activeMarks.removeAll {
            $0.surah == mark.surah
                && $0.ayah == mark.ayah
                && $0.wordPosition1Based == mark.wordPosition
                && $0.kind == mark.kind
        }

        if v5ActiveFlag.isActive {
            uiState.activeMarks = filterDismissedMarks(v5MarkBook.shownMarks())
        } else if let wordIdx = mark.wordIndex ?? uiState.words.first(where: {
            $0.surah == mark.surah && $0.ayah == mark.ayah && $0.wordPosition1Based == mark.wordPosition
        })?.index {
            let diff = engine.dismissMistake(wordIndex: UInt32(wordIdx), added: mark.isAddedMark)
            applyDiff(diff, emitHaptics: false)
            uiState.activeMarks = filterDismissedMarks(engine.activeMarks())
        }

        if let payload = uiState.summaryPayload {
            let remainingMarks = payload.marks.filter {
                !($0.surah == mark.surah
                    && $0.ayah == mark.ayah
                    && $0.wordPosition1Based == mark.wordPosition
                    && $0.kind == mark.kind)
            }
            uiState.summaryPayload = RecitationSummaryPayload(
                id: payload.id,
                ayat: payload.ayat,
                marks: remainingMarks,
                flags: payload.flags,
                totalWords: payload.totalWords,
                correctWords: payload.correctWords,
                peeks: payload.peeks,
                accuracyPercent: payload.accuracyPercent,
                stopReason: payload.stopReason
            )
        }

        if let takeId = mark.takeId ?? uiState.lastTakeId,
           let log = recitationLog {
            _ = try? log.dismissRecitationWord(
                takeId: takeId,
                surah: mark.surah,
                ayah: mark.ayah,
                word: mark.wordPosition,
                added: mark.isAddedMark
            )
            refreshRecitationHistory()
        }
    }

    /// Dismisses a word mark directly from `RecitationSummarySheet` using exact `added: Bool` PK.
    public func dismissSummaryMark(_ item: RecitationSummaryMarkItem) {
        dismissRecitationMark(
            RecitationMistakeSelection(
                surah: item.surah,
                ayah: item.ayah,
                wordPosition: item.wordPosition1Based,
                arabicText: "",
                kind: item.kind,
                status: item.status,
                takeId: item.takeId ?? uiState.lastTakeId
            )
        )
    }

    /// Dismisses a structural/word flag ("I read it correctly") in Rust `RecitationLog` v4.
    public func dismissShownFlag(_ flag: RecitationShownFlagModel) {
        try? recitationLog?.dismissRecitationFlag(flag)
        if let payload = uiState.summaryPayload {
            uiState.summaryPayload = RecitationSummaryPayload(
                id: payload.id,
                ayat: payload.ayat,
                marks: payload.marks,
                flags: payload.flags.filter { $0.key != flag.key },
                totalWords: payload.totalWords,
                correctWords: payload.correctWords,
                peeks: payload.peeks,
                accuracyPercent: payload.accuracyPercent,
                stopReason: payload.stopReason
            )
        }
        refreshRecitationHistory()
    }

    public func feedRecognizedText(_ arabicText: String) {
        let diff = engine.feedRecognizedText(arabicText)
        applyDiff(diff, emitHaptics: true)
        uiState.activeMarks = checkMistakesForTake ? filterDismissedMarks(engine.activeMarks()) : []
        uiState.revealedThrough = engine.revealedThrough()
    }

    public func toggleTemporaryPractice() {
        uiState.temporaryPractice.toggle()
    }

    public func dismissBanner() {
        uiState.activeBanner = nil
    }

    public func dismissSummarySheet() {
        uiState.showSummarySheet = false
    }

    public func openSummaryAndHistorySheet() {
        refreshRecitationHistory()
        uiState.showSummarySheet = true
    }

    public func openModelDownloadSheet() {
        _ = modelManager.refresh()
        uiState.showModelDownloadSheet = true
    }

    public func dismissModelDownloadSheet() {
        uiState.showModelDownloadSheet = false
        if uiState.phase == .modelsRequired {
            uiState.phase = .idle
            uiState.statusText = isActiveModelBundleReady
                ? localized(en: "Tap microphone to recite", ar: "اضغط على الميكروفون للتلاوة")
                : localized(en: "Offline model required", ar: "النموذج دون اتصال مطلوب")
        }
    }

    public func startModelDownload(
        includeJudge: Bool = true,
        autoStartAfter: Bool = false,
        onSuccess: (@MainActor () -> Void)? = nil
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.uiState.phase = .downloading
            let result: Result<Void, Error>
            if self.usesTilawaV5Engine {
                result = await self.modelManager.ensureV5Models()
            } else {
                result = await self.modelManager.ensureModels(includeJudge: includeJudge)
            }
            switch result {
            case .success:
                self.uiState.showModelDownloadSheet = false
                self.uiState.phase = .idle
                self.uiState.statusText = self.localized(
                    en: "Models verified. Tap microphone to recite",
                    ar: "تم التحقق من النماذج. اضغط على الميكروفون للتلاوة"
                )
                if let onSuccess {
                    onSuccess()
                } else if autoStartAfter && (self.isFreeRecitationMode || !self.activePassage.isEmpty) {
                    self.startRecitation()
                }
            case let .failure(error):
                self.uiState.phase = .error
                self.uiState.errorMessage = self.localizedModelDownloadErrorMessage(error)
            }
        }
    }

    public func cancelModelDownload() {
        modelManager.cancelDownload()
        if uiState.phase == .downloading {
            uiState.phase = .idle
        }
    }

    public func cancelSession(reason: HifzStopReason = .user) {
        stopAll(reason: reason)
    }

    public func stopAll(reason: HifzStopReason = .user) {
        _ = advanceBootGeneration()
        resetAllPendingBootStatesIfNeeded()
        switch activeMode {
        case .followAlong:
            Task { @MainActor [weak self] in
                await self?.stopFollowAlongInternal(reason: reason)
            }
        case .identify:
            Task { @MainActor [weak self] in
                await self?.stopWhichAyahInternal(reason: reason)
            }
        case .practice:
            Task { @MainActor [weak self] in
                await self?.stopPracticeInternal(reason: reason)
            }
        case .none:
            break
        }
    }

    public func stopAllAsync(reason: HifzStopReason = .user) async {
        _ = advanceBootGeneration()
        resetAllPendingBootStatesIfNeeded()
        switch activeMode {
        case .followAlong:
            await stopFollowAlongInternal(reason: reason)
        case .identify:
            await stopWhichAyahInternal(reason: reason)
        case .practice:
            await stopPracticeInternal(reason: reason)
        case .none:
            audioCapture.stopCapture()
            captureState.setMode(.none, isHeld: false)
            _ = secondLookQueue.deactivate()
        }
        await drainWorkerQueuesAsync()
    }

    private func drainWorkerQueuesAsync() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            pipelineQueue.async {
                continuation.resume()
            }
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            judgeQueue.async {
                continuation.resume()
            }
        }
    }

    public func deleteDownloadedModelsAsync() async {
        await stopAllAsync(reason: .modelRemoved)
        captureState.resetReferencesLoaded()
        if let v5 = tilawaV5Engine {
            await v5.dispose()
        }
        inference.close()
        modelManager.deleteDownloadedModels()
    }

    public func deleteDownloadedModels() {
        _ = advanceBootGeneration()
        resetAllPendingBootStatesIfNeeded()
        switch activeMode {
        case .followAlong:
            let shouldFinish = !isStoppingFollowAlong
            if shouldFinish { beginStopFollowAlongSync() }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if shouldFinish {
                    await self.finishFollowAlongStopAsync(reason: .modelRemoved)
                }
                await self.drainWorkerQueuesAsync()
                self.captureState.resetReferencesLoaded()
                self.inference.close()
                self.modelManager.deleteDownloadedModels()
            }
        case .identify:
            let shouldFinish = !isStoppingIdentify
            if shouldFinish { beginStopIdentifySync() }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if shouldFinish {
                    await self.finishWhichAyahStopAsync(reason: .modelRemoved)
                }
                await self.drainWorkerQueuesAsync()
                self.captureState.resetReferencesLoaded()
                self.inference.close()
                self.modelManager.deleteDownloadedModels()
            }
        case .practice:
            let shouldFinish = !isStoppingPractice
            if shouldFinish { beginStopPracticeSync() }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if shouldFinish {
                    await self.finishPracticeStopAsync(reason: .modelRemoved)
                }
                await self.drainWorkerQueuesAsync()
                self.captureState.resetReferencesLoaded()
                self.inference.close()
                self.modelManager.deleteDownloadedModels()
            }
        case .none:
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.deleteDownloadedModelsAsync()
            }
        }
    }

    // MARK: - Whole-Quran "Which Ayah?" Identify (`AyahIdentifyService.ts`)

    public func startWhichAyah(hint: VerseKey? = nil) {
        let myGen = advanceBootGeneration()
        activeBootTask = Task { @MainActor [weak self] in
            await self?.bootWhichAyahSession(hint: hint, generation: myGen)
        }
    }

    private func bootWhichAyahSession(hint: VerseKey?, generation myGen: UInt64) async {
        guard bootGeneration == myGen, !Task.isCancelled else { return }

        if activeMode == .followAlong {
            await stopFollowAlongInternal(reason: .superseded)
        } else if activeMode == .practice {
            await stopPracticeInternal(reason: .superseded)
        } else if activeMode == .identify {
            await stopWhichAyahInternal(reason: .superseded)
        }
        guard bootGeneration == myGen, !Task.isCancelled else { return }

        identifyTimeoutTask?.cancel()
        identifyState = IdentifyUiState()
        identifyState.status = .loading

        if usesTilawaV5Engine, let v5 = tilawaV5Engine {
            await bootTilawaV5WhichAyah(v5: v5, generation: myGen)
            return
        }

        if modelManager.needsDownload(includeSecondLook: true) {
            identifyState.status = .downloading
            let dl = await modelManager.ensureModels(includeJudge: true)
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            if case let .failure(error) = dl {
                Self.logger.error("Which-Ayah model download failed: \(error.localizedDescription, privacy: .public)")
                identifyState.status = .error
                identifyState.errorCode = .download
                return
            }
        }

        if !audioCapture.hasPermission() {
            let granted = await audioCapture.requestPermission()
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            guard granted else {
                identifyState.status = .error
                identifyState.errorCode = .permission
                return
            }
        }

        identifyState.status = .loading
        let loadResult = await ensureOfflineModelsLoadedIntoEngine(loadJudge: false)
        guard bootGeneration == myGen, !Task.isCancelled else { return }
        guard loadResult.ready else {
            if let detail = loadResult.errorDetail, !detail.isEmpty {
                Self.logger.error("Which-Ayah offline model load failed: \(detail, privacy: .public)")
            }
            identifyState.status = .error
            identifyState.errorCode = .other
            return
        }

        let engineRef = engine
        let stateBox = captureState
        let started: Bool = await withCheckedContinuation { continuation in
            pipelineQueue.async {
                guard stateBox.currentBootGeneration() == myGen else {
                    continuation.resume(returning: false)
                    return
                }
                let ok = engineRef.startIdentifySession(
                    hintSurah: hint?.surah,
                    hintAyah: hint?.ayah,
                    timeoutMs: IosRecitationController.identifyTimeoutMs,
                    engineVersion: .v1
                )
                if ok {
                    stateBox.setActiveEngineSessionGen(myGen)
                    if stateBox.currentBootGeneration() != myGen {
                        if stateBox.clearActiveEngineSessionIfMatching(myGen) {
                            _ = engineRef.finishIdentifySession()
                        }
                        continuation.resume(returning: false)
                        return
                    }
                }
                continuation.resume(returning: ok)
            }
        }

        guard bootGeneration == myGen, !Task.isCancelled else {
            if started {
                await cleanupCancelledIdentifyEngineSession(generation: myGen)
            }
            return
        }

        guard started else {
            Self.logger.error("Which-Ayah startIdentifySession returned false.")
            identifyState.status = .error
            identifyState.errorCode = .other
            return
        }

        if let coord = audioSessionCoordinator, let appEngine {
            _ = try? coord.setMicActive(true, engine: appEngine)
        }

        do {
            activeMode = .identify
            sessionStartedAtMs = Self.currentUnixMs()
            captureState.resetSessionClock()
            sessionMonotonicStartNs = DispatchTime.now().uptimeNanoseconds
            captureState.setMode(.identify, isHeld: false)
            try audioCapture.startCapture(
                onChunkLe: { [weak self] pcmLe in
                    self?.handleIncomingPcmLe(pcmLe)
                },
                onEvent: { [weak self] event in
                    Task { @MainActor [weak self] in
                        self?.handleAudioCaptureEvent(event)
                    }
                }
            )
            identifyState.status = .listening
            identifyState.micOn = true
            startIdentifyTimeoutTimer()
        } catch {
            Self.logger.error("Which-Ayah audio capture failed: \(error.localizedDescription, privacy: .public)")
            activeMode = .none
            captureState.setMode(.none, isHeld: false)
            await cleanupCancelledIdentifyEngineSession(generation: myGen)
            if let coord = audioSessionCoordinator, let appEngine {
                _ = try? coord.setMicActive(false, engine: appEngine)
            }
            guard bootGeneration == myGen else { return }
            identifyState.status = .error
            if let capErr = error as? HifzAudioCaptureError, case .permissionDenied = capErr {
                identifyState.errorCode = .permission
            } else {
                identifyState.errorCode = .mic
            }
        }
    }

    public func stopWhichAyah(reason: HifzStopReason = .user) {
        _ = advanceBootGeneration()
        identifyTimeoutTask?.cancel()
        identifyTimeoutTask = nil
        resetIdentifyBootStateIfNeeded()
        Task { @MainActor [weak self] in
            await self?.stopWhichAyahInternal(reason: reason)
        }
    }

    public func stopWhichAyahAsync(reason: HifzStopReason = .user) async {
        _ = advanceBootGeneration()
        identifyTimeoutTask?.cancel()
        identifyTimeoutTask = nil
        resetIdentifyBootStateIfNeeded()
        await stopWhichAyahInternal(reason: reason)
    }

    private func stopWhichAyahInternal(reason: HifzStopReason) async {
        identifyTimeoutTask?.cancel()
        identifyTimeoutTask = nil
        guard activeMode == .identify, !isStoppingIdentify else {
            resetIdentifyBootStateIfNeeded()
            return
        }

        beginStopIdentifySync()
        await finishWhichAyahStopAsync(reason: reason)
    }

    private func beginStopIdentifySync() {
        identifyTimeoutTask?.cancel()
        identifyTimeoutTask = nil
        activeMode = .none
        isStoppingIdentify = true
        captureState.setMode(.none, isHeld: false)
        audioCapture.stopCapture()
        identifyState.micOn = false
    }

    private func finishWhichAyahStopAsync(reason: HifzStopReason) async {
        if v5ActiveFlag.take() {
            await finishTilawaV5WhichAyahStopAsync(reason: reason)
            return
        }
        defer { isStoppingIdentify = false }

        let engineRef = engine
        let inferenceRef = inference
        let stateBox = captureState
        let vocab = UInt32(max(1, config.tilawaVocabSize))

        let summary: IdentifySummaryModel = await withCheckedContinuation { continuation in
            pipelineQueue.async {
                let tail = engineRef.identifyDrainTailWindows()
                if tail.windowCount > 0,
                   inferenceRef.isTilawaLoaded,
                   let out = inferenceRef.inferTilawaLe(
                    fbankWindowsLe: tail.fbankWindowsF32Le,
                    windowCount: tail.windowCount
                   ) {
                    _ = engineRef.identifyFeedCtcLogitsLe(
                        out.logitsLe,
                        frames: UInt32(out.frames),
                        vocab: vocab
                    )
                }
                let finalSummary = engineRef.finishIdentifySession()
                stateBox.clearActiveEngineSession()
                continuation.resume(returning: finalSummary)
            }
        }

        if let coord = audioSessionCoordinator, let appEngine {
            if reason != .superseded || coord.currentMode == .micCapture {
                _ = try? coord.setMicActive(false, engine: appEngine)
            }
        }

        if let found = summary.matched ?? summary.current {
            identifyState.match = identifyState.match ?? found
            identifyState.current = summary.current ?? found
            identifyState.twins = summary.twins
            identifyState.status = .found
        } else if reason == .notFound {
            identifyState.status = .notFound
        } else if reason == .micSilent {
            identifyState.status = .error
            identifyState.errorCode = .mic
        } else if reason == .interruption {
            identifyState.status = .error
            identifyState.errorCode = .interrupted
        } else {
            identifyState.status = .stopped
        }

        if !summary.recitedAyat.isEmpty, let log = recitationLog {
            let record = RecitationTakeRecordModel(
                id: "identify-\(UUID().uuidString)",
                purpose: .identify,
                startedAtMs: sessionStartedAtMs,
                endedAtMs: Self.currentUnixMs(),
                hidden: false,
                stopReason: reason.rawValue,
                ayat: summary.recitedAyat
            )
            _ = try? log.logRecitationTakeV4(record)
        }
    }

    // MARK: - Targeted Ayah Practice (`PracticeService.ts`)

    public func startPractice(target: PracticeTargetModel) {
        let myGen = advanceBootGeneration()
        activeBootTask = Task { @MainActor [weak self] in
            await self?.bootPracticeSession(target: target, isRetry: false, generation: myGen)
        }
    }

    public func retryPractice() {
        guard let target = practiceState.target else { return }
        let myGen = advanceBootGeneration()
        activeBootTask = Task { @MainActor [weak self] in
            await self?.bootPracticeSession(target: target, isRetry: true, generation: myGen)
        }
    }

    private func bootPracticeSession(
        target: PracticeTargetModel,
        isRetry: Bool,
        generation myGen: UInt64
    ) async {
        guard bootGeneration == myGen, !Task.isCancelled else { return }

        if activeMode == .followAlong {
            await stopFollowAlongInternal(reason: .superseded)
        } else if activeMode == .identify {
            await stopWhichAyahInternal(reason: .superseded)
        } else if activeMode == .practice && !isRetry {
            await stopPracticeInternal(reason: .superseded)
        }
        guard bootGeneration == myGen, !Task.isCancelled else { return }

        practiceGraceTask?.cancel()
        practiceMaxTask?.cancel()
        practiceState.target = target
        practiceState.verdict = nil
        practiceState.errorCode = nil
        practiceState.status = .loading

        if usesTilawaV5Engine, let v5 = tilawaV5Engine {
            await bootTilawaV5Practice(v5: v5, target: target, isRetry: isRetry, generation: myGen)
            return
        }

        if modelManager.needsDownload(includeSecondLook: true) {
            practiceState.status = .downloading
            let dl = await modelManager.ensureModels(includeJudge: true)
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            if case let .failure(error) = dl {
                Self.logger.error("Practice model download failed: \(error.localizedDescription, privacy: .public)")
                practiceState.status = .error
                practiceState.errorCode = .download
                return
            }
        }

        if !audioCapture.hasPermission() {
            let granted = await audioCapture.requestPermission()
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            guard granted else {
                practiceState.status = .error
                practiceState.errorCode = .permission
                return
            }
        }

        practiceState.status = .loading
        let loadResult = await ensureOfflineModelsLoadedIntoEngine(loadJudge: false)
        guard bootGeneration == myGen, !Task.isCancelled else { return }
        guard loadResult.ready else {
            if let detail = loadResult.errorDetail, !detail.isEmpty {
                Self.logger.error("Practice offline model load failed: \(detail, privacy: .public)")
            }
            practiceState.status = .error
            practiceState.errorCode = .other
            return
        }

        let dismissedKeys = (try? recitationLog?.listDismissedRecitationFlags()) ?? []
        let enrichedTarget = PracticeTargetModel(
            fromSurah: target.fromSurah,
            fromAyah: target.fromAyah,
            toSurah: target.toSurah,
            toAyah: target.toAyah,
            mode: target.mode,
            accept: target.accept,
            timeoutMs: target.timeoutMs == 0 ? Self.practiceTimeoutMs : target.timeoutMs,
            dismissedFlagKeys: Array(Set(target.dismissedFlagKeys + dismissedKeys)),
            engineVersion: target.engineVersion
        )

        let engineRef = engine
        let stateBox = captureState
        let (snap, resolvedAttempt): ([HifzWordState], UInt32) = await withCheckedContinuation { continuation in
            pipelineQueue.async {
                guard stateBox.currentBootGeneration() == myGen else {
                    continuation.resume(returning: ([], 1))
                    return
                }
                let result: ([HifzWordState], UInt32)
                if isRetry, let retry = engineRef.retryPracticeAttempt() {
                    result = retry
                } else {
                    let fresh = engineRef.startPracticeSession(target: enrichedTarget)
                    let attempt = engineRef.practiceAttempt() ?? 1
                    result = (fresh, attempt)
                }
                if !result.0.isEmpty || enrichedTarget.mode == .tracking {
                    stateBox.setActiveEngineSessionGen(myGen)
                    if stateBox.currentBootGeneration() != myGen {
                        if stateBox.clearActiveEngineSessionIfMatching(myGen) {
                            _ = engineRef.finishPracticeSession()
                        }
                        continuation.resume(returning: ([], 1))
                        return
                    }
                }
                continuation.resume(returning: result)
            }
        }

        guard bootGeneration == myGen, !Task.isCancelled else {
            if !snap.isEmpty || enrichedTarget.mode == .tracking {
                await cleanupCancelledPracticeEngineSession(generation: myGen)
            }
            return
        }

        guard !snap.isEmpty || enrichedTarget.mode == .tracking else {
            Self.logger.error("Practice session start returned empty word snapshot.")
            practiceState.status = .error
            practiceState.errorCode = .other
            return
        }

        if let coord = audioSessionCoordinator, let appEngine {
            _ = try? coord.setMicActive(true, engine: appEngine)
        }

        do {
            activeMode = .practice
            sessionStartedAtMs = Self.currentUnixMs()
            captureState.resetSessionClock()
            sessionMonotonicStartNs = DispatchTime.now().uptimeNanoseconds
            captureState.setMode(.practice, isHeld: false)
            try audioCapture.startCapture(
                onChunkLe: { [weak self] pcmLe in
                    self?.handleIncomingPcmLe(pcmLe)
                },
                onEvent: { [weak self] event in
                    Task { @MainActor [weak self] in
                        self?.handleAudioCaptureEvent(event)
                    }
                }
            )
            practiceState.status = .listening
            practiceState.attempt = max(1, resolvedAttempt)
            startPracticeMaxTimer()
        } catch {
            Self.logger.error("Practice audio capture failed: \(error.localizedDescription, privacy: .public)")
            activeMode = .none
            captureState.setMode(.none, isHeld: false)
            await cleanupCancelledPracticeEngineSession(generation: myGen)
            if let coord = audioSessionCoordinator, let appEngine {
                _ = try? coord.setMicActive(false, engine: appEngine)
            }
            guard bootGeneration == myGen else { return }
            practiceState.status = .error
            if let capErr = error as? HifzAudioCaptureError, case .permissionDenied = capErr {
                practiceState.errorCode = .permission
            } else {
                practiceState.errorCode = .mic
            }
        }
    }

    public func stopPractice(reason: HifzStopReason = .user) {
        _ = advanceBootGeneration()
        practiceGraceTask?.cancel()
        practiceGraceTask = nil
        practiceMaxTask?.cancel()
        practiceMaxTask = nil
        resetPracticeBootStateIfNeeded()
        Task { @MainActor [weak self] in
            await self?.stopPracticeInternal(reason: reason)
        }
    }

    public func stopPracticeAsync(reason: HifzStopReason = .user) async {
        _ = advanceBootGeneration()
        practiceGraceTask?.cancel()
        practiceGraceTask = nil
        practiceMaxTask?.cancel()
        practiceMaxTask = nil
        resetPracticeBootStateIfNeeded()
        await stopPracticeInternal(reason: reason)
    }

    private func stopPracticeInternal(reason: HifzStopReason) async {
        practiceGraceTask?.cancel()
        practiceGraceTask = nil
        practiceMaxTask?.cancel()
        practiceMaxTask = nil
        guard activeMode == .practice, !isStoppingPractice else {
            resetPracticeBootStateIfNeeded()
            return
        }

        beginStopPracticeSync()
        await finishPracticeStopAsync(reason: reason)
    }

    private func beginStopPracticeSync() {
        practiceGraceTask?.cancel()
        practiceGraceTask = nil
        practiceMaxTask?.cancel()
        practiceMaxTask = nil
        activeMode = .none
        isStoppingPractice = true
        captureState.setMode(.none, isHeld: false)
        audioCapture.stopCapture()
    }

    private func finishPracticeStopAsync(reason: HifzStopReason) async {
        if v5ActiveFlag.take() {
            await finishTilawaV5PracticeStopAsync(reason: reason)
            return
        }
        defer { isStoppingPractice = false }

        let engineRef = engine
        let inferenceRef = inference
        let stateBox = captureState
        let vocab = UInt32(max(1, config.tilawaVocabSize))

        let summary: PracticeSummaryModel = await withCheckedContinuation { continuation in
            pipelineQueue.async {
                let tail = engineRef.practiceDrainTailWindows()
                if tail.windowCount > 0,
                   inferenceRef.isTilawaLoaded,
                   let out = inferenceRef.inferTilawaLe(
                    fbankWindowsLe: tail.fbankWindowsF32Le,
                    windowCount: tail.windowCount
                   ) {
                    _ = engineRef.practiceFeedCtcLogitsLe(
                        out.logitsLe,
                        frames: UInt32(out.frames),
                        vocab: vocab
                    )
                }
                let finished = engineRef.finishPracticeSession()
                stateBox.clearActiveEngineSession()
                continuation.resume(returning: finished)
            }
        }

        if let coord = audioSessionCoordinator, let appEngine {
            if reason != .superseded || coord.currentMode == .micCapture {
                _ = try? coord.setMicActive(false, engine: appEngine)
            }
        }

        practiceState.verdict = summary
        practiceState.attempt = max(1, summary.attempt)
        practiceState.status = .done

        // Log every practice take to `RecitationLog` v4 (`purpose: 'practice', hidden: true`).
        if let log = recitationLog, !summary.recited.isEmpty {
            let expectedJson: String? = practiceState.target.flatMap { t in
                guard let s = t.fromSurah, let a = t.fromAyah else { return nil }
                return #"{"surah":\#(s),"ayah":\#(a),"ayahEnd":\#(t.toAyah ?? a)}"#
            }
            let takeFlags = summary.flags.map { f in
                RecitationTakeFlagModel(
                    kind: f.kind.rawValue,
                    surah: f.surah,
                    ayah: f.ayah,
                    word: f.word,
                    source: f.source.rawValue
                )
            }
            let record = RecitationTakeRecordModel(
                id: "practice-\(UUID().uuidString)",
                purpose: .practice,
                startedAtMs: sessionStartedAtMs,
                endedAtMs: Self.currentUnixMs(),
                hidden: true,
                stopReason: reason.rawValue,
                expectedJson: expectedJson,
                ayat: summary.recited,
                flags: takeFlags
            )
            _ = try? log.logRecitationTakeV4(record)
            refreshRecitationHistory()
        }
    }

    // MARK: - Recitation History (`RecitationLog` v4) & Memory Pressure

    public func refreshRecitationHistory(limit: UInt32 = 30) {
        guard let log = recitationLog else { return }
        recentTakes = (try? log.listRecitationTakes(limit: limit, offset: 0)) ?? []
        analyticsSummary = (try? log.getRecitationAnalyticsSummary(sinceUnixMs: nil)) ?? RecitationAnalyticsSummaryModel()
    }

    public func loadTakeDetails(takeId: String) -> RecitationTakeRecordModel? {
        try? recitationLog?.getRecitationTake(takeId: takeId)
    }

    public func clearRecitationHistory() {
        try? recitationLog?.clearRecitationHistory()
        recentTakes = []
        analyticsSummary = RecitationAnalyticsSummaryModel()
    }

    public func handleMemoryPressure() {
        if activeMode == .none {
            inference.handleMemoryWarning()
            if let v5 = tilawaV5Engine {
                Task { await v5.dispose() }
            }
        }
    }

    /// Schedules `origin/develop`'s shorter 60 s (`LEAVE_MUSHAF_UNLOAD_MS`) idle unload timer
    /// when the reader leaves the Mushaf screen without an active recitation take.
    public func handleDidLeaveMushaf() {
        if activeMode == .none {
            inference.scheduleIdleUnload(afterSeconds: Self.leaveMushafUnloadSeconds)
        }
    }

    /// Restores the default 300 s idle unload window when returning to the Mushaf screen.
    public func handleDidEnterMushaf() {
        if inference.isTilawaLoaded || inference.isJudgeLoaded {
            inference.scheduleIdleUnload(afterSeconds: Self.defaultIdleUnloadSeconds)
        }
    }

    #if os(iOS)
    private final class BackgroundTaskTokenBox: @unchecked Sendable {
        private let lock = NSLock()
        private var identifier: UIBackgroundTaskIdentifier = .invalid

        func set(_ id: UIBackgroundTaskIdentifier) {
            lock.withLock { identifier = id }
        }

        func take() -> UIBackgroundTaskIdentifier {
            lock.withLock {
                let current = identifier
                identifier = .invalid
                return current
            }
        }
    }
    #endif

    private func runInBackgroundTask(
        name: String,
        operation: @escaping @MainActor () async -> Void
    ) {
        #if os(iOS)
        let box = BackgroundTaskTokenBox()
        let id = UIApplication.shared.beginBackgroundTask(withName: name) {
            Task { @MainActor in
                let expired = box.take()
                if expired != .invalid {
                    UIApplication.shared.endBackgroundTask(expired)
                }
            }
        }
        box.set(id)
        Task { @MainActor in
            defer {
                let finished = box.take()
                if finished != .invalid {
                    UIApplication.shared.endBackgroundTask(finished)
                }
            }
            await operation()
        }
        #else
        Task { @MainActor in
            await operation()
        }
        #endif
    }

    public func handleAppDidEnterBackground() {
        _ = advanceBootGeneration()
        resetAllPendingBootStatesIfNeeded()
        switch activeMode {
        case .followAlong:
            guard !isStoppingFollowAlong else { return }
            beginStopFollowAlongSync()
            runInBackgroundTask(name: "BayaanHifzFollowAlongStop") { [weak self] in
                await self?.finishFollowAlongStopAsync(reason: .background)
            }
        case .identify:
            guard !isStoppingIdentify else { return }
            beginStopIdentifySync()
            runInBackgroundTask(name: "BayaanHifzIdentifyStop") { [weak self] in
                await self?.finishWhichAyahStopAsync(reason: .background)
            }
        case .practice:
            guard !isStoppingPractice else { return }
            beginStopPracticeSync()
            runInBackgroundTask(name: "BayaanHifzPracticeStop") { [weak self] in
                await self?.finishPracticeStopAsync(reason: .background)
            }
        case .none:
            break
        }
    }

    // MARK: - Background Packed-LE PCM & Dual-Mutex 2-Pass Judge Pipeline

    private struct EngineLoadResult: Sendable {
        let ready: Bool
        let errorDetail: String?
    }

    private func ensureOfflineModelsLoadedIntoEngine(loadJudge: Bool) async -> EngineLoadResult {
        let refURL = modelManager.fileURL(for: .tilawaV2Reference)
        let modelURL = modelManager.fileURL(for: .tilawaV2Full)
        let judgeURL = modelManager.fileURL(for: .secondLookJudge)
        let judgeReady = loadJudge && modelManager.state.isJudgeReady
        let alternativesJson = modelManager.loadBundledSecondLookAlternatives()
        let v1ConstJson = modelManager.loadBundledV1Constants()
        let followerConstJson = modelManager.loadBundledFollowerConstantsNpl()
        let engineRef = engine
        let inferenceRef = inference
        let cfg = config
        let stateBox = captureState
        let alreadyLoaded = stateBox.areReferencesLoaded()
        stateBox.setJudgeModelURL(judgeReady ? judgeURL : nil)

        return await Task.detached(priority: .userInitiated) {
            if !alreadyLoaded {
                guard engineRef.loadReference(path: refURL.path) else {
                    return EngineLoadResult(
                        ready: false,
                        errorDetail: "Failed to load phonetic reference (\(refURL.lastPathComponent))."
                    )
                }
                if let alternativesJson {
                    _ = engineRef.loadSecondLookAlternatives(json: alternativesJson)
                }
                if let v1ConstJson, let followerConstJson {
                    _ = engineRef.loadFollowerConstants(
                        v1ConstantsJson: v1ConstJson,
                        followerConstantsNplJson: followerConstJson
                    )
                }
                stateBox.markReferencesLoaded()
            }

            // NEVER silently pretend the engine loaded when ONNX Runtime is unavailable!
            guard inferenceRef.isAvailable else {
                return EngineLoadResult(
                    ready: false,
                    errorDetail: inferenceRef.lastError ?? "Offline ONNX inference runtime is unavailable."
                )
            }

            // Load Tilawa (`_tilawaMutex`) and `quran-asr-small` judge (`_judgeMutex`) concurrently
            // and await BOTH so `inference.isJudgeLoaded` is ready before `startFollowSessionV1`!
            async let tilawaTask: Bool = Task.detached(priority: .userInitiated) {
                if !inferenceRef.isTilawaLoaded {
                    return inferenceRef.loadTilawa(modelURL: modelURL, config: cfg)
                } else {
                    inferenceRef.resetTilawaStates()
                    return true
                }
            }.value

            async let judgeTask: Bool = Task.detached(priority: .userInitiated) {
                guard judgeReady else { return false }
                if inferenceRef.isJudgeLoaded { return true }
                return inferenceRef.loadJudge(modelURL: judgeURL)
            }.value

            let (tilawaOK, _) = await (tilawaTask, judgeTask)
            if !tilawaOK {
                return EngineLoadResult(
                    ready: false,
                    errorDetail: inferenceRef.lastError ?? "Failed to load Tilawa ONNX model (\(modelURL.lastPathComponent))."
                )
            }
            return EngineLoadResult(ready: true, errorDetail: nil)
        }.value
    }

    private nonisolated func handleIncomingPcmLe(_ pcmLe: Data) {
        let (mode, isHeld, scriptSnap) = captureState.snapshot()
        guard mode != .none, !isHeld, !pcmLe.isEmpty else { return }

        if v5ActiveFlag.isActive, let v5 = tilawaV5Engine {
            let (level, isSpeech) = Self.computePcmLevelAndSpeech(pcmLe)
            let nowMs = captureState.elapsedSessionMs()
            Task { @MainActor [weak self] in
                guard let self, self.activeMode != .none else { return }
                self.updateWaveform(level: level, isSpeech: isSpeech)
                if isSpeech {
                    self.v5HeardSpeech = true
                    self.v5LastSpeechAtMs = nowMs
                }
            }
            v5.enqueueAudio(pcmInt16Le: pcmLe, sampleRate: 16_000)
            return
        }

        pipelineQueue.async { [weak self] in
            guard let self else { return }
            let vocab = UInt32(max(1, self.config.tilawaVocabSize))
            let nowMs = self.captureState.elapsedSessionMs()

            switch mode {
            case .followAlong:
                let wasLocked = self.engine.isFollowLocked()
                let prevAnchor = self.captureState.lockedAnchor()
                let step = self.engine.feedPcmChunkLe(pcmLe, nowMs: nowMs)
                var diff: HifzStepDiffLe?
                var autoTurn: HifzAutoPageTurn?

                if step.windowCount > 0,
                   self.inference.isTilawaLoaded,
                   let out = self.inference.inferTilawaLe(
                    fbankWindowsLe: step.fbankWindowsF32Le,
                    windowCount: step.windowCount
                   ) {
                    let logitsNowMs = self.captureState.elapsedSessionMs()
                    diff = self.engine.feedCtcLogitsLe(
                        out.logitsLe,
                        frames: UInt32(out.frames),
                        vocab: vocab,
                        nowMs: logitsNowMs
                    )
                }

                let nowLocked = self.engine.isFollowLocked()
                let didJustLock = !wasLocked && nowLocked
                let didLoseLock = wasLocked && !nowLocked
                var didRelocate = false
                var lockedFullSnapshot: [HifzWordState]? = nil

                if didLoseLock {
                    self.captureState.setLockedAnchor(nil)
                    self.secondLookQueue.clearPending()
                } else if didJustLock {
                    let snap = self.engine.followSnapshot()
                    if !snap.isEmpty {
                        lockedFullSnapshot = snap
                        if let first = snap.first {
                            self.captureState.setLockedAnchor((first.surah, first.ayah, first.wordInAyah))
                        }
                    }
                } else if wasLocked && nowLocked {
                    let relocationCandidate: HifzWordState? = [
                        diff?.wordUpdates.first(where: { $0.index == 0 }),
                        step.wordUpdates.first(where: { $0.index == 0 }),
                    ]
                    .compactMap { $0 }
                    .first { cand in
                        prevAnchor == nil
                            || prevAnchor?.surah != cand.surah
                            || prevAnchor?.ayah != cand.ayah
                            || prevAnchor?.wordInAyah != cand.wordInAyah
                    }
                    if relocationCandidate != nil {
                        let snap = self.engine.followSnapshot()
                        if let first = snap.first,
                           prevAnchor == nil
                            || prevAnchor?.surah != first.surah
                            || prevAnchor?.ayah != first.ayah
                            || prevAnchor?.wordInAyah != first.wordInAyah {
                            didRelocate = true
                            lockedFullSnapshot = snap
                            self.captureState.setLockedAnchor((first.surah, first.ayah, first.wordInAyah))
                            self.secondLookQueue.clearPending()
                        }
                    }
                }

                if nowLocked && (didJustLock || didRelocate || diff != nil || !step.wordUpdates.isEmpty) {
                    autoTurn = self.engine.checkAutoPageTurn(script: scriptSnap)
                }

                let judgeRequests = step.judgeRequests + (diff?.judgeRequests ?? [])
                for req in judgeRequests {
                    self.enqueueSecondLookRequest(req)
                }

                let revealed = self.engine.revealedThrough()
                let marks = self.engine.activeMarks()
                let stats = self.engine.judgeStats()

                let didReplacePassage = didJustLock || didRelocate
                let hydratedReplacementWords: [HifzWordState]?
                if didReplacePassage {
                    let rawReplacement: [HifzWordState]? = lockedFullSnapshot
                        ?? diff.flatMap { $0.wordUpdates.isEmpty ? nil : $0.wordUpdates }
                        ?? (step.wordUpdates.isEmpty ? nil : step.wordUpdates)
                    hydratedReplacementWords = rawReplacement.map {
                        Self.hydrateArabicTextOffMain(for: $0, appEngine: self.appEngine)
                    }
                } else {
                    hydratedReplacementWords = nil
                }

                Task { @MainActor [weak self] in
                    guard let self, self.activeMode == .followAlong else { return }
                    self.updateWaveform(level: step.level, isSpeech: step.isSpeech)
                    if didLoseLock {
                        self.uiState.isLocked = false
                        self.uiState.words = []
                        self.uiState.activeMarks = []
                        self.uiState.activeBanner = nil
                        self.uiState.revealedThrough = nil
                        self.uiState.summary = HifzSessionSummary(totalWords: 0)
                        self.uiState.statusText = self.localized(
                            "reader:recitation.findingPlace",
                            en: "Finding your place…",
                            ar: "جارٍ تحديد موضعك…"
                        )
                        if self.uiState.judgeStats != stats {
                            self.uiState.judgeStats = stats
                        }
                        return
                    }
                    if didReplacePassage {
                        self.uiState.isLocked = true
                        if didRelocate {
                            self.uiState.activeBanner = nil
                        }
                        self.uiState.statusText = self.localized(
                            "sheets:whichAyah.listening",
                            en: "Listening…",
                            ar: "جارٍ الاستماع…"
                        )
                        if let hydratedReplacementWords {
                            self.uiState.words = hydratedReplacementWords
                        }
                    } else if !step.wordUpdates.isEmpty {
                        let sanitizedStep = diff == nil
                            ? self.suppressPreLockCurrentIfNeeded(step.wordUpdates, revealedThrough: revealed)
                            : step.wordUpdates
                        self.uiState.words = self.mergeWordStates(current: self.uiState.words, updates: sanitizedStep)
                    }
                    if let diff {
                        if didReplacePassage {
                            self.uiState.summary = diff.summary
                            if self.checkMistakesForTake, let latest = diff.newMistakes.last, !latest.dismissed {
                                self.applyDiff(
                                    HifzStepDiffLe(
                                        wordUpdates: [],
                                        newMistakes: diff.newMistakes,
                                        judgeRequests: [],
                                        restartedAt: diff.restartedAt,
                                        summary: diff.summary
                                    ),
                                    emitHaptics: true
                                )
                            }
                        } else {
                            self.applyDiff(diff, emitHaptics: true)
                        }
                    } else if didReplacePassage {
                        self.uiState.summary = HifzSessionSummary(totalWords: self.uiState.words.count)
                    }
                    if self.uiState.revealedThrough != revealed {
                        self.uiState.revealedThrough = revealed
                    }
                    let filteredMarks = self.checkMistakesForTake ? self.filterDismissedMarks(marks) : []
                    if self.uiState.activeMarks != filteredMarks {
                        self.uiState.activeMarks = filteredMarks
                    }
                    if self.uiState.judgeStats != stats {
                        self.uiState.judgeStats = stats
                    }
                    if let autoTurn {
                        self.onAutoPageTurn?(autoTurn)
                    }
                }

            case .identify:
                let step = self.engine.identifyFeedPcmChunkLe(pcmLe, nowMs: nowMs)
                guard step.windowCount > 0,
                      self.inference.isTilawaLoaded,
                      let out = self.inference.inferTilawaLe(
                        fbankWindowsLe: step.fbankWindowsF32Le,
                        windowCount: step.windowCount
                      )
                else {
                    return
                }
                let update = self.engine.identifyFeedCtcLogitsLe(
                    out.logitsLe,
                    frames: UInt32(out.frames),
                    vocab: vocab
                )
                Task { @MainActor [weak self] in
                    guard let self, self.activeMode == .identify else { return }
                    self.applyIdentifyUpdate(update)
                }

            case .practice:
                let step = self.engine.practiceFeedPcmChunkLe(pcmLe, nowMs: nowMs)
                guard step.windowCount > 0,
                      self.inference.isTilawaLoaded,
                      let out = self.inference.inferTilawaLe(
                        fbankWindowsLe: step.fbankWindowsF32Le,
                        windowCount: step.windowCount
                      )
                else {
                    return
                }
                let update = self.engine.practiceFeedCtcLogitsLe(
                    out.logitsLe,
                    frames: UInt32(out.frames),
                    vocab: vocab
                )
                Task { @MainActor [weak self] in
                    guard let self, self.activeMode == .practice else { return }
                    self.applyPracticeUpdate(update)
                }

            case .none:
                break
            }
        }
    }

    private nonisolated func enqueueSecondLookRequest(_ request: HifzJudgeRequestLe) {
        let (shouldStartWorker, dropped) = secondLookQueue.enqueue(request)
        if let dropped {
            // `CHECK_QUEUE_CAP = 4` overflow -> fail open ONLY this specific `(wordIndex, checkId, isAdded)`
            // check so coexisting opposite-kind suspects on the same word are never corrupted (`MAJOR-4`).
            let diff = engine.judgeFailOpenForCheckLe(
                wordIndex: UInt32(dropped.wordIndex),
                checkId: dropped.checkId,
                isAdded: dropped.isAdded
            )
            let marks = engine.activeMarks()
            let stats = engine.judgeStats()
            Task { @MainActor [weak self] in
                guard let self, self.activeMode == .followAlong else { return }
                self.applyDiff(diff, emitHaptics: true)
                self.uiState.activeMarks = self.checkMistakesForTake ? self.filterDismissedMarks(marks) : []
                self.uiState.judgeStats = stats
            }
            return
        }
        if shouldStartWorker {
            drainSecondLookQueue()
        }
    }

    private nonisolated func drainSecondLookQueue() {
        judgeQueue.async { [weak self] in
            guard let self else { return }
            while let req = self.secondLookQueue.popNext() {
                let timeoutSec = Double(max(100, req.timeoutMs)) / 1000.0
                let deadline = Date().addingTimeInterval(timeoutSec)

                if !self.inference.isJudgeLoaded,
                   self.inference.isAvailable,
                   let judgeURL = self.captureState.getJudgeModelURL() {
                    _ = self.inference.loadJudge(modelURL: judgeURL)
                }

                var appliedDiff: HifzStepDiffLe?
                if self.inference.isJudgeLoaded,
                   let out = self.inference.inferJudgeLe(
                    fbankFeaturesLe: req.fbankF32Le,
                    frames: req.fbankFrames
                   ) {
                    if Date() > deadline {
                        appliedDiff = self.engine.judgeFailOpenForCheckLe(
                            wordIndex: UInt32(req.wordIndex),
                            checkId: req.checkId,
                            isAdded: req.isAdded
                        )
                    } else if req.pass == .paddedWord {
                        // Pass 2 padded-look (`inner_gap <= -3.34`) keyed by `checkId` (`MAJOR-4`)
                        appliedDiff = self.engine.submitPaddedJudgeLogitsForCheckLe(
                            wordIndex: UInt32(req.wordIndex),
                            checkId: req.checkId,
                            logProbsF32Le: out.logProbsLe,
                            frames: UInt32(out.outputFrames)
                        )
                    } else {
                        // Pass 1 judge keyed by `(checkId, isAdded)` -> if `paddedRequest != nil`,
                        // prioritize Pass 2 at head of queue!
                        let stepNowMs = self.captureState.elapsedSessionMs()
                        let step = self.engine.submitJudgeLogitsStepForCheckLe(
                            wordIndex: UInt32(req.wordIndex),
                            checkId: req.checkId,
                            isAdded: req.isAdded,
                            logProbsF32Le: out.logProbsLe,
                            frames: UInt32(out.outputFrames),
                            nowMs: stepNowMs
                        )
                        appliedDiff = step.diff
                        if let padded = step.paddedRequest {
                            _ = self.secondLookQueue.enqueue(padded)
                        }
                    }
                } else {
                    appliedDiff = self.engine.judgeFailOpenForCheckLe(
                        wordIndex: UInt32(req.wordIndex),
                        checkId: req.checkId,
                        isAdded: req.isAdded
                    )
                }

                let marks = self.engine.activeMarks()
                let stats = self.engine.judgeStats()
                if let diff = appliedDiff {
                    Task { @MainActor [weak self] in
                        guard let self, self.activeMode == .followAlong || self.isStoppingFollowAlong else { return }
                        self.applyDiff(diff, emitHaptics: self.activeMode == .followAlong)
                        self.uiState.activeMarks = self.checkMistakesForTake ? self.filterDismissedMarks(marks) : []
                        self.uiState.judgeStats = stats
                    }
                }
            }
        }
    }

    // MARK: - Identify & Practice Update Handlers

    private func applyIdentifyUpdate(_ update: IdentifyUpdateModel) {
        identifyState.wordProgress = update.wordProgress
        identifyState.candidates = update.verseCandidates
        // Respect Rust's authoritative `LOCK_CONFIDENCE = 0.62` gate: NEVER lock on unconfirmed
        // `verseCandidates.first` when Rust left `matched == nil && current == nil`!
        if let placed = update.matched ?? update.current {
            if identifyState.match == nil {
                identifyTimeoutTask?.cancel()
                identifyTimeoutTask = nil
                identifyState.match = placed
            }
            identifyState.current = update.current ?? placed
            identifyState.twins = update.twins.isEmpty ? engine.identicalAyatOf(surah: placed.surah, ayah: placed.ayah) : update.twins
            identifyState.status = .found
        } else if update.status == .notFound {
            Task { @MainActor [weak self] in
                await self?.stopWhichAyahAsync(reason: .notFound)
            }
        }
    }

    private func applyPracticeUpdate(_ update: PracticeUpdateModel) {
        practiceState.attempt = max(practiceState.attempt, update.attempt)
        if update.completedGraceStarted && practiceGraceTask == nil {
            practiceGraceTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: Self.practiceCompleteGraceMs * 1_000_000)
                guard !Task.isCancelled, let self, self.activeMode == .practice else { return }
                await self.stopPracticeAsync(reason: .completed)
            }
        }
        if let reason = update.shouldStopReason {
            let mapped: HifzStopReason = switch reason {
            case .completed: .completed
            case .notFound: .notFound
            case .user: .user
            }
            Task { @MainActor [weak self] in
                await self?.stopPracticeAsync(reason: mapped)
            }
        }
    }

    // MARK: - Interruptions & Watchdog Timers

    private func handleAudioCaptureEvent(_ event: AudioCaptureEvent) {
        let nowMs = elapsedSessionMs()
        switch event {
        case .interruptionBegan:
            _ = engine.onInterruptionBegan(nowMs: nowMs)
            switch activeMode {
            case .followAlong:
                uiState.phase = .paused
                uiState.lifecycleState = .paused
                uiState.statusText = localized(
                    "reader:recitation.paused",
                    en: "Paused until the call or audio ends…",
                    ar: "متوقف مؤقتًا حتى ينتهي الاتصال أو الصوت…"
                )
            case .identify:
                identifyState.status = .paused
            case .practice:
                practiceState.status = .paused
            case .none:
                break
            }

        case let .interruptionEnded(_, micResumed):
            if let stopReason = engine.onInterruptionEnded(nowMs: nowMs, micResumed: micResumed) {
                stopActiveSessionForSystemReason(stopReason)
            } else if micResumed {
                switch activeMode {
                case .followAlong:
                    uiState.phase = .listening
                    uiState.lifecycleState = .listening
                    uiState.statusText = localized(
                        "sheets:whichAyah.listening",
                        en: "Listening…",
                        ar: "جارٍ الاستماع…"
                    )
                case .identify:
                    identifyState.status = identifyState.match == nil ? .listening : .found
                case .practice:
                    practiceState.status = .listening
                case .none:
                    break
                }
            }

        case let .routeChanged(micResumed), let .mediaServicesReset(micResumed):
            if !micResumed {
                stopActiveSessionForSystemReason(.micSilent)
            }

        case .engineStopped:
            stopActiveSessionForSystemReason(.micSilent)
        }
    }

    private func stopActiveSessionForSystemReason(_ reason: HifzStopReason) {
        _ = advanceBootGeneration()
        resetAllPendingBootStatesIfNeeded()
        // Stop hardware capture (`AVAudioEngine`) SYNCHRONOUSLY before `AVAudioSession` transitions
        // from `.playAndRecord` to `.playback` (`MAJOR-2`), then drain Rust state asynchronously.
        switch activeMode {
        case .followAlong:
            guard !isStoppingFollowAlong else { return }
            beginStopFollowAlongSync()
            Task { @MainActor [weak self] in
                await self?.finishFollowAlongStopAsync(reason: reason)
            }
        case .identify:
            guard !isStoppingIdentify else { return }
            beginStopIdentifySync()
            Task { @MainActor [weak self] in
                await self?.finishWhichAyahStopAsync(reason: reason)
            }
        case .practice:
            guard !isStoppingPractice else { return }
            beginStopPracticeSync()
            Task { @MainActor [weak self] in
                await self?.finishPracticeStopAsync(reason: reason)
            }
        case .none:
            break
        }
    }

    private func startWatchdogTimer() {
        stopWatchdogTimer()
        watchdogTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.watchdogPollNs)
                guard !Task.isCancelled, let self, self.activeMode == .followAlong else { break }
                let nowMs = self.elapsedSessionMs()
                if self.v5ActiveFlag.isActive {
                    if !self.v5HeardSpeech && nowMs >= 12_000 {
                        await self.stopFollowAlongAsync(reason: .micSilent)
                        break
                    }
                    if self.v5HeardSpeech && nowMs >= self.v5LastSpeechAtMs + 90_000 {
                        await self.stopFollowAlongAsync(reason: .micSilent)
                        break
                    }
                    if nowMs >= 45 * 60 * 1_000 {
                        await self.stopFollowAlongAsync(reason: .completed)
                        break
                    }
                    continue
                }
                // Expire any pending 2-pass `secondLook` checks past `CHECK_TIMEOUT_MS = 2000`
                // and enqueue any overdue deferred checks promoted to `quran-asr-small`.
                let timeoutDiff = self.engine.tickJudgeTimeoutsLe(elapsedMs: nowMs)
                for req in timeoutDiff.judgeRequests {
                    self.enqueueSecondLookRequest(req)
                }
                if !timeoutDiff.wordUpdates.isEmpty || !timeoutDiff.newMistakes.isEmpty {
                    self.applyDiff(timeoutDiff, emitHaptics: true)
                    self.uiState.activeMarks = self.checkMistakesForTake ? self.filterDismissedMarks(self.engine.activeMarks()) : []
                }
                if let reason = self.engine.checkWatchdog(nowMs: nowMs) {
                    await self.stopFollowAlongAsync(reason: reason)
                    break
                }
            }
        }
    }

    private func stopWatchdogTimer() {
        watchdogTask?.cancel()
        watchdogTask = nil
    }

    private func startIdentifyTimeoutTimer() {
        identifyTimeoutTask?.cancel()
        identifyTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.identifyTimeoutMs * 1_000_000)
            guard !Task.isCancelled, let self, self.activeMode == .identify, self.identifyState.match == nil else {
                return
            }
            await self.stopWhichAyahAsync(reason: .notFound)
        }
    }

    private func startPracticeMaxTimer() {
        practiceMaxTask?.cancel()
        practiceMaxTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.practiceMaxMs * 1_000_000)
            guard !Task.isCancelled, let self, self.activeMode == .practice else { return }
            await self.stopPracticeAsync(reason: .completed)
        }
    }

    // MARK: - Helpers (Waveform, Diff Merge, Haptics, RecitationLog v4 Persistence)

    private func elapsedSessionMs() -> UInt64 {
        let boxMs = captureState.elapsedSessionMs()
        if boxMs > 0 { return boxMs }
        let now = DispatchTime.now().uptimeNanoseconds
        guard sessionMonotonicStartNs > 0, now >= sessionMonotonicStartNs else { return 0 }
        return (now - sessionMonotonicStartNs) / 1_000_000
    }

    private static func currentUnixMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000.0)
    }

    private func updateWaveform(level: Float, isSpeech: Bool) {
        audioMeter.update(level: level, isSpeech: isSpeech)
        if uiState.isSpeechActive != isSpeech {
            uiState.isSpeechActive = isSpeech
        }
    }

    private func applyDiff(_ diff: HifzStepDiffLe, emitHaptics: Bool) {
        if !diff.wordUpdates.isEmpty {
            uiState.words = mergeWordStates(current: uiState.words, updates: diff.wordUpdates)
        }
        if checkMistakesForTake, let latest = diff.newMistakes.last, !latest.dismissed {
            let markId = "\(latest.surah):\(latest.ayah):\(latest.wordPosition1Based):\(latest.kind.toMarkKind.rawValue)"
            if !dismissedMarkIds.contains(markId) {
                bannerCounter &+= 1
                let wordText = uiState.words.first(where: { $0.index == latest.index })?.arabicText ?? ""
                uiState.activeBanner = HifzMistakeBanner(
                    id: bannerCounter,
                    surah: latest.surah,
                    ayah: latest.ayah,
                    wordInAyah: latest.wordInAyah,
                    arabicText: wordText,
                    kind: latest.kind
                )
                if emitHaptics && uiState.mistakeHapticsEnabled && !hapticNotifiedMarkIds.contains(markId) {
                    hapticNotifiedMarkIds.insert(markId)
                    triggerMistakeHaptic()
                }
            }
        }
        uiState.summary = diff.summary
    }

    private func triggerMistakeHaptic() {
        #if os(iOS)
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.warning)
        #endif
    }

    private func filterDismissedMarks(_ marks: [HifzWordMark]) -> [HifzWordMark] {
        marks.filter { m in
            let id = "\(m.surah):\(m.ayah):\(m.wordPosition1Based):\(m.kind.rawValue)"
            return !dismissedMarkIds.contains(id)
        }
    }

    private func persistFollowAlongTakeIfNeeded(
        finalSummary: HifzSessionSummary,
        marks: [HifzWordMark],
        dismissedEntries: [HifzMistakeEntry],
        reason: HifzStopReason
    ) -> String? {
        guard !uiState.temporaryPractice, let log = recitationLog else { return nil }
        let takeId = "follow-\(UUID().uuidString)"
        let endedMs = Self.currentUnixMs()

        let ayat: [RecitationTakeAyahModel] = finalSummary.ayahs.compactMap { a in
            guard a.correct > 0 || a.mistakes > 0 || a.peeked > 0 else { return nil }
            let conf = a.words > 0 ? Double(a.correct) / Double(a.words) : nil
            return RecitationTakeAyahModel(surah: a.surah, ayah: a.ayah, confidence: conf)
        }
        let hasDismissals = !dismissedEntries.isEmpty || !liveDismissedMarks.isEmpty
        guard !ayat.isEmpty || !marks.isEmpty || !recordedPeeks.isEmpty || hasDismissals else { return nil }

        // Deduplicate `recitation_words` on exact SQLite v4 PK `(take_id, surah, ayah, word, added)`
        // so live-dismissed words always persist as `result: .dismissed` and are never overwritten.
        var wordRowsByPk: [String: RecitationWordResultModel] = [:]
        var orderedPkKeys: [String] = []
        func upsertWordRow(_ row: RecitationWordResultModel) {
            let pk = "\(row.surah):\(row.ayah):\(row.word):\(row.added ? 1 : 0)"
            if wordRowsByPk[pk] == nil {
                orderedPkKeys.append(pk)
            }
            wordRowsByPk[pk] = row
        }

        // Only log actually recited/resolved words — NEVER log an unrecited `.current` word as `.correct`!
        for w in uiState.words where w.status != .pending && w.status != .current {
            let resultKind: RecitationWordResultKindModel
            let mistakeKind: RecitationMarkKind?
            switch w.status {
            case .revealed:
                resultKind = .correct
                mistakeKind = nil
            case .mistake:
                guard checkMistakesForTake else { continue }
                resultKind = .mistake
                mistakeKind = .wrong
            case .skipped:
                guard checkMistakesForTake else { continue }
                resultKind = .mistake
                mistakeKind = .missed
            case .pending, .current:
                continue
            }
            upsertWordRow(
                RecitationWordResultModel(
                    takeId: takeId,
                    surah: w.surah,
                    ayah: w.ayah,
                    word: w.wordPosition1Based,
                    result: resultKind,
                    kind: mistakeKind,
                    hidden: uiState.hideText,
                    atMs: endedMs,
                    added: false
                )
            )
        }
        for m in marks {
            upsertWordRow(
                RecitationWordResultModel(
                    takeId: takeId,
                    surah: m.surah,
                    ayah: m.ayah,
                    word: m.wordPosition1Based,
                    result: m.status == .corrected ? .corrected : .mistake,
                    kind: m.kind,
                    hidden: uiState.hideText,
                    atMs: endedMs,
                    added: m.kind == .added
                )
            )
        }
        // Record every live-dismissed mark (from Rust + controller) with exact `added: Bool` PK!
        for entry in dismissedEntries {
            upsertWordRow(
                RecitationWordResultModel(
                    takeId: takeId,
                    surah: entry.surah,
                    ayah: entry.ayah,
                    word: entry.wordPosition1Based,
                    result: .dismissed,
                    kind: entry.kind.toMarkKind,
                    hidden: uiState.hideText,
                    atMs: endedMs,
                    added: entry.kind == .added
                )
            )
        }
        for dismissed in liveDismissedMarks {
            upsertWordRow(
                RecitationWordResultModel(
                    takeId: takeId,
                    surah: dismissed.surah,
                    ayah: dismissed.ayah,
                    word: dismissed.wordPosition,
                    result: .dismissed,
                    kind: dismissed.kind,
                    hidden: uiState.hideText,
                    atMs: endedMs,
                    added: dismissed.isAddedMark
                )
            )
        }
        let wordRows = orderedPkKeys.compactMap { wordRowsByPk[$0] }

        let record = RecitationTakeRecordModel(
            id: takeId,
            purpose: .follow,
            startedAtMs: sessionStartedAtMs > 0 ? sessionStartedAtMs : endedMs,
            endedAtMs: endedMs,
            hidden: uiState.hideText,
            stopReason: reason.rawValue,
            ayat: ayat,
            peeks: recordedPeeks,
            words: wordRows
        )
        let saved = (try? log.logRecitationTakeV4(record)) ?? false
        if saved {
            refreshRecitationHistory()
            return takeId
        }
        return nil
    }

    private func buildSummaryPayload(
        takeId: String,
        summary: HifzSessionSummary,
        marks: [HifzWordMark],
        reason: HifzStopReason
    ) -> RecitationSummaryPayload {
        let ayat: [RecitationTakeAyahModel] = summary.ayahs.compactMap { a in
            guard a.correct > 0 || a.mistakes > 0 || a.peeked > 0 else { return nil }
            return RecitationTakeAyahModel(
                surah: a.surah,
                ayah: a.ayah,
                confidence: a.words > 0 ? Double(a.correct) / Double(a.words) : nil
            )
        }
        var summaryMarks: [RecitationSummaryMarkItem] = checkMistakesForTake ? marks.map { m in
            RecitationSummaryMarkItem(
                surah: m.surah,
                ayah: m.ayah,
                wordPosition1Based: m.wordPosition1Based,
                kind: m.kind,
                status: m.status,
                takeId: takeId,
                errorClass: m.errorClass,
                expected: m.expected,
                observed: m.observed
            )
        } : []
        // Include non-dismissed mistakeLog items (e.g. self-corrected words) if marks list didn't already cover them.
        // NEVER resurrect live-dismissed marks (`entry.dismissed` or `dismissedMarkIds`) as `.corrected`!
        if checkMistakesForTake {
            for entry in summary.mistakeLog {
                guard !entry.dismissed else { continue }
                let pos1 = entry.wordPosition1Based
                let kind = entry.kind.toMarkKind
                let markId = "\(entry.surah):\(entry.ayah):\(pos1):\(kind.rawValue)"
                guard !dismissedMarkIds.contains(markId) else { continue }
                let exists = summaryMarks.contains {
                    $0.surah == entry.surah && $0.ayah == entry.ayah && $0.wordPosition1Based == pos1 && $0.kind == kind
                }
                if !exists {
                    summaryMarks.append(
                        RecitationSummaryMarkItem(
                            surah: entry.surah,
                            ayah: entry.ayah,
                            wordPosition1Based: pos1,
                            kind: kind,
                            status: entry.resolved ? .corrected : .mistake,
                            takeId: takeId
                        )
                    )
                }
            }
        }
        return RecitationSummaryPayload(
            id: takeId,
            ayat: ayat,
            marks: summaryMarks,
            flags: [],
            totalWords: summary.totalWords,
            correctWords: summary.correct,
            peeks: summary.peeks,
            accuracyPercent: summary.accuracyPercent,
            stopReason: reason
        )
    }

    /// Hydrates Arabic Uthmani word text OFF `@MainActor` for a newly locked free-recitation
    /// passage snapshot (which may belong to any Surah/Page in the 6,236-ayah Quran).
    private nonisolated static func hydrateArabicTextOffMain(
        for words: [HifzWordState],
        appEngine: (any BayaanEngineProtocol)?
    ) -> [HifzWordState] {
        guard !words.isEmpty else { return [] }
        var verseCache: [VerseKey: [String]] = [:]
        return words.map { w in
            if !w.arabicText.isEmpty { return w }
            let vk = VerseKey(surah: w.surah, ayah: w.ayah)
            let tokens: [String]
            if let cached = verseCache[vk] {
                tokens = cached
            } else {
                let fetched: [String] = {
                    if let appEngine {
                        let wbw = appEngine.wbwForVerse(verseKey: vk, language: .en).map(\.textUthmani)
                        if !wbw.isEmpty { return wbw }
                        if let raw = try? appEngine.verseArabicText(rewayah: .hafs, verseKey: vk), !raw.isEmpty {
                            return raw.split(whereSeparator: \.isWhitespace).map(String.init)
                        }
                    }
                    return []
                }()
                verseCache[vk] = fetched
                tokens = fetched
            }
            let idx = Int(w.wordInAyah)
            let text = tokens.indices.contains(idx) ? tokens[idx] : ""
            return HifzWordState(
                index: w.index,
                surah: w.surah,
                ayah: w.ayah,
                wordInAyah: w.wordInAyah,
                arabicText: text,
                status: w.status,
                visibility: w.visibility,
                peeked: w.peeked
            )
        }
    }

    private func scheduleArabicTextHydration(for words: [HifzWordState]) {
        guard words.contains(where: { $0.arabicText.isEmpty }), let engineRef = appEngine else { return }
        let modeAtStart = activeMode
        Task.detached(priority: .userInitiated) { [weak self] in
            let hydrated = Self.hydrateArabicTextOffMain(for: words, appEngine: engineRef)
            var textByCoord: [String: String] = [:]
            textByCoord.reserveCapacity(hydrated.count)
            for w in hydrated where !w.arabicText.isEmpty {
                textByCoord["\(w.surah):\(w.ayah):\(w.wordInAyah)"] = w.arabicText
            }
            guard !textByCoord.isEmpty else { return }
            await MainActor.run { [weak self] in
                guard let self, self.activeMode == modeAtStart, !self.uiState.words.isEmpty else { return }
                var changed = false
                let merged = self.uiState.words.map { w -> HifzWordState in
                    guard w.arabicText.isEmpty,
                          let text = textByCoord["\(w.surah):\(w.ayah):\(w.wordInAyah)"]
                    else {
                        return w
                    }
                    changed = true
                    return HifzWordState(
                        index: w.index,
                        surah: w.surah,
                        ayah: w.ayah,
                        wordInAyah: w.wordInAyah,
                        arabicText: text,
                        status: w.status,
                        visibility: w.visibility,
                        peeked: w.peeked
                    )
                }
                if changed {
                    self.uiState.words = merged
                }
            }
        }
    }

    private func mergeWordStates(current: [HifzWordState], updates: [HifzWordState]) -> [HifzWordState] {
        guard !updates.isEmpty else { return current }
        if current.isEmpty { return updates }
        var copy = current
        for u in updates {
            if let pos = copy.firstIndex(where: { $0.index == u.index }) {
                let text = u.arabicText.isEmpty ? copy[pos].arabicText : u.arabicText
                copy[pos] = HifzWordState(
                    index: u.index,
                    surah: u.surah,
                    ayah: u.ayah,
                    wordInAyah: u.wordInAyah,
                    arabicText: text,
                    status: u.status,
                    visibility: u.visibility,
                    peeked: u.peeked
                )
            } else if u.index >= 0, u.index < copy.count {
                let text = u.arabicText.isEmpty ? copy[u.index].arabicText : u.arabicText
                copy[u.index] = HifzWordState(
                    index: u.index,
                    surah: u.surah,
                    ayah: u.ayah,
                    wordInAyah: u.wordInAyah,
                    arabicText: text,
                    status: u.status,
                    visibility: u.visibility,
                    peeked: u.peeked
                )
            }
        }
        return copy
    }

    // MARK: - Embedded Tilawa v5 (`@tilawa/core@2.5.1`) Follow-Along Pipeline

    private func bootTilawaV5FollowAlong(v5: TilawaV5Engine, generation myGen: UInt64) async {
        let tier = modelManager.v5Tier
        let modelURL = modelManager.fileURL(for: tier.acousticArtifact)
        let verifierURL = modelManager.fileURL(for: .tilawaV5Verifier)
        let referenceURL = modelManager.fileURL(for: .tilawaV5Reference)
        let threads = max(1, min(config.intraOpThreads, 2))

        do {
            try await v5.load(
                tier: tier,
                modelURL: modelURL,
                verifierURL: verifierURL,
                referenceURL: referenceURL,
                intraOpThreads: threads
            )
        } catch {
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            Self.logger.error("Tilawa v5 load failed: \(error.localizedDescription, privacy: .public)")
            uiState.phase = .error
            uiState.lifecycleState = .error
            uiState.errorMessage = localizedModelLoadErrorMessage(detail: error.localizedDescription)
            return
        }

        guard bootGeneration == myGen, !Task.isCancelled else { return }

        v5MarkBook.reset()
        v5RecitedAyahOrder.removeAll(keepingCapacity: false)
        v5RecitedAyahSet.removeAll(keepingCapacity: false)
        v5WordsByAyah.removeAll(keepingCapacity: false)
        v5CurrentCursor = nil
        v5LastSpeechAtMs = 0
        v5HeardSpeech = false

        uiState.isLocked = false
        uiState.words = []
        uiState.revealedThrough = nil
        uiState.activeMarks = []
        uiState.isJudgeEnabled = false
        recordedPeeks.removeAll()
        dismissedMarkIds.removeAll()
        liveDismissedMarks.removeAll()
        hapticNotifiedMarkIds.removeAll()

        let pronClasses = checkMistakesForTake
            ? TilawaV5Pronunciation.enabledClasses(
                tashkeel: checkTashkeelForTake,
                tajweed: checkTajweedForTake
            )
            : nil

        do {
            try await v5.startFreeRecitation(pronunciationClasses: pronClasses) { [weak self] event in
                Task { @MainActor [weak self] in
                    self?.handleTilawaV5Event(event, generation: myGen)
                }
            }
        } catch {
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            uiState.phase = .error
            uiState.lifecycleState = .error
            uiState.errorMessage = localizedModelLoadErrorMessage(detail: error.localizedDescription)
            return
        }

        guard bootGeneration == myGen, !Task.isCancelled else {
            await v5.endSession()
            return
        }

        if let coord = audioSessionCoordinator, let appEngine {
            _ = try? coord.setMicActive(true, engine: appEngine)
        }

        do {
            activeMode = .followAlong
            sessionStartedAtMs = Self.currentUnixMs()
            captureState.resetSessionClock()
            sessionMonotonicStartNs = DispatchTime.now().uptimeNanoseconds
            v5ActiveFlag.set(true)
            captureState.setMode(.followAlong, isHeld: false)

            try audioCapture.startCapture(
                onChunkLe: { [weak self] pcmLe in
                    self?.handleIncomingPcmLe(pcmLe)
                },
                onEvent: { [weak self] event in
                    Task { @MainActor [weak self] in
                        self?.handleAudioCaptureEvent(event)
                    }
                }
            )
            uiState.phase = .listening
            uiState.lifecycleState = .listening
            uiState.statusText = localized(
                "reader:recitation.findingPlace",
                en: "Finding your place…",
                ar: "جارٍ تحديد موضعك…"
            )
            startWatchdogTimer()
        } catch {
            v5ActiveFlag.set(false)
            activeMode = .none
            captureState.setMode(.none, isHeld: false)
            await v5.endSession()
            if let coord = audioSessionCoordinator, let appEngine {
                _ = try? coord.setMicActive(false, engine: appEngine)
            }
            guard bootGeneration == myGen else { return }
            uiState.phase = .error
            uiState.lifecycleState = .error
            uiState.errorMessage = localizedAudioCaptureErrorMessage(error)
        }
    }

    private func handleTilawaV5Event(_ event: TilawaV5Event, generation myGen: UInt64) {
        guard bootGeneration == myGen || isStoppingFollowAlong else { return }

        switch event {
        case let .position(pos):
            guard pos.state == "locked", let best = pos.observed.first else {
                if pos.state == "lost" && uiState.isLocked {
                    uiState.isLocked = false
                    uiState.statusText = localized(
                        "reader:recitation.findingPlace",
                        en: "Finding your place…",
                        ar: "جارٍ تحديد موضعك…"
                    )
                }
                return
            }

            let surah = UInt16(max(1, best.word.surah))
            let ayah = UInt16(max(1, best.word.ayah))
            let word0 = best.word.word0Based
            let word1 = best.word.word1Based
            let vk = VerseKey(surah: surah, ayah: ayah)

            if !uiState.isLocked {
                uiState.isLocked = true
                uiState.statusText = localized(
                    "sheets:whichAyah.listening",
                    en: "Listening…",
                    ar: "جارٍ الاستماع…"
                )
            }

            if v5RecitedAyahSet.insert(vk).inserted {
                v5RecitedAyahOrder.append(vk)
            }

            if checkMistakesForTake, v5MarkBook.notePlace(surah: surah, ayah: ayah, word0Based: word0) {
                uiState.activeMarks = filterDismissedMarks(v5MarkBook.shownMarks())
            }

            let prevRevealed = uiState.revealedThrough
            let nextRevealed = HifzRevealedThrough(surah: surah, ayah: ayah, position: word1)
            if let prev = prevRevealed {
                let advances = (nextRevealed.surah > prev.surah)
                    || (nextRevealed.surah == prev.surah && nextRevealed.ayah > prev.ayah)
                    || (nextRevealed.surah == prev.surah && nextRevealed.ayah == prev.ayah && nextRevealed.position > prev.position)
                if advances {
                    uiState.revealedThrough = nextRevealed
                }
            } else {
                uiState.revealedThrough = nextRevealed
            }

            // Update word states for the active ayah so Mushaf highlights track every word smoothly.
            let totalInAyah = max(
                Int(tilawaV5Engine?.wordCount(surah: surah, ayah: ayah) ?? 0),
                Int(word1)
            )
            var ayahWords = v5WordsByAyah[vk] ?? (0..<totalInAyah).map { idx in
                HifzWordState(
                    index: Int(surah) * 100_000 + Int(ayah) * 500 + idx,
                    surah: surah,
                    ayah: ayah,
                    wordInAyah: UInt16(idx),
                    arabicText: "",
                    status: .pending,
                    visibility: uiState.hideText ? .hidden : .visible
                )
            }
            if ayahWords.count < totalInAyah {
                for idx in ayahWords.count..<totalInAyah {
                    ayahWords.append(
                        HifzWordState(
                            index: Int(surah) * 100_000 + Int(ayah) * 500 + idx,
                            surah: surah,
                            ayah: ayah,
                            wordInAyah: UInt16(idx),
                            arabicText: "",
                            status: .pending,
                            visibility: uiState.hideText ? .hidden : .visible
                        )
                    )
                }
            }
            for i in 0..<ayahWords.count {
                if i < Int(word0) {
                    ayahWords[i].status = .revealed
                    ayahWords[i].visibility = .visible
                } else if i == Int(word0) {
                    ayahWords[i].status = .current
                    ayahWords[i].visibility = uiState.hideText ? .hidden : .visible
                }
            }
            // Mark previous ayah's active word as revealed when advancing into a new ayah.
            if let prev = v5CurrentCursor, (prev.surah != surah || prev.ayah != ayah) {
                let prevVk = VerseKey(surah: prev.surah, ayah: prev.ayah)
                if var prevWords = v5WordsByAyah[prevVk] {
                    for i in 0..<prevWords.count where prevWords[i].status == .current {
                        prevWords[i].status = .revealed
                        prevWords[i].visibility = .visible
                    }
                    v5WordsByAyah[prevVk] = prevWords
                }
            }
            v5WordsByAyah[vk] = ayahWords
            v5CurrentCursor = (surah, ayah, word0)

            let flatWords = v5RecitedAyahOrder.flatMap { v5WordsByAyah[$0] ?? [] }
            uiState.words = flatWords
            if ayahWords.first?.arabicText.isEmpty == true {
                scheduleArabicTextHydration(for: ayahWords)
            }

            // Auto-page-turn when locked recitation crosses onto a different Mushaf page.
            if let targetPage = try? appEngine?.pageForVerse(script: activeScript, verseKey: vk),
               targetPage > 0,
               activeMushafPage != targetPage {
                let fromPage = activeMushafPage ?? targetPage
                activeMushafPage = targetPage
                onAutoPageTurn?(
                    HifzAutoPageTurn(
                        fromPage: fromPage,
                        toPage: targetPage,
                        surah: surah,
                        ayah: ayah,
                        wordInAyah: word0
                    )
                )
            }

        case let .checker(chk):
            guard checkMistakesForTake else { return }
            let surah = UInt16(max(1, chk.location.surah))
            let ayah = UInt16(max(1, chk.location.ayah))
            let word0 = chk.location.word0Based
            let totalWords = max(
                tilawaV5Engine?.wordCount(surah: surah, ayah: ayah) ?? 0,
                chk.location.word1Based
            )
            let beforeActiveCount = uiState.activeMarks.filter { $0.status == .mistake }.count
            let (changed, shownNow) = v5MarkBook.noteMark(
                id: chk.id,
                state: chk.state,
                errorClass: chk.errorClass,
                surah: surah,
                ayah: ayah,
                word0Based: word0,
                totalWords: totalWords,
                timeMs: UInt64(max(0, chk.timeMs)),
                expected: chk.expected,
                observed: chk.observed
            )
            guard changed else { return }
            let filtered = filterDismissedMarks(v5MarkBook.shownMarks())
            uiState.activeMarks = filtered
            let afterActiveCount = filtered.filter { $0.status == .mistake }.count
            if shownNow, afterActiveCount > beforeActiveCount, uiState.mistakeHapticsEnabled {
                triggerMistakeHaptic()
            }
        }
    }

    private func finishTilawaV5FollowAlongStopAsync(reason: HifzStopReason) async {
        defer { isStoppingFollowAlong = false }

        if let v5 = tilawaV5Engine {
            await v5.endSession()
        }

        if let coord = audioSessionCoordinator, let appEngine {
            if reason != .superseded || coord.currentMode == .micCapture {
                _ = try? coord.setMicActive(false, engine: appEngine)
            }
        }

        // Convert active `.current` word on stop into `.revealed` if the reader reached it,
        // and compute summary counts over recited ayahs & v5 marks.
        let finalMarks = checkMistakesForTake ? filterDismissedMarks(v5MarkBook.shownMarks()) : []
        var ayahSummaries: [HifzAyahSummary] = []
        var totalWords = 0
        var correctWords = 0
        var wrongCount = 0
        var skippedCount = 0

        for vk in v5RecitedAyahOrder {
            let words = v5WordsByAyah[vk] ?? []
            let marksHere = finalMarks.filter { $0.surah == vk.surah && $0.ayah == vk.ayah && $0.status == .mistake }
            let mistakePositions = Set(marksHere.map(\.wordPosition1Based))
            let reached = words.filter { $0.status == .revealed || $0.status == .current }.count
            let ayahMistakes = marksHere.count
            let ayahCorrect = max(0, reached - mistakePositions.count)
            totalWords += words.count
            correctWords += ayahCorrect
            wrongCount += marksHere.filter { $0.kind != .missed }.count
            skippedCount += marksHere.filter { $0.kind == .missed }.count
            ayahSummaries.append(
                HifzAyahSummary(
                    surah: vk.surah,
                    ayah: vk.ayah,
                    words: words.count,
                    correct: ayahCorrect,
                    mistakes: ayahMistakes,
                    peeked: recordedPeeks.filter { $0.surah == vk.surah && $0.ayah == vk.ayah }.count
                )
            )
        }

        let attempted = correctWords + wrongCount + skippedCount
        let accuracy: Float = attempted > 0 ? (Float(correctWords) / Float(attempted)) * 100.0 : 0.0
        let authoritativeSummary = HifzSessionSummary(
            totalWords: totalWords,
            attempted: attempted,
            correct: correctWords,
            wrong: wrongCount,
            skipped: skippedCount,
            peeks: recordedPeeks.count,
            accuracyPercent: accuracy,
            progress: totalWords > 0 ? Float(attempted) / Float(totalWords) : 0.0,
            ayahs: ayahSummaries,
            mistakeLog: []
        )

        uiState.summary = authoritativeSummary
        uiState.activeMarks = finalMarks
        uiState.isSpeechActive = false
        uiState.micLevel = 0
        uiState.isHeld = false
        uiState.waveformBars = Array(repeating: 0, count: HifzUiState.waveformBarCount)
        audioMeter.reset()
        uiState.phase = .completed
        uiState.lifecycleState = .idle
        uiState.statusText = localized(
            en: "Session complete",
            ar: "اكتملت الجلسة"
        )

        let takeId = persistFollowAlongTakeIfNeeded(
            finalSummary: authoritativeSummary,
            marks: finalMarks,
            dismissedEntries: [],
            reason: reason
        )
        uiState.lastTakeId = takeId

        let summaryPayload = buildSummaryPayload(
            takeId: takeId ?? UUID().uuidString,
            summary: authoritativeSummary,
            marks: finalMarks,
            reason: reason
        )
        uiState.summaryPayload = summaryPayload

        let hasContent = !summaryPayload.ayat.isEmpty || !summaryPayload.marks.isEmpty || !summaryPayload.flags.isEmpty
        if checkMistakesForTake && reason.triggersSummary && hasContent {
            uiState.showSummarySheet = true
        }
    }

    // MARK: - Embedded Tilawa v5 (`@tilawa/core@2.5.1`) Which-Ayah & Practice Pipelines

    private func ensureAndLoadTilawaV5(_ v5: TilawaV5Engine, generation myGen: UInt64) async throws -> Bool {
        if modelManager.needsV5Download() {
            let dl = await modelManager.ensureV5Models()
            guard bootGeneration == myGen, !Task.isCancelled else { return false }
            if case let .failure(error) = dl {
                throw error
            }
        }
        let tier = modelManager.v5Tier
        let modelURL = modelManager.fileURL(for: tier.acousticArtifact)
        let verifierURL = modelManager.fileURL(for: .tilawaV5Verifier)
        let referenceURL = modelManager.fileURL(for: .tilawaV5Reference)
        let threads = max(1, min(config.intraOpThreads, 2))
        try await v5.load(
            tier: tier,
            modelURL: modelURL,
            verifierURL: verifierURL,
            referenceURL: referenceURL,
            intraOpThreads: threads
        )
        return bootGeneration == myGen && !Task.isCancelled
    }

    private func bootTilawaV5WhichAyah(v5: TilawaV5Engine, generation myGen: UInt64) async {
        if modelManager.needsV5Download() {
            identifyState.status = .downloading
        }
        do {
            let ok = try await ensureAndLoadTilawaV5(v5, generation: myGen)
            guard ok else { return }
        } catch {
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            Self.logger.error("Tilawa v5 Which-Ayah download/load failed: \(error.localizedDescription, privacy: .public)")
            identifyState.status = .error
            identifyState.errorCode = modelManager.needsV5Download() ? .download : .other
            return
        }

        if !audioCapture.hasPermission() {
            let granted = await audioCapture.requestPermission()
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            guard granted else {
                identifyState.status = .error
                identifyState.errorCode = .permission
                return
            }
        }

        identifyState.status = .loading
        v5LastSpeechAtMs = 0
        v5HeardSpeech = false
        do {
            try await v5.startFreeRecitation(pronunciationClasses: nil) { [weak self] event in
                Task { @MainActor [weak self] in
                    self?.handleTilawaV5IdentifyEvent(event, generation: myGen)
                }
            }
        } catch {
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            identifyState.status = .error
            identifyState.errorCode = .other
            return
        }

        guard bootGeneration == myGen, !Task.isCancelled else {
            await v5.endSession()
            return
        }

        if let coord = audioSessionCoordinator, let appEngine {
            _ = try? coord.setMicActive(true, engine: appEngine)
        }

        do {
            activeMode = .identify
            sessionStartedAtMs = Self.currentUnixMs()
            captureState.resetSessionClock()
            sessionMonotonicStartNs = DispatchTime.now().uptimeNanoseconds
            v5ActiveFlag.set(true)
            captureState.setMode(.identify, isHeld: false)
            try audioCapture.startCapture(
                onChunkLe: { [weak self] pcmLe in
                    self?.handleIncomingPcmLe(pcmLe)
                },
                onEvent: { [weak self] event in
                    Task { @MainActor [weak self] in
                        self?.handleAudioCaptureEvent(event)
                    }
                }
            )
            identifyState.status = .listening
            identifyState.micOn = true
            startIdentifyTimeoutTimer()
        } catch {
            v5ActiveFlag.set(false)
            activeMode = .none
            captureState.setMode(.none, isHeld: false)
            await v5.endSession()
            if let coord = audioSessionCoordinator, let appEngine {
                _ = try? coord.setMicActive(false, engine: appEngine)
            }
            guard bootGeneration == myGen else { return }
            identifyState.status = .error
            if let capErr = error as? HifzAudioCaptureError, case .permissionDenied = capErr {
                identifyState.errorCode = .permission
            } else {
                identifyState.errorCode = .mic
            }
        }
    }

    private func handleTilawaV5IdentifyEvent(_ event: TilawaV5Event, generation myGen: UInt64) {
        guard (bootGeneration == myGen && activeMode == .identify) || isStoppingIdentify else { return }
        guard case let .position(pos) = event,
              pos.state == "locked",
              let best = pos.observed.first
        else { return }

        let surah = UInt16(max(1, best.word.surah))
        let ayah = UInt16(max(1, best.word.ayah))
        let vk = VerseKey(surah: surah, ayah: ayah)
        let totalWords = max(tilawaV5Engine?.wordCount(surah: surah, ayah: ayah) ?? 0, best.word.word1Based)

        if identifyState.match == nil {
            identifyState.match = vk
            identifyTimeoutTask?.cancel()
            identifyTimeoutTask = nil
        }
        identifyState.current = vk
        identifyState.status = .found
        identifyState.candidates = pos.observed.prefix(3).map { cand in
            let s = UInt16(max(1, cand.word.surah))
            let a = UInt16(max(1, cand.word.ayah))
            let total = max(tilawaV5Engine?.wordCount(surah: s, ayah: a) ?? 0, cand.word.word1Based)
            return IdentifyCandidateModel(
                surah: s,
                ayah: a,
                confidence: Float(cand.confidence),
                matchedWords: cand.word.word1Based,
                totalWords: total
            )
        }
        identifyState.wordProgress = IdentifyWordProgressModel(
            surah: surah,
            ayah: ayah,
            wordIndex: best.word.word0Based,
            totalWords: totalWords,
            matchedIndices: Array(0...best.word.word0Based)
        )
    }

    private func finishTilawaV5WhichAyahStopAsync(reason: HifzStopReason) async {
        defer { isStoppingIdentify = false }
        if let v5 = tilawaV5Engine {
            await v5.endSession()
        }
        if let coord = audioSessionCoordinator, let appEngine {
            if reason != .superseded || coord.currentMode == .micCapture {
                _ = try? coord.setMicActive(false, engine: appEngine)
            }
        }
        identifyState.micOn = false
        if identifyState.match == nil {
            if reason == .notFound {
                identifyState.status = .notFound
            } else if reason == .interruption {
                identifyState.status = .error
                identifyState.errorCode = .interrupted
            } else if reason == .micSilent {
                identifyState.status = .error
                identifyState.errorCode = .mic
            } else if identifyState.status != .error {
                identifyState.status = .idle
            }
        } else {
            identifyState.status = .found
        }
    }

    private func bootTilawaV5Practice(
        v5: TilawaV5Engine,
        target: PracticeTargetModel,
        isRetry: Bool,
        generation myGen: UInt64
    ) async {
        if modelManager.needsV5Download() {
            practiceState.status = .downloading
        }
        do {
            let ok = try await ensureAndLoadTilawaV5(v5, generation: myGen)
            guard ok else { return }
        } catch {
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            Self.logger.error("Tilawa v5 Practice download/load failed: \(error.localizedDescription, privacy: .public)")
            practiceState.status = .error
            practiceState.errorCode = modelManager.needsV5Download() ? .download : .other
            return
        }

        if !audioCapture.hasPermission() {
            let granted = await audioCapture.requestPermission()
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            guard granted else {
                practiceState.status = .error
                practiceState.errorCode = .permission
                return
            }
        }

        practiceState.status = .loading
        v5MarkBook.reset()
        v5RecitedAyahOrder.removeAll(keepingCapacity: false)
        v5RecitedAyahSet.removeAll(keepingCapacity: false)
        v5PracticeTarget = target
        v5PracticeAttempt = isRetry ? (v5PracticeAttempt + 1) : 1
        v5PracticeReachedWords.removeAll(keepingCapacity: false)
        v5PracticeGraceArmed = false
        v5LastSpeechAtMs = 0
        v5HeardSpeech = false

        let pronClasses = TilawaV5Pronunciation.enabledClasses(
            tashkeel: uiState.checkTashkeelEnabled,
            tajweed: uiState.checkTajweedEnabled
        )

        do {
            try await v5.startFreeRecitation(pronunciationClasses: pronClasses) { [weak self] event in
                Task { @MainActor [weak self] in
                    self?.handleTilawaV5PracticeEvent(event, generation: myGen)
                }
            }
        } catch {
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            practiceState.status = .error
            practiceState.errorCode = .other
            return
        }

        guard bootGeneration == myGen, !Task.isCancelled else {
            await v5.endSession()
            return
        }

        if let coord = audioSessionCoordinator, let appEngine {
            _ = try? coord.setMicActive(true, engine: appEngine)
        }

        do {
            activeMode = .practice
            sessionStartedAtMs = Self.currentUnixMs()
            captureState.resetSessionClock()
            sessionMonotonicStartNs = DispatchTime.now().uptimeNanoseconds
            v5ActiveFlag.set(true)
            captureState.setMode(.practice, isHeld: false)
            try audioCapture.startCapture(
                onChunkLe: { [weak self] pcmLe in
                    self?.handleIncomingPcmLe(pcmLe)
                },
                onEvent: { [weak self] event in
                    Task { @MainActor [weak self] in
                        self?.handleAudioCaptureEvent(event)
                    }
                }
            )
            practiceState.status = .listening
            practiceState.attempt = max(1, v5PracticeAttempt)
            startPracticeMaxTimer()
        } catch {
            v5ActiveFlag.set(false)
            activeMode = .none
            captureState.setMode(.none, isHeld: false)
            await v5.endSession()
            if let coord = audioSessionCoordinator, let appEngine {
                _ = try? coord.setMicActive(false, engine: appEngine)
            }
            guard bootGeneration == myGen else { return }
            practiceState.status = .error
            if let capErr = error as? HifzAudioCaptureError, case .permissionDenied = capErr {
                practiceState.errorCode = .permission
            } else {
                practiceState.errorCode = .mic
            }
        }
    }

    private func handleTilawaV5PracticeEvent(_ event: TilawaV5Event, generation myGen: UInt64) {
        guard (bootGeneration == myGen && activeMode == .practice) || isStoppingPractice else { return }
        switch event {
        case let .position(pos):
            guard pos.state == "locked", let best = pos.observed.first else { return }
            let surah = UInt16(max(1, best.word.surah))
            let ayah = UInt16(max(1, best.word.ayah))
            let word0 = best.word.word0Based
            let vk = VerseKey(surah: surah, ayah: ayah)
            if v5RecitedAyahSet.insert(vk).inserted {
                v5RecitedAyahOrder.append(vk)
            }
            v5PracticeReachedWords.insert("\(surah):\(ayah):\(word0)")
            _ = v5MarkBook.notePlace(surah: surah, ayah: ayah, word0Based: word0)

            // Arm completion grace timer once the reader reaches the final word of the target range.
            if !v5PracticeGraceArmed,
               let target = v5PracticeTarget,
               let toS = target.toSurah ?? target.fromSurah,
               let toA = target.toAyah ?? target.fromAyah,
               surah == toS, ayah == toA {
                let total = max(1, Int(tilawaV5Engine?.wordCount(surah: toS, ayah: toA) ?? 0))
                if Int(best.word.word1Based) >= total {
                    v5PracticeGraceArmed = true
                    practiceGraceTask?.cancel()
                    practiceGraceTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        guard !Task.isCancelled, let self, self.activeMode == .practice else { return }
                        await self.stopPracticeAsync(reason: .completed)
                    }
                }
            }

        case let .checker(chk):
            let surah = UInt16(max(1, chk.location.surah))
            let ayah = UInt16(max(1, chk.location.ayah))
            let totalWords = max(tilawaV5Engine?.wordCount(surah: surah, ayah: ayah) ?? 0, chk.location.word1Based)
            _ = v5MarkBook.noteMark(
                id: chk.id,
                state: chk.state,
                errorClass: chk.errorClass,
                surah: surah,
                ayah: ayah,
                word0Based: chk.location.word0Based,
                totalWords: totalWords,
                timeMs: UInt64(max(0, chk.timeMs)),
                expected: chk.expected,
                observed: chk.observed
            )
        }
    }

    private func finishTilawaV5PracticeStopAsync(reason: HifzStopReason) async {
        defer { isStoppingPractice = false }
        if let v5 = tilawaV5Engine {
            await v5.endSession()
        }
        if let coord = audioSessionCoordinator, let appEngine {
            if reason != .superseded || coord.currentMode == .micCapture {
                _ = try? coord.setMicActive(false, engine: appEngine)
            }
        }

        let target = v5PracticeTarget
        let fromS = target?.fromSurah
        let fromA = target?.fromAyah
        let toS = target?.toSurah ?? fromS
        let toA = target?.toAyah ?? fromA
        let dismissedKeys = Set(target?.dismissedFlagKeys ?? [])

        func inTarget(_ s: UInt16, _ a: UInt16) -> Bool {
            guard let fs = fromS, let fa = fromA, let ts = toS, let ta = toA else { return true }
            if s < fs || s > ts { return false }
            if s == fs && a < fa { return false }
            if s == ts && a > ta { return false }
            return true
        }

        let marks = v5MarkBook.shownMarks().filter { $0.status == .mistake && inTarget($0.surah, $0.ayah) }
        let flags: [PracticeCorrectionFlagModel] = marks.compactMap { m in
            let corrKind: PracticeCorrectionKind = (m.kind == .missed) ? .possibleOmission : .possibleSubstitution
            let key = "\(m.surah):\(m.ayah):\(m.wordPosition1Based):\(corrKind.rawValue)"
            guard !dismissedKeys.contains(key) else { return nil }
            return PracticeCorrectionFlagModel(
                kind: corrKind,
                shownKind: m.kind.rawValue,
                surah: m.surah,
                ayah: m.ayah,
                word: m.wordPosition1Based,
                totalWords: m.totalWords,
                source: .word,
                key: key
            )
        }

        let recitedAyat = v5RecitedAyahOrder.map { RecitationTakeAyahModel(surah: $0.surah, ayah: $0.ayah) }
        let heardTarget = v5RecitedAyahOrder.contains { inTarget($0.surah, $0.ayah) }
        var totalWords: UInt32 = 0
        if let fs = fromS, let fa = fromA, let ts = toS, let ta = toA, fs == ts {
            for a in fa...ta {
                totalWords += UInt32(tilawaV5Engine?.wordCount(surah: fs, ayah: a) ?? 0)
            }
        }
        let reachedTargetWords = UInt32(v5PracticeReachedWords.filter { key in
            let parts = key.split(separator: ":")
            guard parts.count >= 2, let s = UInt16(parts[0]), let a = UInt16(parts[1]) else { return false }
            return inTarget(s, a)
        }.count)
        let effectiveTotal = max(totalWords, reachedTargetWords)
        let correctWords = effectiveTotal > UInt32(flags.count) ? (effectiveTotal - UInt32(flags.count)) : 0
        let accuracy: Float = effectiveTotal > 0 ? (Float(correctWords) / Float(effectiveTotal)) * 100.0 : 0

        let outcome: PracticeOutcomeKind
        if v5RecitedAyahOrder.isEmpty {
            outcome = .nothing
        } else if !heardTarget {
            outcome = .other
        } else if !flags.isEmpty {
            outcome = .flagged
        } else if effectiveTotal > 0 && reachedTargetWords < effectiveTotal && !v5PracticeGraceArmed {
            outcome = .partial
        } else {
            outcome = .clean
        }

        let summary = PracticeSummaryModel(
            outcome: outcome,
            flags: flags,
            recited: recitedAyat,
            attempt: max(1, v5PracticeAttempt),
            totalWords: effectiveTotal,
            correctWords: correctWords,
            accuracyPercent: accuracy,
            listenedMs: elapsedSessionMs(),
            engineVersion: .v1
        )

        practiceState.verdict = summary
        practiceState.attempt = max(1, summary.attempt)
        practiceState.status = .done

        if let log = recitationLog, !summary.recited.isEmpty {
            let expectedJson: String? = practiceState.target.flatMap { t in
                guard let s = t.fromSurah, let a = t.fromAyah else { return nil }
                return #"{"surah":\#(s),"ayah":\#(a),"ayahEnd":\#(t.toAyah ?? a)}"#
            }
            let takeFlags = summary.flags.map { f in
                RecitationTakeFlagModel(
                    kind: f.kind.rawValue,
                    surah: f.surah,
                    ayah: f.ayah,
                    word: f.word,
                    source: f.source.rawValue
                )
            }
            let record = RecitationTakeRecordModel(
                id: "practice-\(UUID().uuidString)",
                purpose: .practice,
                startedAtMs: sessionStartedAtMs,
                endedAtMs: Self.currentUnixMs(),
                hidden: true,
                stopReason: reason.rawValue,
                expectedJson: expectedJson,
                ayat: summary.recited,
                flags: takeFlags
            )
            _ = try? log.logRecitationTakeV4(record)
            refreshRecitationHistory()
        }
    }

    private nonisolated static func computePcmLevelAndSpeech(_ pcmInt16Le: Data) -> (level: Float, isSpeech: Bool) {
        let count = pcmInt16Le.count / MemoryLayout<Int16>.size
        guard count > 0 else { return (0, false) }
        var sumSq: Double = 0
        pcmInt16Le.withUnsafeBytes { raw in
            let samples = raw.bindMemory(to: Int16.self)
            for i in 0..<count {
                let s = Double(Int16(littleEndian: samples[i])) / 32768.0
                sumSq += s * s
            }
        }
        let rms = sqrt(sumSq / Double(count))
        let level = Float(min(1.0, rms * 6.0))
        return (level, rms >= 0.015)
    }
}

private final class TilawaV5AtomicFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var active: Bool = false

    var isActive: Bool {
        lock.withLock { active }
    }

    func set(_ value: Bool) {
        lock.withLock { active = value }
    }

    func take() -> Bool {
        lock.withLock {
            let prev = active
            active = false
            return prev
        }
    }
}
