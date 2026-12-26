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

    // MARK: Verse labels in another rewayah

    private func warshUnit(_ ayah: UInt16, hafs: String, anchor: String) -> VerseUnitModel {
        VerseUnitModel(
            rewayah: .warsh,
            surah: 106,
            ayah: ayah,
            key: "106:\(ayah)",
            index: UInt32(ayah),
            firstWordId: 0,
            lastWordId: 0,
            hafsKeys: [hafs],
            anchorKey: anchor
        )
    }

    private func quraysh(
        _ positions: [UInt32],
        rewayah: RewayahId = .warsh,
        units: [VerseUnitModel],
        language: LanguageCode = .en
    ) -> String {
        M5Formatting.verseLabel(
            surahName: "Quraysh",
            hafsKey: VerseKey(surah: 106, ayah: 4),
            positions: positions,
            rewayah: rewayah,
            units: units,
            engine: nil,
            language: language
        )
    }

    func testSearchVerseLabelNamesTheVerseHoldingTheFirstMatchedWord() {
        // Hafs 106:4 is two Warsh verses: 106:4 (words 1-4) and 106:5 (words 5-7).
        let units = [
            warshUnit(3, hafs: "106:3", anchor: "106:3"),
            warshUnit(4, hafs: "106:4", anchor: "106:4:1"),
            warshUnit(5, hafs: "106:4", anchor: "106:4:5"),
        ]
        XCTAssertEqual(quraysh([7], units: units), "Quraysh 106:5 · Warsh")
        XCTAssertEqual(quraysh([5], units: units), "Quraysh 106:5 · Warsh")
        XCTAssertEqual(quraysh([7, 2], units: units), "Quraysh 106:4 · Warsh")
        XCTAssertEqual(quraysh([], units: units), "Quraysh 106:4 · Warsh")
        XCTAssertEqual(quraysh([7], units: units, language: .ar), "Quraysh ١٠٦:٥ · ورش")
    }

    func testSearchVerseLabelSaysHafsWhenNoVerseOfTheRewayahIsKnown() {
        XCTAssertEqual(quraysh([7], units: []), "Quraysh 106:4 · Hafs")
        XCTAssertEqual(quraysh([7], rewayah: .hafs, units: []), "Quraysh 106:4")

        // The unnumbered Fatihah basmala: the first verse starts at Hafs 1:2.
        let first = VerseUnitModel(
            rewayah: .warsh,
            surah: 1,
            ayah: 1,
            key: "1:1",
            index: 0,
            firstWordId: 0,
            lastWordId: 0,
            hafsKeys: ["1:2"],
            anchorKey: "1:2"
        )
        func fatihah(_ ayah: UInt16) -> String {
            M5Formatting.verseLabel(
                surahName: "Al-Fatihah",
                hafsKey: VerseKey(surah: 1, ayah: ayah),
                positions: [1],
                rewayah: .warsh,
                units: [first],
                engine: nil,
                language: .en
            )
        }
        XCTAssertEqual(fatihah(1), "Al-Fatihah 1:1 · Hafs")
        XCTAssertEqual(fatihah(2), "Al-Fatihah 1:1 · Warsh")
    }

    func testSearchVerseLabelWithTheWarshUnitsOfTheEngine() async throws {
        let units = await M5Formatting.loadVerseUnits(rewayah: .warsh, surahs: [106], engine: try openEngine())
        XCTAssertEqual(quraysh([7], units: units[106] ?? []), "Quraysh 106:5 · Warsh")
        XCTAssertEqual(quraysh([2, 3], units: units[106] ?? []), "Quraysh 106:4 · Warsh")
    }

    // MARK: iPad All scope

    func testSearchAllScopeListsTheTopResultOnce() throws {
        let engine = try openEngine()
        let surahs = try ([2, 9] as [UInt16]).map { try engine.surah(number: $0) }
        let reciters = ["a", "b"].map { CatalogReciter(id: $0, name: $0, slug: $0, rewayat: []) }
        func rows(_ top: UnifiedCatalogHitModel?, _ surahHits: [SurahMeta]) -> TabletAllScopeRows {
            TabletAllScopeRows(top: top, surahHits: surahHits, reciterHits: reciters)
        }

        let surahOnTop = rows(.surah(surahId: 2, score: 0), surahs)
        XCTAssertEqual(surahOnTop.surahs.map(\.id), [9])
        XCTAssertEqual(surahOnTop.reciters.map(\.id), ["a", "b"])
        XCTAssertTrue(surahOnTop.hasMoreSurahs)
        XCTAssertFalse(surahOnTop.hasMoreReciters)

        XCTAssertTrue(rows(.surah(surahId: 2, score: 0), [surahs[0]]).surahs.isEmpty)

        let reciterOnTop = rows(.reciter(reciterId: "a", score: 0), surahs)
        XCTAssertEqual(reciterOnTop.reciters.map(\.id), ["b"])
        XCTAssertEqual(reciterOnTop.surahs.map(\.id), [2, 9])
        XCTAssertFalse(reciterOnTop.hasMoreSurahs)
    }

    func testSearchAllScopeListsFourSurahsAfterTheTopResult() throws {
        let engine = try openEngine()
        let surahs = try ([1, 2, 3, 4, 5, 6] as [UInt16]).map { try engine.surah(number: $0) }
        let rows = TabletAllScopeRows(top: .surah(surahId: 1, score: 0), surahHits: surahs, reciterHits: [])
        XCTAssertEqual(rows.surahs.map(\.id), [2, 3, 4, 5])
        XCTAssertTrue(rows.hasMoreSurahs)
    }

    func testTabletScopeChipsKeepRecitersAndSurahsAndCountEachScope() {
        let empty = TabletSearchScopeChip.chips(reciterCount: 0, surahCount: 3, ayahCount: 0, hasAyahs: false)
        XCTAssertEqual(empty.map(\.scope), [.all, .reciters, .surahs])
        XCTAssertEqual(empty.map(\.count), [nil, 0, 3])

        let withAyahs = TabletSearchScopeChip.chips(reciterCount: 2, surahCount: 0, ayahCount: 56, hasAyahs: true)
        XCTAssertEqual(withAyahs.map(\.scope), [.all, .reciters, .surahs, .ayahs])
        XCTAssertEqual(withAyahs.map(\.count), [nil, 2, 0, 56])

        let rootsOnly = TabletSearchScopeChip.chips(reciterCount: 0, surahCount: 0, ayahCount: 0, hasAyahs: true)
        XCTAssertEqual(rootsOnly.last, TabletSearchScopeChip(scope: .ayahs, count: nil))
    }

    func testTabletReciterGridFillsEachRow() {
        let grid = TabletReciterGrid(width: 700, minTileWidth: 104, spacing: 14)
        XCTAssertEqual(grid.columns, 6)
        XCTAssertEqual(grid.tileWidth, 105)
        XCTAssertEqual(TabletReciterGrid(width: 90, minTileWidth: 104, spacing: 14).columns, 1)
    }

    // MARK: iPad surah result options

    @MainActor
    private func surahOptions(
        hasRecitation: Bool,
        isDownloaded: Bool = false,
        engine: any BayaanEngineProtocol
    ) -> [String] {
        TabletSurahSearchOptions.items(
            hasRecitation: hasRecitation,
            isLoved: false,
            isDownloaded: isDownloaded,
            isDownloading: false,
            downloadProgress: 0,
            engine: engine,
            language: .en,
            perform: { _ in }
        ).map(\.id)
    }

    @MainActor
    func testSearchSurahOptionsOfTheDefaultReciter() throws {
        let expected = [
            "play", "mushaf", "love", "download", "queue", "collection", "share", "go_to_reciter", "surah_info",
        ]
        let engine = try openEngine()
        XCTAssertEqual(surahOptions(hasRecitation: true, engine: engine), expected)
        XCTAssertEqual(surahOptions(hasRecitation: true, isDownloaded: true, engine: engine), expected)
    }

    @MainActor
    func testSearchSurahOptionsWithoutADefaultReciter() throws {
        let engine = try openEngine()
        XCTAssertEqual(surahOptions(hasRecitation: false, engine: engine), ["play", "mushaf", "share", "surah_info"])
    }

    // MARK: Shared labels

    private func openEngine(filePath: StaticString = #filePath) throws -> UniFfiBayaanEngine {
        let dataDir = URL(fileURLWithPath: "\(filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_parity_search_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempDir) }
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)
        return engine
    }

    func testSearchCountLabelsUseTheArabicPluralForms() throws {
        let engine = try openEngine()
        XCTAssertEqual(M5Formatting.versesCountLabel(7, engine: engine, language: .en), "7 verses")
        XCTAssertEqual(M5Formatting.surahCountLabel(1, engine: engine, language: .en), "1 surah")

        // The strings kept in Swift, used while the engine is in another language.
        XCTAssertEqual(M5Formatting.surahCountLabel(2, engine: engine, language: .ar), "سورتان")
        XCTAssertTrue(M5Formatting.surahCountLabel(6, engine: engine, language: .ar).hasSuffix(" سور"))
        XCTAssertTrue(M5Formatting.surahCountLabel(37, engine: engine, language: .ar).hasSuffix(" سورة"))

        engine.setLanguage(.ar)
        XCTAssertEqual(
            ([7, 29, 286] as [UInt16]).map { M5Formatting.versesCountLabel($0, engine: engine, language: .ar) },
            ["٧ آيات", "٢٩ آيةً", "٢٨٦ آيةً"]
        )
        XCTAssertEqual(
            M5Formatting.versesCountLabel(29, engine: engine, language: .ar, key: "common:counts.ayahs"),
            "٢٩ آية"
        )
        XCTAssertEqual(
            [1, 2, 6, 114].map { M5Formatting.surahCountLabel($0, engine: engine, language: .ar) },
            ["سورة واحدة", "سورتان", "٦ سور", "١١٤ سورة"]
        )
        XCTAssertEqual(M5Formatting.rewayatCountLabel(13, engine: engine, language: .ar), "١٣ روايةً")
        XCTAssertEqual(
            M5Formatting.rewayatCountLabel(
                13,
                engine: engine,
                language: .ar,
                key: "player:reciterProfile.rewayatCount"
            ),
            "١٣ رواية"
        )
    }

    func testSearchNumberedRecitationStylesKeepTheirNumber() {
        func label(_ raw: String, _ language: LanguageCode) -> String {
            M5Formatting.localizedRecitationStyleRaw(raw, optionalEngine: nil, language: language)
        }
        XCTAssertEqual(label("murattal 2", .en), "Murattal 2")
        XCTAssertEqual(label("murattal 1", .ar), "مرتل ١")
        XCTAssertEqual(label("mojawwad2", .ar), "مجوّد ٢")
        XCTAssertEqual(label("murattal", .en), "Murattal")
        XCTAssertEqual(label("4", .en), "Murattal")
    }

    func testSearchJuzAndPlaylistLabelsUseArabicDigits() throws {
        func juz(_ juz: UInt8, ar: String, _ language: LanguageCode) -> String {
            M5Formatting.juzLabel(juz: juz, labelEn: "", labelAr: ar, language: language)
        }
        XCTAssertEqual(juz(3, ar: "الجزء 3", .ar), "الجزء ٣")
        XCTAssertEqual(juz(12, ar: "", .ar), "الجزء ١٢")
        XCTAssertEqual(juz(30, ar: "", .ar), "جزء عمّ")
        XCTAssertEqual(juz(3, ar: "", .en), "Juz 3")

        let playlist = SystemPlaylistLocalizedMetaModel(
            id: "quick-listen",
            titleEn: "Quick Listen",
            subtitleEn: "5–15 minutes",
            descriptionEn: "",
            titleAr: "استماع سريع",
            subtitleAr: "5–15 دقيقة",
            descriptionAr: "",
            backgroundColor: "#000000",
            surahIds: [],
            heightMultiplier: 1,
            column: .left,
            order: 0,
            estimatedDurationSecs: 0
        )
        XCTAssertEqual(M5Formatting.playlistSubtitle(playlist, language: .ar), "٥–١٥ دقيقة")
        XCTAssertEqual(M5Formatting.playlistSubtitle(playlist, language: .en), "5–15 minutes")
    }

    func testSearchShareSendsLinksAsURLs() {
        let link = "https://app.thebayaan.com/share/surah/2"
        let items = M5ShareSheetPresenter.shareItems([link, "Listen: \(link)", "\(link) now", "mailto:a@b.c"])
        XCTAssertEqual(items.first as? URL, URL(string: link))
        XCTAssertEqual(items.dropFirst().compactMap { $0 as? String }.count, 3)
    }

    @MainActor
    func testExploreTilesAreTintedOnlyInTheTabletGrid() {
        XCTAssertNil(ExploreBentoView.tintOpacity(isTablet: false, onGlass: true))
        XCTAssertNil(ExploreBentoView.tintOpacity(isTablet: false, onGlass: false))
        XCTAssertEqual(ExploreBentoView.tintOpacity(isTablet: true, onGlass: true), 0.32)
        XCTAssertEqual(ExploreBentoView.tintOpacity(isTablet: true, onGlass: false), 0.14)

        XCTAssertFalse(ExploreBentoView.usesLargeText(heightMultiplier: 1, isTablet: false))
        XCTAssertTrue(ExploreBentoView.usesLargeText(heightMultiplier: 2, isTablet: false))
        XCTAssertTrue(ExploreBentoView.usesLargeText(heightMultiplier: 1, isTablet: true))
    }
}
