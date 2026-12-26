// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import Foundation
import XCTest

final class HifzFreeTakeRegressionTests: HifzRegressionTestCase {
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

    // @ai-start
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
    // @ai-end
}
