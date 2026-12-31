import BayaanCoreModels
import SwiftUI

/// Production-parity Reading List / Verse-by-Verse Mode matching `origin/develop`
/// (`components/mushaf/reading/ReadingPageView.tsx`, `SurahDivider.tsx`, `VerseItem.tsx`, `FormattedText.tsx`):
/// - Wrapped inside the Book Page Edge Decoration (`40pt` outer corner radius, 2 darkened strips,
///   3 uniform `1pt` concentric borders, `edgeBackground` backdrop) when `pageDesign == .book`.
/// - Clean top metadata row (`Surah`, then `Juz N`, in the app's direction, `Manrope-Regular 12pt`) & bottom
///   page numeral.
/// - Ornamental calligraphic `SurahDivider` (`quran-common.ttf` U+E000 + `surah-name-qcf.ttf`) + Basmala.
/// - Flat borderless verse rows directly on page paper separated by hairline bottom dividers,
///   with neutral alpha tint (`0.06` selected/search flash, `0.12` playing/zebra) only when active.
/// - Single bare `...` (`Feather more-horizontal @ms(18) @ 0.50`) + `1:1` pill + optional bookmark/note icons.
/// - Digital Khatt Arabic text (`26pt` default) with single crisp `#06151C` ayah rosette (`U+06DD` + digits).
/// - `18pt Manrope-Regular` translation with interactive blue `#3498db` superscript footnotes `[1]`, `[2]`
///   + expandable footnote panel, and sentence-case italic attribution (`@ms(11) @ 0.60`) BELOW translation.
/// - Unnumbered Fatiha Basmala (`1:0` in Warsh/Qalun/Al-Duri/Al-Susi) contract preserved 1:1.
public struct VerseByVerseView: View {
    public let store: MushafReaderStore
    /// Verse the reader is reciting to the app. It is lit and followed in the player's place.
    public let recitedVerse: VerseKey?
    /// Latest jump to a surah, `nil` once the reader has gone elsewhere.
    public let surahJump: ReadingListSurahJump?
    @State private var loader = ReadingListRowLoader()
    @Environment(\.bayaanCatalogRevision) private var catalogRevision

    public init(
        store: MushafReaderStore,
        recitedVerse: VerseKey? = nil,
        surahJump: ReadingListSurahJump? = nil
    ) {
        self.store = store
        self.recitedVerse = recitedVerse
        self.surahJump = surahJump
    }

    public var body: some View {
        let key = contentKey
        surface
            .onAppear {
                load(key)
            }
            .onChange(of: key) { _, next in
                load(next)
            }
            .onChange(of: store.currentPage) { _, _ in
                loadSurroundingPagesIfPaged()
            }
            .onChange(of: store.isVerticalScroll) { _, _ in
                loadSurroundingPagesIfPaged()
            }
            .onDisappear {
                loader.stop()
            }
    }

    /// Sideways, one mushaf page at a time, or one continuous list, as Scroll Direction says.
    @ViewBuilder
    private var surface: some View {
        if store.isVerticalScroll {
            ReadingListSurfaceView(
                store: store,
                loader: loader,
                fixedPage: nil,
                recitedVerse: recitedVerse,
                surahJump: surahJump
            )
        } else {
            #if os(iOS)
            ReadingListPager(
                store: store,
                loader: loader,
                currentPage: store.currentPage,
                totalPages: store.totalPages,
                recitedVerse: recitedVerse
            )
            .ignoresSafeArea()
            #else
            ReadingListSurfaceView(
                store: store,
                loader: loader,
                fixedPage: store.currentPage,
                recitedVerse: recitedVerse
            )
            .id(store.currentPage)
            #endif
        }
    }

    private var contentKey: ReadingListContentKey {
        // The app language is not observable. The store replaces these rows when it changes, and
        // reading them here has the key worked out again then.
        _ = store.verseByVerseItems
        let isHafs = store.rewayah == .hafs
        let selectedIds = store.selectedTranslationIds
        return ReadingListContentKey(
            script: store.script,
            rewayah: store.rewayah,
            totalPages: store.totalPages,
            isDark: store.themeSpec.isDark,
            tajweedEnabled: store.effectiveTajweedEnabled,
            showThemes: store.showThemes,
            translationIds: selectedIds.isEmpty ? [BayaanTranslationDefaults.editionId] : selectedIds,
            language: store.language,
            showTransliteration: isHafs && (store.wbwShowTransliteration || store.showTransliterationInVerseMode),
            showInlineWords: store.wbwInlineEnabled,
            showRewayahDiffs: store.effectiveRewayahDiffsEnabled,
            dataRevision: catalogRevision
        )
    }

    private func load(_ key: ReadingListContentKey) {
        guard let dataSource = store.dataSource else { return }
        let radius = store.isVerticalScroll ? ReadingListSurfaceView.continuousPageRadius : 1
        let near = ReadingListPaging.wantedPages(
            around: store.currentPage,
            radius: radius,
            totalPages: store.totalPages
        )
        let engine = store.engine
        loader.configure(key: key) { page, key, canceller in
            ReadingListRowBuilder.content(
                page: page,
                key: key,
                dataSource: dataSource,
                canceller: canceller,
                pageLayout: { try? engine.loadPage(script: key.script, rewayah: key.rewayah, pageNumber: $0) },
                verseUnits: { try engine.rewayahVerseUnitsForSurah(rewayah: key.rewayah, surah: $0) }
            )
        }
        loader.focus(on: store.currentPage, radius: radius, totalPages: store.totalPages)
        // Pages further off still have the rows of the earlier settings.
        loader.prune { near.contains($0) }
    }

    private func loadSurroundingPagesIfPaged() {
        guard !store.isVerticalScroll else { return }
        let page = store.currentPage
        loader.focus(on: page, radius: 1, totalPages: store.totalPages)
        loader.prune { abs(Int($0) - Int(page)) <= 3 }
    }

    /// Non-breaking joiner gluing the ayah-end rosette (`U+06DD` + digits) to the final word so
    /// CoreText / SwiftUI line breaking never strands the medallion alone on a blank trailing line.
    nonisolated public static let ayahMedallionJoiner: String = "\u{00A0}\u{2060}"

    /// Joins Arabic verse words with ordinary spaces and glues any ayah-end medallion to the final
    /// word using `ayahMedallionJoiner` (`\u{00A0}\u{2060}`).
    nonisolated public static func joinedArabicVerseText(
        words: [String],
        ayahMedallionText: String?
    ) -> String {
        let body = words.joined(separator: " ")
        guard let medallion = ayahMedallionText, !medallion.isEmpty else { return body }
        return body.isEmpty ? medallion : "\(body)\(ayahMedallionJoiner)\(medallion)"
    }

    /// Matches Mushaf typography (`shaper.rs:1727`, `decorations.rs:579`, `SkiaLine.tsx:138`):
    /// Pages 1–2 (Al-Fatihah and Al-Baqarah) render a compact natural centered Basmalah rather
    /// than the wide kashida-stretched `basm=1` calligraphic form used on Surahs 3–114.
    nonisolated public static func shouldUseBasmOpentypeFeature(pageNumber: UInt16, surahId: UInt16) -> Bool {
        pageNumber > 2 && surahId != 2
    }

    /// Resolves the Reading List row identifier holding the Hafs verse `verseKey` (including merged Rewayah
    /// units whose `hafsKeys` contain it, while excluding the unnumbered Fatiha Basmala `1:0`). A row's id is
    /// in the shown rewayah's numbering and must not be compared with it: Warsh row `2:2` is Hafs 2:3.
    /// `unitKey` names the verse in that numbering, where the rewayah divides the Hafs verse.
    nonisolated public static func targetRowId(
        for verseKey: VerseKey,
        unitKey: String? = nil,
        in rows: [VerseByVerseRowItem]
    ) -> String? {
        if let unitKey, let named = rows.first(where: { !$0.isUnnumberedBasmala && $0.unitKey == unitKey }) {
            return named.id
        }
        if let exact = rows.first(where: {
            !$0.isUnnumberedBasmala && $0.verseKey == verseKey
        }) {
            return exact.id
        }
        if let merged = rows.first(where: {
            !$0.isUnnumberedBasmala && $0.hafsKeys.contains(verseKey)
        }) {
            return merged.id
        }
        return nil
    }
}
