import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Exact `surah_names.ttf` (`icomoon`) Glyph Map (`Bayaan/utils/surahGlyphMap.ts`)

public enum BayaanSurahCalligraphy {
    /// PostScript name embedded in `bayaan_data/fonts/surah_names.ttf`.
    public static let fontPostScriptName = "icomoon"

    private static let glyphMap: [UInt16: String] = [
        1: "\u{E904}", 2: "\u{E905}", 3: "\u{E906}", 4: "\u{E907}", 5: "\u{E908}",
        6: "\u{E90B}", 7: "\u{E90C}", 8: "\u{E90D}", 9: "\u{E90E}", 10: "\u{E90F}",
        11: "\u{E910}", 12: "\u{E911}", 13: "\u{E912}", 14: "\u{E913}", 15: "\u{E914}",
        16: "\u{E915}", 17: "\u{E916}", 18: "\u{E917}", 19: "\u{E918}", 20: "\u{E919}",
        21: "\u{E91A}", 22: "\u{E91B}", 23: "\u{E91C}", 24: "\u{E91D}", 25: "\u{E91E}",
        26: "\u{E91F}", 27: "\u{E920}", 28: "\u{E921}", 29: "\u{E922}", 30: "\u{E923}",
        31: "\u{E924}", 32: "\u{E925}", 33: "\u{E926}", 34: "\u{E92E}", 35: "\u{E92F}",
        36: "\u{E930}", 37: "\u{E931}", 38: "\u{E909}", 39: "\u{E90A}", 40: "\u{E927}",
        41: "\u{E928}", 42: "\u{E929}", 43: "\u{E92A}", 44: "\u{E92B}", 45: "\u{E92C}",
        46: "\u{E92D}", 47: "\u{E932}", 48: "\u{E902}", 49: "\u{E933}", 50: "\u{E934}",
        51: "\u{E935}", 52: "\u{E936}", 53: "\u{E937}", 54: "\u{E938}", 55: "\u{E939}",
        56: "\u{E93A}", 57: "\u{E93B}", 58: "\u{E93C}", 59: "\u{E900}", 60: "\u{E901}",
        61: "\u{E941}", 62: "\u{E942}", 63: "\u{E943}", 64: "\u{E944}", 65: "\u{E945}",
        66: "\u{E946}", 67: "\u{E947}", 68: "\u{E948}", 69: "\u{E949}", 70: "\u{E94A}",
        71: "\u{E94B}", 72: "\u{E94C}", 73: "\u{E94D}", 74: "\u{E94E}", 75: "\u{E94F}",
        76: "\u{E950}", 77: "\u{E951}", 78: "\u{E952}", 79: "\u{E93D}", 80: "\u{E93E}",
        81: "\u{E93F}", 82: "\u{E940}", 83: "\u{E953}", 84: "\u{E954}", 85: "\u{E955}",
        86: "\u{E956}", 87: "\u{E957}", 88: "\u{E958}", 89: "\u{E959}", 90: "\u{E95A}",
        91: "\u{E95B}", 92: "\u{E95C}", 93: "\u{E95D}", 94: "\u{E95E}", 95: "\u{E95F}",
        96: "\u{E960}", 97: "\u{E961}", 98: "\u{E962}", 99: "\u{E963}", 100: "\u{E964}",
        101: "\u{E965}", 102: "\u{E966}", 103: "\u{E967}", 104: "\u{E968}", 105: "\u{E969}",
        106: "\u{E96A}", 107: "\u{E96B}", 108: "\u{E96C}", 109: "\u{E96D}", 110: "\u{E96E}",
        111: "\u{E96F}", 112: "\u{E970}", 113: "\u{E971}", 114: "\u{E972}",
    ]

    public static func glyph(for surahId: UInt16) -> String {
        glyphMap[surahId] ?? ""
    }

    public static func font(size: CGFloat) -> Font {
        .custom(fontPostScriptName, fixedSize: size)
    }
}

// MARK: - View Mode & Sort Options (`Bayaan/components/SurahsView.tsx`)

public enum SurahBrowserSegment: String, CaseIterable, Sendable, Identifiable {
    case surah = "Surah"
    case juz = "Juz"
    case hizb = "Hizb"
    case page = "Page"

    public var id: String { rawValue }
}

public enum SurahBrowseViewMode: String, CaseIterable, Sendable {
    case card
    case list
}

public enum SurahBrowseSortOption: String, CaseIterable, Sendable, Identifiable {
    case asc
    case desc
    case revelation

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .asc: return "Asc"
        case .desc: return "Desc"
        case .revelation: return "Rev"
        }
    }

    public var systemImage: String {
        switch self {
        case .asc: return "arrow.up"
        case .desc: return "arrow.down"
        case .revelation: return "calendar"
        }
    }
}

// MARK: - Exact Shipped Surahs View (`develop-ref/components/SurahsView.tsx` 1:1)

/// 1:1 native SwiftUI port of shipped `Bayaan/components/SurahsView.tsx`:
/// - `ContinueReadingHero` (`ms(150)` `SurahGradientMesh` hero with Rust `pickHeroTheme` & calligraphic `surah_names.ttf`)
/// - iPad side-by-side `ContinueReadingHero` + `ContinueListeningHero` when listening history exists
/// - Exact `optionsBar` (`Asc` / `Desc` / `Rev` sort pills + Card Grid / List toggle)
/// - Default 2-column vibrant `SurahCard` grid (iPad adaptive multi-column)
/// - List view strictly powered by Rust `engine.buildSurahListItems(...)` with exact `SurahItemRowView`
///   (left calligraphic glyph `w = ms(60), h = ms(45)`, NO octagram/star badge, `"${id}. ${displayName}"`,
///   and pinned Juz section headers + iPad multi-column inline Juz labels)
public struct SurahsListView: View {
    private static let viewModePrefKey = "browseViewMode"
    private static let sortOptionPrefKey = "browseSortOption"

    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    public let onOpenSurah: (SurahMeta) -> Void
    public let onOpenPage: ((UInt16) -> Void)?
    public let script: MushafScript
    public let lastReadPage: UInt16?
    public let collectionStore: UserCollectionStore?
    public let settingsStore: AppSettingsStore?

    @State private var viewMode: SurahBrowseViewMode = .card
    @State private var sortOption: SurahBrowseSortOption = .asc
    @State private var hasLoadedPrefs: Bool = false
    @State private var listeningHeroItem: SurahsListeningHero.Item?
    @State private var cachedSurahs: [SurahMeta] = []
    @State private var cachedSurahById: [UInt16: SurahMeta] = [:]
    @State private var cachedSotdId: UInt16 = 1

    private struct BuiltListCacheKey: Hashable {
        let mode: SurahBrowseSortOption
        let viewMode: SurahBrowseViewMode
        let columns: Int
    }

    @MainActor
    private static var builtListCache: [BuiltListCacheKey: BuiltSurahListModel] = [:]

    @MainActor
    private func cachedBuiltSurahList(columns: Int) -> BuiltSurahListModel {
        let key = BuiltListCacheKey(mode: sortOption, viewMode: viewMode, columns: columns)
        if let cached = Self.builtListCache[key] {
            return cached
        }
        let built = engine.buildSurahListItems(
            mode: sortOption.sortModeKind,
            surahIdsOverride: nil,
            isListView: viewMode == .list,
            numColumns: UInt32(columns),
            juzHeaders: sortOption.sortModeKind.showsJuzHeaders
        )
        Self.builtListCache[key] = built
        return built
    }

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        script: MushafScript = .madani1421,
        lastReadPage: UInt16? = nil,
        collectionStore: UserCollectionStore? = nil,
        settingsStore: AppSettingsStore? = nil,
        onOpenPage: ((UInt16) -> Void)? = nil,
        onOpenSurah: @escaping (SurahMeta) -> Void
    ) {
        self.engine = engine
        self.player = player
        self.script = script
        self.lastReadPage = lastReadPage
        self.collectionStore = collectionStore
        self.settingsStore = settingsStore
        self.onOpenPage = onOpenPage
        self.onOpenSurah = onOpenSurah
    }

    private var allSurahs: [SurahMeta] {
        cachedSurahs.isEmpty ? engine.surahs() : cachedSurahs
    }

    private var surahById: [UInt16: SurahMeta] {
        cachedSurahById.isEmpty ? Dictionary(uniqueKeysWithValues: allSurahs.map { ($0.id, $0) }) : cachedSurahById
    }

    private var sessionSeed: Int64 {
        HomeSession.seed
    }

    private var heroTheme: HeroColorThemeModel {
        engine.pickHeroTheme(sessionSeed: sessionSeed)
    }

    private var sessionHeroMeshPalette: BayaanMeshPalette {
        let idx = Int(abs(sessionSeed + 2)) % SurahMeshPalettes.all.count
        return SurahMeshPalettes.all[idx]
    }

    private var effectiveLastReadPage: UInt16? {
        if let settingsStore {
            return settingsStore.hasSavedReadingSession ? settingsStore.lastReadPage : nil
        }
        return lastReadPage
    }

    private struct ListeningRefreshToken: Equatable {
        let count: Int
        let latestId: String?
    }

    private var listeningRefreshToken: ListeningRefreshToken {
        guard let store = collectionStore else {
            return ListeningRefreshToken(count: 0, latestId: nil)
        }
        return ListeningRefreshToken(
            count: store.listeningHistory.count,
            latestId: store.listeningHistory.first?.id
        )
    }

    private var heroSurahInfo: (surah: SurahMeta, kicker: String, resumePage: UInt16?)? {
        guard !allSurahs.isEmpty else { return nil }
        let lookup = surahById
        if let page = effectiveLastReadPage, page >= 1 {
            let surahId = engine.lastReadSurahForPage(page, savedSurahId: settingsStore?.lastReadSurahId)
            if let matched = lookup[surahId] {
                let kicker = language == .ar ? "متابعة القراءة" : "CONTINUE READING"
                return (matched, kicker, page)
            }
        }
        let surah = lookup[cachedSotdId] ?? allSurahs[0]
        let kicker = language == .ar ? "سورة اليوم" : "SURAH OF THE DAY"
        return (surah, kicker, nil)
    }

    public var body: some View {
        GeometryReader { proxy in
            let viewportWidth = max(320, proxy.size.width)
            let isTablet = BayaanScale.isTablet || sizeClass == .regular || viewportWidth >= 720
            let listColumnCount = isTablet ? max(1, Int((viewportWidth - 32 + 24) / (300 + 24))) : 1
            let cardColumnCount = isTablet
                ? max(3, Int((viewportWidth - 32 + BayaanScale.ms(12)) / (BayaanScale.ms(150) + BayaanScale.ms(12))))
                : 2

            let activeColumns = viewMode == .list ? listColumnCount : cardColumnCount
            let built = cachedBuiltSurahList(columns: activeColumns)
            let lookup = surahById

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    // 1. ContinueReadingHero (side-by-side with ContinueListeningHero on iPad when history exists)
                    heroSection(isTablet: isTablet, lookup: lookup)

                    // 2. Options Bar: Asc / Desc / Rev + Card/List toggle
                    optionsBar

                    // 3. Card Grid or Rust-built List (Pinned Juz Sections on Phone / Inline Juz Multi-Column on iPad)
                    if viewMode == .card {
                        cardGrid(built: built, lookup: lookup, columnCount: cardColumnCount)
                    } else if listColumnCount > 1 {
                        tabletMultiColumnList(built: built, lookup: lookup, columnCount: listColumnCount)
                    } else {
                        phonePinnedJuzList(built: built, lookup: lookup)
                    }
                }
                .padding(.bottom, 108)
            }
            .background(theme.background.ignoresSafeArea())
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .task {
            if cachedSurahs.isEmpty {
                let loaded = engine.surahs()
                cachedSurahs = loaded
                cachedSurahById = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
            }
            loadPersistedPreferences()
            refreshDynamicHeroState()
        }
        .onAppear {
            refreshDynamicHeroState()
        }
        .onChange(of: effectiveLastReadPage) { _, _ in
            refreshDynamicHeroState()
        }
        .onChange(of: listeningRefreshToken) { _, _ in
            refreshDynamicHeroState()
        }
        .onChange(of: player.currentTrackSummary?.id) { _, _ in
            refreshDynamicHeroState()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("surahs_screen")
    }

    private func refreshDynamicHeroState() {
        cachedSotdId = (try? engine.surahOfTheDay(time: LocalTimeContext.now())) ?? 1
        listeningHeroItem = SurahsListeningHero.newestResumable(
            in: (try? engine.listListeningHistory(limit: HomeRecents.historyLimit)) ?? [],
            reciter: { try? engine.reciter(id: $0) }
        )
    }

    // MARK: - Hero Section (`ContinueReadingHero` + iPad `ContinueListeningHero`)

    @ViewBuilder
    private func heroSection(isTablet: Bool, lookup: [UInt16: SurahMeta]) -> some View {
        if let hero = heroSurahInfo {
            let readingCard = ContinueReadingHeroCard(
                surah: hero.surah,
                kicker: hero.kicker,
                resumePage: hero.resumePage,
                heroTheme: heroTheme,
                meshPalette: sessionHeroMeshPalette,
                engine: engine,
                theme: theme,
                language: language,
                onTap: {
                    if let page = hero.resumePage, let onOpenPage {
                        onOpenPage(page)
                    } else {
                        onOpenSurah(hero.surah)
                    }
                },
                onPlayAudio: {
                    player.playSurahRespectingReciterChoice(hero.surah, sheetCoordinator: sheetCoordinator)
                }
            )
            .accessibilityIdentifier("surahs_continue_reading_hero")

            if isTablet,
               let item = listeningHeroItem,
               let recentSurah = item.record.surahNumber.flatMap({ lookup[$0] }) {
                HStack(spacing: 12) {
                    readingCard
                    listeningHeroCard(item, surah: recentSurah)
                        .accessibilityIdentifier("surahs_continue_listening_hero")
                }
                .padding(.horizontal, BayaanScale.ms(16))
            } else {
                readingCard
                    .padding(.horizontal, BayaanScale.ms(16))
            }
        }
    }

    private func listeningHeroCard(_ item: SurahsListeningHero.Item, surah: SurahMeta) -> some View {
        let isCurrent = SurahsListeningHero.isCurrent(item.record, track: player.currentTrackSummary)
        return ContinueListeningHeroCard(
            entry: item.record,
            reciter: item.reciter,
            surah: surah,
            isCurrentTrack: isCurrent,
            isPlaying: isCurrent && player.isActivelyPlaying,
            timeClock: player.timeClock,
            engine: engine,
            theme: theme,
            language: language,
            onTap: {
                if SurahsListeningHero.isCurrent(item.record, track: player.currentTrackSummary) {
                    player.dispatch(.togglePlayPause)
                } else {
                    SurahsListeningHero.resume(item.record, engine: engine, player: player, language: language)
                }
            }
        )
    }

    // MARK: - Options Bar (`Asc` / `Desc` / `Rev` + Card/List toggle)

    private var optionsBar: some View {
        HStack(spacing: BayaanScale.ms(8)) {
            HStack(spacing: BayaanScale.ms(8)) {
                ForEach(SurahBrowseSortOption.allCases) { option in
                    let isActive = sortOption == option
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            sortOption = option
                        }
                        persistSortOption(option)
                    } label: {
                        HStack(spacing: BayaanScale.ms(4)) {
                            M5FeatherIconView(
                                featherGlyph(for: option),
                                size: BayaanScale.ms(14),
                                color: isActive ? theme.text : theme.textSecondary
                            )
                            Text(option.localizedLabel(language: language))
                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                        }
                        .foregroundStyle(isActive ? theme.text : theme.textSecondary)
                        .padding(.horizontal, BayaanScale.ms(8))
                        .padding(.vertical, BayaanScale.ms(6))
                        .background(
                            isActive ? theme.text.opacity(0.10) : Color.clear,
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("surahs_sort_\(option.rawValue)")
                }
            }

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    let next: SurahBrowseViewMode = (viewMode == .card) ? .list : .card
                    viewMode = next
                    persistViewMode(next)
                }
            } label: {
                M5FeatherIconView(
                    viewMode == .card ? .list : .grid,
                    size: BayaanScale.ms(16),
                    color: theme.text
                )
                .padding(BayaanScale.ms(6))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                viewMode == .card
                    ? (language == .ar ? "التبديل إلى عرض القائمة" : "Switch to list view")
                    : (language == .ar ? "التبديل إلى عرض البطاقات" : "Switch to card grid")
            )
            .accessibilityIdentifier("surahs_view_mode_toggle")
        }
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.vertical, BayaanScale.ms(12))
    }

    // MARK: - Vibrant Mesh Card Grid (`SurahCard.tsx` 1:1)

    private func cardGrid(
        built: BuiltSurahListModel,
        lookup: [UInt16: SurahMeta],
        columnCount: Int
    ) -> some View {
        let orderedSurahs = built.items.flatMap { row -> [SurahMeta] in
            switch row {
            case .juzHeader: return []
            case let .surahRow(ids, _, _, _): return ids.compactMap { lookup[$0] }
            }
        }
        let cols = Array(
            repeating: GridItem(.flexible(), spacing: BayaanScale.ms(12)),
            count: max(2, columnCount)
        )

        return LazyVGrid(columns: cols, spacing: BayaanScale.ms(12)) {
            ForEach(orderedSurahs) { surah in
                let isCurrent = player.playbackState.currentTrack?.surah == surah.id
                SurahGridCardView(
                    surah: surah,
                    theme: theme,
                    language: language,
                    engine: engine,
                    isCurrentTrack: isCurrent,
                    isPlaying: isCurrent && player.isActivelyPlaying,
                    onTap: { onOpenSurah(surah) },
                    onPlayAudio: { player.playSurahRespectingReciterChoice(surah, sheetCoordinator: sheetCoordinator) },
                    onLongPress: { player.playSurahRespectingReciterChoice(surah, sheetCoordinator: sheetCoordinator) }
                )
            }
        }
        .padding(.horizontal, BayaanScale.ms(16))
    }

    // MARK: - Phone List View with Rust Pinned Juz Section Headers (`SurahItem.tsx` 1:1)

    private struct PinnedJuzGroup: Identifiable {
        let id: String
        let juz: UInt8?
        let startPage: UInt16?
        let title: String?
        let surahIds: [UInt16]
    }

    private func groupBuiltListForPinnedSections(_ built: BuiltSurahListModel) -> [PinnedJuzGroup] {
        var groups: [PinnedJuzGroup] = []
        var currentJuz: UInt8? = nil
        var currentPage: UInt16? = nil
        var currentTitle: String? = nil
        var currentKey: String = "group-initial"
        var currentIds: [UInt16] = []

        func flush() {
            guard !currentIds.isEmpty else { return }
            groups.append(
                PinnedJuzGroup(
                    id: currentKey,
                    juz: currentJuz,
                    startPage: currentPage,
                    title: currentTitle,
                    surahIds: currentIds
                )
            )
            currentIds = []
        }

        for row in built.items {
            switch row {
            case let .juzHeader(juz, startPage, labelEn, labelAr, key):
                flush()
                currentJuz = juz
                currentPage = startPage
                currentTitle = M5Formatting.juzLabel(
                    juz: juz,
                    labelEn: labelEn,
                    labelAr: labelAr,
                    language: language
                )
                currentKey = key
            case let .surahRow(surahIds, _, _, _):
                currentIds.append(contentsOf: surahIds)
            }
        }
        flush()
        return groups
    }

    @ViewBuilder
    private func phonePinnedJuzList(
        built: BuiltSurahListModel,
        lookup: [UInt16: SurahMeta]
    ) -> some View {
        let sections = groupBuiltListForPinnedSections(built)
        ForEach(sections) { group in
            if let title = group.title, let juz = group.juz {
                Section {
                    ForEach(group.surahIds, id: \.self) { sid in
                        if let surah = lookup[sid] {
                            surahListRow(surah)
                        }
                    }
                } header: {
                    juzSectionHeaderView(juz: juz, title: title, startPage: group.startPage)
                }
            } else {
                ForEach(group.surahIds, id: \.self) { sid in
                    if let surah = lookup[sid] {
                        surahListRow(surah)
                    }
                }
            }
        }
    }

    private func juzSectionHeaderView(juz: UInt8, title: String, startPage: UInt16?) -> some View {
        let track = BayaanTypographyRegistry.safeTracking(0.8, for: language)
        return Button {
            if let page = startPage, let onOpenPage {
                onOpenPage(page)
            }
        } label: {
            HStack {
                Text(language == .ar ? title : title.uppercased())
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                    .tracking(track)
                    .foregroundStyle(theme.textSecondary)

                Spacer()
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.top, BayaanScale.ms(14))
            .padding(.bottom, BayaanScale.ms(6))
            .background(theme.background.opacity(0.96))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("surahs_juz_header_\(juz)")
    }

    // MARK: - iPad Multi-Column List with Inline Juz Labels (`SurahsView.tsx` 1:1)

    private func tabletMultiColumnList(
        built: BuiltSurahListModel,
        lookup: [UInt16: SurahMeta],
        columnCount: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(built.items) { row in
                switch row {
                case let .juzHeader(juz, startPage, labelEn, labelAr, _):
                    let title = M5Formatting.juzLabel(juz: juz, labelEn: labelEn, labelAr: labelAr, language: language)
                    juzSectionHeaderView(juz: juz, title: title, startPage: startPage)

                case let .surahRow(_, cells, hasJuzStarts, _):
                    HStack(alignment: .top, spacing: 24) {
                        ForEach(0..<columnCount, id: \.self) { colIndex in
                            if colIndex < cells.count, let surah = lookup[cells[colIndex].surahId] {
                                let cell = cells[colIndex]
                                VStack(alignment: .leading, spacing: 0) {
                                    if hasJuzStarts {
                                        if let juz = cell.juzStart {
                                            let juzTitle = engine.juzDisplayName(juz: juz, arabic: language == .ar)
                                            Button {
                                                if let onOpenPage,
                                                   let startPage = try? engine.pageForJuz(juz: juz, script: script)
                                                {
                                                    onOpenPage(startPage)
                                                }
                                            } label: {
                                                Text(language == .ar ? juzTitle : juzTitle.uppercased())
                                                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                                    .tracking(BayaanTypographyRegistry.safeTracking(0.8, for: language))
                                                    .foregroundStyle(theme.textSecondary)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                    .padding(.leading, BayaanScale.ms(12))
                                                    .padding(.top, BayaanScale.ms(14))
                                                    .padding(.bottom, BayaanScale.ms(2))
                                                    .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityIdentifier("surahs_juz_header_\(juz)")
                                        } else {
                                            // Keep row baseline aligned across sibling columns (`SurahsView.tsx`)
                                            Text(" ")
                                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                                .padding(.top, BayaanScale.ms(14))
                                                .padding(.bottom, BayaanScale.ms(2))
                                                .accessibilityHidden(true)
                                        }
                                    }
                                    surahListRow(surah)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                Color.clear
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(16))
                }
            }
        }
    }

    private func surahListRow(_ surah: SurahMeta) -> some View {
        let isCurrent = player.playbackState.currentTrack?.surah == surah.id
        let isPlaying = isCurrent && player.isActivelyPlaying

        return SurahItemRowView(
            surah: surah,
            engine: engine,
            isCurrentTrack: isCurrent,
            isPlaying: isPlaying,
            accessibilityIdPrefix: "surah_row",
            pressAction: .read,
            onPress: { onOpenSurah(surah) },
            onLongPress: { player.playSurahRespectingReciterChoice(surah, sheetCoordinator: sheetCoordinator) }
        ) {
            Button {
                onOpenSurah(surah)
            } label: {
                Label(language == .ar ? "قراءة في المصحف" : "Read in Mushaf", systemImage: "book.pages")
            }

            Button {
                player.playSurahRespectingReciterChoice(surah, sheetCoordinator: sheetCoordinator)
            } label: {
                Label(language == .ar ? "تشغيل التلاوة" : "Play Recitation", systemImage: "play.fill")
            }

            Button {
                let url = engine.shareSurahUrl(surah: surah.id, ayah: nil)
                M5ShareSheetPresenter.present(items: [url])
            } label: {
                Label(language == .ar ? "مشاركة" : "Share", systemImage: "square.and.arrow.up")
            }
        }
    }

    // MARK: - Helpers & Rust Preference Persistence

    private func featherGlyph(for option: SurahBrowseSortOption) -> M5FeatherGlyph {
        switch option {
        case .asc: return .arrowUp
        case .desc: return .arrowDown
        case .revelation: return .calendar
        }
    }

    private func loadPersistedPreferences() {
        guard !hasLoadedPrefs else { return }
        hasLoadedPrefs = true
        if let rawMode = try? engine.getPreference(key: Self.viewModePrefKey),
           let parsedMode = SurahBrowseViewMode(rawValue: rawMode) {
            viewMode = parsedMode
        }
        if let rawSort = try? engine.getPreference(key: Self.sortOptionPrefKey),
           let parsedSort = SurahBrowseSortOption(rawValue: rawSort) {
            sortOption = parsedSort
        }
    }

    private func persistViewMode(_ mode: SurahBrowseViewMode) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: Self.viewModePrefKey, value: mode.rawValue, updatedAtMs: nowMs)
    }

    private func persistSortOption(_ option: SurahBrowseSortOption) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: Self.sortOptionPrefKey, value: option.rawValue, updatedAtMs: nowMs)
    }
}

// MARK: - ContinueReadingHero Card (`ContinueReadingHero.tsx` / `SurahsHero.tsx` 1:1)

private struct ContinueReadingHeroCard: View {
    let surah: SurahMeta
    let kicker: String
    let resumePage: UInt16?
    let heroTheme: HeroColorThemeModel
    let meshPalette: BayaanMeshPalette
    let engine: any BayaanEngineProtocol
    let theme: BayaanTheme
    let language: LanguageCode
    let onTap: () -> Void
    let onPlayAudio: () -> Void

    var body: some View {
        let isDark = theme.isDarkMode
        let baseBg = Color(bayaanHex: isDark ? heroTheme.bgStart : heroTheme.bgLightStart)
        let kickerColor = Color(bayaanHex: isDark ? heroTheme.accentDim : heroTheme.accentDark)
        let titleColor = Color(bayaanHex: isDark ? heroTheme.accentLight : heroTheme.accentDark)
        let subtitleColor = Color(bayaanHex: isDark ? heroTheme.accent : heroTheme.accentDark)
        let track = BayaanTypographyRegistry.safeTracking(BayaanScale.ms(0.8), for: language)
        let displayName = M5Formatting.surahDisplayName(surah, language: language)
        let meaning = M5Formatting.surahMeaning(surah, language: language)
            ?? M5Formatting.revelationLabel(surah.revelationPlace, language: language)

        SurahCardButton(
            scaleTo: 0.98,
            onTap: onTap,
            onLongPress: onPlayAudio,
            longPressActionName: BayaanLocalizedText.t(
                engine,
                "home:surahItem.a11yPlayAction",
                language: language,
                en: "Play",
                ar: "تشغيل"
            )
        ) {
            VStack(spacing: 0) {
                HStack(alignment: .center) {
                    Text(kicker)
                        .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .bold, language: language))
                        .tracking(track)
                        .foregroundStyle(kickerColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.80)

                    Spacer(minLength: BayaanScale.ms(6))

                    BayaanIconView(
                        surah.revelationPlace == .makkah ? .makkah : .madinah,
                        size: surah.revelationPlace == .makkah ? BayaanScale.ms(20) : BayaanScale.ms(12),
                        color: titleColor,
                        secondaryColor: baseBg
                    )
                }
                .padding(.bottom, BayaanScale.ms(2))

                Text(BayaanSurahCalligraphy.glyph(for: surah.id))
                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(30)))
                    .foregroundStyle(titleColor)
                    .shadow(color: .black.opacity(0.20), radius: 4, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.bottom, BayaanScale.ms(3))

                Text(displayName)
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)
                    .padding(.bottom, BayaanScale.ms(1))

                Text(meaning)
                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                    .foregroundStyle(subtitleColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)
                    .padding(.bottom, BayaanScale.ms(3))

                HStack(spacing: BayaanScale.ms(16)) {
                    HStack(spacing: BayaanScale.ms(4)) {
                        Text(M5Formatting.formatInt(Int(surah.versesCount), engine: engine))
                            .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .bold, language: language))
                            .foregroundStyle(titleColor)
                            .lineLimit(1)
                        Text(language == .ar ? "آية" : "VERSES")
                            .font(BayaanFont.ui(size: BayaanScale.ms(8), weight: .medium, language: language))
                            .foregroundStyle(kickerColor)
                            .lineLimit(1)
                    }
                    HStack(spacing: BayaanScale.ms(4)) {
                        Text(M5Formatting.formatInt(Int(surah.id), engine: engine))
                            .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .bold, language: language))
                            .foregroundStyle(titleColor)
                            .lineLimit(1)
                        Text(language == .ar ? "رقم" : "NUMBER")
                            .font(BayaanFont.ui(size: BayaanScale.ms(8), weight: .medium, language: language))
                            .foregroundStyle(kickerColor)
                            .lineLimit(1)
                    }
                }
                .minimumScaleFactor(0.80)
            }
            .padding(BayaanScale.ms(10))
            .frame(maxWidth: .infinity, minHeight: BayaanScale.ms(150), alignment: .top)
            .background {
                ZStack {
                    baseBg
                    SurahGradientMesh(palette: meshPalette, isDark: isDark)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous))
        }
    }
}

private struct ContinueListeningHeroCard: View {
    let entry: ListeningHistoryRecord
    let reciter: CatalogReciter
    let surah: SurahMeta
    let isCurrentTrack: Bool
    let isPlaying: Bool
    let timeClock: PlaybackTimeClock
    let engine: any BayaanEngineProtocol
    let theme: BayaanTheme
    let language: LanguageCode
    let onTap: () -> Void

    var body: some View {
        let isDark = theme.isDarkMode
        let kicker = BayaanLocalizedText.t(
            engine,
            "home:hero.continueListening",
            language: language,
            en: "CONTINUE LISTENING",
            ar: "متابعة الاستماع"
        )
        let surahName = M5Formatting.surahDisplayName(surah, language: language)
        let reciterName = M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)

        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                Text(kicker)
                    .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .bold, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(BayaanScale.ms(0.8), for: language))
                    .foregroundStyle(labelColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)

                Spacer(minLength: BayaanScale.ms(6))

                recitationRow(surahName: surahName, reciterName: reciterName)

                Spacer(minLength: BayaanScale.ms(6))

                ContinueListeningProgressBar(
                    savedPositionMs: entry.positionMs,
                    savedDurationMs: entry.durationMs,
                    isCurrentTrack: isCurrentTrack,
                    timeClock: timeClock,
                    fillColor: theme.text,
                    trackColor: isDark ? Color.white.opacity(0.15) : Color.black.opacity(0.10)
                )
            }
            .padding(BayaanScale.ms(14))
            .frame(maxWidth: .infinity, minHeight: BayaanScale.ms(150))
            .background {
                ZStack {
                    Color(bayaanHex: isDark ? "#111118" : "#f0eff5")
                    FWRibbonBackgroundCanvas(isDark: isDark)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous))
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.98))
        .accessibilityLabel("\(kicker): \(surahName), \(reciterName)")
    }

    private var labelColor: Color {
        theme.isDarkMode ? Color.white.opacity(0.50) : Color.black.opacity(0.45)
    }

    private func recitationRow(surahName: String, reciterName: String) -> some View {
        HStack(spacing: BayaanScale.ms(12)) {
            HomeReciterPortraitView(
                reciterId: reciter.id,
                slug: reciter.slug,
                name: reciter.name,
                imageUrl: reciter.imageUrl
            )
            .frame(width: BayaanScale.ms(56), height: BayaanScale.ms(56))
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                Text(surahName)
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(theme.isDarkMode ? Color.white : Color(bayaanHex: "#1a1a2e"))
                    .lineLimit(1)
                Text(reciterName)
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                    .foregroundStyle(labelColor)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            BayaanIconView(
                isPlaying ? .pause : .play,
                size: BayaanScale.ms(18),
                color: theme.background
            )
            .frame(width: BayaanScale.ms(48), height: BayaanScale.ms(48))
            .background(theme.text, in: Circle())
        }
    }
}

/// How much of the recitation has been heard: the saved position, or the live one while it is in
/// the player. A view of its own, so that playback ticks redraw only the bar.
private struct ContinueListeningProgressBar: View {
    let savedPositionMs: UInt64
    let savedDurationMs: UInt64
    let isCurrentTrack: Bool
    let timeClock: PlaybackTimeClock
    let fillColor: Color
    let trackColor: Color

    @State private var liveFraction: Double?
    @State private var clockToken: UUID?

    var body: some View {
        let fraction = liveFraction ?? SurahsListeningHero.progressFraction(
            positionMs: savedPositionMs,
            durationMs: savedDurationMs
        )
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(trackColor)
                Capsule().fill(fillColor)
                    .frame(width: geo.size.width * fraction)
            }
        }
        .frame(height: BayaanScale.ms(4))
        .onAppear { followClockIfCurrent() }
        .onDisappear { stopFollowingClock() }
        .onChange(of: isCurrentTrack) { _, _ in followClockIfCurrent() }
    }

    private func followClockIfCurrent() {
        guard isCurrentTrack else {
            stopFollowingClock()
            liveFraction = nil
            return
        }
        guard clockToken == nil else { return }
        clockToken = timeClock.addObserver { positionMs, durationMs in
            guard durationMs > 0 else { return }
            // Whole percents only: the clock ticks several times a second.
            let fraction = SurahsListeningHero.progressFraction(positionMs: positionMs, durationMs: durationMs)
            let rounded = (fraction * 100).rounded() / 100
            if liveFraction != rounded {
                liveFraction = rounded
            }
        }
    }

    private func stopFollowingClock() {
        if let token = clockToken {
            timeClock.removeObserver(token)
            clockToken = nil
        }
    }
}

// MARK: - Vibrant Mesh Surah Card (`develop-ref/components/cards/SurahCard.tsx` 1:1)

/// A card button whose long-press runs its own action, and then not the tap as well.
private struct SurahCardButton<Label: View>: View {
    let scaleTo: CGFloat
    let onTap: () -> Void
    let onLongPress: (() -> Void)?
    let longPressActionName: String
    @ViewBuilder let label: () -> Label

    @State private var didLongPress = false

    var body: some View {
        let button = Button {
            // A button also fires when the finger lifts after a long-press.
            guard !didLongPress else {
                didLongPress = false
                return
            }
            onTap()
        } label: {
            label()
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: scaleTo))

        if let onLongPress {
            button
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.5)
                        .onChanged { _ in didLongPress = false }
                        .onEnded { _ in
                            didLongPress = true
                            #if os(iOS)
                            BayaanHaptics.impact(.medium)
                            #endif
                            onLongPress()
                        }
                )
                .accessibilityAction(named: Text(verbatim: longPressActionName)) { onLongPress() }
        } else {
            button
        }
    }
}

public struct SurahGridCardView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let surah: SurahMeta
    public let theme: BayaanTheme
    public let language: LanguageCode
    public let engine: (any BayaanEngineProtocol)?
    public let isCurrentTrack: Bool
    public let isPlaying: Bool
    public let isLoved: Bool
    public let isDownloaded: Bool
    public let isDownloading: Bool
    public let downloadProgress: Double
    public let onTap: () -> Void
    public let onPlayAudio: () -> Void
    public let onOpenMushaf: (() -> Void)?
    public let optionsMenu: OptionsMenuModel?
    public let onLongPress: (() -> Void)?

    /// Long-press, first match wins:
    /// - `onLongPress` runs that action, which should be playback (`SurahsView.tsx`).
    /// - `optionsMenu` opens the options, which the card then also offers from a `•••` button.
    /// - Otherwise a small menu: Read in Mushaf (only with `onOpenMushaf`), Play and Share.
    public init(
        surah: SurahMeta,
        theme: BayaanTheme,
        language: LanguageCode = .en,
        engine: (any BayaanEngineProtocol)? = nil,
        isCurrentTrack: Bool = false,
        isPlaying: Bool = false,
        isLoved: Bool = false,
        isDownloaded: Bool = false,
        isDownloading: Bool = false,
        downloadProgress: Double = 0,
        onTap: @escaping () -> Void,
        onPlayAudio: @escaping () -> Void,
        onOpenMushaf: (() -> Void)? = nil,
        optionsMenu: OptionsMenuModel? = nil,
        onLongPress: (() -> Void)? = nil
    ) {
        self.surah = surah
        self.theme = theme
        self.language = language
        self.engine = engine
        self.isCurrentTrack = isCurrentTrack
        self.isPlaying = isPlaying
        self.isLoved = isLoved
        self.isDownloaded = isDownloaded
        self.isDownloading = isDownloading
        self.downloadProgress = downloadProgress
        self.onTap = onTap
        self.onPlayAudio = onPlayAudio
        self.onOpenMushaf = onOpenMushaf
        self.optionsMenu = optionsMenu
        self.onLongPress = onLongPress
    }

    private var idString: String {
        engine.map { M5Formatting.formatInt(Int(surah.id), engine: $0) } ?? "\(surah.id)"
    }

    private var displayName: String {
        M5Formatting.surahDisplayName(surah, language: language)
    }

    private var secondaryLabel: String {
        M5Formatting.surahMeaning(surah, language: language)
            ?? engine.map { M5Formatting.versesCountLabel(surah.versesCount, engine: $0, language: language) }
            ?? "\(surah.versesCount) verses"
    }

    /// With options, the bars take the place of the `•••` button and are drawn by it.
    private var showsPlayingBars: Bool {
        isCurrentTrack && optionsMenu == nil
    }

    public var body: some View {
        interactiveCard
            .overlay(alignment: .bottomTrailing) {
                if let optionsMenu {
                    optionsButton(optionsMenu)
                }
            }
    }

    @ViewBuilder
    private var interactiveCard: some View {
        if let onLongPress {
            cardButton(
                onLongPress: onLongPress,
                longPressActionName: localized("home:surahItem.a11yPlayAction", en: "Play", ar: "تشغيل")
            )
        } else if let optionsMenu {
            if BayaanOptionsMenuPlatform.prefersNativeMenu(horizontalSizeClass: horizontalSizeClass) {
                OptionsMenuView(model: optionsMenu, trigger: .longPress, forceNativeMenu: true) {
                    cardButton()
                }
            } else {
                cardButton(
                    onLongPress: { sheetCoordinator?.present(.surahOptions(model: optionsMenu)) },
                    longPressActionName: moreOptionsLabel
                )
            }
        } else {
            cardButton()
                .contextMenu { defaultMenu }
        }
    }

    private func cardButton(
        onLongPress: (() -> Void)? = nil,
        longPressActionName: String = ""
    ) -> some View {
        SurahCardButton(
            scaleTo: 0.96,
            onTap: onTap,
            onLongPress: onLongPress,
            longPressActionName: longPressActionName
        ) {
            cardFace
        }
        .accessibilityLabel("\(idString). \(displayName), \(secondaryLabel)")
        .accessibilityIdentifier("surah_card_\(surah.id)")
    }

    private func optionsButton(_ model: OptionsMenuModel) -> some View {
        OptionsMenuView(
            model: model,
            accessibilityLabel: moreOptionsLabel,
            accessibilityIdentifier: "surah_card_options_\(surah.id)"
        ) {
            Group {
                if isCurrentTrack {
                    PlayerNowPlayingIndicator(isPlaying: isPlaying, surahId: Int(surah.id))
                } else {
                    BayaanExtendedIconView(
                        .featherMoreHorizontal,
                        size: BayaanScale.ms(16),
                        color: theme.textSecondary
                    )
                }
            }
            .padding(BayaanScale.ms(6))
            .frame(
                minWidth: BayaanScale.ms(40),
                minHeight: BayaanScale.ms(36),
                alignment: .bottomTrailing
            )
            .contentShape(Rectangle())
        }
        // The native menu redraws its label only when its entries change.
        .id("\(isCurrentTrack)-\(isPlaying)")
    }

    @ViewBuilder
    private var defaultMenu: some View {
        if let onOpenMushaf {
            Button(
                localized("sheets:whichAyah.openMushaf", en: "Open in mushaf", ar: "افتح في المصحف"),
                systemImage: "book.pages",
                action: onOpenMushaf
            )
        }
        Button(language == .ar ? "تشغيل التلاوة" : "Play Recitation", systemImage: "play.fill", action: onPlayAudio)
        if let engine {
            Button(
                localized("common:actions.share", en: "Share", ar: "مشاركة"),
                systemImage: "square.and.arrow.up"
            ) {
                M5ShareSheetPresenter.present(items: [engine.shareSurahUrl(surah: surah.id, ayah: nil)])
            }
        }
    }

    private var moreOptionsLabel: String {
        localized("home:surahItem.moreOptions", en: "More options", ar: "خيارات إضافية")
    }

    private func localized(_ key: String, en: String, ar: String) -> String {
        BayaanLocalizedText.t(engine, key, language: language, en: en, ar: ar)
    }

    private var cardFace: some View {
        let meshPalette: BayaanMeshPalette = {
            if let engine {
                let rust = engine.meshPaletteForSurah(surah.id)
                if rust.colors.count >= 4 {
                    return BayaanMeshPalette(rust.colors[0], rust.colors[1], rust.colors[2], rust.colors[3])
                }
            }
            return SurahMeshPalettes.palette(forSurah: Int(surah.id))
        }()
        let radius = BayaanScale.ms(20)

        let surahAccent = Color(bayaanHex: meshPalette.c0)
        return ZStack {
            SurahGradientMesh(palette: meshPalette, isDark: theme.isDarkMode)

            // Top-left plain Surah Number (NO octagram badge!) & Top-right Makkah/Madinah glyph
            VStack {
                HStack(alignment: .top) {
                    Text(idString)
                        .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                        .frame(minWidth: BayaanScale.ms(16), minHeight: BayaanScale.ms(16))

                    Spacer()

                    BayaanIconView(
                        surah.revelationPlace == .makkah ? .makkah : .madinah,
                        size: BayaanScale.ms(15),
                        color: theme.text.opacity(0.90),
                        secondaryColor: theme.background
                    )
                    .padding(BayaanScale.ms(3))
                    .opacity(0.80)
                }
                Spacer()

                // Bottom status row (heart/download left, animated NowPlayingIndicator right)
                if isLoved || isDownloaded || isDownloading || showsPlayingBars {
                    HStack(spacing: BayaanScale.ms(4)) {
                        if isLoved {
                            M5FeatherIconView(.heart, size: BayaanScale.ms(11), color: theme.text, filled: true)
                        }
                        if isDownloading {
                            M5CircularProgressRing(
                                progress: downloadProgress,
                                size: BayaanScale.ms(11),
                                strokeWidth: 1.5,
                                color: theme.textSecondary
                            )
                        } else if isDownloaded {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: BayaanScale.ms(11)))
                                .foregroundStyle(theme.textSecondary)
                        }
                        Spacer()
                        if showsPlayingBars {
                            PlayerNowPlayingIndicator(isPlaying: isPlaying, surahId: Int(surah.id))
                        }
                    }
                }
            }
            .padding(BayaanScale.ms(4))

            // Center Calligraphy + 30% Divider + Name + Meaning
            VStack(spacing: 0) {
                Text(BayaanSurahCalligraphy.glyph(for: surah.id))
                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(26)))
                    .foregroundStyle(isCurrentTrack ? theme.readableAccent() : theme.text)
                    .shadow(color: .black.opacity(0.10), radius: 2, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.bottom, BayaanScale.ms(2))

                GeometryReader { divGeo in
                    Rectangle()
                        .fill(surahAccent.opacity(0.15))
                        .frame(width: divGeo.size.width * 0.30, height: 1)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .frame(height: 1)
                .padding(.vertical, BayaanScale.ms(2))

                if isCurrentTrack {
                    M5GradientText(
                        displayName,
                        font: BayaanFont.ui(size: BayaanScale.ms(12), weight: .bold, language: language),
                        seed: Int(surah.id)
                    )
                } else {
                    Text(displayName)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .bold, language: language))
                        .tracking(BayaanTypographyRegistry.safeTracking(0.2, for: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                }

                Text(secondaryLabel)
                    .font(BayaanFont.ui(size: BayaanScale.ms(9), weight: .medium, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(0.1, for: language))
                    .foregroundStyle(theme.textSecondary.opacity(0.90))
                    .lineLimit(1)
            }
            .padding(BayaanScale.ms(6))
        }
        .frame(height: BayaanScale.ms(120))
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - Makkah (Kaaba) & Madinah (Green Dome) Vector Glyphs (Preserved Public Compatibility)

public struct RevelationPlaceGlyph: View {
    public let place: RevelationPlace
    public let size: CGFloat
    public let color: Color
    public let secondaryColor: Color

    public init(place: RevelationPlace, size: CGFloat, color: Color, secondaryColor: Color = .clear) {
        self.place = place
        self.size = size
        self.color = color
        self.secondaryColor = secondaryColor
    }

    public var body: some View {
        BayaanIconView(
            place == .makkah ? .makkah : .madinah,
            size: size,
            color: color,
            secondaryColor: secondaryColor
        )
    }
}
