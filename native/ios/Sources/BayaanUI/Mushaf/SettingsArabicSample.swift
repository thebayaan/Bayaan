import Foundation

/// The Arabic size sample of Mushaf Settings: verse 1:1 as the open rewayah spells it
/// (`MushafSettingsContent.tsx`), cut into words.
struct SettingsArabicSample: Equatable {
    /// A word and the Unicode scalars of `text` it covers, for the colour spans.
    struct Word: Equatable {
        let text: String
        let start: UInt32
        let end: UInt32
    }

    let text: String
    let words: [Word]
    /// The ayah mark, only where the rewayah numbers the basmala as the first verse.
    let ayahMedallion: String?

    /// - Parameter hafsFallback: shown when the engine has no text; empty under another rewayah.
    init(verseText: String?, hafsFallback: String, numbersBasmala: Bool) {
        let read = verseText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let text = read.isEmpty ? hafsFallback : read
        var words: [Word] = []
        var start: UInt32 = 0
        for scalars in text.unicodeScalars.split(separator: " ", omittingEmptySubsequences: false) {
            let end = start + UInt32(scalars.count)
            if end > start {
                words.append(Word(text: String(String.UnicodeScalarView(scalars)), start: start, end: end))
            }
            start = end + 1
        }
        self.text = text
        self.words = words
        self.ayahMedallion = numbersBasmala ? "\u{06DD}\u{0661}" : nil
    }
}
