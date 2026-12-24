import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - iPad `TabletSearchResults` (`develop-ref/components/search/TabletSearchResults.tsx` 1:1)

public enum TabletSearchScope: String, CaseIterable, Identifiable, Sendable {
    case all
    case reciters
    case surahs
    case ayahs

    public var id: String { rawValue }

    public func title(language: LanguageCode) -> String {
        switch (self, language == .ar) {
        case (.all, true): return "الكل"
        case (.reciters, true): return "القراء"
        case (.surahs, true): return "السور"
        case (.ayahs, true): return "الآيات"
        case (.all, false): return "All"
        case (.reciters, false): return "Reciters"
        case (.surahs, false): return "Surahs"
        case (.ayahs, false): return "Ayahs"
        }
    }
}

/// A scope chip and the number it shows (RN `scopes`).
struct TabletSearchScopeChip: Equatable, Identifiable {
    let scope: TabletSearchScope
    let count: Int?

    var id: TabletSearchScope { scope }

    /// All, Reciters and Surahs are always there, at 0 too. Ayahs needs Quran rows,
    /// and has no number when those rows hold no ayah.
    static func chips(reciterCount: Int, surahCount: Int, ayahCount: Int, hasAyahs: Bool) -> [TabletSearchScopeChip] {
        var chips = [
            TabletSearchScopeChip(scope: .all, count: nil),
            TabletSearchScopeChip(scope: .reciters, count: reciterCount),
            TabletSearchScopeChip(scope: .surahs, count: surahCount),
        ]
        if hasAyahs {
            chips.append(TabletSearchScopeChip(scope: .ayahs, count: ayahCount > 0 ? ayahCount : nil))
        }
        return chips
    }
}

/// The Reciters scope's columns, with tiles that fill each row (RN `computeGridLayout`).
struct TabletReciterGrid: Equatable {
    let columns: Int
    let tileWidth: CGFloat

    init(width: CGFloat, minTileWidth: CGFloat, spacing: CGFloat) {
        let fitting = max(1, Int((width + spacing) / (minTileWidth + spacing)))
        columns = fitting
        tileWidth = max(0, ((width - spacing * CGFloat(fitting - 1)) / CGFloat(fitting)).rounded(.down))
    }
}

/// What the All scope lists beside and under the top result, which is not listed again
/// (RN `topSurahs` and `shelfReciters`).
struct TabletAllScopeRows {
    let surahs: [SurahMeta]
    let reciters: [CatalogReciter]
    /// Whether "See all" holds more than is listed here.
    let hasMoreSurahs: Bool
    let hasMoreReciters: Bool

    init(top: UnifiedCatalogHitModel?, surahHits: [SurahMeta], reciterHits: [CatalogReciter]) {
        var topSurahId: UInt16?
        var topReciterId: String?
        switch top {
        case let .surah(surahId, _): topSurahId = surahId
        case let .reciter(reciterId, _): topReciterId = reciterId
        case nil: break
        }
        surahs = Array(surahHits.filter { $0.id != topSurahId }.prefix(4))
        reciters = Array(reciterHits.filter { $0.id != topReciterId }.prefix(12))
        hasMoreSurahs = surahHits.count > surahs.count
        hasMoreReciters = reciterHits.count > reciters.count
    }
}

/// Exact 1:1 port of `TabletSearchResults.tsx` for iPad layouts (bypassed when rendering root outcomes).
public struct TabletSearchResultsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let viewportWidth: CGFloat
    /// The window's width, which decides between one and two columns; nil uses the pane's.
    public let windowWidth: CGFloat?
    public let catalogHits: [UnifiedCatalogHitModel]
    public let surahHits: [SurahMeta]
    public let reciterHits: [CatalogReciter]
    public let verseHits: [SearchHit]
    public let rootSuggestions: [QuranRootModel]
    public let visibleVerseCount: Int
    public let totalVerseCount: UInt32
    public let totalOccurrenceCount: UInt32
    public let matchKind: QuranTextMatchKindModel?
    public let showHafsNote: Bool
    public let quranSearchFailed: Bool
    public let engine: any BayaanEngineProtocol
    public let renderer: MushafRenderer
    public let player: BayaanAudioPlayer?
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onSelectSurah: (SurahMeta) -> Void
    public let onSelectReciter: (CatalogReciter) -> Void
    public let onSelectVerse: (SearchHit) -> Void
    public let onSelectRoot: (QuranRootModel) -> Void
    public let onShowMoreVerses: () -> Void
    public let onOpenSurahInMushaf: (UInt16) -> Void
    public let onPlaySurah: ((SurahMeta) -> Void)?
    public let onScopeChange: () -> Void

    @State private var scope: TabletSearchScope = .all
    @State private var reciterToOpen: CatalogReciter?

    public init(
        viewportWidth: CGFloat,
        windowWidth: CGFloat? = nil,
        catalogHits: [UnifiedCatalogHitModel],
        surahHits: [SurahMeta],
        reciterHits: [CatalogReciter],
        verseHits: [SearchHit],
        rootSuggestions: [QuranRootModel] = [],
        visibleVerseCount: Int,
        totalVerseCount: UInt32,
        totalOccurrenceCount: UInt32,
        matchKind: QuranTextMatchKindModel? = nil,
        showHafsNote: Bool = false,
        quranSearchFailed: Bool = false,
        engine: any BayaanEngineProtocol,
        renderer: MushafRenderer = .dkV2,
        player: BayaanAudioPlayer?,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onSelectSurah: @escaping (SurahMeta) -> Void,
        onSelectReciter: @escaping (CatalogReciter) -> Void,
        onSelectVerse: @escaping (SearchHit) -> Void,
        onSelectRoot: @escaping (QuranRootModel) -> Void = { _ in },
        onShowMoreVerses: @escaping () -> Void,
        onOpenSurahInMushaf: @escaping (UInt16) -> Void,
        onPlaySurah: ((SurahMeta) -> Void)? = nil,
        onScopeChange: @escaping () -> Void = {}
    ) {
        self.viewportWidth = viewportWidth
        self.windowWidth = windowWidth
        self.catalogHits = catalogHits
        self.surahHits = surahHits
        self.reciterHits = reciterHits
        self.verseHits = verseHits
        self.rootSuggestions = rootSuggestions
        self.visibleVerseCount = visibleVerseCount
        self.totalVerseCount = totalVerseCount
        self.totalOccurrenceCount = totalOccurrenceCount
        self.matchKind = matchKind
        self.showHafsNote = showHafsNote
        self.quranSearchFailed = quranSearchFailed
        self.engine = engine
        self.renderer = renderer
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onSelectSurah = onSelectSurah
        self.onSelectReciter = onSelectReciter
        self.onSelectVerse = onSelectVerse
        self.onSelectRoot = onSelectRoot
        self.onShowMoreVerses = onShowMoreVerses
        self.onOpenSurahInMushaf = onOpenSurahInMushaf
        self.onPlaySurah = onPlaySurah
        self.onScopeChange = onScopeChange
    }

    private var hasAyahs: Bool {
        !verseHits.isEmpty || !rootSuggestions.isEmpty || quranSearchFailed
    }

    private var scopeChips: [TabletSearchScopeChip] {
        TabletSearchScopeChip.chips(
            reciterCount: reciterHits.count,
            surahCount: surahHits.count,
            ayahCount: Int(totalVerseCount),
            hasAyahs: hasAyahs
        )
    }

    /// The Ayahs scope shows All while a query has no Quran rows; the choice is kept.
    private var effectiveScope: TabletSearchScope {
        scope == .ayahs && !hasAyahs ? .all : scope
    }

    public var body: some View {
        let twoColumn = (windowWidth ?? viewportWidth) >= M5SearchLayoutConstants.tabletTwoColMinWidth
        let resolvedScope = effectiveScope

        VStack(alignment: .leading, spacing: BayaanScale.ms(18)) {
            // Scope chips (`h: ms(34), r: ms(17)`)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: BayaanScale.ms(8)) {
                    ForEach(scopeChips) { chip in
                        scopeButton(chip, isSelected: resolvedScope == chip.scope)
                    }
                }
                .padding(.horizontal, BayaanScale.ms(24))
            }

            switch resolvedScope {
            case .all:
                allScopeBody(twoColumn: twoColumn)
            case .reciters:
                recitersGridBody
            case .surahs:
                surahsGridBody(twoColumn: twoColumn)
            case .ayahs:
                ayahsListBody(maxItems: visibleVerseCount, isAllScopePreview: false)
            }
        }
        .padding(.bottom, BayaanScale.ms(10))
        .onChange(of: resolvedScope) { _, _ in
            onScopeChange()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tablet_search_results")
        .navigationDestination(item: $reciterToOpen) { reciter in
            reciterPage(reciter)
        }
    }

    private func scopeButton(_ chip: TabletSearchScopeChip, isSelected: Bool) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                scope = chip.scope
            }
        } label: {
            scopeLabel(chip, isSelected: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("tablet_search_scope_\(chip.scope.rawValue)")
    }

    private func scopeLabel(_ chip: TabletSearchScopeChip, isSelected: Bool) -> some View {
        HStack(spacing: BayaanScale.ms(6)) {
            Text(chip.scope.title(language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
            if let count = chip.count {
                Text(M5Formatting.formatInt(count, engine: engine))
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                    .opacity(0.6)
            }
        }
        .foregroundStyle(isSelected ? theme.background : theme.text)
        .padding(.horizontal, BayaanScale.ms(14))
        .frame(height: BayaanScale.ms(34))
        .background(
            isSelected ? theme.text : theme.text.opacity(0.06),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(17), style: .continuous)
        )
        .bayaanPointerHover(cornerRadius: BayaanScale.ms(17))
    }

    @ViewBuilder
    private func allScopeBody(twoColumn: Bool) -> some View {
        let rows = TabletAllScopeRows(top: catalogHits.first, surahHits: surahHits, reciterHits: reciterHits)

        // Top Result + the next 4 Surahs
        if let firstHit = catalogHits.first {
            if twoColumn && !rows.surahs.isEmpty {
                HStack(alignment: .top, spacing: BayaanScale.ms(20)) {
                    topResultCard(for: firstHit)
                        .frame(maxWidth: 340)
                    VStack(alignment: .leading, spacing: 0) {
                        sectionHeaderRow(
                            language == .ar ? "السور" : "Surahs",
                            moreScope: rows.hasMoreSurahs ? .surahs : nil
                        )
                        ForEach(rows.surahs) { surah in
                            tabletSurahRow(surah)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, BayaanScale.ms(24))
            } else {
                VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                    topResultCard(for: firstHit)
                        .padding(.horizontal, BayaanScale.ms(24))
                    if !rows.surahs.isEmpty {
                        sectionHeaderRow(
                            language == .ar ? "السور" : "Surahs",
                            moreScope: rows.hasMoreSurahs ? .surahs : nil
                        )
                        .padding(.horizontal, BayaanScale.ms(24))
                        ForEach(rows.surahs) { surah in
                            tabletSurahRow(surah)
                        }
                    }
                }
            }
        }

        // Ayahs section (`maxWidth: 680pt`, capped at 4 in `All` scope; `"See all"` switches to `.ayahs` scope)
        if hasAyahs {
            ayahsListBody(maxItems: 4, isAllScopePreview: true)
        }

        // Reciters horizontal shelf (up to 12 tiles @ms(104))
        if !rows.reciters.isEmpty {
            VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                sectionHeaderRow(
                    language == .ar ? "القراء" : "Reciters",
                    moreScope: rows.hasMoreReciters ? .reciters : nil
                )
                .padding(.horizontal, BayaanScale.ms(24))
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: BayaanScale.ms(14)) {
                        ForEach(rows.reciters) { reciter in
                            tabletReciterTile(reciter)
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(24))
                }
            }
        }
    }

    @ViewBuilder
    private func topResultCard(for hit: UnifiedCatalogHitModel) -> some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
            sectionTitle(language == .ar ? "أفضل نتيجة" : "Top Result")
            switch hit {
            case let .reciter(reciterId, _):
                if let reciter = reciterHits.first(where: { $0.id == reciterId }) {
                    reciterNavigationWrapper(reciter: reciter) {
                        HStack(spacing: BayaanScale.ms(14)) {
                            ReciterAvatarView(name: reciter.name, imageUrl: reciter.imageUrl, size: BayaanScale.ms(64))
                            VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                                Text(M5Formatting.reciterDisplayName(reciter, engine: engine, language: language))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(17), weight: .bold, language: language))
                                    .foregroundStyle(theme.text)
                                    .lineLimit(2)
                                kindChip(
                                    BayaanLocalizedText.t(
                                        engine,
                                        "common:terms.reciter",
                                        language: language,
                                        en: "Reciter",
                                        ar: "القارئ"
                                    )
                                )
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.forward")
                                .font(.system(size: BayaanScale.ms(15), weight: .semibold))
                                .foregroundStyle(theme.textSecondary)
                                .accessibilityHidden(true)
                        }
                        .padding(BayaanScale.ms(16))
                        .background(
                            theme.text.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                        )
                        .bayaanPointerHover(cornerRadius: BayaanScale.ms(16))
                    }
                }
            case let .surah(surahId, _):
                if let surah = surahHits.first(where: { $0.id == surahId }) {
                    topSurahCard(surah)
                }
            }
        }
    }

    private func topSurahCard(_ surah: SurahMeta) -> some View {
        HStack(spacing: BayaanScale.ms(8)) {
            Button { onSelectSurah(surah) } label: {
                topSurahCardLabel(surah)
            }
            .buttonStyle(.plain)

            surahActions(surah, playSize: BayaanScale.ms(42), identifierPrefix: "tablet_search_top")
        }
        .padding(.trailing, BayaanScale.ms(10))
        .background(
            theme.text.opacity(0.05),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
        )
        .bayaanPointerHover(cornerRadius: BayaanScale.ms(16))
    }

    private func topSurahCardLabel(_ surah: SurahMeta) -> some View {
        HStack(spacing: BayaanScale.ms(14)) {
            Text(BayaanSurahCalligraphy.glyph(for: surah.id))
                .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(28)))
                .foregroundStyle(theme.text)
                .frame(width: BayaanScale.ms(64), height: BayaanScale.ms(52))
            VStack(alignment: .leading, spacing: BayaanScale.ms(3)) {
                Text("\(M5Formatting.formatInt(Int(surah.id), engine: engine)) · \(M5Formatting.surahDisplayName(surah, language: language))")
                    .font(BayaanFont.ui(size: BayaanScale.ms(17), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                Text(topSurahMeta(surah))
                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .medium, language: language))
                    .foregroundStyle(theme.textSecondary)
                kindChip(
                    BayaanLocalizedText.t(
                        engine,
                        "common:terms.surah",
                        language: language,
                        en: "Surah",
                        ar: "سورة"
                    )
                )
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, BayaanScale.ms(16))
        .padding(.leading, BayaanScale.ms(16))
        .contentShape(Rectangle())
    }

    private func topSurahMeta(_ surah: SurahMeta) -> String {
        let verses = M5Formatting.versesCountLabel(surah.versesCount, engine: engine, language: language)
        guard let meaning = M5Formatting.surahMeaning(surah, language: language) else { return verses }
        return "\(meaning) · \(verses)"
    }

    /// Says whether the top result is a surah or a reciter.
    private func kindChip(_ text: String) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
            .foregroundStyle(theme.text)
            .padding(.horizontal, BayaanScale.ms(10))
            .padding(.vertical, BayaanScale.ms(4))
            .background(theme.text.opacity(0.06), in: Capsule())
    }

    private func tabletReciterTile(_ reciter: CatalogReciter, size: CGFloat? = nil) -> some View {
        let side = size ?? BayaanScale.ms(104)
        return reciterNavigationWrapper(reciter: reciter) {
            VStack(spacing: BayaanScale.ms(6)) {
                ReciterAvatarView(name: reciter.name, imageUrl: reciter.imageUrl, size: side)
                Text(M5Formatting.reciterDisplayName(reciter, engine: engine, language: language))
                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
                    .frame(width: side)
            }
        }
    }

    private var recitersGridBody: some View {
        let grid = TabletReciterGrid(
            width: viewportWidth - BayaanScale.ms(24) * 2,
            minTileWidth: BayaanScale.ms(104),
            spacing: 14
        )
        let cols = Array(repeating: GridItem(.fixed(grid.tileWidth), spacing: 14), count: grid.columns)
        return LazyVGrid(columns: cols, spacing: 16) {
            ForEach(reciterHits) { reciter in
                tabletReciterTile(reciter, size: grid.tileWidth)
            }
        }
        .padding(.horizontal, BayaanScale.ms(24))
    }

    private func surahsGridBody(twoColumn: Bool) -> some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 16), count: twoColumn ? 2 : 1)
        return LazyVGrid(columns: cols, spacing: 4) {
            ForEach(surahHits) { surah in
                tabletSurahRow(surah)
            }
        }
        .padding(.horizontal, BayaanScale.ms(18))
    }

    private var canPlaySurahs: Bool {
        onPlaySurah != nil || player != nil
    }

    private func playSurah(_ surah: SurahMeta) {
        if let onPlaySurah {
            onPlaySurah(surah)
        } else {
            player?.playSurahRespectingReciterChoice(surah, sheetCoordinator: sheetCoordinator)
        }
    }

    private func tabletSurahRow(_ surah: SurahMeta) -> some View {
        let isCurrent = player?.playbackState.currentTrack?.surah == surah.id
        let isPlaying = (player?.isActivelyPlaying ?? false) && isCurrent
        let longPress: (() -> Void)? = canPlaySurahs ? { playSurah(surah) } : nil
        return HStack(spacing: BayaanScale.ms(4)) {
            SurahItemRowView(
                surah: surah,
                engine: engine,
                isCurrentTrack: isCurrent,
                isPlaying: isPlaying,
                showOptionsButton: false,
                accessibilityIdPrefix: "tablet_search_surah",
                pressAction: .read,
                onPress: { onSelectSurah(surah) },
                onLongPress: longPress
            )
            .frame(maxWidth: .infinity, alignment: .leading)

            surahActions(surah, playSize: BayaanScale.ms(38), identifierPrefix: "tablet_search")
        }
        .padding(.trailing, BayaanScale.ms(6))
    }

    private func surahActions(_ surah: SurahMeta, playSize: CGFloat, identifierPrefix: String) -> some View {
        let play: (() -> Void)? = canPlaySurahs ? { playSurah(surah) } : nil
        return TabletSurahResultActions(
            surah: surah,
            engine: engine,
            player: player,
            collectionStore: collectionStore,
            downloadExecutor: downloadExecutor,
            playSize: playSize,
            identifierPrefix: identifierPrefix,
            onPlay: play,
            onOpenInMushaf: { onSelectSurah(surah) },
            onGoToReciter: { reciterToOpen = $0 }
        )
    }

    private func ayahsListBody(maxItems: Int, isAllScopePreview: Bool) -> some View {
        let displayed = Array(verseHits.prefix(maxItems))
        let remaining = max(0, verseHits.count - displayed.count)

        return VStack(alignment: .leading, spacing: 0) {
            if !verseHits.isEmpty {
                QuranSectionHeaderView(
                    ayahCount: totalVerseCount,
                    occurrenceCount: totalOccurrenceCount,
                    matchKind: matchKind,
                    showHafsNote: showHafsNote,
                    showsSummary: !isAllScopePreview,
                    engine: engine,
                    onSeeAll: (isAllScopePreview && remaining > 0)
                        ? {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                scope = .ayahs
                            }
                        }
                        : nil
                )
            } else if isAllScopePreview {
                sectionTitle(QuranResultCopy.ayahsTitle(engine: engine, language: language))
                    .padding(.horizontal, BayaanScale.ms(18))
            }
            if quranSearchFailed {
                QuranSearchFailedRowView(engine: engine)
            }
            if !rootSuggestions.isEmpty {
                QuranRootSuggestionsView(
                    roots: rootSuggestions,
                    engine: engine,
                    onSelectRoot: onSelectRoot
                )
            }
            ForEach(displayed) { hit in
                QuranVerseHitRowView(
                    hit: hit,
                    engine: engine,
                    renderer: renderer,
                    onPress: { onSelectVerse(hit) }
                )
            }
            if remaining > 0 && !isAllScopePreview {
                QuranShowMoreRowView(remainingCount: remaining, engine: engine, onShowMore: onShowMoreVerses)
            }
        }
        .frame(maxWidth: M5SearchLayoutConstants.tabletMaxAyahWidth, alignment: .leading)
        .padding(.horizontal, BayaanScale.ms(6))
    }

    private func sectionHeaderRow(_ title: String, moreScope: TabletSearchScope?) -> some View {
        HStack {
            sectionTitle(title)
            Spacer()
            if let moreScope {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        scope = moreScope
                    }
                } label: {
                    Text(language == .ar ? "عرض الكل" : "See all")
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .bayaanPointerHover(cornerRadius: 6)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tablet_search_see_all_\(moreScope.rawValue)")
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .bold, language: language))
            .foregroundStyle(theme.text)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func reciterPage(_ reciter: CatalogReciter) -> some View {
        if let player {
            ReciterDetailView(
                reciter: reciter,
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                onOpenSurahInMushaf: onOpenSurahInMushaf
            )
        }
    }

    @ViewBuilder
    private func reciterNavigationWrapper<Content: View>(
        reciter: CatalogReciter,
        @ViewBuilder content: () -> Content
    ) -> some View {
        if player != nil {
            NavigationLink {
                reciterPage(reciter)
            } label: {
                content()
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded {
                onSelectReciter(reciter)
            })
        } else {
            Button { onSelectReciter(reciter) } label: {
                content()
            }
            .buttonStyle(.plain)
        }
    }
}
