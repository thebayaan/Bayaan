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
            jumpToPage(page)
            // A surah opened by name on a page it shares names the header (`initialSurahId`).
            if let surahId = target.surahId {
                askSurah(surahId, page: page)
            }
        }
        guard let verseKey = target.verseKey ?? anchor?.verseKey else { return }
        // A link of a rewayah or a stored anchor without a word means the verse's first one.
        let namesOneVerse = target.rewayahHint != nil || target.anchor != nil
        let word = target.focusWord ?? anchor?.wordPosition ?? target.flashWords.first ?? (namesOneVerse ? 1 : nil)
        flashLinkedVerse(verseKey, word: word, flashWords: target.flashWords)
    }

    /// The verse of the rewayah on screen that holds Hafs word `word` of `verseKey`; with no word named,
    /// the whole Hafs verse (`selectVerse`, `app/mushaf.tsx`).
    private func flashLinkedVerse(_ verseKey: VerseKey, word: UInt16?, flashWords: [UInt16]) {
        var units: [VerseUnitModel] = []
        if rewayah != .hafs, word != nil {
            units = (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: verseKey.surah)) ?? []
        }
        flashVerse(verseKey, word: word, flashWords: flashWords, units: units)
    }

    /// Opens and flashes the verse of the rewayah on screen that holds Hafs word `word` of `verseKey`,
    /// with the words `flashWords` of that Hafs verse. The whole Hafs verse flashes in its place when
    /// `units` has no such verse (Hafs, or not loaded), and when that verse starts in an earlier Hafs
    /// verse, whose words the positions would name.
    func flashVerse(_ verseKey: VerseKey, word: UInt16?, flashWords: [UInt16], units: [VerseUnitModel]) {
        guard rewayah != .hafs,
              let word,
              let target = MushafSearchVerses.hitTarget(
                  verseKey: verseKey,
                  position: UInt32(word),
                  rewayah: rewayah,
                  units: units
              ),
              flashWords.isEmpty || target.pageVerseKey == verseKey
        else {
            highlightSearchResult(verseKey: verseKey, flashWords: flashWords)
            return
        }
        openSearchTarget(target, flashWords: flashWords)
    }
}
