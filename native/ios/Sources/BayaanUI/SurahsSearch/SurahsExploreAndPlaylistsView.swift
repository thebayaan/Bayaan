import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Explore Bento Grid (`develop-ref/components/search/ExploreView.tsx` 1:1)

/// Exact 1:1 port of `ExploreView.tsx`:
/// - 2 browse cards (`Browse All Reciters` `#1E40AF`, `Browse All Surahs` `#7C3AED`)
/// - All **12 System Playlists** sourced strictly from Rust `engine.listSystemPlaylistsLocalized()`
/// - Phone: 2-column Bento masonry (`baseHeight = ms(80)`, `gap = ms(8)`, `r = ms(20)`)
/// - iPad: 2-column feature row (`h = ms(96)`) + interleaved 3+ column `1.6:1` card grid
public struct ExploreBentoView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.bayaanZoomNamespace) private var inheritedZoomNamespace
    @Namespace private var fallbackExploreZoomNamespace
    @State private var activeDestination: ExploreDestination?
    @State private var paneWidth: CGFloat = 0

    private enum ExploreDestination: Identifiable, Hashable {
        case allReciters(sourceID: String)
        case allSurahs(sourceID: String)
        case systemPlaylist(id: String, sourceID: String)

        var id: String {
            switch self {
            case .allReciters: return "all-reciters"
            case .allSurahs: return "all-surahs"
            case let .systemPlaylist(id, _): return "playlist-\(id)"
            }
        }
    }

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer?
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenSurahInMushaf: ((UInt16) -> Void)?

    private var activeZoomNamespace: Namespace.ID {
        inheritedZoomNamespace ?? fallbackExploreZoomNamespace
    }

    private struct BentoTile: Identifiable {
        enum Kind {
            case allReciters
            case allSurahs
            case systemPlaylist(SystemPlaylistLocalizedMetaModel)
        }

        let id: String
        let title: String
        let subtitle: String?
        let colorHex: String
        let heightMultiplier: Int
        let column: BentoColumnKind
        let order: Int
        let kind: Kind
    }

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer?,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenSurahInMushaf: ((UInt16) -> Void)? = nil
    ) {
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onOpenSurahInMushaf = onOpenSurahInMushaf
    }

    private var playlists: [SystemPlaylistLocalizedMetaModel] {
        engine.listSystemPlaylistsLocalized()
    }

    private var browseRecitersTile: BentoTile {
        BentoTile(
            id: "all-reciters",
            title: BayaanLocalizedText.t(
                engine,
                "home:browse.browseAll",
                language: language,
                en: "Browse All",
                ar: "تصفّح الكل"
            ),
            subtitle: BayaanLocalizedText.t(
                engine,
                "common:terms.reciters",
                language: language,
                en: "Reciters",
                ar: "القرّاء"
            ),
            colorHex: "#1E40AF",
            heightMultiplier: 1,
            column: .left,
            order: 1,
            kind: .allReciters
        )
    }

    private var browseSurahsTile: BentoTile {
        BentoTile(
            id: "all-surahs",
            title: BayaanLocalizedText.t(
                engine,
                "home:browse.browseAll",
                language: language,
                en: "Browse All",
                ar: "تصفّح الكل"
            ),
            subtitle: BayaanLocalizedText.t(
                engine,
                "common:terms.surahs",
                language: language,
                en: "Surahs",
                ar: "السور"
            ),
            colorHex: "#7C3AED",
            heightMultiplier: 1,
            column: .right,
            order: 1,
            kind: .allSurahs
        )
    }

    private var playlistTiles: [BentoTile] {
        playlists.map { meta in
            BentoTile(
                id: meta.id,
                title: M5Formatting.playlistTitle(meta, language: language),
                subtitle: M5Formatting.playlistSubtitle(meta, language: language),
                colorHex: meta.backgroundColor,
                heightMultiplier: max(1, Int(meta.heightMultiplier)),
                column: meta.column,
                order: Int(meta.order) + 1,
                kind: .systemPlaylist(meta)
            )
        }
    }

    private var leftColumnTiles: [BentoTile] {
        ([browseRecitersTile] + playlistTiles.filter { $0.column == .left })
            .sorted { $0.order < $1.order }
    }

    private var rightColumnTiles: [BentoTile] {
        ([browseSurahsTile] + playlistTiles.filter { $0.column == .right })
            .sorted { $0.order < $1.order }
    }

    private var interleavedTabletPlaylists: [BentoTile] {
        let left = playlistTiles.filter { $0.column == .left }.sorted { $0.order < $1.order }
        let right = playlistTiles.filter { $0.column == .right }.sorted { $0.order < $1.order }
        let count = max(left.count, right.count)
        var out: [BentoTile] = []
        for idx in 0..<count {
            if idx < left.count { out.append(left[idx]) }
            if idx < right.count { out.append(right[idx]) }
        }
        return out
    }

    public var body: some View {
        let isTablet = BayaanScale.isTablet || sizeClass == .regular
        let gap = BayaanScale.ms(8)

        VStack(alignment: .leading, spacing: gap) {
            if isTablet {
                tabletLayout
            } else {
                phoneMasonryLayout(gap: gap)
            }
        }
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.vertical, BayaanScale.ms(8))
        .onGeometryChange(for: CGFloat.self) { geo in
            geo.size.width
        } action: { width in
            paneWidth = width
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search_explore_bento")
        .navigationDestination(item: $activeDestination) { destination in
            destinationView(for: destination)
        }
    }

    private func phoneMasonryLayout(gap: CGFloat) -> some View {
        let baseHeight = BayaanScale.ms(80)
        return HStack(alignment: .top, spacing: gap) {
            VStack(spacing: gap) {
                ForEach(leftColumnTiles) { tile in
                    let h = baseHeight * CGFloat(tile.heightMultiplier)
                        + gap * CGFloat(max(0, tile.heightMultiplier - 1))
                    tileNavigationLink(tile: tile, height: h, isTablet: false)
                }
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: gap) {
                ForEach(rightColumnTiles) { tile in
                    let h = baseHeight * CGFloat(tile.heightMultiplier)
                        + gap * CGFloat(max(0, tile.heightMultiplier - 1))
                    tileNavigationLink(tile: tile, height: h, isTablet: false)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// Never fewer than three playlist tiles in a row, however narrow the window (`ExploreView.tsx` `tabletGrid`).
    static func tabletColumnCount(paneWidth: CGFloat) -> Int {
        HomeShelfSizing.computeGridLayout(
            containerWidth: paneWidth,
            minCardWidth: BayaanScale.ms(180),
            horizontalPadding: BayaanScale.ms(16),
            gap: BayaanScale.ms(12),
            minColumns: 3
        ).columns
    }

    private var tabletLayout: some View {
        let gap = BayaanScale.ms(12)
        let tabletCols = Array(
            repeating: GridItem(.flexible(minimum: 0), spacing: gap),
            count: Self.tabletColumnCount(paneWidth: paneWidth)
        )
        return VStack(alignment: .leading, spacing: gap) {
            // Top 2-column feature row (`h = ms(96)`)
            HStack(spacing: gap) {
                tileNavigationLink(tile: browseRecitersTile, height: BayaanScale.ms(96), isTablet: true)
                    .frame(maxWidth: .infinity)
                tileNavigationLink(tile: browseSurahsTile, height: BayaanScale.ms(96), isTablet: true)
                    .frame(maxWidth: .infinity)
            }

            // Interleaved 12 playlists in 3+ column 1.6:1 grid
            LazyVGrid(columns: tabletCols, spacing: gap) {
                ForEach(interleavedTabletPlaylists) { tile in
                    tileNavigationLink(tile: tile, height: nil, isTablet: true)
                        .aspectRatio(1.6, contentMode: .fit)
                }
            }
        }
    }

    @ViewBuilder
    private func tileNavigationLink(tile: BentoTile, height: CGFloat?, isTablet: Bool) -> some View {
        let sourceID = "explore-tile-\(tile.id)"
        let zoomNamespace = activeZoomNamespace
        let destination: ExploreDestination = {
            switch tile.kind {
            case .allReciters:
                return .allReciters(sourceID: sourceID)
            case .allSurahs:
                return .allSurahs(sourceID: sourceID)
            case let .systemPlaylist(meta):
                return .systemPlaylist(id: meta.id, sourceID: sourceID)
            }
        }()
        Button {
            #if os(iOS)
            BayaanHaptics.impact(.light)
            #endif
            activeDestination = destination
        } label: {
            bentoTileCard(tile: tile, height: height, isTablet: isTablet)
                .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous))
                .bayaanZoomSource(id: sourceID, in: zoomNamespace, cornerRadius: BayaanScale.ms(20))
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.97))
        .accessibilityIdentifier(accessibilityId(for: tile))
    }

    private func accessibilityId(for tile: BentoTile) -> String {
        switch tile.kind {
        case .allReciters: return "explore_tile_all_reciters"
        case .allSurahs: return "explore_tile_all_surahs"
        case let .systemPlaylist(meta): return "explore_playlist_\(meta.id)"
        }
    }

    private func bentoTileCard(tile: BentoTile, height: CGFloat?, isTablet: Bool) -> some View {
        let baseColor = Color(bayaanHex: tile.colorHex)
        let tintAlpha = theme.isDarkMode ? 0.32 : 0.14
        let borderAlpha = theme.isDarkMode ? 0.55 : 0.45
        let radius = BayaanScale.ms(20)

        return VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
            Text(tile.title)
                .font(BayaanFont.ui(
                    size: isTablet ? BayaanScale.ms(16) : BayaanScale.ms(14),
                    weight: .bold,
                    language: language
                ))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.leading)
                .lineLimit(2)

            if let subtitle = tile.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(BayaanFont.ui(
                        size: isTablet ? BayaanScale.ms(12) : BayaanScale.ms(11),
                        weight: .regular,
                        language: language
                    ))
                    .foregroundStyle(theme.text.opacity(0.68))
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, BayaanScale.ms(14))
        .padding(.top, BayaanScale.ms(14))
        .padding(.bottom, BayaanScale.ms(10))
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height ?? .infinity, alignment: .topLeading)
        .m5GlassCard(
            cornerRadius: radius,
            fallbackFill: baseColor.opacity(tintAlpha),
            fallbackBorder: baseColor.opacity(borderAlpha),
            fallbackBorderWidth: 1.5,
            tintOverlay: baseColor.opacity(tintAlpha)
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(baseColor.opacity(borderAlpha), lineWidth: 1.5)
        )
    }

    @ViewBuilder
    private func destinationView(for destination: ExploreDestination) -> some View {
        let zoomNamespace = activeZoomNamespace
        switch destination {
        case let .allReciters(sourceID):
            Group {
                if let player {
                    BrowseAllRecitersView(
                        engine: engine,
                        player: player,
                        collectionStore: collectionStore,
                        downloadExecutor: downloadExecutor,
                        onOpenSurahInMushaf: onOpenSurahInMushaf
                    )
                } else {
                    Text(language == .ar ? "مشغل الصوت غير متاح" : "Audio player unavailable")
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .bayaanZoomDestination(sourceID: sourceID, in: zoomNamespace)

        case let .allSurahs(sourceID):
            BrowseAllSurahsView(
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                onOpenSurahInMushaf: onOpenSurahInMushaf
            )
            .bayaanZoomDestination(sourceID: sourceID, in: zoomNamespace)

        case let .systemPlaylist(id, sourceID):
            Group {
                if let meta = engine.getSystemPlaylist(id: id) ?? playlists.first(where: { $0.id == id }) {
                    SystemPlaylistDetailView(
                        playlist: meta,
                        engine: engine,
                        player: player,
                        collectionStore: collectionStore,
                        downloadExecutor: downloadExecutor,
                        onOpenSurahInMushaf: onOpenSurahInMushaf
                    )
                } else {
                    Text(language == .ar ? "القائمة غير متاحة" : "Playlist unavailable")
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .bayaanZoomDestination(sourceID: sourceID, in: zoomNamespace)
        }
    }
}

// MARK: - System Playlist Texts

enum SystemPlaylistText {
    /// The app name stays "Bayaan" in every language, as in the playlist titles (`config/branding.js`).
    static func curatedBadge(engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
        BayaanLocalizedText.tWith(
            engine,
            "collection:systemPlaylist.curatedBadge",
            params: [TranslationParam(key: "appName", value: "Bayaan")],
            language: language,
            en: "{{appName}} Curated",
            ar: "مختارات {{appName}}"
        )
    }

    static func withReciter(_ name: String, engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
        BayaanLocalizedText.tWith(
            engine,
            "collection:systemPlaylist.withReciter",
            params: [TranslationParam(key: "reciter", value: name)],
            language: language,
            en: "with {{reciter}}",
            ar: "بصوت {{reciter}}"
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
        let requiredIds = Set(playlist.surahIds)
        let isArabic = language == .ar

        let result = await Task.detached(priority: .userInitiated) { () -> (ResolvedPlaylistReciterModel?, [CatalogReciter]) in
            let resolved = try? eng.resolveReciterForSystemPlaylist(playlistId: pid)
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

// MARK: - Browse All Surahs (`develop-ref/components/browse/BrowseSurahs.tsx` 1:1)

/// Exact 1:1 port of `BrowseSurahs.tsx`:
/// - Rust-powered fuzzy surah search via `engine.searchSurahs(query:limit:cancel:)` with `EngineCancellationToken`
/// - 3-way sort pills (`Asc` / `Desc` / `Rev`) + Card / List toggle backed by Rust `buildSurahListItems`
/// - Suppresses Juz headers while searching
public struct BrowseAllSurahsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer?
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenSurahInMushaf: ((UInt16) -> Void)?

    @State private var searchQuery: String = ""
    @State private var sortOption: SurahBrowseSortOption = .asc
    @State private var viewMode: SurahBrowseViewMode = .card
    @State private var cachedSurahMap: [UInt16: SurahMeta] = [:]
    @State private var filteredSurahIds: [UInt16]? = nil
    @State private var searchTask: Task<Void, Never>?
    @State private var activeCancelToken: (any EngineCancellationToken)?

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer?,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenSurahInMushaf: ((UInt16) -> Void)? = nil
    ) {
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onOpenSurahInMushaf = onOpenSurahInMushaf
    }

    private var surahMap: [UInt16: SurahMeta] {
        cachedSurahMap
    }

    private var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var sortModeKind: SurahSortModeKind {
        switch sortOption {
        case .asc: return .asc
        case .desc: return .desc
        case .revelation: return .revelation
        }
    }

    public var body: some View {
        let map = surahMap
        let isTablet = BayaanScale.isTablet || sizeClass == .regular
        let colsCount: UInt32 = viewMode == .card ? (isTablet ? 4 : 2) : 1
        let built: BuiltSurahListModel = {
            if isSearching, let filteredSurahIds {
                return engine.buildSurahListItemsPreservingOrder(
                    surahIds: filteredSurahIds,
                    isListView: viewMode == .list,
                    numColumns: colsCount,
                    juzHeaders: false
                )
            }
            return engine.buildSurahListItems(
                mode: sortModeKind,
                surahIdsOverride: nil,
                isListView: viewMode == .list,
                numColumns: colsCount,
                juzHeaders: !isSearching && sortModeKind.showsJuzHeaders
            )
        }()

        ScrollView(.vertical, showsIndicators: false) {
            CollectionMaxWidthContainer(maxWidth: contentMaxWidth) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if built.items.isEmpty {
                        ContentUnavailableView.search(text: searchQuery)
                            .padding(.vertical, 48)
                    } else if viewMode == .card {
                        surahGrid(items: built.items, map: map, isTablet: isTablet)
                    } else {
                        surahRows(items: built.items, map: map)
                    }
                }
            }
            .padding(.bottom, 108)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            CollectionMaxWidthContainer(maxWidth: contentMaxWidth) { controlsBar }
                .background(theme.background)
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(
            BayaanLocalizedText.t(
                engine,
                "home:browse.allSurahs",
                language: language,
                en: "All Surahs",
                ar: "جميع السور"
            )
        )
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        #endif
        .searchable(
            text: $searchQuery,
            prompt: BayaanLocalizedText.t(
                engine,
                "home:browse.searchSurahs",
                language: language,
                en: "Search surahs...",
                ar: "ابحث عن سورة…"
            )
        )
        .onAppear {
            if cachedSurahMap.isEmpty {
                cachedSurahMap = Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0) })
            }
        }
        .modifier(SurahBrowsePreferencesLoader { loadPersistedPreferences() })
        .onChange(of: searchQuery) { _, newValue in
            runSurahSearch(newValue)
        }
        .onDisappear {
            activeCancelToken?.cancel()
            searchTask?.cancel()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browse_surahs_screen")
    }

    /// On iPad the list keeps a readable column, while the card grid uses the whole pane.
    private var contentMaxWidth: CGFloat {
        viewMode == .list ? 720 : .infinity
    }

    private func surahGrid(items: [SurahListRowModel], map: [UInt16: SurahMeta], isTablet: Bool) -> some View {
        let orderedSurahs = items.flatMap { row -> [SurahMeta] in
            switch row {
            case .juzHeader: return []
            case let .surahRow(ids, _, _, _): return ids.compactMap { map[$0] }
            }
        }
        let gridCols: [GridItem] = isTablet
            ? [GridItem(.adaptive(minimum: BayaanScale.ms(150)), spacing: BayaanScale.ms(12))]
            : [
                GridItem(.flexible(), spacing: BayaanScale.ms(12)),
                GridItem(.flexible(), spacing: BayaanScale.ms(12)),
            ]

        return LazyVGrid(columns: gridCols, spacing: BayaanScale.ms(12)) {
            // No now-playing mark: these cards stand for the surah, not for one recitation of it.
            ForEach(orderedSurahs) { surah in
                SurahGridCardView(
                    surah: surah,
                    theme: theme,
                    language: language,
                    engine: engine,
                    onTap: { handleSurahTap(surah) },
                    onPlayAudio: {
                        player?.playSurahRespectingReciterChoice(surah, sheetCoordinator: sheetCoordinator)
                    },
                    onOpenMushaf: onOpenSurahInMushaf.map { open in { open(surah.id) } }
                )
            }
        }
        .padding(.horizontal, BayaanScale.ms(16))
    }

    private func surahRows(items: [SurahListRowModel], map: [UInt16: SurahMeta]) -> some View {
        ForEach(items) { row in
            switch row {
            case let .juzHeader(juz, _, labelEn, labelAr, _):
                Text(M5Formatting.juzLabel(juz: juz, labelEn: labelEn, labelAr: labelAr, language: language))
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .bold, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .padding(.horizontal, BayaanScale.ms(16))
                    .padding(.top, BayaanScale.ms(14))
                    .padding(.bottom, BayaanScale.ms(6))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.background)
                    .accessibilityIdentifier("browse_surahs_juz_header_\(juz)")

            case let .surahRow(ids, _, _, _):
                ForEach(ids, id: \.self) { sid in
                    if let surah = map[sid] {
                        SurahItemRowView(
                            surah: surah,
                            engine: engine,
                            isCurrentTrack: player?.playbackState.currentTrack?.surah == surah.id,
                            isPlaying: (player?.isActivelyPlaying ?? false)
                                && player?.playbackState.currentTrack?.surah == surah.id,
                            accessibilityIdPrefix: "browse_surah_row",
                            pressAction: .play,
                            onPress: { handleSurahTap(surah) }
                        ) {
                            Button {
                                player?.playSurahRespectingReciterChoice(surah, sheetCoordinator: sheetCoordinator)
                            } label: {
                                Label(
                                    BayaanLocalizedText.t(
                                        engine,
                                        "sheets:options.playNow",
                                        language: language,
                                        en: "Play Now",
                                        ar: "تشغيل الآن"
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
                        }
                    }
                }
            }
        }
    }

    private var controlsBar: some View {
        HStack(spacing: BayaanScale.ms(8)) {
            HStack(spacing: BayaanScale.ms(6)) {
                ForEach(SurahBrowseSortOption.allCases) { option in
                    let isActive = sortOption == option
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            sortOption = option
                        }
                        SurahBrowsePreferences.save(option, engine: engine)
                    } label: {
                        HStack(spacing: BayaanScale.ms(4)) {
                            M5FeatherIconView(
                                featherGlyph(for: option),
                                size: BayaanScale.ms(13),
                                color: isActive ? theme.text : theme.textSecondary.opacity(0.6)
                            )
                            Text(option.localizedLabel(language: language))
                                .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .semibold, language: language))
                        }
                        .foregroundStyle(isActive ? theme.text : theme.textSecondary.opacity(0.6))
                        .padding(.horizontal, BayaanScale.ms(10))
                        .padding(.vertical, BayaanScale.ms(6))
                        .background(
                            isActive ? theme.text.opacity(0.10) : Color.clear,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("browse_surahs_sort_\(option.rawValue)")
                }
            }

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    let next: SurahBrowseViewMode = (viewMode == .card) ? .list : .card
                    viewMode = next
                    SurahBrowsePreferences.save(next, engine: engine)
                }
            } label: {
                M5FeatherIconView(
                    viewMode == .card ? .list : .grid,
                    size: BayaanScale.ms(18),
                    color: theme.text
                )
                .frame(width: BayaanScale.ms(34), height: BayaanScale.ms(34))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                viewMode == .card
                    ? (language == .ar ? "عرض القائمة" : "List view")
                    : (language == .ar ? "عرض البطاقات" : "Card view")
            )
            .accessibilityIdentifier("browse_surahs_view_toggle")
        }
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.vertical, BayaanScale.ms(10))
    }

    private func featherGlyph(for option: SurahBrowseSortOption) -> M5FeatherGlyph {
        switch option {
        case .asc: return .arrowUp
        case .desc: return .arrowDown
        case .revelation: return .calendar
        }
    }

    private func handleSurahTap(_ surah: SurahMeta) {
        if let player {
            player.playSurahRespectingReciterChoice(surah, sheetCoordinator: sheetCoordinator)
        } else {
            onOpenSurahInMushaf?(surah.id)
        }
    }

    private func loadPersistedPreferences() {
        if let savedMode = SurahBrowsePreferences.viewMode(engine: engine), savedMode != viewMode {
            viewMode = savedMode
        }
        if let savedSort = SurahBrowsePreferences.sortOption(engine: engine), savedSort != sortOption {
            sortOption = savedSort
        }
    }

    private func runSurahSearch(_ raw: String) {
        activeCancelToken?.cancel()
        searchTask?.cancel()
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            filteredSurahIds = nil
            return
        }
        let eng = engine
        let token = eng.createCancellationToken()
        activeCancelToken = token
        searchTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: 150_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled, !token.isCancelled else { return }
            let ids: [UInt16]? = await Task.detached(priority: .userInitiated) {
                guard !Task.isCancelled, !token.isCancelled else { return nil }
                do {
                    let hits = try eng.searchSurahs(query: trimmed, limit: nil, cancel: token)
                    return hits.map(\.surahId)
                } catch BayaanError.cancelled {
                    return nil
                } catch {
                    return nil
                }
            }.value
            guard !Task.isCancelled, !token.isCancelled, let ids else { return }
            self.filteredSurahIds = ids
        }
    }
}

public extension SurahBrowseSortOption {
    func localizedLabel(language: LanguageCode) -> String {
        guard language == .ar else { return label }
        switch self {
        case .asc: return "تصاعدي"
        case .desc: return "تنازلي"
        case .revelation: return "النزول"
        }
    }

    var sortModeKind: SurahSortModeKind {
        switch self {
        case .asc: return .asc
        case .desc: return .desc
        case .revelation: return .revelation
        }
    }
}
