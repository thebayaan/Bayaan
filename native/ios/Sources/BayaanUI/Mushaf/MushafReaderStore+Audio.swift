import BayaanCoreModels
import Foundation
import Observation

extension MushafReaderStore {
    /// Populates `availableReciters` once on demand (e.g. when Playback Settings opens).
    public func ensureReciterCatalogLoaded() {
        guard !hasLoadedReciterCatalog else { return }
        let activeLang = engine.currentLanguage()
        let isArabicCatalog = activeLang == .ar || engine.isLanguageRTL(activeLang)
        applyReciterList(
            Self.reciterList(engine: engine, dataSource: dataSource, isArabicCatalog: isArabicCatalog)
        )
    }

    /// Lists the reciters again after the catalogue changed.
    public func reloadReciterCatalogIfLoaded() {
        guard hasLoadedReciterCatalog else { return }
        hasLoadedReciterCatalog = false
        ensureReciterCatalogLoaded()
    }

    func loadReciterCatalogInBackground() {
        guard !hasLoadedReciterCatalog else { return }
        let eng = self.engine
        let ds = self.dataSource
        let activeLang = eng.currentLanguage()
        let isArabicCatalog = activeLang == .ar || eng.isLanguageRTL(activeLang)
        Task.detached(priority: .utility) { [weak self] in
            let loaded = Self.reciterList(engine: eng, dataSource: ds, isArabicCatalog: isArabicCatalog)
            await MainActor.run { [weak self] in
                self?.applyReciterList(loaded)
            }
        }
    }

    private func applyReciterList(_ loaded: [ReciterOptionModel]) {
        guard !loaded.isEmpty else { return }
        hasLoadedReciterCatalog = true
        availableReciters = loaded
        syncPreferredReciter()
    }

    /// One row per recording with verse timings; every reciter once when none is known to have them
    /// (the offline fallback catalogue).
    private nonisolated static func reciterList(
        engine: any BayaanEngineProtocol,
        dataSource: (any MushafStudyDataSource)?,
        isArabicCatalog: Bool
    ) -> [ReciterOptionModel] {
        let catalog = (try? engine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        )) ?? []
        let timed = MushafReaderPlaybackRules.timedRows(catalog).map { row in
            makeReciterOption(
                from: row.reciter,
                stream: row.stream,
                id: row.id,
                engine: engine,
                isArabicCatalog: isArabicCatalog
            )
        }
        if !timed.isEmpty { return timed }
        let listed = dataSource?.getAvailableReciters() ?? []
        if !listed.isEmpty { return listed }
        return catalog.map { rec in
            makeReciterOption(
                from: rec,
                stream: MushafReaderPlaybackRules.stream(of: rec, chosen: nil, defaultId: nil, surah: nil),
                engine: engine,
                isArabicCatalog: isArabicCatalog
            )
        }
    }

    /// The row of `availableReciters` whose recording plays.
    public var selectedReciterOptionId: String {
        let recording = (try? engine.reciter(id: activeReciterId)).flatMap { rec in
            MushafReaderPlaybackRules.stream(of: rec, chosen: chosenRewayatId(), defaultId: defaultRewayatId(), surah: nil)
        }
        let rows = availableReciters.filter { $0.reciterId == activeReciterId }
        return (rows.first { $0.rewayahId == recording?.id } ?? rows.first)?.id ?? activeReciterId
    }

    /// The recording chosen in the reader, while its choice of reciter still stands.
    private func chosenRewayatId() -> String? {
        let reciter = (try? engine.getPreference(key: Self.reciterPrefKey)) ?? nil
        guard let reciter, !reciter.isEmpty else { return nil }
        return (try? engine.getPreference(key: Self.rewayatPrefKey)) ?? nil
    }

    private func defaultRewayatId() -> String? {
        (try? engine.getAppSettings())?.defaultRewayatId?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Audio Strip & WBW Pronunciation

    /// Plays from `startVerse` through `endVerse` once (also across surahs), or to the end of its surah
    /// when `endVerse` is `nil` (the verse actions; only the bar's Play button goes on to the next surah).
    ///
    /// The units name the verses of the shown rewayah behind the two Hafs keys, so that a verse that is only a
    /// part of a Hafs verse starts and ends where it does itself.
    public func playMushafSelection(
        startVerse: VerseKey,
        endVerse: VerseKey? = nil,
        startUnit: AudioUnitTargetModel? = nil,
        endUnit: AudioUnitTargetModel? = nil
    ) {
        // Without an end, the range of a verse of the rewayah ends with the last one of its surah.
        let endUnit = endUnit ?? (endVerse == nil && startUnit != nil ? lastUnit(ofSurah: startVerse.surah) : nil)
        let endVerse = endVerse ?? VerseKey(
            surah: startVerse.surah,
            ayah: QuranCatalog.verseCount(forSurah: startVerse.surah)
        )
        let startIsFirst = (startVerse.surah, startVerse.ayah) <= (endVerse.surah, endVerse.ayah)
        let start = startIsFirst ? startVerse : endVerse
        let end = startIsFirst ? endVerse : startVerse
        isAbRepeatActive = false
        repeatRangeStart = start
        repeatRangeEnd = end
        repeatRangeStartUnit = startIsFirst ? startUnit : endUnit
        repeatRangeEndUnit = startIsFirst ? endUnit : startUnit
        verseRepeatCount = 1
        rangeRepeatCount = 1
        startRustMushafPlayback(
            start: start,
            end: end,
            startUnit: repeatRangeStartUnit,
            endUnit: repeatRangeEndUnit,
            verseRepeat: 1,
            rangeRepeat: 1
        )
    }

    private nonisolated static func makeReciterOption(
        from rec: CatalogReciter,
        stream: CatalogRewayatStream?,
        id: String? = nil,
        engine: any BayaanEngineProtocol,
        isArabicCatalog: Bool
    ) -> ReciterOptionModel {
        let displayName: String = {
            if let localized = try? engine.reciterDisplayName(reciterId: rec.id, arabic: isArabicCatalog) {
                let trimmed = localized.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
            if isArabicCatalog,
               let ar = rec.nameArabic?.trimmingCharacters(in: .whitespacesAndNewlines),
               !ar.isEmpty {
                return ar
            }
            return rec.name
        }()
        return ReciterOptionModel(
            id: id ?? rec.id,
            name: displayName,
            style: stream?.rawStyle ?? "Murattal",
            rewayahId: stream?.id ?? "hafs",
            audioServerUrl: stream?.serverUrl ?? "",
            hasTimestamps: stream?.hasTimestamps ?? false,
            reciterId: rec.id
        )
    }

    /// Shows the reciter's name before the whole list is loaded.
    private func listReciterUntilLoaded(_ reciterId: String) {
        guard !hasLoadedReciterCatalog,
              !availableReciters.contains(where: { $0.reciterId == reciterId }),
              let rec = try? engine.reciter(id: reciterId)
        else { return }
        let isArabicCatalog = language == .ar || engine.isLanguageRTL(language)
        let stream = MushafReaderPlaybackRules.stream(
            of: rec,
            chosen: chosenRewayatId(),
            defaultId: defaultRewayatId(),
            surah: nil
        )
        availableReciters.insert(
            Self.makeReciterOption(from: rec, stream: stream, engine: engine, isArabicCatalog: isArabicCatalog),
            at: 0
        )
    }

    /// Synchronizes `activeReciterId` with the user's configured Mushaf reciter preference
    /// (`ui.mushafPlayerReciterId`) or app Default Reciter (`app_settings.default_reciter_id`),
    /// hydrating the reciter into `availableReciters` when needed so Mushaf playback never falls
    /// back to hardcoded Mishary when the user has selected another reciter (e.g. Al-Hussary).
    public func syncPreferredReciter() {
        adoptUpgradedRecording()
        let savedMushafPref = (try? engine.getPreference(key: Self.reciterPrefKey))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let savedDefaultId = (try? engine.getAppSettings())?.defaultReciterId?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let preferredCandidate: String? = {
            if let pref = savedMushafPref, !pref.isEmpty {
                return pref
            }
            if let defId = savedDefaultId, !defId.isEmpty, canPickUnasked(defId) {
                return defId
            }
            // The reader's own player has no `currentTrack`.
            let session = player.mushafState
            let activeTrackReciter = session.active
                ? session.reciterId
                : player.playbackState.currentTrack?.reciterId
            if let activeTrackReciter, !activeTrackReciter.isEmpty, canPickUnasked(activeTrackReciter) {
                return activeTrackReciter
            }
            return nil
        }()

        if let candidateId = preferredCandidate {
            listReciterUntilLoaded(candidateId)
            activeReciterId = candidateId
            return
        }

        if let defaultMatch = availableReciters.first(where: { $0.reciterId == BayaanAudioPlayer.defaultReciterId }) {
            activeReciterId = defaultMatch.reciterId
        } else if let first = availableReciters.first {
            activeReciterId = first.reciterId
        } else {
            activeReciterId = BayaanAudioPlayer.defaultReciterId
        }
    }

    /// Whether the reader may take this reciter without being asked to: only one it can follow verse by
    /// verse (`rewayatWithSource`), unless no reciter is known to have verse timings.
    private func canPickUnasked(_ reciterId: String) -> Bool {
        guard let reciter = try? engine.reciter(id: reciterId),
              !reciter.rewayat.contains(where: \.hasTimestamps)
        else { return true }
        return !catalogReciters().contains { $0.rewayat.contains(where: \.hasTimestamps) }
    }

    private func catalogReciters() -> [CatalogReciter] {
        (try? engine.searchReciters(query: nil, rewayahFilter: nil, styleFilter: nil, favoritesOnly: false)) ?? []
    }

    /// Takes over, once, the recording the RN reader was set to (`mushaf-player-store`). The upgrade
    /// keeps the reciter (`project_migrated_player_choices`) but not which of his recordings.
    private func adoptUpgradedRecording() {
        let savedRecording = (try? engine.getPreference(key: Self.rewayatPrefKey)) ?? nil
        guard (savedRecording ?? "").isEmpty,
              let recording = MushafReaderPlaybackRules.upgradedRewayatId(
                  (try? engine.getPreference(key: SavedRepeatCounts.upgradedStoreKey)) ?? nil
              )
        else { return }
        func holdsIt(_ reciter: CatalogReciter) -> Bool {
            reciter.rewayat.contains { $0.id == recording }
        }
        let chosen = ((try? engine.getPreference(key: Self.reciterPrefKey)) ?? nil) ?? ""
        let owner: CatalogReciter? = chosen.isEmpty
            ? catalogReciters().first(where: holdsIt)
            : (try? engine.reciter(id: chosen))
        // A reciter chosen here since the upgrade stays.
        guard let owner, holdsIt(owner) else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if chosen.isEmpty {
            try? engine.setPreference(key: Self.reciterPrefKey, value: owner.id, updatedAtMs: nowMs)
        }
        try? engine.setPreference(key: Self.rewayatPrefKey, value: recording, updatedAtMs: nowMs)
    }

    private struct ResolvedMushafReciterStream {
        let reciterId: String
        let reciterName: String
        let rewayahId: String
        let rewayahName: String?
        let audioServer: String
    }

    private func resolveMushafReciterStream(forSurah surah: UInt16) -> ResolvedMushafReciterStream {
        syncPreferredReciter()
        let isRTL = engine.isLanguageRTL(language)

        // The catalogue's own name (`rewayat.name`): Rust knows every one of them, but not all of the short
        // display names ("Al-Duri (Abu Amr)"), and picks the timing numbering by it.
        var streamRewayahName: String?
        let selected: ReciterOptionModel? = {
            if let catalogRec = try? engine.reciter(id: activeReciterId) {
                let stream = MushafReaderPlaybackRules.stream(
                    of: catalogRec,
                    chosen: chosenRewayatId(),
                    defaultId: defaultRewayatId(),
                    surah: surah
                )
                if let stream, !stream.rawName.isEmpty {
                    streamRewayahName = stream.rawName
                }
                let option = Self.makeReciterOption(
                    from: catalogRec,
                    stream: stream,
                    engine: engine,
                    isArabicCatalog: isRTL
                )
                if !option.audioServerUrl.isEmpty {
                    return option
                }
            }
            if let listed = availableReciters.first(where: { $0.reciterId == activeReciterId }),
               !listed.audioServerUrl.isEmpty {
                return listed
            }
            return nil
        }()

        let fallbackResolved = player.resolvePreferredReciter(forSurah: surah, preferTimestamps: true)
        let reciterId = selected?.reciterId ?? fallbackResolved.reciterId
        let reciterName = reciterDisplayName(
            for: reciterId,
            fallbackName: selected?.name ?? fallbackResolved.reciterName,
            language: language
        )
        let reciterRewayahId = (selected?.rewayahId.isEmpty == false)
            ? selected!.rewayahId
            : fallbackResolved.rewayahId
        let audioServer = (selected?.audioServerUrl.isEmpty == false)
            ? selected!.audioServerUrl
            : fallbackResolved.audioBaseUrl

        return ResolvedMushafReciterStream(
            reciterId: reciterId,
            reciterName: reciterName,
            rewayahId: reciterRewayahId,
            rewayahName: streamRewayahName,
            audioServer: audioServer
        )
    }

    /// Starts every reader playback. The Rust player loads the audio only once the surah's verse timings
    /// (and their numbering) are known, repeats verses and ranges, and moves on to the next surah itself.
    private func startRustMushafPlayback(
        start: VerseKey,
        end: VerseKey?,
        startUnit: AudioUnitTargetModel?,
        endUnit: AudioUnitTargetModel? = nil,
        verseRepeat: Int,
        rangeRepeat: Int
    ) {
        let resolved = resolveMushafReciterStream(forSurah: start.surah)
        readerStart = nil
        // The verse heard now must not go on while the new start waits for its timings.
        if player.mushafState.active {
            _ = try? player.mushafStop()
        }
        player.stopVerseRepeatStudio()

        let request = MushafPlaybackRequestModel(
            rewayatId: resolved.rewayahId,
            reciterName: resolved.reciterName,
            serverUrl: resolved.audioServer,
            surah: start.surah,
            startAyah: start.ayah,
            rangeStartSurah: end != nil ? start.surah : nil,
            rangeStartAyah: end != nil ? start.ayah : nil,
            rangeEndSurah: end?.surah,
            rangeEndAyah: end?.ayah,
            verseRepeat: UInt32(max(0, verseRepeat)),
            rangeRepeat: UInt32(max(0, rangeRepeat)),
            rate: savedPlaybackRate,
            reciterRewayahName: resolved.rewayahName,
            mushafRewayah: rewayah,
            reciterId: resolved.reciterId,
            startUnit: startUnit,
            rangeStartUnit: end != nil ? startUnit : nil,
            rangeEndUnit: end != nil ? endUnit : nil
        )
        _ = try? player.startMushafPlayback(request)
        readerStart = ReaderStart(
            reciterId: resolved.reciterId,
            rewayatId: resolved.rewayahId,
            surah: start.surah
        )
        audioStartSerial &+= 1
        if player.mushafState.active {
            rememberSessionRange()
            forgetRangeWhenSessionEnds()
        } else {
            forgetRange()
        }
    }

    /// The range and the counts belong to the playback that was started: when it ends by itself they go
    /// with it (`finishPlayback`, `store/mushafPlayerStore.ts`).
    func forgetRangeWhenSessionEnds() {
        guard !isWatchingSession else { return }
        isWatchingSession = true
        withObservationTracking {
            _ = player.mushafState
        } onChange: { [weak self] in
            // Called before the change is made.
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isWatchingSession = false
                if self.player.mushafState.active {
                    self.forgetRangeWhenSessionEnds()
                } else {
                    self.forgetRange()
                }
            }
        }
    }

    private func forgetRange() {
        isAbRepeatActive = false
        repeatRangeStart = nil
        repeatRangeEnd = nil
        repeatRangeStartUnit = nil
        repeatRangeEndUnit = nil
        verseRepeatCount = 1
        rangeRepeatCount = 1
        forgetSessionRange()
    }

    /// Plays from `verseKey` on, through the following surahs. A range or repeat chosen before ends here.
    public func playMushafFromVerse(_ verseKey: VerseKey, unit: AudioUnitTargetModel? = nil) {
        forgetRange()
        startRustMushafPlayback(start: verseKey, end: nil, startUnit: unit, verseRepeat: 1, rangeRepeat: 1)
    }

    // MARK: - Verses of the shown rewayah

    /// Play from Here and Play Selection of the verse actions, which hand over Hafs verses only.
    public func playSheetSelection(from start: VerseKey) {
        playMushafSelection(startVerse: start, startUnit: sheetUnits(from: start)?.first)
    }

    /// Repeat of the verse actions: one verse repeats as a verse, several loop as a range.
    public func repeatSheetSelection(from start: VerseKey, to end: VerseKey) {
        let units = sheetUnits(from: start, to: end)
        configureAbRepeat(startVerse: start, endVerse: end, startUnit: units?.first, endUnit: units?.last)
    }

    /// Before the verse actions play or repeat with no reciter chosen for the reader: keeps the first selected
    /// verse for the playback options, which ask for one (`startPlaybackForSelection`, `VerseActionsSheet.tsx`).
    /// False when there is a reciter to play with.
    func keepsSheetSelectionForReciterChoice(from start: VerseKey, to end: VerseKey? = nil) -> Bool {
        guard !MushafReaderPlaybackRules.hasChosenReciter(in: engine) else { return false }
        pendingPlaybackStart = PendingPlaybackStart(verseKey: start, unit: sheetUnits(from: start, to: end)?.first)
        return true
    }

    /// First and last verse of the shown rewayah that an action on `start`...`end` is about: those selected in
    /// the open sheet when its Hafs verses are these, else those holding words of them. `nil` for Hafs and
    /// while the verses cannot be read.
    private func sheetUnits(
        from start: VerseKey,
        to end: VerseKey? = nil
    ) -> (first: AudioUnitTargetModel, last: AudioUnitTargetModel)? {
        guard rewayah != .hafs else { return nil }
        let selection = activeSelectionPayload.flatMap { payload -> VerseSelectionPayload? in
            payload.rewayah == rewayah && payload.hafsKeys.first == start && (end == nil || payload.hafsKeys.last == end)
                ? payload : nil
        }
        let hafsKeys = selection?.hafsKeys ?? [start, end ?? start]
        let names = Set(hafsKeys.map(\.keyString))
        let holding = Set(hafsKeys.map(\.surah)).sorted()
            .flatMap { verseUnits(ofSurah: $0) }
            .filter { !names.isDisjoint(with: $0.hafsKeys) }
        let selected = Set(selection?.unitKeys ?? [])
        // Only a three-part anchor cannot be mistaken for the number of another verse.
        let named = holding.filter { unit in
            selected.contains(unit.key)
                || (VerseAnnotationAnchors.isSplitAnchor(unit.anchorKey) && selected.contains(unit.anchorKey))
        }
        let units = named.isEmpty ? holding : named
        guard let first = units.first.flatMap(AudioUnitTargetModel.init(unit:)),
              let last = units.last.flatMap(AudioUnitTargetModel.init(unit:))
        else { return nil }
        return (first, last)
    }

    private func verseUnits(ofSurah surah: UInt16) -> [VerseUnitModel] {
        (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
    }

    private func lastUnit(ofSurah surah: UInt16) -> AudioUnitTargetModel? {
        verseUnits(ofSurah: surah).last.flatMap(AudioUnitTargetModel.init(unit:))
    }

    /// Auto-turns the Mushaf page when `autoPageTurnEnabled && isAudioPlaying` and the active playing
    /// verse moves onto a page that is not currently visible (honoring facing dual-spread pages).
    @discardableResult
    public func followActivePlayingVersePageIfNeeded(_ playingVerse: VerseKey?) -> Bool {
        guard autoPageTurnEnabled, isAudioPlaying, let verse = playingVerse, verse.ayah > 0 else {
            return false
        }
        let visiblePages: [UInt16]
        if isEffectiveDualSpread || readingMode == .dualSpread {
            let pair = MushafMetadata.spreadForPage(currentPage, totalPages: totalPages)
            visiblePages = [pair.rightPage, pair.leftPage].compactMap { $0 }
        } else {
            visiblePages = [currentPage]
        }
        for pageNum in visiblePages {
            if let layout = loadedPages[pageNum],
               layout.lines.contains(where: { line in
                   line.words.contains { $0.verseKey == verse }
               }) {
                return false
            }
        }
        guard let targetPage = try? engine.pageForVerse(script: script, verseKey: verse),
              targetPage >= 1,
              targetPage <= totalPages,
              !visiblePages.contains(targetPage)
        else {
            return false
        }
        turnToPage(targetPage)
        return true
    }

    public func playCurrentPage() {
        let firstWord = loadedPages[currentPage]?.lines.first { !$0.words.isEmpty }?.words.first
        // In another rewayah the page starts with its own verse holding that word.
        if rewayah != .hafs, let word = firstWord,
           let unit = verseUnits(ofSurah: word.verseKey.surah)
               .first(where: { $0.firstWordId <= word.id && word.id <= $0.lastWordId })
               .flatMap(AudioUnitTargetModel.init(unit:)) {
            playMushafFromVerse(VerseKey(surah: unit.surah, ayah: unit.hafsFirstAyah), unit: unit)
            return
        }
        let vk = firstWord?.verseKey ?? VerseKey(surah: 1, ayah: 1)
        playMushafFromVerse(vk)
    }

    public func togglePlayPause() {
        if isAudioActive {
            if player.mushafState.active {
                if player.mushafState.paused {
                    _ = try? player.mushafResume()
                    // The verse may have been changed with Next or Previous while paused.
                    followActivePlayingVersePageIfNeeded(activePlayingVerse)
                } else {
                    _ = try? player.mushafPause()
                }
            } else if player.playbackState.activeSource == .mushaf {
                player.dispatch(.togglePlayPause)
            } else {
                playCurrentPage()
            }
        } else {
            playCurrentPage()
        }
    }

    public func stopPlayback() {
        forgetRange()
        player.stopVerseRepeatStudio()
        readerStart = nil
        if player.mushafState.active {
            _ = try? player.mushafStop()
        }
        player.dispatch(.releaseSource(source: .mushaf))
        if player.playbackState.activeSource == .mushaf && player.playbackState.status != .idle {
            player.dispatch(.stop)
        }
    }

    /// Steps by the reciter's own verses, keeping the range, the repeat counts and a pause.
    public func skipNextAyah() {
        guard audioNumberingMode != .disabled, player.mushafState.active else { return }
        _ = try? player.mushafNextVerse()
        followActivePlayingVersePageIfNeeded(activePlayingVerse)
    }

    public func skipPreviousAyah() {
        guard audioNumberingMode != .disabled, player.mushafState.active else { return }
        _ = try? player.mushafPreviousVerse()
        followActivePlayingVersePageIfNeeded(activePlayingVerse)
    }

    /// Saves the reader's speed and applies it to what the reader plays. The main player keeps its own.
    public func setPlaybackRate(_ rate: Float) {
        let clamped = MushafReaderPlaybackRules.clampedRate(rate)
        savedPlaybackRate = clamped
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: Self.playbackRatePrefKey, value: String(clamped), updatedAtMs: nowMs)
        if player.mushafState.active {
            _ = try? player.mushafSetRate(clamped)
        }
    }

    /// Chooses the reciter, and the recording: `rewayatId`, else the one of the row of `availableReciters`
    /// that `optionId` names.
    public func selectReciter(_ optionId: String, rewayatId: String? = nil) {
        let trimmed = optionId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let row = availableReciters.first { $0.id == trimmed }
        let reciterId = row?.reciterId ?? trimmed
        activeReciterId = reciterId
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: Self.reciterPrefKey, value: reciterId, updatedAtMs: nowMs)
        if let recording = rewayatId ?? row?.rewayahId {
            try? engine.setPreference(key: Self.rewayatPrefKey, value: recording, updatedAtMs: nowMs)
        }
        listReciterUntilLoaded(reciterId)
    }

    /// Configures A-B verse range repeat on the Mushaf audio player.
    /// - Parameters:
    ///   - startVerse: First verse of the loop range.
    ///   - endVerse: Last verse of the loop range (defaults to `startVerse`).
    ///   - verseRepeatCount: Repetitions per individual verse (`0` = infinite per-verse loop; `1, 2, 3...` = finite per-verse repetitions).
    ///     When `nil`, defaults to `0` for single-verse repeat (`start == end`, or one unit at both ends) and `1` for
    ///     multi-verse A-B ranges so playback advances cleanly from `start` through `end` and loops the full range.
    ///   - rangeRepeatCount: Repetitions of the entire A-B range (`0` = infinite range loop).
    ///   - startPlaybackNow: Starts playback immediately from `start`.
    ///   - startUnit: The verse of the shown rewayah to start the range at; `endUnit` the one to end it at.
    public func configureAbRepeat(
        startVerse: VerseKey,
        endVerse: VerseKey? = nil,
        verseRepeatCount: Int? = nil,
        rangeRepeatCount: Int = 0,
        startPlaybackNow: Bool = true,
        startUnit: AudioUnitTargetModel? = nil,
        endUnit: AudioUnitTargetModel? = nil
    ) {
        let resolvedEnd = endVerse ?? startVerse
        let startIsFirst = (startVerse.surah, startVerse.ayah) <= (resolvedEnd.surah, resolvedEnd.ayah)
        let start = startIsFirst ? startVerse : resolvedEnd
        let end = startIsFirst ? resolvedEnd : startVerse
        let rangeFirst = startIsFirst ? startUnit : endUnit
        let rangeLast = startIsFirst ? endUnit : startUnit
        // A Hafs verse the rewayah divides holds two verses, so the units decide where they are known.
        let isOneVerse = rangeFirst != nil && rangeLast != nil ? rangeFirst == rangeLast : start == end
        let effectiveVerseRepeat = max(0, verseRepeatCount ?? (isOneVerse ? 0 : 1))
        let effectiveRangeRepeat = max(0, rangeRepeatCount)

        repeatRangeStart = start
        repeatRangeEnd = end
        repeatRangeStartUnit = rangeFirst
        repeatRangeEndUnit = rangeLast
        self.verseRepeatCount = effectiveVerseRepeat
        self.rangeRepeatCount = effectiveRangeRepeat
        isAbRepeatActive = true
        if startPlaybackNow {
            startRustMushafPlayback(
                start: start,
                end: end,
                startUnit: rangeFirst,
                endUnit: rangeLast,
                verseRepeat: effectiveVerseRepeat,
                rangeRepeat: effectiveRangeRepeat
            )
        } else {
            if !setRunningUnitRange(first: rangeFirst, last: rangeLast) {
                repeatRangeStartUnit = nil
                repeatRangeEndUnit = nil
                _ = try? player.mushafSetRange(start: start, end: end)
            }
            _ = try? player.mushafSetRepeatCounts(
                verseRepeat: UInt32(effectiveVerseRepeat),
                rangeRepeat: UInt32(effectiveRangeRepeat)
            )
            rememberSessionRange()
        }
    }

    /// Gives a running session the range as verses of the shown rewayah, which can be parts of a Hafs verse.
    /// False without both units, or when Rust refuses them: the range is then one of whole Hafs verses.
    private func setRunningUnitRange(first: AudioUnitTargetModel?, last: AudioUnitTargetModel?) -> Bool {
        guard let first, let last else { return false }
        return (try? player.mushafSetRange(first: first, last: last)) != nil
    }

    public func clearAbRepeat() {
        forgetRange()
        player.stopVerseRepeatStudio()
        if player.mushafState.active {
            _ = try? player.mushafSetRange(start: nil, end: nil)
            _ = try? player.mushafSetRepeatCounts(verseRepeat: 1, rangeRepeat: 1)
        }
    }

    public func toggleBookmark(_ verseKey: VerseKey) {
        if bookmarks.contains(where: { $0.anchor == verseKey.keyString }) {
            _ = engine.removeBookmark(verseKey: verseKey)
        } else {
            let isRTL = engine.isLanguageRTL(language)
            let surahMeta = surahs.first { $0.id == verseKey.surah }
            let surahName: String = {
                if let meta = surahMeta {
                    let candidate = isRTL ? meta.nameArabic : meta.name
                    if !candidate.isEmpty { return candidate }
                }
                return translatedOrFallback(
                    "common:labels.surahNumber",
                    params: [TranslationParam(key: "number", value: "\(verseKey.surah)")],
                    fallback: isRTL ? "سورة \(MushafMetadata.localizedDigits(Int(verseKey.surah), language: language))" : "Surah \(verseKey.surah)"
                )
            }()
            let page = try? engine.pageForVerse(script: script, verseKey: verseKey)
            engine.addBookmark(
                Bookmark(
                    id: "bm-\(verseKey.keyString)",
                    verseKey: verseKey,
                    pageNumber: page ?? currentPage,
                    label: surahName,
                    createdAtMs: Int64(Date().timeIntervalSince1970 * 1000)
                )
            )
        }
        refreshAnnotations()
    }

    /// Plays 1-based word-only Hafs WBW audio (`https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3`)
    /// on the isolated `.word` channel so active `.mushaf` playback is never clobbered.
    public func playWordAudio(verseKey: VerseKey, wordPosition: UInt16, audioUrl: String? = nil) {
        let resolvedUrl = dataSource?.buildWbwAudioUrl(
            verseKey: verseKey,
            wordPosition: wordPosition,
            explicitUrl: audioUrl
        ) ?? ((try? engine.buildWbwWordAudioUrl(surah: verseKey.surah, ayah: verseKey.ayah, position: wordPosition)) ?? "")
        guard !resolvedUrl.isEmpty else { return }
        _ = WordPronunciationPlayer.shared.playWord(
            verseKey: verseKey,
            position: wordPosition,
            url: resolvedUrl,
            engine: engine
        )
    }
}
