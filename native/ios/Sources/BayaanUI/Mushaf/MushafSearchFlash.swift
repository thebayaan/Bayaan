import BayaanCoreModels

/// What a search result or a link flashes on a page: the verse, and over it the words a search matched.
struct MushafSearchFlash {
    /// The flashed Hafs verse.
    let verse: VerseKey?
    /// The one word a link names.
    let wordPosition: UInt16?
    /// Hafs word positions of `verse`, which every rewayah's text keeps (`mushafWordFlashStore.ts`).
    let words: Set<UInt16>
    /// The words (`MushafWord.id`) of the flashed verse of a non-Hafs rewayah.
    let wordIds: ClosedRange<UInt32>?

    /// Whether the word is in the flashed verse, which a band marks.
    func holds(wordId: UInt32, verseKey: VerseKey) -> Bool {
        if let wordIds { return wordIds.contains(wordId) }
        return verseKey == verse
    }

    /// Whether the word is one of the matched ones, which are marked over the band.
    func matches(verseKey: VerseKey, position: UInt16, isAyahEnd: Bool) -> Bool {
        guard verseKey == verse, !isAyahEnd else { return false }
        return words.contains(position) || wordPosition == position
    }
}
