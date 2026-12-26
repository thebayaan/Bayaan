import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - 1. BrowseAllHero (`components/hero/BrowseAllHero.tsx` 1:1)

/// 150pt animated 20-column drifting mosaic hero navigating to Browse All Reciters.
public struct HomeBrowseAllHeroView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace
    @Environment(\.bayaanPageIsUnseen) private var isUnseen

    public let model: BrowseAllHeroCardModel
    public let sessionSeed: Int64
    public let isScreenActive: Bool
    public let engine: (any BayaanEngineProtocol)?
    public let localizedLabel: String?
    public let localizedTitle: String?
    public let zoomSourceID: String?
    public let onPress: () -> Void

    @State private var startDate: Date = Date()

    public init(
        model: BrowseAllHeroCardModel,
        sessionSeed: Int64,
        isScreenActive: Bool = true,
        engine: (any BayaanEngineProtocol)? = nil,
        localizedLabel: String? = nil,
        localizedTitle: String? = nil,
        zoomSourceID: String? = nil,
        onPress: @escaping () -> Void
    ) {
        self.model = model
        self.sessionSeed = sessionSeed
        self.isScreenActive = isScreenActive
        self.engine = engine
        self.localizedLabel = localizedLabel
        self.localizedTitle = localizedTitle
        self.zoomSourceID = zoomSourceID
        self.onPress = onPress
    }

    private static let arabicBrowseAllVariants: [(label: String, title: String)] = [
        ("جميع القرّاء", "تصفّح المكتبة كاملة"),
        ("تصفّح الأصوات", "استكشف جميع القرّاء"),
        ("اكتشف", "كل الأصوات في مكان واحد"),
        ("المكتبة كاملة", "عالم من التلاوات"),
        ("استكشف", "جميع القرّاء بانتظارك"),
        ("تصفّح", "كل القرّاء بلمسة واحدة"),
    ]

    private func resolvedBrowseLabel() -> String {
        if let localizedLabel, !localizedLabel.isEmpty {
            return localizedLabel
        }
        let key = model.labelI18nKey.contains(":") ? model.labelI18nKey : "home:\(model.labelI18nKey)"
        let fallbackAr = Self.arabicBrowseAllVariants[Int(model.variantIndex) % Self.arabicBrowseAllVariants.count].label
        return BayaanLocalizedText.t(engine, key, language: language, en: model.labelEn, ar: fallbackAr)
    }

    private func resolvedBrowseTitle() -> String {
        if let localizedTitle, !localizedTitle.isEmpty {
            return localizedTitle
        }
        let key = model.titleI18nKey.contains(":") ? model.titleI18nKey : "home:\(model.titleI18nKey)"
        let fallbackAr = Self.arabicBrowseAllVariants[Int(model.variantIndex) % Self.arabicBrowseAllVariants.count].title
        return BayaanLocalizedText.t(engine, key, language: language, en: model.titleEn, ar: fallbackAr)
    }

    private static let tileColors: [Color] = [
        Color(bayaanHex: "#fbbf24"),
        Color(bayaanHex: "#ef4444"),
        Color(bayaanHex: "#8b5cf6"),
        Color(bayaanHex: "#34d399"),
        Color(bayaanHex: "#38bdf8"),
        Color(bayaanHex: "#ec4899"),
        Color(bayaanHex: "#f97316"),
        Color(bayaanHex: "#06b6d4"),
        Color(bayaanHex: "#a78bfa"),
        Color(bayaanHex: "#fb923c"),
        Color(bayaanHex: "#4ade80"),
        Color(bayaanHex: "#f472b6"),
    ]

    /// Exact 20 column speeds (ms) and start offsets matching `BrowseAllHero.tsx:71-92`.
    private static let columnConfigs: [(speedMs: Double, startOffset: CGFloat)] = [
        (180_000, 0), (200_000, 30), (160_000, 60), (210_000, 15),
        (190_000, 45), (170_000, 70), (220_000, 25), (185_000, 55),
        (195_000, 10), (175_000, 40), (205_000, 65), (165_000, 20),
        (215_000, 50), (180_000, 35), (200_000, 5), (190_000, 60),
        (170_000, 22), (210_000, 48), (185_000, 12), (195_000, 58),
    ]

    private struct TileSpec: Sendable {
        let colorIndex: Int
        let alpha: Double
    }

    private static func generateColumnTiles(seed: Int64, colIndex: Int, count: Int) -> [TileSpec] {
        var s = Int64(truncatingIfNeeded: seed) &+ Int64(colIndex * 7919)
        func nextRand() -> Double {
            s = (s &* 16807 &+ 11) % 2_147_483_647
            if s < 0 { s += 2_147_483_647 }
            return Double(s & 0x7FFF_FFFF) / 2_147_483_647.0
        }
        var tiles: [TileSpec] = []
        tiles.reserveCapacity(count)
        for _ in 0..<count {
            let colorIndex = Int(floor(nextRand() * Double(tileColors.count))) % tileColors.count
            let alpha = 0.15 + nextRand() * 0.25
            tiles.append(TileSpec(colorIndex: colorIndex, alpha: alpha))
        }
        return tiles
    }

    private struct MosaicCacheKey: Hashable {
        let seed: Int64
        let columns: Int
        let tilesPerColumn: Int
    }

    @MainActor
    private static var mosaicCache: [MosaicCacheKey: [[TileSpec]]] = [:]

    @MainActor
    private static func cachedColumns(seed: Int64, columnsCount: Int, tilesPerColumn: Int) -> [[TileSpec]] {
        let key = MosaicCacheKey(seed: seed, columns: columnsCount, tilesPerColumn: tilesPerColumn)
        if let cached = mosaicCache[key] {
            return cached
        }
        let generated = (0..<columnsCount).map { col in
            generateColumnTiles(seed: seed, colIndex: col, count: tilesPerColumn)
        }
        if mosaicCache.count >= 8 {
            mosaicCache.removeAll(keepingCapacity: true)
        }
        mosaicCache[key] = generated
        return generated
    }

    public var body: some View {
        let isDark = theme.isDarkMode
        let heroTheme = model.theme
        let bg = Color(bayaanHex: isDark ? heroTheme.bgStart : heroTheme.bgLightStart)
        let labelColor = Color(bayaanHex: isDark ? heroTheme.accentDim : heroTheme.accentDark)
        let titleColor = Color(bayaanHex: isDark ? heroTheme.accentLight : heroTheme.accentDark)
        let chevronColor = Color(bayaanHex: isDark ? heroTheme.accent : heroTheme.accentDark)
        let tileOpacity: Double = isDark ? 0.12 : 0.18

        let cardHeight = BayaanScale.ms(CGFloat(model.heightPt > 0 ? model.heightPt : 150))
        let radius = BayaanScale.ms(CGFloat(model.borderRadiusPt > 0 ? model.borderRadiusPt : 20))
        let tileSize = BayaanScale.ms(16)
        let tileRadius = BayaanScale.ms(3)
        let tileGap = BayaanScale.ms(3)
        let tileStep = tileSize + tileGap
        let tilesPerColumn = max(12, Int(ceil(cardHeight / tileStep)) + 4)
        let columnsCount = min(Self.columnConfigs.count, max(1, Int(model.animatedColumnCount)))
        let precomputedColumns = Self.cachedColumns(
            seed: sessionSeed,
            columnsCount: columnsCount,
            tilesPerColumn: tilesPerColumn
        )

        let rawLabel = resolvedBrowseLabel()
        let labelText = language.isRTL ? rawLabel : rawLabel.uppercased()
        let titleText = resolvedBrowseTitle()

        Button(action: onPress) {
            ZStack(alignment: .bottomLeading) {
                bg

                TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !isScreenActive || isUnseen || reduceMotion)) { timeline in
                    let elapsedMs = max(0, timeline.date.timeIntervalSince(startDate) * 1000.0)
                    Canvas { ctx, size in
                        let totalMosaicWidth = CGFloat(columnsCount) * tileSize + CGFloat(max(0, columnsCount - 1)) * tileGap
                        let originX = (size.width - totalMosaicWidth) * 0.5
                        let singleSetHeight = CGFloat(tilesPerColumn) * tileStep

                        for col in 0..<columnsCount {
                            let cfg = Self.columnConfigs[col]
                            let progress = reduceMotion ? 0.0 : (elapsedMs / cfg.speedMs)
                            let rawScroll = cfg.startOffset + CGFloat(progress) * singleSetHeight
                            let offset = rawScroll.truncatingRemainder(dividingBy: singleSetHeight)
                            let x = originX + CGFloat(col) * tileStep
                            guard x + tileSize >= 0 && x <= size.width else { continue }
                            let tiles = precomputedColumns[col]

                            for pass in 0..<2 {
                                let baseY = CGFloat(pass) * singleSetHeight - offset
                                for (row, tile) in tiles.enumerated() {
                                    let y = baseY + CGFloat(row) * tileStep
                                    if y + tileSize < 0 || y > size.height { continue }
                                    let rect = CGRect(x: x, y: y, width: tileSize, height: tileSize)
                                    let path = Path(roundedRect: rect, cornerRadius: tileRadius, style: .continuous)
                                    ctx.fill(
                                        path,
                                        with: .color(Self.tileColors[tile.colorIndex].opacity(tile.alpha * tileOpacity))
                                    )
                                }
                            }
                        }
                    }
                    .allowsHitTesting(false)
                }

                HStack(alignment: .bottom, spacing: 0) {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                        Text(labelText)
                            .font(BayaanFont.ui(size: BayaanScale.ms(9), weight: .bold, language: language))
                            .tracking(BayaanTypographyRegistry.safeTracking(1.2, for: language))
                            .foregroundStyle(labelColor)
                            .lineLimit(1)

                        Text(titleText)
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                            .foregroundStyle(titleColor)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HeroChevronShape()
                        .stroke(
                            chevronColor,
                            style: StrokeStyle(
                                lineWidth: 2.5 * (BayaanScale.ms(16) / 24.0),
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                        .frame(width: BayaanScale.ms(16), height: BayaanScale.ms(16))
                        // SwiftUI can mirror a shape by itself in a right-to-left layout. Keep it
                        // left-to-right so that the scale below is the only flip.
                        .environment(\.layoutDirection, .leftToRight)
                        .scaleEffect(x: language.isRTL ? -1 : 1, y: 1)
                        .padding(.leading, BayaanScale.ms(8))
                        .padding(.bottom, BayaanScale.ms(2))
                }
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.bottom, BayaanScale.ms(14))
            }
            .frame(maxWidth: .infinity)
            .frame(height: cardHeight)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .bayaanZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: radius)
        }
        .buttonStyle(BayaanHomeHeroPressStyle(scaleTo: 0.98))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(labelText), \(titleText)")
        .accessibilityIdentifier("home_browse_all_hero")
    }
}

private struct HeroChevronShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        var p = Path()
        p.move(to: CGPoint(x: 9 * sx, y: 6 * sy))
        p.addLine(to: CGPoint(x: 15 * sx, y: 12 * sy))
        p.addLine(to: CGPoint(x: 9 * sx, y: 18 * sy))
        return p
    }
}
