import BayaanCoreModels
import Observation
import SwiftUI
#if os(iOS)
import UIKit
#endif

// MARK: - Inner Search Content (Reads `@Environment(\.isSearching)` Inside `.searchable` Scope)

struct SearchViewInnerContent: View {
    static let debounceNanoseconds: UInt64 = 300_000_000

    @Environment(\.bayaanPalette) var palette
    @Environment(\.bayaanTheme) var theme
    @Environment(\.bayaanLanguage) var language
    @Environment(\.horizontalSizeClass) var sizeClass
    @Environment(\.isSearching) var envIsSearching
    @Environment(\.bayaanSheetCoordinator) var sheetCoordinator

    @Binding var queryText: String
    @Binding var isSearchPresented: Bool
    @Bindable var state: SearchViewState
    let isTabActive: Bool
    let isSearchBarMounted: Bool
    let isBottomGlassSearch: Bool
    /// The window's width, sidebar included.
    let windowWidth: CGFloat?
    let onOpenWhichAyah: () -> Void

    let engine: any BayaanEngineProtocol
    let player: BayaanAudioPlayer?
    let hasRecitationController: Bool
    let script: MushafScript
    let rewayah: RewayahId
    @Bindable var collectionStore: UserCollectionStore
    @Bindable var downloadExecutor: BayaanDownloadExecutor
    let onOpenPage: (UInt16) -> Void
    let onOpenVerse: (VerseKey) -> Void
    let onOpenQuranHit: (VerseKey, [UInt32]) -> Void
    let onOpenSurah: (UInt16) -> Void

    private var trimmedQuery: String {
        queryText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var activeScrollContext: SearchScrollContext {
        if !trimmedQuery.isEmpty { return .results }
        if state.isInSearchMode { return .idle }
        return .explore
    }

    var surahById: [UInt16: SurahMeta] {
        state.surahsById.isEmpty
            ? Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0) })
            : state.surahsById
    }

    private func resolvedWindowSafeTop() -> CGFloat {
        #if os(iOS)
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        return (scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first)?.safeAreaInsets.top ?? 0
        #else
        return 0
        #endif
    }

    var body: some View {
        GeometryReader { proxy in
            let viewportWidth = max(320, proxy.size.width)
            let isTablet = BayaanScale.isTablet || sizeClass == .regular || viewportWidth >= 720
            let topPadding: CGFloat = isBottomGlassSearch ? resolvedWindowSafeTop() : 0
            let bottomPadding: CGFloat = (isBottomGlassSearch || isTablet) ? BayaanScale.ms(28) : 108

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    if !trimmedQuery.isEmpty {
                        activeSearchResultsBody(viewportWidth: viewportWidth, isTablet: isTablet)
                            .padding(.top, BayaanScale.ms(8))
                    } else if state.isInSearchMode {
                        searchIdleBody(viewportWidth: viewportWidth)
                            .modifier(SearchReadingColumnModifier(isTablet: isTablet))
                            .transition(.opacity)
                    } else {
                        ExploreBentoView(
                            engine: engine,
                            player: player,
                            collectionStore: collectionStore,
                            downloadExecutor: downloadExecutor,
                            onOpenSurahInMushaf: onOpenSurah
                        )
                        .transition(.opacity)
                    }
                }
                .padding(.top, topPadding)
                .padding(.bottom, bottomPadding)
                .id(SearchScrollPreservationModifier.contentId)
            }
            // With a query, a drag drops the keyboard at once; it would cover half the results.
            .scrollDismissesKeyboard(trimmedQuery.isEmpty ? .interactively : .immediately)
            .modifier(
                SearchScrollPreservationModifier(
                    isEnabled: isBottomGlassSearch,
                    canRecord: isTabActive && isSearchBarMounted,
                    context: activeScrollContext,
                    query: trimmedQuery,
                    state: state
                )
            )
            .background(theme.background)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search_screen")
        .task {
            await hydrateRecentsAndCatalog()
        }
        .onAppear {
            if SearchFlow.needsSearch(
                query: trimmedQuery,
                searchedQuery: state.searchedQuery,
                isSearching: state.isSearchingInFlight
            ) {
                scheduleUniversalSearch(for: queryText)
            }
        }
        .onChange(of: envIsSearching) { _, nowSearching in
            if !nowSearching && trimmedQuery.isEmpty && isSearchPresented {
                isSearchPresented = false
            }
            withAnimation(.easeInOut(duration: nowSearching ? 0.20 : 0.18)) {
                state.isInSearchMode = nowSearching || !trimmedQuery.isEmpty
            }
        }
        .onChange(of: queryText) { _, newValue in
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty && !state.isInSearchMode {
                state.isInSearchMode = true
            }
            scheduleUniversalSearch(for: newValue)
        }
        .onChange(of: state.selectedRootLemmaId) { _, newLemmaId in
            reloadLemmaFilteredHits(lemmaId: newLemmaId)
        }
    }

    // MARK: - Idle Search Mode (`ReciteToSearchRow` + Typed Rust Recents or Feather `@ms(36)` Empty State)

    @ViewBuilder
    private func searchIdleBody(viewportWidth: CGFloat) -> some View {
        reciteToSearchRow

        if !state.recentItems.isEmpty {
            recentSearchesSection
        } else if state.hasLoadedRecents {
            VStack(spacing: BayaanScale.ms(5)) {
                M5FeatherIconView(
                    .search,
                    size: BayaanScale.ms(36),
                    color: theme.textSecondary.opacity(0.45),
                    lineWidth: 2.0
                )
                Text(
                    BayaanLocalizedText.t(
                        engine,
                        "home:search.noRecent",
                        language: language,
                        en: "No recent searches",
                        ar: "لا توجد عمليات بحث حديثة"
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                    .foregroundStyle(theme.textSecondary.opacity(0.80))
                    .padding(.top, BayaanScale.ms(14))
                Text(
                    BayaanLocalizedText.t(
                        engine,
                        "home:search.noRecentHint",
                        language: language,
                        en: "Your search history will appear here",
                        ar: "سيظهر سجل البحث هنا"
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .medium, language: language))
                    .foregroundStyle(theme.textSecondary.opacity(0.64))
            }
            .frame(maxWidth: .infinity)
            .padding(.top, max(120, viewportWidth * 0.35))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("search_empty_state")
        }
    }

    /// Polished native `ReciteToSearchRow` entry card opening `WhichAyahSheetView`.
    @ViewBuilder
    private var reciteToSearchRow: some View {
        #if os(iOS)
        if hasRecitationController {
            let title = BayaanLocalizedText.t(
                engine,
                "home:search.reciteToSearch",
                language: language,
                en: "Recite to search",
                ar: "ابحث بالتلاوة"
            )
            let subtitle = BayaanLocalizedText.t(
                engine,
                "home:search.reciteToSearchHint",
                language: language,
                en: "Recite a few words and Bayaan finds the ayah.",
                ar: "اتلُ بضع كلمات ويجد بيان الآية."
            )
            Button {
                BayaanHaptics.impact(.light)
                onOpenWhichAyah()
            } label: {
                HStack(spacing: BayaanScale.ms(12)) {
                    ZStack {
                        Circle()
                            .fill(theme.text.opacity(theme.isDarkMode ? 0.10 : 0.07))
                            .frame(width: BayaanScale.ms(40), height: BayaanScale.ms(40))
                        BayaanSheetVectorIcon(
                            .featherMic,
                            size: BayaanScale.ms(18),
                            color: theme.text
                        )
                    }

                    VStack(alignment: .leading, spacing: BayaanScale.ms(2.5)) {
                        Text(title)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                        Text(subtitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    M5FeatherIconView(
                        .chevronRight,
                        size: BayaanScale.ms(16),
                        color: theme.textSecondary.opacity(0.45),
                        lineWidth: 2.0
                    )
                }
                .padding(.vertical, BayaanScale.ms(12))
                .padding(.horizontal, BayaanScale.ms(14))
                .background(
                    theme.text.opacity(theme.isDarkMode ? 0.055 : 0.038),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                        .strokeBorder(theme.text.opacity(theme.isDarkMode ? 0.09 : 0.065), lineWidth: 1)
                )
                .bayaanPointerHover(cornerRadius: BayaanScale.ms(14))
                .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
            }
            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.985))
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.top, BayaanScale.ms(12))
            .padding(.bottom, BayaanScale.ms(8))
            .accessibilityLabel(title)
            .accessibilityIdentifier("search_recite_to_search_row")
        }
        #endif
    }

    // MARK: - Rust-Persisted Typed Recent Searches (`RecentSearchItemModel`)

    private var recentSearchesSection: some View {
        let lookup = surahById
        let headerTrack = BayaanTypographyRegistry.safeTracking(1.0, for: language)
        let recentHeaderRaw = BayaanLocalizedText.t(
            engine,
            "home:search.recentSearches",
            language: language,
            en: "Recent searches",
            ar: "عمليات البحث الأخيرة"
        )
        let recentHeaderText = language.isRTL ? recentHeaderRaw : recentHeaderRaw.uppercased()
        let clearLabel = BayaanLocalizedText.t(
            engine,
            "common:actions.clear",
            language: language,
            en: "Clear",
            ar: "مسح"
        )
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(recentHeaderText)
                    .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: language))
                    .tracking(headerTrack)
                    .foregroundStyle(theme.textSecondary.opacity(0.50))

                Spacer()

                Button {
                    clearAllRecents()
                } label: {
                    Text(clearLabel)
                        .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary.opacity(0.50))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .bayaanPointerHover(cornerRadius: 6)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search_clear_recents_button")
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.bottom, BayaanScale.ms(12))

            ForEach(state.recentItems) { item in
                recentItemRow(item, surahLookup: lookup)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search_recent_section")
    }

    @ViewBuilder
    private func recentItemRow(_ item: RecentSearchItemModel, surahLookup: [UInt16: SurahMeta]) -> some View {
        switch item.kind {
        case .surah:
            if let sid = UInt16(item.targetId), let surah = surahLookup[sid] {
                SurahItemRowView(
                    surah: surah,
                    engine: engine,
                    showOptionsButton: false,
                    accessibilityIdPrefix: "search_recent_surah",
                    pressAction: .read,
                    onPress: {
                        openSurahFromSearch(surah)
                    }
                )
            }

        case .reciter:
            if let reciter = resolveReciter(id: item.targetId) {
                reciterResultRow(reciter, prefix: "search_recent_reciter", onRemove: nil)
            }

        case .verse:
            RecentVerseRowView(
                item: item,
                engine: engine,
                rewayah: rewayah,
                onPress: {
                    if let key = try? VerseKey.parse(item.targetId) {
                        recordRecentVerse(verseKey: key, positions: item.positions)
                        onOpenQuranHit(key, item.positions)
                    }
                },
                onRemove: nil
            )
        }
    }
}
