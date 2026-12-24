/// Colours of the basmala above a surah in the reading list (RN `BasmalaHeader.tsx`).
enum ReadingListBasmala {
    /// The character each glyph of `DigitalKhattBasmalaGlyphs`' table for the font draws, in the table's
    /// order: HarfBuzz's character clusters for the Hafs basmala without tatweel, shaped with `basm=1`.
    static func glyphCharacters(fontFilename: String) -> [Int]? {
        switch fontFilename {
        case "DigitalKhattQuranicV1.otf":
            return [
                37, 36, 35, 35, 34, 33, 31, 32, 30, 29, 28, 28, 27, 26, 25, 24, 23, 22, 21, 20, 18, 19,
                17, 16, 15, 15, 14, 13, 12, 10, 11, 9, 8, 7, 7, 6, 5, 4, 3, 2, 1, 0, 0,
            ]
        case "DigitalKhattFont.otf", "DigitalKhattIndoPak.otf":
            return [
                37, 36, 35, 35, 34, 33, 31, 32, 30, 29, 28, 28, 27, 26, 25, 25, 24, 23, 22, 21, 20, 18,
                19, 17, 16, 15, 15, 14, 13, 12, 10, 11, 9, 8, 7, 7, 6, 5, 4, 3, 2, 1, 0, 0,
            ]
        default:
            return nil
        }
    }

    /// The colour of each glyph of the table: that of the last span holding its character.
    static func glyphInks<Ink>(fontFilename: String, spans: [(range: Range<Int>, ink: Ink)]) -> [Ink?]? {
        glyphCharacters(fontFilename: fontFilename)?.map { character in
            spans.last { $0.range.contains(character) }?.ink
        }
    }

    /// The name of Allah in the basmala of any rewayah, in Unicode scalar offsets: its second word. The
    /// rewayat spell it differently, so offsets found in the Hafs text do not fit them.
    static func divineName(in text: String) -> Range<Int>? {
        let scalars = Array(text.unicodeScalars)
        guard let gap = scalars.firstIndex(of: " ") else { return nil }
        let start = gap + 1
        let end = scalars[start...].firstIndex(of: " ") ?? scalars.count
        return start < end ? start..<end : nil
    }
}
