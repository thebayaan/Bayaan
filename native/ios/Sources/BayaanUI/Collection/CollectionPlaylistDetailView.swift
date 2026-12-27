import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - 5. User Playlist Detail Screen (`components/playlist-detail/PlaylistDetail.tsx`)

public struct CollectionPlaylistDetailView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @State private var viewActions = BayaanViewActions()
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.collectionListBottomPadding) private var listBottomPadding

    public let playlistId: String
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var showEditSheet: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var isReordering: Bool = false
    @State private var selectPlaylistTrack: PlaylistTrackItem?
    @State private var shareURLItem: String?
    @State private var navigateToReciter: CatalogReciter?
    @State private var surahInfoTarget: SurahMeta?
    @State private var scrollTitle = CollectionScrollTitleState()
    /// Kept while this screen deletes its own playlist and goes back, so that the
    /// "no longer exists" view does not show during the transition.
    @State private var leavingPlaylist: UserPlaylist?

    public init(
        playlistId: String,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenVerse: ((VerseKey) -> Void)? = nil
    ) {
        self.playlistId = playlistId
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onOpenVerse = onOpenVerse
    }

    private var shownPlaylist: UserPlaylist? {
        collectionStore.playlists.first(where: { $0.id == playlistId }) ?? leavingPlaylist
    }

    private func dismiss() {
        viewActions.dismiss()
    }

    public var body: some View {
        viewBody.readsViewActions(into: viewActions)
    }

    @ViewBuilder private var viewBody: some View {
        Group {
            if let playlist = shownPlaylist {
                playlistContent(playlist)
            } else {
                // Stale deleted playlist guard (`PlaylistDetail.tsx`)
                CollectionEmptyStateView(
                    title: CollectionCategoryKind.t(
                        engine,
                        "collection:playlistDetail.notFound",
                        fallback: "This playlist no longer exists",
                        arFallback: "قائمة التشغيل هذه لم تعد موجودة",
                        language: language
                    ),
                    subtitle: "",
                    actionTitle: CollectionCategoryKind.t(
                        engine,
                        "common:actions.back",
                        fallback: "Back",
                        arFallback: "رجوع",
                        language: language
                    ),
                    actionSystemImage: "arrow.backward"
                ) {
                    dismiss()
                } glyph: {
                    BayaanIconView(.playlist, size: BayaanScale.ms(40), color: theme.textSecondary.opacity(0.45))
                }
                .background(theme.background.ignoresSafeArea())
            }
        }
        .collectionScrollTitleBar(
            shownPlaylist?.name ?? CollectionCategoryKind.t(
                engine,
                "common:terms.playlist",
                fallback: "Playlist",
                arFallback: "قائمة تشغيل",
                language: language
            ),
            // The reorder list draws no large title.
            hasContent: !isReordering && shownPlaylist?.items.isEmpty == false,
            state: scrollTitle
        )
        .toolbar {
            if let playlist = shownPlaylist, playlist.items.count > 1 {
                ToolbarItem(placement: .primaryAction) {
                    Button(
                        isReordering
                            ? CollectionCategoryKind.t(engine, "common:actions.done", fallback: "Done", arFallback: "تم", language: language)
                            : CollectionCategoryKind.t(engine, "common:actions.edit", fallback: "Edit", arFallback: "تعديل", language: language)
                    ) {
                        isReordering.toggle()
                    }
                    .font(BayaanFont.ui(size: 14, weight: .semibold, language: language))
                    .accessibilityIdentifier("playlist_reorder_toggle")
                }
            }
        }
        .sheet(isPresented: sheetCoordinator == nil ? $showEditSheet : Binding<Bool>.constant(false)) {
            if let playlist = shownPlaylist {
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
        }
        .sheet(item: sheetCoordinator == nil ? $selectPlaylistTrack : Binding<PlaylistTrackItem?>.constant(nil)) { track in
            SelectPlaylistSheetView(engine: engine, collectionStore: collectionStore, track: track)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        .sheet(item: sheetCoordinator == nil ? $surahInfoTarget : Binding<SurahMeta?>.constant(nil)) { surah in
            CollectionSurahInfoSheetView(surah: surah, onOpenInMushaf: onOpenVerse)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        #if os(iOS)
        .sheet(
            isPresented: Binding(
                get: { shareURLItem != nil },
                set: { if !$0 { shareURLItem = nil } }
            )
        ) {
            if let raw = shareURLItem, let url = URL(string: raw) {
                CollectionActivityShareSheet(items: [url])
            }
        }
        #endif
        .navigationDestination(item: $navigateToReciter) { reciter in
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
        }
        .confirmationDialog(
            CollectionCategoryKind.t(
                engine,
                "sheets:playlistContext.deleteTitle",
                fallback: "Delete Playlist",
                arFallback: "حذف قائمة التشغيل",
                language: language
            ),
            isPresented: $showDeleteConfirm,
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
                leavingPlaylist = shownPlaylist
                collectionStore.deletePlaylist(id: playlistId)
                dismiss()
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
            ) {}
        } message: {
            Text(
                CollectionCategoryKind.tWith(
                    engine,
                    "sheets:playlistContext.deleteMessage",
                    params: [TranslationParam(key: "name", value: shownPlaylist?.name ?? "")],
                    fallback: "Are you sure you want to delete \"{{name}}\"? This action cannot be undone.",
                    arFallback: "هل أنت متأكد من حذف «{{name}}»؟ لا يمكن التراجع عن هذا الإجراء.",
                    language: language
                )
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_playlist_detail_screen")
        .modifier(downloadResultAlert)
    }

    private var downloadResultAlert: SavedDownloadResultModifier {
        SavedDownloadResultModifier(engine: engine, collectionStore: collectionStore) { [playlistId] source in
            source == .playlist(id: playlistId)
        }
    }

    @ViewBuilder
    private func playlistContent(_ playlist: UserPlaylist) -> some View {
        let listedItems = collectionStore.listedItems(of: playlist)
        let recitations = collectionStore.downloadableRecitations(of: playlist)
        let activeTasks = downloadExecutor.activeSurahTasks
        // Redraws the rows and the menu after a download is removed elsewhere.
        let _ = collectionStore.downloadedSurahs
        let downloadState = collectionStore.savedDownloads.state(
            of: .playlist(id: playlist.id),
            recitations: recitations,
            executor: downloadExecutor
        )
        let headerMenu = CollectionOptionsPayload(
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
                        showEditSheet = true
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
                    showDeleteConfirm = true
                },
            ]
        ).buildMenuModel()

        if isReordering {
            CollectionMaxWidthContainer {
                reorderList(playlist)
            }
            .background(theme.background.ignoresSafeArea())
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                CollectionMaxWidthContainer {
                    VStack(spacing: 0) {
                        CollectionHeroHeader(
                            title: playlist.name,
                            subtitle: collectionSurahCountLabel(count: playlist.items.count, engine: engine),
                            optionsMenuModel: headerMenu,
                            onPhoneOptionsFallback: sheetCoordinator != nil
                                ? { sheetCoordinator?.present(.playlistContext(model: headerMenu)) }
                                : nil,
                            onPlayAll: { playTracks(listedItems) },
                            onShuffle: { playTracks(listedItems.shuffled()) },
                            actionsDisabled: listedItems.isEmpty
                        ) {
                            BayaanIconView(.playlist, size: BayaanScale.ms(30), color: theme.text)
                        }

                        PlaylistDownloadBanner(
                            playlistId: playlist.id,
                            engine: engine,
                            collectionStore: collectionStore,
                            downloadExecutor: downloadExecutor
                        )

                        if playlist.items.isEmpty {
                            CollectionEmptyStateView(
                                title: CollectionCategoryKind.t(
                                    engine,
                                    "collection:playlistDetail.empty",
                                    fallback: "No surahs in this playlist",
                                    arFallback: "لا توجد سور في قائمة التشغيل هذه",
                                    language: language
                                ),
                                subtitle: "",
                                ignoresSafeArea: false
                            ) {
                                BayaanIconView(.playlist, size: BayaanScale.ms(40), color: theme.textSecondary.opacity(0.65))
                            }
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(listedItems) { item in
                                    playlistTrackRow(
                                        item,
                                        listedItems: listedItems,
                                        activeTasks: activeTasks,
                                        in: playlist
                                    )
                                }
                            }
                        }
                    }
                    .padding(.bottom, listBottomPadding)
                    .collectionScrollTitleContent(scrollTitle)
                }
            }
            .background(theme.background.ignoresSafeArea())
        }
    }

    private func reorderList(_ playlist: UserPlaylist) -> some View {
        List {
            ForEach(playlist.items) { item in
                let isUpload = item.userRecitationId != nil
                let surahMeta = isUpload ? nil : (try? engine.surah(number: item.surahId))
                let reciterMeta = isUpload ? nil : (try? engine.reciter(id: item.reciterId))
                let uploadTitle = item.userRecitationId.flatMap {
                    collectionStore.displayTitle(forUploadId: $0, language: language)
                }
                let displaySurah = uploadTitle ?? surahMeta.map { M5Formatting.surahDisplayName($0, language: language) } ?? item.surahName
                // The name of a reciter that left the catalogue is only its id.
                let displayReciter = isUpload
                    ? item.reciterName
                    : reciterMeta.map { M5Formatting.reciterDisplayName($0, language: language) } ?? ""
                let shownSurahId = collectionStore.shownIds(
                    surahId: item.surahId,
                    reciterId: item.reciterId,
                    uploadId: item.userRecitationId
                ).surahId
                let rowTitle = CollectionTrackRow.titleText(
                    surahId: shownSurahId,
                    surahName: displaySurah,
                    language: language
                )
                HStack(spacing: BayaanScale.ms(12)) {
                    Text(verbatim: rowTitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                    Spacer()
                    Text(displayReciter)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary)
                }
                .listRowBackground(theme.background)
            }
            .onMove { source, destination in
                collectionStore.movePlaylistItems(playlistId: playlist.id, from: source, to: destination)
            }
            .onDelete { offsets in
                for idx in offsets {
                    collectionStore.removeTrack(itemId: playlist.items[idx].id, fromPlaylist: playlist.id)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // Lets the last rows scroll clear of the floating mini player.
        .contentMargins(.bottom, listBottomPadding, for: .scrollContent)
        #if os(iOS)
        .environment(\.editMode, .constant(.active))
        #endif
        // With one row left the Done button goes away, and this list has no header or Play.
        .onChange(of: playlist.items.count) { _, count in
            if count <= 1 { isReordering = false }
        }
    }

    private func playlistTrackRow(
        _ item: PlaylistTrackItem,
        listedItems: [PlaylistTrackItem],
        activeTasks: [DownloadStatusModel],
        in playlist: UserPlaylist
    ) -> some View {
        let shown = collectionStore.shownIds(
            surahId: item.surahId,
            reciterId: item.reciterId,
            uploadId: item.userRecitationId
        )
        let reciter = try? engine.reciter(id: shown.reciterId)
        let isUpload = item.userRecitationId != nil
        let uploadTitle = item.userRecitationId.flatMap {
            collectionStore.displayTitle(forUploadId: $0, language: language)
        }
        let surahMeta = try? engine.surah(number: shown.surahId)
        let stream = isUpload ? nil : reciter.flatMap {
            UserCollectionStore.playableStream(in: $0, rewayatId: item.rewayahId, surah: item.surahId)
        }
        let playableRewayahId = stream?.id ?? (item.rewayahId.isEmpty ? nil : item.rewayahId)
        let activeDownload = isUpload ? nil : activeTasks.surahTask(
            reciterId: item.reciterId,
            rewayatId: playableRewayahId,
            surah: item.surahId
        )
        let isDownloaded = !isUpload && downloadExecutor.localSurahAudioURLIfDownloaded(
            reciterId: item.reciterId,
            rewayatId: playableRewayahId,
            surah: item.surahId
        ) != nil
        let isLoved = collectionStore.isLovedRecitation(
            surahNumber: item.surahId,
            reciterId: item.reciterId.isEmpty ? nil : item.reciterId,
            rewayatId: item.rewayahId.isEmpty ? nil : item.rewayahId,
            userRecitationId: item.userRecitationId
        )
        let isCurrent: Bool = {
            if let uploadId = item.userRecitationId {
                return player.currentTrackSummary?.id == "upload-\(uploadId)"
            }
            return SavedRowPlayback.isCurrent(
                surah: item.surahId,
                reciterId: item.reciterId,
                rewayatId: playableRewayahId,
                reciter: reciter,
                track: player.currentTrackSummary
            )
        }()

        var options: [CollectionOptionItem] = [
            CollectionOptionItem(
                id: "love",
                label: isLoved
                    ? CollectionCategoryKind.t(engine, "sheets:options.removeFromLoved", fallback: "Remove from Loved")
                    : CollectionCategoryKind.t(engine, "sheets:options.addToLoved", fallback: "Add to Loved"),
                systemImage: isLoved ? "heart.fill" : "heart",
                isDisabled: item.reciterId.isEmpty && !isUpload
            ) {
                _ = collectionStore.toggleLovedRecitation(
                    surahNumber: item.surahId,
                    reciterId: item.reciterId.isEmpty ? nil : item.reciterId,
                    rewayatId: item.rewayahId.isEmpty ? nil : item.rewayahId,
                    userRecitationId: item.userRecitationId
                )
            },
        ]
        if !isUpload && !item.reciterId.isEmpty {
            options.append(
                CollectionOptionItem(
                    id: "download",
                    label: savedRowDownloadLabel(
                        isDownloaded: isDownloaded,
                        activeDownload: activeDownload,
                        engine: engine,
                        language: language
                    ),
                    systemImage: isDownloaded ? "checkmark.circle" : "arrow.down.circle",
                    isDisabled: isDownloaded || activeDownload != nil
                ) {
                    startSavedRowDownload(
                        SavedRecitation(
                            reciterId: item.reciterId,
                            rewayatId: playableRewayahId,
                            surah: item.surahId
                        ),
                        surah: surahMeta,
                        executor: downloadExecutor,
                        player: player,
                        engine: engine,
                        language: language
                    )
                }
            )
        }
        options.append(
            CollectionOptionItem(
                id: "queue",
                label: CollectionCategoryKind.t(engine, "sheets:options.addToQueue", fallback: "Add to Queue"),
                systemImage: "text.badge.plus",
                isDisabled: isUpload && uploadTitle == nil
            ) {
                guard let queued = collectionStore.audioTrack(for: item) else { return }
                player.addToQueue([queued], source: .main)
            }
        )
        options.append(
            CollectionOptionItem(
                id: "collection",
                label: CollectionCategoryKind.t(engine, "sheets:options.addToCollection", fallback: "Add to Collection"),
                systemImage: "plus.circle"
            ) {
                if let sheetCoordinator {
                    sheetCoordinator.present(.selectPlaylist(track: item), replaceActive: true)
                } else {
                    selectPlaylistTrack = item
                }
            }
        )
        if let rec = reciter, !isUpload {
            options.append(
                CollectionOptionItem(
                    id: "share",
                    label: CollectionCategoryKind.t(engine, "common:actions.share", fallback: "Share"),
                    systemImage: "square.and.arrow.up"
                ) {
                    let url = engine.shareRecitationUrl(
                        reciterSlug: rec.slug,
                        surahNum: item.surahId,
                        rewayahId: playableRewayahId,
                        timestampSec: nil
                    )
                    BayaanAnalytics.track(.shareCreated(url: url))
                    shareURLItem = url
                }
            )
        }
        if let rec = reciter {
            options.append(
                CollectionOptionItem(
                    id: "reciter",
                    label: CollectionCategoryKind.t(engine, "sheets:options.goToReciter", fallback: "Go to Reciter"),
                    systemImage: "person"
                ) {
                    navigateToReciter = rec
                }
            )
        }
        if let surahMeta {
            options.append(
                CollectionOptionItem(
                    id: "surah_info",
                    label: CollectionCategoryKind.t(engine, "sheets:options.learnAboutSurah", fallback: "Learn About Surah"),
                    systemImage: "info.circle"
                ) {
                    if let sheetCoordinator {
                        sheetCoordinator.present(
                            .surahOptions(
                                model: OptionsMenuModel(title: surahMeta.name, entries: [], onSelect: { _ in }),
                                surahInfo: surahMeta,
                                showInfoInitially: true
                            ),
                            replaceActive: true
                        )
                    } else {
                        surahInfoTarget = surahMeta
                    }
                }
            )
        }
        options.append(
            CollectionOptionItem(
                id: "remove",
                label: CollectionCategoryKind.t(engine, "sheets:options.removeFromPlaylist", fallback: "Remove from Playlist"),
                systemImage: "minus.circle",
                isDestructive: true
            ) {
                collectionStore.removeTrack(itemId: item.id, fromPlaylist: playlist.id)
            }
        )

        let displaySurahName: String = {
            if isUpload {
                return uploadTitle ?? item.surahName
            }
            return surahMeta.map { M5Formatting.surahDisplayName($0, language: language) } ?? item.surahName
        }()
        let displayReciterName: String = {
            if !isUpload, let rec = reciter {
                return language == .ar ? (rec.nameArabic ?? rec.name) : rec.name
            }
            return item.reciterName
        }()

        let menu = CollectionOptionsPayload(
            title: displaySurahName,
            subtitle: displayReciterName,
            options: options
        ).buildMenuModel()

        return CollectionTrackRow(
            surahId: shown.surahId,
            surahName: displaySurahName,
            reciterId: shown.reciterId,
            reciterSlug: reciter?.slug,
            reciterName: displayReciterName,
            reciterImageUrl: reciter?.imageUrl,
            rewayatLabel: savedRowRewayahLabel(isUpload: isUpload, stream: stream, engine: engine, language: language),
            isDownloaded: isDownloaded,
            isDownloading: activeDownload != nil,
            downloadProgress: activeDownload?.progress ?? 0,
            isCurrentTrack: isCurrent,
            isPlaying: isCurrent && player.isActivelyPlaying,
            optionsMenuModel: menu,
            accessibilityId: "playlist_track_row_\(item.id)"
        ) {
            playTracks(listedItems, startingAt: item.id)
        }
    }

    private func playTracks(_ items: [PlaylistTrackItem], startingAt itemId: String? = nil) {
        guard let queue = UserCollectionStore.playbackQueue(items, startingAt: itemId, track: { item in
            collectionStore.audioTrack(for: item)
        }) else { return }
        player.loadQueue(
            source: .main,
            tracks: queue.tracks,
            startIndex: UInt32(queue.startIndex),
            autoPlay: true,
            allowAutoResume: false
        )
    }
}
