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
                .legacyNavigationBar()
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

    /// Large tiles put their text at the top, single-height ones in the middle.
    static func usesLargeText(heightMultiplier: Int, isTablet: Bool) -> Bool {
        isTablet || heightMultiplier >= 2
    }

    /// Only the iPad grid is tinted, because its tiles all have one size. A phone tile is plain glass, or
    /// before iOS 26 just the coloured outline.
    static func tintOpacity(isTablet: Bool, onGlass: Bool) -> Double? {
        guard isTablet else { return nil }
        return onGlass ? 0.32 : 0.14
    }

    private func bentoTileCard(tile: BentoTile, height: CGFloat?, isTablet: Bool) -> some View {
        let baseColor = Color(bayaanHex: tile.colorHex)
        let isLarge = Self.usesLargeText(heightMultiplier: tile.heightMultiplier, isTablet: isTablet)

        return VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
            Text(tile.title)
                .font(BayaanFont.ui(
                    size: BayaanScale.ms(isLarge ? 16 : 14),
                    weight: .bold,
                    language: language
                ))
                .tracking(language == .ar ? 0 : 0.2)
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.leading)
                .lineLimit(2)

            if let subtitle = tile.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                    .tracking(language == .ar ? 0 : 0.1)
                    .foregroundStyle(theme.textSecondary.opacity(0.9))
                    .lineLimit(1)
            }
        }
        .padding(BayaanScale.ms(16))
        .frame(
            maxWidth: .infinity,
            minHeight: height,
            maxHeight: height ?? .infinity,
            alignment: isLarge ? .topLeading : .leading
        )
        .m5GlassCard(
            cornerRadius: BayaanScale.ms(20),
            fallbackFill: Self.tintOpacity(isTablet: isTablet, onGlass: false).map { baseColor.opacity($0) } ?? .clear,
            fallbackBorder: baseColor.opacity(0.55),
            fallbackBorderWidth: 1.5,
            tintOverlay: Self.tintOpacity(isTablet: isTablet, onGlass: true).map { baseColor.opacity($0) }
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
