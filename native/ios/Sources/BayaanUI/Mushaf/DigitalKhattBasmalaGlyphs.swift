import CoreGraphics
import CoreText
import Foundation

#if os(iOS)
import UIKit
#endif

/// Exact HarfBuzz (`rustybuzz` / `hb-shape --features=basm=1`) glyph runs in 1000-UPM units for the
/// canonical Hafs Basmala across all 3 bundled Digital Khatt fonts (`DigitalKhattQuranicV1.otf`,
/// `DigitalKhattFont.otf`, `DigitalKhattIndoPak.otf`).
///
/// Apple CoreText's `CTLine` mishandles the `-1649` negative GPOS advance on `DigitalKhattQuranicV1.otf`
/// when `basm=1` is enabled (stretching the Basmala by `+84px..+140px`). Rendering the exact
/// HarfBuzz-positioned glyph table via `CTFontDrawGlyphs` gives 0px parity with `develop-ref` Skia/HarfBuzz
/// on both `ReadingThemeContentView` and `VerseByVerseView` with zero async pop-in.
internal enum DigitalKhattBasmalaGlyphs {
    struct Entry {
        let gid: CGGlyph
        let x: CGFloat
        let y: CGFloat
    }

    static func isCanonicalHafsBasmala(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed == "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ"
            || trimmed == "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ"
    }

    // DigitalKhattQuranicV1.otf (UPM = 1000, basm=1): 43 glyphs, totalAdvance = 10818
    private static let v1TotalAdvance: CGFloat = 10818
    private static let v1Glyphs: [Entry] = [
        Entry(gid: 47, x: 194, y: -270), Entry(gid: 1453, x: 0, y: 41), Entry(gid: 104, x: 2656, y: -147), Entry(gid: 1430, x: 1492, y: 17),
        Entry(gid: 47, x: 3034, y: -233), Entry(gid: 1452, x: 2918, y: 11), Entry(gid: 45, x: 3420, y: 352), Entry(gid: 48, x: 3440, y: 211),
        Entry(gid: 208, x: 3181, y: 0), Entry(gid: 159, x: 3742, y: 0), Entry(gid: 113, x: 3864, y: 646), Entry(gid: 11, x: 3917, y: 20),
        Entry(gid: 97, x: 2268, y: 0), Entry(gid: 47, x: 4158, y: -436), Entry(gid: 1454, x: 2268, y: -14), Entry(gid: 110, x: 4253, y: 207),
        Entry(gid: 45, x: 4353, y: 457), Entry(gid: 1440, x: 4294, y: -10), Entry(gid: 49, x: 4568, y: 430), Entry(gid: 194, x: 4642, y: 32),
        Entry(gid: 45, x: 5060, y: 352), Entry(gid: 48, x: 5080, y: 211), Entry(gid: 208, x: 4821, y: 32), Entry(gid: 159, x: 5382, y: 32),
        Entry(gid: 113, x: 5629, y: 646), Entry(gid: 11, x: 5682, y: 0), Entry(gid: 3, x: 5805, y: 0), Entry(gid: 47, x: 5972, y: -253),
        Entry(gid: 119, x: 5905, y: 0), Entry(gid: 1071, x: 6142, y: 668), Entry(gid: 48, x: 6221, y: 511), Entry(gid: 120, x: 6241, y: 0),
        Entry(gid: 121, x: 6474, y: 0), Entry(gid: 113, x: 6658, y: 646), Entry(gid: 11, x: 6711, y: 0), Entry(gid: 97, x: 6834, y: 0),
        Entry(gid: 47, x: 7078, y: -300), Entry(gid: 1451, x: 6884, y: 0), Entry(gid: 49, x: 10214, y: 582), Entry(gid: 1439, x: 8138, y: 83),
        Entry(gid: 47, x: 10683, y: -246), Entry(gid: 102, x: 10698, y: -74), Entry(gid: 136, x: 10746, y: 112),
    ]

    // DigitalKhattFont.otf (UPM = 1000, basm=1): 44 glyphs, totalAdvance = 11209
    private static let v2TotalAdvance: CGFloat = 11209
    private static let v2Glyphs: [Entry] = [
        Entry(gid: 47, x: 303, y: -403), Entry(gid: 1086, x: 0, y: -174), Entry(gid: 100, x: 2602, y: -182), Entry(gid: 1084, x: 1315, y: -3),
        Entry(gid: 47, x: 3072, y: -121), Entry(gid: 278, x: 2736, y: -19), Entry(gid: 45, x: 3303, y: 498), Entry(gid: 48, x: 3347, y: 334),
        Entry(gid: 1090, x: 3093, y: 0), Entry(gid: 1087, x: 3657, y: 0), Entry(gid: 105, x: 3840, y: 781), Entry(gid: 11, x: 3926, y: 0),
        Entry(gid: 3, x: 4072, y: 0), Entry(gid: 47, x: 4284, y: -507), Entry(gid: 96, x: 4270, y: 201), Entry(gid: 1089, x: 2472, y: -94),
        Entry(gid: 102, x: 4537, y: 167), Entry(gid: 45, x: 4676, y: 417), Entry(gid: 638, x: 4527, y: -82), Entry(gid: 49, x: 5028, y: 443),
        Entry(gid: 198, x: 5031, y: 13), Entry(gid: 45, x: 5304, y: 498), Entry(gid: 48, x: 5348, y: 334), Entry(gid: 1090, x: 5094, y: 0),
        Entry(gid: 1087, x: 5658, y: 0), Entry(gid: 105, x: 5841, y: 781), Entry(gid: 11, x: 5927, y: 0), Entry(gid: 3, x: 6073, y: 0),
        Entry(gid: 47, x: 6232, y: -205), Entry(gid: 109, x: 6173, y: 0), Entry(gid: 1046, x: 6427, y: 677), Entry(gid: 48, x: 6532, y: 496),
        Entry(gid: 110, x: 6523, y: 0), Entry(gid: 111, x: 6878, y: 0), Entry(gid: 105, x: 6917, y: 781), Entry(gid: 11, x: 7003, y: 0),
        Entry(gid: 3, x: 7149, y: 0), Entry(gid: 47, x: 7352, y: -229), Entry(gid: 1086, x: 7049, y: 0), Entry(gid: 49, x: 10507, y: 578),
        Entry(gid: 1085, x: 8364, y: 79), Entry(gid: 47, x: 11144, y: -142), Entry(gid: 97, x: 11177, y: -4), Entry(gid: 275, x: 10990, y: 207),
    ]

    // DigitalKhattIndoPak.otf (UPM = 1000, basm=1): 44 glyphs, totalAdvance = 8507
    private static let indopakTotalAdvance: CGFloat = 8507
    private static let indopakGlyphs: [Entry] = [
        Entry(gid: 50, x: 191, y: -420), Entry(gid: 318, x: 0, y: 0), Entry(gid: 106, x: 568, y: -299), Entry(gid: 1125, x: 593, y: -50),
        Entry(gid: 50, x: 1602, y: -363), Entry(gid: 316, x: 1272, y: -50), Entry(gid: 48, x: 2155, y: 725), Entry(gid: 51, x: 2170, y: 531),
        Entry(gid: 233, x: 1992, y: 0), Entry(gid: 161, x: 2475, y: 12), Entry(gid: 121, x: 2740, y: 749), Entry(gid: 14, x: 2841, y: 0),
        Entry(gid: 3, x: 2950, y: 0), Entry(gid: 50, x: 3308, y: -425), Entry(gid: 102, x: 3358, y: 492), Entry(gid: 196, x: 3150, y: 0),
        Entry(gid: 68, x: 3702, y: 551), Entry(gid: 48, x: 3625, y: 551), Entry(gid: 319, x: 3724, y: 95), Entry(gid: 52, x: 4251, y: 423),
        Entry(gid: 317, x: 4146, y: -77), Entry(gid: 48, x: 4620, y: 725), Entry(gid: 51, x: 4635, y: 531), Entry(gid: 233, x: 4457, y: 0),
        Entry(gid: 161, x: 4940, y: 12), Entry(gid: 121, x: 5205, y: 749), Entry(gid: 14, x: 5306, y: 0), Entry(gid: 3, x: 5415, y: 0),
        Entry(gid: 50, x: 5666, y: -316), Entry(gid: 122, x: 5615, y: 0), Entry(gid: 1080, x: 5839, y: 674), Entry(gid: 51, x: 5948, y: 504),
        Entry(gid: 123, x: 5976, y: 0), Entry(gid: 124, x: 6286, y: 0), Entry(gid: 121, x: 6405, y: 749), Entry(gid: 14, x: 6506, y: 0),
        Entry(gid: 3, x: 6515, y: 0), Entry(gid: 50, x: 6706, y: -420), Entry(gid: 1126, x: 6515, y: 0), Entry(gid: 52, x: 7961, y: 449),
        Entry(gid: 1103, x: 7486, y: -50), Entry(gid: 50, x: 8411, y: -444), Entry(gid: 103, x: 8436, y: -213), Entry(gid: 313, x: 8355, y: -50),
    ]

    /// Glyphs of the word Allah in a table, which the divine-name highlight colours. Known for the one table
    /// drawn with it, `DigitalKhattFont.otf` of the Mushaf 1440 pages.
    static func allahNameGlyphs(for fontFilename: String) -> Range<Int>? {
        fontFilename == "DigitalKhattFont.otf" ? 28..<36 : nil
    }

    static func table(for fontFilename: String) -> (totalAdvance: CGFloat, glyphs: [Entry])? {
        switch fontFilename {
        case "DigitalKhattQuranicV1.otf":
            return (v1TotalAdvance, v1Glyphs)
        case "DigitalKhattFont.otf":
            return (v2TotalAdvance, v2Glyphs)
        case "DigitalKhattIndoPak.otf":
            return (indopakTotalAdvance, indopakGlyphs)
        default:
            return nil
        }
    }

    #if os(iOS)
    @discardableResult
    static func draw(
        ctx: CGContext,
        fontFilename: String,
        fontSize: CGFloat,
        centerX: CGFloat,
        baselineY: CGFloat,
        color: CGColor,
        strokeWidth: CGFloat = 0,
        highlight: (glyphs: Range<Int>, color: CGColor)? = nil,
        resolver: BayaanAssetResolver = .shared
    ) -> Bool {
        guard let spec = table(for: fontFilename),
              let ctFont = resolver.ctFont(filename: fontFilename, size: fontSize)
        else {
            return false
        }
        let scale = fontSize / 1000.0
        let totalWidth = spec.totalAdvance * scale
        let startX = centerX - totalWidth * 0.5

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.translateBy(x: startX, y: baselineY)
        ctx.scaleBy(x: 1.0, y: -1.0)
        if strokeWidth > 0 {
            ctx.setLineWidth(strokeWidth)
            ctx.setLineJoin(.round)
            ctx.setTextDrawingMode(.fillStroke)
        } else {
            ctx.setTextDrawingMode(.fill)
        }
        func paint(_ entries: [Entry], _ ink: CGColor) {
            guard !entries.isEmpty else { return }
            var glyphs = entries.map(\.gid)
            var positions = entries.map { CGPoint(x: $0.x * scale, y: $0.y * scale) }
            ctx.setFillColor(ink)
            ctx.setStrokeColor(ink)
            CTFontDrawGlyphs(ctFont, &glyphs, &positions, glyphs.count, ctx)
        }
        let lit = highlight.map { $0.glyphs.clamped(to: spec.glyphs.indices) } ?? 0..<0
        paint(spec.glyphs.indices.filter { !lit.contains($0) }.map { spec.glyphs[$0] }, color)
        if let highlight {
            paint(Array(spec.glyphs[lit]), highlight.color)
        }
        ctx.restoreGState()
        return true
    }
    #endif
}
