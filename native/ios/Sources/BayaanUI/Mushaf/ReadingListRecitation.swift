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
            ? MushafShownVerses.recitedEntry(in: session, mapping: store.player.currentSurahMapping)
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
            mapping: isReader ? nil : store.player.currentSurahMapping,
            sessionVerseKeys: !isReader && session.active ? session.currentVerseKeys : []
        )
    }
}

/// Which rows of the list are lit.
struct ReadingListBands {
    let recited: MushafVerseBand
    let selected: MushafVerseBand
    /// Verse whose words the player times; `nil` while the reader recites instead.
    let timedVerse: VerseKey?

    /// - Parameter rows: every loaded row, so that a verse is matched among its neighbours.
    @MainActor
    init(store: MushafReaderStore, recitedVerse: VerseKey?, rows: [VerseByVerseRowItem]) {
        recited = ReadingListRecitation(store: store, recitedVerse: recitedVerse).band(rows: rows, store: store)
        selected = Self.selected(store: store, rows: rows)
        timedVerse = recitedVerse == nil ? store.activePlayingVerse : nil
    }

    @MainActor
    private static func selected(store: MushafReaderStore, rows: [VerseByVerseRowItem]) -> MushafVerseBand {
        let shown = ReadingListTargets.shownVerses(rows, rewayah: store.rewayah)
        if let drag = store.activeDragSelection, !drag.isEmpty { return shown.selected(drag) }
        guard let payload = store.activeSelectionPayload ?? store.selectedHit?.payload, !payload.wordStudyOnly
        else { return .empty }
        return shown.selected(unitKeys: payload.unitKeys, hafsKeys: payload.hafsKeys)
    }
}
