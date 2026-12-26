import BayaanCoreModels

/// The mushaf's own (DigitalKhatt) Hafs text of word-by-word words, which the word screens draw in the
/// mushaf faces (`WBWVerseView.tsx`, `WordHeaderText.tsx`). The word-by-word text is encoded for the
/// Uthmanic Hafs face: a DigitalKhatt face draws a small meem under its open tanween.
enum MushafWordText {
    /// Hafs verses whose word-by-word data writes بَعْدَ مَا as one word over two mushaf slots, with that
    /// word's position (`wordReadingsFormat.ts`, `WBW_JOINED_WORDS`).
    private static let joinedWords: [VerseKey: UInt16] = [
        VerseKey(surah: 2, ayah: 181): 3,
        VerseKey(surah: 8, ayah: 6): 4,
        VerseKey(surah: 13, ayah: 37): 8,
    ]

    /// The mushaf slots of the word at word-by-word `position` (`dkPositionsForWbwWord`).
    static func slotPositions(of position: UInt16, in verse: VerseKey) -> [UInt16] {
        guard let joined = joinedWords[verse], position >= joined else { return [position] }
        return position == joined ? [joined, joined + 1] : [position + 1]
    }

    /// The word's text, its slots joined by a space; `nil` when a slot of it is missing.
    static func text(of position: UInt16, in verse: VerseKey, slots: [UInt16: String]) -> String? {
        let positions = slotPositions(of: position, in: verse)
        let texts = positions.compactMap { slots[$0] }.filter { !$0.isEmpty }
        return texts.count == positions.count ? texts.joined(separator: " ") : nil
    }
}
