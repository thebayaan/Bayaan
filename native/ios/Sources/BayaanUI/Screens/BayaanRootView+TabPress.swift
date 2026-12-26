import CoreGraphics

/// What pressing a tab item does. The sidebar and its keys follow
/// `components/tablet/sidebarNav.ts` `sidebarPress`; the phone tab bar only shows a tab, or its first
/// screen when it is already on show.
enum RootTabPress: Equatable {
    enum Source {
        case phoneTabBar
        case sidebar
    }

    /// Shows the tab as it was left.
    case show(BayaanTab)
    /// Shows the first screen of the tab.
    case showFirstScreen(BayaanTab)
    /// Shows the Adhkar hub above Home. Adhkar is a screen of the Home tab, not a tab.
    case showAdhkarHub

    static func resolve(
        _ tab: BayaanTab,
        from source: Source,
        selectedTab: BayaanTab,
        homeShowsAdhkar: Bool
    ) -> RootTabPress {
        if tab == .adhkar {
            return homeShowsAdhkar && selectedTab != .home ? .show(.home) : .showAdhkarHub
        }
        if tab == selectedTab {
            return .showFirstScreen(tab)
        }
        // The sidebar has an item for Adhkar, so its Home item must leave Adhkar.
        if tab == .home, source == .sidebar, homeShowsAdhkar {
            return .showFirstScreen(.home)
        }
        return .show(tab)
    }

    /// False when the section is only hidden behind another tab, so what is open in it stays.
    static func sectionNeedsReset(
        _ section: CollectionCategoryKind,
        current: CollectionCategoryKind?,
        selectedTab: BayaanTab
    ) -> Bool {
        selectedTab == .collection || section != current
    }
}

/// Where "Go to Reciter" shows the profile in the tab on show (`useReciterNavigation.ts`).
enum RootReciterPlacement: Equatable {
    case alreadyShown
    /// The first page Home pushes.
    case homeRoute
    case aboveHomeRoute
    /// Pushed from the first screen of another tab.
    case tabStack
    /// Above a page the root view does not own: a push from here would replace that page.
    case sheet

    /// `isPageOnShow` is about the page a push would start from: the page `homeRoute` pushed on the
    /// Home tab, the first screen on the others.
    static func resolve(
        _ reciterId: String,
        shownReciterId: String?,
        isHomeTab: Bool,
        homeHasRoute: Bool,
        isPageOnShow: Bool
    ) -> RootReciterPlacement {
        if reciterId == shownReciterId { return .alreadyShown }
        if isHomeTab && !homeHasRoute { return .homeRoute }
        guard isPageOnShow else { return .sheet }
        return isHomeTab ? .aboveHomeRoute : .tabStack
    }
}

enum RootShellSize {
    /// The window size without the space the keyboard takes. `measured` can be one layout behind
    /// after a rotation or resize, so it counts only while its width still matches.
    static func resolve(visible: CGSize, measured: CGSize) -> CGSize {
        guard abs(measured.width - visible.width) < 0.5 else { return visible }
        return CGSize(width: visible.width, height: max(visible.height, measured.height))
    }
}
