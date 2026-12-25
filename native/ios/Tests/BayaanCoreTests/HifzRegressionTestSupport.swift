// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import Foundation
import XCTest

// MARK: - Stubs

struct PageHint: Equatable {
    let hint: VerseKey?
    let pageAyat: [VerseKey]
}

/// An engine whose answers to each decoded chunk are written by the test.
final class ScriptedHifzEngine: HifzEngineBackend, @unchecked Sendable {
    struct Step: Sendable {
        var isLocked = true
        var snapshot: [HifzWordState] = []
        var updates: [HifzWordState] = []
        var marks: [HifzWordMark] = []
        var newMistakes: [HifzMistakeEntry] = []
        var revealed: HifzRevealedThrough?
        var summary = HifzSessionSummary()
        var judgeRequests: [HifzJudgeRequestLe] = []
    }

    private let lock = NSLock()
    private var steps: [Step]
    private var state = Step(isLocked: false)
    private var finalSummary: HifzSessionSummary

    init(steps: [Step] = [], finalSummary: HifzSessionSummary = HifzSessionSummary()) {
        self.steps = steps
        self.finalSummary = finalSummary
    }

    var remainingSteps: Int { lock.withLock { steps.count } }

    /// Marks and words that only the flush of `finishSessionLe` raises.
    var flush = Step()
    var identifySummary = IdentifySummaryModel()
    var practiceSummary = PracticeSummaryModel()
    private var practiceStop: PracticeStopReasonKind?
    private var dismissals: [UInt32] = []
    private var settling = false
    private var statsReads = 0
    private var followReplaced = false

    private var silence: HifzStopReason?
    private var searchLimit: UInt64?
    private var lifecycle = HifzLifecycleState.listening
    private var failedOpen: [UInt32] = []

    /// The words whose checks were closed without a verdict.
    var failedOpenWords: [UInt32] { lock.withLock { failedOpen } }

    /// What the watchdog answers on its next check.
    var watchdogReason: HifzStopReason? {
        get { lock.withLock { silence } }
        set { lock.withLock { silence = newValue } }
    }
    /// Why the next practice audio steps say the take should end.
    var practiceStopReason: PracticeStopReasonKind? {
        get { lock.withLock { practiceStop } }
        set { lock.withLock { practiceStop = newValue } }
    }
    /// The time limit the last Which Ayah search was started with.
    var identifyTimeoutMs: UInt64? { lock.withLock { searchLimit } }

    var dismissedIndices: [UInt32] { lock.withLock { dismissals } }
    var dismissCount: Int { dismissedIndices.count }
    /// While true, a second look is still pending, so a stop with a summary waits for it.
    var isSettling: Bool {
        get { lock.withLock { settling } }
        set { lock.withLock { settling = newValue } }
    }

    func loadReference(path: String) -> Bool { true }
    func loadReference(bytes: Data) -> Bool { true }
    func loadSecondLookAlternatives(json: String) -> UInt32 { 0 }
    func loadFollowerConstants(v1ConstantsJson: String, followerConstantsNplJson: String) -> Bool { true }

    func startFollowSessionV1(
        passageWords: [HifzPassageWord],
        hideText: Bool,
        enableSecondLook: Bool
    ) -> [HifzWordState] {
        lock.withLock {
            followReplaced = false
            let words = passageWords.enumerated().map { index, word in
                HifzWordState(
                    index: index,
                    surah: word.surah,
                    ayah: word.ayah,
                    wordInAyah: word.wordInAyah,
                    arabicText: word.arabicText
                )
            }
            state = Step(isLocked: true, snapshot: words)
            return words
        }
    }

    func startFreeFollowSessionV1(
        hint: VerseKey?,
        pageAyat: [VerseKey],
        hideText: Bool,
        enableSecondLook: Bool,
        checkMistakes: Bool
    ) -> [HifzWordState] {
        lock.withLock {
            checks = checkMistakes
            state = Step(isLocked: false)
            followReplaced = false
            freeStarts.append(PageHint(hint: hint, pageAyat: pageAyat))
        }
        return []
    }

    func isFollowLocked() -> Bool { lock.withLock { state.isLocked } }
    func followSnapshot() -> [HifzWordState] { lock.withLock { state.snapshot } }

    /// What Rust answers for the whole take. `nil` stands for the default, the words on the page.
    var takeOutcomes: [HifzWordState]?
    func takeWordStates() -> [HifzWordState] { takeOutcomes ?? followSnapshot() }

    private var checks: Bool?
    /// Whether the last free take was started with mistake checking.
    var freeTakeChecks: Bool? { lock.withLock { checks } }

    private var hints: [PageHint] = []
    private var freeStarts: [PageHint] = []
    /// The page hints sent during a take, and what each free start got.
    var pageHints: [PageHint] { lock.withLock { hints } }
    var freeStartHints: [PageHint] { lock.withLock { freeStarts } }
    func setPageHint(hint: VerseKey?, pageAyat: [VerseKey]) {
        lock.withLock { hints.append(PageHint(hint: hint, pageAyat: pageAyat)) }
    }

    func feedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe { HifzPcmStepLe(windowCount: 1) }

    func drainTailWindows() -> HifzTailWindows { HifzTailWindows() }

    func feedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> HifzStepDiffLe {
        lock.withLock {
            guard !steps.isEmpty else { return HifzStepDiffLe() }
            state = steps.removeFirst()
            return HifzStepDiffLe(
                wordUpdates: state.updates,
                newMistakes: state.newMistakes,
                judgeRequests: state.judgeRequests,
                summary: state.summary
            )
        }
    }

    func feedRecognizedText(_ arabicText: String) -> HifzStepDiffLe { HifzStepDiffLe() }

    func submitJudgeLogitsStepLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32) -> HifzJudgeStep {
        HifzJudgeStep()
    }

    func submitPaddedJudgeLogitsLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32) -> HifzStepDiffLe {
        HifzStepDiffLe()
    }

    func judgeFailOpenLe(wordIndex: UInt32) -> HifzStepDiffLe {
        lock.withLock { failedOpen.append(wordIndex) }
        return HifzStepDiffLe()
    }
    func tickJudgeTimeoutsLe(elapsedMs: UInt64) -> HifzStepDiffLe { HifzStepDiffLe() }
    func failOpenAllPendingJudgesLe() -> HifzStepDiffLe { HifzStepDiffLe() }
    var judgeStatsReads: Int { lock.withLock { statsReads } }
    func judgeStats() -> HifzJudgeStats {
        lock.withLock {
            statsReads += 1
            return HifzJudgeStats(pendingCount: settling ? 1 : 0)
        }
    }

    func setHideText(_ hidden: Bool) -> [HifzWordState] { [] }
    func peekNextWord() -> [HifzWordState] { [] }
    func peekNextAyah() -> [HifzWordState] { [] }
    func revealedThrough() -> HifzRevealedThrough? { lock.withLock { state.revealed } }
    func isWordRevealed(surah: UInt16, ayah: UInt16, position1Based: UInt16) -> Bool { false }
    // As the live adapter: without a follow session there are no marks and the diff is empty.
    func activeMarks() -> [HifzWordMark] { lock.withLock { followReplaced ? [] : state.marks } }
    func dismissMistake(wordIndex: UInt32) -> HifzStepDiffLe {
        lock.withLock {
            dismissals.append(wordIndex)
            return HifzStepDiffLe(summary: followReplaced ? HifzSessionSummary() : finalSummary)
        }
    }
    func setCurrentMushafPage(_ page: UInt16) {}
    func checkAutoPageTurn(script: MushafScript) -> HifzAutoPageTurn? { nil }
    /// The ayat with the same words, by ayah.
    var twins: [VerseKey: [VerseKey]] = [:]
    func identicalAyatOf(surah: UInt16, ayah: UInt16) -> [VerseKey] {
        twins[VerseKey(surah: surah, ayah: ayah)] ?? []
    }
    func markAtChar(spans: [HifzLineWordCharSpan], charIndex: UInt32, marks: [HifzWordMark]) -> HifzWordMark? { nil }
    func finishSessionLe() -> HifzStepDiffLe {
        lock.withLock {
            state.marks += flush.marks
            return HifzStepDiffLe(wordUpdates: flush.updates, summary: finalSummary)
        }
    }

    func onInterruptionBegan(nowMs: UInt64) -> Bool {
        lock.withLock { lifecycle = .paused }
        return true
    }
    // As the Rust lifecycle: the session ends only when the microphone did not come back.
    func onInterruptionEnded(nowMs: UInt64, micResumed: Bool) -> HifzStopReason? {
        lock.withLock { lifecycle = .listening }
        return micResumed ? nil : .interruption
    }
    func holdSession() -> Bool { true }
    func releaseSession(nowMs: UInt64) -> Bool { true }
    func checkWatchdog(nowMs: UInt64) -> HifzStopReason? { watchdogReason }
    func sessionLifecycleState() -> HifzLifecycleState { lock.withLock { lifecycle } }

    func startIdentifySession(
        hintSurah: UInt16?,
        hintAyah: UInt16?,
        timeoutMs: UInt64,
        engineVersion: TilawaEngineVersion
    ) -> Bool {
        lock.withLock {
            followReplaced = true
            searchLimit = timeoutMs
        }
        return true
    }
    /// What the next Which Ayah audio steps answer.
    var identifyUpdate: IdentifyUpdateModel? {
        get { lock.withLock { identifyAnswer } }
        set { lock.withLock { identifyAnswer = newValue } }
    }
    private var identifyAnswer: IdentifyUpdateModel?
    func identifyFeedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe {
        identifyUpdate == nil ? HifzPcmStepLe() : HifzPcmStepLe(windowCount: 1)
    }
    func identifyDrainTailWindows() -> HifzTailWindows { HifzTailWindows() }
    func identifyFeedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> IdentifyUpdateModel {
        identifyUpdate ?? IdentifyUpdateModel()
    }
    func finishIdentifySession() -> IdentifySummaryModel { identifySummary }

    func startPracticeSession(target: PracticeTargetModel) -> [HifzWordState] {
        lock.withLock { followReplaced = true }
        return [HifzWordState(index: 0, surah: 1, ayah: 1, wordInAyah: 0, arabicText: "")]
    }
    /// What an empty decoder feed brings: news of a word that a pause settled.
    var practicePauseUpdate: PracticeUpdateModel {
        get { lock.withLock { practicePause } }
        set { lock.withLock { practicePause = newValue } }
    }
    private var practicePause = PracticeUpdateModel()

    // As Rust on silence: no window to decode.
    func practiceFeedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe {
        HifzPcmStepLe(shouldStopReason: practiceStopReason)
    }
    func practiceDrainTailWindows() -> HifzTailWindows { HifzTailWindows() }
    func practiceFeedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> PracticeUpdateModel {
        frames == 0 && logitsF32Le.isEmpty && vocab == 38 ? practicePauseUpdate : PracticeUpdateModel()
    }
    func practiceRetryAttempt() -> [HifzWordState] { [] }
    func finishPracticeSession() -> PracticeSummaryModel { practiceSummary }
}

final class StubInference: RecitationInferenceBackend, @unchecked Sendable {
    private let lock = NSLock()
    private let loadDelay: TimeInterval
    private var loaded = false
    private var unloadSeconds: [TimeInterval] = []
    private var warnings = 0
    private var loadedQuestions = 0
    /// While set, a second look does not return.
    var judgeGate: DispatchSemaphore?

    var memoryWarnings: Int { lock.withLock { warnings } }
    /// How often something asked whether a model is loaded, which waits while one loads.
    var loadedReads: Int { lock.withLock { loadedQuestions } }

    private let judgeLoads: Bool

    init(loadDelay: TimeInterval = 0, judgeLoads: Bool = true) {
        self.loadDelay = loadDelay
        self.judgeLoads = judgeLoads
    }

    var isAvailable: Bool { true }
    var isTilawaLoaded: Bool {
        lock.withLock {
            loadedQuestions += 1
            return loaded
        }
    }
    var isJudgeLoaded: Bool { lock.withLock { loaded && judgeLoads } }
    var scheduledUnloads: [TimeInterval] { lock.withLock { unloadSeconds } }

    func loadTilawa(modelURL: URL, config: OnnxInferenceConfig) -> Bool {
        Thread.sleep(forTimeInterval: loadDelay)
        lock.withLock { loaded = true }
        return true
    }

    func resetTilawaStates() {}
    func inferTilawaLe(fbankWindowsLe: Data, windowCount: Int) -> (logitsLe: Data, frames: Int)? { (Data(), 1) }
    func loadJudge(modelURL: URL) -> Bool { judgeLoads }
    func inferJudgeLe(fbankFeaturesLe: Data, frames: Int) -> (logProbsLe: Data, outputFrames: Int)? {
        if let judgeGate {
            judgeGate.wait()
            judgeGate.signal()
        }
        return nil
    }
    func scheduleIdleUnload(afterSeconds seconds: TimeInterval) { lock.withLock { unloadSeconds.append(seconds) } }
    func handleMemoryWarning() { lock.withLock { warnings += 1 } }
    func close() {}
}

final class StubMicrophone: AudioCaptureSource, @unchecked Sendable {
    private let lock = NSLock()
    private var onChunk: (@Sendable (Data) -> Void)?
    private var onEvent: (@Sendable (AudioCaptureEvent) -> Void)?
    private var starts = 0

    var isOpen: Bool { lock.withLock { onChunk != nil } }
    var startCount: Int { lock.withLock { starts } }
    private let isAllowed: Bool

    init(isAllowed: Bool = true) {
        self.isAllowed = isAllowed
    }

    func hasPermission() -> Bool { isAllowed }
    func requestPermission() async -> Bool { isAllowed }

    func startCapture(
        onChunkLe: @escaping @Sendable (Data) -> Void,
        onEvent: @escaping @Sendable (AudioCaptureEvent) -> Void
    ) throws {
        lock.withLock {
            starts += 1
            onChunk = onChunkLe
            self.onEvent = onEvent
        }
    }

    func stopCapture() {
        lock.withLock {
            onChunk = nil
            onEvent = nil
        }
    }

    func emit(_ event: AudioCaptureEvent) {
        let handler = lock.withLock { onEvent }
        handler?(event)
    }

    func hear() {
        let handler = lock.withLock { onChunk }
        handler?(Data([0, 0]))
    }
}

final class StubTakeLog: RecitationLogDataSource, @unchecked Sendable {
    private let lock = NSLock()
    private var saved: [RecitationTakeRecordModel] = []

    private var dismissedWords: [String] = []
    private var dismissedFlags: [String] = []

    var takes: [RecitationTakeRecordModel] { lock.withLock { saved } }
    var wordDismissals: [String] { lock.withLock { dismissedWords } }

    func logRecitationTakeV4(_ take: RecitationTakeRecordModel) throws -> Bool {
        lock.withLock { saved.append(take) }
        return true
    }

    func listRecitationTakes(limit: UInt32, offset: UInt32) throws -> [RecitationTakeSummaryModel] { [] }
    func getRecitationTake(takeId: String) throws -> RecitationTakeRecordModel? { takes.first { $0.id == takeId } }
    func recitationTakesSince(sinceUnixMs: Int64) throws -> [RecitationTakeRecordModel] { takes }
    func getAyahHistory(surah: UInt16, ayah: UInt16, limit: UInt32) throws -> [RecitationAyahHistoryRowModel] { [] }
    func listRecitationMistakes(includeCorrected: Bool, limit: UInt32?) throws -> [RecitationWordResultModel] { [] }
    func getWordResults(surah: UInt16, ayah: UInt16) throws -> [RecitationWordResultModel] { [] }
    func dismissRecitationWord(takeId: String, surah: UInt16, ayah: UInt16, word: UInt16, added: Bool) throws -> Bool {
        lock.withLock { dismissedWords.append("\(takeId) \(surah):\(ayah):\(word)") }
        return true
    }
    func dismissRecitationFlag(_ flag: RecitationShownFlagModel) throws {
        lock.withLock { dismissedFlags.append(flag.key) }
    }
    func listDismissedRecitationFlags() throws -> [String] { lock.withLock { dismissedFlags } }
    func getRecitationAnalyticsSummary(sinceUnixMs: Int64?) throws -> RecitationAnalyticsSummaryModel {
        RecitationAnalyticsSummaryModel()
    }
    func clearRecitationHistory() throws {}
}

/// A download that fails, or one that lasts until it is cancelled.
final class StubDownloader: ArtifactDownloading, @unchecked Sendable {
    private let lock = NSLock()
    private let waits: Bool
    private var calls = 0

    var callCount: Int { lock.withLock { calls } }

    init(waits: Bool = false) {
        self.waits = waits
    }

    func download(
        from remoteURL: URL,
        to destinationPartURL: URL,
        expectedBytes: Int64,
        onProgress: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws {
        lock.withLock { calls += 1 }
        if waits {
            try await Task.sleep(nanoseconds: 30_000_000_000)
        }
        throw URLError(.notConnectedToInternet)
    }
}

// MARK: - Tests

/// What the Hifz regression classes share. Its helpers have everyday names, so they stay out of other tests.
class HifzRegressionTestCase: XCTestCase {
    @MainActor
    struct Rig {
        let controller: IosRecitationController
        let engine: ScriptedHifzEngine
        let microphone: StubMicrophone
        let inference: StubInference
        let log = StubTakeLog()
        private let folder: URL

        init(
            engine: ScriptedHifzEngine = ScriptedHifzEngine(),
            inference: StubInference = StubInference(),
            microphone: StubMicrophone = StubMicrophone(),
            missing: [HifzModelArtifact] = [],
            downloader: StubDownloader? = nil
        ) throws {
            self.engine = engine
            self.inference = inference
            self.microphone = microphone
            folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("hifz-regression-\(UUID().uuidString)", isDirectory: true)
            let models = folder.appendingPathComponent("recitation", isDirectory: true)
            for artifact in HifzModelArtifact.v1BundleArtifacts where !missing.contains(artifact) {
                let file = models.appendingPathComponent(artifact.pathInsideRecitationDir)
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                _ = FileManager.default.createFile(atPath: file.path, contents: nil)
                let handle = try FileHandle(forWritingTo: file)
                try handle.truncate(atOffset: UInt64(artifact.expectedBytes))
                try handle.close()
            }
            controller = IosRecitationController(
                modelManager: TilawaModelManager(
                    documentsDirectory: folder,
                    modelsDirectory: models,
                    downloader: downloader
                ),
                audioCapture: microphone,
                engine: engine,
                inference: inference,
                recitationLog: log
            )
        }

        func cleanUp() {
            try? FileManager.default.removeItem(at: folder)
        }

        func prepareFatihaWord() {
            let word = HifzPassageWord(surah: 1, ayah: 1, wordInAyah: 0, arabicText: "")
            controller.preparePassage(title: "1:1", passageWords: [word])
        }

        func startFatihaTake() async {
            prepareFatihaWord()
            controller.startRecitation()
            await HifzRegressionTestCase.wait { controller.uiState.phase == .listening }
        }
    }

    @MainActor
    static func wait(attempts: Int = 200, until condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<attempts {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    static func word(
        _ surah: UInt16,
        _ ayah: UInt16,
        _ wordInAyah: UInt16,
        _ status: HifzWordStatus
    ) -> HifzWordState {
        HifzWordState(
            index: Int(wordInAyah),
            surah: surah,
            ayah: ayah,
            wordInAyah: wordInAyah,
            arabicText: "",
            status: status
        )
    }

    static func mark(
        _ surah: UInt16,
        _ ayah: UInt16,
        _ word: UInt16,
        _ kind: RecitationMarkKind,
        _ status: RecitationWordMarkStatusKind = .mistake
    ) -> HifzWordMark {
        HifzWordMark(surah: surah, ayah: ayah, word: word, totalWords: 4, kind: kind, status: status)
    }

    static func summary(_ surahs: [UInt16]) -> HifzSessionSummary {
        let ayahs = surahs.map { HifzAyahSummary(surah: $0, ayah: 1, words: 4, correct: 1, mistakes: 0, peeked: 0) }
        return HifzSessionSummary(totalWords: 4 * surahs.count, attempted: surahs.count, ayahs: ayahs)
    }
}
