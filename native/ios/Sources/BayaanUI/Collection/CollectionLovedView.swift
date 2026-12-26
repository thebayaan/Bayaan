import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - 8. Loved Surahs Screen (`app/(tabs)/(c.collection)/collection/loved.tsx` + `LovedHeader.tsx`)

public struct CollectionLovedView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.collectionListBottomPadding) private var listBottomPadding

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var showUnloveAllConfirm: Bool = false
    @State private var scrollTitle = CollectionScrollTitleState()
    @State private var selectPlaylistTrack: PlaylistTrackItem?
    @State private var shareURLItem: String?
    @State private var navigateToReciter: CatalogReciter?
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
        CollectionCategoryKind.t(engine, "collection:collectionScreen.loved", fallback: "Loved")
    }

    private var headerOptionsModel: OptionsMenuModel {
        let recitations = collectionStore.downloadableLovedRecitations
        let downloadState = collectionStore.savedDownloads.state(
            of: .loved,
            recitations: recitations,
            executor: downloadExecutor
        )
        return CollectionOptionsPayload(
            title: titleText,
            subtitle: collectionSurahCountLabel(count: collectionStore.lovedTracks.count, engine: engine),
            options: [
                CollectionOptionItem(
                    id: "download_all",
                    label: downloadState.lovedLabel(engine: engine, language: language),
                    systemImage: downloadState.systemImage,
                    isDisabled: downloadState.isDownloadDisabled
                ) {
                    collectionStore.savedDownloads.start(
                        .loved,
                        recitations: recitations,
                        executor: downloadExecutor
                    )
                },
                CollectionOptionItem(
                    id: "unlove_all",
                    label: CollectionCategoryKind.t(engine, "collection:lovedScreen.unloveAll", fallback: "Unlove All Surahs"),
                    systemImage: "heart",
                    isDestructive: true
                ) {
                    showUnloveAllConfirm = true
                },
            ]
        ).buildMenuModel()
    }

    public var body: some View {
        // A stack, so `navigationDestination` survives the switch to the empty state: the pushed reciter
        // screen stays open when the last surah is unloved there.
        ZStack {
            if collectionStore.lovedTracks.isEmpty {
                CollectionMaxWidthContainer {
                    CollectionEmptyStateView(
                        title: CollectionCategoryKind.t(
                            engine,
                            "collection:collectionScreen.empty.loved",
                            fallback: "No loved surahs yet"
                        ),
                        subtitle: CollectionCategoryKind.t(
                            engine,
                            "collection:lovedScreen.emptySubtitle",
                            fallback: "Love surahs to see them here"
                        )
                    ) {
                        BayaanIconView(.heart, size: BayaanScale.ms(48), color: theme.textSecondary, filled: true)
                    }
                    .accessibilityIdentifier("collection_loved_empty")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
            } else {
                let listedTracks = collectionStore.listedLovedTracks
                let activeTasks = downloadExecutor.activeSurahTasks
                // Redraws the rows and the menu after a download is removed elsewhere.
                let _ = collectionStore.downloadedSurahs
                ScrollView(.vertical, showsIndicators: false) {
                    CollectionMaxWidthContainer {
                        VStack(spacing: 0) {
                            CollectionHeroHeader(
                                title: titleText,
                                subtitle: collectionSurahCountLabel(count: collectionStore.lovedTracks.count, engine: engine),
                                optionsMenuModel: headerOptionsModel,
                                onPlayAll: { playLovedQueue(listedTracks) },
                                onShuffle: { playLovedQueue(listedTracks.shuffled()) },
                                actionsDisabled: listedTracks.isEmpty
                            ) {
                                BayaanIconView(.heart, size: BayaanScale.ms(30), color: theme.text, filled: true)
                            }

                            LazyVStack(spacing: 0) {
                                ForEach(listedTracks) { track in
                                    lovedTrackRow(track, listedTracks: listedTracks, activeTasks: activeTasks)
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
        .collectionScrollTitleBar(titleText, hasContent: !collectionStore.lovedTracks.isEmpty, state: scrollTitle)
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
                "collection:lovedScreen.unloveAllTitle",
                fallback: "Unlove All Surahs?",
                arFallback: "إزالة كل السور المحبّبة؟",
                language: language
            ),
            isPresented: $showUnloveAllConfirm,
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
                collectionStore.clearAllLovedSurahs()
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
                    "collection:lovedScreen.unloveAllConfirm",
                    fallback: "This removes every surah from your Loved list. This can't be undone.",
                    arFallback: "سيؤدي هذا إلى إزالة جميع السور من قائمة المحبّبة. لا يمكن التراجع عن ذلك.",
                    language: language
                )
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_loved_screen")
        .modifier(downloadResultAlert)
    }

    private var downloadResultAlert: SavedDownloadResultModifier {
        SavedDownloadResultModifier(engine: engine, collectionStore: collectionStore) { $0 == .loved }
    }

    private func lovedTrackRow(
        _ track: LovedTrack,
        listedTracks: [LovedTrack],
        activeTasks: [DownloadStatusModel]
    ) -> some View {
        let shown = collectionStore.shownIds(
            surahId: track.surahId,
            reciterId: track.reciterId,
            uploadId: track.userRecitationId
        )
        let reciter = try? engine.reciter(id: shown.reciterId)
        let isUpload = track.userRecitationId != nil
        let uploadTitle = track.userRecitationId.flatMap {
            collectionStore.displayTitle(forUploadId: $0, language: language)
        }
        let surahMeta = try? engine.surah(number: shown.surahId)
        let stream = isUpload ? nil : reciter.flatMap {
            UserCollectionStore.playableStream(in: $0, rewayatId: track.rewayahId, surah: track.surahId)
        }
        let playableRewayahId = stream?.id ?? (track.rewayahId.isEmpty ? nil : track.rewayahId)
        let activeDownload = isUpload ? nil : activeTasks.surahTask(
            reciterId: track.reciterId,
            rewayatId: playableRewayahId,
            surah: track.surahId
        )
        let isDownloaded = !isUpload && downloadExecutor.localSurahAudioURLIfDownloaded(
            reciterId: track.reciterId,
            rewayatId: playableRewayahId,
            surah: track.surahId
        ) != nil
        let isCurrent: Bool = {
            if let uploadId = track.userRecitationId {
                return player.currentTrackSummary?.id == "upload-\(uploadId)"
            }
            return SavedRowPlayback.isCurrent(
                surah: track.surahId,
                reciterId: track.reciterId,
                rewayatId: playableRewayahId,
                reciter: reciter,
                track: player.currentTrackSummary
            )
        }()

        var options: [CollectionOptionItem] = [
            CollectionOptionItem(
                id: "unlove",
                label: CollectionCategoryKind.t(engine, "sheets:options.removeFromLoved", fallback: "Remove from Loved"),
                systemImage: "heart.fill",
                isDestructive: false
            ) {
                collectionStore.toggleLovedTrack(track)
            },
        ]
        if !isUpload && !track.reciterId.isEmpty {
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
                            reciterId: track.reciterId,
                            rewayatId: playableRewayahId,
                            surah: track.surahId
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
                guard let queued = collectionStore.audioTrack(for: track) else { return }
                player.addToQueue([queued], source: .main)
            }
        )
        options.append(
            CollectionOptionItem(
                id: "collection",
                label: CollectionCategoryKind.t(engine, "sheets:options.addToCollection", fallback: "Add to Collection"),
                systemImage: "plus.circle"
            ) {
                let item = PlaylistTrackItem(
                    surahId: track.surahId,
                    surahName: track.surahName,
                    reciterId: track.reciterId,
                    reciterName: track.reciterName,
                    rewayahId: playableRewayahId ?? "",
                    audioUrl: track.audioUrl,
                    userRecitationId: track.userRecitationId
                )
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
                        surahNum: track.surahId,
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

        let displaySurahName: String = {
            if isUpload {
                return uploadTitle ?? track.surahName
            }
            return surahMeta.map { M5Formatting.surahDisplayName($0, language: language) } ?? track.surahName
        }()
        let displayReciterName: String = {
            if !isUpload, let rec = reciter {
                return language == .ar ? (rec.nameArabic ?? rec.name) : rec.name
            }
            return track.reciterName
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
            accessibilityId: "collection_loved_row_\(track.id)"
        ) {
            playLovedQueue(listedTracks, startingAt: track.id)
        }
    }

    private func playLovedQueue(_ list: [LovedTrack], startingAt trackId: String? = nil) {
        guard let queue = UserCollectionStore.playbackQueue(list, startingAt: trackId, track: { track in
            collectionStore.audioTrack(for: track)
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
