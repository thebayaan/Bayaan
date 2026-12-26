// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import Foundation
import XCTest

final class HifzSavedTakeRegressionTests: HifzRegressionTestCase {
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

    // @ai-start
    func testAWordTheTakeDoesNotListWasNeverRead() {
        var ledger = HifzTakeWordLedger()
        ledger.note([Self.word(2, 1, 0, .revealed), Self.word(2, 1, 1, .revealed)], atMs: 10)
        // Shown too early: the reader only said the word before it again.
        ledger.note([Self.word(2, 1, 1, .pending)], atMs: 20)
        ledger.settle([], atMs: 30)
        XCTAssertEqual(ledger.entries.count, 2, "No answer changes nothing")
        ledger.settle([Self.word(2, 1, 0, .revealed)], atMs: 30)
        XCTAssertEqual(ledger.entries.keys.sorted(), [HifzTakeWordLedger.Key(surah: 2, ayah: 1, word: 1)])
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
    // @ai-end
}
