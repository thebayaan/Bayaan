import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - 4. Playlists List Screen (User Playlists + 12 Curated System Playlists)

public struct CollectionPlaylistsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.collectionListBottomPadding) private var listBottomPadding
    @Environment(\.collectionWindowWidth) private var windowWidth

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var showCreateSheet: Bool = false
    @State private var editingPlaylist: UserPlaylist?
    @State private var deletingPlaylist: UserPlaylist?
    @State private var openedPlaylistId: String?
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
        CollectionCategoryKind.t(engine, "common:terms.playlists", fallback: "Playlists")
    }

    public var body: some View {
        // A stack, so `navigationDestination` survives the switch between the empty state and the list.
        ZStack {
            if collectionStore.playlists.isEmpty {
                CollectionMaxWidthContainer {
                    CollectionEmptyStateView(
                        title: CollectionCategoryKind.t(
                            engine,
                            "collection:playlistsScreen.emptyTitle",
                            fallback: "No playlists yet"
                        ),
                        subtitle: CollectionCategoryKind.t(
                            engine,
                            "collection:playlistsScreen.emptySubtitle",
                            fallback: "Create playlists to see them here"
                        ),
                        actionTitle: CollectionCategoryKind.t(
                            engine,
                            "collection:playlistsScreen.createNew",
                            fallback: "Create New Playlist"
                        ),
                        actionSystemImage: "plus"
                    ) {
                        if let sheetCoordinator {
                            sheetCoordinator.present(
                                .createPlaylist(
                                    isEditMode: false,
                                    initialColorHex: collectionStore.nextPlaylistColorHex()
                                ) { name, colorHex in
                                    collectionStore.createPlaylist(name: name, colorHex: colorHex)
                                }
                            )
                        } else {
                            showCreateSheet = true
                        }
                    } glyph: {
                        BayaanIconView(.playlist, size: BayaanScale.ms(48), color: theme.textSecondary)
                    }
                    .accessibilityIdentifier("collection_playlists_empty")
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
                                    "collection:playlistsScreen.count",
                                    count: collectionStore.playlists.count,
                                    fallback: collectionStore.playlists.count == 1 ? "{{count}} playlist" : "{{count}} playlists",
                                    arFallback: collectionStore.playlists.count == 1 ? "قائمة تشغيل واحدة" : (collectionStore.playlists.count == 2 ? "قائمتا تشغيل" : "{{count}} قوائم تشغيل"),
                                    language: language
                                ),
                                style: .aboveActionBar
                            ) {
                                BayaanIconView(.playlist, size: BayaanScale.ms(30), color: theme.text)
                            }

                            CollectionActionBarButton(
                                title: CollectionCategoryKind.t(
                                    engine,
                                    "collection:playlistsScreen.createNew",
                                    fallback: "Create New Playlist"
                                ),
                                accessibilityId: "collection_create_playlist_button"
                            ) {
                                if let sheetCoordinator {
                                    sheetCoordinator.present(
                                        .createPlaylist(
                                            isEditMode: false,
                                            initialColorHex: collectionStore.nextPlaylistColorHex()
                                        ) { name, colorHex in
                                            collectionStore.createPlaylist(name: name, colorHex: colorHex)
                                        }
                                    )
                                } else {
                                    showCreateSheet = true
                                }
                            }
                            .padding(.vertical, BayaanScale.ms(8))

                            ForEach(collectionStore.playlists) { playlist in
                                PlaylistDownloadBanner(
                                    playlistId: playlist.id,
                                    playlistName: playlist.name,
                                    engine: engine,
                                    collectionStore: collectionStore,
                                    downloadExecutor: downloadExecutor
                                )
                            }

                            LazyVStack(spacing: 0) {
                                ForEach(collectionStore.playlists) { playlist in
                                    playlistRow(playlist)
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
        .navigationDestination(item: $openedPlaylistId) { playlistId in
            playlistPage(playlistId)
                .legacyNavigationBar()
        }
        .collectionScrollTitleBar(titleText, hasContent: !collectionStore.playlists.isEmpty, state: scrollTitle)
        .sheet(isPresented: sheetCoordinator == nil ? $showCreateSheet : Binding<Bool>.constant(false)) {
            CreatePlaylistSheetView(
                engine: engine,
                isEditMode: false,
                initialColorHex: collectionStore.nextPlaylistColorHex()
            ) { name, colorHex in
                collectionStore.createPlaylist(name: name, colorHex: colorHex)
            }
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .sheet(item: sheetCoordinator == nil ? $editingPlaylist : Binding<UserPlaylist?>.constant(nil)) { playlist in
            CreatePlaylistSheetView(
                engine: engine,
                isEditMode: true,
                initialName: playlist.name,
                initialColorHex: playlist.colorHexString
            ) { name, colorHex in
                collectionStore.updatePlaylist(id: playlist.id, name: name, colorHex: colorHex)
            }
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .confirmationDialog(
            CollectionCategoryKind.t(
                engine,
                "sheets:playlistContext.deleteTitle",
                fallback: "Delete Playlist",
                arFallback: "حذف قائمة التشغيل",
                language: language
            ),
            isPresented: Binding(
                get: { deletingPlaylist != nil },
                set: { if !$0 { deletingPlaylist = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "common:actions.delete",
                    fallback: "Delete",
                    arFallback: "حذف",
                    language: language
                ),
                role: .destructive
            ) {
                if let pl = deletingPlaylist {
                    collectionStore.deletePlaylist(id: pl.id)
                }
                deletingPlaylist = nil
            }
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "common:actions.cancel",
                    fallback: "Cancel",
                    arFallback: "إلغاء",
                    language: language
                ),
                role: .cancel
            ) { deletingPlaylist = nil }
        } message: {
            Text(
                CollectionCategoryKind.tWith(
                    engine,
                    "sheets:playlistContext.deleteMessage",
                    params: [TranslationParam(key: "name", value: deletingPlaylist?.name ?? "")],
                    fallback: "Are you sure you want to delete \"{{name}}\"? This action cannot be undone.",
                    arFallback: "هل أنت متأكد من حذف «{{name}}»؟ لا يمكن التراجع عن هذا الإجراء.",
                    language: language
                )
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_playlists_screen")
        .modifier(downloadResultAlert)
    }

    private func playlistPage(_ playlistId: String) -> some View {
        CollectionPlaylistDetailView(
            playlistId: playlistId,
            engine: engine,
            player: player,
            collectionStore: collectionStore,
            downloadExecutor: downloadExecutor,
            onOpenVerse: onOpenVerse
        )
        .environment(\.collectionWindowWidth, windowWidth)
        .environment(\.collectionListBottomPadding, listBottomPadding)
    }

    private var downloadResultAlert: SavedDownloadResultModifier {
        SavedDownloadResultModifier(engine: engine, collectionStore: collectionStore) { $0 != .loved }
    }

    private func playlistDownloadState(
        of playlist: UserPlaylist,
        recitations: [SavedRecitation]
    ) -> SavedDownloadState {
        // Whether a file exists cannot be observed; this list changes with every saved or removed download.
        _ = collectionStore.downloadedSurahs
        return collectionStore.savedDownloads.state(
            of: .playlist(id: playlist.id),
            recitations: recitations,
            executor: downloadExecutor
        )
    }

    private func playlistRow(_ playlist: UserPlaylist) -> some View {
        let color = Color(bayaanHex: playlist.colorHexString)
        let recitations = collectionStore.downloadableRecitations(of: playlist)
        let downloadState = playlistDownloadState(of: playlist, recitations: recitations)

        let menu = CollectionOptionsPayload(
            title: playlist.name,
            subtitle: collectionSurahCountLabel(count: playlist.items.count, engine: engine),
            options: [
                CollectionOptionItem(
                    id: "edit",
                    label: CollectionCategoryKind.t(engine, "sheets:playlistContext.edit", fallback: "Edit Playlist"),
                    systemImage: "pencil"
                ) {
                    if let sheetCoordinator {
                        sheetCoordinator.present(
                            .createPlaylist(
                                isEditMode: true,
                                initialName: playlist.name,
                                initialColorHex: playlist.colorHexString
                            ) { name, colorHex in
                                collectionStore.updatePlaylist(id: playlist.id, name: name, colorHex: colorHex)
                            },
                            replaceActive: true
                        )
                    } else {
                        editingPlaylist = playlist
                    }
                },
                CollectionOptionItem(
                    id: "download",
                    label: downloadState.playlistLabel(engine: engine, language: language),
                    systemImage: downloadState.systemImage,
                    isDisabled: downloadState.isDownloadDisabled
                ) {
                    collectionStore.savedDownloads.start(
                        .playlist(id: playlist.id),
                        recitations: recitations,
                        executor: downloadExecutor
                    )
                },
                CollectionOptionItem(
                    id: "delete",
                    label: CollectionCategoryKind.t(engine, "sheets:playlistContext.delete", fallback: "Delete Playlist"),
                    systemImage: "minus.circle",
                    isDestructive: true
                ) {
                    deletingPlaylist = playlist
                },
            ]
        ).buildMenuModel()

        let showOptionsSheet: (() -> Void)? = sheetCoordinator != nil
            ? { sheetCoordinator?.present(.playlistContext(model: menu)) }
            : nil

        return HStack(spacing: 0) {
            CollectionRowPressZone(
                menu: menu,
                onPhoneFallback: showOptionsSheet,
                onOpen: { openedPlaylistId = playlist.id }
            ) {
                HStack(spacing: BayaanScale.ms(12)) {
                    ZStack {
                        RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                            .fill(color.opacity(0.15))
                            .overlay(
                                RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                                    .strokeBorder(color.opacity(0.30), lineWidth: 1)
                            )
                            .frame(width: BayaanScale.ms(50), height: BayaanScale.ms(50))
                        BayaanIconView(.playlist, size: BayaanScale.ms(24), color: color)
                    }

                    VStack(alignment: .leading, spacing: BayaanScale.ms(1)) {
                        Text(playlist.name)
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                        Text(playlistRowSubtitle(count: playlist.items.count, engine: engine, language: language))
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

            OptionsMenuView(
                model: menu,
                trigger: .tap,
                accessibilityLabel: CollectionCategoryKind.t(
                    engine,
                    "home:surahItem.moreOptions",
                    fallback: "More options",
                    arFallback: "خيارات إضافية",
                    language: language
                ),
                accessibilityIdentifier: "playlist_row_options_\(playlist.id)",
                onPhoneFallback: showOptionsSheet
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
        .accessibilityIdentifier("collection_playlist_row_\(playlist.id)")
    }
}

/// The part of a playlist or favorite reciter row that opens it on a tap and shows its options on a
/// long press, as `CollectionTrackRow` does.
struct CollectionRowPressZone<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private let menu: OptionsMenuModel
    private let onPhoneFallback: (() -> Void)?
    private let onOpen: () -> Void
    private let content: () -> Content

    @State private var didLongPress = false

    init(
        menu: OptionsMenuModel,
        onPhoneFallback: (() -> Void)?,
        onOpen: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.menu = menu
        self.onPhoneFallback = onPhoneFallback
        self.onOpen = onOpen
        self.content = content
    }

    var body: some View {
        let usesNativeMenu = BayaanOptionsMenuPlatform.prefersNativeMenu(
            horizontalSizeClass: horizontalSizeClass,
            trigger: .longPress
        )
        OptionsMenuView(model: menu, trigger: .longPress, onPhoneFallback: onPhoneFallback) {
            openButton
        }
        // A button still fires when a long press ends; a native context menu cancels it by itself.
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.40).onEnded { _ in didLongPress = true },
            including: usesNativeMenu ? .subviews : .all
        )
    }

    private var openButton: some View {
        Button {
            guard !didLongPress else { return }
            onOpen()
        } label: {
            content()
        }
        .buttonStyle(CollectionLongPressButtonStyle(didLongPress: $didLongPress))
    }
}

// MARK: - Playlist and Loved row helpers

/// The line under a playlist's name (`PlaylistItem.tsx`).
@MainActor
func playlistRowSubtitle(count: Int, engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
    let surahs = collectionSurahCountLabel(count: count, engine: engine)
    return CollectionCategoryKind.tWith(
        engine,
        "collection:playlistItem.subtitle",
        params: [TranslationParam(key: "surahs", value: surahs)],
        fallback: "Playlist • \(surahs)",
        arFallback: "قائمة تشغيل • \(surahs)",
        language: language
    )
}

@MainActor
func savedRowDownloadLabel(
    isDownloaded: Bool,
    activeDownload: DownloadStatusModel?,
    engine: any BayaanEngineProtocol,
    language: LanguageCode
) -> String {
    if let activeDownload {
        let percent = Int((activeDownload.progress * 100).rounded())
        return CollectionCategoryKind.tWith(
            engine,
            "sheets:options.downloading",
            params: [TranslationParam(key: "percent", value: "\(percent)")],
            fallback: "Downloading {{percent}}%",
            arFallback: "جارٍ التنزيل {{percent}}٪",
            language: language
        )
    }
    return isDownloaded
        ? CollectionCategoryKind.t(engine, "sheets:options.downloaded", fallback: "Downloaded")
        : CollectionCategoryKind.t(engine, "common:actions.download", fallback: "Download")
}

@MainActor
func savedRowRewayahLabel(
    isUpload: Bool,
    stream: CatalogRewayatStream?,
    engine: any BayaanEngineProtocol,
    language: LanguageCode
) -> String? {
    if isUpload {
        return CollectionCategoryKind.t(
            engine,
            "sheets:uploads.uploadedAudio",
            fallback: "Uploaded Audio",
            arFallback: "مقطع صوتي مرفوع",
            language: language
        )
    }
    return stream.map { collectionRewayatRowLabel($0, engine: engine, language: language) }
}
