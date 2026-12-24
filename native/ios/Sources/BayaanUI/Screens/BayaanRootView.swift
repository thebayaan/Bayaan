import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// Top-level Bayaan 4.0 tab destinations inside a single root `TabView` (eliminates RN #517).
public enum BayaanTab: Hashable, Sendable {
    case home
    case mushaf
    case surahs
    case search
    case hifz
    case collection
    case adhkar
    case settings
}

private enum BayaanHomeNavigationRoute: Hashable {
    case browseAllReciters(String?, zoomSourceID: String? = nil)
    case reciterDetail(
        CatalogReciter,
        initialRewayatId: String?,
        initialSurahId: UInt16?,
        initialTimestampSec: Int?,
        isNotFoundSlug: Bool,
        zoomSourceID: String? = nil,
        navigationNonce: Int = 0
    )
    case adhkar(categoryId: String?, dhikrId: String?, openSaved: Bool, zoomSourceID: String? = nil, navigationNonce: Int = 0, focusesDhikrInList: Bool = false)
    case userPlaylist(String, zoomSourceID: String? = nil)
    case systemPlaylist(SystemPlaylistLocalizedMetaModel, zoomSourceID: String? = nil)
    case browseAllSurahs(zoomSourceID: String? = nil)

    var zoomSourceID: String? {
        switch self {
        case let .browseAllReciters(_, id): return id
        case let .reciterDetail(_, _, _, _, _, id, _): return id
        case let .adhkar(_, _, _, id, _, _): return id
        case let .userPlaylist(_, id): return id
        case let .systemPlaylist(_, id): return id
        case let .browseAllSurahs(id): return id
        }
    }
}

// MARK: - AppleZoom Environment & iOS 18+ Matched Transition Helpers

private struct BayaanZoomNamespaceKey: EnvironmentKey {
    static var defaultValue: Namespace.ID? { nil }
}

public extension EnvironmentValues {
    var bayaanZoomNamespace: Namespace.ID? {
        get { self[BayaanZoomNamespaceKey.self] }
        set { self[BayaanZoomNamespaceKey.self] = newValue }
    }
}

public extension View {
    /// Marks a card/tile as an iOS 18+ AppleZoom matched transition source when a `sourceID` and `namespace` are provided.
    @ViewBuilder
    func bayaanZoomSource(
        id: String?,
        in namespace: Namespace.ID?,
        cornerRadius: CGFloat? = nil
    ) -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *), let id, let namespace {
            if let cornerRadius {
                self.matchedTransitionSource(id: id, in: namespace) { config in
                    config.clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                }
            } else {
                self.matchedTransitionSource(id: id, in: namespace)
            }
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Applies an iOS 18+ native `.navigationTransition(.zoom(...))` pop-out transition when `sourceID` and `namespace` are provided.
    @ViewBuilder
    func bayaanZoomDestination(
        sourceID: String?,
        in namespace: Namespace.ID?
    ) -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *), let sourceID, let namespace {
            self.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            self
        }
        #else
        self
        #endif
    }
}

// MARK: - Shared Localization Helper (Rust i18n + Verified Arabic/English Fallbacks)

internal enum BayaanLocalizedText {
    static func t(
        _ engine: (any BayaanEngineProtocol)?,
        _ key: String,
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let value = engine.translate(key)
            if !isMissing(value, key: key) {
                return value
            }
        }
        return language == .ar ? ar : en
    }

    static func tWith(
        _ engine: (any BayaanEngineProtocol)?,
        _ key: String,
        params: [TranslationParam],
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let value = engine.translateWith(key: key, params: params)
            if !isMissing(value, key: key) {
                return value
            }
        }
        return language == .ar ? ar : en
    }

    static func tPlural(
        _ engine: (any BayaanEngineProtocol)?,
        _ key: String,
        count: Int64,
        params: [TranslationParam] = [],
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let value = engine.translatePlural(key: key, count: count, params: params)
            if !isMissing(value, key: key) {
                return value
            }
        }
        return language == .ar ? ar : en
    }

    private static func isMissing(_ value: String, key: String) -> Bool {
        if value.isEmpty || value == key { return true }
        if value.contains(":") && value.contains(".") && !value.contains(" ") { return true }
        if !value.contains(" ") && value.contains(".") && key.hasSuffix(value) { return true }
        return false
    }
}

#if os(iOS)
/// Mirrors UIKit navigation chrome (`UIWindow`, `UITabBarController`, `UINavigationController`,
/// `UITabBar`, `UINavigationBar`, `UISearchBar`) when switching between Arabic RTL and English LTR
/// on an English-locale iPhone, without overriding explicit LTR views like the Mushaf pager or audio bars.
@MainActor
internal enum BayaanUIKitDirectionSync {
    private static var lastAppearanceRTL: Bool?
    private static var lastSyncedRTL: Bool?

    static func syncActiveWindows(isRTL: Bool, force: Bool = false) {
        // Fast-path standard LTR transitions once windows are already synced LTR so tab switches
        // and pushes never perform redundant double UIKit window/tabBar/navBar tree walks.
        if !force && !isRTL && lastSyncedRTL == false {
            return
        }
        lastSyncedRTL = isRTL
        let targetSemantics: UISemanticContentAttribute = isRTL ? .forceRightToLeft : .forceLeftToRight
        let targetDirection: UITraitEnvironmentLayoutDirection = isRTL ? .rightToLeft : .leftToRight

        if lastAppearanceRTL != isRTL {
            lastAppearanceRTL = isRTL
            UINavigationBar.appearance().semanticContentAttribute = targetSemantics
            UITabBar.appearance().semanticContentAttribute = targetSemantics
            UISearchBar.appearance().semanticContentAttribute = targetSemantics
        }

        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            for window in scene.windows where window.windowLevel == .normal {
                apply(to: window, semantics: targetSemantics, direction: targetDirection)
            }
        }
    }

    static func apply(
        to window: UIWindow,
        semantics: UISemanticContentAttribute,
        direction: UITraitEnvironmentLayoutDirection
    ) {
        var didChangeWindow = false
        if window.semanticContentAttribute != semantics {
            window.semanticContentAttribute = semantics
            didChangeWindow = true
        }
        if window.traitCollection.layoutDirection != direction {
            window.traitOverrides.layoutDirection = direction
            didChangeWindow = true
        }
        if let root = window.rootViewController {
            var visited = Set<ObjectIdentifier>()
            applyToViewControllerTree(root, semantics: semantics, direction: direction, visited: &visited)
        }
        if didChangeWindow {
            window.setNeedsLayout()
        }
    }

    private static func applyToViewControllerTree(
        _ vc: UIViewController,
        semantics: UISemanticContentAttribute,
        direction: UITraitEnvironmentLayoutDirection,
        visited: inout Set<ObjectIdentifier>
    ) {
        let id = ObjectIdentifier(vc)
        guard visited.insert(id).inserted else { return }

        if let tbc = vc as? UITabBarController {
            if tbc.view.semanticContentAttribute != semantics {
                tbc.view.semanticContentAttribute = semantics
            }
            if tbc.tabBar.semanticContentAttribute != semantics {
                tbc.tabBar.semanticContentAttribute = semantics
                tbc.tabBar.setNeedsLayout()
            }
            if tbc.traitCollection.layoutDirection != direction {
                tbc.traitOverrides.layoutDirection = direction
            }
            syncSearchBars(in: tbc.tabBar, semantics: semantics, direction: direction)
            for child in tbc.viewControllers ?? [] {
                applyToViewControllerTree(child, semantics: semantics, direction: direction, visited: &visited)
            }
        }

        if let nc = vc as? UINavigationController {
            if nc.view.semanticContentAttribute != semantics {
                nc.view.semanticContentAttribute = semantics
            }
            if nc.navigationBar.semanticContentAttribute != semantics {
                nc.navigationBar.semanticContentAttribute = semantics
                nc.navigationBar.setNeedsLayout()
            }
            if nc.traitCollection.layoutDirection != direction {
                nc.traitOverrides.layoutDirection = direction
            }
            syncSearchBars(in: nc.navigationBar, semantics: semantics, direction: direction)
            for child in nc.viewControllers {
                applyToViewControllerTree(child, semantics: semantics, direction: direction, visited: &visited)
            }
        }

        if let searchBar = vc.navigationItem.searchController?.searchBar {
            applyToSearchBar(searchBar, semantics: semantics, direction: direction)
        }

        for child in vc.children {
            applyToViewControllerTree(child, semantics: semantics, direction: direction, visited: &visited)
        }
        if let presented = vc.presentedViewController {
            applyToViewControllerTree(presented, semantics: semantics, direction: direction, visited: &visited)
        }
    }

    private static func syncSearchBars(
        in view: UIView,
        semantics: UISemanticContentAttribute,
        direction: UITraitEnvironmentLayoutDirection
    ) {
        if let searchBar = view as? UISearchBar {
            applyToSearchBar(searchBar, semantics: semantics, direction: direction)
            return
        }
        for subview in view.subviews {
            syncSearchBars(in: subview, semantics: semantics, direction: direction)
        }
    }

    private static func applyToSearchBar(
        _ searchBar: UISearchBar,
        semantics: UISemanticContentAttribute,
        direction: UITraitEnvironmentLayoutDirection
    ) {
        if searchBar.semanticContentAttribute != semantics {
            searchBar.semanticContentAttribute = semantics
            searchBar.setNeedsLayout()
        }
        if searchBar.traitCollection.layoutDirection != direction {
            searchBar.traitOverrides.layoutDirection = direction
        }
        let field = searchBar.searchTextField
        if field.semanticContentAttribute != semantics {
            field.semanticContentAttribute = semantics
        }
        let expectedAlignment: NSTextAlignment = semantics == .forceRightToLeft ? .right : .left
        if field.textAlignment != expectedAlignment {
            field.textAlignment = expectedAlignment
        }
    }
}

private struct BayaanUIKitDirectionSyncView: UIViewRepresentable {
    let isRTL: Bool
    let syncRevision: Int

    final class Coordinator {
        var lastRTL: Bool?
        var lastRevision: Int?
        var lastWindowId: ObjectIdentifier?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isHidden = true
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let currentWindowId = uiView.window.map(ObjectIdentifier.init)
        if context.coordinator.lastRTL == isRTL,
           context.coordinator.lastRevision == syncRevision,
           context.coordinator.lastWindowId == currentWindowId
        {
            return
        }
        context.coordinator.lastRTL = isRTL
        context.coordinator.lastRevision = syncRevision
        context.coordinator.lastWindowId = currentWindowId

        BayaanUIKitDirectionSync.syncActiveWindows(isRTL: isRTL)
    }
}
#endif

/// Clean integration slots enabling `@native-integrator` to plug in full-parity
/// Reciters, Hifz, Uploads, Collection, and ShareCard screens
/// without editing `BayaanRootView.swift` internals.
public struct BayaanScreenSlots {
    public var homeView: (() -> AnyView)?
    public var mushafView: (() -> AnyView)?
    public var surahsView: (() -> AnyView)?
    public var searchView: (() -> AnyView)?
    public var hifzView: (() -> AnyView)?
    public var collectionView: (() -> AnyView)?
    public var adhkarView: ((_ categoryId: String?) -> AnyView)?
    public var settingsView: (() -> AnyView)?
    public var recitersBrowseView: ((_ initialRewayah: RewayahId?) -> AnyView)?
    public var reciterDetailView: ((_ reciterId: String) -> AnyView)?
    public var uploadsView: (() -> AnyView)?
    public var shareCardView: ((_ verseKey: VerseKey) -> AnyView)?

    public init(
        homeView: (() -> AnyView)? = nil,
        mushafView: (() -> AnyView)? = nil,
        surahsView: (() -> AnyView)? = nil,
        searchView: (() -> AnyView)? = nil,
        hifzView: (() -> AnyView)? = nil,
        collectionView: (() -> AnyView)? = nil,
        adhkarView: ((_ categoryId: String?) -> AnyView)? = nil,
        settingsView: (() -> AnyView)? = nil,
        recitersBrowseView: ((_ initialRewayah: RewayahId?) -> AnyView)? = nil,
        reciterDetailView: ((_ reciterId: String) -> AnyView)? = nil,
        uploadsView: (() -> AnyView)? = nil,
        shareCardView: ((_ verseKey: VerseKey) -> AnyView)? = nil
    ) {
        self.homeView = homeView
        self.mushafView = mushafView
        self.surahsView = surahsView
        self.searchView = searchView
        self.hifzView = hifzView
        self.collectionView = collectionView
        self.adhkarView = adhkarView
        self.settingsView = settingsView
        self.recitersBrowseView = recitersBrowseView
        self.reciterDetailView = reciterDetailView
        self.uploadsView = uploadsView
        self.shareCardView = shareCardView
    }
}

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
    @State private var player: BayaanAudioPlayer
    @State private var collectionStore: UserCollectionStore
    @State private var downloadExecutor: BayaanDownloadExecutor
    @State private var sheetCoordinator: BayaanSheetCoordinator
    @State private var mushafSheetCoordinator: BayaanSheetCoordinator
    @State private var widgetSyncBridge: BayaanWidgetSyncBridge
    @State private var carController: BayaanCarSnapshotController
    @State private var whatsNewController: WhatsNewOnboardingController
    @State private var networkMonitor: NetworkStatusMonitor
    @State private var windowID = UUID()
    @State private var analyticsCoordinator: BayaanAnalyticsPolicyCoordinator
    @State private var errorBoundary: AppErrorBoundaryState

    @State private var selectedTab: BayaanTab = .home
    @State private var currentPage: UInt16 = 1
    @State private var script: MushafScript = .madani1421
    @State private var rewayah: RewayahId = .hafs
    @State private var themeMode: BayaanThemeMode = .light
    @State private var language: LanguageCode = .en

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var osColorScheme

    @MainActor
    private final class MiniPlayerAnchorBox {
        var rect: CGRect?
    }

    @MainActor
    private final class HomeZoomSourceBox {
        var sourceID: String?
    }

    @MainActor
    @Observable
    fileprivate final class PlayerMorphState {
        var isSurfaceMounted: Bool = false
        var progress: CGFloat = 0
        var openOnQueue: Bool = false
    }

    private let cachedActiveTabs: [BayaanTab]
    @Namespace private var homeZoomNamespace
    @Namespace private var searchZoomNamespace
    @State private var homeZoomSourceBox = HomeZoomSourceBox()
    @State private var directionSyncRevision: Int = 0
    @State private var showFullPlayer: Bool = false
    @State private var playerMorphState = PlayerMorphState()
    @State private var miniPlayerAnchorBox = MiniPlayerAnchorBox()
    @State private var rootSafeAreaTop: CGFloat = BayaanRootView.initialWindowSafeTop()
    @State private var playerDismissCleanupTask: Task<Void, Never>?
    @State private var showMushafModal: Bool = false
    @State private var mushafDeepLinkTarget: MushafDeepLinkTarget?
    @State private var hasEvaluatedColdMushafRestore: Bool = false
    @State private var hasReceivedColdRestoreCancellingLink: Bool = false
    @State private var coldLaunchRestoreTask: Task<Void, Never>?
    @State private var errorBoundaryRetryToken: Int = 0
    @State private var showAdhkarModal: Bool = false
    @State private var selectedAdhkarCategoryId: String?
    @State private var selectedAdhkarDhikrId: String?
    @State private var showRecitersModal: Bool = false
    @State private var selectedRawRewayatFilter: String?
    @State private var homeRoute: BayaanHomeNavigationRoute?
    @State private var deepLinkNavigationNonce: Int = 0
    @State private var shareCardVerse: VerseKey?
    @State private var mushafShareCardVerse: VerseKey?
    @State private var transientDeepLinkTheme: BayaanReadingTheme? = nil
    @State private var transientDeepLinkRewayah: RewayahId? = nil
    @State private var transientDeepLinkRevision: Int = 0
    @State private var isSidebarCollapsed: Bool = false
    @State private var selectedTabletCollectionCategory: CollectionCategoryKind?
    @State private var shownTabletCollectionCategory: CollectionCategoryKind?
    @State private var collectionInitialCategory: CollectionCategoryKind?
    @State private var collectionResetToken: Int = 0
    /// Raised to return a tab to its first screen when it is pressed while on show.
    @State private var popToRootTokens: [BayaanTab: Int] = [:]
    /// The tabs opened so far in the tablet shell, which stay mounted.
    @State private var visitedTabs: Set<BayaanTab> = [.home]
    @State private var shellSizeWithoutKeyboard: CGSize = .zero
    @State private var askedSurah: AskedSurah?
    @Binding private var pendingDeepLink: BayaanDeepLinkDestination?
    @Binding private var pendingResolvedDeepLink: BayaanResolvedDeepLink?

    /// The surah the reader was sent to, while it stays on that surah's first page
    /// (`components/mushaf/main.tsx` `askedSurah`).
    private struct AskedSurah: Equatable {
        let surahId: UInt16
        let page: UInt16
    }

    private var readingThemeID: BayaanReadingThemeID {
        BayaanReadingThemeID(rawValue: settingsStore.readingTheme.rawValue) ?? .default
    }

    private var effectiveMushafReadingTheme: BayaanReadingTheme {
        transientDeepLinkTheme ?? settingsStore.readingTheme
    }

    private var effectiveMushafReadingThemeID: BayaanReadingThemeID {
        BayaanReadingThemeID(rawValue: effectiveMushafReadingTheme.rawValue) ?? readingThemeID
    }

    private var effectiveMushafThemeMode: BayaanThemeMode {
        effectiveMushafReadingTheme.themeMode
    }

    private var effectiveMushafRewayah: RewayahId {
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

    private var primaryAccent: BayaanPrimaryAccent {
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
        self._widgetSyncBridge = State(initialValue: resolvedWidgetBridge)
        self._carController = State(initialValue: resolvedCarController)
        self._whatsNewController = State(initialValue: WhatsNewOnboardingController(engine: engine))
        let resolvedNetworkMonitor = networkMonitor ?? NetworkStatusMonitor(
            engine: engine,
            autoStart: false,
            onReconnectRetry: { [weak resolvedWidgetBridge, weak resolvedCarController] in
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
    private var activeTabs: [BayaanTab] {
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
                        onGoToReciter: { reciterId in
                            let resolved = resolvedCatalogReciter(idOrSlug: reciterId)
                            closeFullPlayer(immediate: true)
                            selectedTab = .home
                            homeRoute = .reciterDetail(
                                resolved.reciter,
                                initialRewayatId: nil,
                                initialSurahId: nil,
                                initialTimestampSec: nil,
                                isNotFoundSlug: !resolved.found
                            )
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
                        onJumpToVerse: { verseKey in
                            closeFullPlayer(immediate: true)
                            jumpToVerse(verseKey)
                        }
                    )
                    .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
                    .environment(\.bayaanLanguage, language)
                    .environment(\.bayaanSheetCoordinator, sheetCoordinator)
                }

                WhatsNewOnboardingView(
                    controller: whatsNewController,
                    settingsStore: settingsStore
                )
                .zIndex(3000)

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
        }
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

    private func withRootModals<Content: View>(
        theme activeTheme: BayaanTheme,
        @ViewBuilder content: () -> Content
    ) -> some View {
        withRootLifecycleAndSheets(
            withRootSettingsSync(theme: activeTheme, content: content)
        )
        .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
        .environment(\.bayaanLanguage, language)
    }

    private func withRootSettingsSync<Content: View>(
        theme activeTheme: BayaanTheme,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .onPreferenceChange(BayaanMiniPlayerAnchorKey.self) { rect in
                if let rect, rect.width > 20, rect.height > 20 {
                    miniPlayerAnchorBox.rect = rect
                }
            }
            .onPreferenceChange(BayaanSafeTopKey.self) { top in
                if top > 0, abs(rootSafeAreaTop - top) > 0.5 {
                    rootSafeAreaTop = top
                }
            }
            .background(activeTheme.background)
            .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
            .onChange(of: settingsStore.readingTheme) { _, newTheme in
                if themeMode != newTheme.themeMode {
                    themeMode = newTheme.themeMode
                }
            }
            .onChange(of: themeMode) { _, newMode in
                if settingsStore.readingTheme.themeMode != newMode,
                   let mapped = BayaanReadingTheme(rawValue: newMode.readingThemeID.rawValue) {
                    settingsStore.readingTheme = mapped
                }
            }
            .onChange(of: settingsStore.showHifzTab) { _, isEnabled in
                if !isEnabled && selectedTab == .hifz {
                    selectedTab = .home
                }
            }
            .onChange(of: settingsStore.language) { _, newLang in
                if language != newLang {
                    language = newLang
                }
            }
            #if os(iOS)
            .background(
                BayaanUIKitDirectionSyncView(
                    isRTL: language.isRTL,
                    syncRevision: directionSyncRevision
                )
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
            )
            .onChange(of: language) { _, newLang in
                syncKeyboardShortcutLayers()
                directionSyncRevision &+= 1
                BayaanUIKitDirectionSync.syncActiveWindows(isRTL: newLang.isRTL, force: true)
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL, force: true)
                }
            }
            #endif
            .onChange(of: settingsStore.mushafScript) { _, newScript in
                if script != newScript {
                    script = newScript
                }
            }
            .onChange(of: script) { _, newScript in
                if settingsStore.mushafScript != newScript {
                    settingsStore.mushafScript = newScript
                }
            }
            .onChange(of: settingsStore.rewayah) { _, newRewayah in
                if rewayah != newRewayah {
                    rewayah = newRewayah
                }
            }
    }

    private func withRootLifecycleAndSheets<Content: View>(_ base: Content) -> some View {
        let withMushaf = withMushafPresentation(base)
        let withSheets = withMushaf
            .modifier(
                BayaanRootSheetHostModifier(
                    coordinator: sheetCoordinator,
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    settingsStore: settingsStore,
                    onNavigateToReciter: { reciterId in
                        let resolved = resolvedCatalogReciter(idOrSlug: reciterId)
                        if showFullPlayer { closeFullPlayer(immediate: true) }
                        selectedTab = .home
                        homeRoute = .reciterDetail(
                            resolved.reciter,
                            initialRewayatId: nil,
                            initialSurahId: nil,
                            initialTimestampSec: nil,
                            isNotFoundSlug: !resolved.found
                        )
                    },
                    onJumpToVerse: { verseKey in
                        jumpToVerse(verseKey)
                    },
                    onOpenMushafStore: {
                        MushafReaderStore(
                            engine: engine,
                            player: player,
                            dataSource: studyService,
                            downloadExecutor: downloadExecutor,
                            initialPage: currentPage,
                            initialScript: script,
                            initialRewayah: rewayah,
                            initialThemeMode: themeMode,
                            initialReadingThemeId: ReadingThemeId(rawValue: settingsStore.readingTheme.rawValue),
                            initialTajweedEnabled: settingsStore.tajweedEnabled,
                            initialReadingMode: settingsStore.readingMode,
                            deferInitialLoad: true
                        )
                    },
                    onSyncThemeMode: { mode in
                        themeMode = mode
                    }
                )
            )
            .sheet(isPresented: $showAdhkarModal) {
                NavigationStack {
                    adhkarContent(categoryId: selectedAdhkarCategoryId)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(
                                    BayaanLocalizedText.t(
                                        engine,
                                        "common:actions.done",
                                        language: language,
                                        en: "Done",
                                        ar: "تم"
                                    )
                                ) { showAdhkarModal = false }
                            }
                        }
                }
                .overlay(alignment: .top) {
                    PlayerNoticesOverlayHost(player: player, engine: engine)
                        .padding(.horizontal, BayaanLayoutMetrics.playerCardHorizontalMargin)
                        .padding(.top, 10)
                        .frame(maxWidth: 540)
                        .zIndex(100)
                        .accessibilityIdentifier("adhkar_player_notices_overlay")
                }
                .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
                .environment(\.bayaanSheetCoordinator, sheetCoordinator)
            }
            .sheet(isPresented: $showRecitersModal) {
                NavigationStack {
                    recitersContent(rawRewayatName: selectedRawRewayatFilter)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(
                                    BayaanLocalizedText.t(
                                        engine,
                                        "common:actions.done",
                                        language: language,
                                        en: "Done",
                                        ar: "تم"
                                    )
                                ) { showRecitersModal = false }
                            }
                        }
                }
                .overlay(alignment: .top) {
                    PlayerNoticesOverlayHost(player: player, engine: engine)
                        .padding(.horizontal, BayaanLayoutMetrics.playerCardHorizontalMargin)
                        .padding(.top, 10)
                        .frame(maxWidth: 540)
                        .zIndex(100)
                        .accessibilityIdentifier("reciters_player_notices_overlay")
                }
                .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
                .environment(\.bayaanSheetCoordinator, sheetCoordinator)
            }
            .sheet(item: $shareCardVerse) { verseKey in
                if let custom = slots.shareCardView {
                    custom(verseKey)
                        .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
                } else {
                    defaultShareCardView(for: verseKey)
                        .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
                }
            }
        let withChromeSync = withSheets
            .onChange(of: selectedTab) { _, newTab in
                visitedTabs.insert(newTab)
                #if os(iOS)
                if language.isRTL {
                    directionSyncRevision &+= 1
                    BayaanUIKitDirectionSync.syncActiveWindows(isRTL: true)
                    Task { @MainActor in
                        await Task.yield()
                        BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                    }
                }
                #endif
            }
            .onChange(of: showFullPlayer) { _, _ in
                syncKeyboardShortcutLayers()
            }
            .onChange(of: whatsNewController.isPresented) { _, _ in
                syncKeyboardShortcutLayers()
            }
            .onChange(of: showMushafModal) { _, isOpen in
                BayaanOrientationPolicy.shared.setMushafPresented(isOpen)
                sheetCoordinator.activeChildCoordinator = isOpen ? mushafSheetCoordinator : nil
                if isOpen {
                    saveLastRead(page: currentPage)
                    #if os(iOS)
                    // Dismiss any active keyboard (e.g. iPad Search) so it never floats over Mushaf (`RC-13`).
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    #endif
                } else {
                    mushafSheetCoordinator.dismissAll()
                    mushafDeepLinkTarget = nil
                    mushafShareCardVerse = nil
                    transientDeepLinkTheme = nil
                    transientDeepLinkRewayah = nil
                }
                if hasEvaluatedColdMushafRestore {
                    settingsStore.lastScreenWasMushaf = isOpen
                }
                syncKeyboardShortcutLayers()
                #if os(iOS)
                if isOpen {
                    Task { @MainActor in
                        await Task.yield()
                        BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                    }
                }
                #endif
            }
        let withOverlaySync = withChromeSync
            .onChange(of: sheetCoordinator.hasActiveSheet) { _, isActive in
                syncKeyboardShortcutLayers()
                #if os(iOS)
                if isActive {
                    Task { @MainActor in
                        await Task.yield()
                        BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                    }
                }
                #endif
            }
            .onChange(of: mushafSheetCoordinator.hasActiveSheet) { _, isActive in
                syncKeyboardShortcutLayers()
                #if os(iOS)
                if isActive {
                    Task { @MainActor in
                        await Task.yield()
                        BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                    }
                }
                #endif
            }
            .onChange(of: homeRoute) { _, _ in
                #if os(iOS)
                if language.isRTL {
                    directionSyncRevision &+= 1
                    BayaanUIKitDirectionSync.syncActiveWindows(isRTL: true)
                }
                #endif
            }
            .onChange(of: showAdhkarModal) { _, isOpen in
                syncKeyboardShortcutLayers()
                #if os(iOS)
                if isOpen {
                    Task { @MainActor in
                        await Task.yield()
                        BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                    }
                }
                #endif
            }
            .onChange(of: showRecitersModal) { _, isOpen in
                syncKeyboardShortcutLayers()
                #if os(iOS)
                if isOpen {
                    Task { @MainActor in
                        await Task.yield()
                        BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                    }
                }
                #endif
            }
        let withPlaybackSync = withOverlaySync
            .onChange(of: player.currentPlaybackStatus) { _, _ in
                widgetSyncBridge.scheduleSync(changedKinds: [.continueListening, .listeningAccessory, .bayaanNow])
                carController.notifyPlaybackChanged()
                syncKeyboardShortcutLayers()
            }
            .onChange(of: player.activeChannel) { _, newChannel in
                if newChannel == .adhkar && showFullPlayer {
                    closeFullPlayer(immediate: true)
                }
            }
            .onChange(of: player.currentTrackSummary?.id) { _, _ in
                if showFullPlayer && (player.activeChannel == .adhkar || player.currentTrackSummary?.source == .adhkar) {
                    closeFullPlayer(immediate: true)
                }
                widgetSyncBridge.scheduleSync(changedKinds: [.continueListening, .recentlyPlayed, .listeningAccessory, .bayaanNow])
                carController.notifyPlaybackChanged()
                syncKeyboardShortcutLayers()
            }
            .onChange(of: player.currentRepeatMode) { _, _ in
                syncKeyboardShortcutLayers()
            }
            .onChange(of: player.currentQueueIndex) { _, _ in
                syncKeyboardShortcutLayers()
            }
            .onChange(of: player.currentQueueLen) { _, _ in
                syncKeyboardShortcutLayers()
            }
        let withReadingSync = withPlaybackSync
            .onChange(of: currentPage) { _, newPage in
                if showMushafModal {
                    saveLastRead(page: newPage)
                }
                widgetSyncBridge.scheduleSync(changedKinds: [.continueReading, .bayaanNow], delayMilliseconds: 400)
            }
            .onChange(of: settingsStore.readingTheme) { _, _ in
                widgetSyncBridge.scheduleSync(changedKinds: nil, delayMilliseconds: 200)
            }
            .onChange(of: osColorScheme) { _, newScheme in
                settingsStore.syncReadingThemeForSystemAppearance(systemIsDark: newScheme == .dark)
            }
        let withStartup = withReadingSync
            .onAppear {
                #if os(iOS)
                BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                #endif
                RootWindowTracker.shared.opened(windowID)
                networkMonitor.startIfNeeded()
                AdhkarPlaybackCoordinator.shared.bindGlobalPlayer(player, engine: engine)
                BayaanOrientationPolicy.shared.setMushafPresented(showMushafModal)
                settingsStore.syncReadingThemeForSystemAppearance(systemIsDark: osColorScheme == .dark)

                widgetSyncBridge.startObserving()
                routeWidgetDeepLinksToThisWindow()
                widgetSyncBridge.sendPendingEvents(to: analyticsCoordinator)

                syncKeyboardShortcutLayers()
                analyticsCoordinator.syncConsentToSDK()
                _ = widgetSyncBridge.drainPendingEvents()

                if let resolved = pendingResolvedDeepLink {
                    applyResolvedDeepLink(resolved)
                    pendingResolvedDeepLink = nil
                } else if let dest = pendingDeepLink {
                    applyDeepLink(dest)
                    pendingDeepLink = nil
                }
                // Restore last paused Quran MiniPlayer/queue/position on cold launch whenever
                // neither a deep link nor another audio channel already started playback.
                player.restorePersistedSessionIfNeeded()
                scheduleColdLaunchMushafRestoreIfNeeded()
            }
            .task {
                if forceShowWhatsNew {
                    let firstLaunchPages = engine.settingsWhatsNewFilterPages(lastSeenVersion: nil)
                    if !firstLaunchPages.isEmpty {
                        whatsNewController.show(pages: firstLaunchPages)
                    } else {
                        whatsNewController.showAllPages()
                    }
                } else if showOnboarding {
                    whatsNewController.evaluateOnLaunch()
                }
            }
        let withSceneSync = withStartup
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .inactive || newPhase == .background {
                    player.flushListeningProgress()
                    AdhkarPlaybackCoordinator.shared.saveLivePosition(engine: engine, player: player)
                }
                if newPhase == .active {
                    dropExpiredAdhkarSession()
                }
                analyticsCoordinator.handleScenePhase(newPhase)
            }
            .onChange(of: settingsStore.analyticsConsent) { _, _ in
                analyticsCoordinator.syncConsentToSDK()
                _ = widgetSyncBridge.drainPendingEvents()
            }
            .onDisappear {
                coldLaunchRestoreTask?.cancel()
                coldLaunchRestoreTask = nil
                sheetCoordinator.activeChildCoordinator = nil
                releaseWindowHandlers()
            }
            .background {
                RootWindowTakeoverView(windowID: windowID) {
                    routeWidgetDeepLinksToThisWindow()
                    syncKeyboardShortcutLayers()
                }
            }
        return withSceneSync
            .onChange(of: hydrationRevision) { _, _ in
                if let reciters = try? engine.listRecitersSortedByName(arabic: false) {
                    BayaanAssetResolver.shared.registerReciters(reciters)
                }
                AdhkarLayoutSettingsStore.shared.resetAndRehydrate(engine: engine, language: settingsStore.language)
                AdhkarPlaybackCoordinator.shared.refreshAfterHydration(engine: engine)
                AdhkarPlaybackCoordinator.shared.bindGlobalPlayer(player, engine: engine)
                widgetSyncBridge.scheduleSync(delayMilliseconds: 300)
                carController.scheduleRefresh(delayMilliseconds: 600)
            }
            .onChange(of: pendingResolvedDeepLink) { _, resolved in
                guard let resolved else { return }
                applyResolvedDeepLink(resolved)
                pendingResolvedDeepLink = nil
            }
            .onChange(of: pendingDeepLink) { _, dest in
                guard let dest else { return }
                applyDeepLink(dest)
                pendingDeepLink = nil
            }
    }

    private func routeWidgetDeepLinksToThisWindow() {
        widgetSyncBridge.onDeepLinkRoute = { dest in
            applyDeepLink(dest)
        }
    }

    /// Removes what the closing window put into objects that every window shares. The network
    /// monitor and the widget bridge keep running: the other windows, and playback commands that
    /// arrive with no window open, still need them.
    private func releaseWindowHandlers() {
        widgetSyncBridge.onDeepLinkRoute = nil
        let registry = BayaanKeyCommandRegistry.shared
        registry.removeLayer(.appBase)
        registry.removeLayer(.tabletSidebar)
        registry.removeLayer(.player)
        // The reader layer may belong to a Mushaf that is open in another window.
        if showMushafModal {
            registry.removeLayer(.reader)
        }
        RootWindowTracker.shared.closed(windowID)
    }

    private func dropExpiredAdhkarSession() {
        let adhkar = AdhkarPlaybackCoordinator.shared
        guard adhkar.session != nil else { return }
        adhkar.dropStaleSession(engine: engine, player: player)
        if adhkar.session == nil {
            widgetSyncBridge.scheduleSync(delayMilliseconds: 300)
        }
    }

    /// Lazily constructed strictly inside `.fullScreenCover(isPresented: $showMushafModal)` /
    /// `.sheet(isPresented: $showMushafModal)` so `MushafReaderView` / `MushafReaderStore` is NEVER
    /// instantiated while `showMushafModal == false` (`[R3-B1]`).
    @ViewBuilder
    private var hostedMushafModalContent: some View {
        let activeMushafTheme = effectiveMushafReadingTheme
        let activeMushafThemeID = effectiveMushafReadingThemeID
        mushafContent
            .id(transientDeepLinkRevision)
            .modifier(
                BayaanRootSheetHostModifier(
                    coordinator: mushafSheetCoordinator,
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    settingsStore: settingsStore,
                    onNavigateToReciter: { reciterId in
                        let resolved = resolvedCatalogReciter(idOrSlug: reciterId)
                        if showFullPlayer { closeFullPlayer(immediate: true) }
                        showMushafModal = false
                        selectedTab = .home
                        homeRoute = .reciterDetail(
                            resolved.reciter,
                            initialRewayatId: nil,
                            initialSurahId: nil,
                            initialTimestampSec: nil,
                            isNotFoundSlug: !resolved.found
                        )
                    },
                    onJumpToVerse: { verseKey in
                        jumpToVerse(verseKey)
                    },
                    onOpenMushafStore: {
                        MushafReaderStore(
                            engine: engine,
                            player: player,
                            dataSource: studyService,
                            downloadExecutor: downloadExecutor,
                            initialPage: currentPage,
                            initialScript: script,
                            initialRewayah: effectiveMushafRewayah,
                            initialThemeMode: effectiveMushafThemeMode,
                            initialReadingThemeId: ReadingThemeId(rawValue: activeMushafTheme.rawValue),
                            initialTajweedEnabled: settingsStore.tajweedEnabled,
                            initialReadingMode: settingsStore.readingMode,
                            deferInitialLoad: true
                        )
                    },
                    onSyncThemeMode: { mode in
                        transientDeepLinkTheme = nil
                        themeMode = mode
                    }
                )
            )
            .overlay(alignment: .top) {
                PlayerNoticesOverlayHost(player: player, engine: engine)
                    .padding(.horizontal, BayaanLayoutMetrics.playerCardHorizontalMargin)
                    .padding(.top, 10)
                    .frame(maxWidth: 540)
                    .accessibilityIdentifier("mushaf_player_notices_overlay")
            }
            .networkStatusMonitorOverlay(networkMonitor, language: language)
            .sheet(item: $mushafShareCardVerse) { verseKey in
                if let custom = slots.shareCardView {
                    custom(verseKey)
                        .bayaanTheme(
                            readingTheme: activeMushafThemeID,
                            accent: primaryAccent,
                            language: language,
                            appearanceMode: activeMushafTheme.isDark ? .dark : .light
                        )
                } else {
                    defaultShareCardView(for: verseKey)
                        .bayaanTheme(
                            readingTheme: activeMushafThemeID,
                            accent: primaryAccent,
                            language: language,
                            appearanceMode: activeMushafTheme.isDark ? .dark : .light
                        )
                }
            }
            .bayaanTheme(
                readingTheme: activeMushafThemeID,
                accent: primaryAccent,
                language: language,
                appearanceMode: activeMushafTheme.isDark ? .dark : .light
            )
            .environment(\.bayaanLanguage, language)
            .preferredColorScheme(activeMushafTheme.isDark ? .dark : .light)
    }

    @ViewBuilder
    private func withMushafPresentation<Content: View>(_ base: Content) -> some View {
        #if os(iOS)
        base.fullScreenCover(isPresented: $showMushafModal, onDismiss: {
            BayaanOrientationPolicy.shared.resyncOrientationAfterDismiss()
        }) {
            hostedMushafModalContent
        }
        #else
        base.sheet(isPresented: $showMushafModal) {
            hostedMushafModalContent
        }
        #endif
    }

    @MainActor
    private static func initialWindowSafeTop() -> CGFloat {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.flatMap(\.windows).first
        return window?.safeAreaInsets.top ?? 0
        #else
        return 0
        #endif
    }

    // MARK: - Phone Shell (iOS 26 Liquid Glass vs Floating Capsule Chrome)

    @ViewBuilder
    private func phoneShell(width: CGFloat, theme: BayaanTheme) -> some View {
        #if os(iOS) && compiler(>=6.2)
        if #available(iOS 26.0, *) {
            nativeLiquidGlassTabView(width: width, theme: theme)
        } else {
            floatingCapsulePhoneShell(width: width, theme: theme)
        }
        #else
        floatingCapsulePhoneShell(width: width, theme: theme)
        #endif
    }

    private static var usesLiquidGlassTabs: Bool {
        #if os(iOS) && compiler(>=6.2)
        if #available(iOS 26.0, *) {
            return true
        }
        #endif
        return false
    }

    private func consumePendingHomeZoomSourceID() -> String? {
        let id = homeZoomSourceBox.sourceID
        homeZoomSourceBox.sourceID = nil
        return id
    }

    #if os(iOS) && compiler(>=6.2)
    @ViewBuilder
    @available(iOS 26.0, *)
    private func nativeLiquidGlassTabView(width: CGFloat, theme: BayaanTheme) -> some View {
        // Exact 1:1 mirror of `Bayaan/app/(tabs)/_layout.tsx` `IOSTabs()`:
        // 4 tabs (Home, Surahs, Collection, Settings) + detached `role: .search` Search orb — ZERO `More (...)`!
        let tabView = TabView(selection: $selectedTab) {
            Tab(value: BayaanTab.home) {
                NavigationStack {
                    tabContent(for: .home, windowWidth: width)
                }
            } label: {
                tabLabel(for: .home)
            }

            Tab(value: BayaanTab.surahs) {
                NavigationStack {
                    tabContent(for: .surahs, windowWidth: width)
                }
            } label: {
                tabLabel(for: .surahs)
            }

            Tab(value: BayaanTab.collection) {
                NavigationStack {
                    tabContent(for: .collection, windowWidth: width)
                }
            } label: {
                tabLabel(for: .collection)
            }

            Tab(value: BayaanTab.settings) {
                NavigationStack {
                    tabContent(for: .settings, windowWidth: width)
                }
            } label: {
                settingsTabLabel
            }

            Tab(value: BayaanTab.search, role: .search) {
                NavigationStack {
                    tabContent(for: .search, windowWidth: width)
                }
            } label: {
                tabLabel(for: .search)
            }
        }
        .tint(theme.text)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewSearchActivation(.searchTabSelection)

        // Keep `.tabViewBottomAccessory` mounted while FullPlayer covers the screen (`zIndex(2000)`)
        // so opening/closing FullPlayer never triggers a synchronous iOS 27 `UITabBarController`
        // accessory teardown/re-insert layout hitch mid-morph.
        let showPhoneMiniPlayer = player.mainPlayerTrack != nil && selectedTab != .mushaf
        if #available(iOS 26.1, *) {
            tabView
                .tabViewBottomAccessory(isEnabled: showPhoneMiniPlayer) {
                    MiniPlayerView(
                        player: player,
                        useGlassContainer: true,
                        hostedInBottomAccessory: true,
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
                    .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
                    .environment(\.bayaanLanguage, language)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("bayaan_mini_player_container")
                }
        } else {
            tabView
        }
    }

    @ViewBuilder
    private var settingsTabLabel: some View {
        let isSelected = selectedTab == .settings
        let symbolName = isSelected ? "gearshape.fill" : "gearshape"
        if let symbol = UIImage(systemName: symbolName)?.withRenderingMode(.alwaysTemplate) {
            Label {
                Text(tabTitle(for: .settings))
            } icon: {
                Image(uiImage: symbol)
                    .renderingMode(.template)
            }
        } else {
            Label {
                Text(tabTitle(for: .settings))
            } icon: {
                Image(systemName: symbolName)
                    .environment(\.symbolVariants, .none)
            }
            .environment(\.symbolVariants, .none)
        }
    }

    @ViewBuilder
    private func tabLabel(for tab: BayaanTab) -> some View {
        let isSelected = selectedTab == tab
        let assetName = tabAssetName(for: tab, selected: isSelected)
        if let assetName, UIImage(named: assetName) != nil {
            Label {
                Text(tabTitle(for: tab))
            } icon: {
                Image(assetName)
                    .renderingMode(.template)
            }
        } else {
            Label(tabTitle(for: tab), systemImage: sfSymbol(for: tab))
        }
    }

    private func tabAssetName(for tab: BayaanTab, selected: Bool) -> String? {
        let suffix = selected ? "filled" : "default"
        switch tab {
        case .home: return "tab-home-\(suffix)"
        case .surahs: return "tab-surahs-\(suffix)"
        case .search: return "tab-search-\(suffix)"
        case .collection: return "tab-collection-\(suffix)"
        case .settings: return nil
        default: return nil
        }
    }
    #endif

    private func floatingCapsulePhoneShell(width: CGFloat, theme: BayaanTheme) -> some View {
        ZStack(alignment: .bottom) {
            ZStack {
                ForEach(activeTabs, id: \.self) { tab in
                    NavigationStack {
                        tabContent(for: tab, windowWidth: width)
                    }
                    .id(stackID(for: tab))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(selectedTab == tab ? 1 : 0)
                    .allowsHitTesting(selectedTab == tab)
                    .accessibilityHidden(selectedTab != tab)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: BayaanLayoutMetrics.miniPlayerGapAboveTabBar) {
                if !showFullPlayer && player.mainPlayerTrack != nil && selectedTab != .mushaf {
                    MiniPlayerView(
                        player: player,
                        useGlassContainer: false,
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
                    .measureMiniPlayerAnchor()
                    .padding(.horizontal, BayaanLayoutMetrics.tabBarHorizontalMargin)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("bayaan_mini_player_container")
                }

                floatingBottomTabBar(theme: theme)
                    .padding(.horizontal, BayaanLayoutMetrics.tabBarHorizontalMargin)
            }
            .padding(.bottom, 6)
            .pinnedBehindKeyboard()
        }
    }

    private func floatingBottomTabBar(theme: BayaanTheme) -> some View {
        HStack(spacing: 0) {
            ForEach(activeTabs, id: \.self) { tab in
                let isSelected = selectedTab == tab
                Button {
                    selectTab(tab, from: .phoneTabBar)
                } label: {
                    VStack(spacing: 3) {
                        BayaanIconView(
                            bayaanIcon(for: tab),
                            size: tab == .surahs ? 26.4 : BayaanLayoutMetrics.tabBarIconSize,
                            color: isSelected ? theme.text : theme.text.opacity(0.50),
                            filled: isSelected
                        )
                        .frame(width: BayaanLayoutMetrics.tabBarIconSize, height: BayaanLayoutMetrics.tabBarIconSize)

                        Text(tabTitle(for: tab))
                            .font(BayaanFont.ui(
                                size: 10,
                                weight: isSelected ? .semibold : .medium,
                                language: language
                            ))
                            .foregroundStyle(isSelected ? theme.text.opacity(0.85) : theme.text.opacity(0.50))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.95))
                .accessibilityLabel(tabTitle(for: tab))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier(tabSidebarAccessibilityId(for: tab))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: BayaanLayoutMetrics.tabBarHeight)
        .background(theme.floatingPillColor, in: Capsule(style: .continuous))
        .shadow(color: Color.black.opacity(0.10), radius: 8, y: 3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bayaan_phone_tab_bar")
    }

    // MARK: - iPad / Mac Wide Sidebar Rail + TabletDockedPlayer (`BayaanTabletSidebar.swift` + `TabletDockedPlayer.tsx`)

    private func tabletShell(width: CGFloat, theme: BayaanTheme) -> some View {
        _ = theme
        return HStack(spacing: 0) {
            tabletSidebar(width: width)
                .ignoresSafeArea(.keyboard, edges: .bottom)

            // Visited tabs stay mounted, as in RN's `TabletTabs` (`app/(tabs)/_layout.tsx`).
            ZStack {
                ForEach(mountedTabletTabs, id: \.self) { tab in
                    tabletStack(for: tab, width: width)
                        .id(tabletStackID(for: tab))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .opacity(selectedTab == tab ? 1 : 0)
                        .allowsHitTesting(selectedTab == tab)
                        .accessibilityHidden(selectedTab != tab)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func tabletSidebar(width: CGFloat) -> some View {
        BayaanTabletSidebar(
            engine: engine,
            windowWidth: width,
            selectedTab: selectedTab,
            isShowingAdhkarRoute: isShowingAdhkarRoute,
            selectedCollectionCategory: shownTabletCollectionCategory ?? selectedTabletCollectionCategory,
            isCollapsed: Binding(
                get: { isSidebarCollapsed },
                set: { next in
                    isSidebarCollapsed = next
                    BayaanTabletSidebarMetrics.saveCollapsed(next, engine: engine)
                }
            ),
            showDockedPlayer: player.mainPlayerTrack != nil,
            onSelectTab: { tab in
                selectTab(tab, from: .sidebar)
            },
            onSelectCollectionSection: { section in
                selectCollectionSection(section)
            },
            dockedPlayer: { compact in
                TabletDockedPlayer(
                    player: player,
                    compact: compact,
                    onExpand: {
                        openMainPlayer()
                    }
                )
                .measureMiniPlayerAnchor()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("bayaan_tablet_docked_player")
            }
        )
    }

    private var mountedTabletTabs: [BayaanTab] {
        activeTabs.filter { $0 == selectedTab || visitedTabs.contains($0) }
    }

    @ViewBuilder
    private func tabletStack(for tab: BayaanTab, width: CGFloat) -> some View {
        if tab == .settings {
            tabContent(for: tab, windowWidth: width, isTabletShell: true)
        } else {
            NavigationStack {
                tabContent(for: tab, windowWidth: width, isTabletShell: true)
            }
        }
    }

    private func tabletStackID(for tab: BayaanTab) -> String {
        guard tab == .collection else { return stackID(for: tab) }
        let section = selectedTabletCollectionCategory?.rawValue ?? "home"
        return "\(stackID(for: tab))-\(section)-\(collectionResetToken)"
    }

    /// Collection and Settings hold only navigation state, so a new identity returns them to their
    /// first screen. Search must keep its query, and Home its feed.
    private func stackID(for tab: BayaanTab) -> String {
        switch tab {
        case .collection, .settings:
            return "tab-\(tab)-\(popToRootTokens[tab] ?? 0)"
        default:
            return "tab-\(tab)"
        }
    }

    private var homeShowsAdhkar: Bool {
        if case .adhkar = homeRoute { return true }
        return false
    }

    private var isShowingAdhkarRoute: Bool {
        selectedTab == .home && homeShowsAdhkar
    }

    /// An iPhone Duo changes shell when it is folded or unfolded.
    private func handleShellChange(wasTablet: Bool, isTablet: Bool) {
        if isTablet || wasTablet {
            BayaanOrientationPolicy.shared.resyncOrientationAfterDismiss()
        }
    }

    // MARK: - Tab Presses

    private func selectTab(_ tab: BayaanTab, from source: RootTabPress.Source) {
        let press = RootTabPress.resolve(
            tab,
            from: source,
            selectedTab: selectedTab,
            homeShowsAdhkar: homeShowsAdhkar
        )
        switch press {
        case let .show(target):
            showTab(target)
        case let .showFirstScreen(target):
            returnToFirstScreen(of: target)
            showTab(target)
        case .showAdhkarHub:
            showAdhkarHub()
        }
    }

    private func selectTabFromKey(_ tab: BayaanTab) {
        guard !sheetCoordinator.hasActiveSheet else { return }
        selectTab(tab, from: .sidebar)
    }

    private func openSearchFromKey() {
        guard !sheetCoordinator.hasActiveSheet else { return }
        selectTab(.search, from: .sidebar)
        BayaanSearchFocusCoordinator.requestSearchFocus()
    }

    private func selectCollectionSection(_ section: CollectionCategoryKind) {
        if RootTabPress.sectionNeedsReset(
            section,
            current: selectedTabletCollectionCategory,
            selectedTab: selectedTab
        ) {
            selectedTabletCollectionCategory = section
            collectionInitialCategory = nil
            collectionResetToken &+= 1
        }
        showTab(.collection)
    }

    private func showTab(_ tab: BayaanTab) {
        guard selectedTab != tab else { return }
        #if os(iOS)
        // The tab being left stays mounted, so a text field in it would keep the keyboard.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        selectedTab = tab
    }

    private func returnToFirstScreen(of tab: BayaanTab) {
        if tab == .home {
            homeRoute = nil
            return
        }
        if tab == .collection {
            selectedTabletCollectionCategory = nil
            collectionInitialCategory = nil
        }
        popToRootTokens[tab, default: 0] &+= 1
    }

    private func showAdhkarHub() {
        if slots.homeView != nil {
            selectedAdhkarCategoryId = nil
            selectedAdhkarDhikrId = nil
            showAdhkarModal = true
            return
        }
        deepLinkNavigationNonce &+= 1
        homeRoute = .adhkar(
            categoryId: nil,
            dhikrId: nil,
            openSaved: false,
            navigationNonce: deepLinkNavigationNonce
        )
        showTab(.home)
    }

    // MARK: - Tab & Slot Resolution

    @ViewBuilder
    private func tabContent(for tab: BayaanTab, windowWidth: CGFloat, isTabletShell: Bool = false) -> some View {
        switch tab {
        case .home:
            if let custom = slots.homeView {
                custom()
            } else {
                HomeView(
                    engine: engine,
                    player: player,
                    lastReadPage: currentPage,
                    collectionStore: collectionStore,
                    hydrationRevision: hydrationRevision,
                    onOpenMushafPage: { page in
                        currentPage = page
                        showMushafModal = true
                    },
                    onOpenSurahInMushaf: { surahId in
                        jumpToVerse(VerseKey(surah: surahId, ayah: 1))
                    },
                    onOpenSurahsBrowse: {
                        let zoomID = consumePendingHomeZoomSourceID()
                        homeRoute = .browseAllSurahs(zoomSourceID: zoomID)
                    },
                    onOpenRecitersBrowse: {
                        let zoomID = consumePendingHomeZoomSourceID()
                        homeRoute = .browseAllReciters(nil, zoomSourceID: zoomID)
                    },
                    onOpenReciter: { summary in
                        let zoomID = consumePendingHomeZoomSourceID()
                        let resolved = resolvedCatalogReciter(
                            idOrSlug: summary.id,
                            fallbackName: summary.name,
                            fallbackImageUrl: summary.imageUrl
                        )
                        homeRoute = .reciterDetail(
                            resolved.reciter,
                            initialRewayatId: nil,
                            initialSurahId: nil,
                            initialTimestampSec: nil,
                            isNotFoundSlug: !resolved.found,
                            zoomSourceID: zoomID
                        )
                    },
                    onOpenRewayah: { canonicalRewayahName in
                        let zoomID = consumePendingHomeZoomSourceID()
                        homeRoute = .browseAllReciters(canonicalRewayahName, zoomSourceID: zoomID)
                    },
                    onOpenAdhkar: { categoryId in
                        let zoomID = consumePendingHomeZoomSourceID()
                        homeRoute = .adhkar(
                            categoryId: categoryId,
                            dhikrId: nil,
                            openSaved: categoryId == "saved",
                            zoomSourceID: zoomID
                        )
                    },
                    onOpenAdhkarSession: { listId, dhikrId in
                        let zoomID = consumePendingHomeZoomSourceID()
                        homeRoute = .adhkar(
                            categoryId: listId == "saved" ? "saved" : listId,
                            dhikrId: dhikrId,
                            openSaved: listId == "saved",
                            zoomSourceID: zoomID
                        )
                    },
                    onOpenSettings: {
                        selectedTab = .settings
                    },
                    onOpenCollection: { _ in
                        selectedTab = .collection
                    },
                    onOpenPlaylist: { playlistId in
                        let zoomID = consumePendingHomeZoomSourceID()
                        if let sys = engine.getSystemPlaylist(id: playlistId) {
                            homeRoute = .systemPlaylist(sys, zoomSourceID: zoomID)
                        } else {
                            homeRoute = .userPlaylist(playlistId, zoomSourceID: zoomID)
                        }
                    },
                    onWillZoomFromSource: { sourceID in
                        homeZoomSourceBox.sourceID = sourceID
                    }
                )
                .environment(\.bayaanZoomNamespace, homeZoomNamespace)
                #if os(iOS)
                .toolbar(.hidden, for: .navigationBar)
                #endif
                .navigationDestination(item: $homeRoute) { route in
                    homeDestinationView(for: route)
                }
            }

        case .mushaf:
            mushafContent

        case .surahs:
            if let custom = slots.surahsView {
                custom()
            } else {
                SurahsListView(
                    engine: engine,
                    player: player,
                    script: script,
                    lastReadPage: settingsStore.hasSavedReadingSession ? currentPage : nil,
                    collectionStore: collectionStore,
                    settingsStore: settingsStore,
                    onOpenPage: { page in
                        currentPage = page
                        showMushafModal = true
                    },
                    onOpenSurah: { surah in
                        jumpToVerse(VerseKey(surah: surah.id, ayah: 1))
                    }
                )
            }

        case .search:
            if let custom = slots.searchView {
                custom()
            } else {
                SearchView(
                    engine: engine,
                    player: player,
                    hifzController: hifzController,
                    script: script,
                    rewayah: rewayah,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    isTabActive: selectedTab == .search,
                    isBottomGlassSearch: !isTabletShell && Self.usesLiquidGlassTabs,
                    onOpenPage: { page in
                        currentPage = page
                        showMushafModal = true
                    },
                    onOpenVerse: jumpToVerse
                )
                .environment(\.bayaanZoomNamespace, searchZoomNamespace)
            }

        case .hifz:
            if let custom = slots.hifzView {
                custom()
            } else {
                mushafContent
            }

        case .collection:
            if let custom = slots.collectionView {
                custom()
            } else {
                CollectionView(
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    windowWidth: windowWidth,
                    initialCategory: isTabletShell ? selectedTabletCollectionCategory : collectionInitialCategory,
                    useDirectCategoryRoot: isTabletShell,
                    pushCategoryToken: collectionResetToken,
                    onPopToHub: {
                        collectionInitialCategory = nil
                        selectedTabletCollectionCategory = nil
                    },
                    onOpenVerse: jumpToVerse,
                    onOpenSavedVerse: openSavedVerse
                )
            }

        case .adhkar:
            adhkarContent(categoryId: nil)

        case .settings:
            if let custom = slots.settingsView {
                custom()
            } else {
                SettingsView(
                    engine: engine,
                    themeMode: $themeMode,
                    script: $script,
                    rewayah: $rewayah,
                    language: $language,
                    settingsStore: settingsStore,
                    downloadExecutor: downloadExecutor,
                    collectionStore: collectionStore,
                    player: player,
                    onReplayWhatsNew: {
                        whatsNewController.showAllPages()
                    },
                    isEmbeddedInNavigationStack: !isTabletShell
                )
            }
        }
    }

    @ViewBuilder
    private var mushafContent: some View {
        if let custom = slots.mushafView {
            custom()
        } else {
            MushafReaderView(
                engine: engine,
                player: player,
                currentPage: $currentPage,
                script: $script,
                rewayah: Binding(
                    get: { effectiveMushafRewayah },
                    set: { nextRewayah in
                        transientDeepLinkRewayah = nil
                        if rewayah != nextRewayah {
                            rewayah = nextRewayah
                        }
                        if settingsStore.rewayah != nextRewayah {
                            settingsStore.rewayah = nextRewayah
                        }
                    }
                ),
                themeMode: Binding(
                    get: { effectiveMushafThemeMode },
                    set: { nextMode in
                        transientDeepLinkTheme = nil
                        if themeMode != nextMode {
                            themeMode = nextMode
                        }
                    }
                ),
                studyService: studyService,
                hifzController: hifzController,
                downloadExecutor: downloadExecutor,
                initialReadingThemeId: ReadingThemeId(rawValue: effectiveMushafReadingTheme.rawValue),
                initialTajweedEnabled: settingsStore.tajweedEnabled,
                initialReadingMode: settingsStore.readingMode,
                deepLinkTarget: mushafDeepLinkTarget,
                isFullPlayerPresented: showFullPlayer,
                onReadingModeChanged: { nextMode in
                    if settingsStore.readingMode != nextMode {
                        settingsStore.readingMode = nextMode
                    }
                },
                onNavigateBack: {
                    showMushafModal = false
                },
                onShareVerseCard: { verseKey in
                    if showMushafModal {
                        mushafShareCardVerse = verseKey
                    } else {
                        shareCardVerse = verseKey
                    }
                },
                onSyncReadingTheme: { nextTheme in
                    transientDeepLinkTheme = nil
                    if settingsStore.readingTheme != nextTheme {
                        settingsStore.readingTheme = nextTheme
                    }
                    if themeMode != nextTheme.themeMode {
                        themeMode = nextTheme.themeMode
                    }
                }
            )
        }
    }

    @ViewBuilder
    private func homeDestinationView(for route: BayaanHomeNavigationRoute) -> some View {
        homeDestinationContent(for: route)
            .bayaanZoomDestination(sourceID: route.zoomSourceID, in: homeZoomNamespace)
    }

    @ViewBuilder
    private func homeDestinationContent(for route: BayaanHomeNavigationRoute) -> some View {
        switch route {
        case let .browseAllReciters(rawRewayatName, _):
            recitersContent(rawRewayatName: rawRewayatName)

        case let .reciterDetail(reciter, initialRewayatId, initialSurahId, initialTimestampSec, isNotFoundSlug, _, nonce):
            if let custom = slots.reciterDetailView {
                custom(reciter.id)
            } else {
                ReciterDetailView(
                    reciter: reciter,
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    onOpenSurahInMushaf: { surahId in
                        jumpToVerse(VerseKey(surah: surahId, ayah: 1))
                    },
                    initialRewayatId: initialRewayatId,
                    initialSurahId: initialSurahId,
                    initialTimestampSec: initialTimestampSec,
                    isNotFoundSlug: isNotFoundSlug
                )
                .id("\(reciter.id)|\(initialRewayatId ?? "")|\(initialSurahId.map(String.init) ?? "")|\(initialTimestampSec.map(String.init) ?? "")|\(nonce)")
            }

        case let .adhkar(categoryId, dhikrId, openSaved, _, nonce, _):
            if let custom = slots.adhkarView {
                custom(categoryId)
            } else {
                AdhkarView(
                    engine: engine,
                    player: player,
                    initialCategoryId: categoryId,
                    collectionStore: collectionStore,
                    initialDhikrId: dhikrId,
                    openSavedInitially: openSaved
                )
                .id("\(categoryId ?? "hub")|\(dhikrId ?? "")|\(openSaved)|\(nonce)")
            }

        case let .userPlaylist(playlistId, _):
            CollectionPlaylistDetailView(
                playlistId: playlistId,
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                onOpenVerse: jumpToVerse
            )

        case let .systemPlaylist(meta, _):
            SystemPlaylistDetailView(
                playlist: meta,
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                onOpenSurahInMushaf: { surahId in
                    jumpToVerse(VerseKey(surah: surahId, ayah: 1))
                }
            )

        case .browseAllSurahs:
            BrowseAllSurahsView(
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                onOpenSurahInMushaf: { surahId in
                    jumpToVerse(VerseKey(surah: surahId, ayah: 1))
                }
            )
        }
    }

    private func resolvedCatalogReciter(
        idOrSlug: String,
        fallbackName: String? = nil,
        fallbackImageUrl: String? = nil
    ) -> (reciter: CatalogReciter, found: Bool) {
        if let direct = try? engine.reciter(id: idOrSlug) {
            return (direct, true)
        }
        // Rust `get_reciter_by_slug` resolves canonical slugs AND `RECITER_MERGES` legacy slugs
        // (e.g. `yaser-salamah` -> `yasser-salamah`).
        if let bySlug = try? engine.reciterBySlug(slug: idOrSlug) {
            return (bySlug, true)
        }
        if let all = try? engine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        ), let match = all.first(where: { $0.id == idOrSlug || $0.slug == idOrSlug }) {
            return (match, true)
        }
        return (
            CatalogReciter(
                id: idOrSlug,
                name: fallbackName ?? idOrSlug,
                nameArabic: fallbackName ?? idOrSlug,
                slug: idOrSlug,
                imageUrl: fallbackImageUrl,
                rewayat: []
            ),
            false
        )
    }

    @ViewBuilder
    private func adhkarContent(categoryId: String?) -> some View {
        if let custom = slots.adhkarView {
            custom(categoryId)
        } else {
            let dhikrId = selectedAdhkarDhikrId
            let openSaved = categoryId == "saved"
            AdhkarView(
                engine: engine,
                player: player,
                initialCategoryId: categoryId,
                collectionStore: collectionStore,
                initialDhikrId: dhikrId,
                openSavedInitially: openSaved
            )
            .id("\(categoryId ?? "hub")|\(dhikrId ?? "")|\(openSaved)")
        }
    }

    @ViewBuilder
    private func recitersContent(rawRewayatName: String?) -> some View {
        if let custom = slots.recitersBrowseView {
            custom(rawRewayatName.flatMap { RewayahId(rawValue: $0.lowercased()) })
        } else {
            BrowseAllRecitersView(
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                initialRawRewayatName: rawRewayatName,
                onOpenSurahInMushaf: { surahId in
                    showRecitersModal = false
                    jumpToVerse(VerseKey(surah: surahId, ayah: 1))
                }
            )
        }
    }

    @ViewBuilder
    private func defaultShareCardView(for verseKey: VerseKey) -> some View {
        let surahNumLabel = language.isRTL ? engine.formatNumber(Int64(verseKey.surah)) : "\(verseKey.surah)"
        let ayahNumLabel = language.isRTL ? engine.formatNumber(Int64(verseKey.ayah)) : "\(verseKey.ayah)"
        let surahName: String = {
            if let surah = try? engine.surah(number: verseKey.surah) {
                return M5Formatting.surahDisplayName(surah, language: language)
            }
            return BayaanLocalizedText.tWith(
                engine,
                "common:labels.surahNumber",
                params: [TranslationParam(key: "number", value: surahNumLabel)],
                language: language,
                en: "Surah \(verseKey.surah)",
                ar: "سورة \(surahNumLabel)"
            )
        }()
        let arabicFromRust = (try? engine.verseShareText(rewayah: rewayah, verseKey: verseKey))
            ?? (try? engine.verseArabicText(rewayah: rewayah, verseKey: verseKey))
            ?? ""
        let arabicText: String = {
            if !arabicFromRust.isEmpty { return arabicFromRust }
            let words = engine.wbwForVerse(verseKey: verseKey, language: language)
            let joined = words.map(\.textUthmani).joined(separator: " ")
            return joined.isEmpty ? "\(surahName) (\(verseKey.keyString))" : joined
        }()
        let entry = StudioVerseEntryModel(
            surahNumber: verseKey.surah,
            verseKey: verseKey.keyString,
            text: arabicText,
            basmallahText: nil
        )
        let selectedTranslation: String? = {
            let activeIds = settingsStore.activeTranslationIds.filter { !$0.isEmpty }
            if !activeIds.isEmpty,
               let fetched = try? engine.fetchVerseTranslations(
                   surah: verseKey.surah,
                   ayah: verseKey.ayah,
                   editionIds: [activeIds[0]]
               ),
               let firstText = fetched.first?.text.trimmingCharacters(in: .whitespacesAndNewlines),
               !firstText.isEmpty
            {
                return firstText
            }
            return nil
        }()
        let singleRef = "\(surahName) \(surahNumLabel):\(ayahNumLabel)"
        let fontFilename = engine.studioFontFilenameForRewayah(rewayah: rewayah, script: script)
        ShareCardSheetView(
            engine: engine,
            input: StudioShareCardInput(
                verses: [entry],
                rewayah: rewayah,
                translation: selectedTranslation,
                verseRefText: singleRef,
                linkRefText: singleRef,
                anchorKey: verseKey.keyString,
                linkSurah: verseKey.surah,
                linkAyah: verseKey.ayah,
                digitalKhattFontFilename: fontFilename
            )
        )
    }

    private func applyDeepLink(_ dest: BayaanDeepLinkDestination) {
        applyResolvedDeepLink(BayaanResolvedDeepLink(destination: dest))
    }

    private func applyThemeHint(_ mode: ReadingThemeMode) {
        // Apply shared-link theme hints strictly via transient reader state without ever mutating
        // `settingsStore.readingTheme`, `themeMode`, or `user.db` (`RC-12`, `D4-27`).
        transientDeepLinkTheme = Self.resolveTransientReadingTheme(
            for: mode,
            currentPersisted: settingsStore.readingTheme,
            engine: engine
        )
    }

    private func scheduleColdLaunchMushafRestoreIfNeeded() {
        guard !hasEvaluatedColdMushafRestore else { return }
        if hasReceivedColdRestoreCancellingLink
            || BayaanLaunchLinkTracker.hasColdLaunchLink
            || pendingResolvedDeepLink != nil
            || pendingDeepLink != nil
        {
            hasEvaluatedColdMushafRestore = true
            return
        }
        coldLaunchRestoreTask?.cancel()
        coldLaunchRestoreTask = Task { @MainActor in
            // Defer cold-launch Mushaf restoration briefly past SwiftUI's initial `.onOpenURL` /
            // `.onContinueUserActivity` delivery turn so incoming launch links are never covered
            // by a restored Mushaf `.fullScreenCover` (`[M9-M5]`).
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            evaluateColdLaunchMushafRestoreIfNeeded()
        }
    }

    private func evaluateColdLaunchMushafRestoreIfNeeded() {
        guard !hasEvaluatedColdMushafRestore else { return }
        hasEvaluatedColdMushafRestore = true
        let hasPendingWhatsNew: Bool = {
            if forceShowWhatsNew || whatsNewController.isPresented { return true }
            guard showOnboarding else { return false }
            if case let .showModal(pages) = (try? engine.settingsEvaluateWhatsNewForCurrentUser(
                currentVersion: SettingsAppVersion.semanticVersion
            )) ?? .doNotShow {
                return !pages.isEmpty
            }
            return false
        }()
        guard !hasReceivedColdRestoreCancellingLink,
              !BayaanLaunchLinkTracker.hasColdLaunchLink,
              pendingResolvedDeepLink == nil,
              pendingDeepLink == nil,
              !showMushafModal,
              !showFullPlayer,
              !hasPendingWhatsNew,
              settingsStore.lastScreenWasMushaf
        else {
            return
        }
        currentPage = max(1, min(script.totalPages, settingsStore.lastReadPage))
        showMushafModal = true
    }

    @discardableResult
    private func dismissMushafIfNeededForNonMushafDeepLink() -> Bool {
        coldLaunchRestoreTask?.cancel()
        coldLaunchRestoreTask = nil
        hasReceivedColdRestoreCancellingLink = true
        hasEvaluatedColdMushafRestore = true
        settingsStore.lastScreenWasMushaf = false
        let wasOpen = showMushafModal
        if wasOpen {
            mushafSheetCoordinator.dismissAll()
            showMushafModal = false
        }
        return wasOpen
    }

    private func applyResolvedDeepLink(_ resolved: BayaanResolvedDeepLink) {
        if resolved.cancelsColdMushafRestore {
            coldLaunchRestoreTask?.cancel()
            coldLaunchRestoreTask = nil
            hasReceivedColdRestoreCancellingLink = true
            hasEvaluatedColdMushafRestore = true
        }
        // Dismiss any active root modal sheets so incoming deep links never collide or hide behind stale overlays (`D4-02`).
        sheetCoordinator.dismissAll()
        showAdhkarModal = false
        showRecitersModal = false
        shareCardVerse = nil
        mushafShareCardVerse = nil

        let previousTransientTheme = transientDeepLinkTheme
        let previousTransientRewayah = transientDeepLinkRewayah
        transientDeepLinkTheme = nil
        transientDeepLinkRewayah = nil

        if let themeHint = resolved.themeHint {
            applyThemeHint(themeHint == .dark ? .dark : .light)
        }
        if let rewayahHint = resolved.rewayahHint {
            // Apply shared-link rewayah hint strictly via transient reader state without clobbering persisted preferences (`RC-12`, `D4-27`).
            transientDeepLinkRewayah = rewayahHint
        }

        switch resolved.destination {
        case .home:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            homeRoute = nil
            selectedTab = .home
        case .surahs:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            selectedTab = .surahs
        case .search:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            selectedTab = .search
            BayaanSearchFocusCoordinator.requestSearchFocus()
        case .collection:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            selectedTabletCollectionCategory = nil
            collectionInitialCategory = nil
            selectedTab = .collection
        case .collectionDownloads:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            selectedTab = .collection
            selectedTabletCollectionCategory = .downloads
            collectionInitialCategory = .downloads
            collectionResetToken &+= 1
        case .collectionPlaylists:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            selectedTab = .collection
            selectedTabletCollectionCategory = .playlists
            collectionInitialCategory = .playlists
            collectionResetToken &+= 1
        case .settings:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            selectedTab = .settings
        case .player:
            dismissMushafIfNeededForNonMushafDeepLink()
            openFullPlayer(onQueue: false, animated: false)
        case let .mushaf(page, edition):
            if showFullPlayer { closeFullPlayer(immediate: true) }
            if resolved.themeHint == nil, let edition {
                let lowered = edition.lowercased()
                if lowered == "dark" {
                    applyThemeHint(.dark)
                } else if lowered == "light" {
                    applyThemeHint(.light)
                }
            }
            let parsedAnchor = resolved.anchor.flatMap { MushafReaderView.parseAnchor($0) }
            let anchoredVerse = parsedAnchor?.verseKey
            let resolvedFocusWord = resolved.focusWord ?? parsedAnchor?.wordPosition
            let targetPage: UInt16? = page.map { UInt16(min(max(1, $0), Int(script.totalPages))) }
                ?? anchoredVerse.flatMap { try? engine.pageForVerse(script: script, verseKey: $0) }
            if let targetPage {
                currentPage = targetPage
            }
            mushafDeepLinkTarget = MushafDeepLinkTarget(
                page: targetPage,
                verseKey: anchoredVerse,
                anchor: resolved.anchor,
                focusWord: resolvedFocusWord,
                rewayahHint: resolved.rewayahHint
            )
            if showMushafModal
                && (transientDeepLinkTheme != previousTransientTheme || transientDeepLinkRewayah != previousTransientRewayah)
            {
                transientDeepLinkRevision &+= 1
            }
            #if os(iOS)
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            #endif
            // Single-instance Mushaf reuse: update `currentPage` / `mushafDeepLinkTarget` in-place if already presented.
            showMushafModal = true
        case let .quran(surah, ayah):
            if surah >= 1, surah <= 114 {
                if showFullPlayer { closeFullPlayer(immediate: true) }
                let targetVerse = VerseKey(surah: UInt16(surah), ayah: UInt16(max(1, ayah ?? 1)))
                let resolvedPage = try? engine.pageForVerse(script: script, verseKey: targetVerse)
                rememberAskedSurah(targetVerse.surah, page: resolvedPage)
                if let resolvedPage {
                    currentPage = resolvedPage
                }
                mushafDeepLinkTarget = MushafDeepLinkTarget(
                    page: resolvedPage,
                    verseKey: targetVerse,
                    anchor: resolved.anchor,
                    focusWord: resolved.focusWord,
                    rewayahHint: resolved.rewayahHint
                )
                if showMushafModal
                    && (transientDeepLinkTheme != previousTransientTheme || transientDeepLinkRewayah != previousTransientRewayah)
                {
                    transientDeepLinkRevision &+= 1
                }
                #if os(iOS)
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                #endif
                showMushafModal = true
            }
        case let .adhkar(category, dhikrId):
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            selectedAdhkarCategoryId = category
            selectedAdhkarDhikrId = dhikrId
            if slots.homeView != nil {
                showAdhkarModal = true
            } else {
                deepLinkNavigationNonce &+= 1
                selectedTab = .home
                homeRoute = .adhkar(
                    categoryId: category,
                    dhikrId: dhikrId,
                    openSaved: category == "saved",
                    navigationNonce: deepLinkNavigationNonce,
                    focusesDhikrInList: resolved.focusesDhikrInList
                )
            }
        case .adhkarPlaying:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            let target = resolveActiveAdhkarTarget()
            let listId = target?.listId
            let dhikrId = target?.dhikrId
            selectedAdhkarCategoryId = listId
            selectedAdhkarDhikrId = dhikrId
            if slots.homeView != nil {
                showAdhkarModal = true
            } else {
                deepLinkNavigationNonce &+= 1
                selectedTab = .home
                homeRoute = .adhkar(
                    categoryId: listId,
                    dhikrId: dhikrId,
                    openSaved: listId == "saved",
                    navigationNonce: deepLinkNavigationNonce
                )
            }
        case let .reciter(slug, surah, rewayahFilter, timestampSec):
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            let trimmed = slug.trimmingCharacters(in: .whitespacesAndNewlines)
            if slots.homeView != nil || trimmed.isEmpty || trimmed == "browse" {
                selectedRawRewayatFilter = rewayahFilter
                if slots.homeView != nil {
                    showRecitersModal = true
                } else {
                    selectedTab = .home
                    homeRoute = .browseAllReciters(rewayahFilter)
                }
            } else {
                let resolvedReciter = resolvedCatalogReciter(idOrSlug: trimmed)
                deepLinkNavigationNonce &+= 1
                selectedTab = .home
                homeRoute = .reciterDetail(
                    resolvedReciter.reciter,
                    initialRewayatId: rewayahFilter,
                    initialSurahId: surah.map(UInt16.init),
                    initialTimestampSec: timestampSec,
                    isNotFoundSlug: !resolvedReciter.found,
                    navigationNonce: deepLinkNavigationNonce
                )
            }
        case let .shareExtensionHandoff(rawUrl):
            let wasMushafOpen = dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            let action = collectionStore.pickupPendingShareExtensionImports(handoffUrl: rawUrl)
            switch action {
            case let .openOrganizeSheet(uploadId):
                selectedTab = .collection
                selectedTabletCollectionCategory = .uploads
                collectionInitialCategory = .uploads
                collectionResetToken &+= 1
                if let upload = collectionStore.uploads.first(where: { $0.id == uploadId }) {
                    let presentOrganize: @MainActor () -> Void = {
                        sheetCoordinator.present(
                            .organizeRecitation(
                                upload: upload,
                                onSaved: nil,
                                onDeleted: {
                                    player.purgeDeletedUploads(
                                        uploadIds: [upload.id],
                                        filePaths: [collectionStore.localURL(for: upload).path]
                                    )
                                }
                            )
                        )
                    }
                    if wasMushafOpen {
                        // Allow UIKit to finish dismissing Mushaf `.fullScreenCover` before presenting `.sheet`.
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(350))
                            presentOrganize()
                        }
                    } else {
                        presentOrganize()
                    }
                }
            case .navigateToUploadsList:
                selectedTab = .collection
                selectedTabletCollectionCategory = .uploads
                collectionInitialCategory = .uploads
                collectionResetToken &+= 1
            case .none:
                break
            }
        case let .widgetAction(command):
            widgetSyncBridge.execute(command: command)
        case .devRecitationSpike:
            #if DEBUG
            showMushafModal = true
            #endif
        case .unknown:
            break
        }
    }

    // MARK: - 6-Layer Keyboard Shortcut Registry (`AppKeyCommands` / `TabletSidebar` / `ReaderKeyCommands` / `PlayerKeyCommands`)

    private func syncKeyboardShortcutLayers() {
        let registry = BayaanKeyCommandRegistry.shared
        registry.bindEngine(engine)

        let playbackState = player.playbackState
        let hasTrack = playbackState.currentTrack != nil
        let canSkipNext = hasTrack && (
            playbackState.repeatMode == .all
            || playbackState.queueIndex + 1 < playbackState.queueLen
        )
        let canDismissSomething = whatsNewController.isPresented
            || sheetCoordinator.hasActiveSheet
            || showFullPlayer
            || showMushafModal
            || showAdhkarModal
            || showRecitersModal

        // Layer 1: AppKeyCommands (`base: true`) — `components/keyboard/AppKeyCommands.tsx:20-73`
        let appBaseCommands: [BayaanKeyBinding] = [
            BayaanKeyBinding(
                key: .space,
                title: BayaanLocalizedText.t(
                    engine,
                    "common:keyboard.playPause",
                    language: language,
                    en: "Play/Pause",
                    ar: "تشغيل/إيقاف مؤقت"
                ),
                menu: .playback,
                enabled: hasTrack
            ) {
                player.dispatch(.togglePlayPause)
            },
            BayaanKeyBinding(
                key: .cmdLeft,
                title: BayaanLocalizedText.t(
                    engine,
                    "common:keyboard.previousTrack",
                    language: language,
                    en: "Previous Track",
                    ar: "المقطع السابق"
                ),
                menu: .playback,
                enabled: hasTrack
            ) {
                player.dispatch(.skipPrevious)
            },
            BayaanKeyBinding(
                key: .cmdRight,
                title: BayaanLocalizedText.t(
                    engine,
                    "common:keyboard.nextTrack",
                    language: language,
                    en: "Next Track",
                    ar: "المقطع التالي"
                ),
                menu: .playback,
                enabled: canSkipNext
            ) {
                player.dispatch(.skipNext)
            },
            BayaanKeyBinding(
                key: .escape,
                title: BayaanLocalizedText.t(
                    engine,
                    "common:keyboard.close",
                    language: language,
                    en: "Close",
                    ar: "إغلاق"
                ),
                menu: .go,
                enabled: canDismissSomething
            ) {
                if whatsNewController.isPresented {
                    whatsNewController.dismiss()
                    return
                }
                if sheetCoordinator.dismissTopSheet() {
                    return
                }
                if showFullPlayer {
                    closeFullPlayer()
                } else if showMushafModal {
                    showMushafModal = false
                } else if showAdhkarModal {
                    showAdhkarModal = false
                } else if showRecitersModal {
                    showRecitersModal = false
                }
            },
        ]
        registry.setLayer(.appBase, bindings: appBaseCommands)

        // Layer 2: TabletSidebar (`components/tablet/TabletSidebar.tsx:274-321`)
        // Active when tabs are visible and FullPlayer/Mushaf are closed; blocked at press time when a sheet is open.
        if !showFullPlayer && !showMushafModal {
            let tabShortcuts: [BayaanKeyBinding] = [
                BayaanKeyBinding(key: .cmd1, title: tabTitle(for: .home), menu: .go) {
                    selectTabFromKey(.home)
                },
                BayaanKeyBinding(key: .cmd2, title: tabTitle(for: .surahs), menu: .go) {
                    selectTabFromKey(.surahs)
                },
                BayaanKeyBinding(key: .cmd3, title: tabTitle(for: .search), menu: .go) {
                    openSearchFromKey()
                },
                BayaanKeyBinding(key: .cmd4, title: tabTitle(for: .adhkar), menu: .go) {
                    selectTabFromKey(.adhkar)
                },
                BayaanKeyBinding(key: .cmd5, title: tabTitle(for: .collection), menu: .go) {
                    selectTabFromKey(.collection)
                },
                BayaanKeyBinding(
                    key: .cmdF,
                    title: BayaanLocalizedText.t(
                        engine,
                        "common:keyboard.findSurahOrReciter",
                        language: language,
                        en: "Find a Surah or Reciter",
                        ar: "البحث عن سورة أو قارئ"
                    ),
                    menu: .go
                ) {
                    openSearchFromKey()
                },
            ]
            registry.setLayer(.tabletSidebar, bindings: tabShortcuts)
        } else {
            registry.removeLayer(.tabletSidebar)
        }

        // Layer 3: ReaderKeyCommands is owned and registered by `MushafReaderView` while mounted.
        // Clear `.reader` whenever Mushaf is closed OR `FullPlayer` is open over Mushaf (`[M9-M1]`).
        if !showMushafModal || showFullPlayer {
            registry.removeLayer(.reader)
        }

        // Layer 4: PlayerKeyCommands (`components/keyboard/PlayerKeyCommands.tsx:16-58`)
        // `covers` suppresses Reader screen-layer keys beneath (including `.escape`) while allowing
        // Layer 1 base `space`/`escape` through so `Escape` closes `FullPlayer` cleanly (`[M9-M1]`).
        if showFullPlayer {
            let seconds15 = engine.formatNumber(15)
            let playerCommands: [BayaanKeyBinding] = [
                BayaanKeyBinding(
                    key: .left,
                    title: BayaanLocalizedText.tWith(
                        engine,
                        "common:keyboard.skipBack",
                        params: [TranslationParam(key: "seconds", value: seconds15)],
                        language: language,
                        en: "Back 15 Seconds",
                        ar: "رجوع 15 ثانية"
                    ),
                    menu: .playback,
                    enabled: hasTrack,
                    repeatable: true
                ) {
                    player.seekBy(seconds: -15)
                },
                BayaanKeyBinding(
                    key: .right,
                    title: BayaanLocalizedText.tWith(
                        engine,
                        "common:keyboard.skipForward",
                        params: [TranslationParam(key: "seconds", value: seconds15)],
                        language: language,
                        en: "Forward 15 Seconds",
                        ar: "تقديم 15 ثانية"
                    ),
                    menu: .playback,
                    enabled: hasTrack,
                    repeatable: true
                ) {
                    player.seekBy(seconds: 15)
                },
                BayaanKeyBinding(
                    key: .cmdL,
                    title: BayaanLocalizedText.t(
                        engine,
                        "common:keyboard.followAlong",
                        language: language,
                        en: "Follow Along",
                        ar: "المتابعة مع التلاوة"
                    ),
                    menu: .playback,
                    enabled: hasTrack
                ) {
                    if player.isFollowAlongAvailable {
                        player.followAlongEnabled.toggle()
                    } else {
                        sheetCoordinator.present(.followAlong())
                    }
                },
            ]
            registry.setLayer(
                .player,
                bindings: playerCommands,
                covers: [.space, .shiftSpace, .optionSpace, .cmdF, .escape]
            )
        } else {
            registry.removeLayer(.player)
        }
    }

    // MARK: - PlayerSurface Capsule Morph Controllers (`PlayerSurface/index.tsx:47-205`)

    private var morphAnimation: Animation {
        if reduceMotion {
            return .easeInOut(duration: 0.20)
        }
        // Critically damped spring matching `PlayerSurface/index.tsx:47-52`
        // (`mass: 1, stiffness: 280, damping: 30, overshootClamping: true`):
        // damping 33.5 ≈ 2*sqrt(280) settles cleanly with zero overshoot or tail bounce.
        return .interpolatingSpring(mass: 1.0, stiffness: 280.0, damping: 33.5)
    }

    private func resolveActiveAdhkarTarget() -> (listId: String, dhikrId: String?)? {
        AdhkarPlaybackCoordinator.shared.hydrateIfNeeded(engine: engine)
        if let activeSession = AdhkarPlaybackCoordinator.shared.session, !activeSession.items.isEmpty {
            let idx = min(max(0, Int(activeSession.index)), activeSession.items.count - 1)
            return (activeSession.listId, activeSession.items[idx].dhikrId)
        }
        if let playerAdhkar = player.adhkarSession, !playerAdhkar.categoryId.isEmpty {
            let rawTrackId = (playerAdhkar.currentTrack ?? player.currentTrackSummary)?.id ?? ""
            let dhikrId: String? = {
                guard rawTrackId.hasPrefix("adhkar:") else { return nil }
                let stripped = String(rawTrackId.dropFirst("adhkar:".count))
                return stripped.isEmpty ? nil : stripped
            }()
            return (playerAdhkar.categoryId, dhikrId)
        }
        return nil
    }

    private func navigateToPlayingAdhkarIfAvailable() {
        guard let target = resolveActiveAdhkarTarget() else { return }
        if showMushafModal {
            mushafSheetCoordinator.dismissAll()
            showMushafModal = false
        }
        selectedAdhkarCategoryId = target.listId
        selectedAdhkarDhikrId = target.dhikrId
        if slots.homeView != nil {
            showAdhkarModal = true
        } else {
            selectedTab = .home
            homeRoute = .adhkar(
                categoryId: target.listId,
                dhikrId: target.dhikrId,
                openSaved: target.listId == "saved"
            )
        }
    }

    private func openFullPlayer(onQueue: Bool = false, animated: Bool = true) {
        // Parity with `develop-ref`: Adhkar playback NEVER opens the Quran `FullPlayerView`
        // (even via MiniPlayer/TabletDockedPlayer expand, `bayaan://player` deep link, or shortcuts).
        // Redirect to the playing dhikr reader when an active Adhkar session exists, or return cleanly.
        if player.activeChannel == .adhkar || player.currentTrackSummary?.source == .adhkar {
            if showFullPlayer {
                closeFullPlayer(immediate: true)
            }
            navigateToPlayingAdhkarIfAvailable()
            return
        }
        playerDismissCleanupTask?.cancel()
        playerDismissCleanupTask = nil
        playerMorphState.openOnQueue = onQueue
        showFullPlayer = true
        if !animated {
            playerMorphState.isSurfaceMounted = true
            playerMorphState.progress = 1.0
            return
        }
        if !playerMorphState.isSurfaceMounted {
            playerMorphState.progress = 0.0
            playerMorphState.isSurfaceMounted = true
            DispatchQueue.main.async {
                guard showFullPlayer else { return }
                withAnimation(morphAnimation) {
                    playerMorphState.progress = 1.0
                }
            }
        } else {
            withAnimation(morphAnimation) {
                playerMorphState.progress = 1.0
            }
        }
    }

    /// The mini and docked players show Main even while a dhikr or a Mushaf verse has the audio.
    private func openMainPlayer() {
        player.activateMainPlayer()
        openFullPlayer(onQueue: false, animated: true)
    }

    private func closeFullPlayer(immediate: Bool = false) {
        playerDismissCleanupTask?.cancel()
        playerDismissCleanupTask = nil
        showFullPlayer = false
        if immediate {
            playerMorphState.progress = 0.0
            playerMorphState.isSurfaceMounted = false
            return
        }
        withAnimation(morphAnimation) {
            playerMorphState.progress = 0.0
        }
        let cleanupDelay: Duration = reduceMotion ? .milliseconds(230) : .milliseconds(460)
        playerDismissCleanupTask = Task { @MainActor in
            try? await Task.sleep(for: cleanupDelay)
            guard !Task.isCancelled, !showFullPlayer else { return }
            playerMorphState.isSurfaceMounted = false
        }
    }

    private func handleInteractivePlayerDragChanged(translationY: CGFloat, fullHeight: CGFloat) {
        guard showFullPlayer else { return }
        let openDist = max(miniPlayerAnchorBox.rect?.minY ?? fullHeight, 200)
        let clampedY = max(0, translationY)
        playerMorphState.progress = min(1.0, max(0.0, 1.0 - clampedY / openDist))
    }

    private func handleInteractivePlayerDragEnded(translationY: CGFloat, velocityY: CGFloat, fullHeight: CGFloat) {
        guard showFullPlayer else { return }
        let openDist = max(miniPlayerAnchorBox.rect?.minY ?? fullHeight, 200)
        let currentProgress = min(1.0, max(0.0, 1.0 - max(0, translationY) / openDist))
        let velocity = -velocityY / openDist
        let projected = currentProgress + velocity * 0.2
        if projected > 0.5 {
            withAnimation(morphAnimation) {
                playerMorphState.progress = 1.0
            }
        } else {
            closeFullPlayer()
        }
    }

    private var miniPlayerOpenDistance: CGFloat {
        max(miniPlayerAnchorBox.rect?.minY ?? 600, 200)
    }

    nonisolated static func miniPlayerSwipeProgress(translationY: CGFloat, openDistance: CGFloat) -> CGFloat {
        min(1.0, max(0.0, -translationY / openDistance))
    }

    /// Whether the player opens when the swipe is released (`onDragEnd`, `PlayerSurface/index.tsx:193-207`).
    nonisolated static func miniPlayerSwipeOpens(
        translationY: CGFloat,
        velocityY: CGFloat,
        openDistance: CGFloat
    ) -> Bool {
        let progress = miniPlayerSwipeProgress(translationY: translationY, openDistance: openDistance)
        return progress - velocityY / openDistance * 0.2 > 0.5
    }

    /// `showFullPlayer` stays false until release: it hides some mini players, which would end the swipe.
    private func handleMiniPlayerExpandDragChanged(translationY: CGFloat) {
        // The full player shows the source that has the audio, which only becomes Main on release.
        guard !showFullPlayer, player.isMainPlayerActive else { return }
        playerDismissCleanupTask?.cancel()
        playerDismissCleanupTask = nil
        if !playerMorphState.isSurfaceMounted {
            playerMorphState.openOnQueue = false
            playerMorphState.isSurfaceMounted = true
        }
        playerMorphState.progress = Self.miniPlayerSwipeProgress(
            translationY: translationY,
            openDistance: miniPlayerOpenDistance
        )
    }

    private func handleMiniPlayerExpandDragEnded(translationY: CGFloat, velocityY: CGFloat) {
        guard !showFullPlayer else { return }
        let opens: Bool
        if player.isMainPlayerActive {
            opens = Self.miniPlayerSwipeOpens(
                translationY: translationY,
                velocityY: velocityY,
                openDistance: miniPlayerOpenDistance
            )
        } else {
            opens = translationY < -20
        }
        if opens {
            openMainPlayer()
        } else {
            closeFullPlayer()
        }
    }

    /// Call before `currentPage` changes to `page`.
    private func rememberAskedSurah(_ surahId: UInt16, page: UInt16?) {
        let startPage = try? engine.pageForVerse(script: script, verseKey: VerseKey(surah: surahId, ayah: 1))
        guard let page, page == startPage else {
            askedSurah = nil
            return
        }
        askedSurah = AskedSurah(surahId: surahId, page: page)
        // An open reader that stays on its page reports no page change.
        if showMushafModal, page == currentPage {
            saveLastRead(page: page)
        }
    }

    private func saveLastRead(page: UInt16) {
        if askedSurah?.page != page {
            askedSurah = nil
        }
        let kept = settingsStore.lastReadPage == page ? settingsStore.lastReadSurahId : nil
        let surahId = askedSurah?.surahId ?? kept ?? engine.lastReadSurahForPage(page, savedSurahId: nil)
        settingsStore.setLastRead(page: page, surahId: surahId)
    }

    private func jumpToVerse(_ verseKey: VerseKey) {
        openVerse(verseKey, savedRewayah: nil)
    }

    private func openSavedVerse(_ request: SavedVerseOpenRequest) {
        openVerse(request.verseKey, savedRewayah: request.rewayahId)
    }

    private func openVerse(_ verseKey: VerseKey, savedRewayah: RewayahId?) {
        if !showMushafModal {
            transientDeepLinkTheme = nil
            transientDeepLinkRewayah = nil
        }
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        let resolvedPage = try? engine.pageForVerse(script: script, verseKey: verseKey)
        rememberAskedSurah(verseKey.surah, page: resolvedPage)
        if let resolvedPage {
            currentPage = resolvedPage
        }
        mushafDeepLinkTarget = MushafDeepLinkTarget(
            page: resolvedPage,
            verseKey: verseKey,
            focusWord: nil,
            rewayahHint: savedRewayah
        )
        showMushafModal = true
    }

    private func tabTitle(for tab: BayaanTab) -> String {
        switch tab {
        case .home:
            return BayaanLocalizedText.t(engine, "common:tabs.home", language: language, en: "Home", ar: "الرئيسية")
        case .mushaf:
            return BayaanLocalizedText.t(engine, "common:terms.mushaf", language: language, en: "Mushaf", ar: "المصحف")
        case .surahs:
            return BayaanLocalizedText.t(engine, "common:tabs.surahs", language: language, en: "Surahs", ar: "السور")
        case .search:
            return BayaanLocalizedText.t(engine, "common:tabs.search", language: language, en: "Search", ar: "بحث")
        case .hifz:
            return language == .ar ? "الحفظ" : "Hifz"
        case .collection:
            return BayaanLocalizedText.t(engine, "common:tabs.collection", language: language, en: "Collection", ar: "مكتبتي")
        case .adhkar:
            return BayaanLocalizedText.t(engine, "common:terms.adhkar", language: language, en: "Adhkar", ar: "الأذكار")
        case .settings:
            return BayaanLocalizedText.t(engine, "common:tabs.settings", language: language, en: "Settings", ar: "الإعدادات")
        }
    }

    private func bayaanIcon(for tab: BayaanTab) -> BayaanIcon {
        switch tab {
        case .home: return .home
        case .mushaf, .surahs: return .quran
        case .search: return .search
        case .hifz: return .hifz
        case .collection: return .collection
        case .adhkar: return .tasbih
        case .settings: return .settings
        }
    }

    private func tabSidebarAccessibilityId(for tab: BayaanTab) -> String {
        switch tab {
        case .home: return "bayaan_tab_home"
        case .mushaf: return "bayaan_tab_mushaf"
        case .surahs: return "bayaan_tab_surahs"
        case .search: return "bayaan_tab_search"
        case .hifz: return "bayaan_tab_hifz"
        case .collection: return "bayaan_tab_collection"
        case .adhkar: return "bayaan_tab_adhkar"
        case .settings: return "bayaan_tab_settings"
        }
    }

    private func sfSymbol(for tab: BayaanTab) -> String {
        switch tab {
        case .home: return "house"
        case .mushaf, .surahs: return "book.pages"
        case .search: return "magnifyingglass"
        case .hifz: return "book.closed"
        case .collection: return "tray.full"
        case .adhkar: return "sparkles"
        case .settings: return "gearshape"
        }
    }
}

// MARK: - Tablet Docked Player (`TabletDockedPlayer.tsx`)

public struct TabletDockedPlayer: View {
    public let player: BayaanAudioPlayer
    public let compact: Bool
    public let onExpand: () -> Void

    public init(player: BayaanAudioPlayer, compact: Bool, onExpand: @escaping () -> Void) {
        self.player = player
        self.compact = compact
        self.onExpand = onExpand
    }

    public var body: some View {
        BayaanTabletDockedPlayer(
            player: player,
            compact: compact,
            onExpand: onExpand
        )
    }
}

// MARK: - Full-Screen Capsule Morph Surface (`develop-ref/components/player/v2/PlayerSurface/index.tsx` 1:1)

private struct BayaanSafeTopKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

private struct BayaanMiniPlayerAnchorKey: PreferenceKey {
    static let defaultValue: CGRect? = nil

    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        if let next = nextValue(), next.width > 20, next.height > 20 {
            value = next
        }
    }
}

private extension View {
    /// Keeps bottom chrome in place under the keyboard. The full-height frame matters: only a view
    /// that reaches the keyboard's safe area can ignore it.
    func pinnedBehindKeyboard() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    func measureMiniPlayerAnchor() -> some View {
        background(
            GeometryReader { geo in
                Color.clear
                    .preference(key: BayaanMiniPlayerAnchorKey.self, value: geo.frame(in: .global))
            }
        )
    }
}

private struct BayaanPlayerMorphOverlayHost<Content: View>: View {
    let morphState: BayaanRootView.PlayerMorphState
    let isInteractiveOpen: Bool
    let originRectProvider: () -> CGRect?
    let reduceMotion: Bool
    let backgroundColor: Color
    let language: LanguageCode
    let content: (_ fullSize: CGSize, _ openOnQueue: Bool) -> Content

    var body: some View {
        if morphState.isSurfaceMounted {
            GeometryReader { fullProxy in
                let fullSize = fullProxy.size
                let fullOrigin = fullProxy.frame(in: .global).origin
                let localOriginRect = originRectProvider().map { r in
                    CGRect(
                        x: r.minX - fullOrigin.x,
                        y: r.minY - fullOrigin.y,
                        width: r.width,
                        height: r.height
                    )
                }
                let isTabletWide = BayaanTabletSidebarMetrics.isTabletShell(windowSize: fullSize)

                BayaanPlayerMorphSurface(
                    progress: morphState.progress,
                    originRect: localOriginRect,
                    fullSize: fullSize,
                    isTablet: isTabletWide,
                    reduceMotion: reduceMotion,
                    backgroundColor: backgroundColor,
                    language: language,
                    isInteractiveOpen: isInteractiveOpen
                ) {
                    content(fullSize, morphState.openOnQueue)
                }
            }
            .ignoresSafeArea()
            .zIndex(2000)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("bayaan_full_player_surface")
        }
    }
}

private struct BayaanPlayerMorphSurface<Content: View>: View {
    let progress: CGFloat
    let originRect: CGRect?
    let fullSize: CGSize
    let isTablet: Bool
    let reduceMotion: Bool
    let backgroundColor: Color
    let language: LanguageCode
    let isInteractiveOpen: Bool
    let content: () -> Content

    var body: some View {
        content()
            .modifier(
                BayaanPlayerMorphModifier(
                    progress: progress,
                    originRect: originRect,
                    fullSize: fullSize,
                    isTablet: isTablet,
                    reduceMotion: reduceMotion,
                    backgroundColor: backgroundColor,
                    language: language,
                    isInteractiveOpen: isInteractiveOpen
                )
            )
    }
}

private struct BayaanPlayerMorphModifier: ViewModifier, @MainActor Animatable {
    var progress: CGFloat
    let originRect: CGRect?
    let fullSize: CGSize
    let isTablet: Bool
    let reduceMotion: Bool
    let backgroundColor: Color
    let language: LanguageCode
    let isInteractiveOpen: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    private func clamp01(_ v: CGFloat) -> CGFloat {
        min(1.0, max(0.0, v))
    }

    func body(content: Content) -> some View {
        // Exact `overshootClamping: true` clamping (`PlayerSurface/index.tsx:47-52`)
        let p = clamp01(progress)
        let isSettledOpen = p >= 0.99 || (isInteractiveOpen && p >= 0.98)
        let w = max(1, fullSize.width)
        let h = max(1, fullSize.height)
        let screenCornerRadius: CGFloat = 44.0
        let fallback = CGRect(x: 0, y: h, width: w, height: h)
        let o = originRect ?? fallback
        let originRadius: CGFloat = isTablet
            ? 14.0
            : (originRect != nil ? (o.height / 2.0) : screenCornerRadius)

        let frameW = (reduceMotion || isSettledOpen) ? w : lerp(o.width, w, p)
        let frameH = (reduceMotion || isSettledOpen) ? h : lerp(o.height, h, p)
        let frameX = (reduceMotion || isSettledOpen) ? 0 : lerp(o.minX, 0, p)
        let frameY = (reduceMotion || isSettledOpen) ? 0 : lerp(o.minY, 0, p)

        // Corner radius `[0, 0.9, 1] -> [origin.radius, 44, 0]` (`PlayerSurface/index.tsx:302-306`)
        let cornerRadius: CGFloat = {
            if reduceMotion || isSettledOpen { return 0 }
            if p <= 0.9 {
                return lerp(originRadius, screenCornerRadius, p / 0.9)
            }
            return lerp(screenCornerRadius, 0, (p - 0.9) / 0.1)
        }()

        // Content uniform scale `[0, 1] -> [origin.width / w, 1]` & opacity `[0.1, 0.45] -> [0, 1]`
        let startScale: CGFloat = (reduceMotion || originRect == nil) ? 1.0 : max(0.2, o.width / w)
        let contentScale = isSettledOpen ? 1.0 : lerp(startScale, 1.0, p)
        let contentOpacity = isSettledOpen
            ? 1.0
            : (reduceMotion ? Double(p) : Double(clamp01((p - 0.10) / 0.35)))

        // Seamless opaque surface crossfade (ZERO mid-spring `.regularMaterial` shader compilation hitch).
        let bgOpacity = isSettledOpen
            ? 1.0
            : (reduceMotion ? Double(p) : Double(clamp01(0.18 + p * 0.82)))
        let backdropOpacity = Double(p) * 0.50

        ZStack(alignment: .topLeading) {
            Color.black
                .opacity(backdropOpacity)
                .frame(width: w, height: h)
                .allowsHitTesting(false)

            // Morphing container clipped via pure `layer.cornerRadius` + `masksToBounds` (NOT `.mask`,
            // which creates an offscreen alpha-mask pass that dulls iOS 26 `UIGlassEffect` specular lensing).
            // `content` ALWAYS lays out at full `(w, h)` so FullPlayerView geometry & hit targets remain 1:1.
            ZStack(alignment: .topLeading) {
                if !isSettledOpen {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(backgroundColor)
                        .opacity(bgOpacity)
                        .allowsHitTesting(false)
                }

                content
                    .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
                    .frame(width: w, height: h, alignment: .topLeading)
                    .scaleEffect(contentScale, anchor: .topLeading)
                    .opacity(contentOpacity)
            }
            .frame(width: frameW, height: frameH, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .offset(x: frameX, y: frameY)
            .allowsHitTesting(isInteractiveOpen)
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct BayaanDefaultCollectionFallbackView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let engine: any BayaanEngineProtocol
    let onOpenVerse: (VerseKey) -> Void
    let onOpenAdhkar: () -> Void

    var body: some View {
        let bookmarks = engine.listBookmarks()
        let collectionTitle = BayaanLocalizedText.t(
            engine,
            "common:tabs.collection",
            language: language,
            en: "Collection",
            ar: "مكتبتي"
        )
        let readingHeader = BayaanLocalizedText.t(
            engine,
            "common:terms.mushaf",
            language: language,
            en: "Mushaf",
            ar: "المصحف"
        )
        let bookmarksTitle = BayaanLocalizedText.t(
            engine,
            "common:terms.bookmarks",
            language: language,
            en: "Bookmarks",
            ar: "العلامات المرجعية"
        )
        let bookmarksSubtitle = BayaanLocalizedText.tPlural(
            engine,
            "collection:bookmarksScreen.count",
            count: Int64(bookmarks.count),
            params: [TranslationParam(key: "count", value: engine.formatNumber(Int64(bookmarks.count)))],
            language: language,
            en: bookmarks.count == 1 ? "1 bookmark" : "\(bookmarks.count) bookmarks",
            ar: bookmarks.count == 0 ? "لا توجد علامات مرجعية" : "\(bookmarks.count) علامة مرجعية"
        )
        let adhkarTitle = BayaanLocalizedText.t(
            engine,
            "common:terms.adhkar",
            language: language,
            en: "Adhkar",
            ar: "الأذكار"
        )
        let adhkarSubtitle = language == .ar ? "الأذكار اليومية" : "Daily remembrance"

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(collectionTitle)
                    .font(BayaanFont.ui(size: 30, weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)

                VStack(alignment: .leading, spacing: 0) {
                    BayaanGroupedSectionHeader(readingHeader)
                    BayaanGroupedCard {
                        BayaanGroupedRow(
                            icon: .star,
                            title: bookmarksTitle,
                            subtitle: bookmarksSubtitle,
                            showDivider: true
                        ) {
                            if let first = bookmarks.first {
                                onOpenVerse(first.verseKey)
                            }
                        }
                        BayaanGroupedRow(
                            icon: .tasbih,
                            title: adhkarTitle,
                            subtitle: adhkarSubtitle
                        ) {
                            onOpenAdhkar()
                        }
                    }
                }
            }
        }
        .background(theme.background)
    }
}


