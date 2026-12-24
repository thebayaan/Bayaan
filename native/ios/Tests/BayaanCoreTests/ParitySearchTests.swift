// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class ParitySearchTests: XCTestCase {
    private func highlightedWords(
        _ snippet: String,
        _ verseKey: VerseKey,
        _ positions: [UInt32],
        firstPosition: UInt32 = 1
    ) -> [String] {
        QuranSnippetWords.highlightRanges(
            in: snippet,
            verseKey: verseKey,
            positions: positions,
            firstPosition: firstPosition
        ).map { String(snippet[$0]) }
    }

    func testSearchHighlightTintsTheMatchedWords() {
        let key = VerseKey(surah: 112, ayah: 1)
        let text = "قُلْ هُوَ ٱللَّهُ أَحَدٌ"
        XCTAssertEqual(highlightedWords(text, key, [1, 3]), ["قُلْ", "ٱللَّهُ"])
        XCTAssertEqual(highlightedWords(text, key, []), [])
        XCTAssertEqual(highlightedWords(text, key, [9]), [])
    }

    func testSearchHighlightCountsFromTheSnippetsFirstPosition() {
        let key = VerseKey(surah: 2, ayah: 282)
        XCTAssertEqual(highlightedWords("a b c", key, [1, 41], firstPosition: 40), ["b"])
    }

    func testSearchHighlightTintsTheWholeWordThatHoldsASpace() {
        let text = "سَلَٰمٌ عَلَىٰٓ إِلْ يَاسِينَ"
        XCTAssertEqual(highlightedWords(text, VerseKey(surah: 37, ayah: 130), [3]), ["إِلْ يَاسِينَ"])
        XCTAssertEqual(highlightedWords(text, VerseKey(surah: 37, ayah: 130), [2]), ["عَلَىٰٓ"])
        XCTAssertEqual(highlightedWords(text, VerseKey(surah: 37, ayah: 129), [3]), ["إِلْ"])
    }

    @MainActor
    func testSearchMatchCountBadgeShowsOnlyForSeveralMatches() {
        XCTAssertNil(QuranVerseHitRowView.matchCountBadge(count: 0, engine: nil, language: .en))
        XCTAssertNil(QuranVerseHitRowView.matchCountBadge(count: 1, engine: nil, language: .en))
        XCTAssertEqual(QuranVerseHitRowView.matchCountBadge(count: 2, engine: nil, language: .en), "2 matches")
        XCTAssertEqual(QuranVerseHitRowView.matchCountBadge(count: 2, engine: nil, language: .ar), "موضعان")
        XCTAssertEqual(QuranVerseHitRowView.matchCountBadge(count: 3, engine: nil, language: .ar), "٣ مواضع")
    }
}
