import BayaanCoreModels
import SwiftUI

/// Production Bayaan Quick Jump Sheet:
/// - Arabic & English smart search filtering (`2:255`, `page 42` / `صفحة ٤٢`, `juz 30` / `amma`,
///   `hizb 15`, `rub 10`, `kursi`, Surah Arabic/English names via Rust `parseNavigationCommand`,
///   plus live Rust `searchQuranOutcome` verse hits with 3.5s highlight flash)
/// - Verse numbers are those of the rewayah on screen
/// - Bookmark quick-jump chips, and the results opened last
/// - Full browse tabs for Surah (1–114), Page (1–604), Juz (1–30), Hizb (1–60) & Rub' (1–240), and Ayah jump.
public struct QuickJumpSheetView: View {
    @Environment(\.dismiss) var dismiss
    @Bindable public var store: MushafReaderStore
    /// Read when the sheet appears: the search field then takes the cursor.
    private let focusesSearch: Binding<Bool>
    /// The iPad card closes with an X (`inCard`, `MushafSearchView.tsx`).
    private let closesWithIcon: Bool
    @FocusState private var searchFocused: Bool

    @State var query: String = ""
    @State var quranOutcome: QuranSearchOutcomeModel = .none
    /// The query `quranOutcome` answers.
    @State var searchedQuery: String = ""
    @State var selectedLemmaId: UInt32?
    @State var lemmaHits: [SearchHit]?
    @State var visibleQuranCount: Int = M5SearchLayoutConstants.quranPageSize
    @State var verseUnits = SearchVerseUnits()
    /// The search of `searchedQuery` failed.
    @State var quranSearchFailed: Bool = false
    @State private var selectedTab: QuickJumpTab = .surahs
    /// The order chosen here or in the Surahs tab (`browseSortOption`).
    @State var sortOption: SurahBrowseSortOption = .asc
    @State var pageInput: String = ""
    @State var selectedAyahSurah: UInt16 = 2
    @State var ayahNumberInput: String = ""
    @State var expandedHizb: UInt8? = nil
    @State var searchHistory: [MushafSearchHistoryItem] = []

    public init(
        store: MushafReaderStore,
        focusesSearch: Binding<Bool> = .constant(false),
        closesWithIcon: Bool = false
    ) {
        self.store = store
        self.focusesSearch = focusesSearch
        self.closesWithIcon = closesWithIcon
    }

    public var body: some View {
        let theme = store.themeSpec.chrome
        let searchPlaceholder = t(
            "reader:search.placeholder",
            fallbackEn: "Search surahs, ayahs, pages, or juz…",
            fallbackAr: "ابحث عن سورة أو آية أو صفحة أو جزء…"
        )
        let sheetTitle = isRTL ? "انتقال سريع" : "Quick Jump"
        let closeTitle = t("common:actions.close", fallbackEn: "Close", fallbackAr: "إغلاق")

        NavigationStack {
            VStack(spacing: BayaanScale.ms(12)) {
                // Smart Arabic / English search field
                HStack(spacing: BayaanScale.ms(8)) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(theme.textSecondary.opacity(0.7))
                    TextField(searchPlaceholder, text: $query)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .regular, language: activeLanguage))
                        .foregroundStyle(theme.text)
                        .autocorrectionDisabled()
                        .focused($searchFocused)
                        .accessibilityIdentifier("quick_jump_search_field")
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(theme.textSecondary)
                        }
                        .accessibilityLabel(t("common:actions.clear", fallbackEn: "Clear", fallbackAr: "مسح"))
                        .accessibilityIdentifier("quick_jump_clear_search")
                    }
                }
                .padding(.horizontal, BayaanScale.ms(12))
                .padding(.vertical, BayaanScale.ms(10))
                .background(theme.sheetCardBackground, in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        .stroke(theme.sheetCardBorder, lineWidth: 1)
                )
                .padding(.horizontal, BayaanScale.ms(16))

                if trimmedQuery.isEmpty {
                    placesToReturnTo(theme: theme)
                }

                if !trimmedQuery.isEmpty {
                    searchResultsList(theme: theme)
                        .scrollDismissesKeyboard(.immediately)
                } else {
                    // Horizontally scrollable pill tabs covering Surah, Page, Juz, Hizb / Rub', Ayah
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: BayaanScale.ms(6)) {
                            ForEach(QuickJumpTab.allCases) { tab in
                                let active = selectedTab == tab
                                Button {
                                    selectedTab = tab
                                } label: {
                                    Text(localizedTabTitle(tab))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: activeLanguage))
                                        .foregroundStyle(theme.text)
                                        .padding(.horizontal, BayaanScale.ms(13))
                                        .padding(.vertical, BayaanScale.ms(7))
                                        .background(
                                            active ? theme.text.opacity(0.10) : theme.sheetCardBackground,
                                            in: Capsule()
                                        )
                                        .overlay(
                                            Capsule().stroke(active ? .clear : theme.sheetCardBorder, lineWidth: 1)
                                        )
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier(tab.accessibilityId)
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(16))
                    }

                    // A drag closes the keyboard, which leaves room for a single row
                    // (`keyboardDismissMode="on-drag"`, `MushafSearchView.tsx`).
                    Group {
                        switch selectedTab {
                        case .surahs:
                            surahsBrowseTab(theme: theme)
                        case .page:
                            pageBrowseTab(theme: theme)
                        case .juz:
                            juzBrowseTab(theme: theme)
                        case .hizb:
                            hizbAndRubBrowseTab(theme: theme)
                        case .ayah:
                            ayahBrowseTab(theme: theme)
                        }
                    }
                    .scrollDismissesKeyboard(.immediately)
                }
            }
            .padding(.top, BayaanScale.ms(12))
            .background(theme.background)
            .navigationTitle(sheetTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Group {
                        if closesWithIcon {
                            Button {
                                dismiss()
                            } label: {
                                Image(systemName: "xmark")
                            }
                            .accessibilityLabel(closeTitle)
                        } else {
                            Button(closeTitle) { dismiss() }
                        }
                    }
                    .accessibilityIdentifier("quick_jump_close")
                }
            }
            .onAppear {
                searchHistory = MushafSearchHistoryItem.load(from: store.engine)
                sortOption = SurahBrowsePreferences.sortOption(engine: store.engine) ?? .asc
                if let currentSurah = MushafMetadata.surahOnPageFallback(
                    store.currentPage,
                    surahs: store.surahs,
                    script: store.script
                ) {
                    selectedAyahSurah = currentSurah.id
                }
                focusSearchIfAsked()
            }
            .task(id: trimmedQuery) {
                await runQuranSearch(trimmedQuery)
            }
            .task(id: selectedLemmaId) {
                await loadLemmaHits(selectedLemmaId)
            }
            .task(id: unitsRequest) {
                await loadVerseUnits(unitsRequest)
            }
        }
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        .accessibilityIdentifier("quick_jump_sheet")
    }

    /// After the sheet has risen, as in `MushafSearchView.tsx`.
    private func focusSearchIfAsked() {
        guard focusesSearch.wrappedValue else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            searchFocused = true
        }
    }

    /// Recent reads, bookmarks and the results opened last, in the order of the React Native app.
    @ViewBuilder
    private func placesToReturnTo(theme: MushafReadingThemeSpec) -> some View {
        if !store.recentReads.isEmpty {
            QuickJumpRecentReadChips(
                store: store,
                surahName: { localizedSurahName($0) },
                pageLabel: { localizedPageLabel($0) },
                onOpen: { dismiss() }
            )
        }
        if !store.bookmarks.isEmpty {
            QuickJumpBookmarkChips(
                store: store,
                surahName: { localizedSurahName(forId: $0) },
                onOpen: { dismiss() }
            )
        }
        if !searchHistory.isEmpty {
            recentSearches(theme: theme)
        }
    }
}
