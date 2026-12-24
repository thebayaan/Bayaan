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

    // MARK: Quran result headers and root rows

    private func root(_ id: UInt32, _ letters: String) -> QuranRootModel {
        QuranRootModel(id: id, root: letters, words: 339, ayahs: 313)
    }

    private func lemma(_ id: UInt32, _ text: String?) -> QuranRootLemmaModel {
        QuranRootLemmaModel(id: id, rootId: 1, lemma: text, words: 5, ayahs: 4, postings: "")
    }

    private func hit(_ surah: UInt16) -> SearchHit {
        SearchHit(
            verseKey: VerseKey(surah: surah, ayah: 1),
            arabicSnippet: "",
            translationSnippet: "",
            pageNumber: 1,
            score: 0
        )
    }

    func testSearchHeaderShowsOneNoteAndAllWordsWins() {
        XCTAssertEqual(QuranResultCopy.note(matchKind: .allWords, showHafsNote: true), .allWords)
        XCTAssertEqual(QuranResultCopy.note(matchKind: .phrase, showHafsNote: true), .hafs)
        XCTAssertNil(QuranResultCopy.note(matchKind: .phrase, showHafsNote: false))
        XCTAssertEqual(
            QuranResultCopy.noteText(.allWords, engine: nil, language: .en),
            "No ayah has these words in this order. These ayahs have all of them:"
        )
    }

    func testSearchHeaderSummaryPluralizes() {
        func summary(_ ayahs: Int, _ matches: Int, _ language: LanguageCode) -> String {
            QuranResultCopy.textSummary(ayahs: ayahs, matches: matches, engine: nil, language: language)
        }
        XCTAssertEqual(summary(3, 5, .en), "3 ayahs · 5 matches")
        XCTAssertEqual(summary(1, 1, .en), "1 ayah · 1 match")
        XCTAssertEqual(summary(1, 2, .ar), "آية واحدة · موضعان")
        XCTAssertEqual(summary(5, 11, .ar), "٥ آيات · ١١ موضعًا")
    }

    func testSearchRootSummaryPluralizes() {
        func summary(_ words: Int, _ ayahs: Int, _ language: LanguageCode) -> String {
            QuranResultCopy.rootSummary(words: words, ayahs: ayahs, engine: nil, language: language)
        }
        XCTAssertEqual(summary(339, 313, .en), "339 words in 313 ayahs")
        XCTAssertEqual(summary(1, 1, .en), "1 word in 1 ayah")
        XCTAssertEqual(summary(2, 2, .ar), "كلمتان في آيتين")
    }

    func testSearchShowMoreNamesWhatTheTapAdds() {
        XCTAssertEqual(QuranResultCopy.showMore(remaining: 283, engine: nil, language: .en), "Show 30 more")
        XCTAssertEqual(QuranResultCopy.showMore(remaining: 5, engine: nil, language: .en), "Show 5 more")
        XCTAssertEqual(QuranResultCopy.showMore(remaining: 283, engine: nil, language: .ar), "عرض ٣٠ آية أخرى")
    }

    func testSearchOtherRootsLeaveOutTheShownRootWhereverItIs() {
        let candidates = [root(1, "ص ل و"), root(2, "ص ل ي")]
        XCTAssertEqual(QuranResultCopy.otherRoots(candidates, shown: candidates[0]).map(\.id), [2])
        XCTAssertEqual(QuranResultCopy.otherRoots(candidates, shown: candidates[1]).map(\.id), [1])
        XCTAssertTrue(QuranResultCopy.otherRoots([candidates[0]], shown: candidates[0]).isEmpty)
    }

    func testSearchRootHitsIgnoreAFormOfAnotherRoot() {
        let result = QuranRootSearchHitsModel(root: root(1, "ع ل م"), lemmas: [lemma(7, "عِلْم")], hits: [hit(1)])
        func surahs(_ selected: UInt32?, _ lemmaHits: [SearchHit]?) -> [UInt16] {
            QuranResultCopy.rootHits(result, selectedLemmaId: selected, lemmaHits: lemmaHits).map(\.verseKey.surah)
        }
        XCTAssertEqual(surahs(7, [hit(2)]), [2])
        XCTAssertEqual(surahs(99, [hit(2)]), [1])
        XCTAssertEqual(surahs(nil, [hit(2)]), [1])
        XCTAssertEqual(surahs(7, nil), [1])
    }

    func testSearchLemmaChipNames() {
        XCTAssertEqual(QuranResultCopy.lemmaName(lemma(1, "بَعْل2"), engine: nil, language: .ar), "بَعْل٢")
        XCTAssertEqual(QuranResultCopy.lemmaName(lemma(1, "بَعْل2"), engine: nil, language: .en), "بَعْل2")
        XCTAssertEqual(QuranResultCopy.lemmaName(lemma(1, nil), engine: nil, language: .en), "Other forms")
        XCTAssertEqual(
            QuranResultCopy.lemmaChipLabel(name: "All forms", words: 339, engine: nil, language: .en),
            "All forms, 339 words"
        )
    }

    func testSearchRootTitleIsolatesTheLetters() {
        XCTAssertEqual(
            QuranResultCopy.rootTitle(root(1, "ر ح م"), engine: nil, language: .en),
            "Root \u{2068}ر ح م\u{2069}"
        )
    }

    // MARK: Search flow

    private struct SearchStubError: Error {}

    private func universalResult(
        _ hits: [UnifiedCatalogHitModel],
        _ outcome: QuranSearchOutcomeModel,
        swapped: String? = nil,
        isQuran: Bool
    ) -> UniversalSearchResultModel {
        UniversalSearchResultModel(
            catalogHits: hits,
            quranOutcome: outcome,
            swappedQuranQuery: swapped,
            isQuranQuery: isQuran
        )
    }

    private func failingAnswer(
        catalogue: () throws -> [UnifiedCatalogHitModel],
        isQuran: Bool,
        swapped: String? = nil,
        isCancelled: Bool = false
    ) -> SearchAnswer? {
        SearchFlow.answer(
            universal: { throw SearchStubError() },
            catalogue: catalogue,
            isQuranQuery: { isQuran },
            swappedQuery: { $0 == 0 ? swapped : nil },
            isCancelled: { isCancelled }
        )
    }

    func testSearchKeepsTheCatalogueWhenTheQuranSearchFails() {
        let surah = UnifiedCatalogHitModel.surah(surahId: 2, score: 0)
        let answer = failingAnswer(catalogue: { [surah] }, isQuran: true)
        XCTAssertEqual(answer?.result.catalogHits, [surah])
        XCTAssertEqual(answer?.result.isQuranQuery, true)
        XCTAssertEqual(answer?.quranSearchFailed, true)
    }

    func testSearchReportsAFailedSwappedQuery() {
        XCTAssertEqual(failingAnswer(catalogue: { [] }, isQuran: false, swapped: "سلام")?.quranSearchFailed, true)
        XCTAssertEqual(failingAnswer(catalogue: { [] }, isQuran: false)?.quranSearchFailed, false)
        XCTAssertEqual(
            failingAnswer(catalogue: { throw SearchStubError() }, isQuran: false, swapped: "سلام")?.quranSearchFailed,
            false
        )
    }

    func testSearchReportsAnIndexThatDidNotOpen() {
        func answer(_ result: UniversalSearchResultModel) -> SearchAnswer? {
            SearchFlow.answer(
                universal: { result },
                catalogue: { throw SearchStubError() },
                isQuranQuery: { true },
                swappedQuery: { _ in nil },
                isCancelled: { false }
            )
        }
        let surah = UnifiedCatalogHitModel.surah(surahId: 2, score: 0)
        let unopened = answer(universalResult([surah], .none, isQuran: true))
        XCTAssertEqual(unopened?.quranSearchFailed, true)
        XCTAssertEqual(unopened?.result.catalogHits, [surah])

        let swapped = answer(universalResult([], .none, swapped: "سلام", isQuran: false))
        XCTAssertEqual(swapped?.quranSearchFailed, true)
        XCTAssertNil(swapped?.result.swappedQuranQuery)

        let nothingFound = QuranSearchOutcomeModel.text(
            result: QuranTextSearchResultModel(kind: .phrase, hits: [], ayahCount: 0, occurrenceCount: 0),
            rootSuggestions: []
        )
        XCTAssertEqual(answer(universalResult([], nothingFound, isQuran: true))?.quranSearchFailed, false)
        XCTAssertEqual(answer(universalResult([surah], .none, isQuran: false))?.quranSearchFailed, false)
    }

    func testSearchCancellationIsNotAFailure() {
        XCTAssertNil(failingAnswer(catalogue: { [] }, isQuran: true, isCancelled: true))
        XCTAssertNil(
            SearchFlow.answer(
                universal: { throw BayaanError.cancelled },
                catalogue: { [] },
                isQuranQuery: { true },
                swappedQuery: { _ in nil },
                isCancelled: { false }
            )
        )
    }

    func testSearchRunsAgainWhenTheResultIsForAnotherQuery() {
        XCTAssertTrue(SearchFlow.needsSearch(query: "mulk", searchedQuery: "yasin", isSearching: false))
        XCTAssertTrue(SearchFlow.needsSearch(query: "mulk", searchedQuery: "", isSearching: false))
        XCTAssertFalse(SearchFlow.needsSearch(query: "mulk", searchedQuery: "mulk", isSearching: false))
        XCTAssertFalse(SearchFlow.needsSearch(query: "mulk", searchedQuery: "yasin", isSearching: true))
        XCTAssertFalse(SearchFlow.needsSearch(query: "", searchedQuery: "yasin", isSearching: false))
    }

    func testSearchSaysNoResultsOnlyOnceTheQueryWasSearched() {
        XCTAssertEqual(SearchFlow.phase(hasHits: false, isSearching: true), .searching)
        XCTAssertEqual(SearchFlow.phase(hasHits: false, isSearching: false), .noResults)
        XCTAssertEqual(SearchFlow.phase(hasHits: true, isSearching: true), .results)
    }

    func testSearchNoResultsHintForAnAyahQuery() {
        XCTAssertEqual(
            QuranResultCopy.noResultsHint(isQuranQuery: true, engine: nil, language: .en),
            "Try fewer words or another spelling"
        )
        XCTAssertEqual(
            QuranResultCopy.noResultsHint(isQuranQuery: false, engine: nil, language: .en),
            "Try different keywords or check the spelling"
        )
    }
}
