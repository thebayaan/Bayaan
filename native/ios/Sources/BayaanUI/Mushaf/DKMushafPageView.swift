import BayaanCoreModels
import CoreGraphics
import CoreText
import Foundation
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// Exact QCF Surah Name codepoints (`surah-name-qcf.ttf`) ported 1:1 from
/// `Bayaan/constants/surahNameGlyphs.ts` (each glyph includes decorative "سورة" icon).
public enum BayaanSurahHeaderGlyphs {
    public static let dividerChar: UniChar = 0xE000

    public static let qcfCodepoints: [UInt32] = [
        // Surahs 1-21
        0xFC45, 0xFC46, 0xFC47, 0xFC4A, 0xFC4B, 0xFC4E, 0xFC4F, 0xFC51,
        0xFC52, 0xFC53, 0xFC55, 0xFC56, 0xFC58, 0xFC5A, 0xFC5B, 0xFC5C,
        0xFC5D, 0xFC5E, 0xFC61, 0xFC62, 0xFC64,
        // Surahs 22-114
        0xFB51, 0xFB52, 0xFB54, 0xFB55, 0xFB57, 0xFB58, 0xFB5A, 0xFB5B,
        0xFB5D, 0xFB5E, 0xFB60, 0xFB61, 0xFB63, 0xFB64, 0xFB66, 0xFB67,
        0xFB69, 0xFB6A, 0xFB6C, 0xFB6D, 0xFB6F, 0xFB70, 0xFB72, 0xFB73,
        0xFB75, 0xFB76, 0xFB78, 0xFB79, 0xFB7B, 0xFB7C, 0xFB7E, 0xFB7F,
        0xFB81, 0xFB82, 0xFB84, 0xFB85, 0xFB87, 0xFB88, 0xFB8A, 0xFB8B,
        0xFB8D, 0xFB8E, 0xFB90, 0xFB91, 0xFB93, 0xFB94, 0xFB96, 0xFB97,
        0xFB99, 0xFB9A, 0xFB9C, 0xFB9D, 0xFB9F, 0xFBA0, 0xFBA2, 0xFBA3,
        0xFBA5, 0xFBA6, 0xFBA8, 0xFBA9, 0xFBAB, 0xFBAC, 0xFBAE, 0xFBAF,
        0xFBB1, 0xFBB2, 0xFBB4, 0xFBB5, 0xFBB7, 0xFBB8, 0xFBBA, 0xFBBB,
        0xFBBD, 0xFBBE, 0xFBC0, 0xFBC1, 0xFBD3, 0xFBD4, 0xFBD6, 0xFBD7,
        0xFBD9, 0xFBDA, 0xFBDC, 0xFBDD, 0xFBDF, 0xFBE0, 0xFBE2, 0xFBE3,
        0xFBE5, 0xFBE6, 0xFBE8, 0xFBE9, 0xFBEB,
    ]

    public static func qcfScalar(for surahNumber: UInt16) -> UnicodeScalar? {
        let idx = Int(surahNumber) - 1
        guard idx >= 0, idx < qcfCodepoints.count else { return nil }
        return UnicodeScalar(qcfCodepoints[idx])
    }

    public static func fontFilename(for renderer: MushafRenderer, rewayah: RewayahId) -> String {
        switch renderer.effective(for: rewayah) {
        case .dkV1:
            return "DigitalKhattQuranicV1.otf"
        case .dkIndopak where rewayah == .hafs:
            return "DigitalKhattIndoPak.otf"
        case .dkV2, .dkIndopak, .qcfV2:
            return "DigitalKhattFont.otf"
        }
    }

    public static func fontFilename(for script: MushafScript) -> String {
        switch script {
        case .indoPak:
            return "DigitalKhattIndoPak.otf"
        case .madani1405:
            return "DigitalKhattQuranicV1.otf"
        case .madani1421, .madani1441, .qcfV1, .qcfV2:
            return "DigitalKhattFont.otf"
        }
    }
}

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

/// Pure CoreGraphics / CoreText Digital Khatt Mushaf page renderer driven directly by
/// Rust `bayaan-mushaf` HarfBuzz (`rustybuzz`) positioned glyphs (`ShapedPageModel`).
///
/// Mirrors `origin/develop` `SkiaPage.tsx` + `SkiaSurahHeader.tsx` + `recitationTap.ts` +
/// `verseUnitDragSelect.ts` 1:1:
/// - **ZERO UniFFI calls inside `draw(_:)`** — all glyphs, Tajweed spans, Rewayah diffs, Silah,
///   and Allah/Rabb spans are pre-computed off-main by Rust and passed in `DKMushafRenderModel`.
/// - Supports `dk_v1` (`DigitalKhattQuranicV1.otf`), `dk_v2` (`DigitalKhattFont.otf`),
///   `dk_indopak` (`DigitalKhattIndoPak.otf`, strictly Hafs-only gated), and non-Hafs `qcf_v2` DK fallback.
/// - Exact highlight layering: Rewayah diff tint (`#FF6B35 @ 30%`) -> Bookmark Teal (`#40BEBE @ 34%`)
///   -> 5 user highlights (`@ 30%`) -> Active playback / Search flash / Karaoke -> Multi-verse drag selection.
/// - Exact foreground coloring: 20 Hafs-only Tajweed rules, non-Hafs Silah (`#8A4FFF`), 4 Allah/Rabb colors,
///   recitation mistake marks (`missed`/`wrong`/`added`), and `recitationHideText` masking.
/// - Exact `origin/develop` gestures:
///   - Single tap: `markAtChar()` (`recitation-mistake` sheet) ELSE `toggleImmersive()` (NEVER selects a verse!).
///   - Long-press (400ms) + forward drag: rewayah verse-unit range selection -> Actions Hub on release.
public struct DKMushafRenderModel: Equatable {
    public let shapedPage: ShapedPageModel
    public let renderer: MushafRenderer
    public let rewayah: RewayahId
    public let themeSpec: MushafReadingThemeSpec
    public let tajweedEnabled: Bool
    public let showRewayahDiffs: Bool
    public let rewayahDiffs: PageRewayahDiffsModel?
    public let allahNameSpans: [LineAllahNameSpansModel]
    public let activePlayingVerse: VerseKey?
    public let activeWordPosition: UInt16?
    public let selectedVerse: VerseKey?
    public let selectedVerseKeys: Set<VerseKey>
    public let searchHighlightedVerse: VerseKey?
    public let searchHighlightedWordPosition: UInt16?
    public let searchHighlightedWords: Set<UInt16>
    public let searchHighlightedWordIds: ClosedRange<UInt32>?
    public let highlightsByVerse: [VerseKey: VerseHighlight]
    public let bookmarkedVerses: Set<VerseKey>
    public let verseBands: MushafVerseBands
    public let playingBasmalaSurah: UInt16?
    public let themeZebraVerses: Set<VerseKey>
    public let arabicTextWeight: MushafTextWeight
    public let pagePaddingTop: CGFloat
    public let pagePaddingBottom: CGFloat
    public let pagePaddingHorizontal: CGFloat
    public let contentMarginLeft: CGFloat
    public let isBookLayout: Bool
    public let headerSurahName: String
    public let headerJuzLabel: String
    public let drawsBackground: Bool
    public let recitationWordStatuses: [String: HifzWordStatus]
    public let recitationMarks: [RecitationMistakeSelection]
    public let recitationFlaggedAyahs: Set<VerseKey>
    public let recitationHideText: Bool
    public let recitationRevealedWords: Set<String>
    public let recitationRevealedThrough: HifzRevealedThrough?

    /// Defense-in-depth Hafs gate: non-Hafs Digital Khatt pages never blank out text.
    public var effectiveRecitationHideText: Bool {
        recitationHideText && rewayah == .hafs
    }

    public init(
        shapedPage: ShapedPageModel,
        renderer: MushafRenderer? = nil,
        rewayah: RewayahId? = nil,
        themeSpec: MushafReadingThemeSpec,
        tajweedEnabled: Bool,
        showRewayahDiffs: Bool = true,
        rewayahDiffs: PageRewayahDiffsModel? = nil,
        allahNameSpans: [LineAllahNameSpansModel] = [],
        activePlayingVerse: VerseKey?,
        activeWordPosition: UInt16?,
        selectedVerse: VerseKey?,
        selectedVerseKeys: Set<VerseKey> = [],
        searchHighlightedVerse: VerseKey? = nil,
        searchHighlightedWordPosition: UInt16? = nil,
        searchHighlightedWords: Set<UInt16> = [],
        searchHighlightedWordIds: ClosedRange<UInt32>? = nil,
        highlightsByVerse: [VerseKey: VerseHighlight],
        bookmarkedVerses: Set<VerseKey>,
        verseBands: MushafVerseBands? = nil,
        playingBasmalaSurah: UInt16? = nil,
        themeZebraVerses: Set<VerseKey> = [],
        arabicTextWeight: MushafTextWeight,
        pagePaddingTop: CGFloat,
        pagePaddingBottom: CGFloat,
        pagePaddingHorizontal: CGFloat,
        contentMarginLeft: CGFloat,
        isBookLayout: Bool,
        headerSurahName: String,
        headerJuzLabel: String,
        drawsBackground: Bool = true,
        recitationWordStatuses: [String: HifzWordStatus] = [:],
        recitationMarks: [RecitationMistakeSelection] = [],
        recitationFlaggedAyahs: Set<VerseKey> = [],
        recitationHideText: Bool = false,
        recitationRevealedWords: Set<String> = [],
        recitationRevealedThrough: HifzRevealedThrough? = nil
    ) {
        self.shapedPage = shapedPage
        self.renderer = renderer ?? MushafRenderer.from(script: shapedPage.script)
        self.rewayah = rewayah ?? shapedPage.rewayah
        self.themeSpec = themeSpec
        self.tajweedEnabled = tajweedEnabled
        self.showRewayahDiffs = showRewayahDiffs
        self.rewayahDiffs = rewayahDiffs
        self.allahNameSpans = allahNameSpans
        self.activePlayingVerse = activePlayingVerse
        self.activeWordPosition = activeWordPosition
        self.selectedVerse = selectedVerse
        self.selectedVerseKeys = selectedVerseKeys
        self.searchHighlightedVerse = searchHighlightedVerse
        self.searchHighlightedWordPosition = searchHighlightedWordPosition
        self.searchHighlightedWords = searchHighlightedWords
        self.searchHighlightedWordIds = searchHighlightedWordIds
        self.highlightsByVerse = highlightsByVerse
        self.bookmarkedVerses = bookmarkedVerses
        self.verseBands = verseBands ?? MushafVerseBands(
            activePlayingVerse: activePlayingVerse,
            selectedVerse: selectedVerse,
            selectedVerseKeys: selectedVerseKeys,
            highlightsByVerse: highlightsByVerse,
            bookmarkedVerses: bookmarkedVerses
        )
        self.playingBasmalaSurah = playingBasmalaSurah
        self.themeZebraVerses = themeZebraVerses
        self.arabicTextWeight = arabicTextWeight
        self.pagePaddingTop = pagePaddingTop
        self.pagePaddingBottom = pagePaddingBottom
        self.pagePaddingHorizontal = pagePaddingHorizontal
        self.contentMarginLeft = contentMarginLeft
        self.isBookLayout = isBookLayout
        self.headerSurahName = headerSurahName
        self.headerJuzLabel = headerJuzLabel
        self.drawsBackground = drawsBackground
        self.recitationWordStatuses = recitationWordStatuses
        self.recitationMarks = recitationMarks
        self.recitationFlaggedAyahs = recitationFlaggedAyahs
        self.recitationHideText = recitationHideText
        self.recitationRevealedWords = recitationRevealedWords
        self.recitationRevealedThrough = recitationRevealedThrough
    }
}

#if os(iOS)
public struct DKMushafPageView: UIViewRepresentable {
    public let model: DKMushafRenderModel
    public let onToggleImmersive: () -> Void
    public let onTapRecitationMark: (RecitationMistakeSelection) -> Void
    public let onDragSelectStart: (UInt32, VerseKey) -> Bool
    public let onDragSelectUpdate: (UInt32, VerseKey) -> Void
    public let onDragSelectEnd: () -> Void
    public let onDragSelectCancel: () -> Void

    public init(
        model: DKMushafRenderModel,
        onToggleImmersive: @escaping () -> Void,
        onTapRecitationMark: @escaping (RecitationMistakeSelection) -> Void = { _ in },
        onDragSelectStart: @escaping (UInt32, VerseKey) -> Bool,
        onDragSelectUpdate: @escaping (UInt32, VerseKey) -> Void,
        onDragSelectEnd: @escaping () -> Void,
        onDragSelectCancel: @escaping () -> Void = {}
    ) {
        self.model = model
        self.onToggleImmersive = onToggleImmersive
        self.onTapRecitationMark = onTapRecitationMark
        self.onDragSelectStart = onDragSelectStart
        self.onDragSelectUpdate = onDragSelectUpdate
        self.onDragSelectEnd = onDragSelectEnd
        self.onDragSelectCancel = onDragSelectCancel
    }

    /// Source-compatibility initializer (single tap ALWAYS toggles immersive; long-press triggers selection).
    public init(
        model: DKMushafRenderModel,
        onTapWord: @escaping (VerseKey, UInt16) -> Void,
        onLongPressWord: @escaping (VerseKey, UInt16) -> Void,
        onTapEmptySpace: @escaping () -> Void
    ) {
        _ = onTapWord
        self.model = model
        self.onToggleImmersive = onTapEmptySpace
        self.onTapRecitationMark = { _ in }
        self.onDragSelectStart = { _, vk in
            onLongPressWord(vk, 1)
            return false
        }
        self.onDragSelectUpdate = { _, _ in }
        self.onDragSelectEnd = {}
        self.onDragSelectCancel = {}
    }

    public func makeUIView(context: Context) -> DKMushafCanvasUIView {
        let view = DKMushafCanvasUIView()
        view.backgroundColor = .clear
        view.contentMode = .redraw
        view.isOpaque = model.drawsBackground
        view.onToggleImmersive = onToggleImmersive
        view.onTapRecitationMark = onTapRecitationMark
        view.onDragSelectStart = onDragSelectStart
        view.onDragSelectUpdate = onDragSelectUpdate
        view.onDragSelectEnd = onDragSelectEnd
        view.onDragSelectCancel = onDragSelectCancel
        view.model = model
        return view
    }

    public func updateUIView(_ uiView: DKMushafCanvasUIView, context: Context) {
        uiView.onToggleImmersive = onToggleImmersive
        uiView.onTapRecitationMark = onTapRecitationMark
        uiView.onDragSelectStart = onDragSelectStart
        uiView.onDragSelectUpdate = onDragSelectUpdate
        uiView.onDragSelectEnd = onDragSelectEnd
        uiView.onDragSelectCancel = onDragSelectCancel
        if uiView.isOpaque != model.drawsBackground {
            uiView.isOpaque = model.drawsBackground
        }
        if uiView.model != model {
            uiView.model = model
        }
    }
}

public final class DKMushafCanvasUIView: UIView, UIGestureRecognizerDelegate {
    public var model: DKMushafRenderModel? {
        didSet {
            if oldValue?.shapedPage != model?.shapedPage {
                rebuildLineGeometryCache(for: model?.shapedPage)
            }
            setNeedsDisplay()
        }
    }
    public var onToggleImmersive: (() -> Void)?
    public var onTapRecitationMark: ((RecitationMistakeSelection) -> Void)?
    public var onDragSelectStart: ((UInt32, VerseKey) -> Bool)?
    public var onDragSelectUpdate: ((UInt32, VerseKey) -> Void)?
    public var onDragSelectEnd: (() -> Void)?
    public var onDragSelectCancel: (() -> Void)?

    private struct LineSlot {
        let line: ShapedLineModel
        let yTop: CGFloat
        let slotHeight: CGFloat
        let xShift: CGFloat
    }

    private struct CTFontCacheKey: Hashable {
        let filename: String
        let sizeTenths: Int
    }

    private struct CachedLineGeometry {
        let sortedWords: [ShapedWordRunModel]
        let tightBoundsByWordId: [UInt32: (minX: CGFloat, maxX: CGFloat)]
    }

    private var lastLineSlots: [LineSlot] = []
    private var isDraggingSelection: Bool = false
    private var ctFontCache: [CTFontCacheKey: CTFont] = [:]
    private var lineGeometryByLineNumber: [UInt8: CachedLineGeometry] = [:]

    private func cachedCTFont(
        filename: String,
        size: CGFloat,
        resolver: BayaanAssetResolver
    ) -> CTFont? {
        let clampedSize = max(1, size)
        let key = CTFontCacheKey(
            filename: filename,
            sizeTenths: Int((clampedSize * 10.0).rounded())
        )
        if let hit = ctFontCache[key] {
            return hit
        }
        guard let font = resolver.ctFont(filename: filename, size: clampedSize) else {
            return nil
        }
        if ctFontCache.count >= 32 {
            ctFontCache.removeAll(keepingCapacity: true)
        }
        ctFontCache[key] = font
        return font
    }

    private func rebuildLineGeometryCache(for page: ShapedPageModel?) {
        lineGeometryByLineNumber.removeAll(keepingCapacity: true)
        guard let page else { return }
        for line in page.lines where line.lineType == .ayah {
            let sorted = line.words.sorted { $0.x < $1.x }
            var boundsByWordId: [UInt32: (minX: CGFloat, maxX: CGFloat)] = [:]
            boundsByWordId.reserveCapacity(line.words.count)
            // Single O(G) pass across glyphs instead of O(W * G) per highlight/overlay pass.
            for g in [line.glyphs, line.fallbackGlyphs].joined() {
                guard let wid = g.wordId else { continue }
                let gw = CGFloat(g.xAdvance)
                guard gw > 0 else { continue }
                let gx = CGFloat(g.x)
                let gxEnd = gx + gw
                if let existing = boundsByWordId[wid] {
                    boundsByWordId[wid] = (min(existing.minX, gx), max(existing.maxX, gxEnd))
                } else {
                    boundsByWordId[wid] = (gx, gxEnd)
                }
            }
            for word in sorted where boundsByWordId[word.wordId] == nil {
                boundsByWordId[word.wordId] = (CGFloat(word.x), CGFloat(word.x + word.width))
            }
            lineGeometryByLineNumber[line.lineNumber] = CachedLineGeometry(
                sortedWords: sorted,
                tightBoundsByWordId: boundsByWordId
            )
        }
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        addGestureRecognizer(tap)

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPressDrag(_:)))
        longPress.minimumPressDuration = 0.40 // Exact `origin/develop` LONG_PRESS_DURATION_MS = 400
        longPress.allowableMovement = 12
        longPress.cancelsTouchesInView = true
        longPress.delegate = self
        addGestureRecognizer(longPress)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        var cursor = superview
        while let parent = cursor {
            if let zoomScroll = parent as? MushafZoomUIScrollView {
                zoomScroll.syncVectorScaleIfNeeded(for: self)
                break
            }
            cursor = parent.superview
        }
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if let tap = gestureRecognizer as? UITapGestureRecognizer,
           tap.numberOfTapsRequired == 1,
           let otherTap = otherGestureRecognizer as? UITapGestureRecognizer,
           otherTap.numberOfTapsRequired == 2
        {
            return true
        }
        return false
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        // Never fire single-tap simultaneously with long-press or double-tap zoom,
        // and never let long-press drag selection fight scroll-view pan/pinch while zoomed.
        if (gestureRecognizer is UITapGestureRecognizer && otherGestureRecognizer is UILongPressGestureRecognizer)
            || (gestureRecognizer is UILongPressGestureRecognizer && otherGestureRecognizer is UITapGestureRecognizer)
        {
            return false
        }
        if let t1 = gestureRecognizer as? UITapGestureRecognizer,
           let t2 = otherGestureRecognizer as? UITapGestureRecognizer,
           t1.numberOfTapsRequired != t2.numberOfTapsRequired
        {
            return false
        }
        if gestureRecognizer is UILongPressGestureRecognizer || otherGestureRecognizer is UILongPressGestureRecognizer {
            return false
        }
        return !isDraggingSelection
    }

    /// Exact `origin/develop` Mushaf Single-Tap contract (`recitationTap.ts`):
    /// 1. Check `markAtChar(at:)` -> if user tapped a marked recitation mistake, open `recitation-mistake` sheet.
    /// 2. OTHERWISE -> call `toggleImmersive()`. Single tap NEVER selects a verse or opens a quick bar!
    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        let pt = recognizer.location(in: self)
        if let mark = markAtPoint(pt) {
            onTapRecitationMark?(mark)
        } else {
            onToggleImmersive?()
        }
    }

    /// Exact `origin/develop` Mushaf Long-Press (400ms) + Forward Drag contract (`verseUnitDragSelect.ts`).
    @objc private func handleLongPressDrag(_ recognizer: UILongPressGestureRecognizer) {
        let pt = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            if let hit = hitTestWord(at: pt) {
                isDraggingSelection = onDragSelectStart?(hit.wordId, hit.verseKey) ?? false
            } else {
                isDraggingSelection = false
            }

        case .changed:
            guard isDraggingSelection else { return }
            if let hit = hitTestWord(at: pt) {
                onDragSelectUpdate?(hit.wordId, hit.verseKey)
            }

        case .ended:
            if isDraggingSelection {
                isDraggingSelection = false
                onDragSelectEnd?()
            }

        case .cancelled, .failed:
            if isDraggingSelection {
                isDraggingSelection = false
                onDragSelectCancel?()
            }

        default:
            break
        }
    }

    /// The line a touch is on. The first and last lines also take touches just outside them.
    private func textSlot(atY y: CGFloat) -> LineSlot? {
        let bounds = lastLineSlots.map {
            MushafPageGeometry.LineBounds(yTop: $0.yTop, height: $0.slotHeight, isText: $0.line.lineType == .ayah)
        }
        return MushafPageGeometry.textLine(atY: y, in: bounds, margin: 4).map { lastLineSlots[$0] }
    }

    /// The word of a line whose glyphs are nearest the touch, no farther than `slack` from them.
    private func nearestWord(atX x: CGFloat, in slot: LineSlot, slack: CGFloat) -> ShapedWordRunModel? {
        let words = slot.line.words
        let boxes = words.map { word -> ClosedRange<CGFloat> in
            let bounds = tightWordXBounds(for: word, in: slot.line)
            return bounds.minX...max(bounds.minX, bounds.maxX)
        }
        return MushafPageGeometry.nearestWord(toX: x - slot.xShift, in: boxes, slack: slack).map { words[$0] }
    }

    private func hitTestWord(at point: CGPoint) -> ShapedWordRunModel? {
        textSlot(atY: point.y).flatMap { nearestWord(atX: point.x, in: $0, slack: 44) }
    }

    /// Mirrors `markAtChar()` (`recitationTap.ts:31-52` & Rust `marks.rs:237-244`):
    /// checks non-added marks on the tapped word first ("Red letters come first"), then falls back
    /// to `.added` marks on that same word, and also matches `.added` gap carets within `±10pt`.
    private func markAtPoint(_ point: CGPoint) -> RecitationMistakeSelection? {
        guard let marks = model?.recitationMarks, !marks.isEmpty,
              let slot = textSlot(atY: point.y)
        else { return nil }
        // 1. Direct tap on word body: non-added marks first, then `.added` on the same word
        if let word = nearestWord(atX: point.x, in: slot, slack: 3), !word.isAyahEnd {
            if let hit = marks.first(where: {
                $0.kind != .added
                    && $0.verseKey == word.verseKey
                    && $0.wordPosition == word.position
            }) {
                return hit
            }
            if let added = marks.first(where: {
                $0.kind == .added
                    && $0.verseKey == word.verseKey
                    && $0.wordPosition == word.position
            }) {
                return added
            }
        }
        // 2. Added-word gap caret marks within ±10pt of the leading word boundary (matching SkiaLine.tsx:454-468)
        let gapHalfWidth: CGFloat = 10
        let fontSize = CGFloat(max(10, slot.line.effectiveFontSize))
        for word in slot.line.words where !word.isAyahEnd {
            let caretX = addedCaretX(for: word, in: slot.line, slot: slot, fontSize: fontSize)
            if abs(point.x - caretX) <= gapHalfWidth {
                if let added = marks.first(where: {
                    $0.kind == .added
                        && $0.verseKey == word.verseKey
                        && $0.wordPosition == word.position
                }) {
                    return added
                }
            }
        }
        return nil
    }

    public override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), let model else { return }

        if model.drawsBackground {
            let bgUIColor = UIColor(model.themeSpec.pageSurface(isBookLayout: model.isBookLayout))
            ctx.setFillColor(bgUIColor.cgColor)
            ctx.fill(bounds)
        } else {
            ctx.clear(rect)
        }

        let page = model.shapedPage
        let lines = page.lines
        let resolver = BayaanAssetResolver.shared

        // Exact 604p 15-line vertical & Digital Khatt horizontal geometry (`SkiaPage.tsx:187-189,312`)
        let padTop = model.pagePaddingTop
        let padBottom = model.pagePaddingBottom
        let padH = model.pagePaddingHorizontal
        let contentHeight = max(1, bounds.height - padTop - padBottom)
        let contentWidth = max(1, bounds.width - padH * 2)
        let dkScale = contentWidth / 17000.0
        let dkMargin = 400.0 * dkScale
        let lineWidth = max(1, contentWidth - dkMargin * 2)
        let contentBoxLeft = padH + model.contentMarginLeft
        let lineXOrigin = contentBoxLeft + dkMargin

        let linesPerPage = 15
        let baseLineHeight = contentHeight / CGFloat(linesPerPage)

        // All 4 canonical renderers are strictly 604 pages (opening pages 1-2 vertically centered).
        let isShortCentered = page.pageNumber <= 2
        let totalBlockHeight = CGFloat(max(1, lines.count)) * baseLineHeight
        let startY: CGFloat = isShortCentered
            ? padTop + max(0, (contentHeight - totalBlockHeight) * 0.5)
            : padTop

        // Horizontal shift aligning Rust's shaped coordinates (`0..viewportWidth`) into `lineXOrigin..lineXOrigin+lineWidth`
        let shapedViewportW = CGFloat(max(1, page.viewportWidth))
        let xShift = lineXOrigin + max(0, (lineWidth - shapedViewportW) * 0.5)

        var slots: [LineSlot] = []
        slots.reserveCapacity(lines.count)
        for (idx, line) in lines.enumerated() {
            let slotIndex = isShortCentered ? idx : max(0, Int(line.lineNumber) - 1)
            let yTop = startY + CGFloat(slotIndex) * baseLineHeight
            slots.append(LineSlot(line: line, yTop: yTop, slotHeight: baseLineHeight, xShift: xShift))
        }
        lastLineSlots = slots

        let textColor = UIColor(model.themeSpec.text).cgColor
        // Exact `origin/develop` (`main.tsx:360`, `SkiaSurahHeader.tsx:49`): 100% opacity `textSecondary`
        let dividerColor = UIColor(model.themeSpec.textSecondary).cgColor
        let fontFilename = BayaanSurahHeaderGlyphs.fontFilename(for: model.renderer, rewayah: model.rewayah)
        // Pre-index line overlays O(N) once per draw pass (zero UniFFI calls!)
        let rewayahDiffWordIds: Set<UInt32> = {
            guard model.showRewayahDiffs, model.rewayah != .hafs, let diffs = model.rewayahDiffs else {
                return []
            }
            return Set(diffs.wordDiffs.map(\.wordId))
        }()
        let rewayahDiffBgColor: CGColor = {
            let argb = model.rewayahDiffs?.diffBackgroundArgb ?? 0x4DFF_6B35
            return Self.cgColor(argb: argb)
        }()
        let silahByLine: [UInt8: [RewayahSilahSpanModel]] = {
            guard model.showRewayahDiffs, model.rewayah != .hafs, let diffs = model.rewayahDiffs else {
                return [:]
            }
            return Dictionary(grouping: diffs.silahSpans, by: \.lineNumber)
        }()
        let allahByLine: [UInt8: LineAllahNameSpansModel] = {
            var map: [UInt8: LineAllahNameSpansModel] = [:]
            for entry in model.allahNameSpans {
                map[entry.lineNumber] = entry
            }
            return map
        }()
        let marksByWordKey: [String: RecitationMistakeSelection] = {
            var map: [String: RecitationMistakeSelection] = [:]
            for mark in model.recitationMarks where mark.kind != .added {
                map["\(mark.surah):\(mark.ayah):\(mark.wordPosition)"] = mark
            }
            return map
        }()
        let addedMarkWordKeys: Set<String> = Set(
            model.recitationMarks.filter { $0.kind == .added }.map { "\($0.surah):\($0.ayah):\($0.wordPosition)" }
        )

        // 1. Optional embedded page chrome labels
        if !model.headerSurahName.isEmpty || !model.headerJuzLabel.isEmpty {
            drawPageChromeLabels(
                ctx: ctx,
                model: model,
                padTop: padTop,
                padBottom: padBottom,
                padH: padH + (model.isBookLayout ? 14 : 6)
            )
        }

        // 2. Draw exact layered highlight bands behind glyphs
        for slot in slots where slot.line.lineType == .ayah {
            drawHighlights(
                ctx: ctx,
                slot: slot,
                model: model,
                rewayahDiffWordIds: rewayahDiffWordIds,
                rewayahDiffBgColor: rewayahDiffBgColor,
                addedMarkWordKeys: addedMarkWordKeys
            )
        }

        for slot in slots {
            guard let extent = slot.line.recitedBasmalaExtent(surah: model.playingBasmalaSurah) else { continue }
            let rect = CGRect(
                x: slot.xShift + extent.lowerBound,
                y: slot.yTop,
                width: extent.upperBound - extent.lowerBound,
                height: slot.slotHeight
            )
            fillRoundedRect(ctx: ctx, rect: rect, radius: 4, color: UIColor(model.themeSpec.activeVerseFill).cgColor)
        }

        // 3. Draw every line: Surah Header or HarfBuzz Digital Khatt glyphs
        let tajweedAllowed = model.tajweedEnabled && model.rewayah == .hafs
        for slot in slots {
            let line = slot.line
            switch line.lineType {
            case .surahName:
                drawSurahHeader(
                    ctx: ctx,
                    pageNumber: page.pageNumber,
                    surahNumber: line.surahNumber ?? 1,
                    yTop: slot.yTop,
                    yPosRelativeToContentTop: slot.yTop - padTop,
                    lineHeight: slot.slotHeight,
                    xOrigin: lineXOrigin,
                    lineWidth: lineWidth,
                    dividerColor: dividerColor,
                    nameColor: textColor,
                    resolver: resolver
                )

            case .basmallah, .ayah:
                drawShapedLineGlyphs(
                    ctx: ctx,
                    slot: slot,
                    model: model,
                    fontFilename: fontFilename,
                    defaultColor: textColor,
                    tajweedEnabled: tajweedAllowed,
                    silahSpans: silahByLine[line.lineNumber] ?? [],
                    allahLineSpans: allahByLine[line.lineNumber],
                    marksByWordKey: marksByWordKey,
                    resolver: resolver
                )
                if line.lineType == .ayah && (!marksByWordKey.isEmpty || !addedMarkWordKeys.isEmpty) {
                    drawRecitationMarkOverlays(
                        ctx: ctx,
                        slot: slot,
                        model: model,
                        marksByWordKey: marksByWordKey,
                        addedMarkWordKeys: addedMarkWordKeys
                    )
                }
            }
        }
    }

    private func drawPageChromeLabels(
        ctx: CGContext,
        model: DKMushafRenderModel,
        padTop: CGFloat,
        padBottom: CGFloat,
        padH: CGFloat
    ) {
        let labelColor = UIColor(model.themeSpec.textSecondary)
        let font = UIFont(name: "Manrope-Regular", size: 12) ?? UIFont.systemFont(ofSize: 12, weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: labelColor,
        ]

        // Physical top-left: Surah name; physical top-right: Juz label (`main.tsx:382-408`)
        let labelY = max(44, padTop - 30)
        let surahAttr = NSAttributedString(string: model.headerSurahName, attributes: attrs)
        surahAttr.draw(at: CGPoint(x: padH, y: labelY))

        let juzAttr = NSAttributedString(string: model.headerJuzLabel, attributes: attrs)
        let juzSize = juzAttr.size()
        juzAttr.draw(at: CGPoint(x: bounds.width - padH - juzSize.width, y: labelY))

        let pageStr = "\(model.shapedPage.pageNumber)"
        let pageAttr = NSAttributedString(string: pageStr, attributes: attrs)
        let pageSize = pageAttr.size()
        let pageY = bounds.height - max(28, padBottom * 0.55)
        pageAttr.draw(at: CGPoint(x: (bounds.width - pageSize.width) * 0.5, y: pageY))
        ctx.textMatrix = .identity
    }

    /// Computes exact glyph-run horizontal bounds for a single word (excluding trailing justified
    /// space and artificial padding) in O(1) from the pre-indexed per-line geometry cache.
    private func tightWordXBounds(for word: ShapedWordRunModel, in line: ShapedLineModel) -> (minX: CGFloat, maxX: CGFloat) {
        if let cached = lineGeometryByLineNumber[line.lineNumber]?.tightBoundsByWordId[word.wordId] {
            return cached
        }
        var minX = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        for g in [line.glyphs, line.fallbackGlyphs].joined() where g.wordId == word.wordId {
            let gx = CGFloat(g.x)
            let gw = CGFloat(g.xAdvance)
            if gw > 0 {
                minX = min(minX, gx)
                maxX = max(maxX, gx + gw)
            }
        }
        if minX < maxX {
            return (minX, maxX)
        }
        return (CGFloat(word.x), CGFloat(word.x + word.width))
    }

    /// Merges contiguous visual words on a line that share the same highlight key into ONE seamless
    /// full-slot-height rounded-rect band (`r = 4`), spanning intervening justified spaces (`SkiaLine.tsx:430-510`).
    private func drawMergedVerseBands(
        ctx: CGContext,
        sortedWords: [ShapedWordRunModel],
        line: ShapedLineModel,
        slot: LineSlot,
        bandY: CGFloat,
        bandH: CGFloat,
        radius: CGFloat,
        resolve: (ShapedWordRunModel) -> (key: String, color: CGColor)?
    ) {
        var activeKey: String? = nil
        var activeColor: CGColor? = nil
        var runMinX: CGFloat = 0
        var runMaxX: CGFloat = 0
        var runRightmostIdx: Int = -1

        func flushRun() {
            guard let color = activeColor, runMaxX > runMinX else { return }
            // Trim 1pt right-edge space-advance overhang when a merged band starts mid-line
            // (after a preceding word on the right) to match Skia `getRectsForRange` to 0px.
            let rightTrim: CGFloat = (runRightmostIdx >= 0 && runRightmostIdx < sortedWords.count - 1) ? 1.0 : 0.0
            let trimmedMaxX = max(runMinX + 4, runMaxX - rightTrim)
            let rect = CGRect(
                x: slot.xShift + runMinX,
                y: bandY,
                width: max(4, trimmedMaxX - runMinX),
                height: bandH
            )
            fillRoundedRect(ctx: ctx, rect: rect, radius: radius, color: color)
            activeKey = nil
            activeColor = nil
            runRightmostIdx = -1
        }

        for (idx, word) in sortedWords.enumerated() {
            let bounds = tightWordXBounds(for: word, in: line)
            if let resolved = resolve(word) {
                if activeKey == resolved.key {
                    runMinX = min(runMinX, bounds.minX)
                    runMaxX = max(runMaxX, bounds.maxX)
                    runRightmostIdx = max(runRightmostIdx, idx)
                } else {
                    flushRun()
                    activeKey = resolved.key
                    activeColor = resolved.color
                    runMinX = bounds.minX
                    runMaxX = bounds.maxX
                    runRightmostIdx = idx
                }
            } else {
                flushRun()
            }
        }
        flushRun()
    }

    private func drawHighlights(
        ctx: CGContext,
        slot: LineSlot,
        model: DKMushafRenderModel,
        rewayahDiffWordIds: Set<UInt32>,
        rewayahDiffBgColor: CGColor,
        addedMarkWordKeys: Set<String>
    ) {
        let line = slot.line
        // Exact `SkiaLine.tsx:430-510`: full line slot height & `r = 4` so tall diacritics stay inside bands
        let bandY = slot.yTop
        let bandH = slot.slotHeight
        let bandRadius: CGFloat = 4.0
        let sortedWords = lineGeometryByLineNumber[line.lineNumber]?.sortedWords
            ?? line.words.sorted { $0.x < $1.x }

        // Layer -1: Rewayah whole-word diff tint (`rgba(255, 107, 53, 0.30)`) — exact tight glyph-run width
        if !rewayahDiffWordIds.isEmpty {
            for word in sortedWords where !word.isAyahEnd && rewayahDiffWordIds.contains(word.wordId) {
                let bounds = tightWordXBounds(for: word, in: line)
                let rect = CGRect(
                    x: slot.xShift + bounds.minX,
                    y: bandY,
                    width: max(4, bounds.maxX - bounds.minX),
                    height: bandH
                )
                fillRoundedRect(ctx: ctx, rect: rect, radius: bandRadius, color: rewayahDiffBgColor)
            }
        }

        // Layer 0: Theme zebra stripe (`Color(text).alpha(0.12)` on even `themeIndex` when `showThemes == true`)
        if !model.themeZebraVerses.isEmpty {
            let zebraColor = UIColor(model.themeSpec.themeZebraFill).cgColor
            drawMergedVerseBands(
                ctx: ctx, sortedWords: sortedWords, line: line, slot: slot,
                bandY: bandY, bandH: bandH, radius: bandRadius
            ) { word in
                model.themeZebraVerses.contains(word.verseKey) ? ("zebra", zebraColor) : nil
            }
        }

        // Layer 0.5 & 1: Bookmark Teal (`0.34`) beneath Persistent User Highlight (`0.30`), merged seamlessly
        let bands = model.verseBands
        if !bands.highlighted.isEmpty || !bands.bookmarked.isEmpty {
            let bookmarkColor = UIColor(model.themeSpec.bookmarkHighlightFill).cgColor
            drawMergedVerseBands(
                ctx: ctx, sortedWords: sortedWords, line: line, slot: slot,
                bandY: bandY, bandH: bandH, radius: bandRadius
            ) { word in
                if let color = bands.highlightColor(wordId: word.wordId, verseKey: word.verseKey) {
                    let c = BayaanHighlightPalette.resolveCanvasColor(hexOrKey: color, isDark: model.themeSpec.isDark)
                    return ("hl:\(color.lowercased())", UIColor(c).cgColor)
                }
                if bands.bookmarked.contains(wordId: word.wordId, verseKey: word.verseKey) {
                    return ("bookmark", bookmarkColor)
                }
                return nil
            }
        }

        // Layer 2a: Active playback verse band (merged seamlessly across the line)
        if !bands.playing.isEmpty {
            let playColor = UIColor(model.themeSpec.activeVerseFill).cgColor
            drawMergedVerseBands(
                ctx: ctx, sortedWords: sortedWords, line: line, slot: slot,
                bandY: bandY, bandH: bandH, radius: bandRadius
            ) { word in
                bands.playing.contains(wordId: word.wordId, verseKey: word.verseKey) ? ("play", playColor) : nil
            }
        }

        // Layer 2b: Flashed verse, in the selection tint as RN flashes it (the matched words go over it in 2c)
        let flash = MushafSearchFlash(
            verse: model.searchHighlightedVerse,
            wordPosition: model.searchHighlightedWordPosition,
            words: model.searchHighlightedWords,
            wordIds: model.searchHighlightedWordIds
        )
        if flash.verse != nil {
            let flashColor = UIColor(model.themeSpec.selectedVerseFill).cgColor
            drawMergedVerseBands(
                ctx: ctx, sortedWords: sortedWords, line: line, slot: slot,
                bandY: bandY, bandH: bandH, radius: bandRadius
            ) { word in
                flash.holds(wordId: word.wordId, verseKey: word.verseKey) ? ("flash", flashColor) : nil
            }
        }

        // Layer 2b.5: Structural ayah flags (`skippedAyah` / `similarAyah`, `useRecitationLineHighlights.ts:88-90,132-153`):
        // Color(mistakeColor).alpha(isDark ? 0.22 : 0.14), RoundedRect r=4 across the flagged ayah's words.
        if !model.recitationFlaggedAyahs.isEmpty {
            let ayahFlagColor = Self.mistakeAyahFlagCGColor(isDark: model.themeSpec.isDark)
            drawMergedVerseBands(
                ctx: ctx, sortedWords: sortedWords, line: line, slot: slot,
                bandY: bandY, bandH: bandH, radius: bandRadius
            ) { word in
                model.recitationFlaggedAyahs.contains(word.verseKey) ? ("ayahFlag", ayahFlagColor) : nil
            }
        }

        // Layer 2c: Word-level overlays (Recitation monochrome highlight, Karaoke active word, matched search words)
        // Exact `useRecitationLineHighlights.ts:42-99` & `useRecitationHiddenText.ts:14-16`:
        // - Active recited word = monochrome `text @ 0.25 light / 0.22 dark` (NEVER over hidden/unrecited words!)
        // - Already-recited word = subtle `text @ 0.06 light / 0.05 dark`
        // - ZERO placeholder bars for hidden words (strictly transparent instant-reveal)
        // - Mistake dotted underlines and stroked `^` carets render in `drawRecitationMarkOverlays` above glyphs.
        _ = addedMarkWordKeys
        for word in sortedWords {
            let bounds = tightWordXBounds(for: word, in: line)
            let wordRect = CGRect(
                x: slot.xShift + bounds.minX,
                y: bandY,
                width: max(4, bounds.maxX - bounds.minX),
                height: bandH
            )
            let isPlaying = word.verseKey == model.activePlayingVerse
            let isKaraoke = isPlaying && model.activeWordPosition == word.position && !word.isAyahEnd
            let isWordSearchFlash = flash.matches(
                verseKey: word.verseKey, position: word.position, isAyahEnd: word.isAyahEnd
            )
            let recitationKey = "\(word.verseKey.surah):\(word.verseKey.ayah):\(word.position)"
            let recitationStatus = !word.isAyahEnd ? model.recitationWordStatuses[recitationKey] : nil
            let isHiddenWord = model.effectiveRecitationHideText
                && !word.isAyahEnd
                && !isWordRevealedDuringRecitation(word, model: model)

            if let recStatus = recitationStatus, recStatus != .pending {
                let recColor: Color? = {
                    switch recStatus {
                    case .current:
                        // Suppress `.current` highlight on hidden/unrecited words (`m3_02` Ref)
                        return isHiddenWord
                            ? nil
                            : model.themeSpec.text.opacity(model.themeSpec.isDark ? 0.22 : 0.25)
                    case .revealed:
                        return model.themeSpec.text.opacity(model.themeSpec.isDark ? 0.05 : 0.06)
                    case .mistake, .skipped, .pending:
                        return nil
                    }
                }()
                if let recColor {
                    fillRoundedRect(ctx: ctx, rect: wordRect, radius: bandRadius, color: UIColor(recColor).cgColor)
                }
            } else if isKaraoke {
                fillRoundedRect(ctx: ctx, rect: wordRect, radius: bandRadius, color: UIColor(model.themeSpec.activeWordFill).cgColor)
            } else if isWordSearchFlash {
                fillRoundedRect(ctx: ctx, rect: wordRect, radius: bandRadius, color: UIColor(model.themeSpec.searchFlashFill).cgColor)
            }
        }

        // Layer 3: Multi-verse drag / long-press selection (`Color(text).alpha(0.15 dark / 0.18 light)`), merged seamlessly
        if !bands.selected.isEmpty {
            let selectColor = UIColor(model.themeSpec.selectedVerseFill).cgColor
            drawMergedVerseBands(
                ctx: ctx, sortedWords: sortedWords, line: line, slot: slot,
                bandY: bandY, bandH: bandH, radius: bandRadius
            ) { word in
                bands.selected.contains(wordId: word.wordId, verseKey: word.verseKey) ? ("selected", selectColor) : nil
            }
        }
    }

    private func isWordRevealedDuringRecitation(_ word: ShapedWordRunModel, model: DKMushafRenderModel) -> Bool {
        let key = "\(word.verseKey.surah):\(word.verseKey.ayah):\(word.position)"
        return !MushafPageCanvasView.isWordHiddenDuringRecitation(
            hideText: model.effectiveRecitationHideText,
            isAyahEnd: word.isAyahEnd,
            surah: word.verseKey.surah,
            ayah: word.verseKey.ayah,
            position1Based: word.position,
            revealedWords: model.recitationRevealedWords,
            revealedThrough: model.recitationRevealedThrough,
            wordStatus: model.recitationWordStatuses[key]
        )
    }

    private func fillRoundedRect(ctx: CGContext, rect: CGRect, radius: CGFloat, color: CGColor) {
        let path = UIBezierPath(roundedRect: rect, cornerRadius: radius)
        ctx.saveGState()
        ctx.setFillColor(color)
        ctx.addPath(path.cgPath)
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// Exact `origin/develop` `useRecitationMarkColors.ts:14-16` unified mistake color (`#FF6B6B` dark / `#D32F2F` light).
    private static func mistakeCGColor(isDark: Bool) -> CGColor {
        if isDark {
            return UIColor(red: 1.0, green: 0x6B / 255.0, blue: 0x6B / 255.0, alpha: 1.0).cgColor
        }
        return UIColor(red: 0xD3 / 255.0, green: 0x2F / 255.0, blue: 0x2F / 255.0, alpha: 1.0).cgColor
    }

    /// Exact `origin/develop` `useRecitationLineHighlights.ts:88-90` structural ayah flag tint
    /// (`Color(mistakeColor).alpha(isDark ? 0.22 : 0.14)`).
    private static func mistakeAyahFlagCGColor(isDark: Bool) -> CGColor {
        if isDark {
            return UIColor(red: 1.0, green: 0x6B / 255.0, blue: 0x6B / 255.0, alpha: 0.22).cgColor
        }
        return UIColor(red: 0xD3 / 255.0, green: 0x2F / 255.0, blue: 0x2F / 255.0, alpha: 0.14).cgColor
    }

    /// Computes exact RTL gap X center for an `.added` caret before `targetWord` (`SkiaLine.tsx:454-468,529`):
    /// midpoint of the space before the word in RTL, or `start + fontSize * 0.10 * 1.5` when first (rightmost) on line,
    /// clamped inside `[half, bounds.width - half]`.
    private func addedCaretX(
        for targetWord: ShapedWordRunModel,
        in line: ShapedLineModel,
        slot: LineSlot,
        fontSize: CGFloat
    ) -> CGFloat {
        let half = fontSize * 0.10
        let targetBounds = tightWordXBounds(for: targetWord, in: line)
        let startRight = slot.xShift + targetBounds.maxX

        // Find the closest preceding word to the RIGHT of `targetWord` on the same RTL line.
        var nearestPrevLeft: CGFloat? = nil
        for candidate in line.words where candidate.wordId != targetWord.wordId {
            let candBounds = tightWordXBounds(for: candidate, in: line)
            let candLeft = slot.xShift + candBounds.minX
            if candLeft >= startRight - 1.0 {
                if let existing = nearestPrevLeft {
                    nearestPrevLeft = min(existing, candLeft)
                } else {
                    nearestPrevLeft = candLeft
                }
            }
        }

        let rawX: CGFloat = if let prevLeft = nearestPrevLeft {
            (startRight + prevLeft) * 0.5
        } else {
            // First word on the RTL line (no preceding space): inset just past its right start edge.
            startRight + half * 1.5
        }
        return max(half, min(rawX, self.bounds.width - half))
    }

    /// Draws persistent round-cap dotted underlines for `.missed`/`.wrong` marks and stroked `^` chevron carets
    /// for `.added` marks directly matching `SkiaLine.tsx:495, 525-559`.
    private func drawRecitationMarkOverlays(
        ctx: CGContext,
        slot: LineSlot,
        model: DKMushafRenderModel,
        marksByWordKey: [String: RecitationMistakeSelection],
        addedMarkWordKeys: Set<String>
    ) {
        let line = slot.line
        let fontSize = CGFloat(max(10, line.effectiveFontSize))
        let dotWidth = max(1.5, fontSize * 0.07)
        let color = Self.mistakeCGColor(isDark: model.themeSpec.isDark)
        let bandBottom = slot.yTop + slot.slotHeight

        for word in line.words where !word.isAyahEnd {
            let key = "\(word.verseKey.surah):\(word.verseKey.ayah):\(word.position)"
            let bounds = tightWordXBounds(for: word, in: line)
            let x0 = slot.xShift + bounds.minX
            let x1 = slot.xShift + bounds.maxX

            if marksByWordKey[key] != nil {
                let y = bandBottom - dotWidth * 0.5
                let startX = x0 + dotWidth
                let endX = x1 - dotWidth
                if endX > startX {
                    ctx.saveGState()
                    ctx.setStrokeColor(color)
                    ctx.setLineWidth(dotWidth)
                    ctx.setLineCap(.round)
                    ctx.setLineDash(phase: 0, lengths: [0.01, dotWidth * 2.2])
                    ctx.move(to: CGPoint(x: startX, y: y))
                    ctx.addLine(to: CGPoint(x: endX, y: y))
                    ctx.strokePath()
                    ctx.restoreGState()
                }
            }

            if addedMarkWordKeys.contains(key) {
                let half = fontSize * 0.10
                let caretH = fontSize * 0.28
                let cx = addedCaretX(for: word, in: line, slot: slot, fontSize: fontSize)
                let topY = bandBottom - caretH
                ctx.saveGState()
                ctx.setStrokeColor(color)
                ctx.setLineWidth(dotWidth)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                ctx.move(to: CGPoint(x: cx - half, y: bandBottom))
                ctx.addLine(to: CGPoint(x: cx, y: topY))
                ctx.addLine(to: CGPoint(x: cx + half, y: bandBottom))
                ctx.strokePath()
                ctx.restoreGState()
            }
        }
    }

    /// Exact `origin/develop` `SkiaPage.tsx:198-213` & `SkiaSurahHeader.tsx:48-112` Surah header renderer:
    /// - Ornamental frame (`quran-common.ttf` U+E000) scaled strictly to full `lineWidth` (`scaledSize = (lineWidth / measuredW) * 100`,
    ///   NO `0.96` shrink and NO `1.45 * lineHeight` cap) with `scaleY = 0.85` on the ornament only
    /// - Calligraphic Surah name (`surah-name-qcf.ttf`) at exact `scaledSize * 0.40` centered inside the cartouche.
    private func drawSurahHeader(
        ctx: CGContext,
        pageNumber: UInt16,
        surahNumber: UInt16,
        yTop: CGFloat,
        yPosRelativeToContentTop: CGFloat,
        lineHeight: CGFloat,
        xOrigin: CGFloat,
        lineWidth: CGFloat,
        dividerColor: CGColor,
        nameColor: CGColor,
        resolver: BayaanAssetResolver
    ) {
        let topInset: CGFloat = yPosRelativeToContentTop < 1.0 ? 0 : lineHeight * 0.08
        let contentH = lineHeight - topInset
        let centerX = xOrigin + lineWidth * 0.5
        let centerY = yTop + topInset + contentH * 0.5

        var scaledSize: CGFloat = lineHeight * 1.05

        // 1. Ornamental divider frame (`quran-common.ttf`, glyph U+E000) spanning exact `lineWidth`
        if let probeFont = cachedCTFont(filename: "quran-common.ttf", size: 100, resolver: resolver) {
            var ch = BayaanSurahHeaderGlyphs.dividerChar
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(probeFont, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(probeFont, .horizontal, &gid, &adv, 1)
                if adv.width > 1 {
                    scaledSize = 100.0 * (lineWidth / adv.width)
                }
                if let dividerFont = cachedCTFont(filename: "quran-common.ttf", size: scaledSize, resolver: resolver) {
                    var scaledAdv = CGSize.zero
                    CTFontGetAdvancesForGlyphs(dividerFont, .horizontal, &gid, &scaledAdv, 1)
                    let divAsc = CTFontGetAscent(dividerFont)
                    let divDesc = CTFontGetDescent(dividerFont)
                    let divGlyphH = divAsc + divDesc
                    let verticalOffset = topInset + max(0, (contentH - divGlyphH) * 0.5)
                    let baselineY = yTop + verticalOffset + divAsc
                    let drawX = xOrigin + (lineWidth - scaledAdv.width) * 0.5

                    ctx.saveGState()
                    ctx.textMatrix = .identity
                    // Match Skia centered-page Yoga pixel rounding on opening pages 1-2 (`-1/3 pt`);
                    // full 15-line pages (`pageNumber > 2`) start at integer `padTop` with zero ornament shift (`[R4-03]`).
                    let ornamentYOffset: CGFloat = pageNumber <= 2 ? -(1.0 / 3.0) : 0
                    ctx.translateBy(x: centerX, y: centerY + ornamentYOffset)
                    ctx.scaleBy(x: 1.0, y: 0.85) // Exact `scaleY = 0.85` from SkiaSurahHeader.tsx
                    ctx.translateBy(x: -centerX, y: -centerY)
                    ctx.translateBy(x: 0, y: baselineY)
                    ctx.scaleBy(x: 1.0, y: -1.0)
                    ctx.setFillColor(dividerColor)
                    var pos = CGPoint(x: drawX, y: 0)
                    CTFontDrawGlyphs(dividerFont, &gid, &pos, 1, ctx)
                    ctx.restoreGState()
                }
            }
        }

        // 2. Calligraphic Surah Name (`surah-name-qcf.ttf`) at exact `scaledSize * 0.40`,
        //    centered via SkParagraph font-metrics (`SkiaSurahHeader.tsx:104-112`, ascent=3940, descent=-2520)
        //    rather than glyph ink bbox.
        let nameSize = scaledSize * 0.40
        if let scalar = BayaanSurahHeaderGlyphs.qcfScalar(for: surahNumber),
           let qcfFont = cachedCTFont(filename: "surah-name-qcf.ttf", size: nameSize, resolver: resolver) {
            var ch = UniChar(scalar.value)
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(qcfFont, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(qcfFont, .horizontal, &gid, &adv, 1)
                let qAsc = CTFontGetAscent(qcfFont)
                let qDesc = CTFontGetDescent(qcfFont)
                let x = -adv.width * 0.5
                let yOff = -(qAsc - qDesc) * 0.5
                let layerRect = MushafPageGeometry.surahNameLayerRect(
                    xOrigin: xOrigin,
                    yTop: yTop,
                    lineWidth: lineWidth,
                    lineHeight: lineHeight,
                    centerY: centerY,
                    ascent: qAsc,
                    descent: qDesc
                )

                ctx.saveGState()
                ctx.beginTransparencyLayer(in: layerRect, auxiliaryInfo: nil)
                ctx.saveGState()
                ctx.textMatrix = .identity
                // Match Skia `SkParagraph` centering rounding (`+1px @3x` = `+1/3 pt` down in screen Y).
                ctx.translateBy(x: centerX, y: centerY + (1.0 / 3.0))
                ctx.scaleBy(x: 1.0, y: -1.0)
                ctx.setFillColor(nameColor)
                var pos = CGPoint(x: x, y: yOff)
                CTFontDrawGlyphs(qcfFont, &gid, &pos, 1, ctx)
                ctx.restoreGState()
                ctx.setBlendMode(.sourceIn)
                ctx.setFillColor(nameColor)
                ctx.fill(layerRect)
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            }
        }
    }

    private func drawShapedLineGlyphs(
        ctx: CGContext,
        slot: LineSlot,
        model: DKMushafRenderModel,
        fontFilename: String,
        defaultColor: CGColor,
        tajweedEnabled: Bool,
        silahSpans: [RewayahSilahSpanModel],
        allahLineSpans: LineAllahNameSpansModel?,
        marksByWordKey: [String: RecitationMistakeSelection],
        resolver: BayaanAssetResolver
    ) {
        let line = slot.line
        guard !line.glyphs.isEmpty || !line.fallbackGlyphs.isEmpty else { return }

        let fontSize = CGFloat(max(10, line.effectiveFontSize))
        guard let ctFont = cachedCTFont(filename: fontFilename, size: fontSize, resolver: resolver) else {
            return
        }

        // Exact `SkiaLine.tsx:55-58,158` (`TextHeightBehavior.DisableAll`, zero half-leading) +
        // SkParagraph `InternalLineMetrics::round()` (rounds `ascent` to whole points) &
        // SkCanvas pixel-snapped `adjustedYTop` (eliminates period-5 fractional drift & `m2_02 L3` baseline offset).
        let ascent = CTFontGetAscent(ctFont)
        let descent = CTFontGetDescent(ctFont)
        let lineBlockH = ascent + descent
        let adjustedYTop: CGFloat = (line.lineType == .basmallah && model.shapedPage.pageNumber > 2)
            ? slot.yTop + max(0, (slot.slotHeight - lineBlockH) * 0.5)
            : slot.yTop
        let screenScale = max(1.0, traitCollection.displayScale > 0 ? traitCollection.displayScale : contentScaleFactor)
        let snappedYTop = (adjustedYTop * screenScale).rounded() / screenScale
        let baselineY = snappedYTop + ascent.rounded()

        // Build per-cluster foreground color lookup (order: Tajweed -> Silah -> Allah/Rabb)
        var clusterColorMap: [UInt32: CGColor] = [:]
        if tajweedEnabled && !line.tajweedSpans.isEmpty {
            for span in line.tajweedSpans where span.startChar < span.endChar {
                let color = Self.cgColor(argb: span.colorArgb)
                for c in span.startChar..<span.endChar {
                    clusterColorMap[c] = color
                }
            }
        }
        if !silahSpans.isEmpty {
            for span in silahSpans where span.startChar < span.endChar {
                let color = Self.cgColor(argb: span.colorArgb)
                for c in span.startChar..<span.endChar {
                    clusterColorMap[c] = color
                }
            }
        }
        if let allahLine = allahLineSpans, !allahLine.spans.isEmpty {
            let allahColor = Self.cgColor(hex: allahLine.colorHex)
            for span in allahLine.spans where span.startChar < span.endChar {
                for c in span.startChar..<span.endChar {
                    clusterColorMap[c] = allahColor
                }
            }
        }

        // Build per-wordId override lookup for hidden recitation words and active mistake marks.
        // Exact `useRecitationMarkColors.ts:35` (`m.status === 'mistake' && m.kind !== 'added'`):
        // ONLY active `.mistake` words get red glyph foreground; once `.corrected`, glyphs revert
        // to default text color while staying visible and keeping ONLY the dotted underline.
        var hiddenWordIds: Set<UInt32> = []
        var mistakeWordColors: [UInt32: CGColor] = [:]
        if model.effectiveRecitationHideText || !marksByWordKey.isEmpty {
            let unifiedMistakeColor = Self.mistakeCGColor(isDark: model.themeSpec.isDark)
            for word in line.words where !word.isAyahEnd {
                let key = "\(word.verseKey.surah):\(word.verseKey.ayah):\(word.position)"
                let mark = marksByWordKey[key]
                if let mark, mark.status == .mistake {
                    mistakeWordColors[word.wordId] = unifiedMistakeColor
                } else if mark == nil && model.effectiveRecitationHideText && !isWordRevealedDuringRecitation(word, model: model) {
                    hiddenWordIds.insert(word.wordId)
                }
            }
        }

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.translateBy(x: slot.xShift, y: baselineY)
        ctx.scaleBy(x: 1.0, y: -1.0)

        let strokeWidth = model.arabicTextWeight.strokeWidth(fontSize: fontSize)
        if strokeWidth > 0 {
            ctx.setLineWidth(strokeWidth)
            ctx.setLineJoin(.round)
            ctx.setTextDrawingMode(.fillStroke)
        } else {
            ctx.setTextDrawingMode(.fill)
        }

        // Batch consecutive glyphs sharing the same CGColor for 120 Hz speed
        var batchGlyphs: [CGGlyph] = []
        var batchPositions: [CGPoint] = []
        batchGlyphs.reserveCapacity(line.glyphs.count)
        batchPositions.reserveCapacity(line.glyphs.count)
        var currentColor: CGColor = defaultColor

        func flushBatch(_ font: CTFont) {
            guard !batchGlyphs.isEmpty else { return }
            ctx.setFillColor(currentColor)
            if strokeWidth > 0 {
                ctx.setStrokeColor(currentColor)
            }
            CTFontDrawGlyphs(font, &batchGlyphs, &batchPositions, batchGlyphs.count, ctx)
            batchGlyphs.removeAll(keepingCapacity: true)
            batchPositions.removeAll(keepingCapacity: true)
        }

        // Glyph 0 means the font lacks the character; the IndoPak font draws it as a question mark.
        func paint(_ glyphs: [PositionedGlyphModel], with font: CTFont) {
            for g in glyphs where g.glyphId != 0 {
                if let wid = g.wordId, hiddenWordIds.contains(wid) {
                    continue
                }
                let color: CGColor
                if let wid = g.wordId, let mistakeColor = mistakeWordColors[wid] {
                    color = mistakeColor
                } else {
                    color = clusterColorMap[g.cluster] ?? defaultColor
                }
                if color != currentColor {
                    flushBatch(font)
                    currentColor = color
                }
                batchGlyphs.append(CGGlyph(g.glyphId))
                batchPositions.append(CGPoint(x: CGFloat(g.x), y: CGFloat(g.yOffset)))
            }
            flushBatch(font)
        }
        paint(line.glyphs, with: ctFont)

        // Marks the page font lacks (IndoPak). Their ids belong to the fallback font.
        if let fallback = MushafFallbackFont.filename(family: line.fallbackFontFamily),
           let font = cachedCTFont(filename: fallback, size: fontSize, resolver: resolver) {
            paint(line.fallbackGlyphs, with: font)
        }

        ctx.restoreGState()
    }

    private static func cgColor(argb: UInt32) -> CGColor {
        let a = CGFloat((argb >> 24) & 0xFF) / 255.0
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >> 8) & 0xFF) / 255.0
        let b = CGFloat(argb & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: a > 0 ? a : 1.0).cgColor
    }

    private static func cgColor(hex: String) -> CGColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard let value = UInt64(cleaned, radix: 16) else {
            return UIColor.systemYellow.cgColor
        }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: 1.0).cgColor
    }
}
#endif
