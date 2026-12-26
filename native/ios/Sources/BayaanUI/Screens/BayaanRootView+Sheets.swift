import BayaanCoreModels
import SwiftUI

extension BayaanRootView {
    // The contents of the root sheets, apart from the chain so that the type checker can solve it.
    var adhkarSheetContent: some View {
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
        .networkStatusMonitorOverlay(networkMonitor, language: language)
        .environment(analyticsCoordinator)
        .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
        .environment(\.bayaanLanguage, language)
        .environment(\.bayaanCatalogRevision, hydrationRevision)
        .environment(\.bayaanSheetCoordinator, sheetCoordinator)
    }

    var recitersSheetContent: some View {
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
        .networkStatusMonitorOverlay(networkMonitor, language: language)
        .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
        .environment(\.bayaanLanguage, language)
        .environment(\.bayaanCatalogRevision, hydrationRevision)
        .environment(\.bayaanSheetCoordinator, sheetCoordinator)
    }

    @ViewBuilder
    func shareCardSheetContent(for verseKey: VerseKey) -> some View {
        if let custom = slots.shareCardView {
            custom(verseKey)
                .networkStatusMonitorOverlay(networkMonitor, language: language)
                .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
        } else {
            defaultShareCardView(for: verseKey)
                .networkStatusMonitorOverlay(networkMonitor, language: language)
                .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
        }
    }

    func rootSheetHost(coordinator: BayaanSheetCoordinator) -> BayaanRootSheetHostModifier {
        BayaanRootSheetHostModifier(
            coordinator: coordinator,
            engine: engine,
            player: player,
            collectionStore: collectionStore,
            downloadExecutor: downloadExecutor,
            settingsStore: settingsStore,
            onNavigateToReciter: { reciterId in
                goToReciter(reciterId)
            },
            onJumpToVerse: { verseKey in
                coveredReciter = nil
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
            },
            networkMonitor: networkMonitor
        )
    }

    // MARK: - Go to Reciter

    /// `useReciterNavigation.ts`: the profile is pushed in the tab on show, unless it is already there.
    func goToReciter(_ reciterId: String) {
        forgetReaderUnderPlayer()
        if showFullPlayer { closeFullPlayer() }
        let resolved = resolvedCatalogReciter(idOrSlug: reciterId)
        let push = ReciterPush(reciter: resolved.reciter, found: resolved.found)
        let isHome = selectedTab == .home
        var shownId = isHome ? reciterAboveHomeRoute?.id : tabReciters[selectedTab]?.id
        if isHome, shownId == nil, case let .reciterDetail(reciter, _, _, _, _, _, _)? = homeRoute {
            shownId = reciter.id
        }
        let placement = RootReciterPlacement.resolve(
            push.id,
            shownReciterId: shownId,
            isHomeTab: isHome,
            homeHasRoute: homeRoute != nil,
            isPageOnShow: isHome
                ? pageVisibility.homeRoutePages > 0
                : pageVisibility.tabRoots[selectedTab, default: 0] > 0
        )
        switch placement {
        case .alreadyShown:
            coveredReciter = nil
        case .homeRoute:
            homeRoute = .reciterDetail(
                push.reciter,
                initialRewayatId: nil,
                initialSurahId: nil,
                initialTimestampSec: nil,
                isNotFoundSlug: !push.found
            )
        case .aboveHomeRoute:
            reciterAboveHomeRoute = push
        case .tabStack:
            tabReciters[selectedTab] = push
        case .sheet:
            coveredReciter = push
        }
    }

    @ViewBuilder
    func reciterPage(_ push: ReciterPush) -> some View {
        if let custom = slots.reciterDetailView {
            custom(push.id)
        } else {
            ReciterDetailView(
                reciter: push.reciter,
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                onOpenSurahInMushaf: { surahId in
                    coveredReciter = nil
                    openSurah(surahId)
                },
                isNotFoundSlug: !push.found
            )
            .id(push.id)
        }
    }

    func coveredReciterSheet(_ push: ReciterPush) -> some View {
        NavigationStack {
            reciterPage(push)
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
                        ) { coveredReciter = nil }
                    }
                }
        }
        .overlay(alignment: .top) {
            PlayerNoticesOverlayHost(player: player, engine: engine)
                .padding(.horizontal, BayaanLayoutMetrics.playerCardHorizontalMargin)
                .padding(.top, 10)
                .frame(maxWidth: 540)
        }
        .networkStatusMonitorOverlay(networkMonitor, language: language)
        .modifier(rootSheetHost(coordinator: reciterSheetCoordinator))
        .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
        .environment(\.bayaanLanguage, language)
        .environment(\.bayaanCatalogRevision, hydrationRevision)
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
                    },
                    networkMonitor: networkMonitor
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
            .reportsWindowInsets()
            .accessibilityHidden(whatsNewController.isPresented)
            .overlay { whatsNewOverlay }
            .sheet(item: $mushafShareCardVerse) { verseKey in
                mushafShareCardSheetContent(for: verseKey)
            }
            .bayaanTheme(
                readingTheme: activeMushafThemeID,
                accent: primaryAccent,
                language: language,
                appearanceMode: activeMushafTheme.isDark ? .dark : .light
            )
            .environment(\.bayaanLanguage, language)
            .environment(\.bayaanCatalogRevision, hydrationRevision)
            .preferredColorScheme(activeMushafTheme.isDark ? .dark : .light)
    }

    @ViewBuilder
    private func mushafShareCardSheetContent(for verseKey: VerseKey) -> some View {
        let theme = effectiveMushafReadingTheme
        let themeID = effectiveMushafReadingThemeID
        let appearance: BayaanAppearanceSegment = theme.isDark ? .dark : .light
        if let custom = slots.shareCardView {
            custom(verseKey)
                .networkStatusMonitorOverlay(networkMonitor, language: language)
                .bayaanTheme(readingTheme: themeID, accent: primaryAccent, language: language, appearanceMode: appearance)
        } else {
            defaultShareCardView(for: verseKey, shown: effectiveMushafRewayah)
                .networkStatusMonitorOverlay(networkMonitor, language: language)
                .bayaanTheme(readingTheme: themeID, accent: primaryAccent, language: language, appearanceMode: appearance)
        }
    }

    @ViewBuilder
    func withMushafPresentation<Content: View>(_ base: Content) -> some View {
        #if os(iOS)
        base.fullScreenCover(isPresented: $showMushafModal, onDismiss: {
            BayaanOrientationPolicy.shared.resyncOrientationAfterDismiss()
        }) {
            hostedMushafModalContent
                .environment(settingsStore)
                .environment(downloadExecutor)
        }
        #else
        base.sheet(isPresented: $showMushafModal) {
            hostedMushafModalContent
                .environment(settingsStore)
                .environment(downloadExecutor)
        }
        #endif
    }
}
