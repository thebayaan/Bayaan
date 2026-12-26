import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

extension BayaanRootView {
    // MARK: - Phone Shell (iOS 26 Liquid Glass vs Floating Capsule Chrome)

    @ViewBuilder
    func phoneShell(width: CGFloat, theme: BayaanTheme) -> some View {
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

    /// Under test: whether iOS keeps the mini player's views when its bar comes after the first picture.
    static var miniPlayerBarDelayMs: Int {
        #if DEBUG
        UserDefaults.standard.integer(forKey: "BayaanMiniPlayerBarDelayMs")
        #else
        0
        #endif
    }

    static var usesLiquidGlassTabs: Bool {
        #if os(iOS) && compiler(>=6.2)
        if #available(iOS 26.0, *) {
            return true
        }
        #endif
        return false
    }

    func consumePendingHomeZoomSourceID() -> String? {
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
                .id(stackID(for: .collection))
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
        .modifier(SearchTabActivationModifier())

        // Keep `.tabViewBottomAccessory` mounted while FullPlayer covers the screen (`zIndex(2000)`)
        // so opening/closing FullPlayer never triggers a synchronous iOS 27 `UITabBarController`
        // accessory teardown/re-insert layout hitch mid-morph.
        let showPhoneMiniPlayer = player.mainPlayerTrack != nil && selectedTab != .mushaf && showsMiniPlayerBar
        if #available(iOS 26.1, *) {
            tabView
                .task {
                    guard !showsMiniPlayerBar else { return }
                    try? await Task.sleep(for: .milliseconds(Self.miniPlayerBarDelayMs))
                    showsMiniPlayerBar = true
                }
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
            hostedTabs { tab in
                NavigationStack {
                    tabContent(for: tab, windowWidth: width)
                }
                .id(stackID(for: tab))
            }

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
            .pinnedBehindKeyboard()
        }
    }

    /// The tabs of the shells that draw their own tab bar or sidebar.
    ///
    /// `TabView` gives each tab a hosting controller of its own, as on iOS 26. A tab is built when it is
    /// first shown and then stays, as in RN's `TabletTabs`.
    private func hostedTabs<Stack: View>(@ViewBuilder _ stack: @escaping (BayaanTab) -> Stack) -> some View {
        // `.mushaf`, `.hifz` and `.adhkar` are values of `selectedTab` without a tab of their own.
        let shown = activeTabs.contains(selectedTab) ? selectedTab : .home
        return TabView(selection: Binding(get: { shown }, set: { selectedTab = $0 })) {
            ForEach(activeTabs, id: \.self) { tab in
                Group {
                    if tab == shown || visitedTabs.contains(tab) {
                        stack(tab)
                    } else {
                        Color.clear
                    }
                }
                #if os(iOS)
                .toolbar(.hidden, for: .tabBar)
                #endif
                .tag(tab)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                            // RN neither limits nor cuts the label with large text; a word too wide shrinks here.
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.95))
                .accessibilityShowsLargeContentViewer {
                    Text(tabTitle(for: tab))
                }
                .accessibilityLabel(tabTitle(for: tab))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier(tabSidebarAccessibilityId(for: tab))
            }
        }
        // Larger names do not fit five to a row; a long press shows them large instead.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 8)
        .frame(height: BayaanLayoutMetrics.tabBarHeight)
        .frostedCapsule(theme: theme)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bayaan_phone_tab_bar")
    }

    // MARK: - iPad / Mac Wide Sidebar Rail + TabletDockedPlayer (`BayaanTabletSidebar.swift` + `TabletDockedPlayer.tsx`)

    func tabletShell(width: CGFloat, theme: BayaanTheme) -> some View {
        _ = theme
        return HStack(spacing: 0) {
            tabletSidebar(width: width)
                .ignoresSafeArea(.keyboard, edges: .bottom)

            hostedTabs { tab in
                tabletStack(for: tab, width: width)
                    .id(tabletStackID(for: tab))
            }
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

    @ViewBuilder
    private func tabletStack(for tab: BayaanTab, width: CGFloat) -> some View {
        if tab == .settings {
            tabContent(for: tab, windowWidth: width, isTabletShell: true)
        } else {
            NavigationStack {
                tabContent(for: tab, windowWidth: width, isTabletShell: true)
            }
            .environment(\.collectionWindowWidth, width)
        }
    }

    private func tabletStackID(for tab: BayaanTab) -> String {
        guard tab == .collection else { return stackID(for: tab) }
        let section = selectedTabletCollectionCategory?.rawValue ?? "home"
        return "\(stackID(for: tab))-\(section)-\(collectionResetToken)"
    }

    /// Collection holds only navigation state, so a new identity returns it to its first screen.
    /// Search and Settings pop through their `popToRootToken`, and Home through `homeRoute`.
    private func stackID(for tab: BayaanTab) -> String {
        switch tab {
        case .collection:
            return "tab-\(tab)-\(popToRootTokens[tab] ?? 0)"
        default:
            return "tab-\(tab)"
        }
    }

    var homeShowsAdhkar: Bool {
        if case .adhkar = homeRoute { return true }
        return false
    }

    private var isShowingAdhkarRoute: Bool {
        selectedTab == .home && homeShowsAdhkar
    }

    /// An iPhone Duo changes shell when it is folded or unfolded.
    func handleShellChange(wasTablet: Bool, isTablet: Bool) {
        if isTablet || wasTablet {
            BayaanOrientationPolicy.shared.resyncOrientationAfterDismiss()
        }
    }

    func tabTitle(for tab: BayaanTab) -> String {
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

#if os(iOS) && compiler(>=6.2)
/// iOS 27 draws the Search tab as a button of its own only with this activation (`app/(tabs)/_layout.tsx`),
/// and `SearchView` then keeps the keyboard down. iOS 26 draws it so anyway, and would raise the keyboard.
@available(iOS 26.0, *)
private struct SearchTabActivationModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 27.0, *) {
            content.tabViewSearchActivation(.searchTabSelection)
        } else {
            content
        }
    }
}
#endif
