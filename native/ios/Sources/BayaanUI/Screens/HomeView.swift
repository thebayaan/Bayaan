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
///   and the same `ms(16)` margin for heroes, titles and cards.
/// - Long-press `HomeCardOptionsSheetView` (Rust `resolveHomeCardOptions`) + `AdhkarSessionOptionsSheetView`
///   + iPad `.contextMenu` + `HomeAddToPlaylistSheetView`.
public struct HomeView: View {
    @Environment(\.bayaanTheme) var theme
    @Environment(\.bayaanLanguage) var language
    @Environment(\.bayaanSheetCoordinator) var sheetCoordinator
    @Environment(\.bayaanZoomNamespace) var zoomNamespace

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
    /// False while Home stays mounted behind another tab, which stops its animations.
    public let isTabActive: Bool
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
    /// Continue Listening cards: one per reciter or upload, newest first.
    @State var recentEntries: [ListeningHistoryRecord] = []
    @State var recitersById: [String: CatalogReciter] = [:]
    @State var surahNamesById: [UInt16: String] = [:]
    @State var favoriteReciterIds: Set<String> = []
    @State var uploadsById: [String: UserUploadRecord] = [:]
    @State var lovedSurahRecords: [FavoriteSurahRecord] = []
    @State var lovedUploadPrefIds: Set<String> = []
    @State private var refreshFeedTask: Task<Void, Never>?
    @State private var feedRefresh = HomeFeedRefreshState()
    @State var isRandomLoading = false
    @State private var isScreenActive = true
    @State var cardOptionsRequest: HomeCardOptionsRequest?
    @State var showAdhkarSessionOptions = false
    @State var addToPlaylistRequest: HomeAddToPlaylistRequest?
    @State var coordinator = AdhkarPlaybackCoordinator.shared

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
        isTabActive: Bool = true,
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
        self.isTabActive = isTabActive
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

    var isOnScreen: Bool {
        isScreenActive && isTabActive
    }

    public var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let isTablet = HomeShelfSizing.usesTabletLayout(paneWidth: width, isPad: BayaanScale.isTablet)
            let horizontalInset = BayaanScale.ms(16)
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
                                isScreenActive: isOnScreen,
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
                            HomeFeedPlaceholderView(hasFailed: feedRefresh.hasFailed, engine: engine) {
                                scheduleRefreshFeed()
                            }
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
                        scheduleRefreshFeed()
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
                collectionStore?.refreshFromEngine()
                scheduleRefreshFeed()
            }
        }
        .onAppear {
            isScreenActive = true
            coordinator.hydrateIfNeeded(engine: engine)
            coordinator.dropStaleSession(engine: engine, player: player)
            if feed == nil || feedRefresh.isPending {
                scheduleRefreshFeed()
            }
        }
        .onDisappear {
            isScreenActive = false
            feedRefresh.suspend()
            refreshFeedTask?.cancel()
            refreshFeedTask = nil
        }
        .onChange(of: hydrationRevision) { _, _ in
            scheduleRefreshFeed()
        }
        .onChange(of: language) { _, _ in
            scheduleRefreshFeed()
        }
        .onChange(of: coordinator.sessionRevision) { _, _ in
            scheduleRefreshFeed()
        }
        .onChange(of: collectionReactivityToken) { _, _ in
            scheduleRefreshFeed()
        }
        .onChange(of: player.currentTrackSummary?.id) { _, _ in
            scheduleRefreshFeed()
        }
        .onChange(of: player.lovedTrackIDs) { _, _ in
            scheduleRefreshFeed()
        }
        .onChange(of: player.currentPlaybackStatus) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
        .onChange(of: player.activeChannel) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
    }

    private var collectionReactivityToken: HomeCollectionReactivityToken {
        HomeCollectionReactivityToken(store: collectionStore)
    }

    // MARK: - Rust Feed Hydration

    func scheduleRefreshFeed() {
        guard isScreenActive else {
            feedRefresh.postpone()
            return
        }
        refreshFeedTask?.cancel()
        let generation = feedRefresh.start()
        refreshFeedTask = Task { @MainActor in
            await refreshFeed(generation: generation)
        }
    }

    private func refreshFeed(generation: UInt64) async {
        let engineRef = engine
        let seed = HomeSession.seed
        let opens = HomeSession.openCount(engine: engine)
        let adhkarSummary = coordinator.activeSessionSummary
        let audioPlaying = player.currentPlaybackStatus == .playing
        let now = LocalTimeContext.now()
        let activeLanguage = language

        let result: (
            feed: HomeRichFeedModel?,
            recents: [ListeningHistoryRecord],
            reciters: [String: CatalogReciter],
            surahs: [UInt16: String],
            favIds: Set<String>,
            uploads: [String: UserUploadRecord],
            lovedSurahs: [FavoriteSurahRecord],
            lovedUploadPrefs: Set<String>
        ) = await Task.detached(priority: .userInitiated) {
            let options = HomeFeedOptionsModel(
                sessionSeed: seed,
                recitersViewOpenCount: opens,
                timestampsRegistryLoaded: true,
                activeAdhkarSession: adhkarSummary,
                isAudioPlaying: audioPlaying,
                recentLimit: HomeRecents.historyLimit
            )
            let built = try? engineRef.buildRichHomeFeed(time: now, options: options)
            let recents = HomeRecents.collapse(
                built?.shelves.first(where: { $0.kind == .continueListening })?.listeningHistory ?? []
            )

            var rMap: [String: CatalogReciter] = [:]
            if let built {
                for shelf in built.shelves {
                    // A favourite who left the catalogue has no recordings here and only a stand-in
                    // name, which must not replace the one saved with a recent card.
                    for r in shelf.reciters where !r.rewayat.isEmpty {
                        rMap[r.id] = r
                    }
                }
            }
            for hist in recents where rMap[hist.reciterId] == nil {
                if let rec = try? engineRef.reciter(id: hist.reciterId) {
                    rMap[rec.id] = rec
                }
            }

            var sMap: [UInt16: String] = [:]
            for s in engineRef.surahs() {
                sMap[s.id] = M5Formatting.surahDisplayName(s, language: activeLanguage)
            }

            let favs = Set(((try? engineRef.listFavoriteReciters()) ?? []).map(\.reciterId))
            let uploadRecords = (try? engineRef.listUserUploads()) ?? []
            let uploadMap = Dictionary(uniqueKeysWithValues: uploadRecords.map { ($0.id, $0) })
            let loved = (try? engineRef.listFavoriteSurahs()) ?? []
            var lovedUploadPrefs: Set<String> = []
            for upload in uploadRecords {
                if ((try? engineRef.getPreference(key: "loved_upload:upload-\(upload.id)")) ?? nil) == "1" {
                    lovedUploadPrefs.insert(upload.id)
                }
            }
            return (built, recents, rMap, sMap, favs, uploadMap, loved, lovedUploadPrefs)
        }.value

        // A failed load keeps the shelves that are on screen.
        guard feedRefresh.finish(generation: generation, loaded: result.feed != nil) else { return }
        feed = result.feed
        recentEntries = result.recents
        recitersById = result.reciters
        surahNamesById = result.surahs
        favoriteReciterIds = result.favIds
        uploadsById = result.uploads
        lovedSurahRecords = result.lovedSurahs
        lovedUploadPrefIds = result.lovedUploadPrefs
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
