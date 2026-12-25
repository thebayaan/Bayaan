// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import Foundation
import XCTest

// MARK: - Stubs

private struct PageHint: Equatable {
    let hint: VerseKey?
    let pageAyat: [VerseKey]
}

/// An engine whose answers to each decoded chunk are written by the test.
private final class ScriptedHifzEngine: HifzEngineBackend, @unchecked Sendable {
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
    func identicalAyatOf(surah: UInt16, ayah: UInt16) -> [VerseKey] { [] }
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
    func identifyFeedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe { HifzPcmStepLe() }
    func identifyDrainTailWindows() -> HifzTailWindows { HifzTailWindows() }
    func identifyFeedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> IdentifyUpdateModel {
        IdentifyUpdateModel()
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

private final class StubInference: RecitationInferenceBackend, @unchecked Sendable {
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

    init(loadDelay: TimeInterval = 0) {
        self.loadDelay = loadDelay
    }

    var isAvailable: Bool { true }
    var isTilawaLoaded: Bool {
        lock.withLock {
            loadedQuestions += 1
            return loaded
        }
    }
    var isJudgeLoaded: Bool { lock.withLock { loaded } }
    var scheduledUnloads: [TimeInterval] { lock.withLock { unloadSeconds } }

    func loadTilawa(modelURL: URL, config: OnnxInferenceConfig) -> Bool {
        Thread.sleep(forTimeInterval: loadDelay)
        lock.withLock { loaded = true }
        return true
    }

    func resetTilawaStates() {}
    func inferTilawaLe(fbankWindowsLe: Data, windowCount: Int) -> (logitsLe: Data, frames: Int)? { (Data(), 1) }
    func loadJudge(modelURL: URL) -> Bool { true }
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

private final class StubMicrophone: AudioCaptureSource, @unchecked Sendable {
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

private final class StubTakeLog: RecitationLogDataSource, @unchecked Sendable {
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
private final class StubDownloader: ArtifactDownloading, @unchecked Sendable {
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

final class HifzRegressionTests: XCTestCase {
    @MainActor
    private struct Rig {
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
            await HifzRegressionTests.wait { controller.uiState.phase == .listening }
        }
    }

    @MainActor
    private static func wait(attempts: Int = 200, until condition: () -> Bool) async {
        for _ in 0..<attempts where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private static func word(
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

    private static func mark(
        _ surah: UInt16,
        _ ayah: UInt16,
        _ word: UInt16,
        _ kind: RecitationMarkKind,
        _ status: RecitationWordMarkStatusKind = .mistake
    ) -> HifzWordMark {
        HifzWordMark(surah: surah, ayah: ayah, word: word, totalWords: 4, kind: kind, status: status)
    }

    private static func summary(_ surahs: [UInt16]) -> HifzSessionSummary {
        let ayahs = surahs.map { HifzAyahSummary(surah: $0, ayah: 1, words: 4, correct: 1, mistakes: 0, peeked: 0) }
        return HifzSessionSummary(totalWords: 4 * surahs.count, attempted: surahs.count, ayahs: ayahs)
    }

    // MARK: Leaving the Mushaf

    @MainActor
    func testLeavingTheMushafStopsARunningTake() async throws {
        let rig = try Rig(engine: ScriptedHifzEngine(finalSummary: Self.summary([1])))
        defer { rig.cleanUp() }
        rig.controller.handleDidEnterMushaf()
        await rig.startFatihaTake()
        XCTAssertTrue(rig.microphone.isOpen)

        rig.controller.handleDidLeaveMushaf()
        XCTAssertFalse(rig.microphone.isOpen, "The microphone closes at once.")
        XCTAssertEqual(rig.controller.activeMode, .none)

        await Self.wait { rig.inference.scheduledUnloads.last == 60 }
        XCTAssertEqual(rig.inference.scheduledUnloads.last, 60)
        XCTAssertFalse(rig.controller.uiState.phase.isTakeActive)
        XCTAssertFalse(rig.controller.uiState.showSummarySheet)
        XCTAssertEqual(rig.log.takes.map(\.stopReason), ["mushaf_closed"])
        XCTAssertFalse(HifzStopReason.mushafClosed.triggersSummary)
    }

    @MainActor
    func testLeavingTheMushafCancelsATakeThatIsStillLoading() async throws {
        let rig = try Rig(inference: StubInference(loadDelay: 0.2))
        defer { rig.cleanUp() }
        rig.prepareFatihaWord()
        rig.controller.startRecitation()
        await Self.wait { rig.controller.uiState.phase == .loadingEngine }
        XCTAssertEqual(rig.controller.uiState.phase, .loadingEngine)

        rig.controller.handleDidLeaveMushaf()
        await Self.pause(0.5)
        XCTAssertEqual(rig.microphone.startCount, 0)
        XCTAssertEqual(rig.controller.uiState.phase, .idle)
        XCTAssertEqual(rig.inference.scheduledUnloads.last, 60)
    }

    @MainActor
    func testLeavingTheMushafStopsWhichAyahAndPractice() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        rig.controller.startWhichAyah()
        await Self.wait { rig.microphone.isOpen }
        XCTAssertEqual(rig.controller.activeMode, .identify)
        rig.controller.handleDidLeaveMushaf()
        XCTAssertFalse(rig.microphone.isOpen)
        XCTAssertEqual(rig.controller.activeMode, .none)
        await Self.wait { rig.inference.scheduledUnloads.last == 60 }

        let target = PracticeTargetModel(fromSurah: 1, fromAyah: 1, toSurah: 1, toAyah: 1, mode: .correction)
        rig.controller.startPractice(target: target)
        await Self.wait { rig.microphone.isOpen }
        XCTAssertEqual(rig.controller.activeMode, .practice)
        rig.controller.handleDidLeaveMushaf()
        XCTAssertFalse(rig.microphone.isOpen)
        XCTAssertEqual(rig.controller.activeMode, .none)
    }

    @MainActor
    func testReturningToTheMushafKeepsTheLongUnloadTime() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        await rig.startFatihaTake()
        rig.controller.handleDidLeaveMushaf()
        rig.controller.handleDidEnterMushaf()
        await Self.wait { rig.controller.uiState.phase == .completed }
        await Self.pause(0.1)
        XCTAssertEqual(rig.inference.scheduledUnloads, [300])
    }

    // MARK: Start after a model download

    @MainActor
    func testADownloadStartsTheTakeOnlyWhileTheReaderWaitsForIt() async throws {
        let cases: [(name: String, leave: @MainActor (IosRecitationController) -> Void, starts: Int)] = [
            ("stayed", { _ in }, 1),
            ("Mushaf closed", { $0.handleDidLeaveMushaf() }, 0),
            ("app in the background", { $0.handleAppDidEnterBackground() }, 0),
            ("sheet closed", { $0.dismissModelDownloadSheet() }, 0),
            ("came back", { $0.handleDidLeaveMushaf(); $0.handleDidEnterMushaf() }, 0),
        ]
        for item in cases {
            let rig = try Rig()
            defer { rig.cleanUp() }
            // The Mushaf passes its start as `onSuccess`.
            var starts = 0
            rig.controller.startModelDownload(autoStartAfter: true) { starts += 1 }
            item.leave(rig.controller)
            if item.starts > 0 { await Self.wait { starts > 0 } } else { await Self.pause(0.1) }
            XCTAssertEqual(starts, item.starts, item.name)

            // Without `onSuccess` the controller starts the prepared passage itself.
            rig.prepareFatihaWord()
            rig.controller.startModelDownload(autoStartAfter: true)
            item.leave(rig.controller)
            if item.starts > 0 { await Self.wait { rig.microphone.isOpen } } else { await Self.pause(0.2) }
            XCTAssertEqual(rig.microphone.startCount, item.starts, item.name)
            await rig.controller.stopAllAsync()
        }
    }

    @MainActor
    func testADownloadWithoutAutoStartStillReportsSuccess() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        var successes = 0
        rig.controller.startModelDownload(autoStartAfter: false) { successes += 1 }
        rig.controller.handleAppDidEnterBackground()
        await Self.wait { successes == 1 }
        XCTAssertEqual(successes, 1)
        XCTAssertEqual(rig.microphone.startCount, 0)
    }

    func testTheConfirmedModelDownloadIsAllowedOnMobileData() {
        let spec = DownloadSpecModel(
            taskId: "tilawa-v1-model",
            kind: .tilawaModel,
            url: "https://example.com/model.onnx",
            partPath: "/tmp/model.onnx.part",
            finalPath: "/tmp/model.onnx",
            relativePath: "recitation/v1/model.onnx",
            expectedBytes: 67_805_289,
            expectedSha256: "ab",
            allowCellular: false,
            metadataJson: "{}"
        )
        let allowed = spec.allowingCellular()
        XCTAssertTrue(allowed.allowCellular)
        XCTAssertEqual(allowed.taskId, spec.taskId)
        XCTAssertEqual(allowed.kind, spec.kind)
        XCTAssertEqual(allowed.url, spec.url)
        XCTAssertEqual(allowed.partPath, spec.partPath)
        XCTAssertEqual(allowed.finalPath, spec.finalPath)
        XCTAssertEqual(allowed.relativePath, spec.relativePath)
        XCTAssertEqual(allowed.expectedBytes, spec.expectedBytes)
        XCTAssertEqual(allowed.expectedSha256, spec.expectedSha256)
        XCTAssertEqual(allowed.metadataJson, spec.metadataJson)
    }

    // MARK: Saved words of a whole take

    @MainActor
    private func recite(_ steps: [ScriptedHifzEngine.Step], surahs: [UInt16]) async throws -> Rig {
        let rig = try Rig(engine: ScriptedHifzEngine(steps: steps, finalSummary: Self.summary(surahs)))
        rig.controller.prepareFreeRecitation(title: "", hint: nil, pageAyat: [])
        rig.controller.startRecitation()
        await Self.wait { rig.controller.uiState.phase == .listening }
        for _ in steps {
            rig.microphone.hear()
        }
        await Self.wait { rig.engine.remainingSteps == 0 }
        await rig.controller.stopFollowAlongAsync(reason: .user)
        return rig
    }

    @MainActor
    func testASavedTakeKeepsTheWordsOfEveryPassage() async throws {
        let ikhlas = [
            Self.word(112, 1, 0, .revealed), Self.word(112, 1, 1, .mistake),
            Self.word(112, 1, 2, .skipped), Self.word(112, 1, 3, .pending),
        ]
        let falaq = [Self.word(113, 1, 0, .revealed), Self.word(113, 1, 1, .current)]
        let marks = [Self.mark(112, 1, 1, .wrong), Self.mark(112, 1, 2, .missed)]
        let rig = try await recite(
            [
                .init(snapshot: ikhlas, updates: ikhlas, marks: marks),
                .init(isLocked: false, marks: marks),
                .init(snapshot: falaq, updates: falaq, marks: marks),
            ],
            surahs: [112, 113]
        )
        defer { rig.cleanUp() }

        let take = try XCTUnwrap(rig.log.takes.first)
        XCTAssertEqual(
            take.words.map { "\($0.surah):\($0.ayah):\($0.word) \($0.result.rawValue) \($0.kind?.rawValue ?? "-")" },
            ["112:1:1 correct -", "112:1:2 mistake wrong", "112:1:3 mistake missed", "113:1:1 correct -"]
        )
        XCTAssertEqual(Set(take.words.map(\.takeId)), [take.id])
        XCTAssertEqual(rig.controller.uiState.summaryPayload?.marks.count, 2)
    }

    @MainActor
    func testATakeThatEndsWithoutALockKeepsItsWords() async throws {
        let words = [Self.word(112, 1, 0, .revealed), Self.word(112, 1, 1, .revealed)]
        let rig = try await recite([.init(snapshot: words, updates: words), .init(isLocked: false)], surahs: [112])
        defer { rig.cleanUp() }
        XCTAssertEqual(rig.log.takes.first?.words.map(\.word), [1, 2])
    }

    @MainActor
    func testANewTakeStartsWithoutTheWordsOfTheLastOne() async throws {
        let words = [Self.word(112, 1, 0, .revealed)]
        let rig = try await recite([.init(snapshot: words, updates: words)], surahs: [112])
        defer { rig.cleanUp() }
        await rig.startFatihaTake()
        await rig.controller.stopFollowAlongAsync(reason: .user)
        XCTAssertEqual(rig.log.takes.map(\.words.count), [1, 0])
    }

    func testTheLedgerKeepsAResultUntilTheWordIsJudgedAgain() {
        var ledger = HifzTakeWordLedger(isTextHidden: true)
        ledger.note([Self.word(2, 1, 0, .revealed), Self.word(2, 1, 1, .current)], atMs: 10)
        ledger.isTextHidden = false
        // The same result in a later snapshot is not a new one.
        ledger.note([Self.word(2, 1, 0, .revealed)], atMs: 20)
        let first = HifzTakeWordLedger.Key(surah: 2, ayah: 1, word: 1)
        XCTAssertEqual(ledger.entries, [first: .init(status: .revealed, hidden: true, atMs: 10)])

        // The reader goes back: the old result stays until the word is judged again.
        ledger.note([Self.word(2, 1, 0, .pending)], atMs: 30)
        XCTAssertEqual(ledger.entries[first]?.status, .revealed)
        ledger.note([Self.word(2, 1, 0, .revealed)], atMs: 40)
        XCTAssertEqual(ledger.entries, [first: .init(status: .revealed, hidden: false, atMs: 40)])
    }

    func testMarksDecideTheSavedResult() {
        var ledger = HifzTakeWordLedger()
        ledger.note([Self.word(2, 1, 0, .revealed), Self.word(2, 1, 1, .mistake)], atMs: 10)
        let marks = [
            Self.mark(2, 1, 0, .missed, .corrected),
            Self.mark(2, 1, 1, .added),
            Self.mark(3, 1, 0, .missed),
        ]
        func rows(checkMistakes: Bool) -> [String] {
            ledger.wordRows(takeId: "t", marks: marks, checkMistakes: checkMistakes, endedAtMs: 99)
                .map { "\($0.surah):\($0.word) \($0.result.rawValue) \($0.kind?.rawValue ?? "-") \($0.atMs)" }
        }
        XCTAssertEqual(
            rows(checkMistakes: true),
            ["2:1 corrected missed 10", "2:2 mistake wrong 10", "3:1 mistake missed 99"]
        )
        XCTAssertEqual(rows(checkMistakes: false), [])
    }

    // MARK: Ayat left out whole

    private static func ayahMarks(_ ayah: UInt16, words: Range<UInt16>) -> [HifzWordMark] {
        words.map { mark(1, ayah, $0, .missed) }
    }

    private static func keys(_ marks: [HifzWordMark]) -> [String] {
        marks.map { "\($0.surah):\($0.ayah):\($0.word) \($0.kind.rawValue)" }
    }

    func testAWholeAyahLeftOutBecomesOneFlag() {
        let oneWordAyah = HifzWordMark(surah: 2, ayah: 1, word: 0, totalWords: 1, kind: .missed, status: .mistake)
        let marks = Self.ayahMarks(2, words: 0..<4)
            + [Self.mark(1, 2, 0, .added)]
            + Self.ayahMarks(3, words: 0..<3)
            + [oneWordAyah]
        let split = HifzSkippedAyat(splitting: marks)
        XCTAssertEqual(split.flags.map(\.key), ["skippedAyah:1:2:0"])
        XCTAssertEqual(split.flags.map(\.parsedKind), [.skippedAyah])
        XCTAssertEqual(
            Self.keys(split.marks),
            ["1:2:0 added", "1:3:0 missed", "1:3:1 missed", "1:3:2 missed", "2:1:0 missed"]
        )

        // The reader went back and recited it: the flag stays, as in `shownV1`.
        let corrected = (0..<4).map { Self.mark(1, 2, UInt16($0), .missed, .corrected) }
        XCTAssertEqual(HifzSkippedAyat(splitting: corrected).flags.map(\.key), ["skippedAyah:1:2:0"])
        XCTAssertEqual(HifzSkippedAyat(splitting: corrected).marks, [])
    }

    /// A free take in which 1:1 has one wrong word and 1:2 was left out whole.
    @MainActor
    private func skipTake(dismissedFlags: [String] = []) async throws -> Rig {
        let words = [
            Self.word(1, 1, 0, .revealed), Self.word(1, 1, 1, .mistake),
            Self.word(1, 2, 0, .skipped), Self.word(1, 2, 1, .skipped),
            Self.word(1, 2, 2, .skipped), Self.word(1, 2, 3, .skipped),
        ].enumerated().map { index, word in
            HifzWordState(
                index: index,
                surah: word.surah,
                ayah: word.ayah,
                wordInAyah: word.wordInAyah,
                arabicText: "",
                status: word.status
            )
        }
        let marks = [Self.mark(1, 1, 1, .wrong)] + Self.ayahMarks(2, words: 0..<4)
        let summary = HifzSessionSummary(
            totalWords: 8,
            attempted: 6,
            ayahs: [
                HifzAyahSummary(surah: 1, ayah: 1, words: 4, correct: 1, mistakes: 1, peeked: 0),
                HifzAyahSummary(surah: 1, ayah: 2, words: 4, correct: 0, mistakes: 4, peeked: 0),
            ]
        )
        let rig = try Rig(engine: ScriptedHifzEngine(
            steps: [.init(snapshot: words, updates: words, marks: marks)],
            finalSummary: summary
        ))
        for key in dismissedFlags {
            let flag = RecitationShownFlagModel(key: key, kind: "skippedAyah", surah: 1, ayah: 2, word: 0)
            try rig.log.dismissRecitationFlag(flag)
        }
        rig.controller.prepareFreeRecitation(title: "", hint: nil, pageAyat: [])
        rig.controller.startRecitation()
        await Self.wait { rig.controller.uiState.phase == .listening }
        rig.microphone.hear()
        await Self.wait { !rig.controller.uiState.activeMarks.isEmpty }
        return rig
    }

    @MainActor
    func testASkippedAyahIsFlaggedLiveInTheSummaryAndInTheSavedTake() async throws {
        let rig = try await skipTake()
        defer { rig.cleanUp() }
        XCTAssertEqual(rig.controller.uiState.skippedAyahFlags.map(\.key), ["skippedAyah:1:2:0"])
        XCTAssertEqual(Self.keys(rig.controller.uiState.activeMarks), ["1:1:1 wrong"])
        XCTAssertEqual(
            rig.controller.uiState.words.map(\.status),
            [.revealed, .mistake, .revealed, .revealed, .revealed, .revealed]
        )

        await rig.controller.stopFollowAlongAsync(reason: .user)
        let payload = try XCTUnwrap(rig.controller.uiState.summaryPayload)
        XCTAssertEqual(payload.flags.map(\.key), ["skippedAyah:1:2:0"])
        XCTAssertEqual(payload.marks.map(\.ayah), [1])
        XCTAssertEqual(payload.ayat.map(\.ayah), [1])
        let take = try XCTUnwrap(rig.log.takes.first)
        XCTAssertEqual(take.flags.map(\.kind), ["possible_skipped_ayah"])
        XCTAssertEqual(take.flags.map(\.ayah), [2])
        XCTAssertEqual(take.ayat.map(\.ayah), [1])
        XCTAssertEqual(take.words.map(\.ayah), [1, 1])

        rig.controller.dismissShownFlag(try XCTUnwrap(payload.flags.first))
        XCTAssertEqual(rig.controller.uiState.skippedAyahFlags, [])
        XCTAssertEqual(rig.controller.uiState.summaryPayload?.flags, [])
    }

    @MainActor
    func testADismissedSkippedAyahIsNotRaisedAgain() async throws {
        let rig = try await skipTake(dismissedFlags: ["skippedAyah:1:2:0"])
        defer { rig.cleanUp() }
        XCTAssertEqual(rig.controller.uiState.skippedAyahFlags, [])
        XCTAssertEqual(Self.keys(rig.controller.uiState.activeMarks), ["1:1:1 wrong"])
        await rig.controller.stopFollowAlongAsync(reason: .user)
        XCTAssertEqual(rig.controller.uiState.summaryPayload?.flags, [])
        XCTAssertEqual(rig.controller.uiState.summaryPayload?.marks.map(\.ayah), [1])
        XCTAssertEqual(rig.log.takes.first?.flags, [])
    }

    // MARK: Word text

    func testWordTextFollowsTheRecogniserCount() {
        // Placeholder letters: a lone pause mark and the ayah number are not words.
        let text = "\u{0627}\u{0628} \u{06D6} \u{062C}\u{062F} \u{06DD}\u{0662}"
        XCTAssertEqual(
            HifzWordText.words(of: VerseKey(surah: 2, ayah: 181), in: text),
            ["\u{0627}\u{0628}", "\u{062C}\u{062F}"]
        )
        // 37:130: the mushaf writes the last word with a space, and the recogniser counts two.
        let split = "\u{0627} \u{0628} \u{062C} \u{062F} \u{06DD}"
        XCTAssertEqual(
            HifzWordText.words(of: VerseKey(surah: 37, ayah: 130), in: split),
            ["\u{0627}", "\u{0628}", "\u{062C} \u{062F}", "\u{062C} \u{062F}"]
        )
    }

    // @ai-start
    // MARK: The verse with one word more for the recogniser than for the mushaf

    func testMarksOnTheSplitVerseSitOnTheMushafWord() {
        let positions = (0..<4).map { Self.mark(37, 130, UInt16($0), .wrong).wordPosition1Based }
        XCTAssertEqual(positions, [1, 2, 3, 3])
        XCTAssertEqual(Self.word(37, 130, 3, .mistake).wordPosition1Based, 3)
        let entry = HifzMistakeEntry(surah: 37, ayah: 130, wordInAyah: 3, index: 3, kind: .wrong, confidence: 1)
        XCTAssertEqual(entry.wordPosition1Based, 3)
        XCTAssertEqual(Self.mark(37, 129, 3, .wrong).wordPosition1Based, 4)
    }

    @MainActor
    func testTwoMarksOnOneMushafWordMakeOneRow() async throws {
        let rig = try Rig(engine: ScriptedHifzEngine(finalSummary: Self.summary([37])))
        defer { rig.cleanUp() }
        await rig.startFatihaTake()
        rig.engine.flush = .init(marks: [Self.mark(37, 130, 2, .wrong), Self.mark(37, 130, 3, .wrong)])
        await rig.controller.stopFollowAlongAsync(reason: .user)
        XCTAssertEqual(rig.controller.uiState.summaryPayload?.marks.map(\.wordPosition1Based), [3])
        XCTAssertEqual(rig.log.takes.first?.words.map(\.word), [3])
    }

    @MainActor
    func testADismissalOnTheSplitVerseReachesTheEngineWordsThatAreMarked() async throws {
        let words = [Self.word(37, 130, 2, .revealed), Self.word(37, 130, 3, .mistake)]
        // The reader names the first of the two engine words at that mushaf position.
        let selection = RecitationMistakeSelection(
            surah: 37, ayah: 130, wordPosition: 3, arabicText: "", kind: .wrong, wordIndex: 2
        )
        for (marked, told) in [([3], [3]), ([2, 3], [2, 3])] as [([UInt16], [UInt32])] {
            let marks = marked.map { Self.mark(37, 130, $0, .wrong) }
            let rig = try Rig(engine: ScriptedHifzEngine(
                steps: [.init(snapshot: words, updates: words, marks: marks)],
                finalSummary: Self.summary([37])
            ))
            defer { rig.cleanUp() }
            rig.controller.prepareFreeRecitation(title: "", hint: nil, pageAyat: [])
            rig.controller.startRecitation()
            await Self.wait { rig.controller.uiState.phase == .listening }
            rig.microphone.hear()
            await Self.wait { rig.controller.uiState.activeMarks.count == marked.count }

            rig.controller.dismissRecitationMark(selection)
            XCTAssertEqual(rig.engine.dismissedIndices, told)
            XCTAssertEqual(rig.controller.uiState.activeMarks, [])
            await rig.controller.stopFollowAlongAsync(reason: .user)
        }
    }

    // MARK: Practice ended by the engine

    @MainActor
    func testASilentPracticeTakeEndsWithoutADecodedWindow() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        let target = PracticeTargetModel(fromSurah: 1, fromAyah: 1, toSurah: 1, toAyah: 1, mode: .correction)
        rig.controller.startPractice(target: target)
        await Self.wait { rig.microphone.isOpen }

        rig.microphone.hear()
        await Self.pause(0.1)
        XCTAssertEqual(rig.controller.activeMode, .practice)

        rig.engine.practiceStopReason = .notFound
        rig.microphone.hear()
        rig.microphone.hear()
        await Self.wait { rig.controller.practiceState.status == .done }
        XCTAssertEqual(rig.controller.practiceState.status, .done)
        XCTAssertEqual(rig.controller.activeMode, .none)
        XCTAssertFalse(rig.microphone.isOpen)
    }

    @MainActor
    func testAWordSettledByAPauseEndsThePracticeTake() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        let target = PracticeTargetModel(fromSurah: 1, fromAyah: 1, toSurah: 1, toAyah: 1, mode: .correction)
        rig.controller.startPractice(target: target)
        await Self.wait { rig.microphone.isOpen }

        rig.engine.practicePauseUpdate = PracticeUpdateModel(shouldStopReason: .completed)
        rig.microphone.hear()
        await Self.wait { rig.controller.practiceState.status == .done }
        XCTAssertEqual(rig.controller.practiceState.status, .done)
        XCTAssertEqual(rig.controller.activeMode, .none)
    }

    // MARK: Marks after the Mushaf closes

    @MainActor
    func testClosingTheMushafClearsTheMarksOfAFinishedTake() async throws {
        let rig = try Rig(engine: ScriptedHifzEngine(finalSummary: Self.summary([1])))
        defer { rig.cleanUp() }
        rig.controller.handleDidEnterMushaf()
        await rig.startFatihaTake()
        rig.engine.flush = .init(updates: [Self.word(1, 1, 0, .mistake)], marks: [Self.mark(1, 1, 0, .wrong)])
        await rig.controller.stopFollowAlongAsync(reason: .user)
        XCTAssertEqual(rig.controller.uiState.activeMarks.count, 1)

        rig.controller.handleDidLeaveMushaf()
        XCTAssertTrue(rig.controller.uiState.activeMarks.isEmpty)
        XCTAssertEqual(rig.controller.uiState.words.map(\.status), [.pending])
        XCTAssertEqual(rig.controller.uiState.summaryPayload?.marks.count, 1, "The summary keeps them.")
    }

    @MainActor
    func testATakeEndedByClosingTheMushafKeepsItsMarks() async throws {
        let step = ScriptedHifzEngine.Step(
            updates: [Self.word(1, 1, 0, .mistake)],
            marks: [Self.mark(1, 1, 0, .wrong)]
        )
        let rig = try Rig(engine: ScriptedHifzEngine(steps: [step], finalSummary: Self.summary([1])))
        defer { rig.cleanUp() }
        rig.controller.handleDidEnterMushaf()
        await rig.startFatihaTake()
        rig.microphone.hear()
        await Self.wait { !rig.controller.uiState.activeMarks.isEmpty }

        rig.controller.handleDidLeaveMushaf()
        await Self.wait { rig.inference.scheduledUnloads.last == 60 }
        XCTAssertEqual(rig.controller.uiState.activeMarks.count, 1)
    }
    // @ai-end

    // MARK: Dismissed marks

    /// A finished free take with two wrong words in 1:1.
    @MainActor
    private func twoMistakeTake(extraSteps: [ScriptedHifzEngine.Step] = []) async throws -> Rig {
        let words = [Self.word(1, 1, 0, .mistake), Self.word(1, 1, 1, .mistake)]
        let marks = [Self.mark(1, 1, 0, .wrong), Self.mark(1, 1, 1, .wrong)]
        let rig = try Rig(engine: ScriptedHifzEngine(
            steps: [.init(snapshot: words, updates: words, marks: marks)] + extraSteps,
            finalSummary: Self.summary([1])
        ))
        rig.controller.prepareFreeRecitation(title: "", hint: nil, pageAyat: [])
        rig.controller.startRecitation()
        await Self.wait { rig.controller.uiState.phase == .listening }
        rig.microphone.hear()
        await Self.wait { rig.controller.uiState.activeMarks.count == 2 }
        await rig.controller.stopFollowAlongAsync(reason: .user)
        return rig
    }

    private static func selection(_ word: UInt16) -> RecitationMistakeSelection {
        RecitationMistakeSelection(surah: 1, ayah: 1, wordPosition: word, arabicText: "", kind: .wrong)
    }

    @MainActor
    func testDismissingAfterPracticeKeepsTheOtherMarksAndTheSummary() async throws {
        let rig = try await twoMistakeTake()
        defer { rig.cleanUp() }
        let target = PracticeTargetModel(fromSurah: 1, fromAyah: 1, toSurah: 1, toAyah: 1, mode: .correction)
        rig.controller.startPractice(target: target)
        await Self.wait { rig.microphone.isOpen }
        await rig.controller.stopPracticeAsync()

        rig.controller.dismissRecitationMark(Self.selection(1))
        XCTAssertEqual(rig.engine.dismissCount, 0)
        XCTAssertEqual(Self.keys(rig.controller.uiState.activeMarks), ["1:1:1 wrong"])
        XCTAssertEqual(rig.controller.uiState.words.map(\.status), [.revealed, .mistake])
        XCTAssertEqual(rig.controller.uiState.summary.attempted, 1)
        XCTAssertEqual(rig.controller.uiState.summaryPayload?.marks.map(\.wordPosition1Based), [2])
        let takeId = try XCTUnwrap(rig.controller.uiState.lastTakeId)
        XCTAssertEqual(rig.log.wordDismissals, ["\(takeId) 1:1:1"])
    }

    @MainActor
    func testDismissingFromTheHistoryLeavesTheTakeOnThePageAlone() async throws {
        let rig = try await twoMistakeTake()
        defer { rig.cleanUp() }
        rig.controller.dismissRecitationMark(RecitationMistakeSelection(
            surah: 1, ayah: 1, wordPosition: 1, arabicText: "", kind: .wrong, takeId: "older"
        ))
        XCTAssertEqual(Self.keys(rig.controller.uiState.activeMarks), ["1:1:0 wrong", "1:1:1 wrong"])
        XCTAssertEqual(rig.controller.uiState.words.map(\.status), [.mistake, .mistake])
        XCTAssertEqual(rig.controller.uiState.summaryPayload?.marks.map(\.wordPosition1Based), [1, 2])
        XCTAssertEqual(rig.log.wordDismissals, ["older 1:1:1"])
    }

    @MainActor
    func testADismissalDuringATakeStaysInThatTakeAndKeepsTheWordUnmarked() async throws {
        let words = [Self.word(1, 1, 0, .mistake)]
        let first = ScriptedHifzEngine.Step(snapshot: words, updates: words, marks: [Self.mark(1, 1, 0, .wrong)])
        // Heard again after the dismissal, this time as left out.
        let skipped = [Self.word(1, 1, 0, .skipped)]
        let again = ScriptedHifzEngine.Step(
            snapshot: skipped,
            updates: skipped,
            marks: [Self.mark(1, 1, 0, .missed)],
            newMistakes: [
                HifzMistakeEntry(surah: 1, ayah: 1, wordInAyah: 0, index: 0, kind: .omitted, confidence: 1),
            ]
        )
        let rig = try await twoMistakeTake(extraSteps: [first, again])
        defer { rig.cleanUp() }
        XCTAssertNotNil(rig.controller.uiState.lastTakeId)

        rig.controller.prepareFreeRecitation(title: "", hint: nil, pageAyat: [])
        XCTAssertNil(rig.controller.uiState.lastTakeId)
        rig.controller.startRecitation()
        await Self.wait { rig.controller.uiState.phase == .listening }
        rig.microphone.hear()
        await Self.wait { !rig.controller.uiState.activeMarks.isEmpty }
        rig.controller.dismissRecitationMark(Self.selection(1))
        XCTAssertEqual(rig.log.wordDismissals, [], "The take before keeps its mistake.")

        rig.microphone.hear()
        await Self.wait { rig.engine.remainingSteps == 0 }
        await Self.pause(0.1)
        XCTAssertEqual(rig.controller.uiState.activeMarks, [])
        XCTAssertEqual(rig.controller.uiState.words.map(\.status), [.revealed])
        XCTAssertNil(rig.controller.uiState.activeBanner)

        await rig.controller.stopFollowAlongAsync(reason: .user)
        XCTAssertEqual(rig.log.takes.last?.words.map(\.result), [.dismissed])
        XCTAssertEqual(rig.log.wordDismissals, [])
    }

    // MARK: A stop that is still settling

    @MainActor
    func testANewSessionWaitsForTheStopInProgress() async throws {
        let rig = try Rig(engine: ScriptedHifzEngine(finalSummary: Self.summary([1])))
        defer { rig.cleanUp() }
        await rig.startFatihaTake()
        rig.engine.isSettling = true
        rig.controller.stopRecitation()
        await Self.wait { rig.controller.activeMode == .none }
        rig.controller.startWhichAyah()
        await Self.pause(0.2)
        XCTAssertEqual(rig.microphone.startCount, 1, "The new session waits.")

        rig.engine.isSettling = false
        await Self.wait { rig.microphone.isOpen }
        XCTAssertEqual(rig.controller.activeMode, .identify)
        XCTAssertEqual(rig.controller.identifyState.status, .listening)
        XCTAssertEqual(rig.log.takes.count, 1, "The first take was saved before.")
        rig.controller.stopWhichAyah()
    }

    // MARK: The outcomes of the whole take

    private static func offPage(
        _ surah: UInt16,
        _ wordInAyah: UInt16,
        _ status: HifzWordStatus
    ) -> HifzWordState {
        HifzWordState(
            index: Int(UInt32.max), surah: surah, ayah: 1, wordInAyah: wordInAyah, arabicText: "", status: status
        )
    }

    private static func rows(_ take: RecitationTakeRecordModel) -> [String] {
        take.words.map {
            "\($0.surah):\($0.ayah):\($0.word) \($0.result.rawValue) \($0.hidden ? "hidden" : "shown")"
        }
    }

    /// A take over two passages, recited with the text hidden until the second one.
    @MainActor
    private func reciteTwoPassages(takeOutcomes: [HifzWordState]) async throws -> Rig {
        let ikhlas = [
            Self.word(112, 1, 0, .revealed), Self.word(112, 1, 1, .mistake), Self.word(112, 1, 2, .mistake),
        ]
        let falaq = [Self.word(113, 1, 0, .revealed), Self.word(113, 1, 1, .current)]
        let marks = [Self.mark(112, 1, 2, .wrong, .corrected)]
        let engine = ScriptedHifzEngine(
            steps: [
                .init(snapshot: ikhlas, updates: ikhlas, marks: marks),
                .init(isLocked: false, marks: marks),
                .init(snapshot: falaq, updates: falaq, marks: marks),
            ],
            finalSummary: Self.summary([112, 113])
        )
        engine.takeOutcomes = takeOutcomes
        let rig = try Rig(engine: engine)
        rig.controller.prepareFreeRecitation(title: "", hint: nil, pageAyat: [], hideText: true)
        rig.controller.startRecitation()
        await Self.wait { rig.controller.uiState.phase == .listening }
        rig.microphone.hear()
        rig.microphone.hear()
        await Self.wait { rig.engine.remainingSteps == 1 }
        rig.controller.setHideText(false)
        rig.microphone.hear()
        await Self.wait { rig.engine.remainingSteps == 0 }
        await rig.controller.stopFollowAlongAsync(reason: .user)
        return rig
    }

    @MainActor
    func testASavedTakeHasTheOutcomesOfTheWholeTake() async throws {
        // A second look cleared word 2, word 3 was read again right, and word 4 came in no update.
        let rig = try await reciteTwoPassages(takeOutcomes: [
            Self.offPage(112, 0, .revealed), Self.offPage(112, 1, .revealed),
            Self.offPage(112, 2, .revealed), Self.offPage(112, 3, .skipped),
            Self.word(113, 1, 0, .revealed),
        ])
        defer { rig.cleanUp() }

        XCTAssertEqual(Self.rows(try XCTUnwrap(rig.log.takes.first)), [
            "112:1:1 correct hidden", "112:1:2 correct hidden", "112:1:3 corrected hidden",
            "112:1:4 mistake shown", "113:1:1 correct shown",
        ])
    }

    @MainActor
    func testAnEmptyAnswerKeepsTheRecordedWords() async throws {
        let rig = try await reciteTwoPassages(takeOutcomes: [])
        defer { rig.cleanUp() }

        XCTAssertEqual(Self.rows(try XCTUnwrap(rig.log.takes.first)), [
            "112:1:1 correct hidden", "112:1:2 mistake hidden", "112:1:3 corrected hidden",
            "113:1:1 correct shown",
        ])
    }

    @MainActor
    func testTheTakesOutcomesAddNothingToAStopWithoutASummary() async throws {
        let engine = ScriptedHifzEngine(finalSummary: Self.summary([1]))
        engine.takeOutcomes = [Self.word(1, 1, 0, .mistake)]
        let rig = try Rig(engine: engine)
        defer { rig.cleanUp() }
        await rig.startFatihaTake()
        await rig.controller.stopFollowAlongAsync(reason: .background)

        XCTAssertEqual(rig.log.takes.flatMap(\.words), [])
    }

    // MARK: The page hint of a free take

    private static let pageThree = [VerseKey(surah: 2, ayah: 6), VerseKey(surah: 2, ayah: 7)]

    @MainActor
    func testAPageChangeInAFreeTakeSendsTheHintOnce() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        rig.controller.setCurrentMushafPage(1) { Self.pageThree }
        rig.controller.prepareFreeRecitation(title: "", hint: nil, pageAyat: [], currentPage: 2)
        rig.controller.startRecitation()
        await Self.wait { rig.controller.uiState.phase == .listening }
        rig.controller.setCurrentMushafPage(2) { Self.pageThree }
        rig.controller.setCurrentMushafPage(3) { Self.pageThree }
        rig.controller.setCurrentMushafPage(3) { Self.pageThree }
        await Self.wait { !rig.engine.pageHints.isEmpty }
        await rig.controller.stopFollowAlongAsync(reason: .user)
        rig.controller.setCurrentMushafPage(4) { Self.pageThree }
        await Self.pause(0.05)

        XCTAssertEqual(rig.engine.pageHints, [PageHint(hint: Self.pageThree.first, pageAyat: Self.pageThree)])
    }

    @MainActor
    func testAPageChangeWhileAFreeTakeLoadsIsWhatItStartsWith() async throws {
        let rig = try Rig(inference: StubInference(loadDelay: 0.3))
        defer { rig.cleanUp() }
        rig.controller.prepareFreeRecitation(title: "", hint: nil, pageAyat: [], currentPage: 2)
        rig.controller.startRecitation()
        await Self.wait { rig.controller.uiState.phase == .loadingEngine }
        rig.controller.setCurrentMushafPage(3) { Self.pageThree }
        await Self.wait { rig.controller.uiState.phase == .listening }

        XCTAssertEqual(rig.engine.freeStartHints, [PageHint(hint: Self.pageThree.first, pageAyat: Self.pageThree)])
        XCTAssertEqual(rig.engine.pageHints, [])
        await rig.controller.stopFollowAlongAsync(reason: .user)
    }

    @MainActor
    func testAPageChangeInAPassageTakeSendsNoHint() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        await rig.startFatihaTake()
        rig.controller.setCurrentMushafPage(3) { Self.pageThree }
        await rig.controller.stopFollowAlongAsync(reason: .user)

        XCTAssertEqual(rig.engine.pageHints, [])
    }

    // MARK: Stops without a summary

    @MainActor
    func testAStopWithoutASummaryLeavesOutWhatItsOwnFlushRaised() async throws {
        for (reason, saved) in [(HifzStopReason.background, 0), (.user, 1)] {
            let rig = try Rig(engine: ScriptedHifzEngine(finalSummary: Self.summary([1])))
            defer { rig.cleanUp() }
            await rig.startFatihaTake()
            rig.engine.flush = .init(updates: [Self.word(1, 1, 0, .mistake)], marks: [Self.mark(1, 1, 0, .wrong)])
            await rig.controller.stopFollowAlongAsync(reason: reason)
            XCTAssertEqual(rig.controller.uiState.activeMarks.count, saved, reason.rawValue)
            let mistakes = rig.log.takes.first?.words.filter { $0.result == .mistake } ?? []
            XCTAssertEqual(mistakes.count, saved, reason.rawValue)
        }
    }

    @MainActor
    func testATakeThatDoesNotCheckSavesItsAyatWithoutWords() async throws {
        let rig = try Rig(engine: ScriptedHifzEngine(finalSummary: Self.summary([1])))
        defer { rig.cleanUp() }
        rig.controller.setCheckMistakesEnabled(false)
        await rig.startFatihaTake()
        await rig.controller.stopFollowAlongAsync(reason: .user)
        XCTAssertEqual(rig.log.takes.first?.words, [])
        XCTAssertEqual(rig.log.takes.first?.ayat.map(\.surah), [1])
    }

    // MARK: Downloads, permission and history

    @MainActor
    func testACancelledDownloadIsNotAFailure() async throws {
        let downloader = StubDownloader(waits: true)
        let rig = try Rig(missing: HifzModelArtifact.v1BundleArtifacts, downloader: downloader)
        defer { rig.cleanUp() }
        rig.controller.startModelDownload(autoStartAfter: true)
        await Self.wait { downloader.callCount == 1 }
        rig.controller.cancelModelDownload()
        await Self.pause(0.2)
        XCTAssertEqual(rig.controller.uiState.phase, .idle)
        XCTAssertNil(rig.controller.uiState.errorMessage)

        rig.controller.startWhichAyah()
        await Self.wait { downloader.callCount == 2 }
        rig.controller.cancelModelDownload()
        await Self.wait { rig.controller.identifyState.status == .stopped }
        XCTAssertEqual(rig.controller.identifyState.status, .stopped)
        XCTAssertNil(rig.controller.identifyState.errorCode)
    }

    @MainActor
    func testWhichAyahAndPracticeDoNotNeedTheSecondLookModel() async throws {
        let downloader = StubDownloader()
        let rig = try Rig(missing: [.secondLookJudge], downloader: downloader)
        defer { rig.cleanUp() }
        rig.controller.startWhichAyah()
        await Self.wait { rig.microphone.isOpen }
        XCTAssertEqual(rig.controller.identifyState.status, .listening)
        await rig.controller.stopWhichAyahAsync()

        let target = PracticeTargetModel(fromSurah: 1, fromAyah: 1, toSurah: 1, toAyah: 1, mode: .correction)
        rig.controller.startPractice(target: target)
        await Self.wait { rig.microphone.isOpen }
        XCTAssertEqual(rig.controller.activeMode, .practice)
        await rig.controller.stopPracticeAsync()
        XCTAssertEqual(downloader.callCount, 0)
    }

    @MainActor
    func testARefusedMicrophoneDownloadsNothing() async throws {
        let downloader = StubDownloader()
        let rig = try Rig(
            microphone: StubMicrophone(isAllowed: false),
            missing: HifzModelArtifact.v1BundleArtifacts,
            downloader: downloader
        )
        defer { rig.cleanUp() }
        rig.controller.startWhichAyah()
        await Self.wait { rig.controller.identifyState.status == .error }
        XCTAssertEqual(rig.controller.identifyState.errorCode, .permission)
        XCTAssertEqual(downloader.callCount, 0)
    }

    @MainActor
    func testWhichAyahIsNotSavedAndAPracticeWithOnlyMistakesIs() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        rig.engine.identifySummary = IdentifySummaryModel(recitedAyat: [RecitationTakeAyahModel(surah: 1, ayah: 1)])
        rig.controller.startWhichAyah()
        await Self.wait { rig.microphone.isOpen }
        await rig.controller.stopWhichAyahAsync()
        XCTAssertEqual(rig.log.takes.count, 0)

        let flag = PracticeCorrectionFlagModel(
            kind: .possibleSubstitution,
            shownKind: "differentWord",
            surah: 1,
            ayah: 1,
            word: 0,
            totalWords: 4,
            source: .word,
            key: "differentWord:1:1:0"
        )
        rig.engine.practiceSummary = PracticeSummaryModel(outcome: .flagged, flags: [flag])
        let target = PracticeTargetModel(fromSurah: 1, fromAyah: 1, toSurah: 1, toAyah: 1, mode: .correction)
        rig.controller.startPractice(target: target)
        await Self.wait { rig.microphone.isOpen }
        await rig.controller.stopPracticeAsync()
        XCTAssertEqual(rig.log.takes.map(\.purpose), [.practice])
    }

    // @ai-start
    // MARK: Stops the reader did not ask for

    func testOnlyASystemStopHasSomethingToSay() {
        XCTAssertEqual(HifzReaderNotice.afterStop(.micSilent), .micSilent)
        XCTAssertEqual(HifzReaderNotice.afterStop(.interruption), .interrupted)
        let quiet: [HifzStopReason] = [
            .user, .completed, .notFound, .background, .superseded, .modelRemoved, .mushafClosed,
        ]
        XCTAssertTrue(quiet.allSatisfy { HifzReaderNotice.afterStop($0) == nil })
    }

    @MainActor
    func testATakeEndedByTheSystemSaysWhy() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        await rig.startFatihaTake()
        await rig.controller.stopFollowAlongAsync()
        XCTAssertNil(rig.controller.uiState.errorMessage, "The reader asked for this stop.")

        await rig.startFatihaTake()
        rig.microphone.emit(.interruptionBegan)
        rig.microphone.emit(.interruptionEnded(shouldResume: false, micResumed: false))
        await Self.wait { rig.controller.uiState.errorMessage != nil }
        XCTAssertEqual(rig.controller.uiState.errorMessage, HifzReaderNotice.interrupted.en)
        XCTAssertEqual(rig.controller.uiState.phase, .completed)
        XCTAssertFalse(rig.controller.uiState.isPermissionError)

        await rig.startFatihaTake()
        XCTAssertNil(rig.controller.uiState.errorMessage)
        rig.microphone.emit(.engineStopped(reason: "test"))
        await Self.wait { rig.controller.uiState.errorMessage != nil }
        XCTAssertEqual(rig.controller.uiState.errorMessage, HifzReaderNotice.micSilent.en)
    }

    @MainActor
    func testARefusedMicrophoneIsMarkedAsSomethingSettingsCanChange() async throws {
        let rig = try Rig(microphone: StubMicrophone(isAllowed: false))
        defer { rig.cleanUp() }
        rig.prepareFatihaWord()
        rig.controller.startRecitation()
        await Self.wait { rig.controller.uiState.phase == .error }
        XCTAssertEqual(rig.controller.uiState.errorMessage, HifzReaderNotice.micOff.en)
        XCTAssertTrue(rig.controller.uiState.isPermissionError)

        rig.prepareFatihaWord()
        XCTAssertNil(rig.controller.uiState.errorMessage)
        XCTAssertFalse(rig.controller.uiState.isPermissionError)
    }

    // MARK: Watchdog and the Which Ayah time limit

    @MainActor
    func testEveryKindOfSessionStopsWhenTheMicrophoneGoesSilent() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        await rig.startFatihaTake()
        rig.engine.watchdogReason = .micSilent
        await Self.wait(attempts: 400) { rig.controller.uiState.errorMessage != nil }
        XCTAssertEqual(rig.controller.uiState.errorMessage, HifzReaderNotice.micSilent.en)

        rig.controller.startWhichAyah()
        await Self.wait(attempts: 400) { rig.controller.identifyState.status == .error }
        XCTAssertEqual(rig.controller.identifyState.errorCode, .mic)
        XCTAssertFalse(rig.microphone.isOpen)

        let target = PracticeTargetModel(fromSurah: 1, fromAyah: 1, toSurah: 1, toAyah: 1, mode: .correction)
        rig.controller.startPractice(target: target)
        await Self.wait(attempts: 400) { rig.controller.practiceState.status == .done }
        XCTAssertEqual(rig.controller.practiceState.status, .done)
        XCTAssertEqual(rig.controller.activeMode, .none)
        XCTAssertFalse(rig.microphone.isOpen)
    }

    @MainActor
    func testWhichAyahsTimeLimitStartsAfreshAfterAnInterruption() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        rig.controller.identifyListenLimitMs = 1_000
        rig.controller.startWhichAyah()
        await Self.wait { rig.microphone.isOpen }
        XCTAssertEqual(rig.engine.identifyTimeoutMs, UInt64.max, "Rust's own limit must not cut the search short.")

        rig.microphone.emit(.interruptionBegan)
        await Self.wait { rig.controller.identifyState.status == .paused }
        await Self.pause(1.4)
        XCTAssertEqual(rig.controller.identifyState.status, .paused)
        XCTAssertEqual(rig.controller.activeMode, .identify)

        rig.microphone.emit(.interruptionEnded(shouldResume: true, micResumed: true))
        await Self.wait { rig.controller.identifyState.status == .listening }
        XCTAssertEqual(rig.controller.identifyState.status, .listening)
        await Self.wait { rig.controller.identifyState.status == .notFound }
        XCTAssertEqual(rig.controller.identifyState.status, .notFound)
    }
    // @ai-end

    // @ai-start
    // MARK: A start that replaces one still loading

    @MainActor
    func testStartingAnotherSessionWhileFollowAlongLoadsLeavesNoLoadingState() async throws {
        let practice = PracticeTargetModel(fromSurah: 1, fromAyah: 1, toSurah: 1, toAyah: 1, mode: .correction)
        for startsPractice in [false, true] {
            let rig = try Rig(inference: StubInference(loadDelay: 0.2))
            defer { rig.cleanUp() }
            rig.prepareFatihaWord()
            rig.controller.startRecitation()
            await Self.wait { rig.controller.uiState.phase == .loadingEngine }
            XCTAssertEqual(rig.controller.uiState.phase, .loadingEngine)

            if startsPractice {
                rig.controller.startPractice(target: practice)
            } else {
                rig.controller.startWhichAyah()
            }
            XCTAssertEqual(rig.controller.uiState.phase, .idle)
            await Self.wait { rig.microphone.isOpen }
            XCTAssertEqual(rig.controller.activeMode, startsPractice ? .practice : .identify)
            XCTAssertEqual(rig.controller.uiState.phase, .idle)
            await rig.controller.stopAllAsync()
        }
    }

    @MainActor
    func testStartingAFollowTakeWhileWhichAyahLoadsStopsItsSpinner() async throws {
        let rig = try Rig(inference: StubInference(loadDelay: 0.2))
        defer { rig.cleanUp() }
        rig.prepareFatihaWord()
        rig.controller.startWhichAyah()
        await Self.wait { rig.controller.identifyState.status == .loading }
        rig.controller.startRecitation()
        await Self.wait { rig.controller.uiState.phase == .listening }
        XCTAssertEqual(rig.controller.identifyState.status, .stopped)
        await rig.controller.stopAllAsync()
    }

    // MARK: Download errors

    func testAFailedDownloadIsSaidInTheReadersWords() {
        XCTAssertNil(ModelManagerState().downloadErrorText(engine: nil, language: .en))
        let failed = ModelManagerState(lastError: "exhausted 4 attempts (NSURLErrorDomain:-1005)")
        for language in [LanguageCode.en, .ar] {
            XCTAssertEqual(
                failed.downloadErrorText(engine: nil, language: language),
                RecitationL10n.identifyErrorMessage(.download, engine: nil, language: language)
            )
        }
    }

    // MARK: Hide text, per word

    @MainActor
    func testEachSavedWordKeepsTheHideTextSettingItWasRecitedWith() async throws {
        let first = [Self.word(112, 1, 0, .revealed), Self.word(112, 1, 1, .revealed)]
        let second = first + [Self.word(112, 1, 2, .revealed), Self.word(112, 1, 3, .revealed)]
        let rig = try Rig(engine: ScriptedHifzEngine(
            steps: [.init(snapshot: first, updates: first), .init(snapshot: second, updates: second)],
            finalSummary: Self.summary([112])
        ))
        defer { rig.cleanUp() }
        rig.controller.prepareFreeRecitation(title: "", hint: nil, pageAyat: [], hideText: true)
        rig.controller.startRecitation()
        await Self.wait { rig.controller.uiState.phase == .listening }
        rig.microphone.hear()
        await Self.wait { rig.controller.uiState.words.count == 2 }
        rig.controller.setHideText(false)
        rig.microphone.hear()
        await Self.wait { rig.controller.uiState.words.count == 4 }
        await rig.controller.stopFollowAlongAsync(reason: .user)

        let take = try XCTUnwrap(rig.log.takes.first)
        XCTAssertTrue(take.hidden, "The take started with the text hidden.")
        XCTAssertEqual(take.words.map(\.hidden), [true, true, false, false])
    }

    func testAnExtraOrDismissedWordTakesTheSettingOfItsJudgement() {
        var ledger = HifzTakeWordLedger(isTextHidden: true)
        ledger.note([Self.word(2, 1, 0, .revealed)], atMs: 10)
        ledger.isTextHidden = false
        XCTAssertTrue(ledger.startedHidden)
        XCTAssertTrue(ledger.hidden(surah: 2, ayah: 1, word: 1, added: false))
        XCTAssertTrue(ledger.hidden(surah: 2, ayah: 1, word: 1, added: true))
        ledger.isTextHidden = true
        XCTAssertTrue(ledger.hidden(surah: 2, ayah: 1, word: 2, added: false))
        XCTAssertFalse(ledger.hidden(surah: 2, ayah: 1, word: 2, added: true))
    }

    // MARK: Ayat that count as recited

    private static func ayah(
        _ surah: UInt16, _ ayah: UInt16, correct: Int = 0, mistakes: Int = 0, words: Int = 4
    ) -> HifzAyahSummary {
        HifzAyahSummary(surah: surah, ayah: ayah, words: words, correct: correct, mistakes: mistakes, peeked: 0)
    }

    func testAnAyahCountsOnlyWhenAWordOfItWasHeard() {
        var ledger = HifzTakeWordLedger()
        ledger.note([Self.word(2, 1, 0, .skipped), Self.word(2, 2, 0, .mistake)], atMs: 10)
        ledger.note([Self.word(2, 3, 3, .revealed)], atMs: 20)
        XCTAssertFalse(ledger.countsAsRecited(Self.ayah(2, 1, mistakes: 1, words: 1)), "Left out.")
        XCTAssertTrue(ledger.countsAsRecited(Self.ayah(2, 2, mistakes: 1)), "Read wrongly.")
        XCTAssertTrue(ledger.countsAsRecited(Self.ayah(2, 3, correct: 1)))
    }

    func testTheAyahTheReaderIsInCountsOnlyOnceItsLastWordWasJudged() {
        var ledger = HifzTakeWordLedger()
        ledger.note([Self.word(2, 5, 0, .revealed)], atMs: 10)
        ledger.note([Self.word(2, 6, 0, .revealed), Self.word(2, 6, 1, .current)], atMs: 20)
        XCTAssertTrue(ledger.countsAsRecited(Self.ayah(2, 5, correct: 1)), "The reader moved on from it.")
        XCTAssertFalse(ledger.countsAsRecited(Self.ayah(2, 6, correct: 1)), "Barely started.")

        // A second look answers for the earlier ayah after the reader has gone on.
        ledger.note([Self.word(2, 5, 1, .mistake)], atMs: 30)
        XCTAssertFalse(ledger.countsAsRecited(Self.ayah(2, 6, correct: 1)))

        ledger.note([Self.word(2, 6, 3, .skipped)], atMs: 40)
        XCTAssertTrue(ledger.countsAsRecited(Self.ayah(2, 6, correct: 1)))

        // Back to an earlier ayah and stopped inside it: the later one was left.
        ledger.note([Self.word(2, 4, 0, .revealed), Self.word(2, 4, 1, .current)], atMs: 50)
        XCTAssertTrue(ledger.countsAsRecited(Self.ayah(2, 6, correct: 1)))
        XCTAssertFalse(ledger.countsAsRecited(Self.ayah(2, 4, correct: 1)))

        // An ayah read to its end stays recited when the reader starts it again.
        ledger.note([Self.word(2, 6, 0, .revealed), Self.word(2, 6, 1, .current)], atMs: 60)
        XCTAssertTrue(ledger.countsAsRecited(Self.ayah(2, 6, correct: 1)))

        // The recogniser's four words of 37:130 end on the third word of the mushaf.
        var split = HifzTakeWordLedger()
        split.note([Self.word(37, 130, 0, .current)], atMs: 10)
        split.note([Self.word(37, 130, 0, .revealed), Self.word(37, 130, 3, .revealed)], atMs: 20)
        XCTAssertTrue(split.countsAsRecited(Self.ayah(37, 130, correct: 2)))
    }

    @MainActor
    func testABarelyStartedAyahIsNotSavedAsRecited() async throws {
        let words = [
            Self.word(2, 1, 0, .revealed), Self.word(2, 1, 1, .revealed), Self.word(2, 2, 0, .revealed),
            Self.word(2, 2, 1, .current),
        ]
        let summary = HifzSessionSummary(
            totalWords: 4,
            attempted: 3,
            ayahs: [Self.ayah(2, 1, correct: 2, words: 2), Self.ayah(2, 2, correct: 1, words: 2)]
        )
        let rig = try Rig(engine: ScriptedHifzEngine(
            steps: [.init(snapshot: words, updates: words)],
            finalSummary: summary
        ))
        defer { rig.cleanUp() }
        rig.controller.prepareFreeRecitation(title: "", hint: nil, pageAyat: [])
        rig.controller.startRecitation()
        await Self.wait { rig.controller.uiState.phase == .listening }
        rig.microphone.hear()
        await Self.wait { rig.engine.remainingSteps == 0 }
        await rig.controller.stopFollowAlongAsync(reason: .user)

        XCTAssertEqual(rig.log.takes.first?.ayat.map(\.ayah), [1])
        XCTAssertEqual(rig.log.takes.first?.words.map(\.ayah), [1, 1, 2], "The word itself is kept.")
        XCTAssertEqual(rig.controller.uiState.summaryPayload?.ayat.map(\.ayah), [1])
    }

    // MARK: The settle wait of a watchdog stop

    @MainActor
    func testAWatchdogStopWaitsForTheLastChecksWithoutSpinning() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        await rig.startFatihaTake()
        rig.engine.isSettling = true
        rig.engine.watchdogReason = .micSilent
        await Self.wait(attempts: 800) { rig.controller.uiState.phase == .completed }
        XCTAssertEqual(rig.controller.uiState.phase, .completed)
        // One read every 25 ms of the 3 s wait. A cancelled task would read thousands of times.
        XCTAssertGreaterThan(rig.engine.judgeStatsReads, 10)
        XCTAssertLessThan(rig.engine.judgeStatsReads, 300)
    }
    // @ai-end

    // @ai-start
    // MARK: Memory and the Mushaf

    @MainActor
    func testTheModelsStayUntilAStoppingTakeHasHeardItsLastWords() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        await rig.startFatihaTake()
        // As `BayaanAppMain.handleDidEnterBackground`.
        rig.controller.handleAppDidEnterBackground()
        rig.controller.handleMemoryPressure()
        XCTAssertEqual(rig.inference.memoryWarnings, 0)

        await Self.wait { rig.inference.memoryWarnings == 1 }
        XCTAssertEqual(rig.inference.memoryWarnings, 1)
        XCTAssertFalse(rig.controller.uiState.phase.isTakeActive, "The take was finished first.")
    }

    @MainActor
    func testReturningToTheMushafDoesNotAskWhatIsLoaded() throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        rig.controller.handleDidEnterMushaf()
        XCTAssertEqual(rig.inference.loadedReads, 0)
        XCTAssertEqual(rig.inference.scheduledUnloads, [300])
    }

    // MARK: A lost place

    private static let revealedToNine = HifzRevealedThrough(surah: 1, ayah: 7, position: 9)

    @MainActor
    private func startFreeTake(_ rig: Rig) async {
        rig.controller.prepareFreeRecitation(title: "", hint: nil, pageAyat: [])
        rig.controller.startRecitation()
        await Self.wait { rig.controller.uiState.phase == .listening }
    }

    @MainActor
    func testALostPlaceKeepsTheMarksTheRevealedTextAndTheVerses() async throws {
        let words = [Self.word(1, 7, 0, .revealed)]
        let marks = [Self.mark(1, 7, 3, .wrong)]
        let rig = try Rig(engine: ScriptedHifzEngine(steps: [
            .init(snapshot: words, updates: words, marks: marks, revealed: Self.revealedToNine,
                  summary: Self.summary([1])),
            .init(isLocked: false, marks: marks, revealed: Self.revealedToNine, summary: Self.summary([1])),
        ]))
        defer { rig.cleanUp() }
        await startFreeTake(rig)
        rig.microphone.hear()
        await Self.wait { rig.controller.uiState.isLocked }
        rig.microphone.hear()
        await Self.wait { !rig.controller.uiState.isLocked }

        XCTAssertFalse(rig.controller.uiState.isLocked)
        XCTAssertTrue(rig.controller.uiState.words.isEmpty)
        XCTAssertEqual(rig.controller.uiState.activeMarks, marks)
        XCTAssertEqual(rig.controller.uiState.revealedThrough, Self.revealedToNine)
        XCTAssertEqual(rig.controller.uiState.summary.ayahs.map(\.surah), [1])
        await rig.controller.stopFollowAlongAsync(reason: .user)
    }

    @MainActor
    func testALostPlaceKeepsTheQueuedChecks() async throws {
        let words = [Self.word(1, 7, 0, .revealed), Self.word(1, 7, 1, .revealed)]
        let checks = [0, 1].map { index in
            HifzJudgeRequestLe(
                wordIndex: index, surah: 1, ayah: 7, wordInAyah: UInt16(index),
                fbankF32Le: Data(), fbankFrames: 0, checkId: UInt64(index + 1)
            )
        }
        let inference = StubInference()
        let gate = DispatchSemaphore(value: 0)
        inference.judgeGate = gate
        let rig = try Rig(
            engine: ScriptedHifzEngine(steps: [
                .init(snapshot: words, updates: words, judgeRequests: checks),
                .init(isLocked: false),
            ]),
            inference: inference
        )
        defer { rig.cleanUp() }
        await startFreeTake(rig)
        rig.microphone.hear()
        await Self.wait { rig.controller.uiState.isLocked }
        rig.microphone.hear()
        await Self.wait { !rig.controller.uiState.isLocked }
        gate.signal()

        await Self.wait { rig.engine.failedOpenWords.count == 2 }
        XCTAssertEqual(rig.engine.failedOpenWords, [0, 1])
        await rig.controller.stopFollowAlongAsync(reason: .user)
    }

    @MainActor
    func testMistakesOnWordsOffThePageMarkNothing() async throws {
        let words = [Self.word(1, 1, 0, .pending)]
        let offPage = [UInt16(0), 1].map { word in
            HifzMistakeEntry(
                surah: 112, ayah: 1, wordInAyah: word, index: Int(UInt32.max), kind: .wrong, confidence: 1
            )
        }
        XCTAssertNotEqual(offPage[0].id, offPage[1].id)
        let rig = try Rig(engine: ScriptedHifzEngine(steps: [
            .init(snapshot: words),
            .init(snapshot: words, newMistakes: offPage),
        ]))
        defer { rig.cleanUp() }
        await startFreeTake(rig)
        var buzzes = 0
        rig.controller.onMistakeHaptic = { buzzes += 1 }
        rig.microphone.hear()
        rig.microphone.hear()
        await Self.wait { rig.controller.uiState.activeBanner != nil }

        XCTAssertEqual(rig.controller.uiState.activeBanner?.surah, 112)
        XCTAssertEqual(rig.controller.uiState.activeBanner?.arabicText, "")
        XCTAssertEqual(rig.controller.uiState.words.map(\.status), [.pending])
        XCTAssertEqual(buzzes, 1)
        await rig.controller.stopFollowAlongAsync(reason: .user)
    }

    // MARK: A hold and a call

    @MainActor
    func testClosingTheMistakeSheetDuringACallStaysPaused() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        await rig.startFatihaTake()
        XCTAssertTrue(rig.controller.holdRecitationTracking())
        rig.microphone.emit(.interruptionBegan)
        await Self.wait { rig.controller.uiState.lifecycleState == .paused }

        rig.controller.releaseRecitationTracking()
        XCTAssertFalse(rig.controller.uiState.isHeld)
        XCTAssertEqual(rig.controller.uiState.phase, .paused)
        XCTAssertEqual(rig.controller.uiState.lifecycleState, .paused)

        rig.microphone.emit(.interruptionEnded(shouldResume: true, micResumed: true))
        await Self.wait { rig.controller.uiState.phase == .listening }
        XCTAssertTrue(rig.controller.holdRecitationTracking())
        rig.controller.releaseRecitationTracking()
        XCTAssertEqual(rig.controller.uiState.phase, .listening)
        await rig.controller.stopFollowAlongAsync(reason: .user)
    }

    // MARK: A corrected word read wrongly again

    /// How often a take vibrates for a word missed twice, with `between` as its mark in the meantime.
    @MainActor
    private func buzzesForAWordMissedTwice(between: RecitationWordMarkStatusKind) async throws -> Int {
        let words = [Self.word(1, 1, 1, .mistake)]
        let entry = HifzMistakeEntry(surah: 1, ayah: 1, wordInAyah: 1, index: 1, kind: .wrong, confidence: 1)
        let wrong = [Self.mark(1, 1, 1, .wrong)]
        let rig = try Rig(engine: ScriptedHifzEngine(steps: [
            .init(snapshot: words, updates: words, marks: wrong, newMistakes: [entry]),
            .init(snapshot: words, marks: [Self.mark(1, 1, 1, .wrong, between)]),
            .init(snapshot: words, marks: wrong, newMistakes: [entry], summary: Self.summary([1])),
        ]))
        defer { rig.cleanUp() }
        await startFreeTake(rig)
        var buzzes = 0
        rig.controller.onMistakeHaptic = { buzzes += 1 }
        for _ in 0..<3 {
            rig.microphone.hear()
        }
        await Self.wait { !rig.controller.uiState.summary.ayahs.isEmpty }
        XCTAssertFalse(rig.controller.uiState.summary.ayahs.isEmpty)
        await rig.controller.stopFollowAlongAsync(reason: .user)
        return buzzes
    }

    @MainActor
    func testACorrectedWordMissedAgainVibratesAgain() async throws {
        let corrected = try await buzzesForAWordMissedTwice(between: .corrected)
        XCTAssertEqual(corrected, 2)
        let standing = try await buzzesForAWordMissedTwice(between: .mistake)
        XCTAssertEqual(standing, 1)
    }

    // MARK: Practice and the models

    @MainActor
    func testAPracticeSheetOpensWithoutTheLastVerdict() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        let target = PracticeTargetModel(fromSurah: 1, fromAyah: 1, toSurah: 1, toAyah: 1, mode: .correction)
        rig.controller.startPractice(target: target)
        await Self.wait { rig.microphone.isOpen }
        await rig.controller.stopPracticeAsync()
        XCTAssertEqual(rig.controller.practiceState.status, .done)

        rig.controller.resetPracticeState()
        XCTAssertEqual(rig.controller.practiceState.status, .idle)
        XCTAssertNil(rig.controller.practiceState.verdict)
        XCTAssertNil(rig.controller.practiceState.target)
    }

    @MainActor
    func testASheetThatOpensWhileAPracticeEndsKeepsItsTakeAndShowsNoVerdict() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        rig.engine.practiceSummary = PracticeSummaryModel(
            recited: [RecitationTakeAyahModel(surah: 1, ayah: 1, confidence: nil)]
        )
        rig.controller.startPractice(
            target: PracticeTargetModel(fromSurah: 1, fromAyah: 1, toSurah: 1, toAyah: 1, mode: .correction)
        )
        await Self.wait { rig.microphone.isOpen }
        // The take is still being finished when the next sheet appears.
        rig.controller.handleAppDidEnterBackground()
        rig.controller.resetPracticeState()

        await Self.wait { !rig.log.takes.isEmpty }
        XCTAssertEqual(rig.log.takes.first?.expectedJson, #"{"surah":1,"ayah":1,"ayahEnd":1}"#)
        XCTAssertEqual(rig.controller.practiceState.status, .idle)
        XCTAssertNil(rig.controller.practiceState.verdict)
    }

    @MainActor
    func testRemovingTheModelAlsoRemovesTheOlderFollowersFiles() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("hifz-remove-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let models = folder.appendingPathComponent("recitation", isDirectory: true)
        try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)
        for name in ["zipformer_a0w_ep1_a05.int8.onnx", "zipformer_quran.json", "quran-asr-small.int8.onnx"] {
            _ = FileManager.default.createFile(atPath: models.appendingPathComponent(name).path, contents: Data([0]))
        }
        TilawaModelManager(documentsDirectory: folder, modelsDirectory: models).deleteDownloadedModels()
        XCTAssertFalse(FileManager.default.fileExists(atPath: models.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
    }
    // @ai-end
}
