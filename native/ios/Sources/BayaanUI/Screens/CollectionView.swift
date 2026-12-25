import BayaanCoreModels
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

public enum CollectionTab: String, CaseIterable, Sendable, Identifiable {
    case bookmarks = "Bookmarks"
    case notes = "Notes"
    case playlists = "Playlists"
    case favorites = "Favorites"
    case history = "History"
    case downloads = "Downloads"

    public var id: String { rawValue }
}

private enum CollectionRoute: Hashable {
    case category(CollectionCategoryKind)
    case playlist(String)
}

/// 1:1 native SwiftUI Collection Hub matching `app/(tabs)/(c.collection)/index.tsx` &
/// `components/collection/TabletCollectionHome.tsx`:
/// - Strictly backed by Rust `UserDb` & `DownloadCoordinator` (zero `UserDefaults` domain stores)
/// - Exact 7 ordered categories (`Playlists`, `Reciters`, `Downloads`, `Loved`, `Bookmarks`, `Notes`, `Uploads`)
/// - Strictly ZERO Highlights category in Collection and ZERO Bookmark Folders (flat bookmarks only)
/// - iPad `TabletCollectionHome` tile grid + Playlists shelf; child screens capped at `720pt` max width
/// - Adaptive contextual menus: iPad native `OptionsMenuView` vs iPhone bottom sheets
public struct CollectionView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let windowWidth: CGFloat?
    public let initialCategory: CollectionCategoryKind?
    public let useDirectCategoryRoot: Bool
    public let pushCategoryToken: Int
    public let onPopToHub: (() -> Void)?
    /// Reports the section opened from the Collection home, `nil` on the home itself.
    public let onShownCategoryChange: ((CollectionCategoryKind?) -> Void)?
    public let onOpenVerse: ((VerseKey) -> Void)?
    /// Opens a bookmark or note in the rewayah it was saved in; `onOpenVerse` is used when it is `nil`.
    public let onOpenSavedVerse: ((SavedVerseOpenRequest) -> Void)?

    @State private var activeRoute: CollectionRoute?
    /// A reciter opened from Uploads, pushed above it so that Back returns to the list.
    @State private var uploadsReciter: CatalogReciter?
    @State private var lastConsumedPushToken: Int
    @State private var showAddSheet: Bool = false
    @State private var showCreatePlaylistSheet: Bool = false
    @State private var showFavoriteRecitersSheet: Bool = false
    @State private var showAudioDocumentPicker: Bool = false
    @State private var singleImportedUpload: UserAudioUpload?

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        windowWidth: CGFloat? = nil,
        initialCategory: CollectionCategoryKind? = nil,
        useDirectCategoryRoot: Bool? = nil,
        pushCategoryToken: Int = 0,
        onPopToHub: (() -> Void)? = nil,
        onShownCategoryChange: ((CollectionCategoryKind?) -> Void)? = nil,
        onOpenVerse: ((VerseKey) -> Void)? = nil,
        onOpenSavedVerse: ((SavedVerseOpenRequest) -> Void)? = nil
    ) {
        let resolvedDirectRoot = useDirectCategoryRoot ?? BayaanScale.isTablet
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.windowWidth = windowWidth
        self.initialCategory = initialCategory
        self.useDirectCategoryRoot = resolvedDirectRoot
        self.pushCategoryToken = pushCategoryToken
        self.onPopToHub = onPopToHub
        self.onShownCategoryChange = onShownCategoryChange
        self.onOpenVerse = onOpenVerse
        self.onOpenSavedVerse = onOpenSavedVerse
        // On iPhone (`!useDirectCategoryRoot`), keep `phoneCollectionHome` as the `NavigationStack`
        // root and push deep-linked categories onto `activeRoute` so users always have a native
        // Back button (`[R1-M1]`).
        if !resolvedDirectRoot, let initialCategory {
            self._activeRoute = State(initialValue: .category(initialCategory))
            self._lastConsumedPushToken = State(initialValue: pushCategoryToken)
        } else {
            self._lastConsumedPushToken = State(initialValue: -1)
        }
    }

    private var resolvedTitle: String {
        CollectionCategoryKind.t(
            engine,
            "common:tabs.collection",
            fallback: "Collection",
            arFallback: "مكتبتي",
            language: language
        )
    }

    private var categoryCounts: [CollectionCategoryKind: Int] {
        let c = collectionStore.collectionCounts
        return [
            .playlists: Int(c.playlists),
            .reciters: Int(c.favoriteReciters),
            .downloads: Int(c.downloads),
            .loved: Int(c.lovedSurahs),
            .bookmarks: Int(c.bookmarks),
            .notes: Int(c.notes),
            .uploads: Int(c.uploads),
        ]
    }

    /// The tablet shell docks the player in its sidebar, so nothing floats over the lists there.
    private var listBottomPadding: CGFloat {
        useDirectCategoryRoot ? 0 : CollectionListBottomPaddingKey.defaultValue
    }

    private var isShowingDirectCategoryRoot: Bool {
        useDirectCategoryRoot && initialCategory != nil
    }

    public var body: some View {
        Group {
            if useDirectCategoryRoot, let initialCategory {
                destinationView(for: .category(initialCategory))
                    .environment(\.collectionWindowWidth, windowWidth)
                    .environment(\.collectionListBottomPadding, listBottomPadding)
            } else if useDirectCategoryRoot {
                TabletCollectionHomeView(
                    engine: engine,
                    title: resolvedTitle,
                    categoryCounts: categoryCounts,
                    playlists: collectionStore.playlists,
                    windowWidth: windowWidth,
                    onUploadRecitation: { showAudioDocumentPicker = true },
                    onCreatePlaylist: { presentCreatePlaylistSheet() },
                    onAddFavoriteReciter: { presentFavoriteRecitersSheet() },
                    onSelectCategory: { category in
                        activeRoute = .category(category)
                    },
                    onSelectPlaylist: { playlist in
                        activeRoute = .playlist(playlist.id)
                    },
                    onSeeAllPlaylists: {
                        activeRoute = .category(.playlists)
                    }
                )
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("collection_root_screen")
            } else {
                phoneCollectionHome
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("collection_root_screen")
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle("")
        #if os(iOS)
        .toolbar(isShowingDirectCategoryRoot ? .visible : .hidden, for: .navigationBar)
        #endif
        .navigationDestination(item: $activeRoute) { route in
            destinationView(for: route)
                .legacyNavigationBar()
                .environment(\.collectionWindowWidth, windowWidth)
                .environment(\.collectionListBottomPadding, listBottomPadding)
        }
        .onAppear {
            if !useDirectCategoryRoot, let initialCategory, lastConsumedPushToken != pushCategoryToken {
                lastConsumedPushToken = pushCategoryToken
                showLinkedCategory(initialCategory)
            }
            // Defer SQLite refresh past the first tab-switch frame so tapping Collection responds instantly.
            Task { @MainActor in
                await Task.yield()
                collectionStore.refreshFromEngine()
                collectionStore.runUploadOrphanCheckIfDue()
            }
        }
        .onChange(of: initialCategory) { _, nextCategory in
            if !useDirectCategoryRoot, let nextCategory {
                lastConsumedPushToken = pushCategoryToken
                showLinkedCategory(nextCategory)
            }
        }
        .onChange(of: pushCategoryToken) { _, nextToken in
            if !useDirectCategoryRoot, lastConsumedPushToken != nextToken {
                lastConsumedPushToken = nextToken
                if let initialCategory {
                    showLinkedCategory(initialCategory)
                }
            }
        }
        .onChange(of: activeRoute) { oldRoute, newRoute in
            uploadsReciter = nil
            if !useDirectCategoryRoot && oldRoute != nil && newRoute == nil {
                onPopToHub?()
            }
        }
        // `initial` also clears the last report when the stack is rebuilt.
        .onChange(of: activeRoute, initial: true) { _, route in
            reportShownCategory(route)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                collectionStore.refreshFromEngine()
            }
        }
        .sheet(isPresented: sheetCoordinator == nil ? $showAddSheet : .constant(false)) {
            AddToCollectionSheetView(
                onUploadRecitation: { showAudioDocumentPicker = true },
                onCreatePlaylist: { presentCreatePlaylistSheet() },
                onAddFavoriteReciter: { presentFavoriteRecitersSheet() }
            )
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .sheet(isPresented: sheetCoordinator == nil ? $showCreatePlaylistSheet : .constant(false)) {
            CreatePlaylistSheetView(
                isEditMode: false,
                initialColorHex: collectionStore.nextPlaylistColorHex()
            ) { name, colorHex in
                collectionStore.createPlaylist(name: name, colorHex: colorHex)
            }
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .sheet(isPresented: sheetCoordinator == nil ? $showFavoriteRecitersSheet : .constant(false)) {
            FavoriteRecitersPickerSheet(engine: engine, collectionStore: collectionStore)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        #if os(iOS)
        .sheet(isPresented: $showAudioDocumentPicker) {
            BayaanAudioDocumentPicker(allowsMultipleSelection: true) { urls in
                showAudioDocumentPicker = false
                importPickedURLs(urls)
            } onCancel: {
                showAudioDocumentPicker = false
            }
        }
        #else
        .fileImporter(
            isPresented: $showAudioDocumentPicker,
            allowedContentTypes: BayaanUploadMetadataOptions.importContentTypes,
            allowsMultipleSelection: true
        ) { result in
            if case let .success(urls) = result {
                importPickedURLs(urls)
            }
        }
        #endif
        .alert(
            CollectionCategoryKind.t(
                engine,
                "content:importAudio.fileImported",
                fallback: "File Imported",
                arFallback: "تم استيراد الملف",
                language: language
            ),
            isPresented: Binding(
                get: { singleImportedUpload != nil },
                set: { if !$0 { singleImportedUpload = nil } }
            )
        ) {
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "common:actions.done",
                    fallback: "Done",
                    arFallback: "تم",
                    language: language
                ),
                role: .cancel
            ) {
                singleImportedUpload = nil
            }
        } message: {
            Text(singleImportedUpload?.originalFilename ?? "")
        }
    }

    // MARK: - Routes

    /// Shows a section asked for by a link, closing a reciter left open above Uploads.
    private func showLinkedCategory(_ category: CollectionCategoryKind) {
        uploadsReciter = nil
        activeRoute = .category(category)
    }

    private func reportShownCategory(_ route: CollectionRoute?) {
        if case let .category(category) = route {
            onShownCategoryChange?(category)
        } else {
            onShownCategoryChange?(nil)
        }
    }

    // MARK: - Root Sheet Coordinator Helpers (`M9-M6`)

    private func presentAddToCollectionSheet() {
        if let coordinator = sheetCoordinator {
            coordinator.present(
                .addToCollection(
                    onUploadRecitation: {
                        coordinator.dismissActive()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                            showAudioDocumentPicker = true
                        }
                    },
                    onCreatePlaylist: {
                        presentCreatePlaylistSheet()
                    },
                    onAddFavoriteReciter: {
                        presentFavoriteRecitersSheet()
                    }
                )
            )
        } else {
            showAddSheet = true
        }
    }

    private func presentCreatePlaylistSheet() {
        let nextColor = collectionStore.nextPlaylistColorHex()
        if let coordinator = sheetCoordinator {
            coordinator.present(
                .createPlaylist(
                    isEditMode: false,
                    initialName: "",
                    initialColorHex: nextColor,
                    onSave: { name, colorHex in
                        collectionStore.createPlaylist(name: name, colorHex: colorHex)
                    }
                ),
                replaceActive: coordinator.activeSheet != nil
            )
        } else {
            showCreatePlaylistSheet = true
        }
    }

    private func presentFavoriteRecitersSheet() {
        if let coordinator = sheetCoordinator {
            coordinator.present(
                .favoriteReciters,
                replaceActive: coordinator.activeSheet != nil
            )
        } else {
            showFavoriteRecitersSheet = true
        }
    }

    // MARK: - Phone Collection Home (`app/(tabs)/(c.collection)/index.tsx`)

    private var phoneCollectionHome: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                CollectionActionBarButton(
                    title: CollectionCategoryKind.t(
                        engine,
                        "collection:collectionScreen.addToCollection",
                        fallback: "Add to Collection",
                        arFallback: "إضافة إلى مكتبتي",
                        language: language
                    ),
                    systemImage: "plus",
                    accessibilityId: "collection_add_button"
                ) {
                    presentAddToCollectionSheet()
                }
                .bayaanPointerHover(cornerRadius: BayaanScale.ms(14))
                .padding(.top, BayaanScale.ms(16))
                .padding(.bottom, BayaanScale.ms(16))

                VStack(spacing: 0) {
                    ForEach(CollectionCategoryKind.allCases) { category in
                        let count = categoryCounts[category] ?? 0
                        let subtitle = collectionItemCountSubtitle(
                            count: count,
                            emptyText: category.emptyText(engine: engine),
                            engine: engine
                        )

                        Button {
                            activeRoute = .category(category)
                        } label: {
                            HStack(spacing: BayaanScale.ms(14)) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                        .fill(category.tintColor.opacity(0.15))
                                        .frame(width: BayaanScale.ms(46), height: BayaanScale.ms(46))
                                    category.iconView(size: BayaanScale.ms(22), color: category.tintColor)
                                }

                                VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                                    Text(category.label(engine: engine))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                                        .foregroundStyle(theme.text)
                                        .lineLimit(1)

                                    Text(subtitle)
                                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                                        .foregroundStyle(theme.textSecondary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 8)

                                BayaanExtendedIconView(
                                    layoutDirection == .rightToLeft ? .featherChevronLeft : .featherChevronRight,
                                    size: BayaanScale.ms(18),
                                    color: theme.textSecondary
                                )
                            }
                            .padding(.vertical, BayaanScale.ms(8))
                            .padding(.horizontal, BayaanScale.ms(4))
                            .bayaanPointerHover(cornerRadius: BayaanScale.ms(12))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(category.accessibilityId)
                    }
                }
                .padding(.horizontal, BayaanScale.ms(16))
            }
            .padding(.bottom, 108)
        }
    }

    // MARK: - Child Destinations

    @ViewBuilder
    private func destinationView(for route: CollectionRoute) -> some View {
        switch route {
        case let .category(category):
            switch category {
            case .playlists:
                CollectionPlaylistsView(
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    onOpenVerse: onOpenVerse
                )
            case .reciters:
                CollectionFavoriteRecitersView(
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    onOpenVerse: onOpenVerse
                )
            case .downloads:
                CollectionDownloadsView(
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    onOpenVerse: onOpenVerse
                )
            case .loved:
                CollectionLovedView(
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    onOpenVerse: onOpenVerse
                )
            case .bookmarks:
                CollectionBookmarksView(
                    engine: engine,
                    collectionStore: collectionStore,
                    onOpenVerse: onOpenVerse,
                    onOpenSavedVerse: onOpenSavedVerse
                )
            case .notes:
                CollectionNotesView(
                    engine: engine,
                    collectionStore: collectionStore,
                    onOpenVerse: onOpenVerse,
                    onOpenSavedVerse: onOpenSavedVerse
                )
            case .uploads:
                uploadsDestination
            }

        case let .playlist(playlistId):
            CollectionPlaylistDetailView(
                playlistId: playlistId,
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                onOpenVerse: onOpenVerse
            )
        }
    }

    private var uploadsDestination: some View {
        UploadsView(
            player: player,
            collectionStore: collectionStore,
            onOpenReciter: { reciter in
                uploadsReciter = reciter
            },
            onOpenVerse: onOpenVerse
        )
        .navigationDestination(item: $uploadsReciter) { reciter in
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
            .environment(\.collectionWindowWidth, windowWidth)
        }
    }

    // MARK: - Import

    private func importPickedURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task { @MainActor in
            let imported = await collectionStore.importAudioFilesAsync(from: urls).imported
            if imported.count == 1 {
                singleImportedUpload = imported[0]
            }
        }
    }
}
