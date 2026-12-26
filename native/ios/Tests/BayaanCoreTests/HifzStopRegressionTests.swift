// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import Foundation
import XCTest

final class HifzStopRegressionTests: HifzRegressionTestCase {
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

    // @ai-start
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
