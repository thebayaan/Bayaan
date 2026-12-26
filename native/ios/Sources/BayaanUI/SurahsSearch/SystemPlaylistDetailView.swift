import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - System Playlist Texts

enum SystemPlaylistText {
    /// The app name stays "Bayaan" in every language, as in the playlist titles (`config/branding.js`).
    static func curatedBadge(engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
        BayaanLocalizedText.tWith(
            engine,
            "collection:systemPlaylist.curatedBadge",
            params: [TranslationParam(key: "appName", value: "Bayaan")],
            language: language,
            en: "Bayaan Curated",
            ar: "مختارات Bayaan"
        )
    }

    static func withReciter(_ name: String, engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
        BayaanLocalizedText.tWith(
            engine,
            "collection:systemPlaylist.withReciter",
            params: [TranslationParam(key: "reciter", value: name)],
            language: language,
            en: "with \(name)",
            ar: "بصوت \(name)"
        )
    }
}

// MARK: - System Playlist Detail View (`SystemPlaylistDetail.tsx` + `SystemPlaylistHeader.tsx` 1:1)

/// Exact 1:1 port of `SystemPlaylistDetail.tsx` & `SystemPlaylistHeader.tsx` for all 12 curated playlists.
public struct SystemPlaylistDetailView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let playlist: SystemPlaylistLocalizedMetaModel
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer?
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenSurahInMushaf: ((UInt16) -> Void)?

    /// Offers another featured reciter each time the playlist is opened (`data/featuredReciters.ts`).
    @State private var reciterSeed = Int64(Date().timeIntervalSince1970 * 1000)
    @State private var resolvedReciter: CatalogReciter?
    @State private var resolvedRewayah: CatalogRewayatStream?
    @State private var compatibleReciters: [CatalogReciter] = []
    @State private var showReciterPicker: Bool = false
    @State private var isLoadingReciter: Bool = true
    @State private var loadedPlaylistId: String?
    @State private var cachedSurahsById: [UInt16: SurahMeta] = [:]
    @State private var showsBarTitle: Bool = false

    private nonisolated static let scrollSpace = "system_playlist_scroll"

    public init(
        playlist: SystemPlaylistLocalizedMetaModel,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer?,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenSurahInMushaf: ((UInt16) -> Void)? = nil
    ) {
        self.playlist = playlist
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onOpenSurahInMushaf = onOpenSurahInMushaf
    }

    public init?(
        playlistId: String,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer?,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenSurahInMushaf: ((UInt16) -> Void)? = nil
    ) {
        guard let meta = engine.getSystemPlaylist(id: playlistId) else { return nil }
        self.init(
            playlist: meta,
            engine: engine,
            player: player,
            collectionStore: collectionStore,
            downloadExecutor: downloadExecutor,
            onOpenSurahInMushaf: onOpenSurahInMushaf
        )
    }

    private var playlistSurahs: [SurahMeta] {
        let byId = cachedSurahsById.isEmpty
            ? Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0) })
            : cachedSurahsById
        return playlist.surahIds.compactMap { byId[$0] }
    }

    private var canPlayImmediately: Bool {
        player != nil && resolvedReciter != nil && resolvedRewayah != nil && !playlistSurahs.isEmpty
    }

    private func presentReciterPicker() {
        // Until the load ends the reciters who have every surah are unknown, and it sets the default.
        guard !isLoadingReciter else { return }
        if let sheetCoordinator {
            sheetCoordinator.present(
                .selectReciter(
                    surahNumber: playlist.surahIds.first ?? 1,
                    customReciters: compatibleReciters.isEmpty ? nil : compatibleReciters,
                    selectedReciterId: resolvedReciter?.id,
                    onSelectReciter: { reciter in
                        selectReciter(reciter)
                    }
                )
            )
        } else {
            showReciterPicker = true
        }
    }

    private var playlistContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection

            // Active reciter switcher pill (matching `SystemPlaylistDetail.tsx` reciter choice)
            if let reciter = resolvedReciter {
                reciterSwitcherBar(reciter: reciter)
            } else if isLoadingReciter {
                ProgressView()
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.vertical, BayaanScale.ms(10))
            }

            // Track list
            LazyVStack(spacing: 0) {
                ForEach(Array(playlistSurahs.enumerated()), id: \.element.id) { idx, surah in
                    playlistTrackRow(surah: surah, index: idx)
                }
            }
            .padding(.top, BayaanScale.ms(6))
        }
        .padding(.bottom, 112)
    }

    public var body: some View {
        let titleThreshold = BayaanScale.ms(120)

        ScrollView(.vertical, showsIndicators: false) {
            CollectionMaxWidthContainer { playlistContent }
                .onGeometryChange(for: Bool.self) { proxy in
                    -proxy.frame(in: .named(Self.scrollSpace)).minY >= titleThreshold
                } action: { isPastHeader in
                    showsBarTitle = isPastHeader
                }
        }
        .coordinateSpace(.named(Self.scrollSpace))
        .background(theme.background.ignoresSafeArea())
        #if os(iOS)
        .navigationTitle(showsBarTitle ? M5Formatting.playlistTitle(playlist, language: language) : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(showsBarTitle ? .automatic : .hidden, for: .navigationBar)
        #endif
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    presentReciterPicker()
                } label: {
                    M5FeatherIconView(.sliders, size: BayaanScale.ms(18), color: theme.text)
                }
                .accessibilityLabel(
                    BayaanLocalizedText.t(
                        engine,
                        "sheets:selectReciter.title",
                        language: language,
                        en: "Select Reciter",
                        ar: "اختيار القارئ"
                    )
                )
                .accessibilityIdentifier("system_playlist_choose_reciter")
            }
            #else
            ToolbarItem(placement: .automatic) {
                Button {
                    presentReciterPicker()
                } label: {
                    M5FeatherIconView(.sliders, size: BayaanScale.ms(18), color: theme.text)
                }
                .accessibilityLabel(
                    BayaanLocalizedText.t(
                        engine,
                        "sheets:selectReciter.title",
                        language: language,
                        en: "Select Reciter",
                        ar: "اختيار القارئ"
                    )
                )
                .accessibilityIdentifier("system_playlist_choose_reciter")
            }
            #endif
        }
        .task(id: playlist.id) {
            if cachedSurahsById.isEmpty {
                cachedSurahsById = Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0) })
            }
            // The task runs again on every appearance; the reciter picked here must stay.
            guard loadedPlaylistId != playlist.id else { return }
            if loadedPlaylistId != nil {
                loadedPlaylistId = nil
                resolvedReciter = nil
                resolvedRewayah = nil
                compatibleReciters = []
                isLoadingReciter = true
            }
            await loadDefaultReciter()
        }
        .sheet(isPresented: sheetCoordinator == nil ? $showReciterPicker : Binding<Bool>.constant(false)) {
            reciterPickerSheet
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("system_playlist_detail_\(playlist.id)")
    }

    private var headerSection: some View {
        let title = M5Formatting.playlistTitle(playlist, language: language)
        let description = M5Formatting.playlistDescription(playlist, language: language)
        let countStr = M5Formatting.surahCountLabel(playlistSurahs.count, engine: engine, language: language)
        let durationStr = M5Formatting.systemPlaylistDuration(
            seconds: playlist.estimatedDurationSecs,
            engine: engine,
            language: language
        )
        let subtitle = [countStr, durationStr].compactMap { $0 }.joined(separator: " • ")
        let badgeTrack = BayaanTypographyRegistry.safeTracking(0.5, for: language)
        let curatedRaw = SystemPlaylistText.curatedBadge(engine: engine, language: language)
        let curatedBadgeText = language.isRTL ? curatedRaw : curatedRaw.uppercased()

        return VStack(alignment: .leading, spacing: 0) {
            // Curated Badge
            Text(curatedBadgeText)
                .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .bold, language: language))
                .tracking(badgeTrack)
                .foregroundStyle(theme.textSecondary)
                .padding(.horizontal, BayaanScale.ms(10))
                .padding(.vertical, BayaanScale.ms(4))
                .background(
                    theme.textSecondary.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
                )
                .padding(.bottom, BayaanScale.ms(12))

            // Title (`ms(24)` Bold)
            Text(title)
                .font(BayaanFont.ui(size: BayaanScale.ms(24), weight: .bold, language: language))
                .foregroundStyle(theme.text)
                .padding(.bottom, BayaanScale.ms(8))

            // Description (`ms(14)` Regular)
            Text(description)
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                .foregroundStyle(theme.textSecondary)
                .lineSpacing(BayaanScale.ms(5))
                .padding(.bottom, BayaanScale.ms(10))

            // Subtitle ("X surahs • duration", `ms(12)` Medium)
            Text(subtitle)
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                .foregroundStyle(theme.textSecondary.opacity(0.8))

            // Trailing-aligned Action Buttons (`ms(42) × ms(42)`, `r: ms(12)`, Shuffle + Play)
            HStack {
                Spacer()
                HStack(spacing: BayaanScale.ms(12)) {
                    if canPlayImmediately {
                        Button {
                            playFromButton(shuffled: true, startIndex: 0)
                        } label: {
                            BayaanIconView(.shuffle, size: BayaanScale.ms(20), color: theme.text)
                                .frame(width: BayaanScale.ms(42), height: BayaanScale.ms(42))
                                .background(
                                    theme.text.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                )
                        }
                        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.92))
                        .accessibilityLabel(
                            BayaanLocalizedText.t(
                                engine,
                                "common:actions.shuffle",
                                language: language,
                                en: "Shuffle",
                                ar: "تشغيل عشوائي"
                            )
                        )
                        .accessibilityIdentifier("system_playlist_shuffle")
                    }

                    Button {
                        if canPlayImmediately {
                            playFromButton(shuffled: false, startIndex: 0)
                        } else {
                            presentReciterPicker()
                        }
                    } label: {
                        BayaanIconView(.play, size: BayaanScale.ms(16), color: theme.background)
                            .offset(x: language.isRTL ? -1 : 1)
                            .frame(width: BayaanScale.ms(42), height: BayaanScale.ms(42))
                            .background(
                                theme.text,
                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            )
                    }
                    .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.92))
                    .accessibilityLabel(
                        BayaanLocalizedText.t(
                            engine,
                            "common:actions.play",
                            language: language,
                            en: "Play",
                            ar: "تشغيل"
                        )
                    )
                    .accessibilityIdentifier("system_playlist_play_all")
                }
            }
            .padding(.top, BayaanScale.ms(14))
        }
        .padding(.horizontal, BayaanScale.ms(20))
        .padding(.top, BayaanScale.ms(12))
        .padding(.bottom, BayaanScale.ms(12))
    }

    private func reciterSwitcherBar(reciter: CatalogReciter) -> some View {
        let reciterName = M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
        let reciterLabel = BayaanLocalizedText.t(
            engine,
            "common:terms.reciter",
            language: language,
            en: "Reciter",
            ar: "القارئ"
        )
        return Button {
            presentReciterPicker()
        } label: {
            HStack(spacing: BayaanScale.ms(10)) {
                ReciterAvatarView(name: reciter.name, imageUrl: reciter.imageUrl, size: BayaanScale.ms(32))
                VStack(alignment: .leading, spacing: 1) {
                    Text(reciterLabel)
                        .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                    Text(reciterName)
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                }
                Spacer()
                Text(language == .ar ? "تغيير" : "Change")
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                    .foregroundStyle(theme.readableAccent())
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(10))
            .background(
                theme.text.opacity(0.05),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, BayaanScale.ms(20))
        .padding(.bottom, BayaanScale.ms(8))
        .accessibilityIdentifier("system_playlist_reciter_switcher")
    }

    private func playlistTrackRow(surah: SurahMeta, index: Int) -> some View {
        let reciterId = resolvedReciter?.id ?? ""
        let rewayahId = resolvedRewayah?.id ?? "hafs"
        let trackId = "\(reciterId)-\(rewayahId)-\(surah.id)"
        let isCurrent = player?.playbackState.currentTrack?.id == trackId
        let isPlaying = (player?.isActivelyPlaying ?? false) && isCurrent
        let isLoved = !reciterId.isEmpty && collectionStore.isLovedRecitation(
            surahNumber: surah.id,
            reciterId: reciterId,
            rewayatId: rewayahId
        )
        let localURL = reciterId.isEmpty ? nil : downloadExecutor.localSurahAudioURLIfDownloaded(
            reciterId: reciterId,
            rewayatId: resolvedRewayah?.id,
            surah: surah.id
        )
        let reciterSubtitle = resolvedReciter.map { reciter in
            SystemPlaylistText.withReciter(
                M5Formatting.reciterDisplayName(reciter, engine: engine, language: language),
                engine: engine,
                language: language
            )
        }

        return SurahItemRowView(
            surah: surah,
            engine: engine,
            isCurrentTrack: isCurrent,
            isPlaying: isPlaying,
            isLoved: isLoved,
            isDownloaded: localURL != nil,
            rewayatName: reciterSubtitle,
            accessibilityIdPrefix: "system_playlist_track",
            pressAction: .play,
            onPress: {
                playPlaylist(shuffled: false, startIndex: index)
            }
        ) {
            Button {
                playFromButton(shuffled: false, startIndex: index)
            } label: {
                Label(
                    BayaanLocalizedText.t(
                        engine,
                        "common:actions.play",
                        language: language,
                        en: "Play",
                        ar: "تشغيل"
                    ),
                    systemImage: "play.fill"
                )
            }

            if let onOpenSurahInMushaf {
                Button {
                    onOpenSurahInMushaf(surah.id)
                } label: {
                    Label(
                        BayaanLocalizedText.t(
                            engine,
                            "sheets:whichAyah.openMushaf",
                            language: language,
                            en: "Open in mushaf",
                            ar: "افتح في المصحف"
                        ),
                        systemImage: "book.pages"
                    )
                }
            }

            if let reciter = resolvedReciter, let rew = resolvedRewayah {
                Button {
                    _ = collectionStore.toggleLovedRecitation(
                        surahNumber: surah.id,
                        reciterId: reciter.id,
                        rewayatId: rew.id
                    )
                } label: {
                    Label(
                        isLoved
                            ? BayaanLocalizedText.t(
                                engine,
                                "sheets:options.removeFromLoved",
                                language: language,
                                en: "Remove from Loved",
                                ar: "إزالة من المحبّبة"
                            )
                            : BayaanLocalizedText.t(
                                engine,
                                "sheets:options.addToLoved",
                                language: language,
                                en: "Add to Loved",
                                ar: "إضافة إلى المحبّبة"
                            ),
                        systemImage: isLoved ? "heart.slash" : "heart"
                    )
                }

                Button {
                    let url = engine.shareRecitationUrl(
                        reciterSlug: reciter.slug,
                        surahNum: surah.id,
                        rewayahId: rew.id,
                        timestampSec: nil
                    )
                    BayaanAnalytics.track(.shareCreated(url: url))
                    M5ShareSheetPresenter.present(items: [url])
                } label: {
                    Label(
                        BayaanLocalizedText.t(
                            engine,
                            "common:actions.share",
                            language: language,
                            en: "Share",
                            ar: "مشاركة"
                        ),
                        systemImage: "square.and.arrow.up"
                    )
                }
            }
        }
    }

    private var reciterPickerSheet: some View {
        NavigationStack {
            List(compatibleReciters) { reciter in
                let isSelected = reciter.id == resolvedReciter?.id
                Button {
                    selectReciter(reciter)
                    showReciterPicker = false
                } label: {
                    HStack(spacing: BayaanScale.ms(12)) {
                        ReciterAvatarView(name: reciter.name, imageUrl: reciter.imageUrl, size: BayaanScale.ms(42))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(M5Formatting.reciterDisplayName(reciter, engine: engine, language: language))
                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                .foregroundStyle(theme.text)
                            Text(M5Formatting.reciterRewayatSubtitle(reciter, engine: engine, language: language))
                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                                .foregroundStyle(theme.textSecondary)
                        }
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(theme.readableAccent())
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .navigationTitle(
                BayaanLocalizedText.t(
                    engine,
                    "sheets:selectReciter.title",
                    language: language,
                    en: "Select Reciter",
                    ar: "اختيار القارئ"
                )
            )
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(
                        BayaanLocalizedText.t(
                            engine,
                            "common:actions.done",
                            language: language,
                            en: "Done",
                            ar: "تم"
                        )
                    ) { showReciterPicker = false }
                }
            }
        }
    }

    private func loadDefaultReciter() async {
        let eng = engine
        let pid = playlist.id
        let seed = reciterSeed
        let requiredIds = Set(playlist.surahIds)
        let isArabic = language == .ar

        let result = await Task.detached(priority: .userInitiated) { () -> (ResolvedPlaylistReciterModel?, [CatalogReciter]) in
            let resolved = try? eng.resolveReciterForSystemPlaylist(playlistId: pid, seed: seed)
            let all = (try? eng.listRecitersSortedByName(arabic: isArabic)) ?? []
            let matching = all.filter { rec in
                rec.rewayat.contains { rew in
                    if rew.surahList.isEmpty { return true }
                    let avail = Set(rew.surahList)
                    return requiredIds.isSubset(of: avail)
                }
            }
            return (resolved, matching)
        }.value

        guard !Task.isCancelled else { return }
        if let resolved = result.0 {
            resolvedReciter = resolved.reciter
            resolvedRewayah = resolved.rewayah
        } else if let fallback = result.1.first {
            selectReciter(fallback)
        }
        compatibleReciters = result.1
        isLoadingReciter = false
        loadedPlaylistId = pid
    }

    private func selectReciter(_ reciter: CatalogReciter) {
        resolvedReciter = reciter
        let required = Set(playlist.surahIds)
        let sortedRews = (try? engine.sortReciterRewayatForProfile(reciterId: reciter.id)) ?? reciter.rewayat
        resolvedRewayah = sortedRews.first { rew in
            rew.surahList.isEmpty || required.isSubset(of: Set(rew.surahList))
        } ?? sortedRews.first
    }

    /// Rows give their own light haptic, so only the buttons add one here.
    private func playFromButton(shuffled: Bool, startIndex: Int) {
        #if os(iOS)
        if canPlayImmediately {
            BayaanHaptics.impact(.medium)
        }
        #endif
        playPlaylist(shuffled: shuffled, startIndex: startIndex)
    }

    private func playPlaylist(shuffled: Bool, startIndex: Int) {
        guard let player else { return }
        guard let reciter = resolvedReciter, let rew = resolvedRewayah else {
            presentReciterPicker()
            return
        }

        let surahs = playlistSurahs
        var tracks: [AudioTrack] = []
        for surah in surahs {
            let urlString: String
            if let local = downloadExecutor.localSurahAudioURLIfDownloaded(
                reciterId: reciter.id,
                rewayatId: rew.id,
                surah: surah.id
            ) {
                urlString = local.absoluteString
            } else if let remote = try? engine.buildSurahAudioUrlFromServer(
                serverUrl: rew.serverUrl,
                rewayatId: rew.id,
                surah: surah.id
            ) {
                urlString = remote
            } else {
                continue
            }
            let reciterName = M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
            let localizedRewayah = M5Formatting.localizedRewayahName(
                slug: rew.slug,
                fallback: rew.displayName,
                engine: engine,
                language: language
            )
            tracks.append(
                AudioTrack(
                    id: "\(reciter.id)-\(rew.id)-\(surah.id)",
                    source: .main,
                    title: M5Formatting.surahDisplayName(surah, language: language),
                    subtitle: "\(reciterName) · \(localizedRewayah)",
                    artist: reciterName,
                    artworkUrl: reciter.imageUrl,
                    url: urlString,
                    surah: surah.id,
                    reciterId: reciter.id,
                    rewayahId: rew.id
                )
            )
        }

        guard !tracks.isEmpty else { return }
        let safeStart: Int
        if shuffled {
            tracks.shuffle()
            safeStart = 0
        } else {
            safeStart = min(max(0, startIndex), tracks.count - 1)
        }
        let active = tracks[safeStart]
        player.loadQueue(source: .main, tracks: tracks, startIndex: UInt32(safeStart), autoPlay: true, allowAutoResume: false)
        if let sid = active.surah {
            player.loadLiveTimestamps(rewayahId: rew.id, surah: sid)
        }
    }
}
