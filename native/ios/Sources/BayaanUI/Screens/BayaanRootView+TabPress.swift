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

enum RootShellSize {
    /// The window size without the space the keyboard takes. `measured` can be one layout behind
    /// after a rotation or resize, so it counts only while its width still matches.
    static func resolve(visible: CGSize, measured: CGSize) -> CGSize {
        guard abs(measured.width - visible.width) < 0.5 else { return visible }
        return CGSize(width: visible.width, height: max(visible.height, measured.height))
    }
}
