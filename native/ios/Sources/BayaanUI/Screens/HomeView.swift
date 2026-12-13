import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Backwards-Compatible Home Summary Models

public struct HomeRecentListeningItem: Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let surahId: UInt16
    public let reciterName: String
    public let progress: Double

    public init(
        id: String,
        title: String,
        subtitle: String,
        surahId: UInt16,
        reciterName: String,
        progress: Double
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.surahId = surahId
        self.reciterName = reciterName
        self.progress = progress
    }
}

public struct HomeReciterSummary: Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let rewayahLabel: String
    public let imageUrl: String?

    public init(id: String, name: String, rewayahLabel: String = "Hafs 'an 'Asim", imageUrl: String? = nil) {
        self.id = id
        self.name = name
        self.rewayahLabel = rewayahLabel
        self.imageUrl = imageUrl
    }
}

public struct HomeCollectionItem: Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let reciters: [HomeReciterSummary]

    public init(id: String, title: String, reciters: [HomeReciterSummary]) {
        self.id = id
        self.title = title
        self.reciters = reciters
    }
}

public struct HomePlaylistItem: Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let itemCount: Int
    public let colorHex: String

    public init(id: String, name: String, itemCount: Int, colorHex: String) {
        self.id = id
        self.name = name
        self.itemCount = itemCount
        self.colorHex = colorHex
    }
}

// MARK: - 1:1 Production Home Screen (All 12 `branding.js` Shelves + Hero Section, Zero Khatmah/Reminders/Onboarding)

/// Production Home Screen hydrated 100% from Rust `engine.buildRichHomeFeed(time:options:)`:
/// - `HomeHeroSectionView`: `BrowseAllHero` (150pt animated 20-col mosaic) + `RandomRecitationHero`
///   (75pt `fw-ribbon` Bezier card via Rust `pickRandomRecitations`), stacked on phone and **2:1 hero row** on iPad.
/// - All **12 `branding.js` shelves** in exact Rust order (`continue-listening`, `new-to-quran`,
///   `favorites`, `featured`, `adhkar`, `follow-along`, `playlists`, `exclusives`, `tajweed`,
///   `memorization`, `rewayat`, `collection`) — **ZERO** Khatmah / Reminders / Onboarding banners.
/// - Exact horizontal shelf peek formula via Rust `computeIpadShelfLayout(paneWidth:)` (`peek = 0.3`)
///   and responsive iPad margins (`24/32/40pt`).
/// - Long-press `HomeCardOptionsSheetView` (Rust `resolveHomeCardOptions`) + `AdhkarSessionOptionsSheetView`
///   + iPad `.contextMenu` + `HomeAddToPlaylistSheetView`.
public struct HomeView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace

    private static let openCountPreferenceKey = "home.reciters_view_open_count"

    private static func initialSessionSeed() -> Int64 {
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-BayaanHomeSeed"),
           idx + 1 < args.count,
           let seed = Int64(args[idx + 1]) {
            return seed
        }
        return Int64(Date().timeIntervalSince1970)
    }

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    public let lastReadPage: UInt16
    public let favoriteReciters: [HomeReciterSummary]
    public let totalRecitersCount: Int
    public let collections: [HomeCollectionItem]
    public let playlists: [HomePlaylistItem]
    public let collectionStore: UserCollectionStore?
    public let hydrationRevision: Int
    public let showAllSurahsHero: Bool
    public let showFloatingSettingsButton: Bool
    public let onOpenMushafPage: (UInt16) -> Void
    public let onOpenSurahInMushaf: (UInt16) -> Void
    public let onOpenSurahsBrowse: (() -> Void)?
    public let onOpenRecitersBrowse: () -> Void
    public let onOpenReciter: (HomeReciterSummary) -> Void
    public let onOpenRewayah: (String) -> Void
    public let onOpenAdhkar: (String?) -> Void
    public let onOpenAdhkarSession: ((_ listId: String, _ dhikrId: String?) -> Void)?
    public let onOpenSettings: () -> Void
    public let onOpenCollection: (String) -> Void
    public let onOpenPlaylist: (String) -> Void
    public let onWillZoomFromSource: ((String?) -> Void)?

    @State private var feed: HomeRichFeedModel?
    @State private var recitersById: [String: CatalogReciter] = [:]
    @State private var surahNamesById: [UInt16: String] = [:]
    @State private var favoriteReciterIds: Set<String> = []
    @State private var uploadsById: [String: UserUploadRecord] = [:]
    @State private var sessionSeed: Int64 = Self.initialSessionSeed()
    @State private var openCount: UInt32 = 0
    @State private var hasIncrementedOpenCount = false
    @State private var isRandomLoading = false
    @State private var isScreenActive = true
    @State private var cardOptionsRequest: HomeCardOptionsRequest?
    @State private var showAdhkarSessionOptions = false
    @State private var addToPlaylistRequest: HomeAddToPlaylistRequest?
    @State private var coordinator = AdhkarPlaybackCoordinator.shared

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        lastReadPage: UInt16 = 1,
        favoriteReciters: [HomeReciterSummary] = Self.defaultReciters,
        totalRecitersCount: Int = 224,
        collections: [HomeCollectionItem] = Self.defaultCollections,
        playlists: [HomePlaylistItem] = Self.defaultPlaylists,
        collectionStore: UserCollectionStore? = nil,
        hydrationRevision: Int = 0,
        showAllSurahsHero: Bool = false,
        showFloatingSettingsButton: Bool = false,
        onOpenMushafPage: @escaping (UInt16) -> Void = { _ in },
        onOpenSurahInMushaf: @escaping (UInt16) -> Void = { _ in },
        onOpenSurahsBrowse: (() -> Void)? = nil,
        onOpenRecitersBrowse: @escaping () -> Void = {},
        onOpenReciter: @escaping (HomeReciterSummary) -> Void = { _ in },
        onOpenRewayah: @escaping (String) -> Void = { _ in },
        onOpenAdhkar: @escaping (String?) -> Void = { _ in },
        onOpenAdhkarSession: ((_ listId: String, _ dhikrId: String?) -> Void)? = nil,
        onOpenSettings: @escaping () -> Void = {},
        onOpenCollection: @escaping (String) -> Void = { _ in },
        onOpenPlaylist: @escaping (String) -> Void = { _ in },
        onWillZoomFromSource: ((String?) -> Void)? = nil
    ) {
        self.engine = engine
        self.player = player
        self.lastReadPage = lastReadPage
        self.favoriteReciters = favoriteReciters
        self.totalRecitersCount = totalRecitersCount
        self.collections = collections
        self.playlists = playlists
        self.collectionStore = collectionStore
        self.hydrationRevision = hydrationRevision
        self.showAllSurahsHero = showAllSurahsHero
        self.showFloatingSettingsButton = showFloatingSettingsButton
        self.onOpenMushafPage = onOpenMushafPage
        self.onOpenSurahInMushaf = onOpenSurahInMushaf
        self.onOpenSurahsBrowse = onOpenSurahsBrowse
        self.onOpenRecitersBrowse = onOpenRecitersBrowse
        self.onOpenReciter = onOpenReciter
        self.onOpenRewayah = onOpenRewayah
        self.onOpenAdhkar = onOpenAdhkar
        self.onOpenAdhkarSession = onOpenAdhkarSession
        self.onOpenSettings = onOpenSettings
        self.onOpenCollection = onOpenCollection
        self.onOpenPlaylist = onOpenPlaylist
        self.onWillZoomFromSource = onWillZoomFromSource
    }

    public var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let isTablet = width >= 700
            let pageSpacing = HomePageSpacing.forWindowWidth(width)
            let horizontalInset: CGFloat = isTablet ? pageSpacing.margin : BayaanScale.ms(16)
            let tabletShelfLayout: IpadShelfLayoutModel? = isTablet
                ? scaledTabletShelfLayout(
                    from: engine.computeIpadShelfLayout(paneWidth: Double(width)),
                    paneWidth: width
                )
                : nil

            ZStack(alignment: .topTrailing) {
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if let feed {
                            // 1. Hero Section (BrowseAllHero + RandomRecitationHero; 2:1 row on iPad)
                            HomeHeroSectionView(
                                heroBundle: feed.heroCards,
                                isTablet: isTablet,
                                paneWidth: width,
                                isScreenActive: isScreenActive,
                                engine: engine,
                                browseZoomSourceID: "home-browse-all-hero",
                                onBrowseAllReciters: {
                                    onWillZoomFromSource?("home-browse-all-hero")
                                    onOpenRecitersBrowse()
                                },
                                onRandomRecitation: {
                                    playRandomRecitation()
                                }
                            )

                            // Optional "All Surahs" hero with MushafiIcon (`BrowseAllHeroSection`)
                            if showAllSurahsHero, let onOpenSurahsBrowse {
                                BrowseAllHeroSection(
                                    model: feed.heroCards.allSurahsHero,
                                    isCompact: !isTablet,
                                    engine: engine,
                                    zoomSourceID: "home-all-surahs-hero",
                                    onPress: {
                                        onWillZoomFromSource?("home-all-surahs-hero")
                                        onOpenSurahsBrowse()
                                    }
                                )
                                .padding(.horizontal, horizontalInset)
                                .padding(.bottom, isTablet ? 20 : BayaanScale.ms(16))
                            }

                            // 2. All 12 `branding.js` Shelves in exact Rust order
                            ForEach(feed.shelves) { shelf in
                                if shouldDisplayShelf(shelf) {
                                    shelfSection(
                                        shelf,
                                        isTablet: isTablet,
                                        horizontalInset: horizontalInset,
                                        tabletLayout: tabletShelfLayout
                                    )
                                }
                            }
                        } else {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.top, 80)
                        }

                        Spacer(minLength: 120)
                    }
                }
                .background(theme.background)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("home_scroll_view")

                if showFloatingSettingsButton {
                    GlassPillButton(size: 38, action: onOpenSettings) {
                        BayaanIconView(.settings, size: 18, color: theme.text)
                    }
                    .padding(.top, 12)
                    .padding(.trailing, horizontalInset)
                    .accessibilityIdentifier("home_settings_button")
                }
            }
        }
        .background(theme.background.ignoresSafeArea())
        .sheet(
            item: Binding(
                get: { sheetCoordinator == nil ? cardOptionsRequest : nil },
                set: { if sheetCoordinator == nil { cardOptionsRequest = $0 } }
            )
        ) { request in
            HomeCardOptionsSheetView(request: request, engine: engine) { action in
                handleHomeCardAction(action, for: request)
            }
        }
        .sheet(
            isPresented: Binding(
                get: { sheetCoordinator == nil && showAdhkarSessionOptions },
                set: { if !$0 { showAdhkarSessionOptions = false } }
            )
        ) {
            if let session = coordinator.session {
                AdhkarSessionOptionsSheetView(
                    session: session,
                    engine: engine,
                    onStopSession: {
                        coordinator.stop(engine: engine, player: player)
                        Task { await refreshFeed() }
                    }
                )
            }
        }
        .sheet(
            item: Binding(
                get: { sheetCoordinator == nil ? addToPlaylistRequest : nil },
                set: { if sheetCoordinator == nil { addToPlaylistRequest = $0 } }
            )
        ) { request in
            HomeAddToPlaylistSheetView(request: request, engine: engine) { _ in
                Task { await refreshFeed() }
            }
        }
        .onAppear {
            isScreenActive = true
            coordinator.hydrateIfNeeded(engine: engine)
            if !hasIncrementedOpenCount {
                hasIncrementedOpenCount = true
                incrementAndLoadOpenCount()
            }
            Task { await refreshFeed() }
        }
        .onDisappear {
            isScreenActive = false
        }
        .onChange(of: hydrationRevision) { _, _ in
            Task { await refreshFeed() }
        }
        .onChange(of: language) { _, _ in
            Task { await refreshFeed() }
        }
        .onChange(of: coordinator.sessionRevision) { _, _ in
            Task { await refreshFeed() }
        }
        .onChange(of: player.currentPlaybackStatus) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
        .onChange(of: player.activeChannel) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
    }

    // MARK: - 12 `branding.js` Shelf Renderer

    /// Applies the iPad device's `BayaanScale.ms` density scaling (`SHELF_PADDING = ms(16)`,
    /// `TABLET_SHELF_GAP = ms(12)` matching `RecitersView.tsx:100-123` & `gridLayout.ts:58-72`)
    /// on top of Rust's unscaled layout so iPad cards align to `0px` with shelf headers (`[M9-2V-R2-04]`).
    private func scaledTabletShelfLayout(
        from base: IpadShelfLayoutModel,
        paneWidth: CGFloat
    ) -> IpadShelfLayoutModel {
        let leadingPad = Double(BayaanScale.ms(16))
        let gap = Double(BayaanScale.ms(12))
        let peek = 0.3
        let visibleWidth = max(0.0, Double(paneWidth) - leadingPad)

        let cardFit = Int(floor((visibleWidth - peek * 150.0) / (150.0 + gap)))
        let cardCols = max(2, cardFit)
        let cardWidth = max(0.0, (visibleWidth - gap * Double(cardCols)) / (Double(cardCols) + peek))

        let avatarFit = Int(floor((visibleWidth - peek * 96.0) / (96.0 + gap)))
        let avatarCols = max(2, avatarFit)
        let avatarWidth = max(0.0, (visibleWidth - gap * Double(avatarCols)) / (Double(avatarCols) + peek))

        return IpadShelfLayoutModel(
            numColumns: UInt32(cardCols),
            cardWidth: cardWidth > 0 ? cardWidth : base.cardWidth,
            avatarWidth: avatarWidth > 0 ? avatarWidth : base.avatarWidth,
            leadingPadding: leadingPad,
            gap: gap
        )
    }

    private func presentHomeCardOptions(_ request: HomeCardOptionsRequest) {
        if let sheetCoordinator {
            sheetCoordinator.present(
                .homeCardOptions(request: request) { action in
                    handleHomeCardAction(action, for: request)
                }
            )
        } else {
            cardOptionsRequest = request
        }
    }

    private func presentAdhkarSessionOptions(_ session: AdhkarPlaybackSessionModel) {
        if let sheetCoordinator {
            sheetCoordinator.present(
                .adhkarSessionOptions(session: session) {
                    coordinator.stop(engine: engine, player: player)
                    Task { await refreshFeed() }
                }
            )
        } else {
            showAdhkarSessionOptions = true
        }
    }

    private func shouldDisplayShelf(_ shelf: HomeRichShelfModel) -> Bool {
        guard shelf.enabled else { return false }
        if shelf.kind == .continueListening {
            return (shelf.showAdhkarSessionTile && coordinator.session != nil) || !shelf.listeningHistory.isEmpty
        }
        return shelf.isVisible
    }

    private static func arabicShelfTitleFallback(for kind: HomeShelfKindModel) -> String {
        switch kind {
        case .continueListening: return "متابعة الاستماع"
        case .newToQuran: return "جديد على القرآن؟ ابدأ من هنا"
        case .favorites: return "المفضلة"
        case .featured: return "قرّاء مميّزون"
        case .adhkar: return "الأذكار"
        case .followAlong: return "المتابعة مع التلاوة"
        case .playlists: return "قوائم التشغيل"
        case .exclusives: return "حصريات"
        case .tajweed: return "الأفضل للتجويد"
        case .memorization: return "الأفضل للحفظ"
        case .rewayat: return "استكشف حسب الرواية"
        case .collection: return "من مكتبتي"
        }
    }

    private func localizedSurahNumber(_ number: UInt16) -> String {
        BayaanLocalizedText.tWith(
            engine,
            "common:labels.surahNumber",
            params: [TranslationParam(key: "number", value: engine.formatNumber(Int64(number)))],
            language: language,
            en: "Surah \(number)",
            ar: "سورة \(number)"
        )
    }

    private func shelfSection(
        _ shelf: HomeRichShelfModel,
        isTablet: Bool,
        horizontalInset: CGFloat,
        tabletLayout: IpadShelfLayoutModel?
    ) -> some View {
        let shelfGap: CGFloat = isTablet
            ? CGFloat(tabletLayout?.gap ?? Double(BayaanScale.ms(12)))
            : BayaanScale.ms(8)
        let leadingPad: CGFloat = isTablet
            ? CGFloat(tabletLayout?.leadingPadding ?? Double(BayaanScale.ms(16)))
            : horizontalInset
        let shelfTitle = BayaanLocalizedText.t(
            engine,
            shelf.titleI18nKey,
            language: language,
            en: shelf.titleEn,
            ar: Self.arabicShelfTitleFallback(for: shelf.kind)
        )
        let clearActionLabel = BayaanLocalizedText.t(
            engine,
            shelf.headerAction?.labelI18nKey ?? "common:actions.clear",
            language: language,
            en: shelf.headerAction?.labelEn ?? "Clear",
            ar: "مسح"
        )
        let seeMoreActionLabel = BayaanLocalizedText.t(
            engine,
            shelf.headerAction?.labelI18nKey ?? "home:home.seeMore",
            language: language,
            en: shelf.headerAction?.labelEn ?? "See More",
            ar: "عرض المزيد"
        )

        return VStack(alignment: .leading, spacing: 0) {
            // Shelf Header
            HStack(alignment: .center) {
                Text(shelfTitle)
                    .font(BayaanFont.ui(
                        size: isTablet ? 20 : BayaanScale.ms(18),
                        weight: .semibold,
                        language: language
                    ))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)

                Spacer()

                if shelf.kind == .continueListening && !shelf.listeningHistory.isEmpty {
                    Button {
                        clearRecentListening()
                    } label: {
                        Text(clearActionLabel)
                            .font(BayaanFont.ui(
                                size: BayaanScale.ms(13),
                                weight: .medium,
                                language: language
                            ))
                            .foregroundStyle(theme.textSecondary.opacity(0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home_shelf_clear_recent")
                } else if shelf.kind == .adhkar {
                    Button {
                        onWillZoomFromSource?(nil)
                        onOpenAdhkar(nil)
                    } label: {
                        Text(seeMoreActionLabel)
                            .font(BayaanFont.ui(
                                size: BayaanScale.ms(13),
                                weight: .medium,
                                language: language
                            ))
                            .foregroundStyle(theme.textSecondary.opacity(0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home_shelf_adhkar_see_more")
                }
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.bottom, BayaanScale.ms(16))

            // Horizontal Card Strip
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: shelfGap) {
                    shelfItemsContent(shelf, isTablet: isTablet, tabletLayout: tabletLayout)
                }
                .padding(.horizontal, leadingPad)
            }
        }
        .padding(.bottom, BayaanScale.ms(24))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_shelf_\(shelf.id)")
    }

    @ViewBuilder
    private func shelfItemsContent(
        _ shelf: HomeRichShelfModel,
        isTablet: Bool,
        tabletLayout: IpadShelfLayoutModel?
    ) -> some View {
        switch shelf.variant {
        case .recent:
            if shelf.showAdhkarSessionTile, let activeSession = coordinator.session {
                let sessionZoomID = "home-adhkar-session"
                AdhkarSessionCardView(
                    session: activeSession,
                    engine: engine,
                    isScreenActive: isScreenActive,
                    tabletLayout: tabletLayout,
                    zoomSourceID: sessionZoomID,
                    onOpenSession: {
                        onWillZoomFromSource?(sessionZoomID)
                        openAdhkarSession(activeSession)
                    },
                    onTogglePlayPause: {
                        coordinator.toggle(engine: engine, player: player)
                    },
                    onLongPress: {
                        presentAdhkarSessionOptions(activeSession)
                    }
                )
                .modifier(HomeTabletContextMenuModifier(enabled: isTablet) {
                    Button(
                        BayaanLocalizedText.t(
                            engine,
                            "home:adhkar.stopSession",
                            language: language,
                            en: "Stop adhkar",
                            ar: "إنهاء الأذكار"
                        ),
                        role: .destructive
                    ) {
                        coordinator.stop(engine: engine, player: player)
                        Task { await refreshFeed() }
                    }
                })
            }

            ForEach(shelf.listeningHistory) { entry in
                let reciter = recitersById[entry.reciterId]
                let surahTitle = entry.surahNumber.flatMap { surahNamesById[$0] } ?? localizedSurahNumber(entry.surahNumber ?? 1)
                let durSec = Double(entry.durationMs) / 1000.0
                let posSec = Double(entry.positionMs) / 1000.0
                let remSec = max(0, durSec - posSec)
                let remainingLabel = engine.formatRemainingTime(
                    remainingSeconds: remSec,
                    effectiveDurationSeconds: durSec
                )
                let progress = durSec > 0 ? min(1.0, max(0.0, posSec / durSec)) : 0.0
                let isCurrent = isHistoryEntryCurrent(entry)
                let isPlaying = isCurrent && player.currentPlaybackStatus == .playing
                let optionsReq = makeOptionsRequest(forRecent: entry, reciter: reciter, surahTitle: surahTitle)
                let recentZoomID: String? = !entry.isUserUpload ? "home-recent-\(entry.id)" : nil

                HomeRecentReciterCardView(
                    entry: entry,
                    reciter: reciter,
                    surahName: surahTitle,
                    remainingLabel: remainingLabel,
                    progressFraction: progress,
                    isCurrentTrack: isCurrent,
                    isPlaying: isPlaying,
                    isScreenActive: isScreenActive,
                    tabletLayout: tabletLayout,
                    engine: engine,
                    zoomSourceID: recentZoomID,
                    onPress: {
                        if isCurrent {
                            player.dispatch(.togglePlayPause)
                        } else {
                            resumeRecentEntry(entry, reciter: reciter)
                        }
                    },
                    onArtworkPress: !entry.isUserUpload ? {
                        onWillZoomFromSource?(recentZoomID)
                        if let reciter {
                            openCatalogReciter(reciter)
                        } else if let fresh = try? engine.reciter(id: entry.reciterId) {
                            openCatalogReciter(fresh)
                        } else {
                            onOpenReciter(HomeReciterSummary(id: entry.reciterId, name: entry.artistOverride ?? entry.reciterId))
                        }
                    } : nil,
                    onLongPress: {
                        presentHomeCardOptions(optionsReq)
                    }
                )
                .modifier(HomeTabletContextMenuModifier(enabled: isTablet) {
                    contextMenuButtons(for: optionsReq)
                })
            }

        case .default, .featured:
            let isFeatured = shelf.variant == .featured
            ForEach(shelf.reciters) { reciter in
                let optionsReq = makeOptionsRequest(forReciter: reciter)
                let zoomID = "home-reciter-\(shelf.id)-\(reciter.id)"
                HomeBrowseReciterCardView(
                    reciter: reciter,
                    isFeatured: isFeatured,
                    tabletLayout: tabletLayout,
                    engine: engine,
                    zoomSourceID: zoomID,
                    onPress: {
                        onWillZoomFromSource?(zoomID)
                        openCatalogReciter(reciter)
                    },
                    onLongPress: {
                        presentHomeCardOptions(optionsReq)
                    }
                )
                .modifier(HomeTabletContextMenuModifier(enabled: isTablet) {
                    contextMenuButtons(for: optionsReq)
                })
            }

        case .circular:
            ForEach(shelf.reciters) { reciter in
                let optionsReq = makeOptionsRequest(forReciter: reciter)
                let zoomID = "home-reciter-\(shelf.id)-\(reciter.id)"
                HomeCircularReciterCardView(
                    reciter: reciter,
                    tabletLayout: tabletLayout,
                    engine: engine,
                    zoomSourceID: zoomID,
                    onPress: {
                        onWillZoomFromSource?(zoomID)
                        openCatalogReciter(reciter)
                    },
                    onLongPress: {
                        presentHomeCardOptions(optionsReq)
                    }
                )
                .modifier(HomeTabletContextMenuModifier(enabled: isTablet) {
                    contextMenuButtons(for: optionsReq)
                })
            }

        case .adhkarHorizontal:
            let cardSize = HomeShelfSizing.cardSize(
                tabletLayout: tabletLayout,
                phoneWidth: BayaanScale.ms(140),
                phoneHeight: BayaanScale.ms(100)
            )
            ForEach(shelf.adhkarCategories) { category in
                let zoomID = "home-adhkar-\(category.id)"
                AdhkarBentoCardView(
                    category: category,
                    engine: engine,
                    width: cardSize.width,
                    height: cardSize.height,
                    isTablet: false
                ) {
                    onWillZoomFromSource?(zoomID)
                    onOpenAdhkar(category.id)
                }
                .bayaanZoomSource(id: zoomID, in: zoomNamespace, cornerRadius: BayaanScale.ms(5))
            }

        case .playlist:
            ForEach(shelf.userPlaylists) { playlist in
                let zoomID = "home-playlist-\(playlist.id)"
                HomePlaylistCardView(
                    playlist: playlist,
                    tabletLayout: tabletLayout,
                    engine: engine,
                    zoomSourceID: zoomID
                ) {
                    onWillZoomFromSource?(zoomID)
                    onOpenPlaylist(playlist.id)
                }
            }

        case .rewayat:
            ForEach(shelf.rewayat) { rewayah in
                let zoomID = "home-rewayah-\(rewayah.slug)"
                HomeRewayatCardView(
                    rewayah: rewayah,
                    tabletLayout: tabletLayout,
                    engine: engine,
                    zoomSourceID: zoomID
                ) {
                    onWillZoomFromSource?(zoomID)
                    onOpenRewayah(rewayah.canonicalName)
                }
            }
        }
    }

    @ViewBuilder
    private func contextMenuButtons(for request: HomeCardOptionsRequest) -> some View {
        let plan = engine.resolveHomeCardOptions(request.input)
        ForEach(plan.actions) { action in
            Button(role: action.destructive ? .destructive : nil) {
                handleHomeCardAction(action.id, for: request)
            } label: {
                Label(
                    HomeCardActionLocalization.label(
                        for: action,
                        input: request.input,
                        engine: engine,
                        language: language
                    ),
                    systemImage: action.sfSymbol
                )
            }
        }
    }

    // MARK: - Rust Feed Hydration & Open-Count Persistence

    private func incrementAndLoadOpenCount() {
        let current = (try? engine.getPreference(key: Self.openCountPreferenceKey))
            .flatMap { UInt32($0) } ?? 0
        openCount = current
        let next = current &+ 1
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(
            key: Self.openCountPreferenceKey,
            value: String(next),
            updatedAtMs: nowMs
        )
    }

    private func refreshFeed() async {
        let engineRef = engine
        let seed = sessionSeed
        let opens = openCount
        let adhkarSummary = coordinator.activeSessionSummary
        let audioPlaying = player.currentPlaybackStatus == .playing
        let now = LocalTimeContext.now()
        let activeLanguage = language

        let result: (
            feed: HomeRichFeedModel?,
            reciters: [String: CatalogReciter],
            surahs: [UInt16: String],
            favIds: Set<String>,
            uploads: [String: UserUploadRecord]
        ) = await Task.detached(priority: .userInitiated) {
            let options = HomeFeedOptionsModel(
                sessionSeed: seed,
                recitersViewOpenCount: opens,
                timestampsRegistryLoaded: true,
                activeAdhkarSession: adhkarSummary,
                isAudioPlaying: audioPlaying,
                recentLimit: 20
            )
            let built = try? engineRef.buildRichHomeFeed(time: now, options: options)

            var rMap: [String: CatalogReciter] = [:]
            if let built {
                for shelf in built.shelves {
                    for r in shelf.reciters {
                        rMap[r.id] = r
                    }
                    for hist in shelf.listeningHistory where rMap[hist.reciterId] == nil {
                        if let rec = try? engineRef.reciter(id: hist.reciterId) {
                            rMap[rec.id] = rec
                        }
                    }
                }
            }

            var sMap: [UInt16: String] = [:]
            for s in engineRef.surahs() {
                sMap[s.id] = M5Formatting.surahDisplayName(s, language: activeLanguage)
            }

            let favs = Set(((try? engineRef.listFavoriteReciters()) ?? []).map(\.reciterId))
            let uploadMap = Dictionary(
                uniqueKeysWithValues: ((try? engineRef.listUserUploads()) ?? []).map { ($0.id, $0) }
            )
            return (built, rMap, sMap, favs, uploadMap)
        }.value

        feed = result.feed
        recitersById = result.reciters
        surahNamesById = result.surahs
        favoriteReciterIds = result.favIds
        uploadsById = result.uploads
    }

    // MARK: - Playback & Action Dispatchers

    private func playRandomRecitation() {
        guard !isRandomLoading else { return }
        isRandomLoading = true
        let seed = Int64(Date().timeIntervalSince1970 * 1000) ^ Int64.random(in: 1...999_999)
        let engineRef = engine

        Task {
            let tracks: [AudioTrack] = await Task.detached(priority: .userInitiated) {
                guard let picks = try? engineRef.pickRandomRecitations(count: 15, seed: seed),
                      !picks.isEmpty
                else {
                    return []
                }
                let surahsById = Dictionary(uniqueKeysWithValues: engineRef.surahs().map { ($0.id, $0) })
                return picks.compactMap { pick -> AudioTrack? in
                    guard let surah = surahsById[pick.surahId],
                          let url = try? engineRef.buildSurahAudioUrl(
                              reciterId: pick.reciterId,
                              rewayahId: pick.rewayatId,
                              surah: pick.surahId
                          )
                    else { return nil }
                    return AudioTrack(
                        id: "\(pick.reciterId)-\(pick.rewayatId)-\(pick.surahId)",
                        source: .main,
                        title: surah.name,
                        subtitle: surah.nameArabic,
                        artist: pick.reciterName,
                        url: url,
                        durationMs: UInt64(surah.versesCount) * 8_000,
                        surah: pick.surahId,
                        ayah: 1,
                        reciterId: pick.reciterId,
                        rewayahId: pick.rewayatId
                    )
                }
            }.value

            isRandomLoading = false
            if !tracks.isEmpty {
                player.playPlaylist(tracks: tracks, startIndex: 0, autoPlay: true)
            }
        }
    }

    private func isHistoryEntryCurrent(_ entry: ListeningHistoryRecord) -> Bool {
        guard let track = player.currentTrackSummary else { return false }
        if entry.isUserUpload, let uploadId = entry.userRecitationId {
            return track.id == "upload-\(uploadId)"
        }
        let rewayahMatches: Bool = {
            if let entryRev = entry.rewayatId, !entryRev.isEmpty,
               let trackRev = track.rewayahId, !trackRev.isEmpty
            {
                return entryRev == trackRev
            }
            return true
        }()
        return track.reciterId == entry.reciterId && track.surah == entry.surahNumber && rewayahMatches
    }

    private func resumeRecentEntry(_ entry: ListeningHistoryRecord, reciter: CatalogReciter?) {
        if entry.isUserUpload, let uploadId = entry.userRecitationId {
            if let uploads = try? engine.listUserUploads(),
               let match = uploads.first(where: { $0.id == uploadId })
            {
                let surahMeta = match.surahNumber.flatMap { try? engine.surah(number: $0) }
                _ = player.playUploadedRecitation(
                    match,
                    reciterName: entry.artistOverride,
                    surahMeta: surahMeta,
                    startPositionMs: entry.positionMs > 1000 ? entry.positionMs : 0
                )
                return
            }
        }

        let surahId = entry.surahNumber ?? 1
        guard let surah = try? engine.surah(number: surahId) else { return }
        let resolvedReciter = reciter ?? (try? engine.reciter(id: entry.reciterId))
        let stream = resolvedReciter?.rewayat.first(where: { $0.id == entry.rewayatId })
            ?? resolvedReciter?.rewayat.first
        let rewayahId = stream?.id ?? entry.rewayatId ?? BayaanAudioPlayer.defaultRewayahId
        let serverUrl = stream?.serverUrl ?? BayaanAudioPlayer.defaultAudioServer
        let reciterName = resolvedReciter?.name ?? entry.artistOverride ?? entry.reciterId

        player.playSurah(
            surah,
            reciterId: entry.reciterId,
            reciterName: reciterName,
            rewayahId: rewayahId,
            audioBaseUrl: serverUrl,
            rewayahSubtitle: stream?.displayName,
            startPositionMs: entry.positionMs > 1000 ? entry.positionMs : 0
        )
    }

    private func openCatalogReciter(_ reciter: CatalogReciter) {
        let rewayahLabel = reciter.rewayat.first?.displayName ?? "Hafs 'an 'Asim"
        onOpenReciter(
            HomeReciterSummary(
                id: reciter.id,
                name: reciter.name,
                rewayahLabel: rewayahLabel,
                imageUrl: reciter.imageUrl
            )
        )
    }

    private func openAdhkarSession(_ session: AdhkarPlaybackSessionModel) {
        let dhikrId = coordinator.currentItem?.dhikrId
        if let onOpenAdhkarSession {
            onOpenAdhkarSession(session.listId, dhikrId)
        } else {
            onOpenAdhkar(session.listId)
        }
    }

    private func clearRecentListening() {
        _ = try? engine.clearListeningHistory()
        Task { await refreshFeed() }
    }

    private func makeOptionsRequest(
        forRecent entry: ListeningHistoryRecord,
        reciter: CatalogReciter?,
        surahTitle: String
    ) -> HomeCardOptionsRequest {
        let isUpload = entry.isUserUpload || (entry.userRecitationId?.isEmpty == false)
        let upload: UserUploadRecord? = {
            guard isUpload, let uploadId = entry.userRecitationId, !uploadId.isEmpty else { return nil }
            if let cached = uploadsById[uploadId] {
                return cached
            }
            return ((try? engine.listUserUploads()) ?? []).first(where: { $0.id == uploadId })
        }()

        let uploadReciterId = upload?.reciterId.flatMap { $0.isEmpty ? nil : $0 }
        let uploadSurahId = upload?.surahNumber
        let actionReciterId: String? = isUpload
            ? uploadReciterId
            : (entry.reciterId.isEmpty ? nil : entry.reciterId)
        let actionSurahId: UInt16? = isUpload ? uploadSurahId : entry.surahNumber

        let isLoved: Bool = {
            guard let rId = actionReciterId, let sId = actionSurahId else { return false }
            return (try? engine.isLovedRecitation(
                surahNumber: sId,
                reciterId: rId,
                rewayatId: isUpload ? "" : entry.rewayatId,
                userRecitationId: isUpload ? entry.userRecitationId : nil
            )) ?? false
        }()

        let reciterName = reciter.map { M5Formatting.reciterDisplayName($0, engine: engine, language: language) }
            ?? entry.artistOverride
            ?? entry.reciterId
        let isFavorite = actionReciterId.map { favoriteReciterIds.contains($0) } ?? false
        let resolvedSurahName = entry.titleOverride
            ?? actionSurahId.flatMap { surahNamesById[$0] }
            ?? surahTitle

        let input = HomeCardOptionsInputModel(
            reciterId: entry.reciterId,
            reciterName: reciterName,
            surahId: entry.surahNumber,
            surahName: resolvedSurahName,
            rewayatId: entry.rewayatId,
            userRecitationId: isUpload ? entry.userRecitationId : nil,
            uploadResolved: upload != nil,
            uploadReciterId: uploadReciterId,
            uploadSurahId: uploadSurahId,
            isFavoriteReciter: isFavorite,
            isLoved: isLoved,
            variant: .recent
        )
        return HomeCardOptionsRequest(
            id: "recent:\(entry.id)",
            input: input,
            reciterSlug: reciter?.slug,
            reciterImageUrl: reciter?.imageUrl,
            recentEntryId: entry.id
        )
    }

    private func makeOptionsRequest(forReciter reciter: CatalogReciter) -> HomeCardOptionsRequest {
        let input = HomeCardOptionsInputModel(
            reciterId: reciter.id,
            reciterName: M5Formatting.reciterDisplayName(reciter, engine: engine, language: language),
            rewayatId: reciter.rewayat.first?.id,
            isFavoriteReciter: favoriteReciterIds.contains(reciter.id),
            isLoved: false,
            variant: .reciter
        )
        return HomeCardOptionsRequest(
            id: "reciter:\(reciter.id)",
            input: input,
            reciterSlug: reciter.slug,
            reciterImageUrl: reciter.imageUrl
        )
    }

    private func handleHomeCardAction(_ action: HomeCardActionIdModel, for request: HomeCardOptionsRequest) {
        let input = request.input
        let isUpload = input.userRecitationId?.isEmpty == false
        let actionReciterId: String? = isUpload
            ? input.uploadReciterId.flatMap { $0.isEmpty ? nil : $0 }
            : (input.reciterId.isEmpty ? nil : input.reciterId)
        let actionSurahId: UInt16? = isUpload ? input.uploadSurahId : input.surahId
        let reciter = recitersById[input.reciterId] ?? (try? engine.reciter(id: input.reciterId))

        switch action {
        case .continue:
            let isAudible = player.currentPlaybackStatus == .playing
                || player.currentPlaybackStatus == .loading
                || player.currentPlaybackStatus == .buffering
            if let entryId = request.recentEntryId,
               let recent = feed?.shelves.first(where: { $0.kind == .continueListening })?.listeningHistory.first(where: { $0.id == entryId })
            {
                // Per `RecentReciterCard.tsx:194-200, 260`: "Continue playing" never pauses or
                // reloads/rewinds an already-active track; if paused, resume in place.
                if isHistoryEntryCurrent(recent) {
                    if !isAudible {
                        player.dispatch(.play)
                    }
                } else {
                    resumeRecentEntry(recent, reciter: reciter)
                }
            } else if let surahId = input.surahId, let surah = try? engine.surah(number: surahId) {
                if let track = player.currentTrackSummary,
                   track.reciterId == input.reciterId,
                   track.surah == surahId
                {
                    if !isAudible {
                        player.dispatch(.play)
                    }
                    return
                }
                let stream = reciter?.rewayat.first(where: { $0.id == input.rewayatId }) ?? reciter?.rewayat.first
                player.playSurah(
                    surah,
                    reciterId: input.reciterId,
                    reciterName: input.reciterName,
                    rewayahId: stream?.id ?? input.rewayatId ?? BayaanAudioPlayer.defaultRewayahId,
                    audioBaseUrl: stream?.serverUrl ?? BayaanAudioPlayer.defaultAudioServer,
                    rewayahSubtitle: stream?.displayName
                )
            }

        case .queue:
            if let uploadId = input.userRecitationId,
               let upload = uploadsById[uploadId] ?? ((try? engine.listUserUploads()) ?? []).first(where: { $0.id == uploadId }),
               let fileURL = BayaanAudioURLResolver.resolveUploadedRecitationURL(localPath: upload.localPath) {
                let surahMeta = upload.surahNumber.flatMap { try? engine.surah(number: $0) }
                let track = AudioTrack(
                    id: "upload-\(upload.id)",
                    source: .main,
                    title: upload.title ?? surahMeta.map { M5Formatting.surahDisplayName($0, language: language) } ?? upload.originalFilename,
                    subtitle: upload.rewayah ?? upload.style ?? BayaanLocalizedText.t(
                        engine,
                        "sheets:uploads.upload",
                        language: language,
                        en: "Upload",
                        ar: "مرفوع"
                    ),
                    artist: input.reciterName,
                    url: fileURL.absoluteString,
                    durationMs: upload.durationMs,
                    surah: upload.surahNumber,
                    ayah: upload.startVerse,
                    localPath: fileURL.path,
                    reciterId: upload.reciterId ?? upload.customReciterId,
                    rewayahId: upload.rewayah
                )
                player.addToQueue([track], source: .main)
                return
            }
            guard let surahId = input.surahId,
                  let surah = try? engine.surah(number: surahId),
                  let url = try? engine.buildSurahAudioUrl(
                      reciterId: input.reciterId,
                      rewayahId: input.rewayatId,
                      surah: surahId
                  )
            else { return }
            let track = AudioTrack(
                id: "\(input.reciterId)-\(input.rewayatId ?? "default")-\(surahId)",
                source: .main,
                title: input.surahName ?? M5Formatting.surahDisplayName(surah, language: language),
                subtitle: surah.nameArabic,
                artist: input.reciterName,
                url: url,
                durationMs: UInt64(surah.versesCount) * 8_000,
                surah: surahId,
                ayah: 1,
                reciterId: input.reciterId,
                rewayahId: input.rewayatId
            )
            player.addToQueue([track], source: .main)

        case .reciter:
            guard let targetReciterId = actionReciterId else { return }
            onWillZoomFromSource?(nil)
            if let targetReciter = recitersById[targetReciterId] ?? (try? engine.reciter(id: targetReciterId)) {
                openCatalogReciter(targetReciter)
            } else {
                onOpenReciter(HomeReciterSummary(id: targetReciterId, name: input.reciterName))
            }

        case .favorite:
            guard let targetReciterId = actionReciterId else { return }
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            _ = try? engine.toggleFavoriteReciter(
                reciterId: targetReciterId,
                rewayatId: input.rewayatId,
                nowMs: nowMs
            )
            Task { await refreshFeed() }

        case .love:
            guard let surahId = actionSurahId, let targetReciterId = actionReciterId else { return }
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            _ = try? engine.toggleLovedRecitation(
                surahNumber: surahId,
                reciterId: targetReciterId,
                rewayatId: isUpload ? "" : input.rewayatId,
                userRecitationId: isUpload ? input.userRecitationId : nil,
                nowMs: nowMs
            )
            player.refreshLovedTracksFromEngine()
            Task { await refreshFeed() }

        case .collection:
            guard let surahId = actionSurahId, let targetReciterId = actionReciterId else { return }
            let surahLabel = surahNamesById[surahId] ?? input.surahName ?? localizedSurahNumber(surahId)
            if let sheetCoordinator {
                let audioUrl = (try? engine.buildSurahAudioUrl(
                    reciterId: targetReciterId,
                    rewayahId: input.rewayatId,
                    surah: surahId
                )) ?? ""
                let track = PlaylistTrackItem(
                    surahId: surahId,
                    surahName: surahLabel,
                    reciterId: targetReciterId,
                    reciterName: input.reciterName,
                    rewayahId: input.rewayatId ?? "",
                    audioUrl: audioUrl,
                    userRecitationId: isUpload ? input.userRecitationId : nil
                )
                sheetCoordinator.present(
                    .selectPlaylist(track: track),
                    replaceActive: true,
                    onDismiss: {
                        Task { await refreshFeed() }
                    }
                )
            } else {
                addToPlaylistRequest = HomeAddToPlaylistRequest(
                    surahId: surahId,
                    reciterId: targetReciterId,
                    rewayatId: input.rewayatId,
                    userRecitationId: isUpload ? input.userRecitationId : nil,
                    displayTitle: "\(surahLabel) · \(input.reciterName)"
                )
            }

        case .share:
            let slug = request.reciterSlug ?? reciter?.slug ?? input.reciterId
            if let surahId = input.surahId {
                let url = engine.shareRecitationUrl(
                    reciterSlug: slug,
                    surahNum: surahId,
                    rewayahId: input.rewayatId,
                    timestampSec: nil
                )
                BayaanSystemSharePresenter.presentURL(url, title: "\(input.surahName ?? localizedSurahNumber(surahId)) — \(input.reciterName)")
            } else {
                let url = engine.shareReciterUrl(slug: slug)
                BayaanSystemSharePresenter.presentURL(url, title: input.reciterName)
            }

        case .remove:
            guard let targetId = request.recentEntryId else { return }
            removeSingleListeningHistoryEntry(id: targetId)
            Task { await refreshFeed() }
        }
    }

    private func removeSingleListeningHistoryEntry(id targetId: String) {
        _ = try? engine.removeListeningHistoryEntry(id: targetId)
    }

    // MARK: - Backwards-Compatible Default Fixtures

    public static let defaultReciters: [HomeReciterSummary] = [
        HomeReciterSummary(id: "alafasy", name: "Mishary Rashid Alafasy", rewayahLabel: "Hafs 'an 'Asim"),
        HomeReciterSummary(id: "husary", name: "Mahmoud Khalil Al-Husary", rewayahLabel: "Hafs 'an 'Asim"),
        HomeReciterSummary(id: "minshawi", name: "Mohamed Siddiq Al-Minshawi", rewayahLabel: "Hafs 'an 'Asim"),
        HomeReciterSummary(id: "abdulbasit", name: "Abdul Basit 'Abdus-Samad", rewayahLabel: "Hafs · Warsh"),
        HomeReciterSummary(id: "sudais", name: "Abdur-Rahman As-Sudais", rewayahLabel: "Hafs 'an 'Asim"),
    ]

    public static let defaultCollections: [HomeCollectionItem] = [
        HomeCollectionItem(
            id: "follow-along",
            title: "Follow Along in the Mushaf",
            reciters: Array(defaultReciters.prefix(3))
        ),
        HomeCollectionItem(
            id: "featured",
            title: "Featured Reciters",
            reciters: Array(defaultReciters.dropFirst(1).prefix(3))
        ),
        HomeCollectionItem(
            id: "tajweed",
            title: "Classic Egyptian Qaris",
            reciters: [defaultReciters[1], defaultReciters[2], defaultReciters[3]]
        ),
    ]

    public static let defaultPlaylists: [HomePlaylistItem] = [
        HomePlaylistItem(id: "sleep", name: "Before Sleep", itemCount: 4, colorHex: "#6366F1"),
        HomePlaylistItem(id: "friday", name: "Friday Sunnah", itemCount: 3, colorHex: "#059669"),
        HomePlaylistItem(id: "morning-reflections", name: "Morning Reflections", itemCount: 5, colorHex: "#F59E0B"),
    ]
}

private struct HomeTabletContextMenuModifier<MenuContent: View>: ViewModifier {
    let enabled: Bool
    @ViewBuilder let menuContent: () -> MenuContent

    func body(content: Content) -> some View {
        if enabled {
            content.contextMenu {
                menuContent()
            }
        } else {
            content
        }
    }
}
