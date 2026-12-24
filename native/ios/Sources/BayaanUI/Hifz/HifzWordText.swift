import BayaanCoreModels
import Foundation

/// The mushaf's own word for each word the recogniser counts.
enum HifzWordText {
    /// The verse where the recogniser counts the last mushaf word as two
    /// (`TILAWA_WORD_OVERRIDES` in `components/mushaf/skia/recitedWord.ts`).
    private static let splitLastWordVerse = VerseKey(surah: 37, ayah: 130)

    /// Words of the Hafs `verseText`, indexed by `HifzWordState.wordInAyah`.
    ///
    /// The Digital Khatt text has the recogniser's words in every verse. The word-by-word rows do not:
    /// they keep `بَعْدَ مَا` of 2:181, 8:6 and 13:37 in one row, so a row number is not a word index there.
    static func words(of verseKey: VerseKey, in verseText: String) -> [String] {
        var words = verseText
            .split(whereSeparator: \.isWhitespace)
            .filter(hasLetter)
            .map(String.init)
        if verseKey == splitLastWordVerse, words.count == 4 {
            let whole = words[2] + " " + words[3]
            words[2] = whole
            words[3] = whole
        }
        return words
    }

    /// `false` for a pause mark that stands alone between two words.
    private static func hasLetter(_ token: Substring) -> Bool {
        token.unicodeScalars.contains { $0.properties.generalCategory == .otherLetter }
    }
}
