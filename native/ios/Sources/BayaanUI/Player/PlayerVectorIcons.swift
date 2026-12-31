import BayaanCoreModels
import CoreGraphics
import CoreText
import Foundation
import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - Digitless Seek Backward / Forward Open-Arrow SVG (`develop-ref/components/Icons.tsx:249-285`)

/// Exact digitless open circular arrow path from `develop-ref/components/Icons.tsx:249-285`
/// (`viewBox="0 0 100 100"`). `forward == false` mirrors horizontally across `x = 50`, matching
/// `transform="translate(135, -45) scale(-1, 1)"` on the `+35, +45` shifted backward path 1:1.
public struct PlayerSeekArrowShape: Shape {
    public let forward: Bool

    public init(forward: Bool) {
        self.forward = forward
    }

    public func path(in rect: CGRect) -> Path {
        let sx = rect.width / 100.0
        let sy = rect.height / 100.0

        @inline(__always)
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let mx = forward ? x : (100.0 - x)
            return CGPoint(x: rect.minX + mx * sx, y: rect.minY + y * sy)
        }

        // Ported 1:1 from `SeekForwardIcon` fill path (`Icons.tsx:258-261`):
        // M79.21 28.00 A0.22 0.22 0 00 79.36 27.63
        // C56.25 3.52 16.53 19.99 17.18 53.25
        // Q17.42 65.39 26.02 75.77
        // C28.28 78.49 31.48 80.40 33.81 82.75
        // Q36.06 85.00 34.15 88.00
        // Q34.12 88.05 34.06 88.10
        // Q31.27 90.48 28.66 88.62
        // Q13.17 77.58 9.96 60.37
        // C5.82 38.21 18.48 17.17 39.58 10.27
        // C55.63 5.01 72.65 9.49 84.38 21.42
        // A0.30 0.30 0 00 84.90 21.22
        // L85.13 14.83
        // Q85.26 11.17 89.11 11.22
        // Q89.18 11.23 89.26 11.23
        // Q92.95 11.53 92.96 15.06
        // L93.04 35.52
        // Q93.04 36.08 92.48 36.08
        // L72.22 36.02
        // Q68.54 36.01 68.21 32.41
        // Q68.19 32.22 68.19 32.13
        // Q68.20 28.25 71.72 28.17
        // L79.21 28.00 Z
        var p = Path()
        p.move(to: pt(79.21, 28.00))
        p.addLine(to: pt(79.36, 27.63))
        p.addCurve(to: pt(17.18, 53.25), control1: pt(56.25, 3.52), control2: pt(16.53, 19.99))
        p.addQuadCurve(to: pt(26.02, 75.77), control: pt(17.42, 65.39))
        p.addCurve(to: pt(33.81, 82.75), control1: pt(28.28, 78.49), control2: pt(31.48, 80.40))
        p.addQuadCurve(to: pt(34.15, 88.00), control: pt(36.06, 85.00))
        p.addQuadCurve(to: pt(34.06, 88.10), control: pt(34.12, 88.05))
        p.addQuadCurve(to: pt(28.66, 88.62), control: pt(31.27, 90.48))
        p.addQuadCurve(to: pt(9.96, 60.37), control: pt(13.17, 77.58))
        p.addCurve(to: pt(39.58, 10.27), control1: pt(5.82, 38.21), control2: pt(18.48, 17.17))
        p.addCurve(to: pt(84.38, 21.42), control1: pt(55.63, 5.01), control2: pt(72.65, 9.49))
        p.addLine(to: pt(84.90, 21.22))
        p.addLine(to: pt(85.13, 14.83))
        p.addQuadCurve(to: pt(89.11, 11.22), control: pt(85.26, 11.17))
        p.addQuadCurve(to: pt(89.26, 11.23), control: pt(89.18, 11.23))
        p.addQuadCurve(to: pt(92.96, 15.06), control: pt(92.95, 11.53))
        p.addLine(to: pt(93.04, 35.52))
        p.addQuadCurve(to: pt(92.48, 36.08), control: pt(93.04, 36.08))
        p.addLine(to: pt(72.22, 36.02))
        p.addQuadCurve(to: pt(68.21, 32.41), control: pt(68.54, 36.01))
        p.addQuadCurve(to: pt(68.19, 32.13), control: pt(68.19, 32.22))
        p.addQuadCurve(to: pt(71.72, 28.17), control: pt(68.20, 28.25))
        p.closeSubpath()
        return p
    }
}

// MARK: - Ionicons `options-outline` 3-Slider Glyph (`ControlButtons/index.tsx:115-119`)

/// Exact `Ionicons options-outline` (`viewBox="0 0 512 512"`) — 3 horizontal slider tracks with circular knobs.
public struct IoniconsOptionsOutlineIcon: View {
    public let size: CGFloat
    public let color: Color

    public init(size: CGFloat = 20, color: Color) {
        self.size = size
        self.color = color
    }

    public var body: some View {
        Canvas { context, canvasSize in
            let s = min(canvasSize.width, canvasSize.height) / 512.0
            let stroke = StrokeStyle(lineWidth: 32 * s, lineCap: .round, lineJoin: .round)

            let lines: [(CGFloat, CGFloat, CGFloat)] = [
                // Top track (knob at x=336, r=32)
                (64, 304, 128),
                (368, 448, 128),
                // Middle track (knob at x=176, r=32)
                (64, 144, 256),
                (208, 448, 256),
                // Bottom track (knob at x=336, r=32)
                (64, 304, 384),
                (368, 448, 384),
            ]
            for (x1, x2, y) in lines {
                var p = Path()
                p.move(to: CGPoint(x: x1 * s, y: y * s))
                p.addLine(to: CGPoint(x: x2 * s, y: y * s))
                context.stroke(p, with: .color(color), style: stroke)
            }

            let knobs: [(CGFloat, CGFloat)] = [(336, 128), (176, 256), (336, 384)]
            for (cx, cy) in knobs {
                let circle = Path(
                    ellipseIn: CGRect(
                        x: (cx - 32) * s,
                        y: (cy - 32) * s,
                        width: 64 * s,
                        height: 64 * s
                    )
                )
                context.stroke(circle, with: .color(color), style: stroke)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - MaterialCommunityIcons `format-size` Glyph (`PlayerParts.tsx:508-513`)

/// Exact `MaterialCommunityIcons format-size` (`viewBox="0 0 24 24"`) for iPad Reading Settings tool button.
public struct MaterialFormatSizeIcon: View {
    public let size: CGFloat
    public let color: Color

    public init(size: CGFloat = 22, color: Color) {
        self.size = size
        self.color = color
    }

    public var body: some View {
        Canvas { context, canvasSize in
            let s = min(canvasSize.width, canvasSize.height) / 24.0
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * s, y: y * s)
            }

            // Large T: M2 4 V7 H7 V19 H10 V7 H15 V4 H2 Z
            var bigT = Path()
            bigT.move(to: pt(2, 4))
            bigT.addLine(to: pt(2, 7))
            bigT.addLine(to: pt(7, 7))
            bigT.addLine(to: pt(7, 19))
            bigT.addLine(to: pt(10, 19))
            bigT.addLine(to: pt(10, 7))
            bigT.addLine(to: pt(15, 7))
            bigT.addLine(to: pt(15, 4))
            bigT.closeSubpath()

            // Small T: M21 9 H12 V12 H15 V19 H18 V12 H21 V9 Z
            var smallT = Path()
            smallT.move(to: pt(21, 9))
            smallT.addLine(to: pt(12, 9))
            smallT.addLine(to: pt(12, 12))
            smallT.addLine(to: pt(15, 12))
            smallT.addLine(to: pt(15, 19))
            smallT.addLine(to: pt(18, 19))
            smallT.addLine(to: pt(18, 12))
            smallT.addLine(to: pt(21, 12))
            smallT.closeSubpath()

            context.fill(bigT, with: .color(color))
            context.fill(smallT, with: .color(color))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Feather `info` Glyph (`PlayerOptionsSheet.tsx`)

/// Exact `Feather info` (`viewBox="0 0 24 24"`, `strokeWidth: 2`, round cap/join) for "Learn About Surah".
public struct FeatherInfoIcon: View {
    public let size: CGFloat
    public let color: Color

    public init(size: CGFloat = 18, color: Color) {
        self.size = size
        self.color = color
    }

    public var body: some View {
        Canvas { context, canvasSize in
            let s = min(canvasSize.width, canvasSize.height) / 24.0
            let stroke = StrokeStyle(lineWidth: 2.0 * s, lineCap: .round, lineJoin: .round)

            let circle = Path(ellipseIn: CGRect(x: 2 * s, y: 2 * s, width: 20 * s, height: 20 * s))
            context.stroke(circle, with: .color(color), style: stroke)

            var stem = Path()
            stem.move(to: CGPoint(x: 12 * s, y: 16 * s))
            stem.addLine(to: CGPoint(x: 12 * s, y: 12 * s))
            context.stroke(stem, with: .color(color), style: stroke)

            var dot = Path()
            dot.move(to: CGPoint(x: 12 * s, y: 8 * s))
            dot.addLine(to: CGPoint(x: 12.01 * s, y: 8 * s))
            context.stroke(dot, with: .color(color), style: stroke)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - QCF Calligraphic Surah Name (`Header.tsx:61-117` using `surah-name-qcf.ttf`)

/// Renders the ornate King Fahad Complex `surah-name-qcf.ttf` glyph (`"سُورَةُ الفَاتِحَةِ"`,
/// matching `Header.tsx:61-117` `SurahNameQCF` with `BlendMode.SrcIn` tinting) via CoreText
/// so Light, Dark, and all 14 reading themes tint the COLR/CPAL glyph cleanly.
public struct PlayerSurahNameQCFView: View {
    public let surahNumber: UInt16
    public let fontSize: CGFloat
    public let color: Color
    public let fallbackText: String

    public init(
        surahNumber: UInt16,
        fontSize: CGFloat = 22,
        color: Color,
        fallbackText: String
    ) {
        self.surahNumber = surahNumber
        self.fontSize = fontSize
        self.color = color
        self.fallbackText = fallbackText
    }

    public var body: some View {
        #if os(iOS)
        if let rendered = Self.renderGlyphImage(
            surahNumber: surahNumber,
            fontSize: fontSize,
            color: UIColor(color)
        ) {
            Image(uiImage: rendered)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: rendered.size.width, height: rendered.size.height)
        } else {
            fallbackView
        }
        #else
        fallbackView
        #endif
    }

    private var fallbackView: some View {
        let glyph = BayaanSurahCalligraphy.glyph(for: surahNumber)
        return Group {
            if !glyph.isEmpty {
                Text(glyph)
                    .font(BayaanSurahCalligraphy.font(size: fontSize + 2))
                    .foregroundStyle(color)
            } else {
                Text(fallbackText)
                    .font(BayaanFont.quranArabic(size: fontSize))
                    .foregroundStyle(color)
            }
        }
    }

    #if os(iOS)
    @MainActor
    private static let glyphCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 128
        return cache
    }()

    @MainActor
    private static func renderGlyphImage(
        surahNumber: UInt16,
        fontSize: CGFloat,
        color: UIColor
    ) -> UIImage? {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 1
        if !color.getRed(&r, green: &g, blue: &b, alpha: &a) {
            let comps = color.cgColor.components ?? []
            if comps.count >= 4 {
                r = comps[0]; g = comps[1]; b = comps[2]; a = comps[3]
            } else if comps.count >= 2 {
                r = comps[0]; g = comps[0]; b = comps[0]; a = comps[1]
            }
        }
        let cacheKey = "\(surahNumber)|\(Int((fontSize * 10).rounded()))|\(Int((r * 255).rounded()))_\(Int((g * 255).rounded()))_\(Int((b * 255).rounded()))_\(Int((a * 255).rounded()))" as NSString
        if let cached = glyphCache.object(forKey: cacheKey) {
            return cached
        }

        guard let scalar = BayaanSurahHeaderGlyphs.qcfScalar(for: surahNumber),
              let qcfFont = BayaanAssetResolver.shared.ctFont(filename: "surah-name-qcf.ttf", size: fontSize)
        else {
            return nil
        }
        var ch = UniChar(scalar.value)
        var gid: CGGlyph = 0
        guard CTFontGetGlyphsForCharacters(qcfFont, &ch, &gid, 1), gid != 0 else {
            return nil
        }
        let bbox = CTFontGetBoundingRectsForGlyphs(qcfFont, .horizontal, &gid, nil, 1)
        guard bbox.width > 1, bbox.height > 1 else {
            return nil
        }

        let pad: CGFloat = 2
        let width = min(200, ceil(bbox.width + pad * 2))
        let height = ceil(bbox.height + pad * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3.0
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        let image = renderer.image { renderCtx in
            let ctx = renderCtx.cgContext
            let bounds = CGRect(x: 0, y: 0, width: width, height: height)
            let cgColor = color.cgColor

            ctx.saveGState()
            ctx.beginTransparencyLayer(in: bounds, auxiliaryInfo: nil)

            ctx.saveGState()
            ctx.translateBy(x: width * 0.5, y: height * 0.5)
            ctx.scaleBy(x: 1.0, y: -1.0)
            ctx.setFillColor(cgColor)
            var pos = CGPoint(
                x: -(bbox.origin.x + bbox.width * 0.5),
                y: -(bbox.origin.y + bbox.height * 0.5)
            )
            CTFontDrawGlyphs(qcfFont, &gid, &pos, 1, ctx)
            ctx.restoreGState()

            ctx.setBlendMode(.sourceIn)
            ctx.setFillColor(cgColor)
            ctx.fill(bounds)
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
        glyphCache.setObject(image, forKey: cacheKey)
        return image
    }
    #endif
}

// MARK: - 3-Bar Animated `NowPlayingIndicator` (`NowPlayingIndicator.tsx` 1:1)

/// 3-bar animated equalizer matching `develop-ref/components/NowPlayingIndicator.tsx` &
/// `VISUAL_SPEC_M2_M3_M4.json:1463-1479` (`barWidth: 3, gap: 2, minH: 3, maxH: 16, r: 2, 1200ms`).
public struct PlayerNowPlayingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.bayaanPageIsUnseen) private var isUnseen

    public let isPlaying: Bool
    public let surahId: Int?

    private static let palette: [String] = [
        "#7C3AED", "#2563EB", "#059669", "#DC2626", "#EA580C",
        "#0891B2", "#BE185D", "#4F46E5", "#B45309", "#047857",
    ]

    public init(isPlaying: Bool, surahId: Int? = nil) {
        self.isPlaying = isPlaying
        self.surahId = surahId
    }

    static func colors(forSurah surahId: Int?) -> [Color] {
        let seed = abs(surahId ?? 1)
        let first = palette[seed % palette.count]
        let second = palette[(seed + 3) % palette.count]
        return [Color(bayaanHex: first), Color(bayaanHex: second)]
    }

    public var body: some View {
        let colors = Self.colors(forSurah: surahId)
        PlayingBarsCanvas(
            isMoving: isPlaying && !reduceMotion && !isUnseen, size: CGSize(width: 13, height: 16)
        ) { context, area, t in
            for index in 0..<3 {
                let height = barHeight(for: index, time: t)
                let bar = CGRect(x: CGFloat(index) * 5, y: (area.height - height) / 2, width: 3, height: height)
                context.opacity = barOpacity(for: index)
                // RN scales a full-height bar down, so its corners flatten with it and a paused bar is square.
                let corner = CGSize(width: 1.5, height: 1.5 * height / 16)
                context.fill(
                    Path(roundedRect: bar, cornerSize: corner, style: .circular),
                    with: .linearGradient(
                        Gradient(colors: colors),
                        startPoint: CGPoint(x: bar.midX, y: bar.minY),
                        endPoint: CGPoint(x: bar.midX, y: bar.maxY)
                    )
                )
            }
        }
        .accessibilityHidden(true)
    }

    private func barHeight(for index: Int, time: TimeInterval) -> CGFloat {
        let minH: CGFloat = 3
        let maxH: CGFloat = 16
        guard isPlaying else { return minH }

        let duration = 1.2
        let delay = Double((index * 150) % 600) / 1000.0
        // Reduce Motion holds each bar where its loop ends, as Reanimated does.
        let phase = reduceMotion ? 0 : (time + delay).truncatingRemainder(dividingBy: duration) / duration

        let val: Double
        switch index {
        case 0:
            // [0.1, 0.4, 0.5, 0.2] (0.2 / 0.3 / 0.2 / 0.3)
            val = piecewise(phase: phase, points: [(0.0, 0.2), (0.2, 0.1), (0.5, 0.4), (0.7, 0.5), (1.0, 0.2)])
        case 1:
            // [0.8, 1.0, 0.9, 0.7, 0.8] (0.2 each)
            val = piecewise(phase: phase, points: [(0.0, 0.8), (0.2, 0.8), (0.4, 1.0), (0.6, 0.9), (0.8, 0.7), (1.0, 0.8)])
        default:
            // [0.2, 0.5, 0.3, 0.1] (0.25 / 0.25 / 0.3 / 0.2)
            val = piecewise(phase: phase, points: [(0.0, 0.1), (0.25, 0.2), (0.50, 0.5), (0.80, 0.3), (1.0, 0.1)])
        }

        let clamped = min(1.0, max(0.0, val))
        return minH + (maxH - minH) * CGFloat(clamped)
    }

    private func barOpacity(for index: Int) -> Double {
        guard isPlaying else { return 0.7 }
        return index == 1 ? 0.95 : 0.85
    }

    private func piecewise(phase: Double, points: [(Double, Double)]) -> Double {
        for i in 0..<(points.count - 1) {
            let (t0, v0) = points[i]
            let (t1, v1) = points[i + 1]
            if phase >= t0 && phase <= t1 {
                let raw = t1 > t0 ? (phase - t0) / (t1 - t0) : 0
                // Cubic ease-in-out
                let eased = raw < 0.5 ? 4 * raw * raw * raw : 1 - pow(-2 * raw + 2, 3) / 2
                return v0 + (v1 - v0) * eased
            }
        }
        return points.last?.1 ?? 0.2
    }
}

// MARK: - Recitation Style Helper (`Hafs • Murattal` / `Hafs · Murattal`)

public enum PlayerTrackMetadataHelper {
    /// Recitation style (`"Murattal"`, `"Mojawwad"`, `"Molim"` / localized) of the track's catalogue recitation,
    /// `nil` when the track is not one (`TrackInfo.tsx`).
    public static func recitationStyleLabel(
        for track: AudioTrack?,
        engine: any BayaanEngineProtocol,
        language: LanguageCode? = nil
    ) -> String? {
        guard let track, let stream = catalogStream(for: track, engine: engine) else { return nil }
        return BayaanPlayerStudyL10n.recitationStyle(
            stream.style,
            engine: engine,
            language: language ?? engine.currentLanguage()
        )
    }

    private static func catalogStream(
        for track: AudioTrack,
        engine: any BayaanEngineProtocol
    ) -> CatalogRewayatStream? {
        guard let reciterId = track.reciterId, !reciterId.isEmpty,
              let rewayah = track.rewayahId, !rewayah.isEmpty,
              let reciter = try? engine.reciter(id: reciterId)
        else { return nil }
        if let stream = reciter.rewayat.first(where: { $0.id == rewayah }) { return stream }
        guard track.id.hasPrefix("upload-") else { return nil }
        // An upload whose recitation is not resolved yet has the name of its rewayah, and its own style
        // (`utils/track.ts`).
        let uploadId = track.id.dropFirst("upload-".count)
        let upload = (try? engine.listUserUploads())?.first { $0.id == uploadId }
        return reciter.rewayat.first { stream in
            guard stream.rawName == rewayah else { return false }
            guard let style = upload?.style, !style.isEmpty else { return true }
            return stream.rawStyle.caseInsensitiveCompare(style) == .orderedSame
        }
    }

    /// Formats phone TrackInfo rewayah line (`TrackInfo.tsx:151-156`): `"Hafs • Murattal"` / `"حفص • مرتل"`.
    public static func phoneRewayahLine(
        shortLabel: String,
        track: AudioTrack?,
        engine: any BayaanEngineProtocol,
        rewayah: RewayahId? = nil,
        language: LanguageCode? = nil
    ) -> String {
        let resolvedLanguage = language ?? engine.currentLanguage()
        let localizedShort = rewayah.map {
            BayaanPlayerStudyL10n.shortRewayah($0, engine: engine, language: resolvedLanguage)
        } ?? shortLabel
        guard let style = recitationStyleLabel(for: track, engine: engine, language: resolvedLanguage), !style.isEmpty else {
            return localizedShort
        }
        return "\(localizedShort) • \(style)"
    }

    /// Formats iPad RewayahChip label (`PlayerParts.tsx:200`): `"Hafs · Murattal"` / `"حفص · مرتل"`.
    public static func tabletRewayahChip(
        shortLabel: String,
        track: AudioTrack?,
        engine: any BayaanEngineProtocol,
        rewayah: RewayahId? = nil,
        language: LanguageCode? = nil
    ) -> String {
        let resolvedLanguage = language ?? engine.currentLanguage()
        let localizedShort = rewayah.map {
            BayaanPlayerStudyL10n.shortRewayah($0, engine: engine, language: resolvedLanguage)
        } ?? shortLabel
        guard let style = recitationStyleLabel(for: track, engine: engine, language: resolvedLanguage), !style.isEmpty else {
            return localizedShort
        }
        return "\(localizedShort) · \(style)"
    }

    /// False when the track does not say which rewayah it is, as an upload without the tag. Its text is Hafs
    /// then, but no label may say that the recitation is (`useNowPlayingMeta.ts`).
    static func namesRewayah(_ resolved: ResolvedTrackRewayahModel) -> Bool {
        resolved.canonicalSlug != nil || resolved.isFallback
    }
}
