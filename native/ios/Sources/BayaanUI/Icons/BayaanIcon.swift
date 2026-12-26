import os
import SwiftUI

/// All 46 production Bayaan custom SVG icons, matching `Bayaan-hifz/components/Icons.tsx` & Android `BayaanIcon` 1:1.
public enum BayaanIcon: String, CaseIterable, Codable, Sendable, Identifiable {
    case home
    case search
    case collection
    case settings
    case quran
    case play
    case pause
    case previous
    case next
    case seekForward15
    case seekBackward15
    case timer
    case heart
    case `repeat`
    case repeatAll
    case repeatOne
    case queue
    case ambient
    case shuffle
    case download
    case playlist
    case check
    case trash
    case microphone
    case tafseer
    case highlight
    case star
    case makkah
    case madinah
    case share
    case copy
    case sun
    case moon
    case tasbih
    case readerOptions
    case chevronDown
    case chevronRight
    case chevronLeft
    case close
    case moreHorizontal
    case locate
    case stop
    case arrowBack
    case hifz
    case plus
    case menu

    public var id: String { rawValue }

    /// The 11 icons that ship a distinct filled variant in `Bayaan-hifz/components/Icons.tsx`.
    public static let iconsWithFilledVariant: Set<BayaanIcon> = [
        .home,
        .search,
        .collection,
        .settings,
        .quran,
        .timer,
        .heart,
        .queue,
        .ambient,
        .star,
        .hifz,
    ]

    public var hasFilledVariant: Bool {
        Self.iconsWithFilledVariant.contains(self)
    }

    private struct ResolvedKey: Hashable, Sendable {
        let icon: BayaanIcon
        let filled: Bool
    }

    private struct ResolvedCacheStorage: @unchecked Sendable {
        var entries: [ResolvedKey: [(layer: BayaanIconLayer, path: Path)]] = [:]
    }

    private static let resolvedCache = OSAllocatedUnfairLock(initialState: ResolvedCacheStorage())

    /// Builds (and caches) normalized `24x24` SwiftUI `Path` layers for this icon.
    public func resolvedPaths(filled: Bool = false) -> [(layer: BayaanIconLayer, path: Path)] {
        let key = ResolvedKey(icon: self, filled: filled)
        if let cached = Self.resolvedCache.withLock({ $0.entries[key] }) {
            return cached
        }
        let spec = BayaanIconRegistry.spec(for: self, filled: filled)
        let built = spec.layers.map { layer in
            let path = SVGPathParser.parse(
                layer.pathData,
                scale: spec.scale,
                tx: spec.tx,
                ty: spec.ty,
                mirrorXWidth: spec.mirrorXWidth
            )
            return (layer, path)
        }
        Self.resolvedCache.withLock { $0.entries[key] = built }
        return built
    }
}

/// SwiftUI `Shape` rendering a single normalized `24x24` `BayaanIcon` path scaled to `rect`.
public struct BayaanIconLayerShape: Shape {
    public let normalizedPath: Path

    public init(normalizedPath: Path) {
        self.normalizedPath = normalizedPath
    }

    /// Icons draw as authored; a caller that needs the other direction flips or swaps the glyph (`utils/rtl.ts` `flipX`).
    public var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }

    public func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        let scale = min(sx, sy)
        let dx = rect.minX + (rect.width - 24.0 * scale) / 2.0
        let dy = rect.minY + (rect.height - 24.0 * scale) / 2.0
        let transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale)
        return normalizedPath.applying(transform)
    }
}

/// Renders any of the 46 custom Bayaan SVG icons with exact stroke/fill/opacity/evenOdd semantics.
public struct BayaanIconView: View {
    public let icon: BayaanIcon
    public var size: CGFloat
    public var color: Color
    public var secondaryColor: Color?
    public var filled: Bool

    public init(
        _ icon: BayaanIcon,
        size: CGFloat = 22,
        color: Color = .primary,
        secondaryColor: Color? = nil,
        filled: Bool = false
    ) {
        self.icon = icon
        self.size = size
        self.color = color
        self.secondaryColor = secondaryColor
        self.filled = filled
    }

    /// Returns a `@Sendable` `nonisolated` `Canvas` renderer closure capturing only value types.
    ///
    /// Constructed outside `@MainActor`-isolated `View.body` so Swift 6 emits zero `@MainActor`
    /// isolation checks on the closure, preventing `_dispatch_assert_queue_fail` (`SIGTRAP`) when
    /// iOS 26 `ViewGraphDisplayLink.asyncThread` evaluates icon graphics off the main queue.
    public nonisolated static func makeLayerRenderer(
        layers: [(layer: BayaanIconLayer, path: Path)],
        rawScale: CGFloat,
        size: CGFloat,
        color: Color,
        secondaryColor: Color?
    ) -> @Sendable (inout GraphicsContext, CGSize) -> Void {
        let scaleFactor = size / 24.0
        return { context, rectSize in
            guard rectSize.width > 0, rectSize.height > 0 else { return }
            let sx = rectSize.width / 24.0
            let sy = rectSize.height / 24.0
            let fitScale = min(sx, sy)
            let dx = (rectSize.width - 24.0 * fitScale) / 2.0
            let dy = (rectSize.height - 24.0 * fitScale) / 2.0
            let transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: fitScale, y: fitScale)

            for entry in layers {
                let layer = entry.layer
                let scaledPath = entry.path.applying(transform)
                let layerColor = layer.usesSecondaryColor ? (secondaryColor ?? color) : color
                let strokeW = layer.strokeWidth * rawScale * scaleFactor

                if layer.isFilled {
                    let fillOpacity = layer.fillOpacity ?? layer.opacity
                    context.fill(
                        scaledPath,
                        with: .color(layerColor.opacity(fillOpacity)),
                        style: FillStyle(eoFill: layer.isEvenOdd)
                    )
                }
                if layer.isStroked {
                    let scaledDash = layer.dash.map { $0 * rawScale * scaleFactor }
                    context.stroke(
                        scaledPath,
                        with: .color(color.opacity(layer.opacity)),
                        style: StrokeStyle(
                            lineWidth: max(0.35, strokeW),
                            lineCap: layer.lineCap,
                            lineJoin: layer.lineJoin,
                            dash: scaledDash
                        )
                    )
                }
            }
        }
    }

    /// Builds a `nonisolated` SwiftUI `Canvas` rendering all normalized `24x24` SVG layers.
    public nonisolated static func makeLayerCanvas(
        layers: [(layer: BayaanIconLayer, path: Path)],
        rawScale: CGFloat,
        size: CGFloat,
        color: Color,
        secondaryColor: Color?
    ) -> Canvas<EmptyView> {
        let renderer = makeLayerRenderer(
            layers: layers,
            rawScale: rawScale,
            size: size,
            color: color,
            secondaryColor: secondaryColor
        )
        return Canvas(renderer: renderer)
    }

    /// Resolves `icon` layers and builds a `nonisolated` `Canvas` safely callable off `@MainActor`.
    public nonisolated static func makeLayerCanvas(
        for icon: BayaanIcon,
        size: CGFloat,
        color: Color,
        secondaryColor: Color? = nil,
        filled: Bool = false
    ) -> Canvas<EmptyView> {
        let spec = BayaanIconRegistry.spec(for: icon, filled: filled)
        let layers = icon.resolvedPaths(filled: filled)
        return makeLayerCanvas(
            layers: layers,
            rawScale: spec.scale,
            size: size,
            color: color,
            secondaryColor: secondaryColor
        )
    }

    public var body: some View {
        let spec = BayaanIconRegistry.spec(for: icon, filled: filled)
        let layers = icon.resolvedPaths(filled: filled)
        BayaanUnrolledIconLayersView(
            layers: layers,
            rawScale: spec.scale,
            size: size,
            color: color,
            secondaryColor: secondaryColor
        )
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Renders a single pre-parsed `BayaanIconLayer` using native SwiftUI vector `Shape`s (ZERO `Canvas` backing overhead).
private struct BayaanIconLayerView: View {
    let entry: (layer: BayaanIconLayer, path: Path)
    let rawScale: CGFloat
    let scaleFactor: CGFloat
    let color: Color
    let secondaryColor: Color?

    var body: some View {
        let layer = entry.layer
        let shape = BayaanIconLayerShape(normalizedPath: entry.path)
        let layerColor = layer.usesSecondaryColor ? (secondaryColor ?? color) : color
        let strokeW = max(0.35, layer.strokeWidth * rawScale * scaleFactor)

        ZStack {
            if layer.isFilled {
                shape.fill(
                    layerColor.opacity(layer.fillOpacity ?? layer.opacity),
                    style: FillStyle(eoFill: layer.isEvenOdd)
                )
            }
            if layer.isStroked {
                // `Icons.tsx`: a cut-out filled in the secondary colour is still outlined in the primary one.
                shape.stroke(
                    color.opacity(layer.opacity),
                    style: StrokeStyle(
                        lineWidth: strokeW,
                        lineCap: layer.lineCap,
                        lineJoin: layer.lineJoin,
                        dash: layer.dash.map { $0 * rawScale * scaleFactor }
                    )
                )
            }
        }
    }
}

/// Statically unrolled 16-slot layer stack replacing both `ForEach` (100% immune to the iOS 26/27
/// `ForEachState.item(at:offset:)` `SIGTRAP` crash, `RE-01`) and per-icon `Canvas` backing stores.
/// Max layer count across all 94 primary + extended Bayaan icon specs is 12; falls back to `Canvas`
/// only if a future icon exceeds 16 layers.
private struct BayaanUnrolledIconLayersView: View {
    let layers: [(layer: BayaanIconLayer, path: Path)]
    let rawScale: CGFloat
    let size: CGFloat
    let color: Color
    let secondaryColor: Color?

    var body: some View {
        let count = layers.count
        let scaleFactor = size / 24.0
        if count <= 16 {
            ZStack {
                if count > 0 { BayaanIconLayerView(entry: layers[0], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 1 { BayaanIconLayerView(entry: layers[1], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 2 { BayaanIconLayerView(entry: layers[2], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 3 { BayaanIconLayerView(entry: layers[3], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 4 { BayaanIconLayerView(entry: layers[4], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 5 { BayaanIconLayerView(entry: layers[5], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 6 { BayaanIconLayerView(entry: layers[6], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 7 { BayaanIconLayerView(entry: layers[7], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 8 { BayaanIconLayerView(entry: layers[8], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 9 { BayaanIconLayerView(entry: layers[9], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 10 { BayaanIconLayerView(entry: layers[10], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 11 { BayaanIconLayerView(entry: layers[11], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 12 { BayaanIconLayerView(entry: layers[12], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 13 { BayaanIconLayerView(entry: layers[13], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 14 { BayaanIconLayerView(entry: layers[14], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
                if count > 15 { BayaanIconLayerView(entry: layers[15], rawScale: rawScale, scaleFactor: scaleFactor, color: color, secondaryColor: secondaryColor) }
            }
        } else {
            BayaanIconView.makeLayerCanvas(
                layers: layers,
                rawScale: rawScale,
                size: size,
                color: color,
                secondaryColor: secondaryColor
            )
        }
    }
}

/// Bayaan Starburst Logo (`viewBox="0 0 1023 872"`, `UI_DESIGN_SPEC.md` §1.7).
public struct BayaanStarburstLogoShape: Shape {
    public static let pathData = "M1023 480.093H671.123L996.615 346.416L972.669 288.1L641.861 423.97L892.693 169.029L847.815 124.853L604.737 371.902L739.646 52.616L681.644 28.0892L543.008 356.172V0H479.992V351.951L346.343 26.3902L288.039 50.314L423.88 381.219L168.993 130.307L124.827 175.222L371.823 418.352L52.6049 283.414L28.0833 341.428L356.096 480.093H0V543.123H436.346L381.139 599.247L238.064 748.133L282.943 792.309L418.263 651.314L418.291 651.287L479.992 588.531V667.044V872H543.008V586.778L599.12 641.997L747.975 785.101L792.141 740.213L651.177 604.864L651.149 604.837L588.407 543.123H666.903H1023V480.093Z"

    public init() {}

    public var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }

    public func path(in rect: CGRect) -> Path {
        let raw = SVGPathParser.parseRaw(Self.pathData)
        let sx = rect.width / 1023.0
        let sy = rect.height / 872.0
        let s = min(sx, sy)
        let dx = rect.minX + (rect.width - 1023.0 * s) / 2.0
        let dy = rect.minY + (rect.height - 872.0 * s) / 2.0
        return raw.applying(CGAffineTransform(translationX: dx, y: dy).scaledBy(x: s, y: s))
    }
}

// MARK: - Extended Authoritative Icons (Feather / Ionicons / Mushaf Custom SVGs from `Icons.tsx`)

/// Companion enum preserving `BayaanIcon.allCases.count == 46` invariant while shipping 1:1
/// Feather, Ionicons, and Mushaf-specific custom SVGs from `origin/develop/components/Icons.tsx`.
public enum BayaanExtendedIcon: String, CaseIterable, Codable, Sendable, Identifiable {
    case featherShare
    case ioniconsOptionsOutline
    case ioniconsChevronDown
    case featherMoreHorizontal
    case featherBookmark
    case featherFileText
    case stackedVolumes
    case pageQuill
    case mirrorWaves
    case chainLinks
    case dualPages
    case listViewPill
    case horizontalScrollPill
    case verticalScrollPill
    case bookLayoutPill
    case fullscreenPill
    case mushafPagePill
    case featherCheck
    case featherChevronRight
    case featherChevronLeft
    case featherChevronDown
    case featherMinusCircle
    case ioniconsPlay
    case featherPlus
    case featherImage
    case featherType
    case featherLink
    case featherSidebar
    case featherSliders
    case featherRefreshCw
    case featherInfo
    case profileOutline
    case profileFilled
    case ioniconsStarOutline
    case ioniconsStarFilled

    public var id: String { rawValue }

    private struct ResolvedExtendedCacheStorage: @unchecked Sendable {
        var entries: [BayaanExtendedIcon: [(layer: BayaanIconLayer, path: Path)]] = [:]
    }

    private static let resolvedCache = OSAllocatedUnfairLock(initialState: ResolvedExtendedCacheStorage())

    public func resolvedPaths() -> [(layer: BayaanIconLayer, path: Path)] {
        if let cached = Self.resolvedCache.withLock({ $0.entries[self] }) {
            return cached
        }
        let spec = BayaanExtendedIconRegistry.spec(for: self)
        let built = spec.layers.map { layer in
            let path = SVGPathParser.parse(
                layer.pathData,
                scale: spec.scale,
                tx: spec.tx,
                ty: spec.ty,
                mirrorXWidth: spec.mirrorXWidth
            )
            return (layer, path)
        }
        Self.resolvedCache.withLock { $0.entries[self] = built }
        return built
    }
}

/// Renders any `BayaanExtendedIcon` SVG with exact stroke/fill/opacity/evenOdd semantics.
public struct BayaanExtendedIconView: View {
    public let icon: BayaanExtendedIcon
    public var size: CGFloat
    public var color: Color
    public var secondaryColor: Color?

    public init(
        _ icon: BayaanExtendedIcon,
        size: CGFloat = 20,
        color: Color = .primary,
        secondaryColor: Color? = nil
    ) {
        self.icon = icon
        self.size = size
        self.color = color
        self.secondaryColor = secondaryColor
    }

    /// Builds a `nonisolated` SwiftUI `Canvas` rendering all normalized `24x24` extended SVG layers.
    public nonisolated static func makeLayerCanvas(
        layers: [(layer: BayaanIconLayer, path: Path)],
        rawScale: CGFloat,
        size: CGFloat,
        color: Color,
        secondaryColor: Color?
    ) -> Canvas<EmptyView> {
        BayaanIconView.makeLayerCanvas(
            layers: layers,
            rawScale: rawScale,
            size: size,
            color: color,
            secondaryColor: secondaryColor
        )
    }

    /// Resolves `icon` layers and builds a `nonisolated` `Canvas` safely callable off `@MainActor`.
    public nonisolated static func makeLayerCanvas(
        for icon: BayaanExtendedIcon,
        size: CGFloat,
        color: Color,
        secondaryColor: Color? = nil
    ) -> Canvas<EmptyView> {
        let spec = BayaanExtendedIconRegistry.spec(for: icon)
        let layers = icon.resolvedPaths()
        return makeLayerCanvas(
            layers: layers,
            rawScale: spec.scale,
            size: size,
            color: color,
            secondaryColor: secondaryColor
        )
    }

    public var body: some View {
        let spec = BayaanExtendedIconRegistry.spec(for: icon)
        let layers = icon.resolvedPaths()
        BayaanUnrolledIconLayersView(
            layers: layers,
            rawScale: spec.scale,
            size: size,
            color: color,
            secondaryColor: secondaryColor
        )
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
