import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Reciter Downloads Detail Screen (`app/(tabs)/(c.collection)/collection/reciter-downloads/[reciterId].tsx`)

public struct ReciterDownloadsDetailView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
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
        DownloadRowText.reciterName(id: reciterId, engine: engine, language: language)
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

                    if downloads.isEmpty {
                        emptyText
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(downloads) { download in
                                downloadRow(download)
                            }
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

    /// `ReciterDownloadsList.tsx` `ListEmptyComponent`.
    private var emptyText: some View {
        Text(CollectionCategoryKind.t(
            engine,
            "collection:reciterDownloads.empty",
            fallback: "No downloads for this reciter",
            arFallback: "لا توجد تنزيلات لهذا القارئ",
            language: language
        ))
        .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .regular, language: language))
        .foregroundStyle(theme.text)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, BayaanScale.ms(32))
        .accessibilityIdentifier("reciter_downloads_empty")
    }

    private func optionsButton(downloadCount: Int) -> some View {
        let menu = headerOptionsModel(downloadCount: downloadCount)
        return OptionsMenuView(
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
            }
        )
    }

    /// Options / Play / Shuffle.
    private func actionButtons(downloadCount: Int) -> some View {
        HStack(spacing: BayaanScale.ms(16)) {
            if downloadCount > 0 {
                optionsButton(downloadCount: downloadCount)
            }

            Button {
                let queue = collectionStore.buildReciterDownloadsPlayAllQueue(reciterId: reciterId)
                let tracks = collectionStore.downloadTracks(queue, language: language)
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
                shuffleDownloads()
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

    /// Plays from a random surah with shuffle on, so turning shuffle off goes back to surah order.
    private func shuffleDownloads() {
        let queue = collectionStore.buildReciterDownloadsPlayAllQueue(reciterId: reciterId)
        let tracks = collectionStore.downloadTracks(queue, language: language)
        guard !tracks.isEmpty else { return }
        let start = UInt32.random(in: 0 ..< UInt32(tracks.count))
        player.loadQueue(source: .main, tracks: tracks, startIndex: start, autoPlay: true, allowAutoResume: false)
        player.shuffleQueue(source: .main)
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
            let tracks = collectionStore.downloadTracks(queue, language: language)
            if !tracks.isEmpty {
                player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true, allowAutoResume: false)
            }
        }

        let options: [CollectionOptionItem] = [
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
        let menu = CollectionOptionsPayload(
            title: surahName,
            subtitle: DownloadRowText.optionsSubtitle(
                surahNumber: download.surahNumber,
                engine: engine,
                language: language
            ),
            options: options
        ).buildMenuModel()

        return surahRow(
            surah,
            isCurrent: isCurrent,
            rewayatName: rewayatLabel,
            options: options,
            menu: menu,
            onPress: playFromHere
        )
        .padding(.vertical, BayaanScale.ms(2))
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

    /// `SurahItem.tsx`: the surah's glyph, number and name, meaning and rewayah. The options are the
    /// sheet on iPhone and a native menu on iPad.
    @ViewBuilder
    private func surahRow(
        _ surah: SurahMeta?,
        isCurrent: Bool,
        rewayatName: String?,
        options: [CollectionOptionItem],
        menu: OptionsMenuModel,
        onPress: @escaping () -> Void
    ) -> some View {
        if let surah {
            let isPlaying = isCurrent && player.isActivelyPlaying
            if !BayaanOptionsMenuPlatform.prefersNativeMenu(horizontalSizeClass: horizontalSizeClass),
               let openOptions = phoneOptions(menu)
            {
                SurahItemRowView(
                    surah: surah,
                    engine: engine,
                    isCurrentTrack: isCurrent,
                    isPlaying: isPlaying,
                    isDownloaded: true,
                    rewayatName: rewayatName,
                    accessibilityIdPrefix: "reciter_download_row",
                    onPress: onPress,
                    onOptionsPress: openOptions
                )
            } else {
                SurahItemRowView(
                    surah: surah,
                    engine: engine,
                    isCurrentTrack: isCurrent,
                    isPlaying: isPlaying,
                    isDownloaded: true,
                    rewayatName: rewayatName,
                    accessibilityIdPrefix: "reciter_download_row",
                    onPress: onPress
                ) {
                    ReciterSurahMenuButtons(items: options)
                }
                .modifier(ReciterSurahRowLongPressModifier(items: { options }))
            }
        }
    }
}
