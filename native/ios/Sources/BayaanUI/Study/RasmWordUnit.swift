import BayaanCoreModels
import Foundation

/// One word (or joined words) of a verse whose mushaf spelling differs from the standard one,
/// with every shown difference: `rasmForWord` and `shownRasmNotes` in `wordStudyFormat.ts`.
struct RasmWordUnit: Hashable, Sendable {
    let verseKey: VerseKey
    let wordFrom: UInt16
    let wordTo: UInt16
    /// The whole standard (imla'i) spelling.
    let imlaei: String
    private(set) var notes: [RasmNoteModel]

    /// Groups the shown notes by the words they belong to, in the order of the notes.
    static func units(from notes: [RasmNoteModel]) -> [RasmWordUnit] {
        var units: [RasmWordUnit] = []
        for note in notes where note.basis.isShown {
            let known = units.firstIndex {
                $0.verseKey == note.verseKey && $0.wordFrom == note.wordFrom && $0.wordTo == note.wordTo
            }
            if let known {
                units[known].notes.append(note)
            } else {
                units.append(
                    RasmWordUnit(
                        verseKey: note.verseKey,
                        wordFrom: note.wordFrom,
                        wordTo: note.wordTo,
                        imlaei: note.imlaei,
                        notes: [note]
                    )
                )
            }
        }
        return units
    }

    /// The app's text of the unit; `nil` when one of its words is unknown.
    func mushafText(in words: [WbwWord]) -> String? {
        guard wordFrom <= wordTo else { return nil }
        var texts: [String] = []
        for position in wordFrom...wordTo {
            guard let text = words.first(where: { $0.position == position })?.textUthmani, !text.isEmpty else {
                return nil
            }
            texts.append(text)
        }
        return texts.joined(separator: " ")
    }

    /// The standard spelling, split into marked (differing) and unmarked letters.
    var standardRuns: [MarkedTextRun] {
        MarkedTextRun.runs(
            of: imlaei,
            marks: notes.compactMap { note in
                guard let from = note.markFrom, let to = note.markTo else { return nil }
                return (Int(from), Int(to))
            }
        )
    }
}

/// A piece of a text that is wholly marked or wholly unmarked (`markRuns` in `word-study/text.ts`).
struct MarkedTextRun: Hashable, Sendable {
    let text: String
    let marked: Bool

    /// Splits `text` by the UTF-16 ranges `[from, to)` of `marks`.
    static func runs(of text: String, marks: [(from: Int, to: Int)]) -> [MarkedTextRun] {
        let source = text as NSString
        let ranges = marks
            .map { (from: max(0, $0.from), to: min(source.length, $0.to)) }
            .filter { $0.to > $0.from }
            .sorted { $0.from < $1.from }

        var runs: [MarkedTextRun] = []
        var at = 0
        func append(upTo end: Int, marked: Bool) {
            guard end > at else { return }
            let piece = source.substring(with: NSRange(location: at, length: end - at))
            if let last = runs.last, last.marked == marked {
                runs[runs.count - 1] = MarkedTextRun(text: last.text + piece, marked: marked)
            } else {
                runs.append(MarkedTextRun(text: piece, marked: marked))
            }
            at = end
        }
        for range in ranges {
            append(upTo: range.from, marked: false)
            append(upTo: range.to, marked: true)
        }
        append(upTo: source.length, marked: false)
        return runs
    }
}
