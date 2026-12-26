// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import Foundation
import XCTest

final class HifzMistakeMarkRegressionTests: HifzRegressionTestCase {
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
}
