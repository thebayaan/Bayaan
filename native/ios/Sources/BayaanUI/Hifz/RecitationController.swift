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
    /// The outcome of every word of the take, passages left behind included, once the take is finished.
    func takeWordStates() -> [HifzWordState]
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
    /// The page a running free take is on now, with what `startFreeFollowSessionV1` takes for a page.
    func setPageHint(hint: VerseKey?, pageAyat: [VerseKey])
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

    func takeWordStates() -> [HifzWordState] {
        followSnapshot()
    }

    func setPageHint(hint: VerseKey?, pageAyat: [VerseKey]) {
        _ = hint
        _ = pageAyat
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
    /// Snapshotted `checkMistakesEnabled` for the active/last follow-along take (`origin/develop` `memo.check`).
    public var activeTakeChecksMistakes: Bool = true
    public var mistakeHapticsEnabled: Bool = true
    public var temporaryPractice: Bool = false
    public var words: [HifzWordState] = []
    public var revealedThrough: HifzRevealedThrough? = nil
    /// Marks on single words. The words of an ayah left out whole are not here: see `skippedAyahFlags`.
    public var activeMarks: [HifzWordMark] = []
    /// Ayat left out whole in the active/last take, without the ones the reader dismissed.
    public var skippedAyahFlags: [RecitationShownFlagModel] = []
    /// Every ayah left out whole, dismissed or not: none of its missed words is a mistake of its own.
    public var skippedAyat: Set<VerseKey> = []
    public var isSpeechActive: Bool = false
    public var micLevel: Float = 0
    public var waveformBars: [Float] = Array(repeating: 0, count: HifzUiState.waveformBarCount)
    public var activeBanner: HifzMistakeBanner?
    public var summary: HifzSessionSummary = HifzSessionSummary()
    public var summaryPayload: RecitationSummaryPayload? = nil
    public var lastTakeId: String? = nil
    public var judgeStats: HifzJudgeStats = HifzJudgeStats()
    public var statusText: String = "Tap microphone to recite"
    public var errorMessage: String? = nil {
        didSet { isPermissionError = false }
    }
    /// `errorMessage` says that microphone access is off, which only Settings can change. Set it after
    /// the message.
    public var isPermissionError: Bool = false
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
    /// The search's own timer alone ends it: Rust counts the audio heard, which would cut short the
    /// fresh `identifyTimeoutMs` given after a pause.
    nonisolated static let identifyEngineTimeoutMs = UInt64.max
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
    /// Flags the reader read correctly, in this take or an earlier one, by key.
    private(set) var dismissedFlagKeys: Set<String> = []
    private var liveDismissedMarks: [RecitationMistakeSelection] = []
    private var isStoppingFollowAlong: Bool = false
    private var isStoppingIdentify: Bool = false
    private var isStoppingPractice: Bool = false
    /// The target of the ending practice, for its log entry: a sheet that opens meanwhile resets the state.
    private var endingPracticeTarget: PracticeTargetModel?
    private var isEndingPracticeForgotten: Bool = false
    private var stopWaiters: [CheckedContinuation<Void, Never>] = []
    /// Bayaan's own audio that the current start paused.
    private var audioPausedForStart: PausedAudio?
    private var modelDownloadRevision: UInt64 = 0
    private var checkMistakesForTake: Bool = true
    private var hapticNotifiedMarkIds: Set<String> = []
    /// Told of every mistake vibration, for tests.
    @ObservationIgnored var onMistakeHaptic: (() -> Void)?
    private var watchdogTask: Task<Void, Never>?
    private var practiceGraceTask: Task<Void, Never>?
    private var identifyTimeoutTask: Task<Void, Never>?
    /// How long Which Ayah listens without a match; shorter in tests.
    var identifyListenLimitMs: UInt64 = IosRecitationController.identifyTimeoutMs
    private var practiceMaxTask: Task<Void, Never>?
    private var isMushafOnScreen: Bool = false
    /// Changes when a start that waits for a model download is no longer wanted.
    private var autoStartRevision: UInt64 = 0
    private let transitionCleanup = ControllerTransitionCleanupBox()

    /// Isolated serial queues guaranteeing Tilawa streaming NEVER waits on 2-pass `secondLook` judge inference.
    private nonisolated let pipelineQueue = DispatchQueue(label: "com.bayaan.hifz.pipeline", qos: .userInitiated)
    private nonisolated let judgeQueue = DispatchQueue(label: "com.bayaan.hifz.judge", qos: .utility)
    private nonisolated let secondLookQueue = SecondLookPriorityQueue()
    private nonisolated let captureState = CaptureStateBox()
    private nonisolated let takeWords = HifzTakeWordRecorder()
    private nonisolated let feedStats = RecitationFeedStatsBox()
    private var takeAnalytics: RecitationTakeAnalytics?
    private var identifyAnalytics: RecitationIdentifyAnalytics?
    /// Why the audio coordinator stopped the take, when it did.
    private var coordinatorStopReason: String?
    /// How long the last load of the models took.
    private var modelsLoadMs = 0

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
        if let audioSessionCoordinator {
            transitionCleanup.coordinator = audioSessionCoordinator
            transitionCleanup.token = audioSessionCoordinator.addTransitionListener { [weak self] transition in
                guard let self else { return }
                for case let .stopRecitation(reason) in transition.effects {
                    if self.activeMode == .followAlong {
                        self.coordinatorStopReason = reason
                    }
                    self.stopActiveSessionForSystemReason(.superseded)
                    break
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
                return text(of: .micOff)
            case .invalidHardwareFormat, .converterUnavailable, .engineStartFailed:
                return text(of: .micSilent)
            }
        }
        return RecitationL10n.identifyErrorMessage(
            .other,
            engine: appEngine,
            language: activeLanguage
        )
    }

    private func text(of notice: HifzReaderNotice) -> String {
        localized(notice.key, en: notice.en, ar: notice.ar)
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
        uiState.words = initialWords
        uiState.isLocked = true
        uiState.revealedThrough = nil
        clearMarks()
        uiState.summary = HifzSessionSummary(totalWords: passageWords.count)
        uiState.activeBanner = nil
        uiState.errorMessage = nil
        uiState.showSummarySheet = false
        uiState.isHeld = false
        uiState.statusText = localized(
            en: "Tap microphone to recite",
            ar: "اضغط على الميكروفون للتلاوة"
        )
        resetTakeRecord()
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
        uiState.words = []
        uiState.isLocked = false
        uiState.revealedThrough = nil
        clearMarks()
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
        resetTakeRecord()
    }

    /// Forgets what the last take recorded. A take that is still ending keeps it until it is saved, and
    /// the start waits for that and clears it (`bootFollowAlongSession`).
    private func resetTakeRecord() {
        guard !isStoppingFollowAlong else { return }
        checkMistakesForTake = uiState.checkMistakesEnabled
        // No take is saved yet: a mark dismissed from now on is not one of the last take's.
        uiState.lastTakeId = nil
        liveDismissedMarks.removeAll()
        hapticNotifiedMarkIds.removeAll()
        recordedPeeks.removeAll()
    }

    public func setCurrentMushafPage(_ page: UInt16) {
        activeMushafPage = page
        engine.setCurrentMushafPage(page)
    }

    /// As above, for a page the reader shows. A free take that is loading or running also gets the
    /// page's ayahs when the page changed, so that its next search for the reader's place starts there.
    public func setCurrentMushafPage(_ page: UInt16, pageAyat: () -> [VerseKey]) {
        let isNewPage = page != activeMushafPage
        setCurrentMushafPage(page)
        guard isNewPage, isFreeRecitationMode,
              activeMode == .followAlong || uiState.phase == .loadingEngine
        else { return }
        let ayat = pageAyat()
        guard !ayat.isEmpty else { return }
        freeRecitationHint = ayat.first
        freeRecitationPageAyat = ayat
        // A take that is still loading starts with them.
        if activeMode == .followAlong { sendPageHint() }
    }

    private func sendPageHint() {
        let engineRef = engine
        let hint = freeRecitationHint
        let ayat = freeRecitationPageAyat
        pipelineQueue.async {
            engineRef.setPageHint(hint: hint, pageAyat: ayat)
        }
    }

    public func setCheckMistakesEnabled(_ enabled: Bool) {
        uiState.checkMistakesEnabled = enabled
    }

    public func setMistakeHapticsEnabled(_ enabled: Bool) {
        uiState.mistakeHapticsEnabled = enabled
    }

    public func startRecitation() {
        let myGen = advanceBootGeneration()
        resetAllPendingBootStatesIfNeeded()
        uiState.errorMessage = nil
        let models = modelManager.refresh()
        guard models.isV1BundleReady else {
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
            self.pauseAudioForStart()
            if !self.audioCapture.hasPermission() {
                let granted = await self.audioCapture.requestPermission()
                guard self.bootGeneration == myGen, !Task.isCancelled else { return }
                guard granted else {
                    self.resumeAudioAfterFailedStart()
                    self.uiState.phase = .error
                    self.uiState.lifecycleState = .error
                    self.uiState.errorMessage = self.text(of: .micOff)
                    self.uiState.isPermissionError = true
                    BayaanAnalytics.track(.recitationTrackingError(stage: .permission, errorMessage: "denied"))
                    return
                }
            }
            guard self.bootGeneration == myGen, !Task.isCancelled else { return }
            await self.bootFollowAlongSession(generation: myGen)
        }
    }

    private func bootFollowAlongSession(generation myGen: UInt64) async {
        guard bootGeneration == myGen, !Task.isCancelled else { return }
        await waitForStopInProgress()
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
        uiState.activeTakeChecksMistakes = checkMistakes

        let modelWasLoaded = inference.isTilawaLoaded
        let loadResult = await ensureOfflineModelsLoadedIntoEngine(loadJudge: checkMistakes)
        guard bootGeneration == myGen, !Task.isCancelled else { return }
        guard loadResult.ready else {
            resumeAudioAfterFailedStart()
            uiState.phase = .error
            uiState.lifecycleState = .error
            uiState.errorMessage = localizedModelLoadErrorMessage(detail: loadResult.errorDetail)
            let detail = RecitationAnalytics.errorText(loadResult.errorDetail ?? "unknown")
            BayaanAnalytics.track(.recitationTrackingError(stage: .modelLoad, errorMessage: detail))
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
        // Without the judge most marks would be false, so the take follows without checking.
        checkMistakesForTake = judgeLoaded
        uiState.activeTakeChecksMistakes = judgeLoaded
        let engineRef = engine
        let stateBox = captureState
        let takeWordsRef = takeWords

        let (initialSnapshot, startedLocked, startedOk): ([HifzWordState], Bool, Bool) = await withCheckedContinuation { continuation in
            pipelineQueue.async {
                guard stateBox.currentBootGeneration() == myGen else {
                    continuation.resume(returning: ([], false, false))
                    return
                }
                if let currentPageSnap {
                    engineRef.setCurrentMushafPage(currentPageSnap)
                }
                takeWordsRef.reset(isTextHidden: hideText)
                let snapshot: [HifzWordState]
                let locked: Bool
                let ok: Bool
                if freeMode {
                    snapshot = engineRef.startFreeFollowSessionV1(
                        hint: freeHint,
                        pageAyat: freePageAyat,
                        hideText: hideText,
                        enableSecondLook: judgeLoaded,
                        checkMistakes: judgeLoaded
                    )
                    locked = engineRef.isFollowLocked()
                    ok = true
                } else {
                    snapshot = engineRef.startFollowSessionV1(
                        passageWords: passage,
                        hideText: hideText,
                        enableSecondLook: judgeLoaded,
                        checkMistakes: judgeLoaded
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
            BayaanAnalytics.track(.recitationTrackingError(stage: .mic, errorMessage: "empty word snapshot"))
            resumeAudioAfterFailedStart()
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
        uiState.summary = HifzSessionSummary(totalWords: initialSnapshot.count)
        uiState.lastTakeId = nil
        liveDismissedMarks.removeAll()
        clearMarks()
        if startedLocked {
            let sanitizedInitial = suppressPreLockCurrentIfNeeded(initialSnapshot, revealedThrough: initialRevealed)
            uiState.words = mergeWordStates(current: uiState.words, updates: sanitizedInitial)
        } else {
            uiState.words = []
        }
        uiState.revealedThrough = initialRevealed
        uiState.isJudgeEnabled = judgeLoaded
        recordedPeeks.removeAll()
        dismissedFlagKeys = Set((try? recitationLog?.listDismissedRecitationFlags()) ?? [])
        hapticNotifiedMarkIds.removeAll()
        publishMarks(engine.activeMarks())

        // Lock Hierarchy Invariant (`FFI_SPEC.md` §1.4 Rule 7):
        // Call `setMicActive(true)` strictly outside any `FfiHifzEngine` call.
        if let coord = audioSessionCoordinator, let appEngine {
            _ = try? coord.setMicActive(true, engine: appEngine)
        }

        do {
            activeMode = .followAlong
            // The page changed while the session was starting.
            if freeMode && freeRecitationPageAyat != freePageAyat { sendPageHint() }
            sessionStartedAtMs = Self.currentUnixMs()
            captureState.resetSessionClock()
            sessionMonotonicStartNs = DispatchTime.now().uptimeNanoseconds
            captureState.setMode(.followAlong, isHeld: false)
            secondLookQueue.activate()
            feedStats.reset()
            coordinatorStopReason = nil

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
            let take = RecitationTakeAnalytics(
                hintSurahId: (freeMode ? freeHint?.surah : passage.first?.surah).map(Int.init),
                nowMs: Self.currentUnixMs()
            )
            takeAnalytics = take
            BayaanAnalytics.track(take.startedEvent(modelLoaded: modelWasLoaded))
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
            if case .permissionDenied? = error as? HifzAudioCaptureError {
                uiState.isPermissionError = true
                BayaanAnalytics.track(.recitationTrackingError(stage: .permission, errorMessage: "denied"))
            } else {
                let detail = RecitationAnalytics.errorText(error.localizedDescription)
                BayaanAnalytics.track(.recitationTrackingError(stage: .mic, errorMessage: detail))
            }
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
        defer {
            isStoppingFollowAlong = false
            resumeStopWaiters()
        }

        let take = takeAnalytics
        takeAnalytics = nil
        let stopReason = coordinatorStopReason ?? reason.rawValue
        coordinatorStopReason = nil
        let stoppedAtMs = Self.currentUnixMs()

        let engineRef = engine
        let inferenceRef = inference
        let stateBox = captureState
        let vocab = UInt32(max(1, config.tilawaVocabSize))
        let stopNowMs = captureState.elapsedSessionMs()
        let takeWordsRef = takeWords
        let shouldSettleJudges = checkMistakesForTake && reason.triggersSummary && uiState.isJudgeEnabled
        let endsWithoutSummary = !reason.triggersSummary

        // 1. Drain final ~320–450 ms of speech (`drain_tail_windows`) and call `finishSessionLe()`
        //    serially after queued PCM chunks so final-word suspects are emitted BEFORE failing open!
        //    A take without a summary shows what already waits for its check, and nothing this flush adds.
        let (waitingDiff, shownMistakes, tailDiff, finalDiff): (
            HifzStepDiffLe?, HifzShownMistakes?, HifzStepDiffLe?, HifzStepDiffLe
        ) =
            await withCheckedContinuation { continuation in
                pipelineQueue.async {
                    var waiting: HifzStepDiffLe? = nil
                    var shown: HifzShownMistakes? = nil
                    if endsWithoutSummary {
                        let diff = engineRef.failOpenAllPendingJudgesLe()
                        takeWordsRef.note(diff.wordUpdates)
                        shown = HifzShownMistakes(marks: engineRef.activeMarks())
                        waiting = diff
                    }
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
                    var finished = engineRef.finishSessionLe()
                    if let shown {
                        tDiff = tDiff.map(shown.diff)
                        finished = shown.diff(finished)
                    }
                    takeWordsRef.note((tDiff?.wordUpdates ?? []) + finished.wordUpdates)
                    stateBox.setLockedAnchor(nil)
                    stateBox.clearActiveEngineSession()
                    continuation.resume(returning: (waiting, shown, tDiff, finished))
                }
            }

        if let waitingDiff {
            applyDiff(waitingDiff, emitHaptics: false)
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
                    let pending: HifzStepDiffLe
                    var lastWords = engineRef.followSnapshot()
                    var marks = engineRef.activeMarks()
                    if let shownMistakes {
                        pending = HifzStepDiffLe()
                        lastWords = shownMistakes.words(lastWords)
                        marks = shownMistakes.marks(marks)
                    } else {
                        pending = engineRef.failOpenAllPendingJudgesLe()
                        lastWords = pending.wordUpdates + engineRef.followSnapshot()
                        marks = engineRef.activeMarks()
                    }
                    takeWordsRef.note(lastWords)
                    let takeStates = engineRef.takeWordStates()
                    takeWordsRef.settle(shownMistakes?.words(takeStates) ?? takeStates)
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

        if shownMistakes == nil {
            applyDiff(pendingDiff, emitHaptics: false)
        }
        let authoritativeSummary = pendingDiff.summary.totalWords > 0 ? pendingDiff.summary : finalDiff.summary
        uiState.summary = authoritativeSummary
        publishMarks(finalMarks)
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
        if let notice = HifzReaderNotice.afterStop(reason) {
            uiState.errorMessage = text(of: notice)
        }
        if let take {
            let judged = takeWords.current().entries.filter { $0.value.status == .revealed || $0.value.status == .mistake }
            BayaanAnalytics.track(take.stopped(
                reason: stopReason,
                ayatRecited: Set(judged.keys.map { VerseKey(surah: $0.surah, ayah: $0.ayah) }).count,
                stats: feedStats.current(),
                loadMs: modelsLoadMs,
                nowMs: stoppedAtMs
            ))
        }
    }

    // MARK: - Single `recitationHideText` Toggle, Peeks, Hold/Release & Mark Dismissal

    public func setHideText(_ hidden: Bool) {
        uiState.hideText = hidden
        takeWords.setTextHidden(hidden)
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
        let wasLocked = uiState.isLocked
        let previousRevealed = uiState.revealedThrough
        let updates = engine.peekNextWord()
        let nowLocked = engine.isFollowLocked()
        if !wasLocked && nowLocked {
            let fullSnap = engine.followSnapshot()
            let rawWords = fullSnap.isEmpty ? updates : fullSnap
            uiState.isLocked = true
            uiState.words = rawWords
            takeWords.note(rawWords)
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
        let wasLocked = uiState.isLocked
        let previousRevealed = uiState.revealedThrough
        let updates = engine.peekNextAyah()
        let nowLocked = engine.isFollowLocked()
        if !wasLocked && nowLocked {
            let fullSnap = engine.followSnapshot()
            let rawWords = fullSnap.isEmpty ? updates : fullSnap
            uiState.isLocked = true
            uiState.words = rawWords
            takeWords.note(rawWords)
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
        let held = engine.holdSession()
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
        let nowMs = elapsedSessionMs()
        _ = engine.releaseSession(nowMs: nowMs)
        captureState.setHeld(false)
        uiState.isHeld = false
        guard activeMode == .followAlong else { return }
        // A call or alarm that came during the hold still has the microphone.
        if engine.sessionLifecycleState() == .paused {
            showFollowAlongInterrupted()
        } else {
            uiState.phase = .listening
            uiState.lifecycleState = .listening
            uiState.statusText = localized(
                "sheets:whichAyah.listening",
                en: "Listening…",
                ar: "جارٍ الاستماع…"
            )
        }
    }

    private func showFollowAlongInterrupted() {
        uiState.phase = .paused
        uiState.lifecycleState = .paused
        uiState.statusText = localized(
            "reader:recitation.paused",
            en: "Paused until the call or audio ends…",
            ar: "متوقف مؤقتًا حتى ينتهي الاتصال أو الصوت…"
        )
    }

    /// Dismisses a word mark ("I read it correctly"), as `dismissRecitationMark` in
    /// `services/recitation/RecitationTrackingService.ts`.
    /// 1. Removes the mark from the page and the word state; the word stays unmarked for the take.
    /// 2. Dismisses it inside the Rust engine while the follow-along take is live.
    /// 3. A running take saves the dismissal with itself. After it, the saved take's row is rewritten
    ///    (`PRIMARY KEY (take_id, surah, ayah, word, added)`, `added: (mark.kind == .added)`).
    public func dismissRecitationMark(_ mark: RecitationMistakeSelection) {
        let isTakeRunning = activeMode == .followAlong || isStoppingFollowAlong
        // A mark that names a take other than the one on the page (a take in the history, or the last
        // one while a new one runs) only rewrites that take.
        if let savedTakeId = mark.takeId, isTakeRunning || savedTakeId != uiState.summaryPayload?.id {
            removeFromSummary(mark, takeId: savedTakeId)
            saveDismissal(of: mark, takeId: savedTakeId)
            return
        }
        if !isMarkDismissed(
            surah: mark.surah, ayah: mark.ayah, wordPosition: mark.wordPosition, added: mark.isAddedMark
        ) {
            liveDismissedMarks.append(mark)
        }
        let dismissed = uiState.activeMarks.filter {
            $0.surah == mark.surah
                && $0.ayah == mark.ayah
                && $0.wordPosition1Based == mark.wordPosition
                && ($0.kind == .added) == mark.isAddedMark
        }
        uiState.activeMarks.removeAll { dismissed.contains($0) }

        // The engine holds the follow-along take only until another session starts, and a take that
        // has ended only loses this one mark.
        let engineWords = activeMode == .followAlong ? engineWordIndices(of: mark, marked: dismissed) : []
        if !engineWords.isEmpty {
            for index in engineWords {
                let diff = engine.dismissMistake(wordIndex: UInt32(index), added: mark.isAddedMark)
                applyDiff(diff, emitHaptics: false)
            }
            publishMarks(engine.activeMarks())
        }
        uiState.words = unmarked(uiState.words)
        if isTakeRunning { return }

        if let payload = uiState.summaryPayload {
            removeFromSummary(mark, takeId: payload.id)
        }
        if let takeId = mark.takeId ?? uiState.lastTakeId {
            saveDismissal(of: mark, takeId: takeId)
        }
    }

    /// The engine's words that hold a dismissed mark. Two of them can be one mushaf word, so the
    /// mushaf position alone does not say which.
    private func engineWordIndices(of mark: RecitationMistakeSelection, marked: [HifzWordMark]) -> [Int] {
        let words = uiState.words.filter { $0.surah == mark.surah && $0.ayah == mark.ayah }
        let markedWords = Set(marked.map(\.word))
        let indices = words.filter { markedWords.contains($0.wordInAyah) }.map(\.index)
        if !indices.isEmpty { return indices }
        let byPosition = mark.wordIndex ?? words.first { $0.wordPosition1Based == mark.wordPosition }?.index
        return byPosition.map { [$0] } ?? []
    }

    /// Takes the mark's row out of the summary, when the summary is the one of `takeId`.
    private func removeFromSummary(_ mark: RecitationMistakeSelection, takeId: String) {
        guard let payload = uiState.summaryPayload, payload.id == takeId else { return }
        let remainingMarks = payload.marks.filter {
            !($0.surah == mark.surah
                && $0.ayah == mark.ayah
                && $0.wordPosition1Based == mark.wordPosition
                && ($0.kind == .added) == mark.isAddedMark)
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

    private func saveDismissal(of mark: RecitationMistakeSelection, takeId: String) {
        guard let log = recitationLog else { return }
        _ = try? log.dismissRecitationWord(
            takeId: takeId,
            surah: mark.surah,
            ayah: mark.ayah,
            word: mark.wordPosition,
            added: mark.isAddedMark
        )
        refreshRecitationHistory()
    }

    /// Whether the reader read this word correctly in this take. It then stays unmarked, whatever kind
    /// of mistake the engine hears there next (`noteV1Message` in `services/recitation/v1/session.ts`).
    private func isMarkDismissed(surah: UInt16, ayah: UInt16, wordPosition: UInt16, added: Bool) -> Bool {
        liveDismissedMarks.contains {
            $0.surah == surah && $0.ayah == ayah && $0.wordPosition == wordPosition && $0.isAddedMark == added
        }
    }

    /// Word state without the red of a word the reader read correctly, or of an ayah left out whole:
    /// one flag on the ayah stands for those words.
    private func unmarked(_ words: [HifzWordState]) -> [HifzWordState] {
        guard !liveDismissedMarks.isEmpty || !uiState.skippedAyat.isEmpty else { return words }
        return words.map { word -> HifzWordState in
            guard word.status == .mistake || word.status == .skipped else { return word }
            let isLeftOut = word.status == .skipped
                && uiState.skippedAyat.contains(VerseKey(surah: word.surah, ayah: word.ayah))
            guard isLeftOut || isMarkDismissed(
                surah: word.surah, ayah: word.ayah, wordPosition: word.wordPosition1Based, added: false
            ) else { return word }
            var plain = word
            plain.status = .revealed
            return plain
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
        dismissedFlagKeys.insert(flag.key)
        uiState.skippedAyahFlags.removeAll { $0.key == flag.key }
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
        takeWords.note(diff.wordUpdates)
        applyDiff(diff, emitHaptics: true)
        publishMarks(engine.activeMarks())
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
        cancelPendingAutoStart()
        uiState.showModelDownloadSheet = false
        if uiState.phase == .modelsRequired {
            uiState.phase = .idle
            uiState.statusText = modelManager.state.isV1BundleReady
                ? localized(en: "Tap microphone to recite", ar: "اضغط على الميكروفون للتلاوة")
                : localized(en: "Offline model required", ar: "النموذج دون اتصال مطلوب")
        }
    }

    /// Forgets a start that waits for a model download, so the microphone never opens after the reader
    /// has left the sheet, the Mushaf or the app. The download itself goes on
    /// (`services/recitation/sessionRunner.ts::startSession`).
    public func cancelPendingAutoStart() {
        autoStartRevision &+= 1
    }

    /// With `autoStartAfter`, `onSuccess` is the start and is skipped after `cancelPendingAutoStart()`.
    public func startModelDownload(
        includeJudge: Bool = true,
        autoStartAfter: Bool = false,
        onSuccess: (@MainActor () -> Void)? = nil
    ) {
        let myRevision = autoStartRevision
        modelDownloadRevision &+= 1
        let myDownload = modelDownloadRevision
        uiState.errorMessage = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.uiState.phase = .downloading
            let result = await self.modelManager.ensureModels(includeJudge: includeJudge)
            switch result {
            case .success:
                self.uiState.showModelDownloadSheet = false
                self.uiState.phase = .idle
                self.uiState.statusText = self.localized(
                    en: "Models verified. Tap microphone to recite",
                    ar: "تم التحقق من النماذج. اضغط على الميكروفون للتلاوة"
                )
                guard !autoStartAfter || self.autoStartRevision == myRevision else { return }
                if let onSuccess {
                    onSuccess()
                } else if autoStartAfter && !self.activePassage.isEmpty {
                    self.startRecitation()
                }
            case let .failure(error):
                // A download asked for since then answers for itself.
                guard self.modelDownloadRevision == myDownload else { return }
                guard !TilawaDownloadError.isCancellation(error) else {
                    if self.uiState.phase == .downloading {
                        self.uiState.phase = .idle
                    }
                    return
                }
                self.uiState.phase = .error
                self.uiState.errorMessage = self.localizedModelDownloadErrorMessage(error)
                // Only the download a take waits for is that take's error.
                if autoStartAfter {
                    let detail = RecitationAnalytics.errorText(error.localizedDescription)
                    BayaanAnalytics.track(.recitationTrackingError(stage: .download, errorMessage: detail))
                }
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
            await waitForStopInProgress()
            guard activeMode == .none else { break }
            audioCapture.stopCapture()
            captureState.setMode(.none, isHeld: false)
            _ = secondLookQueue.deactivate()
        }
        await drainWorkerQueuesAsync()
    }

    /// Waits for a session that is still ending, so that it cannot close the microphone or overwrite the
    /// state of the next one (`services/recitation/sessionRunner.ts::settle`).
    private func waitForStopInProgress() async {
        while isStoppingFollowAlong || isStoppingIdentify || isStoppingPractice {
            await withCheckedContinuation { stopWaiters.append($0) }
        }
    }

    private func resumeStopWaiters() {
        let waiters = stopWaiters
        stopWaiters = []
        waiters.forEach { $0.resume() }
    }

    private struct PausedAudio {
        let source: AudioSourceKind
        let trackId: String?
    }

    /// Pauses Bayaan's own audio before the permission prompt and the model load, which can take a while
    /// (`services/recitation/sessionRunner.ts::pauseQuranAudio`).
    private func pauseAudioForStart() {
        audioPausedForStart = nil
        guard let coord = audioSessionCoordinator, let appEngine,
              let now = try? appEngine.audioUnifiedSnapshotM4()
        else { return }
        let playback = now.playbackState
        let isRunning = [.playing, .buffering, .loading].contains(playback.status)
        let isMushafRunning = now.mushafState.active && !now.mushafState.paused
        guard isRunning || isMushafRunning,
              let paused = try? appEngine.audioUnifiedDispatchM4(command: .pause)
        else { return }
        coord.applyOwnedEffects(from: paused)
        // Verse audio of the mushaf stays paused, as in RN.
        if isRunning, !isMushafRunning, let source = playback.activeSource, source != .mushaf {
            audioPausedForStart = PausedAudio(source: source, trackId: playback.currentTrack?.id)
        }
    }

    /// Plays on after a start that failed before the microphone opened, if nothing else changed the audio.
    private func resumeAudioAfterFailedStart() {
        guard let paused = audioPausedForStart else { return }
        audioPausedForStart = nil
        guard let coord = audioSessionCoordinator, let appEngine,
              let now = try? appEngine.audioUnifiedSnapshotM4(),
              now.playbackState.status == .paused,
              now.playbackState.activeSource == paused.source,
              now.playbackState.currentTrack?.id == paused.trackId,
              let resumed = try? appEngine.audioUnifiedDispatchM4(command: .play)
        else { return }
        coord.applyOwnedEffects(from: resumed)
    }

    /// Downloads what Which Ayah and practice need. The second look's model, which they do not use,
    /// follows on its own and its failure is only logged (`services/recitation/recitationAssets.ts`).
    private func downloadFollowerModels() async -> Result<Void, Error> {
        let result = await modelManager.ensureModels(includeJudge: false)
        if case .success = result {
            let manager = modelManager
            Task { @MainActor in
                if case let .failure(error) = await manager.ensureModels(includeJudge: true) {
                    Self.logger.error("Second-look model download failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        return result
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
        resetAllPendingBootStatesIfNeeded()
        activeBootTask = Task { @MainActor [weak self] in
            await self?.bootWhichAyahSession(hint: hint, generation: myGen)
        }
    }

    private func bootWhichAyahSession(hint: VerseKey?, generation myGen: UInt64) async {
        guard bootGeneration == myGen, !Task.isCancelled else { return }
        identifyState.status = .loading
        await waitForStopInProgress()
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

        pauseAudioForStart()
        if !audioCapture.hasPermission() {
            let granted = await audioCapture.requestPermission()
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            guard granted else {
                resumeAudioAfterFailedStart()
                identifyState.status = .error
                identifyState.errorCode = .permission
                return
            }
        }

        if modelManager.needsDownload(includeSecondLook: false) {
            identifyState.status = .downloading
            let dl = await downloadFollowerModels()
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            if case let .failure(error) = dl {
                resumeAudioAfterFailedStart()
                guard !TilawaDownloadError.isCancellation(error) else {
                    identifyState.status = .stopped
                    return
                }
                Self.logger.error("Which-Ayah model download failed: \(error.localizedDescription, privacy: .public)")
                identifyState.status = .error
                identifyState.errorCode = .download
                return
            }
        }

        identifyState.status = .loading
        let modelWasLoaded = inference.isTilawaLoaded
        let loadResult = await ensureOfflineModelsLoadedIntoEngine(loadJudge: false)
        guard bootGeneration == myGen, !Task.isCancelled else { return }
        guard loadResult.ready else {
            if let detail = loadResult.errorDetail, !detail.isEmpty {
                Self.logger.error("Which-Ayah offline model load failed: \(detail, privacy: .public)")
            }
            resumeAudioAfterFailedStart()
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
                    timeoutMs: IosRecitationController.identifyEngineTimeoutMs,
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
            resumeAudioAfterFailedStart()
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
            startWatchdogTimer()
            identifyAnalytics = RecitationIdentifyAnalytics(nowMs: Self.currentUnixMs())
            BayaanAnalytics.track(.recitationIdentifyStarted(modelLoaded: modelWasLoaded))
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
        stopWatchdogTimer()
        identifyTimeoutTask?.cancel()
        identifyTimeoutTask = nil
        activeMode = .none
        isStoppingIdentify = true
        captureState.setMode(.none, isHeld: false)
        audioCapture.stopCapture()
        identifyState.micOn = false
    }

    private func finishWhichAyahStopAsync(reason: HifzStopReason) async {
        defer {
            isStoppingIdentify = false
            resumeStopWaiters()
        }

        let run = identifyAnalytics
        identifyAnalytics = nil
        let heardSurahId = identifyState.match.map { Int($0.surah) }
        let stoppedAtMs = Self.currentUnixMs()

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
        // Not logged: the voice may be anyone's, and the history holds what the reader recited.
        if let run {
            BayaanAnalytics.track(run.ended(reason: reason, surahId: heardSurahId, nowMs: stoppedAtMs))
        }
    }

    // MARK: - Targeted Ayah Practice (`PracticeService.ts`)

    public func startPractice(target: PracticeTargetModel) {
        let myGen = advanceBootGeneration()
        resetAllPendingBootStatesIfNeeded()
        activeBootTask = Task { @MainActor [weak self] in
            await self?.bootPracticeSession(target: target, isRetry: false, generation: myGen)
        }
    }

    /// Forgets the last practice. A practice sheet opens on this, not on an earlier target's verdict
    /// (`PracticeService.ts::stopPractice`).
    public func resetPracticeState() {
        guard activeMode != .practice else { return }
        isEndingPracticeForgotten = true
        practiceState = PracticeUiState()
    }

    public func retryPractice() {
        guard let target = practiceState.target else { return }
        let myGen = advanceBootGeneration()
        resetAllPendingBootStatesIfNeeded()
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
        practiceState.status = .loading
        await waitForStopInProgress()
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

        pauseAudioForStart()
        if !audioCapture.hasPermission() {
            let granted = await audioCapture.requestPermission()
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            guard granted else {
                resumeAudioAfterFailedStart()
                practiceState.status = .error
                practiceState.errorCode = .permission
                return
            }
        }

        if modelManager.needsDownload(includeSecondLook: false) {
            practiceState.status = .downloading
            let dl = await downloadFollowerModels()
            guard bootGeneration == myGen, !Task.isCancelled else { return }
            if case let .failure(error) = dl {
                resumeAudioAfterFailedStart()
                guard !TilawaDownloadError.isCancellation(error) else {
                    practiceState.status = .idle
                    return
                }
                Self.logger.error("Practice model download failed: \(error.localizedDescription, privacy: .public)")
                practiceState.status = .error
                practiceState.errorCode = .download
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
            resumeAudioAfterFailedStart()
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
            resumeAudioAfterFailedStart()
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
            startWatchdogTimer()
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
        stopWatchdogTimer()
        practiceGraceTask?.cancel()
        practiceGraceTask = nil
        practiceMaxTask?.cancel()
        practiceMaxTask = nil
        activeMode = .none
        isStoppingPractice = true
        endingPracticeTarget = practiceState.target
        isEndingPracticeForgotten = false
        captureState.setMode(.none, isHeld: false)
        audioCapture.stopCapture()
    }

    private func finishPracticeStopAsync(reason: HifzStopReason) async {
        defer {
            isStoppingPractice = false
            resumeStopWaiters()
        }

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

        if !isEndingPracticeForgotten {
            practiceState.verdict = summary
            practiceState.attempt = max(1, summary.attempt)
            practiceState.status = .done
        }

        // Log every practice take to `RecitationLog` v4 (`purpose: 'practice', hidden: true`).
        if let log = recitationLog, !summary.recited.isEmpty || !summary.flags.isEmpty {
            let expectedJson: String? = endingPracticeTarget.flatMap { t in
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
        // The history rows leave out the flags read correctly before, also with no take run yet.
        dismissedFlagKeys.formUnion((try? log.listDismissedRecitationFlags()) ?? [])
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
        guard activeMode == .none else { return }
        // A stopping take has its last words still to decode, so the models go after it.
        if isStoppingFollowAlong || isStoppingIdentify || isStoppingPractice {
            Task { @MainActor [weak self] in
                await self?.waitForStopInProgress()
                self?.handleMemoryPressure()
            }
            return
        }
        inference.handleMemoryWarning()
    }

    /// Stops the running session, or cancels one that is still starting, and closes the microphone at
    /// once, because no other screen has a control to stop it. Then schedules the shorter 60 s
    /// (`LEAVE_MUSHAF_UNLOAD_MS`) idle unload (`components/mushaf/RecitationMicButton.tsx`).
    ///
    /// A follow-along take that closing the mushaf ends keeps its marks until the next take. One that had
    /// already ended does not show them again (`services/recitation/RecitationTrackingService.ts`).
    public func handleDidLeaveMushaf() {
        isMushafOnScreen = false
        cancelPendingAutoStart()
        let isTakeRunning = activeMode == .followAlong || isStoppingFollowAlong
        stopActiveSessionForSystemReason(.mushafClosed) { [weak self] in
            guard let self, !self.isMushafOnScreen, self.activeMode == .none else { return }
            if !isTakeRunning { self.clearTakeFromPage() }
            self.inference.scheduleIdleUnload(afterSeconds: Self.leaveMushafUnloadSeconds)
        }
    }

    /// Removes what the last take drew. The passage and the saved take stay.
    private func clearTakeFromPage() {
        clearMarks()
        uiState.words = uiState.words.map { word in
            var plain = word
            plain.status = .pending
            return plain
        }
        uiState.revealedThrough = nil
        uiState.activeBanner = nil
    }

    /// Restores the default 300 s idle unload window when returning to the Mushaf screen.
    public func handleDidEnterMushaf() {
        isMushafOnScreen = true
        // Without asking what is loaded: that answer waits for a model that is still loading.
        inference.scheduleIdleUnload(afterSeconds: Self.defaultIdleUnloadSeconds)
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
        cancelPendingAutoStart()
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
        let wasLoaded = inferenceRef.isTilawaLoaded
        let loadStartNs = DispatchTime.now().uptimeNanoseconds

        let result: EngineLoadResult = await Task.detached(priority: .userInitiated) {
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
        if !wasLoaded && result.ready {
            modelsLoadMs = Int((DispatchTime.now().uptimeNanoseconds &- loadStartNs) / 1_000_000)
        }
        return result
    }

    private nonisolated func handleIncomingPcmLe(_ pcmLe: Data) {
        let (mode, isHeld, scriptSnap) = captureState.snapshot()
        guard mode != .none, !isHeld, !pcmLe.isEmpty else { return }

        pipelineQueue.async { [weak self] in
            guard let self else { return }
            let vocab = UInt32(max(1, self.config.tilawaVocabSize))
            let nowMs = self.captureState.elapsedSessionMs()

            switch mode {
            case .followAlong:
                let wasLocked = self.engine.isFollowLocked()
                let prevAnchor = self.captureState.lockedAnchor()
                let feedStartNs = DispatchTime.now().uptimeNanoseconds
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
                self.feedStats.fed(byteCount: pcmLe.count, sinceNanoseconds: feedStartNs)
                self.takeWords.note(step.wordUpdates + (diff?.wordUpdates ?? []))

                let nowLocked = self.engine.isFollowLocked()
                let didJustLock = !wasLocked && nowLocked
                let didLoseLock = wasLocked && !nowLocked
                var didRelocate = false
                var lockedFullSnapshot: [HifzWordState]? = nil

                if didLoseLock {
                    // The queued checks stay: after a basmala the engine still takes their answers.
                    self.captureState.setLockedAnchor(nil)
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

                self.takeWords.note(lockedFullSnapshot ?? [])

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
                        self.uiState.activeBanner = nil
                        // The take keeps what it has so far: the reader only reports the lock lost.
                        self.uiState.revealedThrough = revealed
                        self.publishMarks(marks)
                        if let diff {
                            self.uiState.summary = diff.summary
                        }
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
                        let words = hydratedReplacementWords ?? []
                        if let at = words.first(where: { $0.status == .current }) ?? words.first,
                           let event = self.takeAnalytics?.locked(
                               surahId: Int(at.surah), ayah: Int(at.ayah), nowMs: Self.currentUnixMs()
                           ) {
                            BayaanAnalytics.track(event)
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
                    }
                    if self.uiState.revealedThrough != revealed {
                        self.uiState.revealedThrough = revealed
                    }
                    self.publishMarks(marks)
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
                if step.windowCount > 0,
                   self.inference.isTilawaLoaded,
                   let out = self.inference.inferTilawaLe(
                    fbankWindowsLe: step.fbankWindowsF32Le,
                    windowCount: step.windowCount
                   ) {
                    let update = self.engine.practiceFeedCtcLogitsLe(
                        out.logitsLe,
                        frames: UInt32(out.frames),
                        vocab: vocab
                    )
                    Task { @MainActor [weak self] in
                        guard let self, self.activeMode == .practice else { return }
                        self.applyPracticeUpdate(update)
                    }
                } else if step.windowCount == 0 {
                    // A pause can settle the last word without a new window: the empty feed brings that news.
                    let update = self.engine.practiceFeedCtcLogitsLe(Data(), frames: 0, vocab: vocab)
                    if update.completedGraceStarted || update.shouldStopReason != nil {
                        Task { @MainActor [weak self] in
                            guard let self, self.activeMode == .practice else { return }
                            self.applyPracticeUpdate(update)
                        }
                    }
                }
                // Silence decodes no window, so only the audio step can end such a take.
                if let reason = step.shouldStopReason {
                    Task { @MainActor [weak self] in
                        self?.stopPracticeAsTold(reason)
                    }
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
            takeWords.note(diff.wordUpdates)
            let marks = engine.activeMarks()
            let stats = engine.judgeStats()
            Task { @MainActor [weak self] in
                guard let self, self.activeMode == .followAlong else { return }
                self.applyDiff(diff, emitHaptics: true)
                self.publishMarks(marks)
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
                    self.takeWords.note(diff.wordUpdates)
                    Task { @MainActor [weak self] in
                        guard let self, self.activeMode == .followAlong || self.isStoppingFollowAlong else { return }
                        self.applyDiff(diff, emitHaptics: self.activeMode == .followAlong)
                        self.publishMarks(marks)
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
                identifyAnalytics?.matched(nowMs: Self.currentUnixMs())
            }
            let current = update.current ?? placed
            identifyState.current = current
            // Those of the ayah the sheet names, which can be past the one first matched.
            identifyState.twins = update.twins.isEmpty
                ? engine.identicalAyatOf(surah: current.surah, ayah: current.ayah)
                : update.twins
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
            stopPracticeAsTold(reason)
        }
    }

    /// Ends the practice take with the reason the engine gave.
    private func stopPracticeAsTold(_ reason: PracticeStopReasonKind) {
        let mapped: HifzStopReason = switch reason {
        case .completed: .completed
        case .notFound: .notFound
        case .user: .user
        }
        Task { @MainActor [weak self] in
            // Every later chunk says the same, and must not reach a newer session.
            guard let self, self.activeMode == .practice else { return }
            await self.stopPracticeAsync(reason: mapped)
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
                showFollowAlongInterrupted()
            case .identify:
                identifyTimeoutTask?.cancel()
                identifyTimeoutTask = nil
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
                    // The pause took the timer: a search still open listens for the full time again.
                    if identifyState.match == nil && identifyTimeoutTask == nil {
                        startIdentifyTimeoutTimer()
                    }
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

    /// - Parameter onStopped: Runs when the session has ended, or at once when none was running.
    private func stopActiveSessionForSystemReason(
        _ reason: HifzStopReason,
        onStopped: (@MainActor () -> Void)? = nil
    ) {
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
                onStopped?()
            }
        case .identify:
            guard !isStoppingIdentify else { return }
            beginStopIdentifySync()
            Task { @MainActor [weak self] in
                await self?.finishWhichAyahStopAsync(reason: reason)
                onStopped?()
            }
        case .practice:
            guard !isStoppingPractice else { return }
            beginStopPracticeSync()
            Task { @MainActor [weak self] in
                await self?.finishPracticeStopAsync(reason: reason)
                onStopped?()
            }
        case .none:
            onStopped?()
        }
    }

    /// Ends a session of any kind whose microphone went silent, or whose interruption never ended
    /// (`services/recitation/sessionRunner.ts::startWatchdog`).
    private func startWatchdogTimer() {
        stopWatchdogTimer()
        let mode = activeMode
        watchdogTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.watchdogPollNs)
                guard !Task.isCancelled, let self, self.activeMode == mode else { break }
                let nowMs = self.elapsedSessionMs()
                if mode == .followAlong {
                    // Expire any pending 2-pass `secondLook` checks past `CHECK_TIMEOUT_MS = 2000`
                    // and enqueue any overdue deferred checks promoted to `quran-asr-small`.
                    let timeoutDiff = self.engine.tickJudgeTimeoutsLe(elapsedMs: nowMs)
                    self.takeWords.note(timeoutDiff.wordUpdates)
                    for req in timeoutDiff.judgeRequests {
                        self.enqueueSecondLookRequest(req)
                    }
                    if !timeoutDiff.wordUpdates.isEmpty || !timeoutDiff.newMistakes.isEmpty {
                        self.applyDiff(timeoutDiff, emitHaptics: true)
                        self.publishMarks(self.engine.activeMarks())
                    }
                }
                if let reason = self.engine.checkWatchdog(nowMs: nowMs) {
                    self.stopActiveSessionForSystemReason(reason)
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
        let limitMs = identifyListenLimitMs
        identifyTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: limitMs * 1_000_000)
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
        let latestShown = diff.newMistakes.last(where: { entry in
            !entry.dismissed && !isMarkDismissed(
                surah: entry.surah, ayah: entry.ayah,
                wordPosition: entry.wordPosition1Based, added: entry.kind == .added
            )
        })
        if checkMistakesForTake, let latest = latestShown {
            let markId = "\(latest.surah):\(latest.ayah):\(latest.wordPosition1Based):\(latest.kind.toMarkKind.rawValue)"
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
        uiState.summary = diff.summary
    }

    private func triggerMistakeHaptic() {
        onMistakeHaptic?()
        #if os(iOS)
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.warning)
        #endif
    }

    private func filterDismissedMarks(_ marks: [HifzWordMark]) -> [HifzWordMark] {
        marks.filter { m in
            !isMarkDismissed(surah: m.surah, ayah: m.ayah, wordPosition: m.wordPosition1Based, added: m.kind == .added)
        }
    }

    /// Shows the engine's marks: whole ayat left out as flags on the ayah, the rest on their words.
    private func publishMarks(_ marks: [HifzWordMark]) {
        let split = HifzSkippedAyat(splitting: checkMistakesForTake ? marks : [])
        let wordMarks = filterDismissedMarks(split.marks)
        // A corrected word read wrongly again is a new mistake, which vibrates again.
        for mark in wordMarks where mark.status == .corrected {
            hapticNotifiedMarkIds.remove("\(mark.surah):\(mark.ayah):\(mark.wordPosition1Based):\(mark.kind.rawValue)")
        }
        if uiState.activeMarks != wordMarks {
            uiState.activeMarks = wordMarks
        }
        let flags = split.flags.filter { !dismissedFlagKeys.contains($0.key) }
        if uiState.skippedAyahFlags != flags {
            uiState.skippedAyahFlags = flags
        }
        let ayat = split.ayat
        if uiState.skippedAyat != ayat {
            uiState.skippedAyat = ayat
        }
        let shownWords = unmarked(uiState.words)
        if uiState.words != shownWords {
            uiState.words = shownWords
        }
    }

    private func clearMarks() {
        uiState.activeMarks = []
        uiState.skippedAyahFlags = []
        uiState.skippedAyat = []
    }

    private func recitedAyat(in summary: HifzSessionSummary) -> [RecitationTakeAyahModel] {
        let ledger = takeWords.current()
        return summary.ayahs.compactMap { a in
            guard ledger.countsAsRecited(a) else { return nil }
            let conf = a.words > 0 ? Double(a.correct) / Double(a.words) : nil
            return RecitationTakeAyahModel(surah: a.surah, ayah: a.ayah, confidence: conf)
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

        let ayat = recitedAyat(in: finalSummary)
        let flags = uiState.skippedAyahFlags.map(HifzSkippedAyat.takeFlag)
        let ledger = takeWords.current()
        let ledgerRows = ledger.wordRows(
            takeId: takeId,
            marks: marks,
            checkMistakes: checkMistakesForTake,
            skippedAyat: uiState.skippedAyat,
            endedAtMs: endedMs
        )
        let hasWords = !ledgerRows.isEmpty || !marks.isEmpty
        let hasDismissals = !dismissedEntries.isEmpty || !liveDismissedMarks.isEmpty
        guard !ayat.isEmpty || hasWords || !flags.isEmpty || !recordedPeeks.isEmpty || hasDismissals else { return nil }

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
        ledgerRows.forEach(upsertWordRow)
        for m in marks where m.kind == .added {
            upsertWordRow(
                RecitationWordResultModel(
                    takeId: takeId,
                    surah: m.surah,
                    ayah: m.ayah,
                    word: m.wordPosition1Based,
                    result: m.status == .corrected ? .corrected : .mistake,
                    kind: .added,
                    hidden: ledger.hidden(surah: m.surah, ayah: m.ayah, word: m.wordPosition1Based, added: true),
                    atMs: endedMs,
                    added: true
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
                    hidden: ledger.hidden(
                        surah: entry.surah, ayah: entry.ayah,
                        word: entry.wordPosition1Based, added: entry.kind == .added
                    ),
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
                    hidden: ledger.hidden(
                        surah: dismissed.surah, ayah: dismissed.ayah,
                        word: dismissed.wordPosition, added: dismissed.isAddedMark
                    ),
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
            hidden: ledger.startedHidden,
            stopReason: reason.rawValue,
            ayat: ayat,
            flags: flags,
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
        let ayat = recitedAyat(in: summary)
        var summaryMarks: [RecitationSummaryMarkItem] = []
        for m in checkMistakesForTake ? marks : [] {
            let item = RecitationSummaryMarkItem(
                surah: m.surah,
                ayah: m.ayah,
                wordPosition1Based: m.wordPosition1Based,
                kind: m.kind,
                status: m.status,
                takeId: takeId
            )
            // Two of the recogniser's words can be one mushaf word, which gets one row.
            let same = summaryMarks.firstIndex {
                $0.surah == item.surah && $0.ayah == item.ayah
                    && $0.wordPosition1Based == item.wordPosition1Based && $0.kind == item.kind
            }
            if let same {
                if item.status == .mistake { summaryMarks[same] = item }
            } else {
                summaryMarks.append(item)
            }
        }
        // Include non-dismissed mistakeLog items (e.g. self-corrected words) if marks list didn't already cover them.
        // NEVER resurrect live-dismissed marks (`entry.dismissed` or `isMarkDismissed`) as `.corrected`!
        if checkMistakesForTake {
            for entry in summary.mistakeLog {
                guard !entry.dismissed else { continue }
                let pos1 = entry.wordPosition1Based
                let kind = entry.kind.toMarkKind
                guard !isMarkDismissed(
                    surah: entry.surah, ayah: entry.ayah, wordPosition: pos1, added: kind == .added
                ) else { continue }
                // One flag stands for the words of an ayah left out whole.
                let verse = VerseKey(surah: entry.surah, ayah: entry.ayah)
                guard kind != .missed || !uiState.skippedAyat.contains(verse) else { continue }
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
            flags: uiState.skippedAyahFlags,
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
                let fetched = verseWords(of: vk, appEngine: appEngine)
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

    private nonisolated static func verseWords(
        of verseKey: VerseKey,
        appEngine: (any BayaanEngineProtocol)?
    ) -> [String] {
        guard let appEngine else { return [] }
        var text = (try? appEngine.verseArabicText(rewayah: .hafs, verseKey: verseKey)) ?? ""
        if text.isEmpty {
            text = appEngine.wbwForVerse(verseKey: verseKey, language: .en)
                .map(\.textUthmani)
                .joined(separator: " ")
        }
        return HifzWordText.words(of: verseKey, in: text)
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
        if current.isEmpty { return unmarked(updates) }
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
        return unmarked(copy)
    }
}
