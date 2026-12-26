import BayaanCoreModels

/// The recitation and the marked rows as the reader store and its player have them now.
@MainActor
extension ReadingListRecitation {
    init(store: MushafReaderStore, recitedVerse: VerseKey?) {
        if let recitedVerse {
            self.init(verse: recitedVerse, isReader: true)
            return
        }
        guard let verse = store.activePlayingVerse else {
            self.init(verse: nil)
            return
        }
        let session = store.player.mushafState
        let entry = session.active
            ? MushafShownVerses.recitedEntry(in: session, mapping: store.readerTimingMapping)
            : store.player.currentMappedAyah
        // As on the mushaf pages: the entry is ahead of `activePlayingVerse` when the reader skips a
        // verse while paused.
        let recited = entry.flatMap {
            $0.primaryHafsAyah > 0 ? VerseKey(surah: $0.surah, ayah: $0.primaryHafsAyah) : nil
        }
        self.init(verse: recited ?? verse, entry: entry)
    }

    func band(rows: [VerseByVerseRowItem], store: MushafReaderStore) -> MushafVerseBand {
        let session = store.player.mushafState
        return band(
            rows: rows,
            rewayah: store.rewayah,
            mapping: isReader ? nil : store.readerTimingMapping,
            sessionVerseKeys: !isReader && session.active ? session.currentVerseKeys : []
        )
    }
}

/// Which rows of the list are lit, and which carry a saved mark.
struct ReadingListBands {
    let recited: MushafVerseBand
    let selected: MushafVerseBand
    let bookmarked: MushafVerseBand
    private let saved: MushafVerseBands
    private let notes: ReadingListNotes
    /// Verse whose words the player times; `nil` while the reader recites instead.
    let timedVerse: VerseKey?

    /// - Parameter rows: every loaded row, so that a verse is matched among its neighbours.
    @MainActor
    init(store: MushafReaderStore, recitedVerse: VerseKey?, rows: [VerseByVerseRowItem]) {
        // Paused playback lights no row (RN `ReadingPageView.tsx` `isPlaying`); the list still follows it.
        let isLighting = recitedVerse != nil || store.isAudioPlaying
        recited = isLighting
            ? ReadingListRecitation(store: store, recitedVerse: recitedVerse).band(rows: rows, store: store)
            : .empty
        // Selection and saved marks are those of the mushaf pages, which can cover a part of a Hafs verse.
        let shown = store.verseBands
        selected = shown.selected
        bookmarked = shown.bookmarked
        saved = shown
        notes = ReadingListNotes(rows: rows, notedVerses: store.notedVerses) {
            try store.engine.unitAnnotationsForSurah(rewayah: store.rewayah, surah: $0)
        }
        timedVerse = recitedVerse == nil ? store.activePlayingVerse : nil
    }

    func highlightColor(of row: VerseByVerseRowItem) -> String? {
        row.isUnnumberedBasmala ? nil : saved.highlightColor(unitKey: row.unitKey, verseKey: row.verseKey)
    }

    func hasNote(_ row: VerseByVerseRowItem) -> Bool {
        !row.isUnnumberedBasmala && notes.isNoted(row)
    }
}
