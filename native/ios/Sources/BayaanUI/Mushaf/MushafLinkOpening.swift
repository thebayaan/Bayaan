import BayaanCoreModels

/// The verse the playback options are to start at.
struct PendingPlaybackStart: Equatable {
    let verseKey: VerseKey
    /// The verse of the shown rewayah; `nil` for Hafs.
    let unit: AudioUnitTargetModel?
}

extension MushafReaderStore {
    /// For a link that asks for the playback options: takes over the track's reciter and keeps the verse for
    /// them to start at. True when the reader is to open them, once per link.
    func preparePlayerOptions(_ target: MushafDeepLinkTarget) -> Bool {
        guard let request = target.playerOptions, playerOptionsTargetId != target.id else { return false }
        playerOptionsTargetId = target.id
        if let reciterId = request.reciterId, !reciterId.isEmpty,
           let recording = request.rewayahId, !recording.isEmpty {
            selectReciter(reciterId, rewayatId: recording)
        }
        let anchor = target.anchor.flatMap(MushafReaderView.parseAnchor)
        guard let verseKey = target.verseKey ?? anchor?.verseKey else {
            pendingPlaybackStart = nil
            return true
        }
        func units(of numbering: RewayahId) -> [VerseUnitModel] {
            guard numbering != .hafs else { return [] }
            return (try? engine.rewayahVerseUnitsForSurah(rewayah: numbering, surah: verseKey.surah)) ?? []
        }
        let shown = units(of: rewayah)
        // `unitKey` is numbered by the track's rewayah, which need not be the one on screen.
        let track = request.reciterId.flatMap { try? engine.reciter(id: $0) }?
            .rewayat.first { $0.id == request.rewayahId }?.mushafRewayah
        let picked = rewayah == .hafs
            ? nil
            : Self.firstWord(ofUnit: request.unitKey, in: units(of: track ?? rewayah), of: verseKey)
        let unit = Self.startUnit(
            of: verseKey,
            word: picked ?? target.focusWord ?? anchor?.wordPosition,
            rewayah: rewayah,
            units: shown
        )
        pendingPlaybackStart = PendingPlaybackStart(verseKey: verseKey, unit: unit)
        // Only the picked verse flashes, not both parts of a divided Hafs verse.
        if let picked {
            flashVerse(verseKey, word: picked, flashWords: [], units: shown)
        }
        return true
    }

    /// The word of Hafs `verseKey` at which verse `unitKey` of `units` begins; `nil` when there is no such
    /// verse beginning in it.
    nonisolated static func firstWord(
        ofUnit unitKey: String?,
        in units: [VerseUnitModel],
        of verseKey: VerseKey
    ) -> UInt16? {
        guard let unit = units.first(where: { $0.key == unitKey }),
              let start = VerseAnnotationAnchors.Position(unit.anchorKey),
              start.verseKey == verseKey
        else { return nil }
        return start.word ?? 1
    }

    /// The verse of `rewayah` holding word `word` of Hafs `verseKey`, or its first word. `nil` for Hafs and
    /// while `units` are not loaded.
    nonisolated static func startUnit(
        of verseKey: VerseKey,
        word: UInt16?,
        rewayah: RewayahId,
        units: [VerseUnitModel]
    ) -> AudioUnitTargetModel? {
        guard rewayah != .hafs,
              let target = MushafSearchVerses.hitTarget(
                  verseKey: verseKey,
                  position: UInt32(word ?? 1),
                  rewayah: rewayah,
                  units: units
              )
        else { return nil }
        return units.first { $0.surah == verseKey.surah && $0.ayah == target.ayah }
            .flatMap(AudioUnitTargetModel.init(unit:))
    }

    /// Turns to the place a link names and flashes its verse. It never opens a sheet: a link's word only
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
