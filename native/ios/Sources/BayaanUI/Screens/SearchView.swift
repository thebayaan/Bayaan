import BayaanCoreModels
import Observation
import SwiftUI
#if os(iOS)
import UIKit
#endif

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
    /// The window's width, sidebar included; iPad results pick one or two columns from it.
    public let windowWidth: CGFloat?
    public let onOpenPage: (UInt16) -> Void
    public let onOpenVerse: (VerseKey) -> Void
    /// Opens an ayah found by its text, with the 1-based positions of its matched words.
    public let onOpenQuranHit: (VerseKey, [UInt32]) -> Void
    /// Opens a surah at its start, without selecting its first ayah.
    public let onOpenSurah: (UInt16) -> Void
    /// Opens the reader on an ayah with its playback options, which ask for a reciter and play from there.
    public let onChooseReciter: ((VerseKey) -> Void)?
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor

    @State private var queryText: String = ""
    @State private var isSearchPresented: Bool = false
    @State private var searchBarMounted: Bool = false
    @State private var searchBarMountTask: Task<Void, Never>?
    @State private var searchState = SearchViewState()
    @State private var showWhichAyahSheet: Bool = false
    /// Raised to put the cursor in RN's own search field, see `LegacySearchBar`.
    @State private var searchFieldFocusRequest: Int = 0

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
        windowWidth: CGFloat? = nil,
        onOpenPage: @escaping (UInt16) -> Void,
        onOpenVerse: @escaping (VerseKey) -> Void,
        onOpenQuranHit: ((VerseKey, [UInt32]) -> Void)? = nil,
        onOpenSurah: ((UInt16) -> Void)? = nil,
        onChooseReciter: ((VerseKey) -> Void)? = nil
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
        self.windowWidth = windowWidth
        self.onOpenPage = onOpenPage
        self.onOpenVerse = onOpenVerse
        self.onOpenQuranHit = onOpenQuranHit ?? { verseKey, _ in onOpenVerse(verseKey) }
        self.onOpenSurah = onOpenSurah ?? { onOpenVerse(VerseKey(surah: $0, ayah: 1)) }
        self.onChooseReciter = onChooseReciter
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

        Group {
            if LegacySearchBar.isUsed {
                VStack(spacing: 0) {
                    legacySearchBar
                    searchContent(isSearchBarMounted: true)
                }
            } else {
                searchContent(isSearchBarMounted: effectiveSearchBarMounted)
            }
        }
        .background(theme.background.ignoresSafeArea())
        .modifier(
            ConditionalSearchableModifier(
                isMounted: effectiveSearchBarMounted && !LegacySearchBar.isUsed,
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
        .toolbar(LegacySearchBar.isUsed ? .hidden : .automatic, for: .navigationBar)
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

    private var legacySearchBar: some View {
        LegacySearchBar(
            text: $queryText,
            isActive: $isSearchPresented,
            focusRequest: searchFieldFocusRequest,
            placeholder: searchPlaceholder,
            cancelTitle: BayaanLocalizedText.t(
                engine, "common:actions.cancel", language: language, en: "Cancel", ar: "إلغاء"
            ),
            clearTitle: BayaanLocalizedText.t(
                engine, "common:actions.clear", language: language, en: "Clear", ar: "مسح"
            )
        )
    }

    private func searchContent(isSearchBarMounted: Bool) -> some View {
        SearchViewInnerContent(
            queryText: $queryText,
            isSearchPresented: $isSearchPresented,
            state: searchState,
            isTabActive: isTabActive,
            isSearchBarMounted: isSearchBarMounted,
            isBottomGlassSearch: isBottomGlassSearch,
            windowWidth: windowWidth,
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
            onOpenQuranHit: onOpenQuranHit,
            onOpenSurah: onOpenSurah
        )
        .modifier(ConditionalTopSafeAreaIgnoreModifier(ignoreTop: isBottomGlassSearch))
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
                if LegacySearchBar.isUsed {
                    // RN leaves its own field as it is.
                } else if queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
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
        if LegacySearchBar.isUsed {
            // The tab may only now come on screen, and a field outside the window takes no cursor.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(80))
                searchFieldFocusRequest &+= 1
            }
            return
        }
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
        // No reciter for the Mushaf yet: ask for one, then play from this ayah (`openAt`, `WhichAyahSheet.tsx`).
        if playFromHere, let onChooseReciter, !MushafReaderPlaybackRules.hasChosenReciter(in: engine) {
            onChooseReciter(verseKey)
            return
        }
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
