// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import Foundation
import XCTest

final class HifzStartRegressionTests: HifzRegressionTestCase {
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

    @MainActor
    func testTheIntroSheetOpensWithoutTheFailureOfAnEarlierAttempt() async throws {
        let rig = try Rig(missing: HifzModelArtifact.v1BundleArtifacts, downloader: StubDownloader())
        defer { rig.cleanUp() }
        let manager = rig.controller.modelManager
        rig.controller.startModelDownload(autoStartAfter: false)
        await Self.wait(attempts: 1_000) { manager.state.lastError != nil && !manager.state.isDownloading }
        XCTAssertNotNil(manager.state.lastError)
        manager.forgetEarlierFailure()
        XCTAssertNil(manager.state.lastError)
    }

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
    // @ai-end

    @MainActor
    func testATakeWhoseJudgeDoesNotLoadFollowsWithoutChecking() async throws {
        for judgeLoads in [true, false] {
            let rig = try Rig(inference: StubInference(judgeLoads: judgeLoads))
            defer { rig.cleanUp() }
            rig.controller.prepareFreeRecitation(title: "", hint: nil, pageAyat: [])
            rig.controller.startRecitation()
            await Self.wait { rig.controller.uiState.phase == .listening }

            XCTAssertEqual(rig.engine.freeTakeChecks, judgeLoads)
            XCTAssertEqual(rig.controller.uiState.activeTakeChecksMistakes, judgeLoads)
            XCTAssertTrue(rig.controller.uiState.checkMistakesEnabled, "The reader's setting stays")
            await rig.controller.stopFollowAlongAsync(reason: .user)
        }
    }

    @MainActor
    func testWhichAyahListsTheSameWordsOfTheAyahItNames() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        let first = VerseKey(surah: 55, ayah: 13)
        let next = VerseKey(surah: 55, ayah: 14)
        rig.engine.twins = [first: [VerseKey(surah: 55, ayah: 16)]]
        rig.controller.startWhichAyah()
        await Self.wait { rig.microphone.isOpen }
        rig.engine.identifyUpdate = IdentifyUpdateModel(matched: first, current: first)
        rig.microphone.hear()
        await Self.wait { !rig.controller.identifyState.twins.isEmpty }
        XCTAssertEqual(rig.controller.identifyState.twins, [VerseKey(surah: 55, ayah: 16)])

        rig.engine.identifyUpdate = IdentifyUpdateModel(matched: first, current: next)
        rig.microphone.hear()
        await Self.wait { rig.controller.identifyState.current == next }
        XCTAssertEqual(rig.controller.identifyState.current, next)
        XCTAssertEqual(rig.controller.identifyState.twins, [])
        await rig.controller.stopWhichAyahAsync(reason: .user)
    }
}
