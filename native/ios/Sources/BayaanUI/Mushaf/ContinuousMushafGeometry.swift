import Foundation

/// Geometry of the vertical Mushaf scroll (`continuousRenderConstants.ts`, `continuousPageOffsets.ts`,
/// `getMushafLayout` in `constants.ts`): the pages run on as one strip, each as tall as its lines.
struct ContinuousMushafGeometry: Equatable, Sendable {
    /// Width of the page column, and its distance from the left edge of the viewport.
    let pageWidth: CGFloat
    let pageLeft: CGFloat
    let paddingHorizontal: CGFloat
    let lineHeight: CGFloat
    /// Room above the first page and below the last one.
    let topInset: CGFloat
    let bottomInset: CGFloat

    private static let slotsPerPage = 15

    /// The opening pages hold 8 lines in both shipped layouts, every other page 15.
    static func lineCount(ofPage page: UInt16) -> Int {
        page <= 2 ? 8 : slotsPerPage
    }

    /// - Parameters:
    ///   - viewport: the whole window, which the scroll fills.
    ///   - topGap: `verticalScale(60)`, below the top safe area.
    ///   - bottomGap: `verticalScale(80)`, above the bottom safe area.
    init(
        viewport: CGSize,
        safeTop: CGFloat,
        safeBottom: CGFloat,
        safeLeft: CGFloat,
        safeRight: CGFloat,
        isTablet: Bool,
        topGap: CGFloat,
        bottomGap: CGFloat
    ) {
        let landscape = viewport.width >= viewport.height
        let compact = viewport.height < 700
        let width: CGFloat
        let left: CGFloat
        let padding: CGFloat
        // Line height of the paged page, which a short screen keeps.
        var pagedLineHeight = CGFloat.greatestFiniteMagnitude
        if isTablet {
            // In landscape the page is as wide as one page of the spread.
            width = landscape
                ? min(640, ((viewport.width - 12) / 2).rounded(.down))
                : min(720, viewport.width)
            left = max(0, (viewport.width - width) / 2)
            padding = 24
            let paddingTop = max(safeTop, 8) + 28
            let paddingBottom = max(max(safeBottom, 8) + 24, 43)
            pagedLineHeight = (viewport.height - paddingTop - paddingBottom) / CGFloat(Self.slotsPerPage)
        } else {
            width = landscape ? viewport.width - safeLeft - safeRight : viewport.width
            left = landscape ? safeLeft : 0
            padding = compact ? 4 : 8
            // A phone on its side scrolls anyway: the width alone sizes its lines.
            if !landscape {
                let gutters: CGFloat = compact ? 95 + 70 : 130 + 100
                pagedLineHeight = (viewport.height - gutters) / CGFloat(Self.slotsPerPage)
            }
        }
        pageWidth = max(1, width)
        pageLeft = left
        paddingHorizontal = padding
        lineHeight = max(1, min(pagedLineHeight, max(1, width - padding * 2) * 0.1))
        topInset = safeTop + topGap
        bottomInset = safeBottom + bottomGap
    }

    var contentWidth: CGFloat { max(1, pageWidth - paddingHorizontal * 2) }

    func height(ofPage page: UInt16) -> CGFloat {
        CGFloat(Self.lineCount(ofPage: page)) * lineHeight
    }

    /// The canvas runs past its last line by this, so that line's marks are not cut.
    var bottomOverflow: CGFloat { (contentWidth / 17000 * 1000 * 0.9).rounded(.up) }

    /// The page canvas always has 15 line slots.
    var canvasHeight: CGFloat { CGFloat(Self.slotsPerPage) * lineHeight + bottomOverflow }

    /// A short page is drawn in the middle of the canvas: this moves its first line to the page's top.
    func canvasOffset(forPage page: UInt16) -> CGFloat {
        -CGFloat(Self.slotsPerPage - Self.lineCount(ofPage: page)) * lineHeight / 2
    }

    /// The page the reader is on (`VERTICAL_READER_VIEWABILITY`): the first one, top down, that is wholly
    /// on screen or covers half of it. `nil` when none does.
    static func currentPage(
        among pages: [(page: UInt16, top: CGFloat, bottom: CGFloat)],
        viewportTop: CGFloat,
        viewportHeight: CGFloat
    ) -> UInt16? {
        let viewportBottom = viewportTop + viewportHeight
        return pages.sorted { $0.page < $1.page }.first { item in
            guard item.top < viewportBottom, item.bottom > viewportTop else { return false }
            if item.top >= viewportTop && item.bottom <= viewportBottom { return true }
            let visible = min(item.bottom, viewportBottom) - max(item.top, viewportTop)
            return visible >= viewportHeight * 0.5
        }?.page
    }

    /// Where the scroll rests to show `page`: its first line at the top, and page 1 below the top room.
    static func scrollOffset(
        toPage page: UInt16,
        pageTop: CGFloat,
        contentHeight: CGFloat,
        viewportHeight: CGFloat
    ) -> CGFloat {
        guard page > 1 else { return 0 }
        return max(0, min(pageTop, contentHeight - viewportHeight))
    }
}
