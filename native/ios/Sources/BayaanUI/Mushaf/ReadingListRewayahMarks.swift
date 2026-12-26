import BayaanCoreModels
import Foundation

/// The 'Show differences' colours of one drawn word. The ranges count the word's Unicode scalars.
struct ReadingListRewayahMark: Equatable, Sendable {
    /// Part of the word that reads differently from Hafs, tinted behind the text.
    var tint: Range<Int>? = nil
    var tintArgb: UInt32
    /// Silah letters, drawn in their own colour.
    var silah: [Range<Int>] = []
    var silahArgb: UInt32
}

/// The differences from Hafs of the reading list's words (RN `verseOverlays.ts`). Rust places them in the
/// text of a mushaf line; the list draws words, so they are moved to the start of their word.
enum ReadingListRewayahMarks {
    /// Marks of `wordIds`, the words of the rows of `page`. A verse can run over a page break, so the
    /// neighbouring pages are read when a word is not on `page`.
    static func marks(
        of wordIds: Set<UInt32>,
        page: UInt16,
        totalPages: UInt16,
        layout: (UInt16) -> PageLayout?,
        diffs: (UInt16) -> PageRewayahDiffsModel
    ) -> [UInt32: ReadingListRewayahMark] {
        var marks: [UInt32: ReadingListRewayahMark] = [:]
        var missing = wordIds
        var pages = [page]
        if page > 1 { pages.append(page - 1) }
        if page < totalPages { pages.append(page + 1) }
        for target in pages where !missing.isEmpty {
            guard let found = layout(target) else { continue }
            let starts = wordStarts(in: found)
            let here = missing.filter { starts[$0] != nil }
            guard !here.isEmpty else { continue }
            missing.subtract(here)
            add(diffs(target), of: here, starts: starts, to: &marks)
        }
        return marks
    }

    /// Where each word starts in the space-joined text of its line, in Unicode scalars.
    static func wordStarts(in layout: PageLayout) -> [UInt32: Int] {
        var starts: [UInt32: Int] = [:]
        for line in layout.lines where line.lineType == .ayah {
            var cursor = 0
            for (index, word) in line.words.enumerated() {
                if index > 0 { cursor += 1 }
                starts[word.id] = cursor
                cursor += word.text.unicodeScalars.count
            }
        }
        return starts
    }

    /// `range` of the Unicode scalars of `text` as attributed strings count it, or `nil` when none of it is there.
    static func utf16Range(_ range: Range<Int>, in text: String) -> NSRange? {
        let scalars = text.unicodeScalars
        let inside = range.clamped(to: 0..<scalars.count)
        guard !inside.isEmpty else { return nil }
        let lower = scalars.index(scalars.startIndex, offsetBy: inside.lowerBound)
        let upper = scalars.index(scalars.startIndex, offsetBy: inside.upperBound)
        return NSRange(lower..<upper, in: text)
    }

    private static func add(
        _ diffs: PageRewayahDiffsModel,
        of wordIds: Set<UInt32>,
        starts: [UInt32: Int],
        to marks: inout [UInt32: ReadingListRewayahMark]
    ) {
        let blank = ReadingListRewayahMark(tintArgb: diffs.diffBackgroundArgb, silahArgb: diffs.silahColorArgb)
        func inWord(_ wordId: UInt32, _ start: UInt32, _ end: UInt32) -> Range<Int>? {
            guard wordIds.contains(wordId), let wordStart = starts[wordId] else { return nil }
            let lower = Int(start) - wordStart
            let upper = Int(end) - wordStart
            return lower >= 0 && upper > lower ? lower..<upper : nil
        }
        for span in diffs.wordDiffs {
            guard let range = inWord(span.wordId, span.startChar, span.endChar) else { continue }
            marks[span.wordId, default: blank].tint = range
        }
        for span in diffs.silahSpans {
            guard let range = inWord(span.wordId, span.startChar, span.endChar) else { continue }
            marks[span.wordId, default: blank].silah.append(range)
        }
    }
}
