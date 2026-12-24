#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Touch targets and layer bounds of a Mushaf page, apart from the views so they can be tested.
enum MushafPageGeometry {
    /// The vertical slot of one page line.
    struct LineBounds {
        let yTop: CGFloat
        let height: CGFloat
        /// Whether the line holds words that can be touched.
        let isText: Bool
    }

    /// The text line under `y`. Slots touch, so each one owns exactly `yTop ..< yTop + height` and a line never
    /// answers for a touch on its neighbour (`findLineAtY` in `SkiaPage.tsx`, `qcfWordAt`). A touch outside
    /// every slot goes to the nearest text line within `margin`.
    static func textLine(atY y: CGFloat, in lines: [LineBounds], margin: CGFloat = 0) -> Int? {
        if let index = lines.firstIndex(where: { y >= $0.yTop && y < $0.yTop + $0.height }) {
            return lines[index].isText ? index : nil
        }
        func distance(_ line: LineBounds) -> CGFloat {
            y < line.yTop ? line.yTop - y : y - (line.yTop + line.height)
        }
        let near = lines.indices.filter { lines[$0].isText && margin > 0 && distance(lines[$0]) <= margin }
        return near.min { distance(lines[$0]) < distance(lines[$1]) }
    }

    /// How far a surah header sits down in its slot (`SkiaSurahHeader.tsx`): 8% of the line, so the
    /// frame clears the vowel marks of the line above. Not on the first line, which has none above it.
    static func surahHeaderTopInset(yInContent: CGFloat, lineHeight: CGFloat) -> CGFloat {
        yInContent < 1 ? 0 : lineHeight * 0.08
    }

    /// Baseline of the frame glyph below the slot's top: centred by the font's ascent and descent, and
    /// never above `topInset`.
    static func surahHeaderBaseline(topInset: CGFloat, lineHeight: CGFloat, ascent: CGFloat, descent: CGFloat) -> CGFloat {
        topInset + max(0, (lineHeight - topInset - (ascent + descent)) * 0.5) + ascent
    }

    /// The band over a run of words on a Mushaf 1440 line (`lineHighlightShapes`, `qcfDrawing.ts`): just
    /// inside the line's slot, so two lines do not merge, and a little past the first and last letters.
    static func qcfBandRect(minX: CGFloat, maxX: CGFloat, yTop: CGFloat, lineHeight: CGFloat, fontSize: CGFloat) -> CGRect {
        let pad = fontSize * 0.06
        return CGRect(x: minX - pad, y: yTop + lineHeight * 0.04, width: maxX - minX + pad * 2, height: lineHeight * 0.92)
    }

    /// The word nearest `x`, at distance 0 inside its box, or nil when even that one is farther than `slack`.
    /// In a gap the closer word wins; the first one wins a tie.
    static func nearestWord(toX x: CGFloat, in words: [ClosedRange<CGFloat>], slack: CGFloat) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for (index, word) in words.enumerated() {
            let distance = max(0, word.lowerBound - x, x - word.upperBound)
            if best.map({ distance < $0.distance }) ?? true {
                best = (index, distance)
            }
        }
        guard let best, best.distance <= slack else { return nil }
        return best.index
    }

    /// How far beyond its words a Mushaf 1440 line still takes a touch (`qcfWordAt`): the gap between two
    /// words, at least a quarter of the font size. `words` are in reading order, right to left.
    static func qcfWordSlack(words: [ClosedRange<CGFloat>], fontSize: CGFloat) -> CGFloat {
        let gap = words.count > 1 ? words[0].lowerBound - words[1].upperBound : 0
        return max(gap, fontSize * 0.25)
    }

    /// The transparency layer a surah name is recoloured in. Core Graphics clips a layer to its rectangle, and
    /// the name is sized by the line width, so on wide, low lines it is taller than its line slot.
    static func surahNameLayerRect(
        xOrigin: CGFloat,
        yTop: CGFloat,
        lineWidth: CGFloat,
        lineHeight: CGFloat,
        centerY: CGFloat,
        ascent: CGFloat,
        descent: CGFloat
    ) -> CGRect {
        let glyphHeight = ascent + descent
        let glyphBox = CGRect(x: xOrigin, y: centerY - glyphHeight * 0.5 - 2, width: lineWidth, height: glyphHeight + 4)
        return glyphBox.union(CGRect(x: xOrigin, y: yTop, width: lineWidth, height: lineHeight))
    }
}
