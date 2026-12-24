import BayaanCoreModels
import SwiftUI

// MARK: - iPad Surah Result Actions (`develop-ref/components/search/TabletSearchResults.tsx`)

enum TabletSurahSearchAction: Equatable {
    case surah(ReciterSurahAction)
    case goToReciter
}

/// The options behind the ••• of an iPad surah result.
@MainActor
enum TabletSurahSearchOptions {
    static let goToReciterId = "go_to_reciter"

    /// The recitation the menu acts on, picked as `playSurahWithDefaultReciter` picks it.
    static func stream(for surah: UInt16, in reciter: CatalogReciter) -> CatalogRewayatStream? {
        reciter.rewayat.first { $0.surahList.contains(surah) || $0.surahTotal >= 114 }
    }

    /// `hasRecitation` is false while no default reciter has the surah.
    static func items(
        hasRecitation: Bool,
        isLoved: Bool,
        isDownloaded: Bool,
        isDownloading: Bool,
        downloadProgress: Double,
        engine: any BayaanEngineProtocol,
        language: LanguageCode,
        perform: @escaping (TabletSurahSearchAction) -> Void
    ) -> [CollectionOptionItem] {
        func item(
            _ id: String,
            _ key: String,
            en: String,
            ar: String,
            systemImage: String,
            action: TabletSurahSearchAction
        ) -> CollectionOptionItem {
            let label = BayaanLocalizedText.t(engine, key, language: language, en: en, ar: ar)
            return CollectionOptionItem(id: id, label: label, systemImage: systemImage) { perform(action) }
        }

        var items = ReciterSurahOptions.items(
            hasRewayah: hasRecitation,
            isLoved: isLoved,
            isDownloaded: isDownloaded,
            isDownloading: isDownloading,
            downloadProgress: downloadProgress,
            canOpenMushaf: true,
            engine: engine,
            language: language,
            perform: { perform(.surah($0)) }
        )
        // Removing a download needs the reciter page's confirmation.
        items.removeAll { $0.id == ReciterSurahAction.removeDownload.rawValue }
        if !hasRecitation {
            // Play then asks for a reciter, and the surah itself is what can be shared.
            items.insert(
                item(
                    ReciterSurahAction.share.rawValue,
                    "common:actions.share",
                    en: "Share",
                    ar: "مشاركة",
                    systemImage: "square.and.arrow.up",
                    action: .surah(.share)
                ),
                at: 0
            )
            items.append(
                item(
                    ReciterSurahAction.play.rawValue,
                    "sheets:options.playNow",
                    en: "Play Now",
                    ar: "تشغيل الآن",
                    systemImage: "play",
                    action: .surah(.play)
                )
            )
        } else if let share = items.firstIndex(where: { $0.id == ReciterSurahAction.share.rawValue }) {
            items.insert(
                item(
                    goToReciterId,
                    "sheets:options.goToReciter",
                    en: "Go to Reciter",
                    ar: "الانتقال إلى القارئ",
                    systemImage: "person",
                    action: .goToReciter
                ),
                at: share + 1
            )
        }
        // Play and Open in mushaf lead the menu.
        let leadIds = [ReciterSurahAction.play.rawValue, ReciterSurahAction.mushaf.rawValue]
        let lead = leadIds.compactMap { id in items.first { $0.id == id } }
        return lead + items.filter { !leadIds.contains($0.id) }
    }
}

/// The play button and ••• that follow a surah result, outside the row's own press area.
struct TabletSurahResultActions: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    let surah: SurahMeta
    let engine: any BayaanEngineProtocol
    let player: BayaanAudioPlayer?
    let collectionStore: UserCollectionStore
    let downloadExecutor: BayaanDownloadExecutor
    let playSize: CGFloat
    /// The top result repeats a surah that also has a row, so each needs identifiers of its own.
    let identifierPrefix: String
    let onPlay: (() -> Void)?
    let onOpenInMushaf: () -> Void
    let onGoToReciter: (CatalogReciter) -> Void

    init(
        surah: SurahMeta,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer?,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        playSize: CGFloat,
        identifierPrefix: String,
        onPlay: (() -> Void)?,
        onOpenInMushaf: @escaping () -> Void,
        onGoToReciter: @escaping (CatalogReciter) -> Void
    ) {
        self.surah = surah
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.playSize = playSize
        self.identifierPrefix = identifierPrefix
        self.onPlay = onPlay
        self.onOpenInMushaf = onOpenInMushaf
        self.onGoToReciter = onGoToReciter
    }

    var body: some View {
        HStack(spacing: BayaanScale.ms(4)) {
            if let onPlay {
                playButton(onPlay)
            }
            optionsMenu
        }
    }

    private func playButton(_ action: @escaping () -> Void) -> some View {
        let title = BayaanLocalizedText.t(engine, "common:actions.play", language: language, en: "Play", ar: "تشغيل")
        return Button(action: action) {
            Image(systemName: "play.fill")
                .font(.system(size: playSize * 0.38))
                .foregroundStyle(theme.background)
                .frame(width: playSize, height: playSize)
                .background(theme.text, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(M5Formatting.surahDisplayName(surah, language: language))
        .accessibilityIdentifier("\(identifierPrefix)_play_\(surah.id)")
    }

    private var optionsMenu: some View {
        Menu {
            // A view of its own, so the reciter and its recitation are read only when the menu opens.
            TabletSurahMenuContent(
                surah: surah,
                engine: engine,
                language: language,
                sheetCoordinator: sheetCoordinator,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                onPlay: onPlay,
                onOpenInMushaf: onOpenInMushaf,
                onGoToReciter: onGoToReciter
            )
        } label: {
            BayaanExtendedIconView(.featherMoreHorizontal, size: BayaanScale.ms(18), color: theme.text)
                .frame(width: BayaanScale.ms(38), height: BayaanScale.ms(38))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SurahRowAccessibility.optionsLabel(engine: engine, language: language))
        .accessibilityHint(SurahRowAccessibility.optionsHint(engine: engine, language: language))
        .accessibilityIdentifier("\(identifierPrefix)_surah_options_\(surah.id)")
    }
}

private struct TabletSurahMenuContent: View {
    let surah: SurahMeta
    let engine: any BayaanEngineProtocol
    let language: LanguageCode
    let sheetCoordinator: BayaanSheetCoordinator?
    let player: BayaanAudioPlayer?
    let collectionStore: UserCollectionStore
    let downloadExecutor: BayaanDownloadExecutor
    let onPlay: (() -> Void)?
    let onOpenInMushaf: () -> Void
    let onGoToReciter: (CatalogReciter) -> Void

    private struct Recitation {
        let reciter: CatalogReciter
        let stream: CatalogRewayatStream
    }

    var body: some View {
        ReciterSurahMenuButtons(items: items(for: defaultRecitation()))
    }

    private func defaultRecitation() -> Recitation? {
        guard player != nil,
              let settings = try? engine.getAppSettings(),
              let id = settings.defaultReciterId, !id.isEmpty,
              let reciter = try? engine.reciter(id: id),
              let stream = TabletSurahSearchOptions.stream(for: surah.id, in: reciter)
        else { return nil }
        return Recitation(reciter: reciter, stream: stream)
    }

    private func items(for recitation: Recitation?) -> [CollectionOptionItem] {
        var isLoved = false
        var isDownloaded = false
        var task: DownloadStatusModel?
        if let recitation {
            let reciterId = recitation.reciter.id
            let rewayatId = recitation.stream.id
            isLoved = ReciterSurahTasks.lovedSurahIds(
                in: collectionStore.lovedTracks,
                reciterId: reciterId,
                rewayatId: rewayatId
            ).contains(surah.id)
            isDownloaded = downloadExecutor.localSurahAudioURLIfDownloaded(
                reciterId: reciterId,
                rewayatId: rewayatId,
                surah: surah.id
            ) != nil
            task = ReciterSurahTasks.active(
                in: downloadExecutor.tasks,
                reciterId: reciterId,
                rewayatId: rewayatId
            )[surah.id]
        }
        return TabletSurahSearchOptions.items(
            hasRecitation: recitation != nil,
            isLoved: isLoved,
            isDownloaded: isDownloaded,
            isDownloading: task != nil,
            downloadProgress: task?.progress ?? 0,
            engine: engine,
            language: language,
            perform: { perform($0, recitation: recitation) }
        )
    }

    private func perform(_ action: TabletSurahSearchAction, recitation: Recitation?) {
        switch action {
        case .surah(.play):
            onPlay?()
        case .surah(.mushaf):
            onOpenInMushaf()
        case .surah(.surahInfo):
            presentSurahInfo()
        case .surah(.love):
            guard let recitation else { return }
            _ = collectionStore.toggleLovedRecitation(
                surahNumber: surah.id,
                reciterId: recitation.reciter.id,
                rewayatId: recitation.stream.id
            )
        case .surah(.download):
            guard let recitation else { return }
            download(recitation)
        case .surah(.queue):
            guard let recitation, let track = track(for: recitation) else { return }
            player?.addToQueue([track], source: .main)
        case .surah(.collection):
            guard let recitation else { return }
            sheetCoordinator?.present(.selectPlaylist(track: playlistItem(for: recitation)))
        case .surah(.share):
            share(recitation)
        case .surah(.removeDownload):
            break
        case .goToReciter:
            guard let recitation else { return }
            onGoToReciter(recitation.reciter)
        }
    }

    private func presentSurahInfo() {
        let title = M5Formatting.surahDisplayName(surah, language: language)
        sheetCoordinator?.present(
            .surahOptions(
                model: OptionsMenuModel(title: title, entries: [], onSelect: { _ in }),
                surahInfo: surah,
                showInfoInitially: true
            )
        )
    }

    private func share(_ recitation: Recitation?) {
        let url: String
        if let recitation {
            url = engine.shareRecitationUrl(
                reciterSlug: recitation.reciter.slug,
                surahNum: surah.id,
                rewayahId: recitation.stream.id,
                timestampSec: nil
            )
        } else {
            url = engine.shareSurahUrl(surah: surah.id, ayah: nil)
        }
        M5ShareSheetPresenter.present(items: [url])
    }

    private func download(_ recitation: Recitation) {
        ReciterDownloadTracker.shared.startSurah(
            executor: downloadExecutor,
            onFailure: { [player, engine, language, surah] isOffline in
                player?.postNotice(
                    ReciterDownloadText.failureNotice(
                        surah: surah,
                        isOffline: isOffline,
                        engine: engine,
                        language: language
                    )
                )
            },
            download: {
                try downloadExecutor.downloadSurah(
                    serverUrl: recitation.stream.serverUrl,
                    reciterId: recitation.reciter.id,
                    rewayatId: recitation.stream.id,
                    surah: surah.id
                )
            }
        )
    }

    private func remoteURL(for recitation: Recitation) -> String? {
        try? engine.buildSurahAudioUrlFromServer(
            serverUrl: recitation.stream.serverUrl,
            rewayatId: recitation.stream.id,
            surah: surah.id
        )
    }

    private func track(for recitation: Recitation) -> AudioTrack? {
        let reciter = recitation.reciter
        let stream = recitation.stream
        let address = ReciterDetailView.trackURL(remote: remoteURL(for: recitation)) {
            downloadExecutor.localSurahAudioURLIfDownloaded(
                reciterId: reciter.id,
                rewayatId: stream.id,
                surah: surah.id
            )
        }
        guard let address else { return nil }
        return AudioTrack(
            id: "\(reciter.id)-\(stream.id)-\(surah.id)",
            source: .main,
            title: M5Formatting.surahDisplayName(surah, language: language),
            subtitle: stream.displayName.isEmpty ? stream.rawName : stream.displayName,
            artist: M5Formatting.reciterDisplayName(reciter, engine: engine, language: language),
            artworkUrl: reciter.imageUrl,
            url: address,
            surah: surah.id,
            reciterId: reciter.id,
            rewayahId: stream.id
        )
    }

    private func playlistItem(for recitation: Recitation) -> PlaylistTrackItem {
        PlaylistTrackItem(
            surahId: surah.id,
            surahName: M5Formatting.surahDisplayName(surah, language: language),
            reciterId: recitation.reciter.id,
            reciterName: M5Formatting.reciterDisplayName(recitation.reciter, engine: engine, language: language),
            rewayahId: recitation.stream.id,
            audioUrl: remoteURL(for: recitation) ?? ""
        )
    }
}
