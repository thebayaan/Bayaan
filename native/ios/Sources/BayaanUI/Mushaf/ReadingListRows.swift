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
}

struct ReadingListPageContent: Equatable, Sendable {
    let rows: [VerseByVerseRowItem]
    /// Verses of the page's shaded themes; empty unless themes are shown.
    let shadedThemeVerses: Set<VerseKey>
}

enum ReadingListRowBuilder {
    /// Rows of one mushaf page, or `nil` when cancelled. Reads from Rust; call it off the main thread.
    static func content(
        page: UInt16,
        key: ReadingListContentKey,
        dataSource: any MushafStudyDataSource,
        canceller: MushafOperationCanceller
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
        var startedSurahs: Set<UInt16> = []
        for verse in projection.verses {
            if canceller.isCancelled { return nil }
            let surah = verse.verseKey.surah
            let opensSurah = verse.isUnnumberedBasmala || verse.rewayahAyah == 1 || verse.verseKey.ayah == 1
            let isSurahStart = opensSurah && startedSurahs.insert(surah).inserted

            if verse.isUnnumberedBasmala {
                let basmala = VerseKey(surah: 1, ayah: 1)
                rows.append(
                    VerseByVerseRowItem(
                        rowKey: verse.rowKey,
                        verseKey: basmala,
                        hafsKeys: [basmala],
                        arabicText: verse.arabicText,
                        allahNameSpans: verse.allahNameSpans,
                        readingWords: verse.readingWords.filter { !$0.isAyahEnd },
                        translations: [],
                        wbwWords: dataSource.getWbwWords(verseKey: basmala, language: key.language),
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
            let translations = VerseTranslationAggregator.aggregate(
                verseKeys: hafsKeys,
                editionIds: key.translationIds
            ) { verseKey, editionIds in
                dataSource.getParallelTranslations(verseKey: verseKey, editionIds: editionIds)
            }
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
                    translations: translations,
                    wbwWords: words(of: hafsKeys, anchor: anchor, key: key, dataSource: dataSource),
                    transliteration: transliteration(of: hafsKeys, anchor: anchor, key: key, dataSource: dataSource),
                    isSurahStart: isSurahStart,
                    showBismillah: showBismillah
                )
            )
        }

        var shaded: Set<VerseKey> = []
        if key.showThemes {
            let entries = dataSource.getPageThemeZebraEntries(script: key.script, rewayah: key.rewayah, page: page)
            shaded = Set(entries.filter(\.isEvenTheme).map(\.verseKey))
        }
        return canceller.isCancelled ? nil : ReadingListPageContent(rows: rows, shadedThemeVerses: shaded)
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

    private static func transliteration(
        of hafsKeys: [VerseKey],
        anchor: VerseKey,
        key: ReadingListContentKey,
        dataSource: any MushafStudyDataSource
    ) -> String {
        guard key.showTransliteration else { return "" }
        let parts: [String] = sourceVerses(hafsKeys, anchor: anchor).map {
            dataSource.getVerseTransliteration(verseKey: $0).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// Loads the reading list's pages one at a time off the main thread, nearest to the reader first.
@MainActor
@Observable
final class ReadingListRowLoader {
    typealias Build = @Sendable (UInt16, ReadingListContentKey, MushafOperationCanceller) -> ReadingListPageContent?

    private(set) var pages: [UInt16: ReadingListPageContent] = [:]
    /// Grows whenever `pages` changes.
    private(set) var revision = 0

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
        }
        self.build = build
    }

    /// Asks for the pages around `page`; pages asked for earlier and not yet begun are dropped.
    func focus(on page: UInt16, radius: Int, totalPages: UInt16) {
        wanted = ReadingListPaging.wantedPages(around: page, radius: radius, totalPages: totalPages)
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
    }

    private func loadNext() {
        guard worker == nil, let key, let build,
              let page = wanted.first(where: { !isCurrent($0) })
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
        pages[page] = content
        stale.remove(page)
        revision += 1
        loadNext()
    }
}
