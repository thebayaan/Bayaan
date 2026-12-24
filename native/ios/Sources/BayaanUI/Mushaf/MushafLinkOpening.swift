import BayaanCoreModels

extension MushafReaderStore {
    /// Turns to the place a link names and flashes its verse. A link never opens a sheet: its word only
    /// says which part of a divided verse is meant (`anchorShareUrl`, `app/mushaf.tsx`).
    func openLink(_ target: MushafDeepLinkTarget) {
        if let hint = target.rewayahHint {
            restoreSavedRewayah(hint)
        }
        let anchor = target.anchor.flatMap(MushafReaderView.parseAnchor)
        if let page = target.page {
            onPageSettled(page)
        }
        guard let verseKey = target.verseKey ?? anchor?.verseKey else { return }
        // A link of a rewayah or a stored anchor without a word means the verse's first one.
        let namesOneVerse = target.rewayahHint != nil || target.anchor != nil
        let word = target.focusWord ?? anchor?.wordPosition ?? (namesOneVerse ? 1 : nil)
        flashLinkedVerse(verseKey, word: word)
    }

    /// The verse of the rewayah on screen that holds Hafs word `word` of `verseKey`; with no word named,
    /// the whole Hafs verse (`selectVerse`, `app/mushaf.tsx`).
    private func flashLinkedVerse(_ verseKey: VerseKey, word: UInt16?) {
        if rewayah != .hafs,
           let word,
           let units = try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: verseKey.surah),
           let target = MushafSearchVerses.hitTarget(
               verseKey: verseKey,
               position: UInt32(word),
               rewayah: rewayah,
               units: units
           ) {
            openSearchTarget(target)
        } else {
            highlightSearchResult(verseKey: verseKey)
        }
    }
}
