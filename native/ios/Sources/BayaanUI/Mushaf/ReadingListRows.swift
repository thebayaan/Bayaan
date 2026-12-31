import BayaanCoreModels
import Foundation
import Observation

/// Settings the rows of a reading-list page are built from.
struct ReadingListContentKey: Equatable, Sendable {
    let script: MushafScript
    let rewayah: RewayahId
    let totalPages: UInt16
    let isDark: Bool
    let tajweedEnabled: Bool
    let showThemes: Bool
    let translationIds: [String]
    let language: LanguageCode
    let showTransliteration: Bool
    let showInlineWords: Bool
    /// 'Show differences', for a rewayah other than Hafs.
    var showRewayahDiffs = false
    /// Goes up when data is installed that pages already built may lack (`bayaanCatalogRevision`).
    var dataRevision = 0
}

struct ReadingListPageContent: Equatable, Sendable {
    let rows: [VerseByVerseRowItem]
    /// Verses of the page's shaded themes; empty unless themes are shown.
    let shadedThemeVerses: Set<VerseKey>
    /// Hafs verses whose translations each row shows, by row key: a divided verse is translated once.
    var translationKeys: [String: [VerseKey]] = [:]
    /// The mushaf's own text of the word-by-word words, which their grids draw: row key, then Hafs
    /// verse, then word position.
    var wordMushafTexts: [String: [VerseKey: [UInt16: String]]] = [:]
    /// Tajweed colours of the word-by-word words: row key, then word position. Their ranges count the
    /// characters of the word as drawn: its mushaf text, else `WbwWord.textUthmani`.
    var wordTajweedSpans: [String: [UInt16: [LineTajweedSpanModel]]] = [:]
    /// Rows whose word-by-word words are only a part of a Hafs verse.
    var cutWordRows: Set<String> = []
    /// Differences from Hafs of the rows' words, by word id; empty unless they are shown.
    var rewayahMarks: [UInt32: ReadingListRewayahMark] = [:]
}

enum ReadingListRowBuilder {
    /// Rows of one mushaf page, or `nil` when cancelled. Reads from Rust; call it off the main thread.
    static func content(
        page: UInt16,
        key: ReadingListContentKey,
        dataSource: any MushafStudyDataSource,
        canceller: MushafOperationCanceller,
        pageLayout: (UInt16) -> PageLayout? = { _ in nil },
        verseUnits: (UInt16) throws -> [VerseUnitModel] = { _ in [] }
    ) -> ReadingListPageContent? {
        if canceller.isCancelled { return nil }
        let ranged = dataSource.getVerseByVersePageRange(
            script: key.script,
            rewayah: key.rewayah,
            startPage: page,
            endPage: page,
            darkMode: key.isDark,
            tajweedEnabled: key.tajweedEnabled,
            canceller: canceller
        )
        if canceller.isCancelled { return nil }
        let projection = ranged.first ?? dataSource.getVerseByVersePage(
            script: key.script,
            rewayah: key.rewayah,
            page: page,
            darkMode: key.isDark,
            tajweedEnabled: key.tajweedEnabled
        )

        var rows: [VerseByVerseRowItem] = []
        rows.reserveCapacity(projection.verses.count)
        var wordTajweedSpans: [String: [UInt16: [LineTajweedSpanModel]]] = [:]
        var cutWordRows: Set<String> = []
        var translationKeys: [String: [VerseKey]] = [:]
        var wordMushafTexts: [String: [VerseKey: [UInt16: String]]] = [:]
        var startedSurahs: Set<UInt16> = []
        var unitsBySurah: [UInt16: [VerseUnitModel]] = [:]
        var unitsFailed = false
        // Hafs verses are never divided.
        func units(of surah: UInt16) -> [VerseUnitModel] {
            guard key.rewayah != .hafs else { return [] }
            if let read = unitsBySurah[surah] { return read }
            var read: [VerseUnitModel] = []
            do {
                read = try verseUnits(surah)
            } catch {
                unitsFailed = true
            }
            unitsBySurah[surah] = read
            return read
        }
        for verse in projection.verses {
            if canceller.isCancelled { return nil }
            let surah = verse.verseKey.surah
            let opensSurah = verse.isUnnumberedBasmala || verse.rewayahAyah == 1 || verse.verseKey.ayah == 1
            let isSurahStart = opensSurah && startedSurahs.insert(surah).inserted

            if verse.isUnnumberedBasmala {
                let basmala = VerseKey(surah: 1, ayah: 1)
                let parts = RowTranslationParts(unitKey: nil, hafsKeys: [basmala], units: units(of: 1))
                translationKeys[verse.rowKey] = parts.ownedKeys
                let basmalaWords = dataSource.getWbwWords(verseKey: basmala, language: key.language)
                wordMushafTexts[verse.rowKey] = mushafTexts(of: basmalaWords, dataSource: dataSource)
                rows.append(
                    VerseByVerseRowItem(
                        rowKey: verse.rowKey,
                        verseKey: basmala,
                        hafsKeys: [basmala],
                        arabicText: verse.arabicText,
                        allahNameSpans: verse.allahNameSpans,
                        readingWords: verse.readingWords.filter { !$0.isAyahEnd },
                        translations: translations(
                            of: parts.ownedKeys, key: key, read: dataSource.getParallelTranslations
                        ),
                        wbwWords: basmalaWords,
                        isSurahStart: isSurahStart,
                        showBismillah: false,
                        isUnnumberedBasmala: true
                    )
                )
                continue
            }

            let anchor = verse.hafsAnchor.flatMap { try? VerseKey.parse($0) } ?? verse.verseKey
            let parsedKeys = verse.hafsKeys.compactMap { try? VerseKey.parse($0) }
            let hafsKeys = parsedKeys.isEmpty ? [anchor] : parsedKeys
            let showBismillah = isSurahStart && surah != 1 && surah != 9
            let basmalaText: String? = showBismillah
                ? (projection.surahBasmalas[surah]
                    ?? dataSource.getRewayahBasmalaText(rewayah: key.rewayah, surah: surah))
                : nil
            let hafsWords = words(of: hafsKeys, anchor: anchor, key: key, dataSource: dataSource)
            // A rewayah's verse can be a part of a Hafs verse. A Hafs row always shows its whole verse.
            let wbwWords = key.rewayah == .hafs ? hafsWords : words(hafsWords, ofSlots: verse.readingWords)
            if wbwWords.count < hafsWords.count { cutWordRows.insert(verse.rowKey) }
            let drawnTexts = mushafTexts(of: wbwWords, dataSource: dataSource)
            wordMushafTexts[verse.rowKey] = drawnTexts
            let wordSpans = tajweedSpans(
                of: wbwWords, key: key, mushafTexts: drawnTexts, read: dataSource.getWordTajweedSpans
            )
            if !wordSpans.isEmpty { wordTajweedSpans[verse.rowKey] = wordSpans }
            let parts = RowTranslationParts(unitKey: verse.unitKey, hafsKeys: hafsKeys, units: units(of: surah))
            translationKeys[verse.rowKey] = parts.ownedKeys
            rows.append(
                VerseByVerseRowItem(
                    rowKey: verse.rowKey,
                    verseKey: anchor,
                    unitKey: verse.unitKey,
                    displayVerseLabel: verse.displayLabel,
                    rewayahAyah: verse.rewayahAyah,
                    hafsKeys: hafsKeys,
                    arabicText: verse.arabicText,
                    tajweedSpans: verse.tajweedSpans,
                    allahNameSpans: verse.allahNameSpans,
                    readingWords: verse.readingWords.filter { !$0.isAyahEnd },
                    basmalaText: basmalaText,
                    translations: translations(
                        of: parts.ownedKeys, key: key, read: dataSource.getParallelTranslations
                    ),
                    wbwWords: wbwWords,
                    transliteration: transliteration(of: hafsKeys, anchor: anchor, key: key, dataSource: dataSource),
                    isSurahStart: isSurahStart,
                    showBismillah: showBismillah,
                    sharedTranslations: parts.sharedVerses
                )
            )
        }

        var shaded: Set<VerseKey> = []
        if key.showThemes {
            let entries = dataSource.getPageThemeZebraEntries(script: key.script, rewayah: key.rewayah, page: page)
            shaded = Set(entries.filter(\.isEvenTheme).map(\.verseKey))
        }
        var rewayahMarks: [UInt32: ReadingListRewayahMark] = [:]
        if key.showRewayahDiffs && key.rewayah != .hafs {
            rewayahMarks = ReadingListRewayahMarks.marks(
                of: Set(rows.flatMap(\.readingWords).map(\.wordId)),
                page: page,
                totalPages: key.totalPages,
                layout: pageLayout,
                diffs: { dataSource.getPageRewayahDiffs(script: key.script, rewayah: key.rewayah, page: $0) }
            )
        }
        if canceller.isCancelled { return nil }
        // Without its verse units a rewayah's rows would carry Hafs numbers under its name (RN
        // `ReadingPageView.tsx`): no rows, which the loader takes as a failed page.
        if unitsFailed {
            return ReadingListPageContent(rows: [], shadedThemeVerses: [])
        }
        return ReadingListPageContent(
            rows: rows,
            shadedThemeVerses: shaded,
            translationKeys: translationKeys,
            wordMushafTexts: wordMushafTexts,
            wordTajweedSpans: wordTajweedSpans,
            cutWordRows: cutWordRows,
            rewayahMarks: rewayahMarks
        )
    }

    /// One verse can hold several Hafs verses (Warsh 2:1 is Hafs 2:1 and 2:2).
    private static func sourceVerses(_ hafsKeys: [VerseKey], anchor: VerseKey) -> [VerseKey] {
        guard hafsKeys.count > 1 else { return [anchor] }
        var seen = Set<VerseKey>()
        return hafsKeys.filter { seen.insert($0).inserted }
    }

    private static func words(
        of hafsKeys: [VerseKey],
        anchor: VerseKey,
        key: ReadingListContentKey,
        dataSource: any MushafStudyDataSource
    ) -> [WbwWord] {
        guard key.showInlineWords else { return [] }
        return sourceVerses(hafsKeys, anchor: anchor).flatMap {
            dataSource.getWbwWords(verseKey: $0, language: key.language)
        }
    }

    /// The words of the row's own slots, from the first to the last of them in each Hafs verse (RN
    /// `wordRange`). A verse the row has no slots of is kept whole.
    static func words(_ words: [WbwWord], ofSlots slots: [ReadingWordProjectionModel]) -> [WbwWord] {
        var ranges: [VerseKey: ClosedRange<UInt16>] = [:]
        for slot in slots where !slot.isAyahEnd {
            let position = slot.effectiveWordPosition
            let range = ranges[slot.verseKey] ?? position...position
            ranges[slot.verseKey] = min(range.lowerBound, position)...max(range.upperBound, position)
        }
        return words.filter { ranges[$0.verseKey]?.contains($0.position) ?? true }
    }

    /// The mushaf's own text of `words`, which their grids draw in the mushaf face (RN
    /// `UnitRowWordByWord`), by Hafs verse and word position.
    static func mushafTexts(
        of words: [WbwWord],
        dataSource: any MushafStudyDataSource
    ) -> [VerseKey: [UInt16: String]] {
        var texts: [VerseKey: [UInt16: String]] = [:]
        for grid in ReadingListWordGrid.grids(of: words) {
            let verseTexts = MushafWordText.texts(of: grid.words, source: dataSource)
            if !verseTexts.isEmpty { texts[grid.verseKey] = verseTexts }
        }
        return texts
    }

    /// The colours belong to the drawn text. Only Hafs has tajweed colours.
    static func tajweedSpans(
        of words: [WbwWord],
        key: ReadingListContentKey,
        mushafTexts: [VerseKey: [UInt16: String]] = [:],
        read: (_ verseKey: VerseKey, _ position: UInt16, _ text: String, _ isDark: Bool) -> [LineTajweedSpanModel]
    ) -> [UInt16: [LineTajweedSpanModel]] {
        guard key.tajweedEnabled, key.rewayah == .hafs else { return [:] }
        var spans: [UInt16: [LineTajweedSpanModel]] = [:]
        for word in words {
            let drawn = mushafTexts[word.verseKey]?[word.position] ?? word.textUthmani
            let wordSpans = read(word.verseKey, word.position, drawn, key.isDark)
            if !wordSpans.isEmpty { spans[word.position] = wordSpans }
        }
        return spans
    }

    /// The chosen translations, or The Clear Quran when none of them has the verse
    /// (`utils/translationLookup.ts` `getEffectiveTranslationId`: an edition that is not on the device).
    static func translations(
        of hafsKeys: [VerseKey],
        key: ReadingListContentKey,
        read: (_ verseKey: VerseKey, _ editionIds: [String]) -> [VerseTranslationModel]
    ) -> [VerseTranslationModel] {
        func fetch(_ editionIds: [String]) -> [VerseTranslationModel] {
            VerseTranslationAggregator.aggregate(verseKeys: hafsKeys, editionIds: editionIds, fetch: read)
        }
        func hasText(_ translations: [VerseTranslationModel]) -> Bool {
            translations.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        let chosen = fetch(key.translationIds)
        guard !hasText(chosen), !key.translationIds.contains(BayaanTranslationDefaults.editionId) else { return chosen }
        let fallback = fetch([BayaanTranslationDefaults.editionId])
        return hasText(fallback) ? fallback : chosen
    }

    private static func transliteration(
        of hafsKeys: [VerseKey],
        anchor: VerseKey,
        key: ReadingListContentKey,
        dataSource: any MushafStudyDataSource
    ) -> String {
        guard key.showTransliteration else { return "" }
        let parts: [String] = sourceVerses(hafsKeys, anchor: anchor).map {
            dataSource.getVerseTransliterationMarkup(verseKey: $0).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// What the reading list has of a page.
enum ReadingListPageState: Equatable {
    case loading
    case failed
    case ready
}

/// Loads the reading list's pages one at a time off the main thread, nearest to the reader first.
@MainActor
@Observable
final class ReadingListRowLoader {
    typealias Build = @Sendable (UInt16, ReadingListContentKey, MushafOperationCanceller) -> ReadingListPageContent?

    private(set) var pages: [UInt16: ReadingListPageContent] = [:]
    /// Grows whenever `pages` or `failed` changes.
    private(set) var revision = 0
    /// Pages that could not be read. They are not asked for again until `retry`, other settings, or a
    /// return to them.
    private(set) var failed: Set<UInt16> = []

    /// The bundled Saheeh International footnotes are decoded. A page that waited for them on its own
    /// could stay without them when the app opens straight on the list.
    private(set) var footnotesReady = PlayerBundledTranslationLookup.shared.isLoaded

    @ObservationIgnored private var footnotesTask: Task<Void, Never>?
    @ObservationIgnored private var key: ReadingListContentKey?
    @ObservationIgnored private var build: Build?
    @ObservationIgnored private var wanted: [UInt16] = []
    /// Pages still shown with the rows of earlier settings.
    @ObservationIgnored private var stale: Set<UInt16> = []
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var canceller: MushafOperationCanceller?

    init() {}

    var loadedPages: Set<UInt16> { Set(pages.keys) }

    func rows(on page: UInt16) -> [VerseByVerseRowItem] {
        pages[page]?.rows ?? []
    }

    /// A page built from earlier settings stays ready while its new rows load.
    func state(of page: UInt16) -> ReadingListPageState {
        if pages[page] != nil { return .ready }
        return failed.contains(page) ? .failed : .loading
    }

    /// `true` once `page` has rows built from the current settings.
    func isCurrent(_ page: UInt16) -> Bool {
        pages[page] != nil && !stale.contains(page)
    }

    /// Sets what `focus` loads. Rows built from other settings stay on screen until replaced.
    func configure(key: ReadingListContentKey, build: @escaping Build) {
        if self.key != key {
            self.key = key
            stop()
            stale = loadedPages
            if !failed.isEmpty {
                failed = []
                revision += 1
            }
        }
        self.build = build
        loadFootnotes()
    }

    private func loadFootnotes() {
        guard !footnotesReady, footnotesTask == nil else { return }
        footnotesTask = Task { [weak self] in
            await PlayerBundledTranslationLookup.shared.preloadAsync()
            self?.footnotesReady = true
        }
    }

    /// Asks for the pages around `page`; pages asked for earlier and not yet begun are dropped.
    func focus(on page: UInt16, radius: Int, totalPages: UInt16) {
        wanted = ReadingListPaging.wantedPages(around: page, radius: radius, totalPages: totalPages)
        if !failed.isSubset(of: wanted) {
            failed.formIntersection(wanted)
            revision += 1
        }
        loadNext()
    }

    func retry(_ page: UInt16) {
        guard failed.remove(page) != nil else { return }
        revision += 1
        loadNext()
    }

    func prune(keeping kept: (UInt16) -> Bool) {
        let remaining = pages.filter { kept($0.key) }
        guard remaining.count != pages.count else { return }
        pages = remaining
        stale.formIntersection(remaining.keys)
        revision += 1
    }

    /// Ends the work under way. `focus` starts it again.
    func stop() {
        generation += 1
        canceller?.cancel()
        canceller = nil
        worker?.cancel()
        worker = nil
    }

    /// Waits until every page asked for has loaded.
    func waitUntilIdle() async {
        while let running = worker {
            await running.value
        }
        await footnotesTask?.value
    }

    private func loadNext() {
        guard worker == nil, let key, let build,
              let page = wanted.first(where: { !isCurrent($0) && !failed.contains($0) })
        else { return }
        let startedIn = generation
        let canceller = MushafOperationCanceller()
        self.canceller = canceller
        worker = Task { [weak self] in
            let content = await Task.detached(priority: .userInitiated) {
                build(page, key, canceller)
            }.value
            self?.finish(page: page, content: content, startedIn: startedIn)
        }
    }

    private func finish(page: UInt16, content: ReadingListPageContent?, startedIn: Int) {
        guard startedIn == generation else { return }
        worker = nil
        canceller = nil
        guard let content else { return }
        // Every mushaf page holds a verse, so no rows means that it could not be read. The rows of
        // earlier settings go too: they can be of another text.
        if content.rows.isEmpty {
            pages[page] = nil
            failed.insert(page)
        } else {
            pages[page] = content
        }
        stale.remove(page)
        revision += 1
        loadNext()
    }
}
