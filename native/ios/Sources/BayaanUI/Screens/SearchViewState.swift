import BayaanCoreModels
import Observation
import SwiftUI
#if os(iOS)
import UIKit
#endif

enum SearchScrollContext: Equatable {
    case explore
    case idle
    case results
}

/// Hoisted search session state owned by `SearchView` so dynamically mounting/unmounting
/// `.searchable(...)` across iOS 26/27 Search tab selection never drops recents, catalog cache,
/// live search results, or per-context scroll offsets.
@Observable
@MainActor
final class SearchViewState {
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
    /// Until the stored list is read, an empty one does not mean there are no recent searches.
    var hasLoadedRecents: Bool = false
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
struct ConditionalSearchableModifier: ViewModifier {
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

/// The centred 720pt column RN gives recents, root results and the loading and empty states on iPad.
struct SearchReadingColumnModifier: ViewModifier {
    let isTablet: Bool

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: isTablet ? 720 : .infinity, alignment: .leading)
            .frame(maxWidth: .infinity)
    }
}

struct ConditionalTopSafeAreaIgnoreModifier: ViewModifier {
    let ignoreTop: Bool

    func body(content: Content) -> some View {
        // Structurally stable across dynamic window-width changes (zero `if/else` identity flip).
        content.ignoresSafeArea(edges: ignoreTop ? .top : [])
    }
}

#if os(iOS)
struct SearchNavigationControllerProbe: UIViewRepresentable {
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

final class SearchNavigationProbeView: UIView {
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
struct SearchScrollPreservationModifier: ViewModifier {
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
