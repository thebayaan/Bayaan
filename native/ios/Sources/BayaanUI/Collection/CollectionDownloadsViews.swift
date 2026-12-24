import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Collection Downloads Screen (`app/(tabs)/(c.collection)/collection/downloads.tsx`)
//
// INVARIANT: Strictly NO storage usage bar on this screen (storage breakdown bar lives ONLY in M8 Settings -> Storage).

public struct CollectionDownloadsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.collectionListBottomPadding) private var listBottomPadding

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var removal = DownloadRemovalPrompt()
    @State private var openedReciterId: String?
    @State private var playlistPickerTrack: PlaylistTrackItem?
    @State private var surahInfoTarget: SurahMeta?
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
        CollectionCategoryKind.t(
            engine,
            "common:terms.downloads",
            fallback: "Downloads",
            arFallback: "التنزيلات",
            language: language
        )
    }

    private var totalDownloadedCount: Int {
        collectionStore.downloadedSurahs.count
    }

    /// Read only while nothing is downloaded: the tasks change with every progress event.
    private var hasActiveTransfers: Bool {
        downloadExecutor.tasks.values.contains(where: DownloadTransferItem.isActiveSurahTransfer)
    }

    private var headerOptionsModel: OptionsMenuModel {
        CollectionOptionsPayload(
            title: titleText,
            subtitle: collectionDownloadedSurahsLabel(count: totalDownloadedCount, engine: engine, language: language),
            options: [
                CollectionOptionItem(
                    id: "remove_all",
                    label: CollectionCategoryKind.t(
                        engine,
                        "collection:downloadsScreen.removeAll",
                        fallback: "Remove All Downloads",
                        arFallback: "إزالة كل التنزيلات",
                        language: language
                    ),
                    systemImage: "trash",
                    isDestructive: true
                ) {
                    removal.request(.all)
                },
            ]
        ).buildMenuModel()
    }

    public var body: some View {
        Group {
            if totalDownloadedCount == 0 && !hasActiveTransfers {
                CollectionMaxWidthContainer {
                    CollectionEmptyStateView(
                        title: CollectionCategoryKind.t(
                            engine,
                            "collection:collectionScreen.empty.downloads",
                            fallback: "No downloads yet",
                            arFallback: "لا توجد تنزيلات بعد",
                            language: language
                        ),
                        subtitle: CollectionCategoryKind.t(
                            engine,
                            "collection:downloadsScreen.emptySubtitle",
                            fallback: "Download surahs to see them here",
                            arFallback: "نزّل السور لتظهر هنا",
                            language: language
                        )
                    ) {
                        BayaanIconView(.download, size: BayaanScale.ms(48), color: theme.textSecondary)
                    }
                    .accessibilityIdentifier("collection_downloads_empty")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    CollectionMaxWidthContainer {
                        VStack(spacing: 0) {
                            heroHeader

                            // Grouped rows from Rust `engine.groupDownloadsForView()`:
                            // - >=2 downloads for reciter -> `ReciterDownloadsListItemView` (drill-in)
                            // - 1 download for reciter -> `CollectionTrackRow` (`TrackItem`)
                            LazyVStack(spacing: 0) {
                                DownloadTransfersSection(
                                    engine: engine,
                                    player: player,
                                    downloadExecutor: downloadExecutor
                                )

                                ForEach(collectionStore.groupedDownloads) { row in
                                    switch row {
                                    case let .reciterGroup(group):
                                        reciterGroupRow(group)
                                    case let .singleTrack(_, download):
                                        singleDownloadRow(download)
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
        .collectionScrollTitleBar(titleText, hasContent: totalDownloadedCount > 0, state: scrollTitle)
        .onAppear {
            downloadExecutor.refreshTasksFromEngine()
            collectionStore.loadDownloadsFromEngine()
        }
        .sheet(item: sheetCoordinator == nil ? $playlistPickerTrack : Binding<PlaylistTrackItem?>.constant(nil)) { track in
            SelectPlaylistSheetView(
                engine: engine,
                collectionStore: collectionStore,
                track: track
            )
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .sheet(item: sheetCoordinator == nil ? $surahInfoTarget : Binding<SurahMeta?>.constant(nil)) { surah in
            CollectionSurahInfoSheetView(surah: surah, onOpenInMushaf: onOpenVerse)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        .navigationDestination(item: $openedReciterId) { reciterId in
            ReciterDownloadsDetailView(
                reciterId: reciterId,
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                onOpenVerse: onOpenVerse
            )
            // A pushed screen does not inherit what was set on the screen that pushed it.
            .environment(\.collectionListBottomPadding, listBottomPadding)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_downloads_screen")
    }

    /// Centered Hero Icon + Play / Shuffle / Options (STRICTLY NO storage bar!)
    private var heroHeader: some View {
        let menu = totalDownloadedCount > 0 ? headerOptionsModel : nil
        return CollectionHeroHeader(
            title: titleText,
            subtitle: collectionDownloadedSurahsLabel(
                count: totalDownloadedCount,
                engine: engine,
                language: language
            ),
            optionsMenuModel: menu,
            onPhoneOptionsFallback: menu.flatMap { phoneOptions($0) },
            onPlayAll: { playAllDownloads() },
            onShuffle: { shuffleAllDownloads() },
            actionsDisabled: totalDownloadedCount == 0
        ) {
            BayaanIconView(.download, size: BayaanScale.ms(30), color: theme.text)
        }
        .modifier(
            DownloadRemovalDialog(target: .all, prompt: removal, engine: engine) {
                for task in downloadExecutor.tasks.values where DownloadTransferItem.isActiveSurahTransfer(task) {
                    downloadExecutor.cancel(taskId: task.taskId)
                }
                _ = collectionStore.deleteAllDownloads()
            }
        )
    }

    private func phoneOptions(_ menu: OptionsMenuModel) -> (() -> Void)? {
        guard let sheetCoordinator else { return nil }
        return { removal.presentOptions(menu, on: sheetCoordinator) }
    }

    // MARK: - Multi-Download Reciter Group Row (`ReciterDownloadsListItem.tsx`)

    private func reciterGroupRow(_ group: ReciterDownloadsGroupModel) -> some View {
        let reciter = try? engine.reciter(id: group.reciterId)
        let reciterName = (try? engine.reciterDisplayName(reciterId: group.reciterId, arabic: language == .ar))
            ?? reciter?.name
            ?? group.reciterId

        let groupSubtitle = collectionDownloadedSurahsLabel(
            count: Int(group.downloadCount),
            engine: engine,
            language: language
        )
        let groupMenu = CollectionOptionsPayload(
            title: reciterName,
            subtitle: groupSubtitle,
            options: [
                CollectionOptionItem(
                    id: "play_all",
                    label: CollectionCategoryKind.t(
                        engine,
                        "collection:downloadsScreen.playAll",
                        fallback: "Play All",
                        arFallback: "تشغيل الكل",
                        language: language
                    ),
                    systemImage: "play"
                ) {
                    let queue = collectionStore.buildReciterDownloadsPlayAllQueue(reciterId: group.reciterId)
                    let tracks = queue.map { collectionStore.audioTrack(for: $0) }
                    if !tracks.isEmpty {
                        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true, allowAutoResume: false)
                    }
                },
                CollectionOptionItem(
                    id: "remove_reciter",
                    label: CollectionCategoryKind.t(
                        engine,
                        "collection:downloadsScreen.removeAll",
                        fallback: "Remove All Downloads",
                        arFallback: "إزالة كل التنزيلات",
                        language: language
                    ),
                    systemImage: "trash",
                    isDestructive: true
                ) {
                    removal.request(.reciter(id: group.reciterId))
                },
            ]
        ).buildMenuModel()

        return HStack(spacing: 0) {
            DownloadsGroupOpenButton(
                menu: groupMenu,
                onPhoneOptions: phoneOptions(groupMenu),
                onOpen: { openedReciterId = group.reciterId }
            ) {
                HStack(spacing: BayaanScale.ms(12)) {
                    CollectionReciterImageView(
                        reciterId: group.reciterId,
                        slug: reciter?.slug,
                        name: reciterName,
                        imageUrl: reciter?.imageUrl,
                        size: BayaanScale.ms(50),
                        cornerRadius: BayaanScale.ms(4),
                        placeholderIconSize: BayaanScale.ms(20)
                    )

                    VStack(alignment: .leading, spacing: BayaanScale.ms(1)) {
                        Text(reciterName)
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)

                        Text(groupSubtitle)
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
                model: groupMenu,
                trigger: .tap,
                accessibilityLabel: CollectionCategoryKind.t(
                    engine,
                    "home:surahItem.moreOptions",
                    fallback: "More options",
                    arFallback: "خيارات إضافية",
                    language: language
                ),
                accessibilityIdentifier: "reciter_downloads_options_\(group.reciterId)",
                onPhoneFallback: phoneOptions(groupMenu)
            ) {
                Image(systemName: "ellipsis")
                    .font(.system(size: BayaanScale.ms(16), weight: .medium))
                    .foregroundStyle(theme.text)
                    .frame(width: BayaanScale.ms(44), height: BayaanScale.ms(50))
                    .contentShape(Rectangle())
            }
            .modifier(
                DownloadRemovalDialog(
                    target: .reciter(id: group.reciterId),
                    prompt: removal,
                    engine: engine,
                    reciterName: reciterName
                ) {
                    _ = collectionStore.deleteReciterDownloads(reciterId: group.reciterId)
                }
            )
            .padding(.trailing, BayaanScale.ms(10))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_downloads_reciter_row_\(group.reciterId)")
    }

    // MARK: - Single Download Track Row (`TrackItem` + `DownloadOptionsMenu`)

    private func singleDownloadRow(_ download: DownloadedSurahModel) -> some View {
        let surah = try? engine.surah(number: download.surahNumber)
        let surahName = language == .ar ? (surah?.nameArabic ?? "سورة \(download.surahNumber)") : (surah?.name ?? "Surah \(download.surahNumber)")
        let reciter = try? engine.reciter(id: download.reciterId)
        let reciterName = (try? engine.reciterDisplayName(reciterId: download.reciterId, arabic: language == .ar))
            ?? reciter?.name
            ?? download.reciterId
        let rewayat = reciter?.rewayat.first(where: { $0.id == download.rewayatId })
        let rewayatLabel = rewayat.map {
            collectionRewayatRowLabel($0, engine: engine, language: language)
        }
        // The engine answers below; this read makes the row follow changes to Loved.
        _ = collectionStore.lovedTracks
        let isLoved = collectionStore.isLovedRecitation(
            surahNumber: download.surahNumber,
            reciterId: download.reciterId,
            rewayatId: download.rewayatId.isEmpty ? nil : download.rewayatId
        )
        let fileURL = collectionStore.documentsDirectory.appendingPathComponent(
            URL(fileURLWithPath: download.localPath).lastPathComponent
        )
        let isCurrent = DownloadRowPlayback.isCurrent(
            download,
            track: player.currentTrackSummary,
            firstRewayatId: reciter?.rewayat.first?.id
        )

        let menu = buildDownloadTrackOptionsMenu(
            download: download,
            reciter: reciter,
            surahName: surahName,
            reciterName: reciterName,
            fileURL: fileURL,
            isLoved: isLoved,
            onPlay: {
                let track = AudioTrack(
                    id: "dl-\(download.id)",
                    source: .main,
                    title: surahName,
                    subtitle: reciterName,
                    artist: reciterName,
                    artworkUrl: reciter?.imageUrl,
                    url: fileURL.absoluteString,
                    surah: download.surahNumber,
                    localPath: fileURL.path,
                    reciterId: download.reciterId,
                    rewayahId: DownloadRowPlayback.rewayahId(of: download, reciter: reciter)
                )
                player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true, allowAutoResume: false)
            },
            onAddToCollection: {
                let item = PlaylistTrackItem(
                    surahId: download.surahNumber,
                    surahName: surahName,
                    reciterId: download.reciterId,
                    reciterName: reciterName,
                    rewayahId: download.rewayatId,
                    audioUrl: fileURL.absoluteString
                )
                if let sheetCoordinator {
                    sheetCoordinator.present(.selectPlaylist(track: item), replaceActive: true)
                } else {
                    playlistPickerTrack = item
                }
            },
            onRemove: {
                removal.request(.surah(downloadId: download.id))
            }
        )

        return CollectionTrackRow(
            surahId: download.surahNumber,
            surahName: surahName,
            reciterId: download.reciterId,
            reciterSlug: reciter?.slug,
            reciterName: reciterName,
            reciterImageUrl: reciter?.imageUrl,
            rewayatLabel: rewayatLabel,
            isDownloaded: true,
            isCurrentTrack: isCurrent,
            isPlaying: isCurrent && player.isActivelyPlaying,
            optionsMenuModel: menu,
            onPhoneOptionsFallback: phoneOptions(menu),
            accessibilityId: "collection_download_track_\(download.reciterId)_\(download.surahNumber)"
        ) {
            let track = AudioTrack(
                id: "dl-\(download.id)",
                source: .main,
                title: surahName,
                subtitle: reciterName,
                artist: reciterName,
                artworkUrl: reciter?.imageUrl,
                url: fileURL.absoluteString,
                surah: download.surahNumber,
                localPath: fileURL.path,
                reciterId: download.reciterId,
                rewayahId: DownloadRowPlayback.rewayahId(of: download, reciter: reciter)
            )
            player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true, allowAutoResume: false)
        }
        .modifier(
            DownloadRemovalDialog(
                target: .surah(downloadId: download.id),
                prompt: removal,
                engine: engine
            ) {
                _ = collectionStore.deleteDownloadedSurah(
                    reciterId: download.reciterId,
                    rewayatId: download.rewayatId,
                    surahNumber: download.surahNumber
                )
            }
        )
    }

    private func buildDownloadTrackOptionsMenu(
        download: DownloadedSurahModel,
        reciter: CatalogReciter?,
        surahName: String,
        reciterName: String,
        fileURL: URL,
        isLoved: Bool,
        onPlay: @escaping () -> Void,
        onAddToCollection: @escaping () -> Void,
        onRemove: @escaping () -> Void
    ) -> OptionsMenuModel {
        let track = AudioTrack(
            id: "dl-\(download.id)",
            source: .main,
            title: surahName,
            subtitle: reciterName,
            artist: reciterName,
            url: fileURL.absoluteString,
            surah: download.surahNumber,
            localPath: fileURL.path,
            reciterId: download.reciterId,
            rewayahId: DownloadRowPlayback.rewayahId(of: download, reciter: reciter)
        )

        return CollectionOptionsPayload(
            title: surahName,
            subtitle: reciterName,
            options: [
                CollectionOptionItem(
                    id: "play",
                    label: CollectionCategoryKind.t(engine, "sheets:options.playNow", fallback: "Play Now"),
                    systemImage: "play"
                ) {
                    onPlay()
                },
                CollectionOptionItem(
                    id: "love",
                    label: isLoved
                        ? CollectionCategoryKind.t(engine, "sheets:options.removeFromLoved", fallback: "Remove from Loved")
                        : CollectionCategoryKind.t(engine, "sheets:options.addToLoved", fallback: "Add to Loved"),
                    systemImage: isLoved ? "heart.fill" : "heart"
                ) {
                    _ = collectionStore.toggleLovedRecitation(
                        surahNumber: download.surahNumber,
                        reciterId: download.reciterId,
                        rewayatId: download.rewayatId.isEmpty ? nil : download.rewayatId
                    )
                },
                CollectionOptionItem(
                    id: "queue",
                    label: CollectionCategoryKind.t(engine, "sheets:options.addToQueue", fallback: "Add to Queue"),
                    systemImage: "text.badge.plus"
                ) {
                    player.addToQueue([track], source: .main)
                },
                CollectionOptionItem(
                    id: "collection",
                    label: CollectionCategoryKind.t(engine, "sheets:options.addToCollection", fallback: "Add to Collection"),
                    systemImage: "plus.circle"
                ) {
                    onAddToCollection()
                },
                CollectionOptionItem(
                    id: "surah_info",
                    label: CollectionCategoryKind.t(engine, "sheets:options.learnAboutSurah", fallback: "Learn About Surah"),
                    systemImage: "info.circle"
                ) {
                    if let meta = try? engine.surah(number: download.surahNumber) {
                        if let sheetCoordinator {
                            sheetCoordinator.present(
                                .surahOptions(
                                    model: OptionsMenuModel(title: meta.name, entries: [], onSelect: { _ in }),
                                    surahInfo: meta,
                                    showInfoInitially: true
                                ),
                                replaceActive: true
                            )
                        } else {
                            surahInfoTarget = meta
                        }
                    }
                },
                CollectionOptionItem(
                    id: "remove",
                    label: CollectionCategoryKind.t(engine, "sheets:downloadOptions.removeTitle", fallback: "Remove Download"),
                    systemImage: "trash",
                    isDestructive: true
                ) {
                    onRemove()
                },
            ]
        ).buildMenuModel()
    }

    private func playAllDownloads() {
        let queue = collectionStore.buildDownloadsPlayAllQueue()
        let tracks = queue.map { collectionStore.audioTrack(for: $0) }
        guard !tracks.isEmpty else { return }
        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true, allowAutoResume: false)
    }

    private func shuffleAllDownloads() {
        let queue = collectionStore.buildDownloadsShuffleQueue(reciterId: nil)
        let tracks = queue.map { collectionStore.audioTrack(for: $0) }
        guard !tracks.isEmpty else { return }
        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true, allowAutoResume: false)
    }
}

// MARK: - Reciter Downloads Detail Screen (`app/(tabs)/(c.collection)/collection/reciter-downloads/[reciterId].tsx`)

public struct ReciterDownloadsDetailView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.collectionListBottomPadding) private var listBottomPadding

    public let reciterId: String
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var removal = DownloadRemovalPrompt()
    @State private var playlistPickerTrack: PlaylistTrackItem?
    @State private var surahInfoTarget: SurahMeta?
    @State private var scrollTitle = CollectionScrollTitleState()

    public init(
        reciterId: String,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenVerse: ((VerseKey) -> Void)? = nil
    ) {
        self.reciterId = reciterId
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onOpenVerse = onOpenVerse
    }

    private var reciter: CatalogReciter? {
        try? engine.reciter(id: reciterId)
    }

    private var reciterDisplayName: String {
        (try? engine.reciterDisplayName(reciterId: reciterId, arabic: language == .ar))
            ?? reciter?.name
            ?? reciterId
    }

    /// Runs a query, so the body reads it once.
    private var sortedDownloads: [DownloadedSurahModel] {
        // The engine sorts and filters; this read makes the screen follow downloads that finish or go.
        _ = collectionStore.downloadedSurahs
        return collectionStore.downloadsForReciterSorted(reciterId)
    }

    private func phoneOptions(_ menu: OptionsMenuModel) -> (() -> Void)? {
        guard let sheetCoordinator else { return nil }
        return { removal.presentOptions(menu, on: sheetCoordinator) }
    }

    private func headerOptionsModel(downloadCount: Int) -> OptionsMenuModel {
        CollectionOptionsPayload(
            title: reciterDisplayName,
            subtitle: collectionDownloadedSurahsLabel(
                count: downloadCount,
                engine: engine,
                language: language
            ),
            options: [
                CollectionOptionItem(
                    id: "remove_all",
                    label: CollectionCategoryKind.t(
                        engine,
                        "collection:downloadsScreen.removeAll",
                        fallback: "Remove All Downloads",
                        arFallback: "إزالة كل التنزيلات",
                        language: language
                    ),
                    systemImage: "trash",
                    isDestructive: true
                ) {
                    removal.request(.reciter(id: reciterId))
                },
            ]
        ).buildMenuModel()
    }

    public var body: some View {
        let downloads = sortedDownloads
        ScrollView(.vertical, showsIndicators: false) {
            CollectionMaxWidthContainer {
                VStack(spacing: 0) {
                    identityHeader(downloadCount: downloads.count)
                    actionButtons(downloadCount: downloads.count)

                    LazyVStack(spacing: 0) {
                        ForEach(downloads) { download in
                            downloadRow(download)
                        }
                    }
                }
                .padding(.bottom, listBottomPadding)
                .collectionScrollTitleContent(scrollTitle)
            }
        }
        .background(theme.background.ignoresSafeArea())
        .collectionScrollTitleBar(reciterDisplayName, hasContent: !downloads.isEmpty, state: scrollTitle)
        .sheet(item: sheetCoordinator == nil ? $playlistPickerTrack : Binding<PlaylistTrackItem?>.constant(nil)) { track in
            SelectPlaylistSheetView(
                engine: engine,
                collectionStore: collectionStore,
                track: track
            )
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .sheet(item: sheetCoordinator == nil ? $surahInfoTarget : Binding<SurahMeta?>.constant(nil)) { surah in
            CollectionSurahInfoSheetView(surah: surah, onOpenInMushaf: onOpenVerse)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reciter_downloads_detail_screen_\(reciterId)")
    }

    /// `ReciterDownloadsHeader.tsx`: 80x80 r6 tappable portrait + title + subtitle.
    private func identityHeader(downloadCount: Int) -> some View {
        VStack(spacing: 0) {
            if let reciter {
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
                    headerIdentityBlock
                }
                .buttonStyle(.plain)
            } else {
                headerIdentityBlock
            }

            Text(
                collectionDownloadedSurahsLabel(
                    count: downloadCount,
                    engine: engine,
                    language: language
                )
            )
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                .foregroundStyle(theme.text)
                .padding(.bottom, BayaanScale.ms(8))
        }
        .padding(.top, BayaanScale.ms(16))
        .padding(.bottom, BayaanScale.ms(10))
        .padding(.horizontal, BayaanScale.ms(20))
    }

    /// Options / Play / Shuffle.
    private func actionButtons(downloadCount: Int) -> some View {
        let menu = headerOptionsModel(downloadCount: downloadCount)
        return HStack(spacing: BayaanScale.ms(16)) {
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
                accessibilityIdentifier: "reciter_downloads_detail_options",
                onPhoneFallback: phoneOptions(menu)
            ) {
                Image(systemName: "ellipsis")
                    .font(.system(size: BayaanScale.ms(18), weight: .semibold))
                    .foregroundStyle(theme.text)
                    .frame(width: BayaanScale.ms(42), height: BayaanScale.ms(42))
                    .background(
                        theme.textSecondary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    )
            }
            .modifier(
                DownloadRemovalDialog(
                    target: .reciter(id: reciterId),
                    prompt: removal,
                    engine: engine,
                    reciterName: reciterDisplayName
                ) {
                    _ = collectionStore.deleteReciterDownloads(reciterId: reciterId)
                    dismiss()
                }
            )

            Button {
                let queue = collectionStore.buildReciterDownloadsPlayAllQueue(reciterId: reciterId)
                let tracks = queue.map { collectionStore.audioTrack(for: $0) }
                if !tracks.isEmpty {
                    player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true, allowAutoResume: false)
                }
            } label: {
                BayaanIconView(.play, size: BayaanScale.ms(16), color: theme.background)
                    .padding(.leading, BayaanScale.ms(3))
                    .frame(width: BayaanScale.ms(42), height: BayaanScale.ms(42))
                    .background(
                        theme.text,
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    )
            }
            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.94))
            .disabled(downloadCount == 0)
            .opacity(downloadCount == 0 ? 0.4 : 1.0)
            .accessibilityLabel(CollectionCategoryKind.t(
                engine,
                "collection:downloadsScreen.playAll",
                fallback: "Play All",
                arFallback: "تشغيل الكل",
                language: language
            ))
            .accessibilityIdentifier("reciter_downloads_play_all")

            Button {
                let queue = collectionStore.buildDownloadsShuffleQueue(reciterId: reciterId)
                let tracks = queue.map { collectionStore.audioTrack(for: $0) }
                if !tracks.isEmpty {
                    player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true, allowAutoResume: false)
                }
            } label: {
                BayaanIconView(.shuffle, size: BayaanScale.ms(20), color: theme.text)
                    .frame(width: BayaanScale.ms(42), height: BayaanScale.ms(42))
                    .background(
                        theme.textSecondary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    )
            }
            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.94))
            .disabled(downloadCount == 0)
            .opacity(downloadCount == 0 ? 0.4 : 1.0)
            .accessibilityLabel(CollectionCategoryKind.t(
                engine,
                "common:actions.shuffle",
                fallback: "Shuffle",
                arFallback: "تشغيل عشوائي",
                language: language
            ))
            .accessibilityIdentifier("reciter_downloads_shuffle")
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(.top, BayaanScale.ms(4))
        .padding(.bottom, BayaanScale.ms(12))
    }

    private var headerIdentityBlock: some View {
        VStack(spacing: 0) {
            CollectionReciterImageView(
                reciterId: reciterId,
                slug: reciter?.slug,
                name: reciterDisplayName,
                imageUrl: reciter?.imageUrl,
                size: BayaanScale.ms(80),
                cornerRadius: BayaanScale.ms(6),
                placeholderIconSize: BayaanScale.ms(28)
            )
            .padding(.bottom, BayaanScale.ms(12))

            Text(reciterDisplayName)
                .bayaanTextStyle(size: BayaanScale.ms(17), weight: .bold, language: language, tracking: -0.3)
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
                .padding(.bottom, BayaanScale.ms(8))
        }
    }

    private func downloadRow(_ download: DownloadedSurahModel) -> some View {
        let surah = try? engine.surah(number: download.surahNumber)
        let surahName = language == .ar ? (surah?.nameArabic ?? "سورة \(download.surahNumber)") : (surah?.name ?? "Surah \(download.surahNumber)")
        let rewayat = reciter?.rewayat.first(where: { $0.id == download.rewayatId })
        let rewayatLabel = rewayat.map {
            collectionRewayatRowLabel($0, engine: engine, language: language)
        }
        let fileURL = collectionStore.documentsDirectory.appendingPathComponent(
            URL(fileURLWithPath: download.localPath).lastPathComponent
        )
        // The engine answers below; this read makes the row follow changes to Loved.
        _ = collectionStore.lovedTracks
        let isLoved = collectionStore.isLovedRecitation(
            surahNumber: download.surahNumber,
            reciterId: download.reciterId,
            rewayatId: download.rewayatId.isEmpty ? nil : download.rewayatId
        )
        let isCurrent = DownloadRowPlayback.isCurrent(
            download,
            track: player.currentTrackSummary,
            firstRewayatId: reciter?.rewayat.first?.id
        )

        let playFromHere: () -> Void = {
            let queue = collectionStore.buildReciterDownloadsQueueFromTrack(
                reciterId: reciterId,
                surahNumber: download.surahNumber,
                rewayatId: download.rewayatId
            )
            let tracks = queue.map { collectionStore.audioTrack(for: $0) }
            if !tracks.isEmpty {
                player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true, allowAutoResume: false)
            }
        }

        let menu = CollectionOptionsPayload(
            title: surahName,
            subtitle: reciterDisplayName,
            options: [
                CollectionOptionItem(
                    id: "play",
                    label: CollectionCategoryKind.t(engine, "sheets:options.playNow", fallback: "Play Now"),
                    systemImage: "play"
                ) {
                    playFromHere()
                },
                CollectionOptionItem(
                    id: "love",
                    label: isLoved
                        ? CollectionCategoryKind.t(engine, "sheets:options.removeFromLoved", fallback: "Remove from Loved")
                        : CollectionCategoryKind.t(engine, "sheets:options.addToLoved", fallback: "Add to Loved"),
                    systemImage: isLoved ? "heart.fill" : "heart"
                ) {
                    _ = collectionStore.toggleLovedRecitation(
                        surahNumber: download.surahNumber,
                        reciterId: download.reciterId,
                        rewayatId: download.rewayatId.isEmpty ? nil : download.rewayatId
                    )
                },
                CollectionOptionItem(
                    id: "queue",
                    label: CollectionCategoryKind.t(engine, "sheets:options.addToQueue", fallback: "Add to Queue"),
                    systemImage: "text.badge.plus"
                ) {
                    let t = AudioTrack(
                        id: "dl-\(download.id)",
                        source: .main,
                        title: surahName,
                        subtitle: reciterDisplayName,
                        artist: reciterDisplayName,
                        url: fileURL.absoluteString,
                        surah: download.surahNumber,
                        localPath: fileURL.path,
                        reciterId: download.reciterId,
                        rewayahId: DownloadRowPlayback.rewayahId(of: download, reciter: reciter)
                    )
                    player.addToQueue([t], source: .main)
                },
                CollectionOptionItem(
                    id: "collection",
                    label: CollectionCategoryKind.t(engine, "sheets:options.addToCollection", fallback: "Add to Collection"),
                    systemImage: "plus.circle"
                ) {
                    let item = PlaylistTrackItem(
                        surahId: download.surahNumber,
                        surahName: surahName,
                        reciterId: download.reciterId,
                        reciterName: reciterDisplayName,
                        rewayahId: download.rewayatId,
                        audioUrl: fileURL.absoluteString
                    )
                    if let sheetCoordinator {
                        sheetCoordinator.present(.selectPlaylist(track: item), replaceActive: true)
                    } else {
                        playlistPickerTrack = item
                    }
                },
                CollectionOptionItem(
                    id: "surah_info",
                    label: CollectionCategoryKind.t(engine, "sheets:options.learnAboutSurah", fallback: "Learn About Surah"),
                    systemImage: "info.circle"
                ) {
                    if let meta = try? engine.surah(number: download.surahNumber) {
                        if let sheetCoordinator {
                            sheetCoordinator.present(
                                .surahOptions(
                                    model: OptionsMenuModel(title: meta.name, entries: [], onSelect: { _ in }),
                                    surahInfo: meta,
                                    showInfoInitially: true
                                ),
                                replaceActive: true
                            )
                        } else {
                            surahInfoTarget = meta
                        }
                    }
                },
                CollectionOptionItem(
                    id: "remove",
                    label: CollectionCategoryKind.t(engine, "sheets:downloadOptions.removeTitle", fallback: "Remove Download"),
                    systemImage: "trash",
                    isDestructive: true
                ) {
                    removal.request(.surah(downloadId: download.id))
                },
            ]
        ).buildMenuModel()

        return CollectionTrackRow(
            surahId: download.surahNumber,
            surahName: surahName,
            reciterId: download.reciterId,
            reciterSlug: reciter?.slug,
            reciterName: reciterDisplayName,
            reciterImageUrl: reciter?.imageUrl,
            rewayatLabel: rewayatLabel,
            isDownloaded: true,
            isCurrentTrack: isCurrent,
            isPlaying: isCurrent && player.isActivelyPlaying,
            optionsMenuModel: menu,
            onPhoneOptionsFallback: phoneOptions(menu),
            accessibilityId: "reciter_download_row_\(download.surahNumber)",
            onPress: playFromHere
        )
        .modifier(
            DownloadRemovalDialog(
                target: .surah(downloadId: download.id),
                prompt: removal,
                engine: engine
            ) {
                _ = collectionStore.deleteDownloadedSurah(
                    reciterId: download.reciterId,
                    rewayatId: download.rewayatId,
                    surahNumber: download.surahNumber
                )
                if sortedDownloads.isEmpty {
                    dismiss()
                }
            }
        )
    }
}
