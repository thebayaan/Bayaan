// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import Foundation
import XCTest

// MARK: - Stubs

/// An engine whose answers to each decoded chunk are written by the test.
private final class ScriptedHifzEngine: HifzEngineBackend, @unchecked Sendable {
    struct Step: Sendable {
        var isLocked = true
        var snapshot: [HifzWordState] = []
        var updates: [HifzWordState] = []
        var marks: [HifzWordMark] = []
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
        lock.withLock { state = Step(isLocked: false) }
        return []
    }

    func isFollowLocked() -> Bool { lock.withLock { state.isLocked } }
    func followSnapshot() -> [HifzWordState] { lock.withLock { state.snapshot } }

    func feedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe { HifzPcmStepLe(windowCount: 1) }

    func drainTailWindows() -> HifzTailWindows { HifzTailWindows() }

    func feedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> HifzStepDiffLe {
        lock.withLock {
            guard !steps.isEmpty else { return HifzStepDiffLe() }
            state = steps.removeFirst()
            return HifzStepDiffLe(wordUpdates: state.updates)
        }
    }

    func feedRecognizedText(_ arabicText: String) -> HifzStepDiffLe { HifzStepDiffLe() }

    func submitJudgeLogitsStepLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32) -> HifzJudgeStep {
        HifzJudgeStep()
    }

    func submitPaddedJudgeLogitsLe(wordIndex: UInt32, logProbsF32Le: Data, frames: UInt32) -> HifzStepDiffLe {
        HifzStepDiffLe()
    }

    func judgeFailOpenLe(wordIndex: UInt32) -> HifzStepDiffLe { HifzStepDiffLe() }
    func tickJudgeTimeoutsLe(elapsedMs: UInt64) -> HifzStepDiffLe { HifzStepDiffLe() }
    func failOpenAllPendingJudgesLe() -> HifzStepDiffLe { HifzStepDiffLe() }
    func judgeStats() -> HifzJudgeStats { HifzJudgeStats() }

    func setHideText(_ hidden: Bool) -> [HifzWordState] { [] }
    func peekNextWord() -> [HifzWordState] { [] }
    func peekNextAyah() -> [HifzWordState] { [] }
    func revealedThrough() -> HifzRevealedThrough? { nil }
    func isWordRevealed(surah: UInt16, ayah: UInt16, position1Based: UInt16) -> Bool { false }
    func activeMarks() -> [HifzWordMark] { lock.withLock { state.marks } }
    func dismissMistake(wordIndex: UInt32) -> HifzStepDiffLe { HifzStepDiffLe() }
    func setCurrentMushafPage(_ page: UInt16) {}
    func checkAutoPageTurn(script: MushafScript) -> HifzAutoPageTurn? { nil }
    func identicalAyatOf(surah: UInt16, ayah: UInt16) -> [VerseKey] { [] }
    func markAtChar(spans: [HifzLineWordCharSpan], charIndex: UInt32, marks: [HifzWordMark]) -> HifzWordMark? { nil }
    func finishSessionLe() -> HifzStepDiffLe { HifzStepDiffLe(summary: finalSummary) }

    func onInterruptionBegan(nowMs: UInt64) -> Bool { true }
    func onInterruptionEnded(nowMs: UInt64, micResumed: Bool) -> HifzStopReason? { nil }
    func holdSession() -> Bool { true }
    func releaseSession(nowMs: UInt64) -> Bool { true }
    func checkWatchdog(nowMs: UInt64) -> HifzStopReason? { nil }
    func sessionLifecycleState() -> HifzLifecycleState { .listening }

    func startIdentifySession(
        hintSurah: UInt16?,
        hintAyah: UInt16?,
        timeoutMs: UInt64,
        engineVersion: TilawaEngineVersion
    ) -> Bool { true }
    func identifyFeedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe { HifzPcmStepLe() }
    func identifyDrainTailWindows() -> HifzTailWindows { HifzTailWindows() }
    func identifyFeedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> IdentifyUpdateModel {
        IdentifyUpdateModel()
    }
    func finishIdentifySession() -> IdentifySummaryModel { IdentifySummaryModel() }

    func startPracticeSession(target: PracticeTargetModel) -> [HifzWordState] {
        [HifzWordState(index: 0, surah: 1, ayah: 1, wordInAyah: 0, arabicText: "")]
    }
    func practiceFeedPcmChunkLe(_ pcmI16Le: Data) -> HifzPcmStepLe { HifzPcmStepLe() }
    func practiceDrainTailWindows() -> HifzTailWindows { HifzTailWindows() }
    func practiceFeedCtcLogitsLe(_ logitsF32Le: Data, frames: UInt32, vocab: UInt32) -> PracticeUpdateModel {
        PracticeUpdateModel()
    }
    func practiceRetryAttempt() -> [HifzWordState] { [] }
    func finishPracticeSession() -> PracticeSummaryModel { PracticeSummaryModel() }
}

private final class StubInference: RecitationInferenceBackend, @unchecked Sendable {
    private let lock = NSLock()
    private let loadDelay: TimeInterval
    private var loaded = false
    private var unloadSeconds: [TimeInterval] = []

    init(loadDelay: TimeInterval = 0) {
        self.loadDelay = loadDelay
    }

    var isAvailable: Bool { true }
    var isTilawaLoaded: Bool { lock.withLock { loaded } }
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
    func inferJudgeLe(fbankFeaturesLe: Data, frames: Int) -> (logProbsLe: Data, outputFrames: Int)? { nil }
    func scheduleIdleUnload(afterSeconds seconds: TimeInterval) { lock.withLock { unloadSeconds.append(seconds) } }
    func handleMemoryWarning() {}
    func close() {}
}

private final class StubMicrophone: AudioCaptureSource, @unchecked Sendable {
    private let lock = NSLock()
    private var onChunk: (@Sendable (Data) -> Void)?
    private var starts = 0

    var isOpen: Bool { lock.withLock { onChunk != nil } }
    var startCount: Int { lock.withLock { starts } }

    func hasPermission() -> Bool { true }
    func requestPermission() async -> Bool { true }

    func startCapture(
        onChunkLe: @escaping @Sendable (Data) -> Void,
        onEvent: @escaping @Sendable (AudioCaptureEvent) -> Void
    ) throws {
        lock.withLock {
            starts += 1
            onChunk = onChunkLe
        }
    }

    func stopCapture() { lock.withLock { onChunk = nil } }

    func hear() {
        let handler = lock.withLock { onChunk }
        handler?(Data([0, 0]))
    }
}

private final class StubTakeLog: RecitationLogDataSource, @unchecked Sendable {
    private let lock = NSLock()
    private var saved: [RecitationTakeRecordModel] = []

    var takes: [RecitationTakeRecordModel] { lock.withLock { saved } }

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
    func dismissRecitationWord(takeId: String, surah: UInt16, ayah: UInt16, word: UInt16, added: Bool) throws -> Bool { true }
    func dismissRecitationFlag(_ flag: RecitationShownFlagModel) throws {}
    func listDismissedRecitationFlags() throws -> [String] { [] }
    func getRecitationAnalyticsSummary(sinceUnixMs: Int64?) throws -> RecitationAnalyticsSummaryModel {
        RecitationAnalyticsSummaryModel()
    }
    func clearRecitationHistory() throws {}
}

// MARK: - Tests

final class HifzRegressionTests: XCTestCase {
    @MainActor
    private struct Rig {
        let controller: IosRecitationController
        let engine: ScriptedHifzEngine
        let microphone = StubMicrophone()
        let inference: StubInference
        let log = StubTakeLog()
        private let folder: URL

        init(
            engine: ScriptedHifzEngine = ScriptedHifzEngine(),
            inference: StubInference = StubInference()
        ) throws {
            self.engine = engine
            self.inference = inference
            folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("hifz-regression-\(UUID().uuidString)", isDirectory: true)
            let models = folder.appendingPathComponent("recitation", isDirectory: true)
            for artifact in HifzModelArtifact.v1BundleArtifacts {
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
                modelManager: TilawaModelManager(documentsDirectory: folder, modelsDirectory: models),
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
    private static func wait(until condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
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
        XCTAssertEqual(rows(checkMistakes: false), ["2:1 correct - 10"])
    }
}
