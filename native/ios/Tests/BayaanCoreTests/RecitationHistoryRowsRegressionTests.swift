// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import XCTest

final class RecitationHistoryRowsRegressionTests: XCTestCase {
    private func saved(
        _ kind: String,
        _ surah: UInt16,
        _ ayah: UInt16,
        _ word: UInt16 = 0,
        source: String = "word"
    ) -> RecitationTakeFlagModel {
        RecitationTakeFlagModel(kind: kind, surah: surah, ayah: ayah, word: word, source: source)
    }

    func testASavedTakeListsTheShownKindsInMushafOrder() {
        let flags = RecitationShownFlagModel.saved(
            [
                saved("possible_substitution", 2, 5, 3, source: "similar_verse"),
                saved("possible_substitution", 2, 4, 1),
                saved("possible_omission", 2, 4, 0),
                saved("possible_skipped_ayah", 1, 2, source: "ayah_order"),
                saved("possible_vowel", 1, 1, 1),
            ],
            dismissed: []
        )
        XCTAssertEqual(flags.map(\.parsedKind), [.skippedAyah, .skippedWord, .differentWord, .similarAyah])
        XCTAssertEqual(flags.map(\.key), [
            "skippedAyah:1:2:0",
            "skippedWord:2:4:0",
            "differentWord:2:4:1",
            "similarAyah:2:5:0",
        ])
    }

    func testAFlagIsListedOnceAndNotAfterItWasReadCorrectly() {
        let take = [
            saved("possible_substitution", 2, 5, 3, source: "similar_verse"),
            saved("possible_substitution", 2, 5, 7, source: "similar_verse"),
            saved("possible_omission", 2, 6, 2),
        ]
        XCTAssertEqual(
            RecitationShownFlagModel.saved(take, dismissed: []).map(\.key),
            ["similarAyah:2:5:0", "skippedWord:2:6:2"]
        )
        XCTAssertEqual(
            RecitationShownFlagModel.saved(take, dismissed: ["similarAyah:2:5:0"]).map(\.key),
            ["skippedWord:2:6:2"]
        )
    }

    func testASkippedAyahKeepsItsDismissalKeyWhenSaved() {
        let shown = HifzSkippedAyat.flag(for: BayaanCoreModels.VerseKey(surah: 67, ayah: 3), totalWords: 9)
        let take = [HifzSkippedAyat.takeFlag(shown)]
        XCTAssertEqual(RecitationShownFlagModel.saved(take, dismissed: []).map(\.key), [shown.key])
        XCTAssertEqual(RecitationShownFlagModel.saved(take, dismissed: [shown.key]), [])
    }
}
