import CoreGraphics

/// Where Skia places the lines of a verse. It puts half the font's line gap over and under each line and
/// rounds the line. `TextHeightBehavior.DisableAll` (`SkiaVerseText.tsx`) leaves the gap out only over the
/// first line and under the last.
enum ReadingListLineSpacing {
    /// Top of a line's letters, without the gap over them.
    static func lineTop(_ index: Int, height: CGFloat, gap: CGFloat) -> CGFloat {
        guard index > 0 else { return 0 }
        return (height + gap / 2).rounded() + CGFloat(index - 1) * (height + gap).rounded() + gap / 2
    }

    static func textHeight(lines: Int, height: CGFloat, gap: CGFloat) -> CGFloat {
        guard lines > 1 else { return height.rounded() }
        let outer = (height + gap / 2).rounded()
        return outer * 2 + CGFloat(lines - 2) * (height + gap).rounded()
    }
}
