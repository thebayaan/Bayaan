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

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var showRemoveAllConfirm: Bool = false
    @State private var pendingRemoveReciterId: String?
    @State private var pendingRemoveDownload: DownloadedSurahModel?
    @State private var playlistPickerTrack: PlaylistTrackItem?
    @State private var surahInfoTarget: SurahMeta?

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

    private var activeTransferTasks: [DownloadStatusModel] {
        downloadExecutor.tasks.values
            .filter { $0.kind == .surahAudio && $0.state != .completed && $0.state != .cancelled }
            .sorted { $0.taskId < $1.taskId }
    }

    private var totalDownloadedCount: Int {
        collectionStore.downloadedSurahs.count
    }

    private var pendingRemoveReciterDisplayName: String {
        guard let rid = pendingRemoveReciterId else { return "" }
        let reciter = try? engine.reciter(id: rid)
        return (try? engine.reciterDisplayName(reciterId: rid, arabic: language == .ar))
            ?? reciter?.name
            ?? rid
    }

    private func localizedTransferState(_ state: DownloadTaskState) -> String {
        switch state {
        case .pending:
            return CollectionCategoryKind.t(engine, "common:status.loading", fallback: "Loading…", arFallback: "جارٍ التحميل…", language: language)
        case .downloading:
            return CollectionCategoryKind.t(engine, "common:status.downloading", fallback: "Downloading…", arFallback: "جارٍ التنزيل…", language: language)
        case .paused:
            return CollectionCategoryKind.t(engine, "common:actions.pause", fallback: "Pause", arFallback: "إيقاف مؤقت", language: language)
        case .verifying:
            return CollectionCategoryKind.t(engine, "common:status.loading", fallback: "Loading…", arFallback: "جارٍ التحميل…", language: language)
        case .completed:
            return CollectionCategoryKind.t(engine, "common:status.downloaded", fallback: "Downloaded", arFallback: "تم التنزيل", language: language)
        case .failed:
            return CollectionCategoryKind.t(engine, "sheets:playlistContext.failedTitle", fallback: "Download Failed", arFallback: "فشل التنزيل", language: language)
        case .cancelled:
            return CollectionCategoryKind.t(engine, "common:actions.cancel", fallback: "Cancel", arFallback: "إلغاء", language: language)
        }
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
                    showRemoveAllConfirm = true
                },
            ]
        ).buildMenuModel()
    }

    public var body: some View {
        Group {
            if totalDownloadedCount == 0 && activeTransferTasks.isEmpty {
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
                            // Centered Hero Icon + Play / Shuffle / Options (STRICTLY NO storage bar!)
                            CollectionHeroHeader(
                                title: titleText,
                                subtitle: collectionDownloadedSurahsLabel(
                                    count: totalDownloadedCount,
                                    engine: engine,
                                    language: language
                                ),
                                optionsMenuModel: totalDownloadedCount > 0 ? headerOptionsModel : nil,
                                onPhoneOptionsFallback: sheetCoordinator != nil && totalDownloadedCount > 0
                                    ? { sheetCoordinator?.present(.downloadOptions(model: headerOptionsModel)) }
                                    : nil,
                                onPlayAll: { playAllDownloads() },
                                onShuffle: { shuffleAllDownloads() },
                                actionsDisabled: totalDownloadedCount == 0
                            ) {
                                BayaanIconView(.download, size: BayaanScale.ms(30), color: theme.text)
                            }

                            // Active in-flight download tasks from `BayaanDownloadExecutor`
                            if !activeTransferTasks.isEmpty {
                                activeTransfersSection
                            }

                            // Grouped rows from Rust `engine.groupDownloadsForView()`:
                            // - >=2 downloads for reciter -> `ReciterDownloadsListItemView` (drill-in)
                            // - 1 download for reciter -> `CollectionTrackRow` (`TrackItem`)
                            LazyVStack(spacing: 0) {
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
                        .padding(.bottom, 108)
                    }
                }
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(titleText)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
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
        .confirmationDialog(
            CollectionCategoryKind.t(
                engine,
                "collection:downloadsScreen.removeAllTitle",
                fallback: "Remove All Downloads?",
                arFallback: "إزالة كل التنزيلات؟",
                language: language
            ),
            isPresented: $showRemoveAllConfirm,
            titleVisibility: .visible
        ) {
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "collection:downloadsScreen.removeAll",
                    fallback: "Remove All Downloads",
                    arFallback: "إزالة كل التنزيلات",
                    language: language
                ),
                role: .destructive
            ) {
                for task in activeTransferTasks {
                    downloadExecutor.cancel(taskId: task.taskId)
                }
                _ = collectionStore.deleteAllDownloads()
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
                CollectionCategoryKind.t(
                    engine,
                    "collection:downloadsScreen.removeAllConfirm",
                    fallback: "This deletes every downloaded surah from this device. You can download them again later.",
                    arFallback: "سيؤدي هذا إلى حذف جميع السور المنزّلة من هذا الجهاز. يمكنك تنزيلها مرة أخرى لاحقًا.",
                    language: language
                )
            )
        }
        .confirmationDialog(
            CollectionCategoryKind.t(
                engine,
                "collection:downloadsScreen.removeAllTitle",
                fallback: "Remove All Downloads?",
                arFallback: "إزالة كل التنزيلات؟",
                language: language
            ),
            isPresented: Binding(
                get: { pendingRemoveReciterId != nil },
                set: { if !$0 { pendingRemoveReciterId = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "collection:downloadsScreen.removeAll",
                    fallback: "Remove All Downloads",
                    arFallback: "إزالة كل التنزيلات",
                    language: language
                ),
                role: .destructive
            ) {
                if let rid = pendingRemoveReciterId {
                    _ = collectionStore.deleteReciterDownloads(reciterId: rid)
                }
                pendingRemoveReciterId = nil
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
            ) { pendingRemoveReciterId = nil }
        } message: {
            Text(
                CollectionCategoryKind.tWith(
                    engine,
                    "collection:downloadsScreen.removeReciterConfirm",
                    params: [TranslationParam(key: "reciter", value: pendingRemoveReciterDisplayName)],
                    fallback: "This deletes every downloaded surah by {{reciter}} from this device. You can download them again later.",
                    arFallback: "سيؤدي هذا إلى حذف جميع السور المنزّلة للقارئ {{reciter}} من هذا الجهاز. يمكنك تنزيلها مرة أخرى لاحقًا.",
                    language: language
                )
            )
        }
        .confirmationDialog(
            CollectionCategoryKind.t(
                engine,
                "sheets:downloadOptions.removeTitle",
                fallback: "Remove Download",
                arFallback: "حذف التنزيل",
                language: language
            ),
            isPresented: Binding(
                get: { pendingRemoveDownload != nil },
                set: { if !$0 { pendingRemoveDownload = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "common:actions.remove",
                    fallback: "Remove",
                    arFallback: "إزالة",
                    language: language
                ),
                role: .destructive
            ) {
                if let dl = pendingRemoveDownload {
                    _ = collectionStore.deleteDownloadedSurah(
                        reciterId: dl.reciterId,
                        rewayatId: dl.rewayatId,
                        surahNumber: dl.surahNumber
                    )
                }
                pendingRemoveDownload = nil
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
            ) { pendingRemoveDownload = nil }
        } message: {
            Text(
                CollectionCategoryKind.t(
                    engine,
                    "sheets:downloadOptions.removeMessage",
                    fallback: "Are you sure you want to remove this download?",
                    arFallback: "هل أنت متأكد من حذف هذا التنزيل؟",
                    language: language
                )
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_downloads_screen")
    }

    // MARK: - Active Transfers Section

    private var activeTransfersSection: some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
            Text(
                CollectionCategoryKind.t(
                    engine,
                    "common:status.downloading",
                    fallback: "Downloading…",
                    arFallback: "جارٍ التنزيل…",
                    language: language
                )
            )
                .bayaanTextStyle(size: BayaanScale.ms(11), weight: .semibold, language: language, tracking: 0.8)
                .foregroundStyle(theme.textSecondary)
                .padding(.horizontal, BayaanScale.ms(18))
                .padding(.top, BayaanScale.ms(8))

            ForEach(activeTransferTasks, id: \.taskId) { task in
                let fraction: Double = {
                    guard let total = task.bytesTotal, total > 0 else { return 0 }
                    return min(1.0, max(0.0, Double(task.bytesDone) / Double(total)))
                }()
                let percentText = CollectionCategoryKind.tWith(
                    engine,
                    "sheets:percent",
                    params: [TranslationParam(key: "value", value: "\(Int((fraction * 100).rounded()))")],
                    fallback: "{{value}}%",
                    arFallback: "{{value}}٪",
                    language: language
                )
                HStack(spacing: BayaanScale.ms(12)) {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                        Text(URL(fileURLWithPath: task.finalPath).lastPathComponent)
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)

                        ProgressView(value: fraction)
                            .tint(theme.text)

                        Text("\(localizedTransferState(task.state)) · \(percentText)")
                            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                    }

                    HStack(spacing: BayaanScale.ms(8)) {
                        if task.state == .downloading {
                            Button {
                                downloadExecutor.pause(taskId: task.taskId)
                            } label: {
                                Image(systemName: "pause.circle")
                                    .font(.system(size: BayaanScale.ms(20)))
                                    .foregroundStyle(theme.text)
                            }
                            .buttonStyle(.plain)
                        } else if task.state == .paused || task.state == .failed {
                            Button {
                                downloadExecutor.resume(taskId: task.taskId)
                            } label: {
                                Image(systemName: "arrow.clockwise.circle")
                                    .font(.system(size: BayaanScale.ms(20)))
                                    .foregroundStyle(theme.text)
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            downloadExecutor.cancel(taskId: task.taskId)
                        } label: {
                            Image(systemName: "xmark.circle")
                                .font(.system(size: BayaanScale.ms(20)))
                                .foregroundStyle(theme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, BayaanScale.ms(14))
                .padding(.vertical, BayaanScale.ms(10))
                .background(
                    theme.text.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
                .padding(.horizontal, BayaanScale.ms(16))
            }
        }
        .padding(.bottom, BayaanScale.ms(12))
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
                        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true)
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
                    pendingRemoveReciterId = group.reciterId
                },
            ]
        ).buildMenuModel()

        return HStack(spacing: 0) {
            NavigationLink {
                ReciterDownloadsDetailView(
                    reciterId: group.reciterId,
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    onOpenVerse: onOpenVerse
                )
            } label: {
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
            .buttonStyle(.plain)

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
                onPhoneFallback: sheetCoordinator != nil
                    ? { sheetCoordinator?.present(.downloadOptions(model: groupMenu)) }
                    : nil
            ) {
                Image(systemName: "ellipsis")
                    .font(.system(size: BayaanScale.ms(16), weight: .medium))
                    .foregroundStyle(theme.text)
                    .frame(width: BayaanScale.ms(44), height: BayaanScale.ms(50))
                    .contentShape(Rectangle())
            }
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
        let rewayatLabel = rewayat.map { rw in
            let rewName = collectionRewayahEntryDisplayName(
                slug: rw.slug,
                rawFallback: rw.displayName,
                engine: engine,
                language: language
            )
            let styleName = collectionRecitationStyleDisplayName(rw.rawStyle, engine: engine, language: language)
            return "\(rewName) • \(styleName)"
        }
        let isLoved = collectionStore.isLovedRecitation(
            surahNumber: download.surahNumber,
            reciterId: download.reciterId,
            rewayatId: download.rewayatId.isEmpty ? nil : download.rewayatId
        )
        let fileURL = collectionStore.documentsDirectory.appendingPathComponent(
            URL(fileURLWithPath: download.localPath).lastPathComponent
        )
        let isCurrent = player.currentTrackSummary?.surah == download.surahNumber
            && player.currentTrackSummary?.reciterId == download.reciterId

        let menu = buildDownloadTrackOptionsMenu(
            download: download,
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
                    rewayahId: download.rewayatId.isEmpty ? nil : download.rewayatId
                )
                player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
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
                pendingRemoveDownload = download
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
            optionsMenuModel: menu,
            onPhoneOptionsFallback: sheetCoordinator != nil
                ? { sheetCoordinator?.present(.downloadOptions(model: menu)) }
                : nil,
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
                rewayahId: download.rewayatId.isEmpty ? nil : download.rewayatId
            )
            player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
        }
    }

    private func buildDownloadTrackOptionsMenu(
        download: DownloadedSurahModel,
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
            rewayahId: download.rewayatId.isEmpty ? nil : download.rewayatId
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
        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true)
    }

    private func shuffleAllDownloads() {
        let queue = collectionStore.buildDownloadsShuffleQueue(reciterId: nil)
        let tracks = queue.map { collectionStore.audioTrack(for: $0) }
        guard !tracks.isEmpty else { return }
        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true)
    }
}

// MARK: - Reciter Downloads Detail Screen (`app/(tabs)/(c.collection)/collection/reciter-downloads/[reciterId].tsx`)

public struct ReciterDownloadsDetailView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let reciterId: String
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var showRemoveAllConfirm: Bool = false
    @State private var pendingRemoveDownload: DownloadedSurahModel?
    @State private var playlistPickerTrack: PlaylistTrackItem?
    @State private var surahInfoTarget: SurahMeta?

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

    private var sortedDownloads: [DownloadedSurahModel] {
        collectionStore.downloadsForReciterSorted(reciterId)
    }

    private var headerOptionsModel: OptionsMenuModel {
        CollectionOptionsPayload(
            title: reciterDisplayName,
            subtitle: collectionDownloadedSurahsLabel(
                count: sortedDownloads.count,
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
                    showRemoveAllConfirm = true
                },
            ]
        ).buildMenuModel()
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            CollectionMaxWidthContainer {
                VStack(spacing: 0) {
                    // Exact `ReciterDownloadsHeader.tsx`: 80x80 r6 tappable portrait + title + subtitle + action buttons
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
                                count: sortedDownloads.count,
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

                    // Action Buttons (Options / Play / Shuffle)
                    HStack(spacing: BayaanScale.ms(16)) {
                        OptionsMenuView(
                            model: headerOptionsModel,
                            trigger: .tap,
                            accessibilityLabel: CollectionCategoryKind.t(
                                engine,
                                "home:surahItem.moreOptions",
                                fallback: "More options",
                                arFallback: "خيارات إضافية",
                                language: language
                            ),
                            accessibilityIdentifier: "reciter_downloads_detail_options",
                            onPhoneFallback: sheetCoordinator != nil
                                ? { sheetCoordinator?.present(.downloadOptions(model: headerOptionsModel)) }
                                : nil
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

                        Button {
                            let queue = collectionStore.buildReciterDownloadsPlayAllQueue(reciterId: reciterId)
                            let tracks = queue.map { collectionStore.audioTrack(for: $0) }
                            if !tracks.isEmpty {
                                player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true)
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
                        .disabled(sortedDownloads.isEmpty)
                        .opacity(sortedDownloads.isEmpty ? 0.4 : 1.0)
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
                                player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true)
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
                        .disabled(sortedDownloads.isEmpty)
                        .opacity(sortedDownloads.isEmpty ? 0.4 : 1.0)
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

                    LazyVStack(spacing: 0) {
                        ForEach(sortedDownloads) { download in
                            downloadRow(download)
                        }
                    }
                }
                .padding(.bottom, 108)
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(reciterDisplayName)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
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
        .confirmationDialog(
            CollectionCategoryKind.t(
                engine,
                "collection:downloadsScreen.removeAllTitle",
                fallback: "Remove All Downloads?",
                arFallback: "إزالة كل التنزيلات؟",
                language: language
            ),
            isPresented: $showRemoveAllConfirm,
            titleVisibility: .visible
        ) {
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "collection:downloadsScreen.removeAll",
                    fallback: "Remove All Downloads",
                    arFallback: "إزالة كل التنزيلات",
                    language: language
                ),
                role: .destructive
            ) {
                _ = collectionStore.deleteReciterDownloads(reciterId: reciterId)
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
                    "collection:downloadsScreen.removeReciterConfirm",
                    params: [TranslationParam(key: "reciter", value: reciterDisplayName)],
                    fallback: "This deletes every downloaded surah by {{reciter}} from this device. You can download them again later.",
                    arFallback: "سيؤدي هذا إلى حذف جميع السور المنزّلة للقارئ {{reciter}} من هذا الجهاز. يمكنك تنزيلها مرة أخرى لاحقًا.",
                    language: language
                )
            )
        }
        .confirmationDialog(
            CollectionCategoryKind.t(
                engine,
                "sheets:downloadOptions.removeTitle",
                fallback: "Remove Download",
                arFallback: "حذف التنزيل",
                language: language
            ),
            isPresented: Binding(
                get: { pendingRemoveDownload != nil },
                set: { if !$0 { pendingRemoveDownload = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "common:actions.remove",
                    fallback: "Remove",
                    arFallback: "إزالة",
                    language: language
                ),
                role: .destructive
            ) {
                if let dl = pendingRemoveDownload {
                    _ = collectionStore.deleteDownloadedSurah(
                        reciterId: dl.reciterId,
                        rewayatId: dl.rewayatId,
                        surahNumber: dl.surahNumber
                    )
                }
                pendingRemoveDownload = nil
                if sortedDownloads.isEmpty {
                    dismiss()
                }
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
            ) { pendingRemoveDownload = nil }
        } message: {
            Text(
                CollectionCategoryKind.t(
                    engine,
                    "sheets:downloadOptions.removeMessage",
                    fallback: "Are you sure you want to remove this download?",
                    arFallback: "هل أنت متأكد من حذف هذا التنزيل؟",
                    language: language
                )
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reciter_downloads_detail_screen_\(reciterId)")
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
        let rewayatLabel = rewayat.map { rw in
            let rewName = collectionRewayahEntryDisplayName(
                slug: rw.slug,
                rawFallback: rw.displayName,
                engine: engine,
                language: language
            )
            let styleName = collectionRecitationStyleDisplayName(rw.rawStyle, engine: engine, language: language)
            return "\(rewName) • \(styleName)"
        }
        let fileURL = collectionStore.documentsDirectory.appendingPathComponent(
            URL(fileURLWithPath: download.localPath).lastPathComponent
        )
        let isLoved = collectionStore.isLovedRecitation(
            surahNumber: download.surahNumber,
            reciterId: download.reciterId,
            rewayatId: download.rewayatId.isEmpty ? nil : download.rewayatId
        )
        let isCurrent = player.currentTrackSummary?.surah == download.surahNumber
            && player.currentTrackSummary?.reciterId == download.reciterId

        let playFromHere: () -> Void = {
            let queue = collectionStore.buildReciterDownloadsQueueFromTrack(
                reciterId: reciterId,
                surahNumber: download.surahNumber,
                rewayatId: download.rewayatId
            )
            let tracks = queue.map { collectionStore.audioTrack(for: $0) }
            if !tracks.isEmpty {
                player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true)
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
                        rewayahId: download.rewayatId.isEmpty ? nil : download.rewayatId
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
                    pendingRemoveDownload = download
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
            optionsMenuModel: menu,
            onPhoneOptionsFallback: sheetCoordinator != nil
                ? { sheetCoordinator?.present(.downloadOptions(model: menu)) }
                : nil,
            accessibilityId: "reciter_download_row_\(download.surahNumber)",
            onPress: playFromHere
        )
    }
}
