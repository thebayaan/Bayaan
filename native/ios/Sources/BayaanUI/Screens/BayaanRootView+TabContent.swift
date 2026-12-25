import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

extension BayaanRootView {
    // MARK: - Tab Presses

    func selectTab(_ tab: BayaanTab, from source: RootTabPress.Source) {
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

    func selectTabFromKey(_ tab: BayaanTab) {
        guard !sheetCoordinator.hasActiveSheet, coveredReciter == nil else { return }
        selectTab(tab, from: .sidebar)
    }

    func openSearchFromKey() {
        guard !sheetCoordinator.hasActiveSheet, coveredReciter == nil else { return }
        selectTab(.search, from: .sidebar)
        BayaanSearchFocusCoordinator.requestSearchFocus()
    }

    func selectCollectionSection(_ section: CollectionCategoryKind) {
        if RootTabPress.sectionNeedsReset(
            section,
            current: shownTabletCollectionCategory ?? selectedTabletCollectionCategory,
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

    func returnToFirstScreen(of tab: BayaanTab) {
        tabReciters[tab] = nil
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
        if slots.adhkarView == nil, homeRoute?.isAdhkarHub == true {
            reciterAboveHomeRoute = nil
            adhkarHubSignal.popToken &+= 1
            showTab(.home)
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

    /// The first screens that "Go to Reciter" can push from. Home pushes through `homeRoute`.
    @ViewBuilder
    func tabContent(for tab: BayaanTab, windowWidth: CGFloat, isTabletShell: Bool = false) -> some View {
        switch tab {
        case .surahs, .search, .collection:
            tabScreen(for: tab, windowWidth: windowWidth, isTabletShell: isTabletShell)
                .onAppear { pageVisibility.tabRoots[tab, default: 0] += 1 }
                .onDisappear { pageVisibility.tabRoots[tab, default: 0] -= 1 }
                .navigationDestination(
                    item: Binding(get: { tabReciters[tab] }, set: { tabReciters[tab] = $0 })
                ) { push in
                    reciterPage(push)
                }
        case .home:
            tabScreen(for: tab, windowWidth: windowWidth, isTabletShell: isTabletShell)
                .navigationDestination(item: $homeRoute) { route in
                    homeDestinationView(for: route, windowWidth: windowWidth, isTabletShell: isTabletShell)
                        .navigationDestination(item: $reciterAboveHomeRoute) { push in
                            reciterPage(push)
                        }
                }
        default:
            tabScreen(for: tab, windowWidth: windowWidth, isTabletShell: isTabletShell)
        }
    }

    /// Home with its own stack, for the shells without a `TabView`.
    func homeStack(windowWidth: CGFloat, isTabletShell: Bool = false) -> some View {
        RootHomeStack(route: $homeRoute, reciter: $reciterAboveHomeRoute) {
            tabScreen(for: .home, windowWidth: windowWidth, isTabletShell: isTabletShell)
        } page: { page in
            switch page {
            case let .route(route):
                homeDestinationView(for: route, windowWidth: windowWidth, isTabletShell: isTabletShell)
            case let .reciter(push):
                reciterPage(push)
            }
        }
    }

    @ViewBuilder
    private func tabScreen(for tab: BayaanTab, windowWidth: CGFloat, isTabletShell: Bool) -> some View {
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
                    isTabActive: selectedTab == .home && !showMushafModal,
                    onOpenMushafPage: { page in
                        currentPage = page
                        showMushafModal = true
                    },
                    onOpenSurahInMushaf: { surahId in
                        openSurah(surahId)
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
                        // A nonce, as on a link, puts the hub beneath the session.
                        deepLinkNavigationNonce &+= 1
                        homeRoute = .adhkar(
                            categoryId: listId == "saved" ? "saved" : listId,
                            dhikrId: dhikrId,
                            openSaved: listId == "saved",
                            zoomSourceID: zoomID,
                            navigationNonce: deepLinkNavigationNonce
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
                        openSurah(surah.id)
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
                    popToRootToken: popToRootTokens[.search] ?? 0,
                    onOpenPage: { page in
                        currentPage = page
                        showMushafModal = true
                    },
                    onOpenVerse: jumpToVerse,
                    onOpenQuranHit: openQuranHit,
                    onOpenSurah: { openSurah($0) },
                    onChooseReciter: chooseReciterToPlay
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
                    onShownCategoryChange: { category in
                        shownTabletCollectionCategory = category
                    },
                    onOpenVerse: jumpToVerse,
                    onOpenSavedVerse: openSavedVerse
                )
            }

        case .adhkar:
            adhkarContent(categoryId: nil, windowWidth: windowWidth, isTabletShell: isTabletShell)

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
                    isEmbeddedInNavigationStack: !isTabletShell,
                    popToRootToken: popToRootTokens[.settings] ?? 0,
                    studyService: studyService
                )
            }
        }
    }

    @ViewBuilder
    var mushafContent: some View {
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
                onSyncReadingTheme: { syncReadingTheme($0) },
                onShownSurahChange: { page, surahId in
                    // Kept as the asked surah, so that `saveLastRead` does not replace a pick made
                    // in the reader on the same page.
                    askedSurah = AskedSurah(surahId: surahId, page: page)
                    settingsStore.setLastRead(page: page, surahId: surahId)
                }
            )
        }
    }

    @ViewBuilder
    private func homeDestinationView(
        for route: BayaanHomeNavigationRoute,
        windowWidth: CGFloat,
        isTabletShell: Bool
    ) -> some View {
        homeDestinationContent(for: route, windowWidth: windowWidth, isTabletShell: isTabletShell)
            .bayaanZoomDestination(sourceID: route.zoomSourceID, in: homeZoomNamespace)
            .onAppear { pageVisibility.homeRoutePages += 1 }
            .onDisappear { pageVisibility.homeRoutePages -= 1 }
    }

    @ViewBuilder
    private func homeDestinationContent(
        for route: BayaanHomeNavigationRoute,
        windowWidth: CGFloat,
        isTabletShell: Bool
    ) -> some View {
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
                        openSurah(surahId)
                    },
                    initialRewayatId: initialRewayatId,
                    initialSurahId: initialSurahId,
                    initialTimestampSec: initialTimestampSec,
                    isNotFoundSlug: isNotFoundSlug,
                    claimsLinkedPlayback: { [playedLinks] in playedLinks.claim(nonce) }
                )
                .id("\(reciter.id)|\(initialRewayatId ?? "")|\(initialSurahId.map(String.init) ?? "")|\(initialTimestampSec.map(String.init) ?? "")|\(nonce)")
            }

        case let .adhkar(categoryId, dhikrId, openSaved, _, nonce, focusesDhikrInList):
            if let custom = slots.adhkarView {
                custom(categoryId)
            } else {
                RootAdhkarHubReader(signal: adhkarHubSignal) { popToHubToken in
                    AdhkarView(
                        engine: engine,
                        player: player,
                        initialCategoryId: categoryId,
                        collectionStore: collectionStore,
                        initialDhikrId: dhikrId,
                        openSavedInitially: openSaved,
                        windowWidth: windowWidth,
                        isTabletShell: isTabletShell,
                        openReader: !focusesDhikrInList,
                        showsHubBeneath: nonce != 0,
                        popToHubToken: popToHubToken
                    )
                    .id("\(categoryId ?? "hub")|\(dhikrId ?? "")|\(openSaved)|\(nonce)")
                }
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
                    openSurah(surahId)
                }
            )

        case .browseAllSurahs:
            BrowseAllSurahsView(
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                onOpenSurahInMushaf: { surahId in
                    openSurah(surahId)
                }
            )
        }
    }

    func resolvedCatalogReciter(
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
    func adhkarContent(
        categoryId: String?,
        windowWidth: CGFloat? = nil,
        isTabletShell: Bool = false
    ) -> some View {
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
                openSavedInitially: openSaved,
                windowWidth: windowWidth,
                isTabletShell: isTabletShell,
                showsHubBeneath: true
            )
            .id("\(categoryId ?? "hub")|\(dhikrId ?? "")|\(openSaved)")
        }
    }

    @ViewBuilder
    func recitersContent(rawRewayatName: String?) -> some View {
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
                    openSurah(surahId)
                }
            )
        }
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
