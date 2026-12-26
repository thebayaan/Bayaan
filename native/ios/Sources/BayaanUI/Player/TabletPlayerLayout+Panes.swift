import BayaanCoreModels
import SwiftUI

// MARK: - Embedded iPad Reciters Pane (`TabletPlayerReciterColumn`)

/// Chip, queue and menu rules of the iPad Reciters pane (`TabletPlayerReciterColumn.tsx`).
@MainActor
enum TabletReciterPaneQueue {
    /// Hafs Murattal first, in the order of the reciter page's rewayah tabs (`sortRewayat`).
    static func profileStreams(of reciter: CatalogReciter, engine: any BayaanEngineProtocol) -> [CatalogRewayatStream] {
        (try? engine.sortReciterRewayatForProfile(reciterId: reciter.id)) ?? reciter.rewayat
    }

    /// "Hafs · Murattal" (`rewayatLabel`). The number in a style such as "murattal 2" is all that
    /// tells some recordings apart.
    static func chipLabel(
        for stream: CatalogRewayatStream,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        let rewayah = BayaanPlayerStudyL10n.localizedStreamName(stream, engine: engine, language: language)
        let word = stream.rawStyle.prefix { !$0.isNumber }
        let number = String(stream.rawStyle.dropFirst(word.count))
        let trimmedWord = word.trimmingCharacters(in: .whitespaces)
        guard !trimmedWord.isEmpty else {
            let style = M5Formatting.localizedRecitationStyle(stream.style, engine: engine, language: language)
            return "\(rewayah) · \(style)"
        }
        var style = M5Formatting.localizedRecitationStyleRaw(trimmedWord, engine: engine, language: language)
        if !number.isEmpty {
            style += " " + ListeningFormatting.localizeDigits(number, language: language)
        }
        return "\(rewayah) · \(style)"
    }

    /// An empty `surahList` means the recitation is complete.
    static func availableSurahs(_ surahs: [SurahMeta], in stream: CatalogRewayatStream) -> [SurahMeta] {
        guard !stream.surahList.isEmpty else { return surahs }
        let available = Set(stream.surahList)
        return surahs.filter { available.contains($0.id) }
    }

    /// The rows of the reciter page for its saved sort and view (`reciterProfileSortOption`,
    /// `reciterProfileViewMode`).
    static func listRows(
        of surahs: [SurahMeta],
        sort: SurahBrowseSortOption,
        viewMode: SurahBrowseViewMode,
        engine: any BayaanEngineProtocol
    ) -> [SurahListRowModel] {
        let isList = viewMode == .list
        return engine.buildSurahListItems(
            mode: sort.sortModeKind,
            surahIdsOverride: surahs.map(\.id),
            isListView: isList,
            numColumns: isList ? 1 : 2,
            juzHeaders: isList && sort.sortModeKind.showsJuzHeaders
        ).items
    }

    static func listedSurahs(_ rows: [SurahListRowModel], from surahs: [SurahMeta]) -> [SurahMeta] {
        let byId = Dictionary(surahs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return rows.flatMap { row -> [SurahMeta] in
            guard case let .surahRow(ids, _, _, _) = row else { return [] }
            return ids.compactMap { byId[$0] }
        }
    }

    /// `isTrackForSurah`: the same surah of the shown reciter, in the same rewayah when both name one.
    static func isCurrent(_ track: AudioTrack?, surah: UInt16, reciterId: String?, rewayatId: String?) -> Bool {
        guard let track, track.surah == surah else { return false }
        guard let reciterId else { return true }
        guard track.reciterId == reciterId else { return false }
        guard let rewayatId, let playing = track.rewayahId, !playing.isEmpty else { return true }
        return playing == rewayatId
    }

    /// Tracks for the tapped surah, the ones listed after it, then the ones listed before it.
    static func tracks(
        startingAt surah: SurahMeta,
        in orderedSurahs: [SurahMeta],
        reciter: CatalogReciter,
        stream: CatalogRewayatStream,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> [AudioTrack] {
        guard let start = orderedSurahs.firstIndex(where: { $0.id == surah.id }) else { return [] }
        let reordered = Array(orderedSurahs[start...]) + Array(orderedSurahs[..<start])
        let artist = M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
        return reordered.compactMap { item -> AudioTrack? in
            guard let url = try? engine.buildSurahAudioUrlFromServer(
                serverUrl: stream.serverUrl,
                rewayatId: stream.id,
                surah: item.id
            ) else { return nil }
            return AudioTrack(
                id: "\(reciter.id)-\(stream.id)-\(item.id)",
                source: .main,
                title: M5Formatting.surahDisplayName(item, language: language),
                subtitle: stream.displayName,
                artist: artist,
                artworkUrl: reciter.imageUrl,
                url: url,
                durationMs: UInt64(item.versesCount) * 8_000,
                surah: item.id,
                ayah: 1,
                reciterId: reciter.id,
                rewayahId: stream.id
            )
        }
    }

    /// Same rule as the engine's `isLovedRecitation`: a surah loved without a rewayah counts for each.
    static func lovedSurahs(_ favorites: [FavoriteSurahRecord], reciterId: String, rewayatId: String) -> Set<UInt16> {
        let loved = favorites.filter { favorite in
            let savedRewayat = favorite.rewayatId ?? ""
            return favorite.reciterId == reciterId
                && (savedRewayat.isEmpty || savedRewayat == rewayatId)
                && (favorite.userRecitationId ?? "").isEmpty
        }
        return Set(loved.map(\.surahNumber))
    }

    /// The player's options, with Love first as in the menu of a surah row (`surahOptions.tsx`).
    static func surahMenu(_ payload: PlayerOptionsPayload) -> OptionsMenuModel {
        let model = payload.buildMenuModel()
        let love = model.entries.filter { $0.id == "love" }
        let rest = model.entries.filter { $0.id != "love" }
        return OptionsMenuModel(title: model.title, subtitle: model.subtitle, entries: love + rest, onSelect: model.onSelect)
    }
}

struct TabletPlayerReciterPane: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.bayaanPlayerIsParked) private var isParked
    @Environment(\.playerUploads) private var uploadStore

    let player: BayaanAudioPlayer
    let engine: any BayaanEngineProtocol
    @Binding var selectedRewayahId: String?
    let bottomInset: CGFloat
    let onOpenAllReciters: () -> Void

    @State private var lovedSurahIds: Set<UInt16> = []
    @State private var sortOption: SurahBrowseSortOption = .asc
    @State private var viewMode: SurahBrowseViewMode = .list

    private var shownTrack: AudioTrack? {
        FullPlayerView.shownTrack(of: player, uploads: uploadStore)
    }

    private var activeReciter: CatalogReciter? {
        guard let reciterId = shownTrack?.reciterId, !reciterId.isEmpty else {
            return nil
        }
        return (try? engine.reciter(id: reciterId)) ?? nil
    }

    private var resolvedStream: CatalogRewayatStream? {
        guard let reciter = activeReciter else { return nil }
        if let selectedRewayahId, let match = reciter.rewayat.first(where: { $0.id == selectedRewayahId }) {
            return match
        }
        if let trackRewayah = shownTrack?.rewayahId,
           let match = reciter.rewayat.first(where: { $0.id == trackRewayah }) {
            return match
        }
        return TabletReciterPaneQueue.profileStreams(of: reciter, engine: engine).first
    }

    private func play(_ surah: SurahMeta, in orderedSurahs: [SurahMeta]) {
        guard let reciter = activeReciter, let stream = resolvedStream else {
            player.playSurah(surah)
            return
        }
        let tracks = TabletReciterPaneQueue.tracks(
            startingAt: surah,
            in: orderedSurahs,
            reciter: reciter,
            stream: stream,
            engine: engine,
            language: language
        )
        guard tracks.first?.surah == surah.id else { return }
        player.playPlaylist(tracks: tracks, startIndex: 0, autoPlay: true)
        player.loadLiveTimestamps(
            rewayahId: stream.id,
            surah: surah.id,
            reciterRewayahName: stream.displayName.isEmpty ? stream.rawName : stream.displayName
        )
    }

    private func loadListPreferences() {
        if let raw = try? engine.getPreference(key: ReciterDetailView.sortOptionPrefKey),
           let saved = SurahBrowseSortOption(rawValue: raw) {
            sortOption = saved
        }
        if let raw = try? engine.getPreference(key: ReciterDetailView.viewModePrefKey),
           let saved = SurahBrowseViewMode(rawValue: raw) {
            viewMode = saved
        }
    }

    // MARK: - Surah Options (`surahOptions.tsx`, without Go to Reciter)

    private func refreshLovedSurahs() {
        guard let reciter = activeReciter, let stream = resolvedStream else {
            lovedSurahIds = []
            return
        }
        lovedSurahIds = TabletReciterPaneQueue.lovedSurahs(
            (try? engine.listFavoriteSurahs()) ?? [],
            reciterId: reciter.id,
            rewayatId: stream.id
        )
    }

    private func toggleLoved(_ surah: SurahMeta, reciter: CatalogReciter, stream: CatalogRewayatStream) {
        if let added = try? engine.toggleLovedRecitation(
            surahNumber: surah.id,
            reciterId: reciter.id,
            rewayatId: stream.id,
            userRecitationId: nil,
            nowMs: Int64(Date().timeIntervalSince1970 * 1000)
        ) {
            BayaanAnalytics.track(.favoriteToggled(surahId: Int(surah.id), reciterId: reciter.id, added: added))
        }
        player.refreshLovedTracksFromEngine()
        refreshLovedSurahs()
    }

    private func activeDownload(
        of surah: SurahMeta,
        reciter: CatalogReciter,
        stream: CatalogRewayatStream
    ) -> DownloadStatusModel? {
        player.downloadExecutor?.tasks.values.first {
            ($0.state == .downloading || $0.state == .pending || $0.state == .verifying)
                && BayaanDownloadExecutor.matchesSurahTask($0, reciterId: reciter.id, rewayatId: stream.id, surah: surah.id)
        }
    }

    /// The rule playback uses, so that Download never fetches a second copy of a file that already plays.
    private func isDownloaded(_ surah: SurahMeta, reciter: CatalogReciter, stream: CatalogRewayatStream) -> Bool {
        guard let executor = player.downloadExecutor else { return false }
        return executor.localSurahAudioURLIfDownloaded(reciterId: reciter.id, rewayatId: stream.id, surah: surah.id) != nil
    }

    /// Through the tracker of the reciter page: it reports offline taps, and failures after the pane has closed.
    private func download(_ surah: SurahMeta, reciter: CatalogReciter, stream: CatalogRewayatStream) {
        guard let executor = player.downloadExecutor else { return }
        ReciterDownloadTracker.shared.startSurah(
            executor: executor,
            onFailure: { [player, engine, language] isOffline in
                player.postNotice(
                    ReciterDownloadText.failureNotice(
                        surah: surah,
                        isOffline: isOffline,
                        engine: engine,
                        language: language
                    )
                )
            },
            download: {
                try executor.downloadSurah(
                    serverUrl: stream.serverUrl,
                    reciterId: reciter.id,
                    rewayatId: stream.id,
                    surah: surah.id
                )
            }
        )
    }

    private func addToCollection(_ surah: SurahMeta, reciter: CatalogReciter, stream: CatalogRewayatStream) {
        let url = try? engine.buildSurahAudioUrlFromServer(
            serverUrl: stream.serverUrl,
            rewayatId: stream.id,
            surah: surah.id
        )
        let item = PlaylistTrackItem(
            surahId: surah.id,
            surahName: M5Formatting.surahDisplayName(surah, language: language),
            reciterId: reciter.id,
            reciterName: M5Formatting.reciterDisplayName(reciter, engine: engine, language: language),
            rewayahId: stream.id,
            audioUrl: url ?? ""
        )
        sheetCoordinator?.present(.selectPlaylist(track: item), replaceActive: true)
    }

    private func share(_ surah: SurahMeta, reciter: CatalogReciter, stream: CatalogRewayatStream) {
        let title = BayaanPlayerStudyL10n.tWith(
            "sheets:options.shareListenSurah",
            params: [
                TranslationParam(key: "surah", value: M5Formatting.surahDisplayName(surah, language: language)),
                TranslationParam(key: "appName", value: BayaanPlayerStudyL10n.appName(language: language)),
            ],
            engine: engine,
            language: language,
            en: "Listen to {{surah}} on {{appName}}",
            ar: "استمع إلى سورة {{surah}} على {{appName}}"
        )
        let url = engine.shareRecitationUrl(
            reciterSlug: reciter.slug,
            surahNum: surah.id,
            rewayahId: stream.id,
            timestampSec: nil
        )
        BayaanAnalytics.track(.shareCreated(url: url))
        BayaanSystemSharePresenter.presentURL(url, title: title)
    }

    private func showInfo(_ surah: SurahMeta) {
        let title = M5Formatting.surahDisplayName(surah, language: language)
        sheetCoordinator?.present(
            .surahOptions(
                model: OptionsMenuModel(title: title, entries: [], onSelect: { _ in }),
                surahInfo: surah,
                showInfoInitially: true
            ),
            replaceActive: true
        )
    }

    private func surahMenu(
        _ surah: SurahMeta,
        reciter: CatalogReciter,
        stream: CatalogRewayatStream,
        isDownloaded: Bool,
        activeDownload: DownloadStatusModel?
    ) -> OptionsMenuModel {
        let canPresent = sheetCoordinator != nil
        return TabletReciterPaneQueue.surahMenu(
            PlayerOptionsPayload(
                surah: surah,
                reciterId: reciter.id,
                rewayatId: stream.id,
                isLoved: lovedSurahIds.contains(surah.id),
                isDownloaded: isDownloaded,
                isDownloading: activeDownload != nil,
                downloadProgress: activeDownload?.progress ?? 0,
                onDownload: { download(surah, reciter: reciter, stream: stream) },
                onAddToCollection: canPresent ? { addToCollection(surah, reciter: reciter, stream: stream) } : nil,
                onToggleLove: { toggleLoved(surah, reciter: reciter, stream: stream) },
                onShare: reciter.slug.isEmpty ? nil : { share(surah, reciter: reciter, stream: stream) },
                onLearnAboutSurah: canPresent ? { showInfo(surah) } : nil,
                engine: engine,
                language: language
            )
        )
    }

    private func optionsButton(
        _ surah: SurahMeta,
        reciter: CatalogReciter,
        stream: CatalogRewayatStream,
        isDownloaded: Bool,
        activeDownload: DownloadStatusModel?
    ) -> some View {
        let label = BayaanPlayerStudyL10n.tWith(
            "player:queue.moreFor",
            params: [TranslationParam(key: "title", value: M5Formatting.surahDisplayName(surah, language: language))],
            engine: engine,
            language: language,
            en: "More options for {{title}}",
            ar: "خيارات إضافية لـ {{title}}"
        )
        let model = surahMenu(
            surah,
            reciter: reciter,
            stream: stream,
            isDownloaded: isDownloaded,
            activeDownload: activeDownload
        )
        return OptionsMenuView(
            model: model,
            accessibilityLabel: label,
            accessibilityIdentifier: "tablet_reciter_surah_options_\(surah.id)"
        ) {
            BayaanIconView(.moreHorizontal, size: 17, color: theme.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
    }

    // MARK: - Rewayah Chips

    private func rewayahChips(_ streams: [CatalogRewayatStream], selectedId: String?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(streams) { stream in
                    rewayahChip(stream, isSelected: stream.id == selectedId)
                }
            }
        }
    }

    private func rewayahChip(_ stream: CatalogRewayatStream, isSelected: Bool) -> some View {
        Button {
            selectedRewayahId = stream.id
        } label: {
            Text(TabletReciterPaneQueue.chipLabel(for: stream, engine: engine, language: language))
                .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                .foregroundStyle(isSelected ? theme.background : theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(isSelected ? theme.text : theme.text.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Surah Rows

    @ViewBuilder
    private func listRow(
        _ row: SurahListRowModel,
        in surahs: [SurahMeta],
        reciter: CatalogReciter?,
        stream: CatalogRewayatStream?
    ) -> some View {
        switch row {
        case let .juzHeader(juz, _, labelEn, labelAr, _):
            juzHeader(M5Formatting.juzLabel(juz: juz, labelEn: labelEn, labelAr: labelAr, language: language))
        case let .surahRow(ids, _, _, _):
            if viewMode == .card {
                cardRow(ids, in: surahs, reciter: reciter, stream: stream)
            } else {
                ForEach(surahs.filter { ids.contains($0.id) }) { surah in
                    surahRow(surah, in: surahs, reciter: reciter, stream: stream)
                }
            }
        }
    }

    private func cardRow(
        _ ids: [UInt16],
        in surahs: [SurahMeta],
        reciter: CatalogReciter?,
        stream: CatalogRewayatStream?
    ) -> some View {
        HStack(spacing: 8) {
            ForEach(surahs.filter { ids.contains($0.id) }) { surah in
                surahCard(surah, in: surahs, reciter: reciter, stream: stream)
                    .frame(maxWidth: .infinity)
            }
            if ids.count == 1 {
                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
            }
        }
    }

    private func surahCard(
        _ surah: SurahMeta,
        in surahs: [SurahMeta],
        reciter: CatalogReciter?,
        stream: CatalogRewayatStream?
    ) -> some View {
        let isCurrent = isCurrentRow(surah, reciter: reciter, stream: stream)
        let file = fileState(of: surah, reciter: reciter, stream: stream)
        var menu: OptionsMenuModel?
        if let reciter, let stream {
            menu = surahMenu(
                surah,
                reciter: reciter,
                stream: stream,
                isDownloaded: file.isDownloaded,
                activeDownload: file.running
            )
        }
        return SurahGridCardView(
            surah: surah,
            theme: theme,
            language: language,
            engine: engine,
            isCurrentTrack: isCurrent,
            isPlaying: isCurrent && player.isActivelyPlaying,
            isLoved: lovedSurahIds.contains(surah.id),
            isDownloaded: file.isDownloaded,
            isDownloading: file.running != nil,
            downloadProgress: file.running?.progress ?? 0,
            onTap: { play(surah, in: surahs) },
            onPlayAudio: { play(surah, in: surahs) },
            optionsMenu: menu
        )
    }

    private func isCurrentRow(_ surah: SurahMeta, reciter: CatalogReciter?, stream: CatalogRewayatStream?) -> Bool {
        TabletReciterPaneQueue.isCurrent(
            shownTrack,
            surah: surah.id,
            reciterId: reciter?.id,
            rewayatId: stream?.id
        )
    }

    private func fileState(
        of surah: SurahMeta,
        reciter: CatalogReciter?,
        stream: CatalogRewayatStream?
    ) -> (running: DownloadStatusModel?, isDownloaded: Bool) {
        guard let reciter, let stream else { return (nil, false) }
        return (
            activeDownload(of: surah, reciter: reciter, stream: stream),
            isDownloaded(surah, reciter: reciter, stream: stream)
        )
    }

    private func juzHeader(_ label: String) -> some View {
        Text(label)
            .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
            .foregroundStyle(theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func surahRow(
        _ surah: SurahMeta,
        in surahs: [SurahMeta],
        reciter: CatalogReciter?,
        stream: CatalogRewayatStream?
    ) -> some View {
        let isCurrent = isCurrentRow(surah, reciter: reciter, stream: stream)
        let file = fileState(of: surah, reciter: reciter, stream: stream)
        let running = file.running
        let hasFile = file.isDownloaded
        return HStack(spacing: 0) {
            Button {
                play(surah, in: surahs)
            } label: {
                surahRowLabel(surah, isCurrent: isCurrent, isDownloaded: hasFile, activeDownload: running)
            }
            .buttonStyle(.plain)

            if let reciter, let stream {
                optionsButton(surah, reciter: reciter, stream: stream, isDownloaded: hasFile, activeDownload: running)
            }
        }
        .background(
            isCurrent ? theme.readableAccent().opacity(0.10) : theme.text.opacity(0.03),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private func surahRowLabel(
        _ surah: SurahMeta,
        isCurrent: Bool,
        isDownloaded: Bool,
        activeDownload: DownloadStatusModel?
    ) -> some View {
        HStack(spacing: 12) {
            Text(ListeningFormatting.localizeDigits("\(surah.id)", language: language))
                .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                .foregroundStyle(isCurrent ? theme.readableAccent() : theme.textSecondary)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(M5Formatting.surahDisplayName(surah, language: language))
                        .font(BayaanFont.ui(size: 15, weight: isCurrent ? .bold : .semibold, language: language))
                        .foregroundStyle(isCurrent ? theme.readableAccent() : theme.text)
                    if lovedSurahIds.contains(surah.id) {
                        M5FeatherIconView(.heart, size: 13, color: theme.text, filled: true)
                    }
                }
                HStack(spacing: 4) {
                    if let activeDownload {
                        M5CircularProgressRing(
                            progress: activeDownload.progress,
                            size: 12,
                            strokeWidth: 1.5,
                            color: theme.textSecondary
                        )
                    } else if isDownloaded {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.textSecondary)
                            .accessibilityHidden(true)
                    }
                    Text(surahRowSubtitle(surah))
                        .font(BayaanFont.ui(size: 12, weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary)
                }
            }

            Spacer()

            if language != .ar {
                Text(surah.nameArabic)
                    .font(BayaanFont.quranArabic(size: 18))
                    .foregroundStyle(isCurrent ? theme.readableAccent() : theme.text.opacity(0.85))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func surahRowSubtitle(_ surah: SurahMeta) -> String {
        let versesLabel = BayaanPlayerStudyL10n.tPlural(
            "home:surahItem.verses",
            count: Int(surah.versesCount),
            engine: engine,
            language: language,
            enOne: "{{count}} verse",
            enOther: "{{count}} verses",
            arOne: "آية واحدة",
            arTwo: "آيتان",
            arFew: "{{count}} آيات",
            arMany: "{{count}} آية",
            arOther: "{{count}} آية"
        )
        let revelationLabel = surah.revelationPlace == .makkah
            ? BayaanPlayerStudyL10n.t("common:revelation.Makkah", engine: engine, language: language, en: "Meccan", ar: "مكية")
            : BayaanPlayerStudyL10n.t("common:revelation.Madinah", engine: engine, language: language, en: "Medinan", ar: "مدنية")
        return language == .ar
            ? "\(revelationLabel) · \(versesLabel)"
            : "\(surah.translatedNameEnglish) · \(versesLabel)"
    }

    var body: some View {
        let allSurahs = engine.surahs()
        let shownReciter = activeReciter
        let shownStream = resolvedStream
        let available: [SurahMeta] = shownStream.map {
            TabletReciterPaneQueue.availableSurahs(allSurahs, in: $0)
        } ?? allSurahs
        let rows = TabletReciterPaneQueue.listRows(of: available, sort: sortOption, viewMode: viewMode, engine: engine)
        let surahs = TabletReciterPaneQueue.listedSurahs(rows, from: available)
        let reciterTitle: String = activeReciter.map { M5Formatting.reciterDisplayName($0, language: language) }
            ?? shownTrack.map { BayaanPlayerStudyL10n.localizedTrackArtist($0, engine: engine, language: language) }
            ?? BayaanPlayerStudyL10n.t("common:terms.reciter", engine: engine, language: language, en: "Reciter", ar: "القارئ")
        let switchReciterLabel = BayaanPlayerStudyL10n.t(
            "reader:playerBar.changeReciterButton",
            engine: engine,
            language: language,
            en: "Change Reciter",
            ar: "تغيير القارئ"
        )

        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reciterTitle)
                            .font(BayaanFont.ui(size: 20, weight: .bold, language: language))
                            .foregroundStyle(theme.text)
                        if let reciter = activeReciter {
                            Text(
                                BayaanPlayerStudyL10n.tPlural(
                                    "player:reciterProfile.rewayatCount",
                                    count: reciter.rewayat.count,
                                    engine: engine,
                                    language: language,
                                    enOne: "{{count}} rewayah",
                                    enOther: "{{count}} rewayat",
                                    arOne: "رواية واحدة",
                                    arTwo: "روايتان",
                                    arFew: "{{count}} روايات",
                                    arMany: "{{count}} رواية",
                                    arOther: "{{count}} رواية"
                                )
                            )
                            .font(BayaanFont.ui(size: 13, weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                        }
                    }
                    Spacer()
                    Button(switchReciterLabel) {
                        onOpenAllReciters()
                    }
                    .font(BayaanFont.ui(size: 13.5, weight: .semibold, language: language))
                    .foregroundStyle(theme.readableAccent())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(theme.readableAccent().opacity(0.12), in: Capsule())
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tablet_reciter_switch_button")
                }

                if let reciter = shownReciter, reciter.rewayat.count > 1 {
                    rewayahChips(
                        TabletReciterPaneQueue.profileStreams(of: reciter, engine: engine),
                        selectedId: shownStream?.id
                    )
                }

                LazyVStack(spacing: 6) {
                    ForEach(rows) { row in
                        listRow(row, in: surahs, reciter: shownReciter, stream: shownStream)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, bottomInset + 20)
        }
        .onAppear { loadListPreferences() }
        // The closed player stays mounted, so the reciter page can change these in between.
        .onChange(of: isParked) {
            if !isParked { loadListPreferences() }
        }
        .task(id: "\(shownReciter?.id ?? "")|\(shownStream?.id ?? "")") { refreshLovedSurahs() }
        .onChange(of: player.lovedTrackIDs) { refreshLovedSurahs() }
    }
}

/// Isolated trailing Quran text pane so word/verse follow-along updates (`activeVerseKey`,
/// `currentMappedAyah`, `currentWordSegment`, `isInBasmalaIntro`) invalidate ONLY the right-hand
/// Quran column without rebuilding `TabletPlayerLayout` or open native iPad `UIMenu` popovers.
struct TabletTextPaneView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.playerUploads) private var uploadStore

    let player: BayaanAudioPlayer
    let engine: any BayaanEngineProtocol
    let showTranslation: Bool
    let showWordByWord: Bool
    let arabicFontSize: CGFloat
    let activeTranslationIds: [String]
    let tajweedEnabled: Bool
    let bottomInset: CGFloat
    @Binding var followAlongUserScrolled: Bool
    let onEditUploadDetails: (() -> Void)?
    let onOpenVerseStudy: (VerseSelectionPayload) -> Void

    private var shownTrack: AudioTrack? {
        FullPlayerView.shownTrack(of: player, uploads: uploadStore)
    }

    private var verseTimesFit: Bool { FullPlayerView.verseTimesFit(shownTrack, player: player) }

    private var activeVerseKeySet: Set<String> {
        guard verseTimesFit else { return [] }
        if let mapped = player.currentMappedAyah, !mapped.hafsKeys.isEmpty {
            return Set(mapped.hafsKeys)
        }
        if let key = player.activeVerseKey {
            return [key.keyString]
        }
        return []
    }

    private var activeUnitKeySet: Set<String> {
        verseTimesFit ? Set(player.currentMappedAyah?.unitKeys ?? []) : []
    }

    private var resolvedTrackRewayah: RewayahId {
        player.resolvedRewayah(for: shownTrack).rewayah
    }

    private var scrollAction: (() -> Void)? {
        guard player.followAlongEnabled else { return nil }
        return { followAlongUserScrolled = true }
    }

    private var recenterAction: (() -> Void)? {
        guard player.followAlongEnabled, followAlongUserScrolled else { return nil }
        return { followAlongUserScrolled = false }
    }

    var body: some View {
        let track = shownTrack
        let isUntaggedUpload = (
            track?.localPath != nil
            && track?.surah == nil
            && track?.id.hasPrefix("upload-") == true
            && track?.source != .adhkar
        )
        let isAdhkarOrNonSurah = (track?.source == .adhkar) || (track != nil && track?.surah == nil && !isUntaggedUpload)

        if isUntaggedUpload, let track {
            PlayerUploadPlaceholderView(
                track: track,
                engine: engine,
                onEditDetails: onEditUploadDetails
            )
            .padding(.bottom, bottomInset)
        } else if isAdhkarOrNonSurah, let track {
            PlayerAdhkarNowPlayingView(
                track: track,
                engine: engine,
                topInset: 12,
                bottomInset: bottomInset
            )
            .frame(maxWidth: TabletPlayerMetrics.readingColumnMax)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let currentSurah = track?.surah {
            PlayerQuranView(
                surahNumber: currentSurah,
                activeAyah: verseTimesFit ? player.activeVerseKey?.ayah : nil,
                activeVerseKeys: activeVerseKeySet,
                activeUnitKeys: activeUnitKeySet,
                activeWordPosition: verseTimesFit ? player.currentWordSegment?.wordPosition : nil,
                isBasmalaActive: player.isInBasmalaIntro && verseTimesFit,
                displayedRewayah: resolvedTrackRewayah,
                followAlongLocked: player.followAlongEnabled && player.isFollowAlongAvailable && !followAlongUserScrolled
                    && verseTimesFit,
                showTranslation: showTranslation,
                showWordByWord: showWordByWord,
                arabicFontSize: arabicFontSize,
                activeTranslationIds: activeTranslationIds,
                tajweedEnabled: tajweedEnabled,
                topInset: 12,
                bottomInset: bottomInset + BayaanScale.vs(60),
                horizontalPadding: 0,
                engine: engine,
                onTapVerse: {
                    // Tablet never toggles immersive mode (`PlayerPaneBody.tsx:14-18`)
                },
                onTapAyahPlay: { ayah in
                    guard verseTimesFit else { return FullPlayerView.postOtherSurahNotice(player) }
                    player.seekToAyah(ayah)
                },
                onTapRewayahUnitPlay: { unitKey, fallbackHafsAyah in
                    guard verseTimesFit else { return FullPlayerView.postOtherSurahNotice(player) }
                    player.seekToRewayahUnit(
                        unitKey,
                        rewayah: resolvedTrackRewayah,
                        fallbackHafsAyah: fallbackHafsAyah
                    )
                },
                onOpenVerseStudy: onOpenVerseStudy,
                onUserScrolledManually: scrollAction,
                onRecenter: recenterAction
            )
            .environment(\.bayaanTheme, theme.readingSurface)
            .padding(.horizontal, BayaanScale.ms(20))
            .frame(maxWidth: TabletPlayerMetrics.readingColumnMax + BayaanScale.ms(40))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Color.clear
        }
    }
}
