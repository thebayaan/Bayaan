import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Browse All Surahs (`develop-ref/components/browse/BrowseSurahs.tsx` 1:1)

/// Exact 1:1 port of `BrowseSurahs.tsx`:
/// - Rust-powered fuzzy surah search via `engine.searchSurahs(query:limit:cancel:)` with `EngineCancellationToken`
/// - 3-way sort pills (`Asc` / `Desc` / `Rev`) + Card / List toggle backed by Rust `buildSurahListItems`
/// - Suppresses Juz headers while searching
public struct BrowseAllSurahsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer?
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenSurahInMushaf: ((UInt16) -> Void)?

    @State private var searchQuery: String = ""
    @State private var sortOption: SurahBrowseSortOption = .asc
    @State private var viewMode: SurahBrowseViewMode = .card
    @State private var cachedSurahMap: [UInt16: SurahMeta] = [:]
    @State private var filteredSurahIds: [UInt16]? = nil
    @State private var searchTask: Task<Void, Never>?
    @State private var activeCancelToken: (any EngineCancellationToken)?

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer?,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenSurahInMushaf: ((UInt16) -> Void)? = nil
    ) {
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onOpenSurahInMushaf = onOpenSurahInMushaf
    }

    private var surahMap: [UInt16: SurahMeta] {
        cachedSurahMap
    }

    private var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var sortModeKind: SurahSortModeKind {
        switch sortOption {
        case .asc: return .asc
        case .desc: return .desc
        case .revelation: return .revelation
        }
    }

    public var body: some View {
        let map = surahMap
        let isTablet = BayaanScale.isTablet || sizeClass == .regular
        let colsCount: UInt32 = viewMode == .card ? (isTablet ? 4 : 2) : 1
        let built: BuiltSurahListModel = {
            if isSearching, let filteredSurahIds {
                return engine.buildSurahListItemsPreservingOrder(
                    surahIds: filteredSurahIds,
                    isListView: viewMode == .list,
                    numColumns: colsCount,
                    juzHeaders: false
                )
            }
            return engine.buildSurahListItems(
                mode: sortModeKind,
                surahIdsOverride: nil,
                isListView: viewMode == .list,
                numColumns: colsCount,
                juzHeaders: !isSearching && sortModeKind.showsJuzHeaders
            )
        }()

        ScrollView(.vertical, showsIndicators: false) {
            CollectionMaxWidthContainer(maxWidth: contentMaxWidth) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if built.items.isEmpty {
                        noResults
                            .padding(.vertical, 48)
                    } else if viewMode == .card {
                        surahGrid(items: built.items, map: map, isTablet: isTablet)
                    } else {
                        surahRows(items: built.items, map: map)
                    }
                }
            }
            .padding(.bottom, 108)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            CollectionMaxWidthContainer(maxWidth: contentMaxWidth) { controlsBar }
                .background(theme.background)
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(
            BayaanLocalizedText.t(
                engine,
                "home:browse.allSurahs",
                language: language,
                en: "All Surahs",
                ar: "جميع السور"
            )
        )
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        #endif
        .searchable(
            text: $searchQuery,
            prompt: BayaanLocalizedText.t(
                engine,
                "home:browse.searchSurahs",
                language: language,
                en: "Search surahs...",
                ar: "ابحث عن سورة…"
            )
        )
        .onAppear {
            if cachedSurahMap.isEmpty {
                cachedSurahMap = Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0) })
            }
        }
        .modifier(SurahBrowsePreferencesLoader { loadPersistedPreferences() })
        .onChange(of: searchQuery) { _, newValue in
            runSurahSearch(newValue)
        }
        .onDisappear {
            activeCancelToken?.cancel()
            searchTask?.cancel()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browse_surahs_screen")
    }

    /// `ContentUnavailableView.search` would speak the language of the device, not of the app.
    private var noResults: some View {
        ContentUnavailableView {
            Label(
                BayaanLocalizedText.t(
                    engine,
                    "common:status.noResults",
                    language: language,
                    en: "No results found",
                    ar: "لا توجد نتائج"
                ),
                systemImage: "magnifyingglass"
            )
        } description: {
            Text(
                BayaanLocalizedText.t(
                    engine,
                    "home:search.noResultsHint",
                    language: language,
                    en: "Try different keywords or check the spelling",
                    ar: "جرّب كلمات أخرى أو تحقّق من الإملاء"
                )
            )
        }
    }

    /// On iPad the list keeps a readable column, while the card grid uses the whole pane.
    private var contentMaxWidth: CGFloat {
        viewMode == .list ? 720 : .infinity
    }

    private func surahGrid(items: [SurahListRowModel], map: [UInt16: SurahMeta], isTablet: Bool) -> some View {
        let orderedSurahs = items.flatMap { row -> [SurahMeta] in
            switch row {
            case .juzHeader: return []
            case let .surahRow(ids, _, _, _): return ids.compactMap { map[$0] }
            }
        }
        let gridCols: [GridItem] = isTablet
            ? [GridItem(.adaptive(minimum: BayaanScale.ms(150)), spacing: BayaanScale.ms(12))]
            : [
                GridItem(.flexible(), spacing: BayaanScale.ms(12)),
                GridItem(.flexible(), spacing: BayaanScale.ms(12)),
            ]

        return LazyVGrid(columns: gridCols, spacing: BayaanScale.ms(12)) {
            // No now-playing mark: these cards stand for the surah, not for one recitation of it.
            ForEach(orderedSurahs) { surah in
                SurahGridCardView(
                    surah: surah,
                    theme: theme,
                    language: language,
                    engine: engine,
                    onTap: { handleSurahTap(surah) },
                    onPlayAudio: {
                        player?.playSurahRespectingReciterChoice(surah, sheetCoordinator: sheetCoordinator)
                    },
                    onOpenMushaf: onOpenSurahInMushaf.map { open in { open(surah.id) } }
                )
            }
        }
        .padding(.horizontal, BayaanScale.ms(16))
    }

    private func surahRows(items: [SurahListRowModel], map: [UInt16: SurahMeta]) -> some View {
        ForEach(items) { row in
            switch row {
            case let .juzHeader(juz, _, labelEn, labelAr, _):
                Text(M5Formatting.juzLabel(juz: juz, labelEn: labelEn, labelAr: labelAr, language: language))
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .bold, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .padding(.horizontal, BayaanScale.ms(16))
                    .padding(.top, BayaanScale.ms(14))
                    .padding(.bottom, BayaanScale.ms(6))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.background)
                    .accessibilityIdentifier("browse_surahs_juz_header_\(juz)")

            case let .surahRow(ids, _, _, _):
                ForEach(ids, id: \.self) { sid in
                    if let surah = map[sid] {
                        SurahItemRowView(
                            surah: surah,
                            engine: engine,
                            isCurrentTrack: player?.playbackState.currentTrack?.surah == surah.id,
                            isPlaying: (player?.isActivelyPlaying ?? false)
                                && player?.playbackState.currentTrack?.surah == surah.id,
                            accessibilityIdPrefix: "browse_surah_row",
                            pressAction: .play,
                            onPress: { handleSurahTap(surah) }
                        ) {
                            Button {
                                player?.playSurahRespectingReciterChoice(surah, sheetCoordinator: sheetCoordinator)
                            } label: {
                                Label(
                                    BayaanLocalizedText.t(
                                        engine,
                                        "sheets:options.playNow",
                                        language: language,
                                        en: "Play Now",
                                        ar: "تشغيل الآن"
                                    ),
                                    systemImage: "play.fill"
                                )
                            }
                            if let onOpenSurahInMushaf {
                                Button {
                                    onOpenSurahInMushaf(surah.id)
                                } label: {
                                    Label(
                                        BayaanLocalizedText.t(
                                            engine,
                                            "sheets:whichAyah.openMushaf",
                                            language: language,
                                            en: "Open in mushaf",
                                            ar: "افتح في المصحف"
                                        ),
                                        systemImage: "book.pages"
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var controlsBar: some View {
        HStack(spacing: BayaanScale.ms(8)) {
            HStack(spacing: BayaanScale.ms(6)) {
                ForEach(SurahBrowseSortOption.allCases) { option in
                    let isActive = sortOption == option
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            sortOption = option
                        }
                        SurahBrowsePreferences.save(option, engine: engine)
                    } label: {
                        HStack(spacing: BayaanScale.ms(4)) {
                            M5FeatherIconView(
                                featherGlyph(for: option),
                                size: BayaanScale.ms(13),
                                color: isActive ? theme.text : theme.textSecondary.opacity(0.6)
                            )
                            Text(option.localizedLabel(language: language))
                                .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .semibold, language: language))
                        }
                        .foregroundStyle(isActive ? theme.text : theme.textSecondary.opacity(0.6))
                        .padding(.horizontal, BayaanScale.ms(10))
                        .padding(.vertical, BayaanScale.ms(6))
                        .background(
                            isActive ? theme.text.opacity(0.10) : Color.clear,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("browse_surahs_sort_\(option.rawValue)")
                }
            }

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    let next: SurahBrowseViewMode = (viewMode == .card) ? .list : .card
                    viewMode = next
                    SurahBrowsePreferences.save(next, engine: engine)
                }
            } label: {
                M5FeatherIconView(
                    viewMode == .card ? .list : .grid,
                    size: BayaanScale.ms(18),
                    color: theme.text
                )
                .frame(width: BayaanScale.ms(34), height: BayaanScale.ms(34))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                viewMode == .card
                    ? (language == .ar ? "عرض القائمة" : "List view")
                    : (language == .ar ? "عرض البطاقات" : "Card view")
            )
            .accessibilityIdentifier("browse_surahs_view_toggle")
        }
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.vertical, BayaanScale.ms(10))
    }

    private func featherGlyph(for option: SurahBrowseSortOption) -> M5FeatherGlyph {
        switch option {
        case .asc: return .arrowUp
        case .desc: return .arrowDown
        case .revelation: return .calendar
        }
    }

    private func handleSurahTap(_ surah: SurahMeta) {
        if let player {
            player.playSurahRespectingReciterChoice(surah, sheetCoordinator: sheetCoordinator)
        } else {
            onOpenSurahInMushaf?(surah.id)
        }
    }

    private func loadPersistedPreferences() {
        if let savedMode = SurahBrowsePreferences.viewMode(engine: engine), savedMode != viewMode {
            viewMode = savedMode
        }
        if let savedSort = SurahBrowsePreferences.sortOption(engine: engine), savedSort != sortOption {
            sortOption = savedSort
        }
    }

    private func runSurahSearch(_ raw: String) {
        activeCancelToken?.cancel()
        searchTask?.cancel()
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            filteredSurahIds = nil
            return
        }
        let eng = engine
        let token = eng.createCancellationToken()
        activeCancelToken = token
        searchTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: 150_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled, !token.isCancelled else { return }
            let ids: [UInt16]? = await Task.detached(priority: .userInitiated) {
                guard !Task.isCancelled, !token.isCancelled else { return nil }
                do {
                    let hits = try eng.searchSurahs(query: trimmed, limit: nil, cancel: token)
                    return hits.map(\.surahId)
                } catch BayaanError.cancelled {
                    return nil
                } catch {
                    return nil
                }
            }.value
            guard !Task.isCancelled, !token.isCancelled, let ids else { return }
            self.filteredSurahIds = ids
        }
    }
}

public extension SurahBrowseSortOption {
    func localizedLabel(language: LanguageCode) -> String {
        guard language == .ar else { return label }
        switch self {
        case .asc: return "تصاعدي"
        case .desc: return "تنازلي"
        case .revelation: return "النزول"
        }
    }

    var sortModeKind: SurahSortModeKind {
        switch self {
        case .asc: return .asc
        case .desc: return .desc
        case .revelation: return .revelation
        }
    }
}
