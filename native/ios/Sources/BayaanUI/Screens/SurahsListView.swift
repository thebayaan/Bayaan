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
                let kicker = SurahsHeroText.continueReading(engine: engine, language: language)
                return (matched, kicker, page)
            }
        }
        let surah = lookup[cachedSotdId] ?? allSurahs[0]
        let kicker = SurahsHeroText.surahOfTheDay(engine: engine, language: language)
        return (surah, kicker, nil)
    }

    /// Two cards per row on phones and in the narrowest iPad windows (`SurahsView.tsx` `tabletColumns`).
    static func cardColumnCount(paneWidth: CGFloat, isTablet: Bool) -> Int {
        guard isTablet else { return 2 }
        return HomeShelfSizing.computeGridLayout(
            containerWidth: paneWidth,
            minCardWidth: BayaanScale.ms(150),
            horizontalPadding: BayaanScale.ms(16),
            gap: BayaanScale.ms(12),
            minColumns: 2
        ).columns
    }

    public var body: some View {
        GeometryReader { proxy in
            let viewportWidth = max(320, proxy.size.width)
            let isTablet = BayaanScale.isTablet || sizeClass == .regular || viewportWidth >= 720
            let listColumnCount = isTablet ? max(1, Int((viewportWidth - 32 + 24) / (300 + 24))) : 1
            let cardColumnCount = Self.cardColumnCount(paneWidth: proxy.size.width, isTablet: isTablet)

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
                // Room for the phone's tab bar and mini player. The iPad has both in its sidebar.
                .padding(.bottom, BayaanScale.isTablet ? 0 : 108)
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
            refreshDynamicHeroState()
        }
        .onAppear {
            refreshDynamicHeroState()
        }
        .modifier(SurahBrowsePreferencesLoader { loadPersistedPreferences() })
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
                        SurahBrowsePreferences.save(option, engine: engine)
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
                    SurahBrowsePreferences.save(next, engine: engine)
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
            // No now-playing mark: these cards stand for the surah, not for one recitation of it.
            ForEach(orderedSurahs) { surah in
                SurahGridCardView(
                    surah: surah,
                    theme: theme,
                    language: language,
                    engine: engine,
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
        let title: String?
        let surahIds: [UInt16]
    }

    private func groupBuiltListForPinnedSections(_ built: BuiltSurahListModel) -> [PinnedJuzGroup] {
        var groups: [PinnedJuzGroup] = []
        var currentJuz: UInt8? = nil
        var currentTitle: String? = nil
        var currentKey: String = "group-initial"
        var currentIds: [UInt16] = []

        func flush() {
            guard !currentIds.isEmpty else { return }
            groups.append(
                PinnedJuzGroup(
                    id: currentKey,
                    juz: currentJuz,
                    title: currentTitle,
                    surahIds: currentIds
                )
            )
            currentIds = []
        }

        for row in built.items {
            switch row {
            case let .juzHeader(juz, _, labelEn, labelAr, key):
                flush()
                currentJuz = juz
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
                    juzSectionHeaderView(juz: juz, title: title)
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

    private func juzSectionHeaderView(juz: UInt8, title: String) -> some View {
        HStack {
            Text(language == .ar ? title : title.uppercased())
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                .tracking(BayaanTypographyRegistry.safeTracking(0.8, for: language))
                .foregroundStyle(theme.textSecondary)

            Spacer()
        }
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.top, BayaanScale.ms(14))
        .padding(.bottom, BayaanScale.ms(6))
        .background(theme.background.opacity(0.96))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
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
                case let .juzHeader(juz, _, labelEn, labelAr, _):
                    let title = M5Formatting.juzLabel(juz: juz, labelEn: labelEn, labelAr: labelAr, language: language)
                    juzSectionHeaderView(juz: juz, title: title)

                case let .surahRow(_, cells, hasJuzStarts, _):
                    HStack(alignment: .top, spacing: 24) {
                        ForEach(0..<columnCount, id: \.self) { colIndex in
                            if colIndex < cells.count, let surah = lookup[cells[colIndex].surahId] {
                                let cell = cells[colIndex]
                                VStack(alignment: .leading, spacing: 0) {
                                    if hasJuzStarts {
                                        if let juz = cell.juzStart {
                                            let juzTitle = M5Formatting.juzLabel(juz: juz, labelEn: "", labelAr: "", language: language)
                                            Text(language == .ar ? juzTitle : juzTitle.uppercased())
                                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                                .tracking(BayaanTypographyRegistry.safeTracking(0.8, for: language))
                                                .foregroundStyle(theme.textSecondary)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(.leading, BayaanScale.ms(12))
                                                .padding(.top, BayaanScale.ms(14))
                                                .padding(.bottom, BayaanScale.ms(2))
                                                .accessibilityAddTraits(.isHeader)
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
                BayaanAnalytics.track(.shareCreated(url: url))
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
        if let savedMode = SurahBrowsePreferences.viewMode(engine: engine), savedMode != viewMode {
            viewMode = savedMode
        }
        if let savedSort = SurahBrowsePreferences.sortOption(engine: engine), savedSort != sortOption {
            sortOption = savedSort
        }
    }
}
