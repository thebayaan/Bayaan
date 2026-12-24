import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - 7. Favorite Reciters Screen (`app/(tabs)/(c.collection)/collection/favorite-reciters.tsx`)

public struct CollectionFavoriteRecitersView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.collectionListBottomPadding) private var listBottomPadding

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var showSearchBar: Bool = false
    @State private var searchQuery: String = ""
    @State private var showAddPicker: Bool = false
    @State private var scrollTitle = CollectionScrollTitleState()

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenVerse: ((VerseKey) -> Void)? = nil
    ) {
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onOpenVerse = onOpenVerse
    }

    private var titleText: String {
        CollectionCategoryKind.t(engine, "common:terms.reciters", fallback: "Reciters")
    }

    private var favoriteReciters: [CatalogReciter] {
        let allFavs = collectionStore.favoriteRecitersOrdered
            .compactMap { try? engine.reciter(id: $0) }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return allFavs }
        if let ranked = try? engine.rankReciters(query: q, limit: nil, cancel: nil) {
            let favMap = Dictionary(uniqueKeysWithValues: allFavs.map { ($0.id, $0) })
            return ranked.compactMap { favMap[$0.reciterId] }
        }
        return allFavs.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    public var body: some View {
        Group {
            if collectionStore.favoriteReciterIds.isEmpty {
                CollectionMaxWidthContainer {
                    CollectionEmptyStateView(
                        title: CollectionCategoryKind.t(
                            engine,
                            "collection:favoriteRecitersScreen.emptyTitle",
                            fallback: "No favorite reciters yet"
                        ),
                        subtitle: CollectionCategoryKind.t(
                            engine,
                            "collection:favoriteRecitersScreen.emptySubtitle",
                            fallback: "Add reciters to see them here"
                        ),
                        actionTitle: CollectionCategoryKind.t(
                            engine,
                            "collection:favoriteRecitersScreen.addReciters",
                            fallback: "Add Reciters"
                        ),
                        actionSystemImage: "plus"
                    ) {
                        if let sheetCoordinator {
                            sheetCoordinator.present(.favoriteReciters)
                        } else {
                            showAddPicker = true
                        }
                    } glyph: {
                        CollectionProfileIconView(size: BayaanScale.ms(48), color: theme.textSecondary, filled: true)
                    }
                    .accessibilityIdentifier("collection_favorite_reciters_empty")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    CollectionMaxWidthContainer {
                        VStack(spacing: 0) {
                            CollectionHeroHeader(
                                title: titleText,
                                subtitle: CollectionCategoryKind.tPlural(
                                    engine,
                                    "home:browse.reciterCount",
                                    count: collectionStore.favoriteReciterIds.count,
                                    fallback: collectionStore.favoriteReciterIds.count == 1 ? "{{count}} reciter" : "{{count}} reciters",
                                    arFallback: collectionStore.favoriteReciterIds.count == 1 ? "قارئ واحد" : (collectionStore.favoriteReciterIds.count == 2 ? "قارئان" : "{{count}} قرّاء"),
                                    language: language
                                )
                            ) {
                                CollectionProfileIconView(size: BayaanScale.ms(30), color: theme.text, filled: true)
                            }

                            CollectionActionBarButton(
                                title: CollectionCategoryKind.t(
                                    engine,
                                    "collection:favoriteRecitersScreen.addReciters",
                                    fallback: "Add Reciters"
                                ),
                                accessibilityId: "favorite_reciters_add_button"
                            ) {
                                if let sheetCoordinator {
                                    sheetCoordinator.present(.favoriteReciters)
                                } else {
                                    showAddPicker = true
                                }
                            }
                            .padding(.vertical, BayaanScale.ms(8))

                            if showSearchBar {
                                HStack(spacing: BayaanScale.ms(8)) {
                                    Image(systemName: "magnifyingglass")
                                        .foregroundStyle(theme.textSecondary)
                                    TextField(
                                        CollectionCategoryKind.t(
                                            engine,
                                            "collection:favoriteRecitersScreen.searchPlaceholder",
                                            fallback: "Search favorite reciters"
                                        ),
                                        text: $searchQuery
                                    )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                                    .foregroundStyle(theme.text)
                                    if !searchQuery.isEmpty {
                                        Button { searchQuery = "" } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundStyle(theme.textSecondary)
                                        }
                                    }
                                }
                                .padding(.horizontal, BayaanScale.ms(12))
                                .padding(.vertical, BayaanScale.ms(10))
                                .background(
                                    theme.text.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                )
                                .padding(.horizontal, BayaanScale.ms(16))
                                .padding(.bottom, BayaanScale.ms(8))
                            }

                            if favoriteReciters.isEmpty {
                                CollectionEmptyStateView(
                                    title: CollectionCategoryKind.t(engine, "common:status.noResults", fallback: "No results found"),
                                    subtitle: CollectionCategoryKind.t(engine, "collection:searchModal.tryDifferent", fallback: "Try different keywords"),
                                    ignoresSafeArea: false
                                ) {
                                    CollectionProfileIconView(size: BayaanScale.ms(40), color: theme.textSecondary.opacity(0.65), filled: true)
                                }
                            } else {
                                LazyVStack(spacing: 0) {
                                    ForEach(favoriteReciters) { reciter in
                                        reciterRow(reciter)
                                    }
                                }
                            }
                        }
                        .padding(.bottom, listBottomPadding)
                        .collectionScrollTitleContent(scrollTitle)
                    }
                }
            }
        }
        .background(theme.background.ignoresSafeArea())
        .collectionScrollTitleBar(titleText, hasContent: !collectionStore.favoriteReciterIds.isEmpty, state: scrollTitle)
        .toolbar {
            if !collectionStore.favoriteReciterIds.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showSearchBar.toggle()
                        if !showSearchBar { searchQuery = "" }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(theme.text)
                    }
                    .accessibilityLabel(
                        CollectionCategoryKind.t(
                            engine,
                            "sheets:reciterPicker.searchPlaceholder",
                            fallback: "Search reciters...",
                            arFallback: "ابحث عن قارئ…",
                            language: language
                        )
                    )
                }
            }
        }
        .sheet(isPresented: sheetCoordinator == nil ? $showAddPicker : Binding<Bool>.constant(false)) {
            FavoriteRecitersPickerSheet(engine: engine, collectionStore: collectionStore)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_favorite_reciters_screen")
    }

    private func reciterRow(_ reciter: CatalogReciter) -> some View {
        let displayName = language == .ar ? (reciter.nameArabic ?? reciter.name) : reciter.name
        let rewayatSummary = M5Formatting.reciterRewayatSubtitle(
            reciter,
            engine: engine,
            language: language
        )

        let optionsPayload = CollectionOptionsPayload(
            title: displayName,
            subtitle: rewayatSummary,
            options: [
                CollectionOptionItem(
                    id: "remove",
                    label: CollectionCategoryKind.t(
                        engine,
                        "collection:favoriteRecitersScreen.removeFromFavorites",
                        fallback: "Remove from Favorites"
                    ),
                    systemImage: "person.badge.minus",
                    isDestructive: true
                ) {
                    collectionStore.toggleFavoriteReciter(reciter.id)
                },
            ]
        )
        let optionsModel = optionsPayload.buildMenuModel()

        return HStack(spacing: 0) {
            NavigationLink {
                ReciterDetailView(
                    reciter: reciter,
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    onOpenSurahInMushaf: { surahId in
                        onOpenVerse?(VerseKey(surah: surahId, ayah: 1))
                    }
                )
            } label: {
                HStack(spacing: BayaanScale.ms(12)) {
                    ReciterAvatarView(name: reciter.name, imageUrl: reciter.imageUrl, size: BayaanScale.ms(50))
                    VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                        Text(displayName)
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                        Text(rewayatSummary)
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .padding(.vertical, BayaanScale.ms(8))
                .padding(.leading, BayaanScale.ms(18))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            OptionsMenuView(
                model: optionsModel,
                trigger: .tap,
                accessibilityLabel: CollectionCategoryKind.t(
                    engine,
                    "home:surahItem.moreOptions",
                    fallback: "More options",
                    arFallback: "خيارات إضافية",
                    language: language
                ),
                accessibilityIdentifier: "favorite_reciter_options_\(reciter.id)",
                onPhoneFallback: sheetCoordinator != nil
                    ? { sheetCoordinator?.present(.collectionOptions(payload: optionsPayload)) }
                    : nil
            ) {
                Image(systemName: "ellipsis")
                    .font(.system(size: BayaanScale.ms(16), weight: .medium))
                    .foregroundStyle(theme.text)
                    .padding(BayaanScale.ms(10))
                    .contentShape(Rectangle())
            }
            .padding(.trailing, BayaanScale.ms(8))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("favorite_reciter_row_\(reciter.id)")
    }
}

// MARK: - Favorite Reciters Multi-Select Picker Sheet (`ReciterPickerSheet.tsx`)

public struct FavoriteRecitersPickerSheet: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let engine: any BayaanEngineProtocol
    @Bindable public var collectionStore: UserCollectionStore

    @State private var searchQuery: String = ""

    public init(engine: any BayaanEngineProtocol, collectionStore: UserCollectionStore) {
        self.engine = engine
        self.collectionStore = collectionStore
    }

    private var displayedReciters: [CatalogReciter] {
        let all = (try? engine.listRecitersSortedByName(arabic: language == .ar)) ?? []
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return all }
        if let ranked = try? engine.rankReciters(query: q, limit: nil, cancel: nil) {
            let map = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
            return ranked.compactMap { map[$0.reciterId] }
        }
        return all.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    public var body: some View {
        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            fixedHeightFraction: 0.85
        ) {
            VStack(spacing: 0) {
                HStack {
                    // Balances Done, so that the title stays centred.
                    Color.clear
                        .frame(width: BayaanScale.ms(60), height: 1)

                    Spacer()

                    Text(
                        CollectionCategoryKind.t(
                            engine,
                            "sheets:favoriteReciters.title",
                            fallback: "Favorite Reciters",
                            arFallback: "القرّاء المفضّلون",
                            language: language
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(17), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer()

                    Button(
                        CollectionCategoryKind.t(
                            engine,
                            "common:actions.done",
                            fallback: "Done",
                            arFallback: "تم",
                            language: language
                        )
                    ) {
                        dismiss()
                    }
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .frame(minWidth: BayaanScale.ms(60), alignment: .trailing)
                    .accessibilityIdentifier("favorite_reciters_picker_done")
                }
                .padding(.horizontal, BayaanScale.ms(20))
                .padding(.vertical, BayaanScale.ms(14))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                }

                // Search bar
                HStack(spacing: BayaanScale.ms(8)) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(theme.textSecondary)
                    TextField(
                        CollectionCategoryKind.t(
                            engine,
                            "sheets:reciterPicker.searchPlaceholder",
                            fallback: "Search reciters...",
                            arFallback: "ابحث عن قارئ…",
                            language: language
                        ),
                        text: $searchQuery
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                        .foregroundStyle(theme.text)
                        .accessibilityIdentifier("favorite_reciters_picker_search")
                    if !searchQuery.isEmpty {
                        Button { searchQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(theme.textSecondary)
                        }
                    }
                }
                .padding(.horizontal, BayaanScale.ms(12))
                .padding(.vertical, BayaanScale.ms(10))
                .background(
                    theme.text.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.vertical, BayaanScale.ms(10))

                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(displayedReciters) { rec in
                            let isSelected = collectionStore.favoriteReciterIds.contains(rec.id)
                            let displayName = language == .ar ? (rec.nameArabic ?? rec.name) : rec.name
                            Button {
                                collectionStore.toggleFavoriteReciter(rec.id)
                            } label: {
                                HStack(spacing: BayaanScale.ms(12)) {
                                    ReciterAvatarView(name: rec.name, imageUrl: rec.imageUrl, size: BayaanScale.ms(46))
                                    Text(displayName)
                                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                        .foregroundStyle(theme.text)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: BayaanScale.ms(20)))
                                        .foregroundStyle(isSelected ? theme.readableAccent() : theme.textSecondary.opacity(0.4))
                                }
                                .padding(.horizontal, BayaanScale.ms(18))
                                .padding(.vertical, BayaanScale.ms(8))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, BayaanScale.ms(28))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("favorite_reciters_picker_sheet")
    }
}
