import BayaanCoreModels
import Observation
import SwiftUI
#if os(iOS)
import UIKit
#endif

private enum SearchScrollContext: Equatable {
    case explore
    case idle
    case results
}

/// Hoisted search session state owned by `SearchView` so dynamically mounting/unmounting
/// `.searchable(...)` across iOS 26/27 Search tab selection never drops recents, catalog cache,
/// live search results, or per-context scroll offsets.
@Observable
@MainActor
private final class SearchViewState {
    var isInSearchMode: Bool = false
    var searchResult: UniversalSearchResultModel?
    /// The query `searchResult` answers; empty without a result.
    var searchedQuery: String = ""
    /// Belongs to `searchResult`, so it does not count while the next search runs.
    var quranSearchFailed: Bool = false
    /// Raised when the results must go back to the top.
    var scrollToTopToken: Int = 0
    var isSearchingInFlight: Bool = false
    var visibleQuranCount: Int = M5SearchLayoutConstants.quranPageSize
    var selectedRootLemmaId: UInt32? = nil
    var lemmaFilteredHits: [SearchHit]? = nil
    var lemmaFilterTask: Task<Void, Never>?
    var recentItems: [RecentSearchItemModel] = []
    var recitersById: [String: CatalogReciter] = [:]
    var surahsById: [UInt16: SurahMeta] = [:]
    var hasHydratedCatalog: Bool = false
    var searchTask: Task<Void, Never>?
    var activeCancelToken: (any EngineCancellationToken)?

    #if os(iOS)
    /// Weak reference to the Search tab's `UINavigationController` (captured outside
    /// `ConditionalSearchableModifier`) so tab switches while deep-pushed (`viewControllers.count > 1`)
    /// never tear down pushed `NavigationLink` destinations.
    @ObservationIgnored weak var navigationController: UINavigationController?
    #endif

    /// Hoisted vertical scroll offsets (non-observed to avoid 120Hz invalidation during scrolling)
    /// restored across iOS 26/27 `.searchable(...)` mount/unmount cycles on the Search root.
    @ObservationIgnored var exploreScrollOffsetY: CGFloat = 0
    @ObservationIgnored var resultsScrollOffsetY: CGFloat = 0
    @ObservationIgnored var lastScrollQuery: String = ""

    var hasPushedNavigationRoute: Bool {
        #if os(iOS)
        return (navigationController?.viewControllers.count ?? 1) > 1
        #else
        return false
        #endif
    }

    func savedScrollOffset(for context: SearchScrollContext, query: String) -> CGFloat {
        switch context {
        case .explore:
            return exploreScrollOffsetY
        case .results:
            return lastScrollQuery == query ? resultsScrollOffsetY : 0
        case .idle:
            return 0
        }
    }

    func recordScrollOffset(_ offsetY: CGFloat, for context: SearchScrollContext, query: String) {
        let clamped = max(0, offsetY)
        switch context {
        case .explore:
            exploreScrollOffsetY = clamped
        case .results:
            lastScrollQuery = query
            resultsScrollOffsetY = clamped
        case .idle:
            break
        }
    }

    /// Puts a new result on screen. A form chip tapped while it was loading belonged to the last root.
    func showAnswer(_ answer: SearchAnswer, for query: String) {
        lemmaFilterTask?.cancel()
        lemmaFilterTask = nil
        selectedRootLemmaId = nil
        lemmaFilteredHits = nil
        searchResult = answer.result
        quranSearchFailed = answer.quranSearchFailed
        if query != searchedQuery {
            searchedQuery = query
            scrollResultsToTop()
        }
    }

    func clearResult() {
        searchResult = nil
        searchedQuery = ""
        quranSearchFailed = false
        selectedRootLemmaId = nil
        lemmaFilteredHits = nil
    }

    /// The best matches are at the top, not at the offset the last list was scrolled to.
    func scrollResultsToTop() {
        resultsScrollOffsetY = 0
        scrollToTopToken &+= 1
    }

    func cancelPendingTasks() {
        activeCancelToken?.cancel()
        activeCancelToken = nil
        searchTask?.cancel()
        searchTask = nil
        lemmaFilterTask?.cancel()
        lemmaFilterTask = nil
        isSearchingInFlight = false
    }
}

/// 1:1 Universal Search screen backed strictly by Rust `engine.searchUniversal(query:cancel:)`
/// with cooperative `EngineCancellationToken` on every keystroke, typed Rust recent search items,
/// `'Recite to search'` (`WhichAyahSheetView`), iPad `TabletSearchResults`, and `ExploreBentoView`
/// (Browse All Reciters, Browse All Surahs, and all 12 curated System Playlists).
public struct SearchView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer?
    public let hifzController: IosRecitationController?
    public let script: MushafScript
    public let rewayah: RewayahId
    public let isTabActive: Bool
    public let isBottomGlassSearch: Bool
    /// A new value returns the tab to its first screen; the query stays.
    public let popToRootToken: Int
    public let onOpenPage: (UInt16) -> Void
    public let onOpenVerse: (VerseKey) -> Void
    /// Opens an ayah found by its text, with the 1-based positions of its matched words.
    public let onOpenQuranHit: (VerseKey, [UInt32]) -> Void
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor

    @State private var queryText: String = ""
    @State private var isSearchPresented: Bool = false
    @State private var searchBarMounted: Bool = false
    @State private var searchBarMountTask: Task<Void, Never>?
    @State private var searchState = SearchViewState()
    @State private var showWhichAyahSheet: Bool = false

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer? = nil,
        hifzController: IosRecitationController? = nil,
        script: MushafScript,
        rewayah: RewayahId = .hafs,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        isTabActive: Bool = true,
        isBottomGlassSearch: Bool = false,
        popToRootToken: Int = 0,
        onOpenPage: @escaping (UInt16) -> Void,
        onOpenVerse: @escaping (VerseKey) -> Void,
        onOpenQuranHit: ((VerseKey, [UInt32]) -> Void)? = nil
    ) {
        self.engine = engine
        self.player = player
        self.hifzController = hifzController
        self.script = script
        self.rewayah = rewayah
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.isTabActive = isTabActive
        self.isBottomGlassSearch = isBottomGlassSearch
        self.popToRootToken = popToRootToken
        self.onOpenPage = onOpenPage
        self.onOpenVerse = onOpenVerse
        self.onOpenQuranHit = onOpenQuranHit ?? { verseKey, _ in onOpenVerse(verseKey) }
    }

    private var resolvedRecitationController: IosRecitationController? {
        hifzController ?? IosRecitationController.activeShared
    }

    private var searchPlaceholder: String {
        BayaanLocalizedText.t(
            engine,
            "home:search.placeholder",
            language: language,
            en: "Search surahs, reciters or ayahs",
            ar: "ابحث عن سورة أو قارئ أو آية"
        )
    }

    public var body: some View {
        let effectiveSearchBarMounted = !isBottomGlassSearch || searchBarMounted

        SearchViewInnerContent(
            queryText: $queryText,
            isSearchPresented: $isSearchPresented,
            state: searchState,
            isTabActive: isTabActive,
            isSearchBarMounted: effectiveSearchBarMounted,
            isBottomGlassSearch: isBottomGlassSearch,
            onOpenWhichAyah: {
                openWhichAyahSheet()
            },
            engine: engine,
            player: player,
            hasRecitationController: resolvedRecitationController != nil,
            script: script,
            rewayah: rewayah,
            collectionStore: collectionStore,
            downloadExecutor: downloadExecutor,
            onOpenPage: onOpenPage,
            onOpenVerse: onOpenVerse,
            onOpenQuranHit: onOpenQuranHit
        )
        .modifier(ConditionalTopSafeAreaIgnoreModifier(ignoreTop: isBottomGlassSearch))
        .background(theme.background.ignoresSafeArea())
        .modifier(
            ConditionalSearchableModifier(
                isMounted: effectiveSearchBarMounted,
                text: $queryText,
                isPresented: $isSearchPresented,
                prompt: searchPlaceholder
            )
        )
        #if os(iOS)
        .background(
            SearchNavigationControllerProbe(state: searchState)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
        )
        #endif
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(isBottomGlassSearch ? .hidden : .automatic, for: .navigationBar)
        #endif
        .onAppear {
            syncSearchBarMountState(active: isTabActive)
            handleSearchFocusRequestIfNeeded(force: false)
        }
        .onChange(of: isTabActive) { _, nowActive in
            syncSearchBarMountState(active: nowActive)
            if nowActive {
                handleSearchFocusRequestIfNeeded(force: false)
            }
        }
        .onChange(of: popToRootToken) { _, _ in
            popToRoot()
        }
        .onChange(of: isSearchPresented) { _, nowPresented in
            let hasQuery = !queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            withAnimation(.easeInOut(duration: nowPresented ? 0.20 : 0.18)) {
                searchState.isInSearchMode = nowPresented || hasQuery
            }
        }
        .onDisappear {
            searchBarMountTask?.cancel()
            searchBarMountTask = nil
            searchState.cancelPendingTasks()
        }
        .onReceive(NotificationCenter.default.publisher(for: BayaanSearchFocusCoordinator.requestSearchFocusNotification)) { _ in
            handleSearchFocusRequestIfNeeded(force: true)
        }
        .sheet(
            isPresented: Binding(
                get: { sheetCoordinator == nil && showWhichAyahSheet },
                set: { if !$0 { showWhichAyahSheet = false } }
            )
        ) {
            if let ctrl = resolvedRecitationController {
                WhichAyahSheetView(
                    controller: ctrl,
                    engine: engine,
                    isHafsMushaf: rewayah == .hafs
                ) { verseKey, playFromHere in
                    showWhichAyahSheet = false
                    handleWhichAyahOpen(verseKey: verseKey, playFromHere: playFromHere)
                }
            }
        }
    }

    /// Mirrors `develop-ref/app/(tabs)/(b.search)/index.tsx:39-63`:
    /// iOS 27 keeps the Search tab as the detached trailing glass orb only while
    /// `.tabViewSearchActivation(.searchTabSelection)` (`automaticallyActivatesSearch = true`)
    /// is active. Deferring `.searchable(...)` mount by one MainActor turn after tab selection
    /// prevents UIKit from forcibly raising the keyboard over `ExploreBentoView`, while keeping
    /// the native bottom glass search pill ready to tap.
    ///
    /// `[MINOR-1]` preservation:
    /// - On `!isBottomGlassSearch` (iPad / iOS 17–18 / macOS), `.searchable(...)` remains mounted
    ///   unconditionally so `ConditionalSearchableModifier` never tears down content.
    /// - On `isBottomGlassSearch` (iOS 26/27 iPhone), if the user is deep-pushed inside Search's
    ///   `NavigationStack` (`navigationController.viewControllers.count > 1`), keep `.searchable(...)`
    ///   mounted across tab switches so pushed routes (`ExploreBentoView` tiles, `ReciterDetailView`)
    ///   are never popped; UIKit only inspects `topViewController` on `UISearchTab` selection, so
    ///   returning to a pushed destination cannot auto-activate the root search bar.
    private func syncSearchBarMountState(active: Bool) {
        searchBarMountTask?.cancel()
        searchBarMountTask = nil

        if !isBottomGlassSearch {
            if !active {
                if queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    isSearchPresented = false
                    searchState.isInSearchMode = false
                } else {
                    // Dismissing the search controller would clear its text, and the query with it.
                    #if os(iOS)
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    #endif
                }
            } else {
                if !searchBarMounted {
                    searchBarMounted = true
                }
                #if os(iOS)
                BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                #endif
            }
            return
        }

        guard active else {
            if searchState.hasPushedNavigationRoute {
                return
            }
            searchBarMounted = false
            isSearchPresented = false
            if queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                searchState.isInSearchMode = false
            }
            return
        }

        if BayaanSearchFocusCoordinator.hasPendingSearchFocusRequest {
            if !searchBarMounted {
                searchBarMounted = true
            }
            #if os(iOS)
            BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
            #endif
            return
        }

        guard !searchBarMounted else { return }
        searchBarMountTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled, isTabActive else { return }
            searchBarMounted = true
            #if os(iOS)
            await Task.yield()
            guard !Task.isCancelled else { return }
            BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
            #endif
        }
    }

    private func handleSearchFocusRequestIfNeeded(force: Bool) {
        let shouldFocus = force || BayaanSearchFocusCoordinator.hasPendingSearchFocusRequest
        guard shouldFocus else { return }
        _ = BayaanSearchFocusCoordinator.consumePendingSearchFocus()
        searchBarMountTask?.cancel()
        searchBarMountTask = nil
        #if os(iOS)
        if searchState.hasPushedNavigationRoute {
            searchState.navigationController?.popToRootViewController(animated: false)
        }
        #endif
        searchBarMounted = true
        isSearchPresented = true
        #if os(iOS)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
            BayaanSearchFocusCoordinator.focusVisibleSearchBarInKeyWindow()
        }
        #endif
    }

    private func popToRoot() {
        #if os(iOS)
        if searchState.hasPushedNavigationRoute {
            searchState.navigationController?.popToRootViewController(animated: true)
        }
        #endif
    }

    private func openWhichAyahSheet() {
        guard let ctrl = resolvedRecitationController else { return }
        #if os(iOS)
        // Mirror `ReciteToSearchRow.tsx:21` (`Keyboard.dismiss(); SheetManager.show('which-ayah');`)
        // so the iOS keyboard never collides with or compresses `WhichAyahSheetView`.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        if let sheetCoordinator {
            sheetCoordinator.present(
                .whichAyah(
                    controller: ctrl,
                    studyService: nil,
                    isHafsMushaf: rewayah == .hafs,
                    onOpenInMushaf: { verseKey, playFromHere in
                        sheetCoordinator.dismissActive()
                        handleWhichAyahOpen(verseKey: verseKey, playFromHere: playFromHere)
                    }
                )
            )
        } else {
            showWhichAyahSheet = true
        }
    }

    private func handleWhichAyahOpen(verseKey: VerseKey, playFromHere: Bool) {
        onOpenVerse(verseKey)
        if playFromHere, let player {
            let surahMeta = try? engine.surah(number: verseKey.surah)
            let surahName: String = {
                if let meta = surahMeta {
                    let localized = language == .ar ? meta.nameArabic : meta.name
                    if !localized.isEmpty { return localized }
                }
                let formattedNum = engine.formatNumber(Int64(verseKey.surah))
                return BayaanLocalizedText.tWith(
                    engine,
                    "common:labels.surahNumber",
                    params: [TranslationParam(key: "number", value: formattedNum)],
                    language: language,
                    en: "Surah \(verseKey.surah)",
                    ar: "سورة \(formattedNum)"
                )
            }()
            player.playVerse(verseKey, surahName: surahName)
        }
    }
}

// MARK: - Conditional `.searchable`, Top Safe-Area, Scroll & Navigation Preservation Helpers

/// Dynamically mounts `.searchable(...)` strictly on demand for iOS 26/27 `isBottomGlassSearch`.
///
/// Architectural rationale (Bug #1 on iOS 27.2.1 & `[MINOR-1]`):
/// SwiftUI's `.searchable(...)` exposes no `isEnabled` toggle on iOS 17–27, and iOS 27's
/// `Tab(..., role: .search)` + `.tabViewSearchActivation(.searchTabSelection)` synchronously
/// activates `navigationItem.searchController` (raising the keyboard over `ExploreBentoView`) if
/// `.searchable(...)` is already attached at tab-selection time. Keeping this deferred focus-mount
/// pattern on Search root transitions is strictly required for iOS 27.2.1 parity. To keep it
/// non-destructive in practice: (1) `!isBottomGlassSearch` always passes `isMounted == true`,
/// (2) deep-pushed routes skip unmounting via `SearchNavigationControllerProbe`, and (3) hoisted
/// `SearchViewState` + `SearchScrollPreservationModifier` restore session state and scroll offsets.
private struct ConditionalSearchableModifier: ViewModifier {
    let isMounted: Bool
    @Binding var text: String
    @Binding var isPresented: Bool
    let prompt: String

    func body(content: Content) -> some View {
        if isMounted {
            content.searchable(
                text: $text,
                isPresented: $isPresented,
                placement: .automatic,
                prompt: prompt
            )
        } else {
            content
        }
    }
}

private struct ConditionalTopSafeAreaIgnoreModifier: ViewModifier {
    let ignoreTop: Bool

    func body(content: Content) -> some View {
        // Structurally stable across dynamic window-width changes (zero `if/else` identity flip).
        content.ignoresSafeArea(edges: ignoreTop ? .top : [])
    }
}

#if os(iOS)
private struct SearchNavigationControllerProbe: UIViewRepresentable {
    let state: SearchViewState

    func makeUIView(context: Context) -> SearchNavigationProbeView {
        let view = SearchNavigationProbeView()
        view.isHidden = true
        view.isUserInteractionEnabled = false
        view.onAttach = { [weak state] navController in
            state?.navigationController = navController
        }
        return view
    }

    func updateUIView(_ uiView: SearchNavigationProbeView, context: Context) {
        uiView.onAttach = { [weak state] navController in
            state?.navigationController = navController
        }
        uiView.resolveNavigationController()
    }
}

private final class SearchNavigationProbeView: UIView {
    var onAttach: ((UINavigationController?) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        resolveNavigationController()
    }

    func resolveNavigationController() {
        var responder: UIResponder? = self
        while let current = responder {
            if let vc = current as? UIViewController {
                if let nav = vc.navigationController ?? (vc as? UINavigationController) {
                    onAttach?(nav)
                    return
                }
            }
            responder = current.next
        }
    }
}
#endif

/// Returns the results to the top when asked, and with `isEnabled` also restores saved offsets.
private struct SearchScrollPreservationModifier: ViewModifier {
    /// The id of the scrolled content.
    static let contentId = "search_scroll_content"

    let isEnabled: Bool
    let canRecord: Bool
    let context: SearchScrollContext
    let query: String
    let state: SearchViewState

    func body(content: Content) -> some View {
        if isEnabled, #available(iOS 18.0, macOS 15.0, *) {
            content.modifier(
                IOS18SearchScrollPreservationModifier(
                    isEnabled: isEnabled,
                    canRecord: canRecord,
                    context: context,
                    query: query,
                    state: state
                )
            )
        } else {
            ScrollViewReader { proxy in
                content.onChange(of: state.scrollToTopToken) { _, _ in
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        proxy.scrollTo(Self.contentId, anchor: .top)
                    }
                }
            }
        }
    }
}

@available(iOS 18.0, macOS 15.0, *)
private struct IOS18SearchScrollPreservationModifier: ViewModifier {
    let isEnabled: Bool
    let canRecord: Bool
    let context: SearchScrollContext
    let query: String
    let state: SearchViewState

    @State private var scrollPosition: ScrollPosition
    @State private var isApplyingSavedOffset: Bool
    @State private var restoreResetTask: Task<Void, Never>?

    init(
        isEnabled: Bool,
        canRecord: Bool,
        context: SearchScrollContext,
        query: String,
        state: SearchViewState
    ) {
        self.isEnabled = isEnabled
        self.canRecord = canRecord
        self.context = context
        self.query = query
        self.state = state
        let initialY = isEnabled ? state.savedScrollOffset(for: context, query: query) : 0
        self._scrollPosition = State(
            initialValue: initialY > 1
                ? ScrollPosition(idType: Never.self, y: initialY)
                : ScrollPosition(idType: Never.self)
        )
        self._isApplyingSavedOffset = State(initialValue: initialY > 1)
    }

    func body(content: Content) -> some View {
        content
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, geometry.contentOffset.y + geometry.contentInsets.top)
            } action: { _, newOffsetY in
                guard isEnabled, canRecord, !isApplyingSavedOffset else { return }
                state.recordScrollOffset(newOffsetY, for: context, query: query)
            }
            .onAppear {
                restoreScroll(allowZero: false)
            }
            .onChange(of: context) { _, _ in
                restoreScroll(allowZero: true)
            }
            .onChange(of: state.scrollToTopToken) { _, _ in
                restoreScroll(allowZero: true)
            }
            .onDisappear {
                restoreResetTask?.cancel()
                restoreResetTask = nil
            }
    }

    private func restoreScroll(allowZero: Bool) {
        guard isEnabled else {
            isApplyingSavedOffset = false
            return
        }
        let targetY = state.savedScrollOffset(for: context, query: query)
        guard allowZero || targetY > 1 else {
            isApplyingSavedOffset = false
            return
        }
        restoreResetTask?.cancel()
        isApplyingSavedOffset = true
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            scrollPosition.scrollTo(y: targetY)
        }
        restoreResetTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }
            isApplyingSavedOffset = false
        }
    }
}

// MARK: - Inner Search Content (Reads `@Environment(\.isSearching)` Inside `.searchable` Scope)

private struct SearchViewInnerContent: View {
    private static let debounceNanoseconds: UInt64 = 300_000_000

    @Environment(\.bayaanPalette) private var palette
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.isSearching) private var envIsSearching
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    @Binding var queryText: String
    @Binding var isSearchPresented: Bool
    @Bindable var state: SearchViewState
    let isTabActive: Bool
    let isSearchBarMounted: Bool
    let isBottomGlassSearch: Bool
    let onOpenWhichAyah: () -> Void

    let engine: any BayaanEngineProtocol
    let player: BayaanAudioPlayer?
    let hasRecitationController: Bool
    let script: MushafScript
    let rewayah: RewayahId
    @Bindable var collectionStore: UserCollectionStore
    @Bindable var downloadExecutor: BayaanDownloadExecutor
    let onOpenPage: (UInt16) -> Void
    let onOpenVerse: (VerseKey) -> Void
    let onOpenQuranHit: (VerseKey, [UInt32]) -> Void

    private var trimmedQuery: String {
        queryText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var activeScrollContext: SearchScrollContext {
        if !trimmedQuery.isEmpty { return .results }
        if state.isInSearchMode { return .idle }
        return .explore
    }

    private var surahById: [UInt16: SurahMeta] {
        state.surahsById.isEmpty
            ? Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0) })
            : state.surahsById
    }

    private func resolvedWindowSafeTop() -> CGFloat {
        #if os(iOS)
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        return (scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first)?.safeAreaInsets.top ?? 0
        #else
        return 0
        #endif
    }

    var body: some View {
        GeometryReader { proxy in
            let viewportWidth = max(320, proxy.size.width)
            let isTablet = BayaanScale.isTablet || sizeClass == .regular || viewportWidth >= 720
            let topPadding: CGFloat = isBottomGlassSearch ? resolvedWindowSafeTop() : 0
            let bottomPadding: CGFloat = (isBottomGlassSearch || isTablet) ? BayaanScale.ms(28) : 108

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    if !trimmedQuery.isEmpty {
                        activeSearchResultsBody(viewportWidth: viewportWidth, isTablet: isTablet)
                            .padding(.top, BayaanScale.ms(8))
                    } else if state.isInSearchMode {
                        searchIdleBody(viewportWidth: viewportWidth)
                            .transition(.opacity)
                    } else {
                        ExploreBentoView(
                            engine: engine,
                            player: player,
                            collectionStore: collectionStore,
                            downloadExecutor: downloadExecutor,
                            onOpenSurahInMushaf: { surahId in
                                onOpenVerse(VerseKey(surah: surahId, ayah: 1))
                            }
                        )
                        .transition(.opacity)
                    }
                }
                .padding(.top, topPadding)
                .padding(.bottom, bottomPadding)
                .id(SearchScrollPreservationModifier.contentId)
            }
            .scrollDismissesKeyboard(.interactively)
            .modifier(
                SearchScrollPreservationModifier(
                    isEnabled: isBottomGlassSearch,
                    canRecord: isTabActive && isSearchBarMounted,
                    context: activeScrollContext,
                    query: trimmedQuery,
                    state: state
                )
            )
            .background(theme.background)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search_screen")
        .task {
            await hydrateRecentsAndCatalog()
        }
        .onAppear {
            if SearchFlow.needsSearch(
                query: trimmedQuery,
                searchedQuery: state.searchedQuery,
                isSearching: state.isSearchingInFlight
            ) {
                scheduleUniversalSearch(for: queryText)
            }
        }
        .onChange(of: envIsSearching) { _, nowSearching in
            if !nowSearching && trimmedQuery.isEmpty && isSearchPresented {
                isSearchPresented = false
            }
            withAnimation(.easeInOut(duration: nowSearching ? 0.20 : 0.18)) {
                state.isInSearchMode = nowSearching || !trimmedQuery.isEmpty
            }
        }
        .onChange(of: queryText) { _, newValue in
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty && !state.isInSearchMode {
                state.isInSearchMode = true
            }
            scheduleUniversalSearch(for: newValue)
        }
        .onChange(of: state.selectedRootLemmaId) { _, newLemmaId in
            reloadLemmaFilteredHits(lemmaId: newLemmaId)
        }
    }

    // MARK: - Idle Search Mode (`ReciteToSearchRow` + Typed Rust Recents or Feather `@ms(36)` Empty State)

    @ViewBuilder
    private func searchIdleBody(viewportWidth: CGFloat) -> some View {
        reciteToSearchRow

        if !state.recentItems.isEmpty {
            recentSearchesSection
        } else {
            VStack(spacing: BayaanScale.ms(5)) {
                M5FeatherIconView(
                    .search,
                    size: BayaanScale.ms(36),
                    color: theme.textSecondary.opacity(0.45),
                    lineWidth: 2.0
                )
                Text(
                    BayaanLocalizedText.t(
                        engine,
                        "home:search.noRecent",
                        language: language,
                        en: "No recent searches",
                        ar: "لا توجد عمليات بحث حديثة"
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                    .foregroundStyle(theme.textSecondary.opacity(0.80))
                    .padding(.top, BayaanScale.ms(14))
                Text(
                    BayaanLocalizedText.t(
                        engine,
                        "home:search.noRecentHint",
                        language: language,
                        en: "Your search history will appear here",
                        ar: "سيظهر سجل البحث هنا"
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .medium, language: language))
                    .foregroundStyle(theme.textSecondary.opacity(0.64))
            }
            .frame(maxWidth: .infinity)
            .padding(.top, max(120, viewportWidth * 0.35))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("search_empty_state")
        }
    }

    /// Polished native `ReciteToSearchRow` entry card opening `WhichAyahSheetView`.
    @ViewBuilder
    private var reciteToSearchRow: some View {
        #if os(iOS)
        if hasRecitationController {
            let title = BayaanLocalizedText.t(
                engine,
                "home:search.reciteToSearch",
                language: language,
                en: "Recite to search",
                ar: "ابحث بالتلاوة"
            )
            let subtitle = BayaanLocalizedText.t(
                engine,
                "home:search.reciteToSearchHint",
                language: language,
                en: "Recite a few words and Bayaan finds the ayah.",
                ar: "اتلُ بضع كلمات ويجد بيان الآية."
            )
            Button {
                BayaanHaptics.impact(.light)
                onOpenWhichAyah()
            } label: {
                HStack(spacing: BayaanScale.ms(12)) {
                    ZStack {
                        Circle()
                            .fill(theme.text.opacity(theme.isDarkMode ? 0.10 : 0.07))
                            .frame(width: BayaanScale.ms(40), height: BayaanScale.ms(40))
                        BayaanSheetVectorIcon(
                            .featherMic,
                            size: BayaanScale.ms(18),
                            color: theme.text
                        )
                    }

                    VStack(alignment: .leading, spacing: BayaanScale.ms(2.5)) {
                        Text(title)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                        Text(subtitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    M5FeatherIconView(
                        .chevronRight,
                        size: BayaanScale.ms(16),
                        color: theme.textSecondary.opacity(0.45),
                        lineWidth: 2.0
                    )
                }
                .padding(.vertical, BayaanScale.ms(12))
                .padding(.horizontal, BayaanScale.ms(14))
                .background(
                    theme.text.opacity(theme.isDarkMode ? 0.055 : 0.038),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                        .strokeBorder(theme.text.opacity(theme.isDarkMode ? 0.09 : 0.065), lineWidth: 1)
                )
                .bayaanPointerHover(cornerRadius: BayaanScale.ms(14))
                .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
            }
            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.985))
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.top, BayaanScale.ms(12))
            .padding(.bottom, BayaanScale.ms(8))
            .accessibilityLabel(title)
            .accessibilityIdentifier("search_recite_to_search_row")
        }
        #endif
    }

    // MARK: - Rust-Persisted Typed Recent Searches (`RecentSearchItemModel`)

    private var recentSearchesSection: some View {
        let lookup = surahById
        let headerTrack = BayaanTypographyRegistry.safeTracking(1.0, for: language)
        let recentHeaderRaw = BayaanLocalizedText.t(
            engine,
            "home:search.recentSearches",
            language: language,
            en: "Recent searches",
            ar: "عمليات البحث الأخيرة"
        )
        let recentHeaderText = language.isRTL ? recentHeaderRaw : recentHeaderRaw.uppercased()
        let clearLabel = BayaanLocalizedText.t(
            engine,
            "common:actions.clear",
            language: language,
            en: "Clear",
            ar: "مسح"
        )
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(recentHeaderText)
                    .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: language))
                    .tracking(headerTrack)
                    .foregroundStyle(theme.textSecondary.opacity(0.50))

                Spacer()

                Button {
                    clearAllRecents()
                } label: {
                    Text(clearLabel)
                        .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary.opacity(0.50))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .bayaanPointerHover(cornerRadius: 6)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search_clear_recents_button")
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.bottom, BayaanScale.ms(12))

            ForEach(state.recentItems) { item in
                recentItemRow(item, surahLookup: lookup)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search_recent_section")
    }

    @ViewBuilder
    private func recentItemRow(_ item: RecentSearchItemModel, surahLookup: [UInt16: SurahMeta]) -> some View {
        switch item.kind {
        case .surah:
            if let sid = UInt16(item.targetId), let surah = surahLookup[sid] {
                SurahItemRowView(
                    surah: surah,
                    engine: engine,
                    showOptionsButton: false,
                    accessibilityIdPrefix: "search_recent_surah",
                    pressAction: .read,
                    onPress: {
                        openSurahFromSearch(surah)
                    }
                )
            }

        case .reciter:
            if let reciter = resolveReciter(id: item.targetId) {
                reciterResultRow(reciter, prefix: "search_recent_reciter", onRemove: nil)
            }

        case .verse:
            RecentVerseRowView(
                item: item,
                engine: engine,
                onPress: {
                    if let key = try? VerseKey.parse(item.targetId) {
                        recordRecentVerse(verseKey: key, label: item.displayLabel, positions: item.positions)
                        onOpenQuranHit(key, item.positions)
                    }
                },
                onRemove: nil
            )
        }
    }

    // MARK: - Active Universal Search Results (Rust `searchUniversal(query:cancel:)`)

    @ViewBuilder
    private func activeSearchResultsBody(viewportWidth: CGFloat, isTablet: Bool) -> some View {
        let lookup = surahById

        if state.isSearchingInFlight && state.searchResult == nil {
            searchingView
        } else if let result = state.searchResult {
            let isRootOutcome: Bool = {
                if case .root = result.quranOutcome { return true }
                return false
            }()
            let visibleCatalogHits = isRootOutcome ? [] : result.catalogHits
            let surahHits = visibleCatalogHits.compactMap { hit -> SurahMeta? in
                if case let .surah(sid, _) = hit { return lookup[sid] }
                return nil
            }
            let reciterHits = visibleCatalogHits.compactMap { hit -> CatalogReciter? in
                if case let .reciter(rid, _) = hit { return resolveReciter(id: rid) }
                return nil
            }
            let quranSearchFailed = state.quranSearchFailed && !state.isSearchingInFlight
            let hasAnyHits = !visibleCatalogHits.isEmpty
                || hasQuranHits(result.quranOutcome)
                || quranSearchFailed

            switch SearchFlow.phase(hasHits: hasAnyHits, isSearching: state.isSearchingInFlight) {
            case .searching:
                searchingView
            case .noResults:
                noResultsView(isQuranQuery: result.isQuranQuery)
            case .results:
                // Swapped keyboard layout hint (e.g., Latin typed on Arabic keyboard)
                if let swapped = result.swappedQuranQuery, !swapped.isEmpty {
                    HStack(spacing: BayaanScale.ms(6)) {
                        Text(language == .ar ? "نتائج البحث عن:" : "Showing Quran results for")
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                        Text("«\(swapped)»")
                            .font(MushafFontLoader.shared.arabicReadingFont(size: BayaanScale.ms(16)))
                            .foregroundStyle(theme.text)
                    }
                    .padding(.horizontal, BayaanScale.ms(18))
                    .padding(.top, BayaanScale.ms(8))
                    .padding(.bottom, BayaanScale.ms(4))
                    .accessibilityIdentifier("search_swapped_query_banner")
                }

                if isTablet && !isRootOutcome {
                    let quranText = extractTextOutcome(from: result.quranOutcome)
                    TabletSearchResultsView(
                        viewportWidth: viewportWidth,
                        catalogHits: visibleCatalogHits,
                        surahHits: surahHits,
                        reciterHits: reciterHits,
                        verseHits: quranText.hits,
                        rootSuggestions: quranText.rootSuggestions,
                        visibleVerseCount: state.visibleQuranCount,
                        totalVerseCount: quranText.totalCount,
                        totalOccurrenceCount: quranText.occurrenceCount,
                        matchKind: quranText.matchKind,
                        showHafsNote: rewayah != .hafs,
                        quranSearchFailed: quranSearchFailed,
                        engine: engine,
                        renderer: MushafRenderer.from(script: script),
                        player: player,
                        collectionStore: collectionStore,
                        downloadExecutor: downloadExecutor,
                        onSelectSurah: { openSurahFromSearch($0) },
                        onSelectReciter: { recordRecentReciter($0) },
                        onSelectVerse: { openVerseFromSearch($0) },
                        onSelectRoot: { selectRootCandidate($0) },
                        onShowMoreVerses: { state.visibleQuranCount += M5SearchLayoutConstants.quranPageSize },
                        onOpenSurahInMushaf: { onOpenVerse(VerseKey(surah: $0, ayah: 1)) },
                        onPlaySurah: { surah in
                            recordRecentSurah(surah)
                            player?.playSurahRespectingReciterChoice(surah, sheetCoordinator: sheetCoordinator)
                        },
                        onScopeChange: { state.scrollResultsToTop() }
                    )
                } else {
                    phoneUniversalResultsList(
                        result: result,
                        surahLookup: lookup,
                        hideCatalogHits: isRootOutcome,
                        quranSearchFailed: quranSearchFailed
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func phoneUniversalResultsList(
        result: UniversalSearchResultModel,
        surahLookup: [UInt16: SurahMeta],
        hideCatalogHits: Bool,
        quranSearchFailed: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // 1. Unified Ranked Catalog Rows (hidden on `.root` outcomes per `SearchView.tsx:311-314`)
            if !hideCatalogHits {
                // Lazy here only: a broad query matches 200 reciters. The ayahs come 30 at a time, and
                // their uneven heights would make the saved scroll offset land elsewhere.
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(result.catalogHits) { hit in
                        switch hit {
                        case let .surah(surahId, _):
                            if let surah = surahLookup[surahId] {
                                SurahItemRowView(
                                    surah: surah,
                                    engine: engine,
                                    isCurrentTrack: player?.playbackState.currentTrack?.surah == surah.id,
                                    isPlaying: (player?.isActivelyPlaying ?? false)
                                        && player?.playbackState.currentTrack?.surah == surah.id,
                                    showOptionsButton: false,
                                    accessibilityIdPrefix: "search_surah_row",
                                    pressAction: .read,
                                    onPress: { openSurahFromSearch(surah) }
                                )
                                .contextMenu {
                                    Button {
                                        openSurahFromSearch(surah)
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
                                    Button {
                                        recordRecentSurah(surah)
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
                                    Button {
                                        let url = engine.shareSurahUrl(surah: surah.id, ayah: nil)
                                        M5ShareSheetPresenter.present(items: [url])
                                    } label: {
                                        Label(
                                            BayaanLocalizedText.t(
                                                engine,
                                                "common:actions.share",
                                                language: language,
                                                en: "Share",
                                                ar: "مشاركة"
                                            ),
                                            systemImage: "square.and.arrow.up"
                                        )
                                    }
                                }
                            }

                        case let .reciter(reciterId, _):
                            if let reciter = resolveReciter(id: reciterId) {
                                reciterResultRow(reciter, prefix: "search_reciter_row", onRemove: nil)
                            }
                        }
                    }
                }
            }

            if quranSearchFailed {
                QuranSearchFailedRowView(engine: engine)
            }

            // 2. Offline Quran Search Outcome (Text / Root / Lemma Chips / 30-item Pagination)
            quranOutcomeSection(result: result)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search_results_list")
    }

    @ViewBuilder
    private func quranOutcomeSection(result: UniversalSearchResultModel) -> some View {
        switch result.quranOutcome {
        case .none:
            EmptyView()

        case let .text(textResult, rootSuggestions):
            if !textResult.hits.isEmpty || !rootSuggestions.isEmpty {
                if !textResult.hits.isEmpty {
                    QuranSectionHeaderView(
                        ayahCount: textResult.ayahCount,
                        occurrenceCount: textResult.occurrenceCount,
                        matchKind: textResult.kind,
                        showHafsNote: rewayah != .hafs,
                        engine: engine
                    )
                }

                if !rootSuggestions.isEmpty {
                    QuranRootSuggestionsView(roots: rootSuggestions, engine: engine) { root in
                        selectRootCandidate(root)
                    }
                }

                let displayed = Array(textResult.hits.prefix(state.visibleQuranCount))
                ForEach(displayed) { hit in
                    QuranVerseHitRowView(hit: hit, engine: engine, renderer: MushafRenderer.from(script: script)) {
                        openVerseFromSearch(hit)
                    }
                }

                let remaining = max(0, textResult.hits.count - displayed.count)
                if remaining > 0 {
                    QuranShowMoreRowView(remainingCount: remaining, engine: engine) {
                        state.visibleQuranCount += M5SearchLayoutConstants.quranPageSize
                    }
                }
            }

        case let .root(_, candidates, rootHits):
            if let rootHits {
                QuranRootHeaderView(root: rootHits.root, showHafsNote: rewayah != .hafs, engine: engine)

                if !rootHits.lemmas.isEmpty {
                    QuranRootLemmaChipsView(
                        lemmas: rootHits.lemmas,
                        totalWords: rootHits.root.words,
                        selectedLemmaId: $state.selectedRootLemmaId,
                        engine: engine
                    )
                }

                let activeHits = QuranResultCopy.rootHits(
                    rootHits,
                    selectedLemmaId: state.selectedRootLemmaId,
                    lemmaHits: state.lemmaFilteredHits
                )
                let displayed = Array(activeHits.prefix(state.visibleQuranCount))
                ForEach(displayed) { hit in
                    QuranVerseHitRowView(hit: hit, engine: engine, renderer: MushafRenderer.from(script: script)) {
                        openVerseFromSearch(hit)
                    }
                }

                let remaining = max(0, activeHits.count - displayed.count)
                if remaining > 0 {
                    QuranShowMoreRowView(remainingCount: remaining, engine: engine) {
                        state.visibleQuranCount += M5SearchLayoutConstants.quranPageSize
                    }
                }

                let otherRoots = QuranResultCopy.otherRoots(candidates, shown: rootHits.root)
                if !otherRoots.isEmpty {
                    QuranRootSuggestionsView(roots: otherRoots, engine: engine) { root in
                        selectRootCandidate(root)
                    }
                }
            } else if !candidates.isEmpty {
                VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                    Text(language == .ar ? "الجذور المطابقة" : "Matching Roots")
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .bold, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .padding(.horizontal, BayaanScale.ms(18))
                        .padding(.top, BayaanScale.ms(12))

                    QuranRootSuggestionsView(roots: candidates, engine: engine) { root in
                        selectRootCandidate(root)
                    }
                }
            }
        }
    }

    private func reloadLemmaFilteredHits(lemmaId: UInt32?) {
        state.lemmaFilterTask?.cancel()
        state.visibleQuranCount = M5SearchLayoutConstants.quranPageSize
        guard let lemmaId,
              case let .root(_, _, rootHits?) = state.searchResult?.quranOutcome
        else {
            state.lemmaFilteredHits = nil
            return
        }
        let rootId = rootHits.root.id
        let eng = engine
        let viewState = state
        state.lemmaFilterTask = Task { @MainActor in
            let fetched = await Task.detached(priority: .userInitiated) {
                (try? eng.searchRootById(rootId: rootId, lemmaId: lemmaId))?.hits
            }.value
            guard !Task.isCancelled, viewState.selectedRootLemmaId == lemmaId else { return }
            viewState.lemmaFilteredHits = fetched
        }
    }

    @ViewBuilder
    private func reciterResultRow(
        _ reciter: CatalogReciter,
        prefix: String,
        onRemove: (() -> Void)?
    ) -> some View {
        if let player {
            NavigationLink {
                ReciterDetailView(
                    reciter: reciter,
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    onOpenSurahInMushaf: { surahId in
                        onOpenVerse(VerseKey(surah: surahId, ayah: 1))
                    }
                )
            } label: {
                ReciterItemRowView(
                    reciter: reciter,
                    engine: engine,
                    accessibilityIdPrefix: prefix,
                    onRemove: onRemove
                )
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded {
                recordRecentReciter(reciter)
            })
        } else {
            ReciterItemRowView(
                reciter: reciter,
                engine: engine,
                accessibilityIdPrefix: prefix,
                onRemove: onRemove
            )
        }
    }

    private var searchingView: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .padding(.vertical, BayaanScale.ms(40))
    }

    private func noResultsView(isQuranQuery: Bool) -> some View {
        VStack(spacing: BayaanScale.ms(8)) {
            M5FeatherIconView(
                .search,
                size: BayaanScale.ms(34),
                color: theme.textSecondary.opacity(0.45)
            )
            Text(
                BayaanLocalizedText.t(
                    engine,
                    "common:status.noResults",
                    language: language,
                    en: "No results found",
                    ar: "لا توجد نتائج"
                )
            )
                .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                .foregroundStyle(theme.textSecondary.opacity(0.80))
            Text(QuranResultCopy.noResultsHint(isQuranQuery: isQuranQuery, engine: engine, language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .regular, language: language))
                .foregroundStyle(theme.textSecondary.opacity(0.64))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, BayaanScale.ms(64))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("search_no_results")
    }

    // MARK: - Cooperative Cancellable Rust Search Engine Pipeline

    private func scheduleUniversalSearch(for rawQuery: String) {
        state.cancelPendingTasks()

        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != state.lastScrollQuery {
            state.lastScrollQuery = trimmed
            state.resultsScrollOffsetY = 0
        }
        guard !trimmed.isEmpty else {
            state.clearResult()
            state.isSearchingInFlight = false
            state.visibleQuranCount = M5SearchLayoutConstants.quranPageSize
            return
        }

        let eng = engine
        let viewState = state
        let token = eng.createCancellationToken()
        state.activeCancelToken = token
        state.isSearchingInFlight = true
        state.selectedRootLemmaId = nil
        state.lemmaFilteredHits = nil
        state.visibleQuranCount = M5SearchLayoutConstants.quranPageSize

        state.searchTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: Self.debounceNanoseconds)
            } catch {
                return
            }
            guard !Task.isCancelled, !token.isCancelled else { return }

            let payload: (SearchAnswer, [String: CatalogReciter])? =
                await Task.detached(priority: .userInitiated) {
                    guard !Task.isCancelled, !token.isCancelled else { return nil }
                    guard let answer = SearchFlow.answer(to: trimmed, engine: eng, cancel: token) else { return nil }
                    if Task.isCancelled || token.isCancelled { return nil }
                    var newlyLoaded: [String: CatalogReciter] = [:]
                    for hit in answer.result.catalogHits {
                        if case let .reciter(rid, _) = hit {
                            if let rec = try? eng.reciter(id: rid) {
                                newlyLoaded[rid] = rec
                            }
                        }
                    }
                    if Task.isCancelled || token.isCancelled { return nil }
                    return (answer, newlyLoaded)
                }.value

            guard !Task.isCancelled, !token.isCancelled else { return }
            guard let payload else {
                viewState.isSearchingInFlight = false
                return
            }
            for (k, v) in payload.1 {
                viewState.recitersById[k] = v
            }
            viewState.showAnswer(payload.0, for: trimmed)
            viewState.isSearchingInFlight = false
        }
    }

    // MARK: - Rust Recents & Catalog Hydration

    private func hydrateRecentsAndCatalog() async {
        let eng = engine
        let needsCatalog = !state.hasHydratedCatalog
        let loaded = await Task.detached(priority: .userInitiated) { () -> ([RecentSearchItemModel], [String: CatalogReciter]?, [UInt16: SurahMeta]?) in
            let recents = (try? eng.recentSearchItemsList()) ?? []
            guard needsCatalog else { return (recents, nil, nil) }
            var recMap: [String: CatalogReciter] = [:]
            if let allReciters = try? eng.listRecitersSortedByName(arabic: false) {
                for r in allReciters {
                    recMap[r.id] = r
                }
            }
            let surahMap = Dictionary(uniqueKeysWithValues: eng.surahs().map { ($0.id, $0) })
            return (recents, recMap, surahMap)
        }.value

        guard !Task.isCancelled else { return }
        state.recentItems = loaded.0
        if let recMap = loaded.1 {
            state.recitersById = recMap
        }
        if let surahMap = loaded.2 {
            state.surahsById = surahMap
            state.hasHydratedCatalog = true
        }
    }

    private func resolveReciter(id: String) -> CatalogReciter? {
        if let cached = state.recitersById[id] { return cached }
        return try? engine.reciter(id: id)
    }

    private func openSurahFromSearch(_ surah: SurahMeta) {
        recordRecentSurah(surah)
        onOpenVerse(VerseKey(surah: surah.id, ayah: 1))
    }

    private func openVerseFromSearch(_ hit: SearchHit) {
        let label = hit.arabicSnippet.isEmpty ? hit.verseKey.keyString : String(hit.arabicSnippet.prefix(64))
        recordRecentVerse(verseKey: hit.verseKey, label: label, positions: hit.matchedPositions)
        onOpenQuranHit(hit.verseKey, hit.matchedPositions)
    }

    private func recordRecentSurah(_ surah: SurahMeta) {
        let item = RecentSearchItemModel(
            kind: .surah,
            targetId: String(surah.id),
            displayLabel: surah.name,
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        if let updated = try? engine.recentSearchItemsPush(item) {
            state.recentItems = updated
        }
    }

    private func recordRecentReciter(_ reciter: CatalogReciter) {
        let item = RecentSearchItemModel(
            kind: .reciter,
            targetId: reciter.id,
            displayLabel: reciter.name,
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        if let updated = try? engine.recentSearchItemsPush(item) {
            state.recentItems = updated
        }
    }

    private func recordRecentVerse(verseKey: VerseKey, label: String?, positions: [UInt32]) {
        let item = RecentSearchItemModel(
            kind: .verse,
            targetId: verseKey.keyString,
            positions: positions,
            displayLabel: label,
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        if let updated = try? engine.recentSearchItemsPush(item) {
            state.recentItems = updated
        }
    }

    private func removeRecent(kind: RecentSearchItemKindModel, targetId: String) {
        _ = try? engine.recentSearchItemsRemove(kind: kind, targetId: targetId)
        state.recentItems = (try? engine.recentSearchItemsList()) ?? []
    }

    private func clearAllRecents() {
        _ = try? engine.recentSearchItemsClear()
        collectionStore.clearRecentSearches()
        state.recentItems = []
    }

    private func selectRootCandidate(_ root: QuranRootModel) {
        let keyword = BayaanLocalizedText.t(
            engine,
            "reader:quranSearch.rootKeyword",
            language: language,
            en: "root",
            ar: "جذر"
        )
        queryText = engine.rootQueryString(root: root.root, keyword: keyword)
    }

    // MARK: - Helpers

    private func hasQuranHits(_ outcome: QuranSearchOutcomeModel) -> Bool {
        switch outcome {
        case .none:
            return false
        case let .text(result, rootSuggestions):
            return !result.hits.isEmpty || !rootSuggestions.isEmpty
        case let .root(_, candidates, result):
            return result != nil || !candidates.isEmpty
        }
    }

    private func extractTextOutcome(
        from outcome: QuranSearchOutcomeModel
    ) -> (
        hits: [SearchHit],
        totalCount: UInt32,
        occurrenceCount: UInt32,
        matchKind: QuranTextMatchKindModel?,
        rootSuggestions: [QuranRootModel]
    ) {
        switch outcome {
        case let .text(result, rootSuggestions):
            return (result.hits, result.ayahCount, result.occurrenceCount, result.kind, rootSuggestions)
        case let .root(_, _, result):
            return (result?.hits ?? [], result?.root.ayahs ?? 0, result?.root.words ?? 0, nil, [])
        case .none:
            return ([], 0, 0, nil, [])
        }
    }
}
