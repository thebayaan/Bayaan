import BayaanCoreModels
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

extension ReciterDetailView {
    var searchButtonLabel: String {
        if isSearchActive {
            return BayaanLocalizedText.t(
                engine,
                "common:actions.cancel",
                language: language,
                en: "Cancel",
                ar: "إلغاء"
            )
        }
        return BayaanLocalizedText.t(
            engine,
            "player:reciterProfile.searchPlaceholder",
            language: language,
            en: "Search surahs",
            ar: "ابحث في السور"
        )
    }

    func toggleSearch() {
        withAnimation(.easeInOut(duration: 0.18)) {
            isSearchActive.toggle()
            if isSearchActive {
                let tab = ReciterTabs.searchTab(
                    selected: selectedTabIndex,
                    lastRewayat: lastRewayatTabIndex,
                    rewayatCount: sortedRewayat.count
                )
                returnsToUploads = tab != selectedTabIndex
                selectedTabIndex = tab
                rebuildSearchList()
                isSearchFieldFocused = true
            } else {
                searchText = ""
                isSearchFieldFocused = false
                if returnsToUploads { selectedTabIndex = 0 }
                returnsToUploads = false
            }
        }
    }

    var reciterNotFoundView: some View {
        VStack(spacing: BayaanScale.ms(12)) {
            Spacer()
            BayaanExtendedIconView(.profileOutline, size: BayaanScale.ms(48), color: theme.textSecondary)
            Text(
                BayaanLocalizedText.t(
                    engine,
                    "player:reciterProfile.notFound",
                    language: language,
                    en: "Reciter not found",
                    ar: "تعذّر العثور على القارئ"
                )
            )
                .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                .foregroundStyle(theme.text)
            Text(
                BayaanLocalizedText.t(
                    engine,
                    "player:reciterProfile.notFoundHint",
                    language: language,
                    en: "This reciter is not available in the app right now.",
                    ar: "هذا القارئ غير متاح في التطبيق حاليًا."
                )
            )
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                dismiss()
            } label: {
                Text(
                    BayaanLocalizedText.t(
                        engine,
                        "common:actions.back",
                        language: language,
                        en: "Back",
                        ar: "رجوع"
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.background)
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.vertical, BayaanScale.ms(10))
                    .background(theme.text, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, BayaanScale.ms(8))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, BayaanScale.ms(32))
        .background(theme.background.ignoresSafeArea())
        .accessibilityIdentifier("reciter_not_found_view")
    }

    private var inlineSearchBar: some View {
        HStack(spacing: BayaanScale.ms(8)) {
            M5FeatherIconView(.search, size: BayaanScale.ms(16), color: theme.textSecondary)
            TextField(
                BayaanLocalizedText.t(
                    engine,
                    "player:reciterProfile.searchPlaceholder",
                    language: language,
                    en: "Search surahs",
                    ar: "ابحث في السور"
                ),
                text: $searchText
            )
            .focused($isSearchFieldFocused)
            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
            .foregroundStyle(theme.text)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            .accessibilityIdentifier("reciter_inline_search_field")

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    M5FeatherIconView(.x, size: BayaanScale.ms(14), color: theme.textSecondary)
                        .frame(width: BayaanScale.ms(24), height: BayaanScale.ms(24))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    BayaanLocalizedText.t(
                        engine,
                        "common:actions.clear",
                        language: language,
                        en: "Clear",
                        ar: "مسح"
                    )
                )
            }
        }
        .padding(.horizontal, BayaanScale.ms(12))
        .frame(height: BayaanScale.ms(40))
        .background(
            theme.text.opacity(0.06),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
        )
        .padding(.horizontal, BayaanScale.ms(20))
        .padding(.top, BayaanScale.ms(8))
        .padding(.bottom, BayaanScale.ms(4))
        .background(theme.background)
        // The field takes focus only once it is on screen. With text in it, the page is being returned to.
        .onAppear {
            if searchText.isEmpty { isSearchFieldFocused = true }
        }
    }

    // MARK: - Page Layout

    func pageLayout(_ page: GeometryProxy) -> some View {
        let width = max(320, page.size.width)
        let isTablet = BayaanScale.isTablet || sizeClass == .regular || width >= Self.tableColumnsMinWidth
        let usesHeroColumn = width >= Self.pinnedHeroMinWidth

        return Group {
            if usesHeroColumn {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView(.vertical, showsIndicators: false) {
                        tabletHeroView(viewportWidth: width, layout: .column)
                    }
                    .frame(width: 448)
                    .background(theme.background)

                    Divider()
                        .overlay(theme.border.opacity(0.12))

                    contentScrollView(
                        page: page,
                        viewportWidth: max(320, width - 448),
                        isTablet: true,
                        includeHero: false
                    )
                    .frame(maxWidth: .infinity)
                    .background(theme.background)
                }
            } else {
                contentScrollView(
                    page: page,
                    viewportWidth: width,
                    isTablet: isTablet,
                    includeHero: true
                )
                .background(theme.background.ignoresSafeArea())
            }
        }
        .background(theme.background.ignoresSafeArea())
        .coordinateSpace(name: Self.pageSpace)
    }

    /// The search field over the tabs and the surahs or uploads found.
    func searchLayout(_ page: GeometryProxy) -> some View {
        let width = max(320, page.size.width)
        let isTablet = BayaanScale.isTablet || sizeClass == .regular || width >= Self.tableColumnsMinWidth

        return ScrollViewReader { scroll in
            ScrollView(.vertical, showsIndicators: false) {
                listColumn(page: page, isTablet: isTablet, inSearch: true)
            }
            .scrollDismissesKeyboard(.immediately)
            .safeAreaInset(edge: .top, spacing: 0) {
                inlineSearchBar
            }
            .onChange(of: selectedTabIndex) { _, _ in
                scroll.scrollTo(Self.contentTopId, anchor: .top)
            }
        }
        .background(theme.background.ignoresSafeArea())
    }

    private func contentScrollView(
        page: GeometryProxy,
        viewportWidth: CGFloat,
        isTablet: Bool,
        includeHero: Bool
    ) -> some View {
        ScrollViewReader { scroll in
            ScrollView(.vertical, showsIndicators: false) {
                contentColumn(
                    page: page,
                    viewportWidth: viewportWidth,
                    isTablet: isTablet,
                    includeHero: includeHero
                )
            }
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: pageTabIndex) { _, _ in
                if isHeaderPinned { scroll.scrollTo(Self.contentTopId, anchor: .top) }
            }
        }
    }

    // MARK: - Main Content Column

    private func contentColumn(
        page: GeometryProxy,
        viewportWidth: CGFloat,
        isTablet: Bool,
        includeHero: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if includeHero {
                heroSection(viewportWidth: viewportWidth, isTablet: isTablet)
            }
            listColumn(page: page, isTablet: isTablet, inSearch: false)
        }
    }

    private func listColumn(page: GeometryProxy, isTablet: Bool, inSearch: Bool) -> some View {
        let tableColumns = page.size.width >= Self.tableColumnsMinWidth

        return LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
            Section {
                tabContent(page: page, isTablet: isTablet, tableColumns: tableColumns, inSearch: inSearch)
            } header: {
                if inSearch {
                    headerRows(tableColumns: tableColumns, inSearch: true)
                } else {
                    pinnedHeader(tableColumns: tableColumns)
                }
            }
        }
        .id(Self.contentTopId)
    }

    @ViewBuilder
    private func heroSection(viewportWidth: CGFloat, isTablet: Bool) -> some View {
        if isTablet {
            tabletHeroView(viewportWidth: viewportWidth, layout: .row)
        } else {
            phoneReciterHeader
            phoneActionButtons
                .padding(.horizontal, BayaanScale.ms(20))
                .padding(.top, BayaanScale.ms(16))
                .padding(.bottom, BayaanScale.ms(10))
        }
    }

    /// Tabs, controls and the table's column labels, which stay at the top while the list scrolls under them.
    private func pinnedHeader(tableColumns: Bool) -> some View {
        let space = Self.pageSpace

        return headerRows(tableColumns: tableColumns, inSearch: false)
        .onGeometryChange(for: Bool.self) { geometry in
            geometry.frame(in: .named(space)).minY <= 1
        } action: { isPinned in
            isHeaderPinned = isPinned
        }
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.height
        } action: { height in
            pinnedHeaderHeight = height
        }
    }

    private func headerRows(tableColumns: Bool, inSearch: Bool) -> some View {
        let list = inSearch ? searchList : pageList
        let tab = inSearch ? selectedTabIndex : pageTabIndex

        return VStack(alignment: .leading, spacing: 0) {
            // RewayatTabBar (`forceLTR`: Tab 0 = My Uploads, Tabs 1..N = Rust-sorted rewayat)
            rewayatTabBar(selected: tab, inSearch: inSearch)

            // Controls Bar (Asc / Desc / Rev + Loved Heart Filter + Grid/List toggle)
            if !inSearch {
                controlsBar
            }

            if tableColumns, viewMode == .list, tab != 0, !list.ids.isEmpty {
                SurahTableHeaderView(horizontalInset: 18)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.background)
    }

    private func tabContent(
        page: GeometryProxy,
        isTablet: Bool,
        tableColumns: Bool,
        inSearch: Bool
    ) -> some View {
        // Tall enough that a short tab leaves the header pinned, as in RN. Search has no hero to keep away.
        let minHeight = inSearch ? page.size.height / 2 : max(0, page.size.height - pinnedHeaderHeight)
        let showsUploads = (inSearch ? selectedTabIndex : pageTabIndex) == 0

        return Group {
            if showsUploads {
                uploadsTabContent(isTablet: isTablet, inSearch: inSearch)
            } else {
                surahContent(isTablet: isTablet, tableColumns: tableColumns, inSearch: inSearch)
            }
        }
        // The phone's tab bar and mini player need the room, which an iPad's surahs do not.
        .padding(.bottom, BayaanScale.isTablet && !inSearch && !showsUploads ? 0 : 112)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .top)
        .modifier(
            ReciterTabSwipeModifier(
                page: page,
                selectedIndex: selectedTabIndex,
                rewayatCount: sortedRewayat.count,
                tapGuard: swipeTapGuard,
                onSelect: { selectTab($0) }
            )
        )
    }

    var pageTabIndex: Int {
        ReciterTabs.tabUnderSearch(selected: selectedTabIndex, returnsToUploads: returnsToUploads)
    }

    func selectTab(_ index: Int) {
        returnsToUploads = false
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            selectedTabIndex = index
        }
        persistSelectedRewayatTab(index: index)
    }

    /// Plays from a row or card, unless the touch was a swipe between tabs, and puts the keyboard away.
    func playFromTap(_ play: () -> Void) {
        guard swipeTapGuard.allowsTap() else { return }
        isSearchFieldFocused = false
        play()
    }
}
