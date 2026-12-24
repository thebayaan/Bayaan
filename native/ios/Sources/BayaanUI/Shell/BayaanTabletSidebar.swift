import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - iPad Responsive & Sidebar Geometry (`utils/responsive.ts` & `components/tablet/sidebarNav.ts` 1:1)

public enum BayaanTabletSidebarMode: String, Hashable, Sendable {
    case rail
    case sidebar
}

/// Pure iPad sidebar layout rules matching `develop-ref/components/tablet/sidebarNav.ts:19-40`
/// and `develop-ref/utils/responsive.ts:19-45`.
public enum BayaanTabletSidebarMetrics {
    public static let tabletBreakpointPt: CGFloat = 600
    public static let phoneScaleCapPt: CGFloat = 430
    public static let railWidthPt: CGFloat = 88
    public static let sidebarMinWindowPt: CGFloat = 900
    public static let sidebarDefaultWidthPt: CGFloat = 240
    public static let largeWindowBreakpointPt: CGFloat = 1280
    public static let sidebarLargeWidthPt: CGFloat = 280
    public static let collapseToggleSizePt: CGFloat = 44
    public static let itemCornerRadiusPt: CGFloat = 12
    public static let itemRowMinHeightPt: CGFloat = 44
    public static let itemRailMinHeightPt: CGFloat = 60
    public static let collapsedPreferenceKey = "tablet-sidebar.collapsed"
    /// RN stops the sidebar's own labels at 1.3x (`MAX_FONT_SCALE`); body text is 1.24x at this size and 1.35x at the next.
    public static let maxDynamicTypeSize: DynamicTypeSize = .xxLarge

    /// Exact `getIsTablet()` rule (`utils/responsive.ts:40-45`):
    /// iPad always uses the tablet shell (even in Split View / Slide Over), and any window
    /// with `min(width, height) >= 600` (e.g. unfolded foldable / macOS wide window) uses tablet.
    public static func isTablet(isPad: Bool, windowSize: CGSize) -> Bool {
        isPad || min(windowSize.width, windowSize.height) >= tabletBreakpointPt
    }

    @MainActor
    public static func isTabletShell(windowSize: CGSize) -> Bool {
        #if os(iOS)
        return isTablet(isPad: UIDevice.current.userInterfaceIdiom == .pad, windowSize: windowSize)
        #else
        return isTablet(isPad: false, windowSize: windowSize)
        #endif
    }

    #if os(iOS)
    /// The same rule for code that has no view size at hand. It reads the window because the screen
    /// of an unfolded iPhone Duo still reports its folded size.
    @MainActor
    public static var isTabletWindow: Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let window = scene?.keyWindow ?? scene?.windows.first
        return isTabletShell(windowSize: window?.bounds.size ?? .zero)
    }
    #endif

    /// Adhkar opened from Home stays in Home, so it is selected only while Home is on show
    /// (`selectedSidebarItem`, `sidebarNav.ts`).
    public static func isAdhkarSelected(selectedTab: BayaanTab, isShowingAdhkarRoute: Bool) -> Bool {
        selectedTab == .adhkar || (selectedTab == .home && isShowingAdhkarRoute)
    }

    public static func listOverflows(viewport: CGFloat, content: CGFloat) -> Bool {
        viewport > 0 && content > viewport + 1
    }

    public static func canShowSidebar(windowWidth: CGFloat) -> Bool {
        windowWidth >= sidebarMinWindowPt
    }

    public static func mode(windowWidth: CGFloat, collapsed: Bool) -> BayaanTabletSidebarMode {
        canShowSidebar(windowWidth: windowWidth) && !collapsed ? .sidebar : .rail
    }

    public static func width(windowWidth: CGFloat, mode: BayaanTabletSidebarMode) -> CGFloat {
        switch mode {
        case .rail:
            return railWidthPt
        case .sidebar:
            return windowWidth >= largeWindowBreakpointPt ? sidebarLargeWidthPt : sidebarDefaultWidthPt
        }
    }

    /// Reads persisted sidebar collapse state from Rust `UserDb` (ADR-002: zero UserDefaults).
    public static func loadCollapsed(engine: any BayaanEngineProtocol) -> Bool {
        guard let raw = (try? engine.getPreference(key: collapsedPreferenceKey))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        else {
            return false
        }
        return raw == "1" || raw == "true"
    }

    /// Persists sidebar collapse state into Rust `UserDb`.
    public static func saveCollapsed(_ collapsed: Bool, engine: any BayaanEngineProtocol) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(
            key: collapsedPreferenceKey,
            value: collapsed ? "1" : "0",
            updatedAtMs: nowMs
        )
    }
}

// MARK: - Tab Press Rules (`components/tablet/sidebarNav.ts` `sidebarPress`)

/// What pressing a tab does. Tabs stay as they were left; only pressing the tab on show returns it
/// to its first screen. RN keeps Adhkar inside the Home stack, so Home and Adhkar also reset each other.
public struct BayaanTabPressPlan: Equatable, Sendable {
    /// Differs from the pressed tab when Adhkar was opened inside Home and is still there.
    public let destination: BayaanTab
    public let clearsHomeRoute: Bool
    public let resetsAdhkarHub: Bool
    public let resetsCollectionToHome: Bool
    public let popsToRoot: Bool

    /// - Parameter homeShowsAdhkar: Adhkar is open inside Home, as from a Home card or a link.
    public static func make(
        current: BayaanTab,
        pressed: BayaanTab,
        homeShowsAdhkar: Bool,
        isTabletShell: Bool
    ) -> BayaanTabPressPlan {
        let isOnShow = current == pressed
        guard isTabletShell else {
            return BayaanTabPressPlan(
                destination: pressed,
                clearsHomeRoute: isOnShow && pressed == .home,
                resetsAdhkarHub: false,
                resetsCollectionToHome: false,
                popsToRoot: isOnShow
            )
        }

        let returnsToAdhkarInHome = pressed == .adhkar
            && homeShowsAdhkar
            && current != .home
            && current != .adhkar
        let clearsHomeRoute: Bool
        switch pressed {
        case .home:
            clearsHomeRoute = isOnShow || current == .adhkar || homeShowsAdhkar
        case .adhkar:
            clearsHomeRoute = !returnsToAdhkarInHome
        default:
            clearsHomeRoute = false
        }
        return BayaanTabPressPlan(
            destination: returnsToAdhkarInHome ? .home : pressed,
            clearsHomeRoute: clearsHomeRoute,
            resetsAdhkarHub: pressed == .home || (pressed == .adhkar && current == .home),
            resetsCollectionToHome: isOnShow && pressed == .collection,
            popsToRoot: isOnShow
        )
    }
}

// MARK: - iPad Sidebar Component (`components/tablet/TabletSidebar.tsx` 1:1)

/// Production iPad leading/trailing sidebar matching `develop-ref/components/tablet/TabletSidebar.tsx`
/// and `VISUAL_SPEC_M8_M9_ANDROID.json:2888-2968`:
/// - `88pt` icon rail below `900pt` (or when collapsed), `240pt` labelled sidebar at `900..<1280pt`,
///   `280pt` wide sidebar at `>= 1280pt`.
/// - Automatic RTL placement on the trailing (right) edge via SwiftUI `layoutDirection`.
/// - Exact iPad pointer hover (`0.04`), press (`0.06`), and selected (`0.08`) states.
/// - Footer docks `TabletDockedPlayer` (compact rail vs expanded sidebar) with zero progress bar.
public struct BayaanTabletSidebar<DockedPlayer: View>: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public static var collectionOrder: [CollectionCategoryKind] {
        [
            .loved,
            .downloads,
            .bookmarks,
            .notes,
            .playlists,
            .reciters,
            .uploads,
        ]
    }

    public let engine: any BayaanEngineProtocol
    public let windowWidth: CGFloat
    public let selectedTab: BayaanTab
    public let isShowingAdhkarRoute: Bool
    public let selectedCollectionCategory: CollectionCategoryKind?
    @Binding public var isCollapsed: Bool
    public let showDockedPlayer: Bool
    public let onSelectTab: (BayaanTab) -> Void
    public let onSelectCollectionSection: (CollectionCategoryKind) -> Void
    public let dockedPlayer: (_ compact: Bool) -> DockedPlayer

    @State private var scrollViewportHeight: CGFloat = 0
    @State private var scrollContentHeight: CGFloat = 0
    @State private var isListOverflowing: Bool = false
    @State private var overflowFlashToken: Int = 0

    public init(
        engine: any BayaanEngineProtocol,
        windowWidth: CGFloat,
        selectedTab: BayaanTab,
        isShowingAdhkarRoute: Bool,
        selectedCollectionCategory: CollectionCategoryKind?,
        isCollapsed: Binding<Bool>,
        showDockedPlayer: Bool,
        onSelectTab: @escaping (BayaanTab) -> Void,
        onSelectCollectionSection: @escaping (CollectionCategoryKind) -> Void,
        @ViewBuilder dockedPlayer: @escaping (_ compact: Bool) -> DockedPlayer
    ) {
        self.engine = engine
        self.windowWidth = windowWidth
        self.selectedTab = selectedTab
        self.isShowingAdhkarRoute = isShowingAdhkarRoute
        self.selectedCollectionCategory = selectedCollectionCategory
        self._isCollapsed = isCollapsed
        self.showDockedPlayer = showDockedPlayer
        self.onSelectTab = onSelectTab
        self.onSelectCollectionSection = onSelectCollectionSection
        self.dockedPlayer = dockedPlayer
    }

    private var canShowSidebar: Bool {
        BayaanTabletSidebarMetrics.canShowSidebar(windowWidth: windowWidth)
    }

    private var mode: BayaanTabletSidebarMode {
        BayaanTabletSidebarMetrics.mode(windowWidth: windowWidth, collapsed: isCollapsed)
    }

    private var isLabelled: Bool {
        mode == .sidebar
    }

    private var railWidth: CGFloat {
        BayaanTabletSidebarMetrics.width(windowWidth: windowWidth, mode: mode)
    }

    private var mutedColor: Color {
        theme.text.opacity(0.55)
    }

    private var logoFill: Color {
        theme.isDarkMode
            ? Color.white
            : Color(red: 16.0 / 255.0, green: 24.0 / 255.0, blue: 32.0 / 255.0)
    }

    public var body: some View {
        let collectionHeader = translated("common:tabs.collection", fallback: "Collection", arFallback: "مكتبتي")

        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                // Brand Header (`TabletSidebar.tsx:388-412`)
                headerView
                    .dynamicTypeSize(...BayaanTabletSidebarMetrics.maxDynamicTypeSize)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("bayaan_sidebar_header")

                // Scrollable Top Nav + Collection Sections (`TabletSidebar.tsx:414-439`)
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 4) {
                        sidebarTabRow(
                            tab: .home,
                            isSelected: selectedTab == .home && !isShowingAdhkarRoute
                        )
                        sidebarTabRow(
                            tab: .surahs,
                            isSelected: selectedTab == .surahs
                        )
                        sidebarTabRow(
                            tab: .search,
                            isSelected: selectedTab == .search
                        )
                        sidebarTabRow(
                            tab: .adhkar,
                            isSelected: BayaanTabletSidebarMetrics.isAdhkarSelected(
                                selectedTab: selectedTab,
                                isShowingAdhkarRoute: isShowingAdhkarRoute
                            )
                        )

                        if isLabelled {
                            Text(collectionHeader.uppercased())
                                .font(BayaanFont.ui(size: 13, weight: .bold, language: language))
                                .tracking(language.isRTL ? 0 : 0.6)
                                .foregroundStyle(mutedColor)
                                .lineLimit(1)
                                .padding(.top, 16)
                                .padding(.bottom, 4)
                                .padding(.horizontal, 12)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("bayaan_sidebar_collection_header")

                            ForEach(Self.collectionOrder, id: \.self) { section in
                                let isSectionSelected = selectedTab == .collection
                                    && selectedCollectionCategory == section
                                sidebarCollectionRow(section: section, isSelected: isSectionSelected)
                            }
                        } else {
                            sidebarTabRow(
                                tab: .collection,
                                isSelected: selectedTab == .collection
                            )
                        }
                    }
                    .background(
                        GeometryReader { contentGeo in
                            Color.clear.preference(
                                key: SidebarContentHeightKey.self,
                                value: contentGeo.size.height
                            )
                        }
                    )
                }
                .background(
                    GeometryReader { viewportGeo in
                        Color.clear.preference(
                            key: SidebarViewportHeightKey.self,
                            value: viewportGeo.size.height
                        )
                    }
                )
                // A list cut off between two rows looks complete, so show that it scrolls.
                .scrollIndicatorsFlash(trigger: overflowFlashToken)
                .onPreferenceChange(SidebarContentHeightKey.self) { height in
                    scrollContentHeight = height
                    flashIndicatorIfListOverflows()
                }
                .onPreferenceChange(SidebarViewportHeightKey.self) { height in
                    scrollViewportHeight = height
                    flashIndicatorIfListOverflows()
                }
                .frame(maxHeight: .infinity)
                .dynamicTypeSize(...BayaanTabletSidebarMetrics.maxDynamicTypeSize)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("bayaan_sidebar_nav_scroll")

                // Bottom-Pinned Settings (`TabletSidebar.tsx:441`)
                sidebarTabRow(
                    tab: .settings,
                    isSelected: selectedTab == .settings
                )
                .dynamicTypeSize(...BayaanTabletSidebarMetrics.maxDynamicTypeSize)
                .padding(.top, 8)

                // Footer Docked Player (`TabletSidebar.tsx:443-447`, `TabletDockedPlayer.tsx:183` alignSelf: 'center')
                if showDockedPlayer {
                    dockedPlayer(!isLabelled)
                        .frame(maxWidth: .infinity, alignment: isLabelled ? .leading : .center)
                        .padding(.top, 16.5)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("bayaan_sidebar_docked_player_footer")
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 8)
            .padding(.horizontal, 8)
            // Inset interior width by `0.5pt` (`1px@2x`) matching Yoga `borderEndWidth: StyleSheet.hairlineWidth` (`M9-2V-04`).
            .frame(width: max(0, railWidth - 0.5))

            Rectangle()
                .fill(theme.text.opacity(0.08))
                .frame(width: 0.5)
                .ignoresSafeArea()
        }
        .frame(width: railWidth)
        .background(sidebarSurface.ignoresSafeArea())
        // For the docked player, whose text RN does not hold to `MAX_FONT_SCALE`.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bayaan.tablet.sidebar")
    }

    // MARK: - Subviews

    @ViewBuilder
    private var headerView: some View {
        if isLabelled {
            HStack(spacing: 8) {
                BayaanStarburstLogoShape()
                    .fill(logoFill)
                    .frame(width: 32 * 0.747, height: 32 * 0.636)
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)

                Text(language == .ar ? "بيان" : "Bayaan")
                    .font(BayaanFont.ui(size: 18, weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .offset(y: 0.5)

                Spacer(minLength: 0)

                if canShowSidebar {
                    collapseToggleButton
                }
            }
            .padding(.leading, 12)
            .padding(.vertical, 4)
            .padding(.bottom, 8)
        } else {
            VStack(spacing: 8) {
                BayaanStarburstLogoShape()
                    .fill(logoFill)
                    .frame(width: 40 * 0.747, height: 40 * 0.636)
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)

                if canShowSidebar {
                    collapseToggleButton
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.bottom, 8)
        }
    }

    private var collapseToggleButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                isCollapsed.toggle()
            }
        } label: {
            BayaanSidebarFeatherIcon(kind: .sidebar, size: 20, color: theme.text)
                .compositingGroup()
                .opacity(0.55)
                .scaleEffect(x: language.isRTL ? -1 : 1, y: 1)
                .offset(x: -0.5)
                .frame(
                    width: BayaanTabletSidebarMetrics.collapseToggleSizePt,
                    height: BayaanTabletSidebarMetrics.collapseToggleSizePt
                )
        }
        .buttonStyle(
            BayaanPointerHoverButtonStyle(
                isSelected: false,
                cornerRadius: BayaanTabletSidebarMetrics.itemCornerRadiusPt,
                pressScale: 0.96
            )
        )
        .accessibilityLabel(
            isLabelled
                ? translated("common:actions.hideSidebar", fallback: "Hide sidebar", arFallback: "إخفاء الشريط الجانبي")
                : translated("common:actions.showSidebar", fallback: "Show sidebar", arFallback: "إظهار الشريط الجانبي")
        )
        .accessibilityIdentifier("bayaan_sidebar_toggle")
    }

    @ViewBuilder
    private var sidebarSurface: some View {
        // Exact `TabletSidebar.tsx:332-334`:
        // Light: `Color(theme.colors.background).darken(0.02)` (`#f4f3ec` -> `#f0efe6`)
        // Dark: `Color(theme.colors.background).lighten(0.05)`
        if !theme.isDarkMode && theme.readingThemeID == .default {
            Color(red: 240.0 / 255.0, green: 239.0 / 255.0, blue: 230.0 / 255.0)
        } else {
            ZStack {
                theme.background
                theme.isDarkMode ? Color.white.opacity(0.025) : Color.black.opacity(0.02)
            }
        }
    }

    private func sidebarTabRow(tab: BayaanTab, isSelected: Bool) -> some View {
        let iconOpacity: Double = isSelected ? 1.0 : 0.55
        let labelColor = isSelected
            ? theme.text.opacity(0.95)
            : theme.text.opacity(isLabelled ? 0.80 : 0.65)
        let baseIconSize: CGFloat = isLabelled ? 22 : 24
        let renderedIconSize: CGFloat = tab == .surahs ? baseIconSize * 1.2 : baseIconSize
        let label = tabTitle(for: tab)

        return Button {
            onSelectTab(tab)
        } label: {
            Group {
                if isLabelled {
                    HStack(spacing: 12) {
                        BayaanIconView(
                            icon(for: tab),
                            size: renderedIconSize,
                            color: theme.text,
                            filled: isSelected
                        )
                        .compositingGroup()
                        .opacity(iconOpacity)
                        .frame(width: 28)

                        Text(label)
                            .font(BayaanFont.ui(
                                size: 17,
                                weight: isSelected ? .semibold : .medium,
                                language: language
                            ))
                            .foregroundStyle(labelColor)
                            .lineLimit(1)

                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 12)
                    .frame(minHeight: BayaanTabletSidebarMetrics.itemRowMinHeightPt)
                } else {
                    VStack(spacing: 4) {
                        BayaanIconView(
                            icon(for: tab),
                            size: renderedIconSize,
                            color: theme.text,
                            filled: isSelected
                        )
                        .compositingGroup()
                        .opacity(iconOpacity)
                        .frame(height: 30)

                        Text(label)
                            .font(BayaanFont.ui(
                                size: 11,
                                weight: isSelected ? .semibold : .medium,
                                language: language
                            ))
                            .foregroundStyle(labelColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .offset(y: 0.5)
                    }
                    .padding(.vertical, 8)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: BayaanTabletSidebarMetrics.itemRailMinHeightPt
                    )
                }
            }
        }
        .buttonStyle(
            BayaanPointerHoverButtonStyle(
                isSelected: isSelected,
                cornerRadius: BayaanTabletSidebarMetrics.itemCornerRadiusPt,
                pressScale: 0.98
            )
        )
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(accessibilityId(for: tab))
    }

    private func sidebarCollectionRow(
        section: CollectionCategoryKind,
        isSelected: Bool
    ) -> some View {
        let iconOpacity: Double = isSelected ? 1.0 : 0.55
        let labelColor = isSelected ? theme.text.opacity(0.95) : theme.text.opacity(0.80)
        let label = section.label(engine: engine)

        return Button {
            onSelectCollectionSection(section)
        } label: {
            HStack(spacing: 12) {
                collectionSectionIcon(for: section, isSelected: isSelected, color: theme.text)
                    .compositingGroup()
                    .opacity(iconOpacity)
                    .frame(width: 28)

                Text(label)
                    .font(BayaanFont.ui(
                        size: 17,
                        weight: isSelected ? .semibold : .medium,
                        language: language
                    ))
                    .foregroundStyle(labelColor)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .frame(minHeight: BayaanTabletSidebarMetrics.itemRowMinHeightPt)
        }
        .buttonStyle(
            BayaanPointerHoverButtonStyle(
                isSelected: isSelected,
                cornerRadius: BayaanTabletSidebarMetrics.itemCornerRadiusPt,
                pressScale: 0.98
            )
        )
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("bayaan_sidebar_section_\(section.rawValue)")
    }

    @ViewBuilder
    private func collectionSectionIcon(
        for section: CollectionCategoryKind,
        isSelected: Bool,
        color: Color
    ) -> some View {
        switch section {
        case .loved:
            BayaanIconView(.heart, size: 22, color: color, filled: isSelected)
        case .downloads:
            BayaanIconView(.download, size: 22, color: color)
        case .bookmarks:
            BayaanSidebarFeatherIcon(kind: .bookmark, size: 22, color: color)
                .offset(x: -0.5)
        case .notes:
            BayaanSidebarFeatherIcon(kind: .fileText, size: 22, color: color)
                .offset(x: -0.5)
        case .playlists:
            BayaanIconView(.playlist, size: 22, color: color)
        case .reciters:
            BayaanExtendedIconView(isSelected ? .profileFilled : .profileOutline, size: 22, color: color)
        case .uploads:
            BayaanIconView(.microphone, size: 22, color: color)
        }
    }

    // MARK: - Helpers

    /// Flashes once, and again only after the list has fitted (`TabletSidebar.tsx` `checkOverflow`).
    private func flashIndicatorIfListOverflows() {
        let overflows = BayaanTabletSidebarMetrics.listOverflows(
            viewport: scrollViewportHeight,
            content: scrollContentHeight
        )
        guard overflows != isListOverflowing else { return }
        isListOverflowing = overflows
        if overflows {
            overflowFlashToken &+= 1
        }
    }

    private func translated(_ key: String, fallback: String, arFallback: String) -> String {
        let value = engine.translateLocalized(key, localizeDigits: true)
        if value.isEmpty || value == key {
            return language == .ar ? arFallback : fallback
        }
        return value
    }

    private func tabTitle(for tab: BayaanTab) -> String {
        switch tab {
        case .home: return translated("common:tabs.home", fallback: "Home", arFallback: "الرئيسية")
        case .mushaf: return translated("common:terms.mushaf", fallback: "Mushaf", arFallback: "المصحف")
        case .surahs: return translated("common:tabs.surahs", fallback: "Surahs", arFallback: "السور")
        case .search: return translated("common:tabs.search", fallback: "Search", arFallback: "بحث")
        case .hifz: return language == .ar ? "الحفظ" : "Hifz"
        case .collection: return translated("common:tabs.collection", fallback: "Collection", arFallback: "مكتبتي")
        case .adhkar: return translated("common:terms.adhkar", fallback: "Adhkar", arFallback: "الأذكار")
        case .settings: return translated("common:tabs.settings", fallback: "Settings", arFallback: "الإعدادات")
        }
    }

    private func icon(for tab: BayaanTab) -> BayaanIcon {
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

    private func accessibilityId(for tab: BayaanTab) -> String {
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
}

private struct SidebarViewportHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

private struct SidebarContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

/// Optical-weight Feather icon renderer (`strokeWidth: 2.0`, composited opaquely before
/// group alpha so T-junctions & dog-ear folds never double-darken) matching `@expo/vector-icons`
/// Feather TTF strokes at `20–22pt` in `develop-ref/components/tablet/TabletSidebar.tsx` (`[M9-2V-R2-03]`).
private struct BayaanSidebarFeatherIcon: View {
    enum Kind {
        case sidebar
        case bookmark
        case fileText
    }

    let kind: Kind
    let size: CGFloat
    let color: Color

    var body: some View {
        Canvas { context, canvasSize in
            let side = min(canvasSize.width, canvasSize.height)
            let s = side / 24.0
            let ox = (canvasSize.width - side) / 2.0
            let oy = (canvasSize.height - side) / 2.0
            let style = StrokeStyle(lineWidth: 2.0 * s, lineCap: .round, lineJoin: .round)

            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: ox + x * s, y: oy + y * s)
            }

            switch kind {
            case .sidebar:
                let rect = CGRect(x: ox + 3 * s, y: oy + 3 * s, width: 18 * s, height: 18 * s)
                let box = Path(roundedRect: rect, cornerRadius: 2 * s)
                context.stroke(box, with: .color(color), style: style)
                var divider = Path()
                divider.move(to: pt(9, 3))
                divider.addLine(to: pt(9, 21))
                context.stroke(divider, with: .color(color), style: style)

            case .bookmark:
                var path = Path()
                path.move(to: pt(19, 21))
                path.addLine(to: pt(12, 16))
                path.addLine(to: pt(5, 21))
                path.addLine(to: pt(5, 5))
                path.addArc(tangent1End: pt(5, 3), tangent2End: pt(7, 3), radius: 2 * s)
                path.addLine(to: pt(17, 3))
                path.addArc(tangent1End: pt(19, 3), tangent2End: pt(19, 5), radius: 2 * s)
                path.closeSubpath()
                context.stroke(path, with: .color(color), style: style)

            case .fileText:
                var doc = Path()
                doc.move(to: pt(14, 2))
                doc.addLine(to: pt(6, 2))
                doc.addArc(tangent1End: pt(4, 2), tangent2End: pt(4, 4), radius: 2 * s)
                doc.addLine(to: pt(4, 20))
                doc.addArc(tangent1End: pt(4, 22), tangent2End: pt(6, 22), radius: 2 * s)
                doc.addLine(to: pt(18, 22))
                doc.addArc(tangent1End: pt(20, 22), tangent2End: pt(20, 20), radius: 2 * s)
                doc.addLine(to: pt(20, 8))
                doc.closeSubpath()
                context.stroke(doc, with: .color(color), style: style)

                var details = Path()
                details.move(to: pt(14, 2))
                details.addLine(to: pt(14, 8))
                details.addLine(to: pt(20, 8))
                details.move(to: pt(16, 13))
                details.addLine(to: pt(8, 13))
                details.move(to: pt(16, 17))
                details.addLine(to: pt(8, 17))
                details.move(to: pt(10, 9))
                details.addLine(to: pt(8, 9))
                context.stroke(details, with: .color(color), style: style)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
