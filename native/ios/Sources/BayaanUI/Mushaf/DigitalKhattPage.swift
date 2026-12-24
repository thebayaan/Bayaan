import BayaanCoreModels
import Foundation

/// Size of a Digital Khatt page (`SkiaPage.tsx`): it follows the page width only. The Arabic Font Size setting
/// belongs to the reading list; another font size at the same line width would break the justification.
struct DigitalKhattPageMetrics: Equatable {
    let lineWidth: CGFloat
    let fontSize: CGFloat

    init(pageWidth: CGFloat, paddingHorizontal: CGFloat) {
        let contentWidth = max(120, pageWidth - paddingHorizontal * 2)
        let scale = contentWidth / 17000
        lineWidth = max(100, contentWidth - 400 * scale * 2)
        fontSize = max(12, 1000 * scale * 0.9)
    }
}

/// What a page cell draws: a layout, its glyphs, and the renderer and rewayah those glyphs belong to
/// (glyph ids only fit the font they were shaped with).
struct MushafShownPage: Equatable {
    var layout: PageLayout?
    var shapedPage: ShapedPageModel?
    var renderer: MushafRenderer
    var rewayah: RewayahId

    /// A complete Digital Khatt page, worth keeping until its successor is shaped.
    var isDrawnDigitalKhatt: Bool {
        layout != nil && shapedPage?.hasGlyphs == true && !renderer.usesQcfGlyphs(for: rewayah)
    }

    /// Fills what is still being loaded or shaped from the page drawn before (`SkiaPage.tsx`: "the previous
    /// frame stays up until it is ready"). Glyphs shaped for another line width do not fit and are not used.
    func filled(from drawn: MushafShownPage?, pageNumber: UInt16, lineWidth: CGFloat) -> MushafShownPage {
        guard !renderer.usesQcfGlyphs(for: rewayah),
              let drawn, drawn.layout?.pageNumber == pageNumber
        else { return self }
        var page = self
        page.layout = layout ?? drawn.layout
        if shapedPage == nil, let glyphs = drawn.shapedPage,
           abs(CGFloat(glyphs.viewportWidth) - lineWidth) <= 3 {
            page.shapedPage = glyphs
            page.renderer = drawn.renderer
            page.rewayah = drawn.rewayah
        }
        return page
    }
}

extension ShapedPageModel {
    var hasGlyphs: Bool {
        isShaped && lines.contains { !$0.glyphs.isEmpty }
    }
}

extension ShapedLineModel {
    /// Horizontal extent of the band behind this line while the basmala of `surah` is recited, or nil when the
    /// line is not that basmala (`basmalaPlaybackLines` in `verseHighlightLayers.ts`).
    func recitedBasmalaExtent(surah: UInt16?) -> ClosedRange<CGFloat>? {
        guard lineType == .basmallah, let surah, surahNumber == surah else { return nil }
        let inked = glyphs.filter { $0.xAdvance > 0 }
        guard let left = inked.map(\.x).min(),
              let right = inked.map({ $0.x + $0.xAdvance }).max()
        else { return nil }
        return CGFloat(left)...CGFloat(right)
    }
}
