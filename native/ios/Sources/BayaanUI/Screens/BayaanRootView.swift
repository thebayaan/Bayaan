import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// Single-stack SwiftUI root shell for Bayaan 4.0:
/// - **iOS 26+**: Official `TabView` Liquid Glass chrome with an outer non-occluded floating [`MiniPlayerView`] capsule above the tab bar.
/// - **iOS 17–18 / compact macOS**: Production floating `55pt` capsule `BottomTabBar` + `50pt` `MiniPlayerView` capsule `8pt` above it.
/// - **iPad / macOS wide (`>= 768pt`)**: `BayaanTabletSidebar` rail (icon rail `< 900pt`, labelled rail `>= 900pt`) + `TabletDockedPlayer`.
public struct BayaanRootView: View {
    public let engine: any BayaanEngineProtocol
    public let slots: BayaanScreenSlots
    public let settingsStore: AppSettingsStore
    public let studyService: (any MushafStudyDataSource)?
    public let hifzController: IosRecitationController?
    public let hydrationRevision: Int
    public let showOnboarding: Bool
    public let forceShowWhatsNew: Bool
    public let onRetryFatalError: (() -> Void)?
    @State var player: BayaanAudioPlayer
    @State var collectionStore: UserCollectionStore
    @State var downloadExecutor: BayaanDownloadExecutor
    @State var sheetCoordinator: BayaanSheetCoordinator
    @State var mushafSheetCoordinator: BayaanSheetCoordinator
    @State var widgetSyncBridge: BayaanWidgetSyncBridge
    @State var carController: BayaanCarSnapshotController
    @State var whatsNewController: WhatsNewOnboardingController
    @State var networkMonitor: NetworkStatusMonitor
    @State var windowID = UUID()
    @State var analyticsCoordinator: BayaanAnalyticsPolicyCoordinator
    @State private var errorBoundary: AppErrorBoundaryState

    @State var selectedTab: BayaanTab = .home
    /// False until the first picture is up, only in the test of the mini player's bar.
    @State var showsMiniPlayerBar = BayaanRootView.miniPlayerBarDelayMs == 0
    @State var currentPage: UInt16 = 1
    @State var script: MushafScript = .madani1421
    @State var rewayah: RewayahId = .hafs
    @State var themeMode: BayaanThemeMode = .light
    @State var language: LanguageCode = .en

    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.scenePhase) var scenePhase
    @Environment(\.colorScheme) var osColorScheme

    @MainActor
    final class MiniPlayerAnchorBox {
        var rect: CGRect?
    }

    @MainActor
    final class PlayedLinks {
        private var nonces: Set<Int> = []

        /// True the first time only. A page built anew, as when a foldable opens, must not play its link again.
        func claim(_ nonce: Int) -> Bool { nonces.insert(nonce).inserted }
    }

    @MainActor
    final class HomeZoomSourceBox {
        var sourceID: String?
    }

    @MainActor
    @Observable
    final class PlayerMorphState {
        var isSurfaceMounted: Bool = false
        var progress: CGFloat = 0
        var openOnQueue: Bool = false
        /// Mounted but closed, see `parkPlayerSurface`.
        var isParked: Bool = false
        /// Raised to build the mounted player anew.
        var generation: Int = 0
        @ObservationIgnored var inputsWhenParked: ParkedPlayerInputs?
    }

    /// The pages a push can start from that are on show: a covered page gets `onDisappear`.
    @MainActor
    final class PageVisibility {
        var tabRoots: [BayaanTab: Int] = [:]
        var homeRoutePages: Int = 0
    }

    /// What the player reads only when it is built, or when one of its own sheets closes.
    struct ParkedPlayerInputs: Equatable {
        let language: LanguageCode
        let settings: AppSettingsSnapshotModel?
        let displayOptions: FullPlayerView.DisplayOptionsSnapshot
        let bookmarks: [FlatBookmarkModel]
        let highlights: [AnnotatedHighlightModel]
        let notes: [MultiVerseNoteModel]
        /// The reading aids too: transliteration and its size, and what the word grid shows.
        let textStyle: PlayerTextStyle
    }

    private let cachedActiveTabs: [BayaanTab]
    @Namespace var homeZoomNamespace
    @Namespace var searchZoomNamespace
    @State var homeZoomSourceBox = HomeZoomSourceBox()
    @State var playedLinks = PlayedLinks()
    @State var directionSyncRevision: Int = 0
    @State var showFullPlayer: Bool = false
    @State var playerMorphState = PlayerMorphState()
    @State var miniPlayerAnchorBox = MiniPlayerAnchorBox()
    @State var rootSafeAreaTop: CGFloat = 0
    @State var playerDismissCleanupTask: Task<Void, Never>?
    @State var showMushafModal: Bool = false
    @State var mushafDeepLinkTarget: MushafDeepLinkTarget?
    @State var hasEvaluatedColdMushafRestore: Bool = false
    @State var hasReceivedColdRestoreCancellingLink: Bool = false
    @State var coldLaunchRestoreTask: Task<Void, Never>?
    @State private var errorBoundaryRetryToken: Int = 0
    @State var showAdhkarModal: Bool = false
    @State var selectedAdhkarCategoryId: String?
    @State var selectedAdhkarDhikrId: String?
    @State var showRecitersModal: Bool = false
    @State var selectedRawRewayatFilter: String?
    @State var homeRoute: BayaanHomeNavigationRoute?
    @State var deepLinkNavigationNonce: Int = 0
    @State var shareCardVerse: VerseKey?
    @State var mushafShareCardVerse: VerseKey?
    @State var transientDeepLinkTheme: BayaanReadingTheme? = nil
    @State var transientDeepLinkRewayah: RewayahId? = nil
    @State var transientDeepLinkRevision: Int = 0
    @State var isSidebarCollapsed: Bool = false
    @State var selectedTabletCollectionCategory: CollectionCategoryKind?
    @State var shownTabletCollectionCategory: CollectionCategoryKind?
    @State var collectionInitialCategory: CollectionCategoryKind?
    @State var collectionResetToken: Int = 0
    /// Raised to return a tab to its first screen when it is pressed while on show.
    @State var popToRootTokens: [BayaanTab: Int] = [:]
    @State var adhkarHubSignal = RootAdhkarHubSignal()
    /// The tabs opened so far in the shells without a system tab bar, which stay mounted.
    @State var visitedTabs: Set<BayaanTab> = [.home]
    @State private var shellSizeWithoutKeyboard: CGSize = .zero
    @State var askedSurah: AskedSurah?
    @State var tabReciters: [BayaanTab: ReciterPush] = [:]
    @State var reciterAboveHomeRoute: ReciterPush?
    /// A profile asked for above a page that a push from here would replace.
    @State var coveredReciter: ReciterPush?
    @State var reciterSheetCoordinator: BayaanSheetCoordinator
    @State var pageVisibility = PageVisibility()
    /// Set while a `bayaan://player` link has the reader closed under the full player.
    @State var readerUnderPlayer: Bool = false
    @State var mushafReading = MushafReadingSession()
    @State var followAlongKeyPresses: Int = 0
    @Binding var pendingDeepLink: BayaanDeepLinkDestination?
    @Binding var pendingResolvedDeepLink: BayaanResolvedDeepLink?

    /// The surah the reader was sent to, while it stays on that surah's first page
    /// (`components/mushaf/main.tsx` `askedSurah`).
    struct AskedSurah: Equatable {
        let surahId: UInt16
        let page: UInt16
    }

    var readingThemeID: BayaanReadingThemeID {
        BayaanReadingThemeID(rawValue: settingsStore.readingTheme.rawValue) ?? .default
    }

    var effectiveMushafReadingTheme: BayaanReadingTheme {
        transientDeepLinkTheme ?? settingsStore.readingTheme
    }

    var effectiveMushafReadingThemeID: BayaanReadingThemeID {
        BayaanReadingThemeID(rawValue: effectiveMushafReadingTheme.rawValue) ?? readingThemeID
    }

    var effectiveMushafThemeMode: BayaanThemeMode {
        effectiveMushafReadingTheme.themeMode
    }

    var effectiveMushafRewayah: RewayahId {
        transientDeepLinkRewayah ?? rewayah
    }

    /// Pure helper computing the transient reading theme for a `?theme=dark|light` deep-link hint
    /// without mutating `settingsStore.readingTheme`, `themeMode`, or `user.db` (`RC-12`).
    public static func resolveTransientReadingTheme(
        for mode: ReadingThemeMode,
        currentPersisted: BayaanReadingTheme,
        engine: any BayaanEngineProtocol
    ) -> BayaanReadingTheme {
        let targetIsDark = (mode == .dark)
        if currentPersisted.isDark == targetIsDark {
            return currentPersisted
        }
        return currentPersisted.switchedMode(to: mode, using: engine)
    }

    var primaryAccent: BayaanPrimaryAccent {
        BayaanPrimaryAccent(rawValue: settingsStore.accentColor.rawValue) ?? .default
    }

    /// Shipped Bayaan has 5 tabs (Home, Surahs, Search, Collection, Settings) — sourced from Rust `shellHifzTabEnabled()`.
    private var hifzTabEnabled: Bool {
        engine.shellHifzTabEnabled()
    }

    public init(
        engine: any BayaanEngineProtocol,
        audioBackend: (any AudioExecutionBackend)? = nil,
        player: BayaanAudioPlayer? = nil,
        networkMonitor: NetworkStatusMonitor? = nil,
        slots: BayaanScreenSlots = BayaanScreenSlots(),
        settingsStore: AppSettingsStore? = nil,
        collectionStore: UserCollectionStore? = nil,
        downloadExecutor: BayaanDownloadExecutor? = nil,
        studyService: (any MushafStudyDataSource)? = nil,
        hifzController: IosRecitationController? = nil,
        widgetSyncBridge: BayaanWidgetSyncBridge? = nil,
        carController: BayaanCarSnapshotController? = nil,
        analyticsCoordinator: BayaanAnalyticsPolicyCoordinator? = nil,
        hifzTabEnabled: Bool? = nil,
        showOnboarding: Bool = false,
        forceShowWhatsNew: Bool = false,
        hydrationRevision: Int = 0,
        pendingDeepLink: Binding<BayaanDeepLinkDestination?> = .constant(nil),
        pendingResolvedDeepLink: Binding<BayaanResolvedDeepLink?> = .constant(nil),
        onRetryFatalError: (() -> Void)? = nil
    ) {
        let resolvedSettings = settingsStore ?? AppSettingsStore(engine: engine)
        let resolvedCollection = collectionStore ?? UserCollectionStore(engine: engine)
        let resolvedExecutor = downloadExecutor ?? BayaanDownloadExecutor(engine: engine)
        let resolvedPlayer = player ?? BayaanAudioPlayer(
            engine: engine,
            backend: audioBackend,
            downloadExecutor: resolvedExecutor
        )
        let resolvedSheetCoordinator = BayaanSheetCoordinator(engine: engine)
        let resolvedMushafSheetCoordinator = BayaanSheetCoordinator(engine: engine)
        let resolvedWidgetBridge = widgetSyncBridge ?? BayaanWidgetSyncBridge(
            engine: engine,
            player: resolvedPlayer,
            collectionStore: resolvedCollection
        )
        if resolvedWidgetBridge.player !== resolvedPlayer && (resolvedWidgetBridge.player == nil || player != nil) {
            resolvedWidgetBridge.player = resolvedPlayer
        }
        if resolvedWidgetBridge.collectionStore !== resolvedCollection {
            resolvedWidgetBridge.collectionStore = resolvedCollection
        }

        let resolvedCarController = carController ?? BayaanCarSnapshotController(
            engine: engine,
            player: resolvedPlayer
        )
        if resolvedCarController.player !== resolvedPlayer && (resolvedCarController.player == nil || player != nil) {
            resolvedCarController.player = resolvedPlayer
        }
        if BayaanCarSnapshotController.shared !== resolvedCarController {
            BayaanCarSnapshotController.shared = resolvedCarController
        }

        let resolvedAnalytics = analyticsCoordinator ?? BayaanAnalyticsPolicyCoordinator(
            settingsStore: resolvedSettings
        )

        self.engine = engine
        let rustTabs = engine.shellPrimaryTabs().map { spec -> BayaanTab in
            switch spec.id {
            case .home: return .home
            case .surahs: return .surahs
            case .search: return .search
            case .collection: return .collection
            case .settings: return .settings
            }
        }
        self.cachedActiveTabs = rustTabs.isEmpty ? [.home, .surahs, .search, .collection, .settings] : rustTabs
        self.slots = slots
        self.settingsStore = resolvedSettings
        self.studyService = studyService
        self.hifzController = hifzController
        self.hydrationRevision = hydrationRevision
        self.showOnboarding = showOnboarding
        self.forceShowWhatsNew = forceShowWhatsNew
        self.onRetryFatalError = onRetryFatalError
        if let hifzTabEnabled {
            let effectiveHifzTab = hifzTabEnabled && engine.shellHifzTabEnabled()
            if resolvedSettings.showHifzTab != effectiveHifzTab {
                resolvedSettings.showHifzTab = effectiveHifzTab
            }
        }
        self._player = State(initialValue: resolvedPlayer)
        self._collectionStore = State(initialValue: resolvedCollection)
        self._downloadExecutor = State(initialValue: resolvedExecutor)
        self._sheetCoordinator = State(initialValue: resolvedSheetCoordinator)
        self._mushafSheetCoordinator = State(initialValue: resolvedMushafSheetCoordinator)
        self._reciterSheetCoordinator = State(initialValue: BayaanSheetCoordinator(engine: engine))
        self._widgetSyncBridge = State(initialValue: resolvedWidgetBridge)
        self._carController = State(initialValue: resolvedCarController)
        self._whatsNewController = State(initialValue: WhatsNewOnboardingController(engine: engine))
        let resolvedNetworkMonitor = networkMonitor ?? NetworkStatusMonitor(
            engine: engine,
            autoStart: false,
            onReconnectRetry: { [weak resolvedWidgetBridge, weak resolvedCarController, weak resolvedPlayer] in
                resolvedPlayer?.retryFailedTimestampsIfNeeded()
                resolvedWidgetBridge?.scheduleSync(delayMilliseconds: 300)
                resolvedCarController?.scheduleRefresh(delayMilliseconds: 600)
            }
        )
        self._networkMonitor = State(initialValue: resolvedNetworkMonitor)
        self._analyticsCoordinator = State(initialValue: resolvedAnalytics)
        self._errorBoundary = State(initialValue: AppErrorBoundaryState(engine: engine))
        self._currentPage = State(initialValue: resolvedSettings.lastReadPage)
        self._script = State(initialValue: resolvedSettings.mushafScript)
        self._rewayah = State(initialValue: resolvedSettings.rewayah)
        self._themeMode = State(initialValue: resolvedSettings.readingTheme.themeMode)
        self._isSidebarCollapsed = State(initialValue: BayaanTabletSidebarMetrics.loadCollapsed(engine: engine))
        let resolvedLanguage = resolvedSettings.language != .en ? resolvedSettings.language : engine.currentLanguage()
        self._language = State(initialValue: resolvedLanguage)
        self._pendingDeepLink = pendingDeepLink
        self._pendingResolvedDeepLink = pendingResolvedDeepLink

        #if os(iOS) && canImport(CarPlay)
        BayaanCarPlaySceneDelegate.sharedEngine = engine
        if BayaanCarPlaySceneDelegate.sharedPlayer == nil || player != nil {
            BayaanCarPlaySceneDelegate.sharedPlayer = resolvedPlayer
        }
        BayaanCarPlaySceneDelegate.sharedController = resolvedCarController
        #endif
    }

    /// Exact shipped 5 tabs sourced once from Wave 2 Rust `engine.shellPrimaryTabs()`:
    /// Home, Surahs, Search, Collection, Settings (ZERO Hifz, ZERO Khatmah).
    var activeTabs: [BayaanTab] {
        cachedActiveTabs
    }

    public var body: some View {
        let activeTheme = BayaanTheme(readingThemeID: readingThemeID, primaryAccent: primaryAccent)

        return withRootModals(theme: activeTheme) {
            ZStack(alignment: .topLeading) {
                GeometryReader { proxy in
                    let isTabletWide = BayaanTabletSidebarMetrics.isTabletShell(
                        windowSize: RootShellSize.resolve(
                            visible: Self.windowSize(of: proxy),
                            measured: shellSizeWithoutKeyboard
                        )
                    )

                    ZStack(alignment: .bottom) {
                        if isTabletWide {
                            tabletShell(width: proxy.size.width, theme: activeTheme)
                        } else {
                            phoneShell(width: proxy.size.width, theme: activeTheme)
                        }

                        // On iOS 26.1+, iPhone `MiniPlayerView` is hosted natively inside `TabView`'s
                        // `.tabViewBottomAccessory(isEnabled:)` (`nativeLiquidGlassTabView`) matching
                        // `develop-ref` `NativeTabs.BottomAccessory` (`[M9-2V-R3-01]`).
                        // Keep the standalone glass capsule strictly as an iOS 26.0-only fallback.
                        #if os(iOS) && compiler(>=6.2)
                        if #available(iOS 26.1, *) {
                            EmptyView()
                        } else if #available(iOS 26.0, *),
                                  !isTabletWide,
                                  !showFullPlayer,
                                  player.mainPlayerTrack != nil,
                                  selectedTab != .mushaf
                        {
                            MiniPlayerView(
                                player: player,
                                useGlassContainer: true,
                                hostedInBottomAccessory: false,
                                onExpandDragChanged: { translationY in
                                    handleMiniPlayerExpandDragChanged(translationY: translationY)
                                },
                                onExpandDragEnded: { translationY, velocityY in
                                    handleMiniPlayerExpandDragEnded(translationY: translationY, velocityY: velocityY)
                                },
                                onTapExpand: {
                                    openMainPlayer()
                                }
                            )
                            .onGeometryChange(for: CGRect.self) { proxy in
                                proxy.frame(in: .global)
                            } action: { rect in
                                if rect.width > 20, rect.height > 20 {
                                    miniPlayerAnchorBox.rect = rect
                                }
                            }
                            .padding(.horizontal, 21)
                            .padding(.top, 16)
                            .padding(.bottom, BayaanLayoutMetrics.miniPlayerGapAboveTabBar)
                            .clipped()
                            .padding(.bottom, 49)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("bayaan_mini_player_container")
                            .pinnedBehindKeyboard()
                            .zIndex(50)
                        }
                        #endif
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
                    .onChange(of: isTabletWide, initial: true) { wasTablet, isTablet in
                        handleShellChange(wasTablet: wasTablet, isTablet: isTablet)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("bayaan_root_shell")
                    .overlay(alignment: .top) {
                        if !showFullPlayer && !showMushafModal && !showAdhkarModal && !showRecitersModal {
                            PlayerNoticesOverlayHost(player: player, engine: engine)
                                .padding(.horizontal, BayaanLayoutMetrics.playerCardHorizontalMargin)
                                .padding(.top, 8)
                                .frame(maxWidth: 540)
                                .accessibilityIdentifier("root_player_notices_overlay")
                        }
                    }
                    .preference(key: BayaanSafeTopKey.self, value: proxy.safeAreaInsets.top)
                }
                .background(keyboardFreeSizeReader)
                #if os(iOS)
                .background(SheetScrollTouchGuard().accessibilityHidden(true))
                #endif
                .environment(\.bayaanPageIsUnseen, showFullPlayer || scenePhase == .background)
                .environment(\.playerUploads, collectionStore)
                .id(errorBoundaryRetryToken)
                .allowsHitTesting(!showFullPlayer && !whatsNewController.isPresented && errorBoundary.activeErrorMessage == nil)
                .accessibilityHidden(showFullPlayer || whatsNewController.isPresented || errorBoundary.activeErrorMessage != nil)

                // Full-screen capsule morph surface (`develop-ref/components/player/v2/PlayerSurface/index.tsx` 1:1):
                // Hosted inside an isolated leaf observer so animating / dragging `playerMorphState.progress`
                // NEVER invalidates `BayaanRootView.body` or the 5 tab hierarchies.
                BayaanPlayerMorphOverlayHost(
                    morphState: playerMorphState,
                    isInteractiveOpen: showFullPlayer,
                    originRectProvider: { miniPlayerAnchorBox.rect },
                    reduceMotion: reduceMotion,
                    backgroundColor: activeTheme.background,
                    language: language
                ) { fullSize, openOnQueue in
                    FullPlayerView(
                        player: player,
                        engine: engine,
                        mushafScript: script,
                        studyService: studyService,
                        startWithQueue: openOnQueue,
                        followAlongKeyPresses: followAlongKeyPresses,
                        onOpenMushafLayout: {
                            sheetCoordinator.present(
                                .mushafLayout(store: nil, onSyncReadingTheme: { syncReadingTheme($0) })
                            )
                        },
                        onGoToReciter: { reciterId in
                            goToReciter(reciterId)
                        },
                        onAddToCollection: { track in
                            guard let surahNum = track.surah else { return }
                            let isUpload = track.localPath != nil && track.id.hasPrefix("upload-")
                            let item = PlaylistTrackItem(
                                surahId: surahNum,
                                surahName: track.title,
                                reciterId: track.reciterId ?? "",
                                reciterName: track.artist,
                                rewayahId: track.rewayahId ?? "",
                                audioUrl: track.url,
                                userRecitationId: isUpload ? track.id.replacingOccurrences(of: "upload-", with: "") : nil
                            )
                            sheetCoordinator.present(.selectPlaylist(track: item), replaceActive: true)
                        },
                        onDismiss: {
                            closeFullPlayer()
                        },
                        safeAreaTopInset: rootSafeAreaTop,
                        onInteractiveDragChanged: { translationY in
                            handleInteractivePlayerDragChanged(
                                translationY: translationY,
                                fullHeight: fullSize.height
                            )
                        },
                        onInteractiveDragEnded: { translationY, velocityY in
                            handleInteractivePlayerDragEnded(
                                translationY: translationY,
                                velocityY: velocityY,
                                fullHeight: fullSize.height
                            )
                        },
                        onOpenMushafPlayerOptions: { start, _, unitKey in
                            if showFullPlayer { closeFullPlayer(immediate: true) }
                            openMushafPlayerOptions(at: start, unitKey: unitKey)
                        },
                        onJumpToVerseWords: { verseKey, positions in
                            if showFullPlayer { closeFullPlayer(immediate: true) }
                            openQuranHit(verseKey, positions: positions)
                        },
                        onJumpToVerse: { verseKey in
                            // The player has already closed itself, which parks it.
                            if showFullPlayer { closeFullPlayer(immediate: true) }
                            jumpToVerse(verseKey)
                        }
                    )
                    .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
                    .environment(\.bayaanLanguage, language)
                    .environment(\.bayaanCatalogRevision, hydrationRevision)
                    .environment(\.bayaanSheetCoordinator, sheetCoordinator)
                    .environment(\.playerUploads, collectionStore)
                }

                // The Mushaf cover hosts its own while it is open.
                if !showMushafModal {
                    whatsNewOverlay
                        .zIndex(3000)
                }

                if hidesShellForMushafRestore {
                    activeTheme.background
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                        .zIndex(2500)
                }

                if let errorMessage = errorBoundary.activeErrorMessage {
                    AppErrorScreen(
                        message: errorMessage,
                        engine: engine,
                        onRetry: errorBoundary.canRetry ? {
                            errorBoundary.consumeRetry {
                                errorBoundaryRetryToken &+= 1
                                settingsStore.refreshFromEngine()
                                collectionStore.refreshFromEngine()
                                onRetryFatalError?()
                            }
                        } : nil
                    )
                    .zIndex(4000)
                }
            }
            .networkStatusMonitorOverlay(networkMonitor, language: language)
            .reportsWindowInsets()
        }
    }

    var whatsNewOverlay: some View {
        WhatsNewOnboardingView(
            controller: whatsNewController,
            settingsStore: settingsStore
        )
    }

    /// Home must not show for a moment when the app opens back into the reader. Every way out of
    /// the pending restore sets `hasEvaluatedColdMushafRestore`, so this cannot stay on screen.
    private var hidesShellForMushafRestore: Bool {
        !hasEvaluatedColdMushafRestore
            && settingsStore.lastScreenWasMushaf
            && !BayaanLaunchLinkTracker.hasColdLaunchLink
    }

    /// `proxy.size` leaves out the safe area; the window size includes it.
    private nonisolated static func windowSize(of proxy: GeometryProxy) -> CGSize {
        let insets = proxy.safeAreaInsets
        return CGSize(
            width: proxy.size.width + insets.leading + insets.trailing,
            height: proxy.size.height + insets.top + insets.bottom
        )
    }

    private var keyboardFreeSizeReader: some View {
        Color.clear
            .onGeometryChange(for: CGSize.self) { proxy in
                Self.windowSize(of: proxy)
            } action: { size in
                shellSizeWithoutKeyboard = size
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
    }
}
