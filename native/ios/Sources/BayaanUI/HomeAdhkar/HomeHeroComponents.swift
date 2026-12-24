import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Launch Session

/// What Home keeps from launch to exit. The iPad shell builds a new `HomeView` on every tab
/// switch, so this cannot be view state.
enum HomeSession {
    /// Picks the hero colours, hero copy and shelf order (`SESSION_SEED` in `heroThemes.ts`).
    static let seed: Int64 = makeSeed(arguments: ProcessInfo.processInfo.arguments, now: Date())

    static func makeSeed(arguments: [String], now: Date) -> Int64 {
        if let idx = arguments.firstIndex(of: "-BayaanHomeSeed"),
           idx + 1 < arguments.count,
           let seed = Int64(arguments[idx + 1]) {
            return seed
        }
        return Int64(now.timeIntervalSince1970 * 1000)
    }

    private static let openCountPreferenceKey = "home.reciters_view_open_count"

    @MainActor private static var countedOpens: UInt32?

    /// How many launches have opened Home, this one included. Counts this launch on the first call.
    @MainActor
    static func openCount(engine: any BayaanEngineProtocol) -> UInt32 {
        if let countedOpens { return countedOpens }
        let count = recordOpen(engine: engine)
        countedOpens = count
        return count
    }

    static func recordOpen(engine: any BayaanEngineProtocol) -> UInt32 {
        let stored = (try? engine.getPreference(key: openCountPreferenceKey))
            .flatMap { UInt32($0) } ?? 0
        let next = stored &+ 1
        try? engine.setPreference(
            key: openCountPreferenceKey,
            value: String(next),
            updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        return next
    }
}

// MARK: - Responsive Spacing & Grid Helpers (`utils/gridLayout.ts` 1:1)

public struct HomePageSpacing: Hashable, Sendable {
    public let margin: CGFloat
    public let gap: CGFloat

    /// Exact breakpoints matching `utils/gridLayout.ts:85-89`:
    /// - `width >= 1280`: margin 40, gap 24
    /// - `width >= 900`: margin 32, gap 20
    /// - `width < 900`: margin 24, gap 16
    public static func forWindowWidth(_ width: CGFloat) -> HomePageSpacing {
        if width >= 1280 {
            return HomePageSpacing(margin: 40, gap: 24)
        }
        if width >= 900 {
            return HomePageSpacing(margin: 32, gap: 20)
        }
        return HomePageSpacing(margin: 24, gap: 16)
    }
}

public enum HomeShelfSizing {
    /// Every iPad pane, however narrow (`useResponsive.ts`), and any other pane that is wide enough.
    static func usesTabletLayout(paneWidth: CGFloat, isPad: Bool) -> Bool {
        isPad || paneWidth >= 700
    }

    /// Aspect-preserving iPad shelf card sizing (`components/RecitersView.tsx:128-136`):
    /// `cardSize(shelf, phoneW, phoneH) => { width: shelf.cardWidth, height: (shelf.cardWidth * phoneH) / phoneW }`
    public static func cardSize(
        tabletLayout: IpadShelfLayoutModel?,
        phoneWidth: CGFloat,
        phoneHeight: CGFloat
    ) -> CGSize {
        guard let shelf = tabletLayout, shelf.cardWidth > 0, phoneWidth > 0 else {
            return CGSize(width: phoneWidth, height: phoneHeight)
        }
        let width = CGFloat(shelf.cardWidth)
        let height = (width * phoneHeight) / phoneWidth
        return CGSize(width: width, height: height)
    }

    /// Exact `computeGridLayout` (`utils/gridLayout.ts:29-48`).
    public static func computeGridLayout(
        containerWidth: CGFloat,
        minCardWidth: CGFloat,
        horizontalPadding: CGFloat,
        gap: CGFloat,
        minColumns: Int = 2
    ) -> (columns: Int, itemWidth: CGFloat) {
        let available = max(0, containerWidth - horizontalPadding * 2)
        let fit = Int(floor((available + gap) / max(1, minCardWidth + gap)))
        let columns = max(minColumns, fit)
        let itemWidth = max(0, (available - gap * CGFloat(columns - 1)) / CGFloat(columns))
        return (columns, itemWidth)
    }
}

// MARK: - Exact `MushafiIcon` SVG (`components/Icons.tsx:654-692`)

public struct MushafiIconView: View {
    public let size: CGFloat
    public let color: Color

    public init(size: CGFloat, color: Color) {
        self.size = size
        self.color = color
    }

    private static let outerBookPath =
        "M791.90 882.16C783.40 884.99 766.61 889.59 766.00 874.76Q765.68 867.00 766.02 860.75C766.36 854.64 769.87 853.69 775.66 852.35Q794.92 847.93 803.60 829.46Q808.76 818.49 807.24 805.97C805.01 787.72 791.83 773.34 774.77 766.94Q763.91 762.86 751.00 762.82Q730.43 762.76 223.02 762.77C217.38 762.77 210.29 762.63 204.91 760.36Q189.02 753.66 185.71 736.91C184.58 731.20 184.96 723.48 184.96 715.63Q184.99 431.86 184.96 135.00C184.96 128.78 185.09 123.09 187.39 117.88Q193.13 104.92 207.30 101.18Q211.94 99.96 222.38 99.99Q239.73 100.03 751.38 99.98Q778.27 99.98 782.08 100.54C812.20 105.00 837.24 129.09 843.44 159.15Q844.80 165.76 844.80 187.44Q844.78 766.00 844.77 807.75Q844.76 829.87 833.88 847.62C824.13 863.53 809.53 876.31 791.90 882.16Z"

    private static let ornamentFramePath =
        "M638.77 556.54Q637.26 561.42 636.36 564.41C628.85 589.34 606.62 608.44 582.15 615.67Q577.17 617.14 569.84 618.61Q565.79 619.42 564.22 623.26Q553.31 649.88 527.92 663.68C516.50 669.89 504.57 676.15 499.89 688.64C497.43 695.22 495.19 700.51 489.32 702.99C483.94 705.27 478.15 702.81 474.88 698.33Q473.15 695.97 470.60 689.18C467.57 681.09 460.74 674.51 453.59 670.17Q446.22 665.69 436.80 659.70Q415.92 646.43 406.96 623.57C405.45 619.71 403.00 618.64 398.79 617.80Q391.96 616.44 389.11 615.64C365.28 608.99 345.08 592.17 336.02 568.97Q335.37 567.30 332.35 557.69C331.82 556.01 329.86 554.61 328.03 553.69Q319.04 549.16 317.88 548.40Q299.65 536.43 294.82 516.31Q293.26 509.80 293.28 494.68Q293.37 430.66 293.34 373.52Q293.33 347.72 312.13 331.97C316.56 328.25 321.95 325.71 327.69 322.94C330.99 321.35 331.71 319.72 332.81 316.03Q337.32 300.95 345.07 291.04Q362.89 268.24 391.00 260.50Q395.24 259.33 401.69 257.96C404.47 257.37 405.36 255.67 406.55 252.87Q417.27 227.73 439.09 214.30Q454.22 205.00 458.43 202.20Q463.73 198.69 468.01 192.36C470.37 188.86 471.70 183.39 473.49 180.04C476.58 174.27 482.42 170.87 488.74 172.93C496.66 175.51 497.39 183.38 500.70 189.74Q504.89 197.80 512.87 202.64Q526.42 210.83 531.47 213.99Q554.30 228.26 563.69 253.04Q565.17 256.95 568.81 257.69C572.45 258.44 577.30 259.25 580.41 260.12Q603.91 266.69 620.02 284.39C628.90 294.16 634.65 305.73 638.16 318.08Q639.02 321.10 641.64 322.33Q650.20 326.36 653.31 328.19Q666.42 335.89 672.85 349.93C677.29 359.61 678.01 368.72 677.99 380.60Q677.92 438.90 678.02 491.89Q678.06 510.00 676.57 515.99C672.16 533.80 658.72 547.92 641.17 554.06Z"

    private static let centerCirclePath =
        "M485.76 528.24C535.33 528.24 575.49 488.08 575.49 438.51C575.49 388.94 535.33 348.78 485.76 348.78C436.19 348.78 396.03 388.94 396.03 438.51C396.03 488.08 436.19 528.24 485.76 528.24Z"

    private static let ribbonPath =
        "M676.65 789.50Q701.61 789.48 729.25 789.46C733.83 789.45 737.78 790.14 740.75 793.42Q744.01 797.00 744.01 801.27Q744.09 868.01 744.13 893.25C744.13 896.95 744.03 900.75 742.56 903.75C738.83 911.34 730.78 910.88 723.74 908.00Q708.38 901.71 679.52 889.45Q678.26 888.92 676.76 888.92Q675.26 888.92 674.00 889.46Q645.16 901.78 629.82 908.10C622.78 910.99 614.73 911.47 610.99 903.89C609.51 900.89 609.40 897.09 609.40 893.39Q609.38 868.15 609.32 801.41Q609.31 797.14 612.57 793.55C615.53 790.27 619.48 789.57 624.06 789.57Q651.70 789.53 676.65 789.50Z"

    private static let pageBar1Path =
        "M213.39 805.04C213.39 798.00 219.09 792.30 226.13 792.30H569.79C576.83 792.30 582.53 798.00 582.53 805.04V812.82C582.53 819.86 576.83 825.56 569.79 825.56H226.13C219.09 825.56 213.39 819.86 213.39 812.82V805.04Z"

    private static let parsedOuter = SVGPathParser.parseRaw(outerBookPath)
    private static let parsedFrame = SVGPathParser.parseRaw(ornamentFramePath)
    private static let parsedCenter = SVGPathParser.parseRaw(centerCirclePath)
    private static let parsedRibbon = SVGPathParser.parseRaw(ribbonPath)
    private static let parsedBar1 = SVGPathParser.parseRaw(pageBar1Path)

    public var body: some View {
        Canvas { ctx, canvasSize in
            let s = min(canvasSize.width, canvasSize.height) / 1024.0
            let dx = (canvasSize.width - 1024.0 * s) * 0.5
            let dy = (canvasSize.height - 1024.0 * s) * 0.5
            let tf = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: s, y: s)

            let stroke = StrokeStyle(lineWidth: max(0.75, 2.0 * s), lineCap: .round, lineJoin: .round)

            let outer = Self.parsedOuter.applying(tf)
            ctx.fill(outer, with: .color(color))
            ctx.stroke(outer, with: .color(color), style: stroke)

            let frame = Self.parsedFrame.applying(tf)
            ctx.stroke(frame, with: .color(color), style: stroke)

            let center = Self.parsedCenter.applying(tf)
            ctx.fill(center, with: .color(color))
            ctx.stroke(center, with: .color(color), style: stroke)

            let ribbon = Self.parsedRibbon.applying(tf)
            ctx.fill(ribbon, with: .color(color))
            ctx.stroke(ribbon, with: .color(color), style: stroke)

            let bar1 = Self.parsedBar1.applying(tf)
            ctx.fill(bar1, with: .color(color))
            ctx.stroke(bar1, with: .color(color), style: stroke)

            let bar2Rect = CGRect(x: 185.79, y: 853.0, width: 396.64, height: 32.48)
            let bar2 = Path(roundedRect: bar2Rect, cornerRadius: 10, style: .continuous).applying(tf)
            ctx.fill(bar2, with: .color(color))
            ctx.stroke(bar2, with: .color(color), style: stroke)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - 1. BrowseAllHero (`components/hero/BrowseAllHero.tsx` 1:1)

/// 150pt animated 20-column drifting mosaic hero navigating to Browse All Reciters.
public struct HomeBrowseAllHeroView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace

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

                TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !isScreenActive || reduceMotion)) { timeline in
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

// MARK: - 2. RandomRecitationHero (`components/hero/RandomRecitationHero.tsx` + `FWRibbonBackground` 1:1)

/// Exact `fw-ribbon` Bezier ribbon card (`75pt` compact on phone, fills 150pt on iPad 2:1 row).
public struct HomeRandomRecitationHeroView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let model: RandomRecitationHeroCardModel
    public let fillHeight: Bool
    public let engine: (any BayaanEngineProtocol)?
    public let localizedLabel: String?
    public let localizedSubtitle: String?
    public let onPress: () -> Void

    public init(
        model: RandomRecitationHeroCardModel,
        fillHeight: Bool = false,
        engine: (any BayaanEngineProtocol)? = nil,
        localizedLabel: String? = nil,
        localizedSubtitle: String? = nil,
        onPress: @escaping () -> Void
    ) {
        self.model = model
        self.fillHeight = fillHeight
        self.engine = engine
        self.localizedLabel = localizedLabel
        self.localizedSubtitle = localizedSubtitle
        self.onPress = onPress
    }

    private static let randomVariants: [(labelKey: String, subtitleKey: String, labelAr: String, subtitleAr: String)] = [
        ("home:randomHero.shuffleListen", "home:randomHero.letQuranSurprise", "استمع عشوائيًا", "دع القرآن يفاجئك"),
        ("home:randomHero.discover", "home:randomHero.hearSomethingNew", "اكتشف", "استمع إلى شيء جديد"),
        ("home:randomHero.explore", "home:randomHero.discoverNewVoice", "استكشف", "اكتشف صوتًا جديدًا"),
        ("home:randomHero.randomRecitation", "home:randomHero.surpriseMe", "تلاوة عشوائية", "فاجئني"),
        ("home:randomHero.shuffleListen", "home:randomHero.exploreUnexpected", "استمع عشوائيًا", "استكشف غير المتوقع"),
        ("home:randomHero.randomMix", "home:randomHero.chosenForMoment", "مزيج عشوائي", "تلاوة اختيرت لهذه اللحظة"),
    ]

    public var body: some View {
        let isDark = theme.isDarkMode
        let baseBg = Color(bayaanHex: isDark ? model.darkBaseHex : model.lightBaseHex)
        let labelColor = isDark ? Color.white.opacity(0.50) : Color.black.opacity(0.45)
        let subtitleColor = isDark ? Color.white : Color(bayaanHex: "#1a1a2e")
        let radius = BayaanScale.ms(CGFloat(model.borderRadiusPt > 0 ? model.borderRadiusPt : 20))
        let padding = BayaanScale.ms(CGFloat(model.paddingPt > 0 ? model.paddingPt : 14))
        let compactHeight = BayaanScale.ms(CGFloat(model.heightPt > 0 ? model.heightPt : 75))
        let variant = Self.randomVariants[Int(model.variantIndex) % Self.randomVariants.count]
        let resolvedLabel = localizedLabel ?? BayaanLocalizedText.t(
            engine,
            variant.labelKey,
            language: language,
            en: model.labelEn,
            ar: variant.labelAr
        )
        let labelText = language.isRTL ? resolvedLabel : resolvedLabel.uppercased()
        let subtitleText = localizedSubtitle ?? BayaanLocalizedText.t(
            engine,
            variant.subtitleKey,
            language: language,
            en: model.subtitleEn,
            ar: variant.subtitleAr
        )

        Button {
            #if os(iOS)
            BayaanHaptics.impact(.medium)
            #endif
            onPress()
        } label: {
            ZStack(alignment: .leading) {
                baseBg
                FWRibbonBackgroundCanvas(isDark: isDark)
                    .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: BayaanScale.vs(2)) {
                    Text(labelText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(9), weight: .bold, language: language))
                        .tracking(BayaanTypographyRegistry.safeTracking(BayaanScale.ms(0.5), for: language))
                        .foregroundStyle(labelColor)
                        .lineLimit(1)

                    Text(subtitleText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                        .foregroundStyle(subtitleColor)
                        .lineLimit(2)
                }
                .padding(padding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
            .frame(height: fillHeight ? nil : compactHeight)
            .frame(maxHeight: fillHeight ? .infinity : nil)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
        .buttonStyle(BayaanHomeHeroPressStyle(scaleTo: 0.98))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(labelText), \(subtitleText)")
        .accessibilityIdentifier("home_random_recitation_hero")
    }
}

/// Exact 3-curve rainbow ribbon SVG (`components/hero/random-recitation/backgrounds.tsx:446-538`).
public struct FWRibbonBackgroundCanvas: View {
    public let isDark: Bool

    public init(isDark: Bool) {
        self.isDark = isDark
    }

    public var body: some View {
        Canvas { ctx, size in
            let sx = size.width / 400.0
            let sy = size.height / 85.0
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * sx, y: y * sy)
            }

            let rib1Stops: [Gradient.Stop] = [
                .init(color: Color(bayaanHex: "#8b5cf6").opacity(isDark ? 0.40 : 0.20), location: 0.00),
                .init(color: Color(bayaanHex: "#ec4899").opacity(isDark ? 0.35 : 0.15), location: 0.25),
                .init(color: Color(bayaanHex: "#38bdf8").opacity(isDark ? 0.30 : 0.15), location: 0.50),
                .init(color: Color(bayaanHex: "#34d399").opacity(isDark ? 0.35 : 0.15), location: 0.75),
                .init(color: Color(bayaanHex: "#fbbf24").opacity(isDark ? 0.30 : 0.15), location: 1.00),
            ]
            let rib2Stops: [Gradient.Stop] = [
                .init(color: Color(bayaanHex: "#34d399").opacity(isDark ? 0.20 : 0.10), location: 0.00),
                .init(color: Color(bayaanHex: "#8b5cf6").opacity(isDark ? 0.25 : 0.12), location: 0.50),
                .init(color: Color(bayaanHex: "#ec4899").opacity(isDark ? 0.20 : 0.10), location: 1.00),
            ]

            let rib1 = GraphicsContext.Shading.linearGradient(
                Gradient(stops: rib1Stops),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: size.width, y: 0)
            )
            let rib2 = GraphicsContext.Shading.linearGradient(
                Gradient(stops: rib2Stops),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: size.width, y: 0)
            )

            // Path 1: M0 55 Q50 20, 100 40 T200 35 T300 50 T400 30
            var p1 = Path()
            p1.move(to: pt(0, 55))
            p1.addQuadCurve(to: pt(100, 40), control: pt(50, 20))
            p1.addQuadCurve(to: pt(200, 35), control: pt(150, 60))
            p1.addQuadCurve(to: pt(300, 50), control: pt(250, 10))
            p1.addQuadCurve(to: pt(400, 30), control: pt(350, 90))
            ctx.drawLayer { layer in
                layer.opacity = 0.8
                layer.stroke(p1, with: rib1, style: StrokeStyle(lineWidth: 3.0 * min(sx, sy), lineCap: .round))
            }

            // Path 2: M0 65 Q80 30, 150 50 T280 45 T400 60
            var p2 = Path()
            p2.move(to: pt(0, 65))
            p2.addQuadCurve(to: pt(150, 50), control: pt(80, 30))
            p2.addQuadCurve(to: pt(280, 45), control: pt(220, 70))
            p2.addQuadCurve(to: pt(400, 60), control: pt(340, 20))
            ctx.drawLayer { layer in
                layer.opacity = 0.6
                layer.stroke(p2, with: rib2, style: StrokeStyle(lineWidth: 2.0 * min(sx, sy), lineCap: .round))
            }

            // Path 3: M0 45 Q60 70, 120 45 T240 55 T360 40 T400 50
            var p3 = Path()
            p3.move(to: pt(0, 45))
            p3.addQuadCurve(to: pt(120, 45), control: pt(60, 70))
            p3.addQuadCurve(to: pt(240, 55), control: pt(180, 20))
            p3.addQuadCurve(to: pt(360, 40), control: pt(300, 90))
            p3.addQuadCurve(to: pt(400, 50), control: pt(420, -10))
            ctx.drawLayer { layer in
                layer.opacity = 0.3
                layer.stroke(p3, with: rib1, style: StrokeStyle(lineWidth: 1.5 * min(sx, sy), lineCap: .round))
            }
        }
    }
}

// MARK: - 3. Unified HeroSection (`components/hero/HeroSection.tsx` + `RecitersHero.tsx` 1:1)

/// Phone: stacked BrowseAllHero (150pt) + vs(10) gap + RandomRecitationHero (75pt).
/// iPad: 2:1 horizontal row at BrowseAllHero height (150pt).
public struct HomeHeroSectionView: View {
    public let heroBundle: HomeHeroBundleModel
    public let isTablet: Bool
    public let paneWidth: CGFloat
    public let isScreenActive: Bool
    public let engine: (any BayaanEngineProtocol)?
    public let browseLabel: String?
    public let browseTitle: String?
    public let randomLabel: String?
    public let randomSubtitle: String?
    public let browseZoomSourceID: String?
    public let onBrowseAllReciters: () -> Void
    public let onRandomRecitation: () -> Void

    public init(
        heroBundle: HomeHeroBundleModel,
        isTablet: Bool,
        paneWidth: CGFloat,
        isScreenActive: Bool = true,
        engine: (any BayaanEngineProtocol)? = nil,
        browseLabel: String? = nil,
        browseTitle: String? = nil,
        randomLabel: String? = nil,
        randomSubtitle: String? = nil,
        browseZoomSourceID: String? = nil,
        onBrowseAllReciters: @escaping () -> Void,
        onRandomRecitation: @escaping () -> Void
    ) {
        self.heroBundle = heroBundle
        self.isTablet = isTablet
        self.paneWidth = paneWidth
        self.isScreenActive = isScreenActive
        self.engine = engine
        self.browseLabel = browseLabel
        self.browseTitle = browseTitle
        self.randomLabel = randomLabel
        self.randomSubtitle = randomSubtitle
        self.browseZoomSourceID = browseZoomSourceID
        self.onBrowseAllReciters = onBrowseAllReciters
        self.onRandomRecitation = onRandomRecitation
    }

    public var body: some View {
        // The same edge as the shelf titles and cards below (`RecitersHero.tsx`, `HeroSection.tsx`).
        let pad = BayaanScale.ms(16)
        let heroHeight = BayaanScale.ms(CGFloat(heroBundle.browseAllHero.heightPt > 0 ? heroBundle.browseAllHero.heightPt : 150))

        Group {
            if isTablet {
                let innerWidth = max(0, paneWidth - pad * 3)
                let mainWidth = innerWidth * (2.0 / 3.0)
                let randomWidth = innerWidth * (1.0 / 3.0)
                HStack(spacing: pad) {
                    HomeBrowseAllHeroView(
                        model: heroBundle.browseAllHero,
                        sessionSeed: heroBundle.sessionSeed,
                        isScreenActive: isScreenActive,
                        engine: engine,
                        localizedLabel: browseLabel,
                        localizedTitle: browseTitle,
                        zoomSourceID: browseZoomSourceID,
                        onPress: onBrowseAllReciters
                    )
                    .frame(width: mainWidth, height: heroHeight)

                    HomeRandomRecitationHeroView(
                        model: heroBundle.randomRecitationHero,
                        fillHeight: true,
                        engine: engine,
                        localizedLabel: randomLabel,
                        localizedSubtitle: randomSubtitle,
                        onPress: onRandomRecitation
                    )
                    .frame(width: randomWidth, height: heroHeight)
                }
                .padding(.horizontal, pad)
            } else {
                VStack(spacing: BayaanScale.vs(10)) {
                    HomeBrowseAllHeroView(
                        model: heroBundle.browseAllHero,
                        sessionSeed: heroBundle.sessionSeed,
                        isScreenActive: isScreenActive,
                        engine: engine,
                        localizedLabel: browseLabel,
                        localizedTitle: browseTitle,
                        zoomSourceID: browseZoomSourceID,
                        onPress: onBrowseAllReciters
                    )
                    .padding(.horizontal, pad)

                    HomeRandomRecitationHeroView(
                        model: heroBundle.randomRecitationHero,
                        fillHeight: false,
                        engine: engine,
                        localizedLabel: randomLabel,
                        localizedSubtitle: randomSubtitle,
                        onPress: onRandomRecitation
                    )
                    .padding(.horizontal, pad)
                }
            }
        }
        .padding(.bottom, BayaanScale.ms(16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_hero_section")
    }
}

// MARK: - 4. BrowseAllHeroSection ("All Surahs" w/ `MushafiIcon`, `components/hero/BrowseAllReciters.tsx` 1:1)

public struct BrowseAllHeroSection: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace

    public let model: AllSurahsHeroCardModel?
    public let isCompact: Bool
    public let engine: (any BayaanEngineProtocol)?
    public let titleOverride: String?
    public let subtitleOverride: String?
    public let zoomSourceID: String?
    public let onPress: () -> Void

    public init(
        model: AllSurahsHeroCardModel? = nil,
        isCompact: Bool = false,
        engine: (any BayaanEngineProtocol)? = nil,
        titleOverride: String? = nil,
        subtitleOverride: String? = nil,
        zoomSourceID: String? = nil,
        onPress: @escaping () -> Void
    ) {
        self.model = model
        self.isCompact = isCompact
        self.engine = engine
        self.titleOverride = titleOverride
        self.subtitleOverride = subtitleOverride
        self.zoomSourceID = zoomSourceID
        self.onPress = onPress
    }

    public var body: some View {
        let isDark = theme.isDarkMode
        let alphas: [Double] = isDark ? [0.70, 0.60, 0.50] : [0.15, 0.10, 0.05]
        let rawHexes = (model?.gradientColors.count ?? 0) >= 2
            ? model!.gradientColors
            : ["#7C3AED", "#2563EB", "#059669"]
        let colors = rawHexes.prefix(3).enumerated().map { idx, hex in
            Color(bayaanHex: hex, alpha: alphas[min(idx, alphas.count - 1)])
        }

        let radius = BayaanScale.ms(CGFloat(model?.borderRadiusPt ?? 20))
        let pad = BayaanScale.ms(CGFloat(model?.paddingPt ?? 10))
        let totalStr = engine?.formatNumber(114) ?? "114"
        let title = titleOverride ?? BayaanLocalizedText.t(
            engine,
            model?.titleI18nKey ?? "home:browse.allSurahs",
            language: language,
            en: model?.titleEn ?? "All Surahs",
            ar: "جميع السور"
        )
        let subtitle = subtitleOverride ?? BayaanLocalizedText.tWith(
            engine,
            model?.subtitleI18nKey ?? "home:hero.browseAllSurahs",
            params: [TranslationParam(key: "total", value: totalStr)],
            language: language,
            en: model?.subtitleEn ?? "Browse all 114 surahs",
            ar: "تصفّح جميع السور الـ\(totalStr)"
        )

        Button(action: onPress) {
            VStack(spacing: 0) {
                MushafiIconView(
                    size: BayaanScale.ms(isCompact ? 32 : 40),
                    color: theme.text
                )
                .padding(.bottom, BayaanScale.vs(8))

                Text(title)
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, BayaanScale.vs(4))

                Text(subtitle)
                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary.opacity(0.9))
                    .multilineTextAlignment(.center)
            }
            .padding(pad)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                LinearGradient(
                    colors: colors,
                    startPoint: UnitPoint(x: 0, y: 0.8),
                    endPoint: UnitPoint(x: 1, y: 0.2)
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .bayaanZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: radius)
        }
        .buttonStyle(BayaanHomeHeroPressStyle(scaleTo: 0.97))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(subtitle)")
        .accessibilityIdentifier("home_all_surahs_hero")
    }
}

// MARK: - 5. SavedAdhkarHero (`components/hero/SavedAdhkarHero.tsx` 1:1)

/// Hero card for Saved Adhkar (`TasbihBeadsSvg` + count + "Saved" / "Your collection").
/// Self-hides when `savedCount == 0`.
public struct SavedAdhkarHeroView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanZoomNamespace) private var zoomNamespace

    public let savedCount: Int
    public let heroTheme: HeroColorThemeModel
    public let formattedCount: String
    public let wide: Bool
    public let engine: (any BayaanEngineProtocol)?
    public let zoomSourceID: String?
    public let onPress: () -> Void

    public init(
        savedCount: Int,
        heroTheme: HeroColorThemeModel,
        formattedCount: String,
        wide: Bool = false,
        engine: (any BayaanEngineProtocol)? = nil,
        zoomSourceID: String? = nil,
        onPress: @escaping () -> Void
    ) {
        self.savedCount = savedCount
        self.heroTheme = heroTheme
        self.formattedCount = formattedCount
        self.wide = wide
        self.engine = engine
        self.zoomSourceID = zoomSourceID
        self.onPress = onPress
    }

    public var body: some View {
        if savedCount > 0 {
            let isDark = theme.isDarkMode
            let bgColors = isDark
                ? [Color(bayaanHex: heroTheme.bgStart), Color(bayaanHex: heroTheme.bgEnd)]
                : [Color(bayaanHex: heroTheme.bgLightStart), Color(bayaanHex: heroTheme.bgLightEnd)]
            let dimColor = Color(bayaanHex: isDark ? heroTheme.accentDim : heroTheme.accentDark)
            let brightColor = Color(bayaanHex: isDark ? heroTheme.accentLight : heroTheme.accentDark)
            let radius = BayaanScale.ms(20)
            let height = BayaanScale.ms(150)
            let headerTitle = BayaanLocalizedText.tPlural(
                engine,
                "home:adhkarHero.title",
                count: Int64(savedCount),
                language: language,
                en: savedCount == 1 ? "SAVED DHIKR" : "SAVED ADHKAR",
                ar: savedCount == 1 ? "ذكر محفوظ" : (savedCount == 2 ? "ذكران محفوظان" : "الأذكار المحفوظة")
            )
            let savedLabel = BayaanLocalizedText.t(
                engine,
                "home:adhkar.saved",
                language: language,
                en: "Saved",
                ar: "المحفوظة"
            )
            let yourCollectionLabel = BayaanLocalizedText.t(
                engine,
                "home:adhkarHero.yourCollection",
                language: language,
                en: "Your collection",
                ar: "مجموعتك"
            )

            Button(action: onPress) {
                ZStack {
                    LinearGradient(
                        colors: bgColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    TasbihBeadsCanvas(heroTheme: heroTheme, isDarkMode: isDark, wide: wide)
                        .allowsHitTesting(false)

                    VStack(spacing: 0) {
                        VStack(spacing: BayaanScale.ms(2)) {
                            HStack {
                                Text(headerTitle)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .bold, language: language))
                                    .tracking(BayaanTypographyRegistry.safeTracking(BayaanScale.ms(0.8), for: language))
                                    .foregroundStyle(dimColor)

                                Spacer()

                                Image(systemName: "bookmark.fill")
                                    .font(.system(size: BayaanScale.ms(17), weight: .semibold))
                                    .foregroundStyle(brightColor)
                            }

                            Text(formattedCount)
                                .font(BayaanFont.ui(size: BayaanScale.ms(30), weight: .bold, language: language))
                                .foregroundStyle(brightColor)
                                .shadow(color: Color.black.opacity(0.20), radius: 4, x: 0, y: 1)
                                .padding(.top, BayaanScale.ms(2))
                        }
                        .padding(.bottom, BayaanScale.ms(6))

                        VStack(spacing: BayaanScale.ms(1)) {
                            Text(savedLabel)
                                .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                                .foregroundStyle(brightColor)

                            Text(yourCollectionLabel)
                                .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                                .foregroundStyle(dimColor)
                                .padding(.bottom, BayaanScale.ms(6))
                        }
                    }
                    .padding(BayaanScale.ms(10))
                }
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .bayaanZoomSource(id: zoomSourceID, in: zoomNamespace, cornerRadius: radius)
            }
            .buttonStyle(BayaanHomeHeroPressStyle(scaleTo: 0.98))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(headerTitle), \(formattedCount)")
            .accessibilityIdentifier("adhkar_saved_hero")
        }
    }
}

/// Exact `TasbihBeadsSvg` (`components/hero/SavedAdhkarHero.tsx:32-135`).
private struct TasbihBeadsCanvas: View {
    let heroTheme: HeroColorThemeModel
    let isDarkMode: Bool
    let wide: Bool

    private static let leftBeads: [(cx: CGFloat, cy: CGFloat, r: CGFloat)] = [
        (85, 115, 5.0),
        (68, 95, 5.5),
        (58, 72, 5.5),
        (57, 48, 5.0),
        (65, 27, 4.5),
        (82, 12, 4.0),
    ]

    private static let rightBeads: [(cx: CGFloat, cy: CGFloat, r: CGFloat)] = [
        (315, 115, 5.0),
        (332, 95, 5.5),
        (342, 72, 5.5),
        (343, 48, 5.0),
        (335, 27, 4.5),
        (318, 12, 4.0),
    ]

    var body: some View {
        let accent = Color(bayaanHex: heroTheme.accent)
        let accentLight = Color(bayaanHex: heroTheme.accentLight)
        let accentDim = Color(bayaanHex: heroTheme.accentDim)
        let beadColors: [Color] = [accentLight, accentLight, accent, accent, accentDim, accentDim]
        let beadOpacity: Double = isDarkMode ? 0.25 : 0.30

        Canvas { ctx, size in
            let scaleX = size.width / 400.0
            let scaleY = size.height / 150.0
            let scale = wide ? min(scaleX, scaleY) : max(scaleX, scaleY)
            let dx = (size.width - 400.0 * scale) * 0.5
            let dy = (size.height - 150.0 * scale) * 0.5

            func map(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: dx + x * scale, y: dy + y * scale)
            }

            // Center radial glow (cx=200, cy=75, r=120, opacity 0.08 -> 0)
            let center = map(200, 75)
            let glowRadius = 120.0 * scale
            let glowPath = Path(ellipseIn: CGRect(
                x: center.x - glowRadius,
                y: center.y - glowRadius,
                width: glowRadius * 2,
                height: glowRadius * 2
            ))
            ctx.fill(
                glowPath,
                with: .radialGradient(
                    Gradient(colors: [accent.opacity(0.08), accent.opacity(0)]),
                    center: center,
                    startRadius: 0,
                    endRadius: glowRadius
                )
            )

            // Left & right thread strokes (strokeWidth=0.5, opacity=0.08)
            for beads in [Self.leftBeads, Self.rightBeads] {
                var thread = Path()
                for (idx, b) in beads.enumerated() {
                    let pt = map(b.cx, b.cy)
                    if idx == 0 { thread.move(to: pt) } else { thread.addLine(to: pt) }
                }
                ctx.stroke(
                    thread,
                    with: .color(accent.opacity(0.08)),
                    style: StrokeStyle(lineWidth: max(0.5, 0.5 * scale))
                )
            }

            // 6 Left + 6 Right beads
            for beads in [Self.leftBeads, Self.rightBeads] {
                for (i, b) in beads.enumerated() {
                    let pt = map(b.cx, b.cy)
                    let r = b.r * scale
                    let rect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(beadColors[i].opacity(beadOpacity)))
                }
            }
        }
    }
}

// MARK: - Spring Press Style (`damping: 20, stiffness: 400, mass: 0.5`)

public struct BayaanHomeHeroPressStyle: ButtonStyle {
    public let scaleTo: CGFloat

    public init(scaleTo: CGFloat = 0.98) {
        self.scaleTo = scaleTo
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scaleTo : 1.0)
            .animation(.interpolatingSpring(mass: 0.5, stiffness: 400, damping: 20), value: configuration.isPressed)
    }
}
