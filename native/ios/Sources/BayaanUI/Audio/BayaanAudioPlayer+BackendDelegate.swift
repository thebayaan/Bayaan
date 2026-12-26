import BayaanCoreModels
import Foundation

extension BayaanAudioPlayer {
    // MARK: - AudioPlaybackDelegate

    public func audioBackendDidUpdatePosition(ms: UInt64, durationMs: UInt64?) {
        // Emptying the player ticks once at 0:00, which is not the position of the source restored after a stop.
        guard loadedPrimary?.source == playbackState.activeSource else { return }
        if let durationMs, durationMs > 0 {
            let diff = durationMs >= activeTrackDurationMs
                ? (durationMs - activeTrackDurationMs)
                : (activeTrackDurationMs - durationMs)
            if activeTrackDurationMs == 0 || diff >= 500 {
                activeTrackDurationMs = durationMs
                timeClock.update(
                    positionMs: livePositionMs,
                    durationMs: max(activeTrackDurationMs, discretePlaybackState.durationMs),
                    immediate: false
                )
            }
        }

        settlePendingSeek(atMs: ms)

        // High-precision 50 ms word & verse sync on every periodic tick (minimal latency/jitter).
        let previousAyah = currentAyahTimestamp?.ayahNumber
        let previousWord = currentWordSegment?.wordPosition
        updateActiveTimestamp(atMs: ms)
        updateActiveWordSegment(atMs: ms)

        let ayahChanged = currentAyahTimestamp?.ayahNumber != previousAyah
        let wordChanged = currentWordSegment?.wordPosition != previousWord
        let delta = ms >= lastCoordinatorPositionSyncMs
            ? (ms - lastCoordinatorPositionSyncMs)
            : (lastCoordinatorPositionSyncMs - ms)

        if ayahChanged || wordChanged || delta >= 180 || repeatStudio.isActive || mushafState.active {
            lastCoordinatorPositionSyncMs = ms
            syncPositionMsInternal(ms, enforceRepeatSeekSettle: true, timestampsAlreadyUpdatedAtMs: ms)
        }
        persistCurrentTrackProgress(force: false, overridePositionMs: ms)
        listeningAnalytics.playerChanged(self, loadedDurationMs: durationMs)
    }

    public func audioBackendDidBecomeReady(durationMs: UInt64?) {
        if isBuffering {
            isBuffering = false
            updateBufferingSpinnerDebounce()
        }
        guard loadedPrimary == nil || loadedPrimary?.source == playbackState.activeSource else { return }
        listeningAnalytics.playerChanged(self, loadedDurationMs: durationMs)
        if let durationMs, durationMs > 0 {
            if activeTrackDurationMs != durationMs {
                activeTrackDurationMs = durationMs
                timeClock.update(
                    positionMs: livePositionMs,
                    durationMs: max(activeTrackDurationMs, discretePlaybackState.durationMs),
                    immediate: true
                )
            }
            if activeChannel == .mushaf && mushafState.active {
                if let transition = try? engine.audioUnifiedOnTrackReady(source: .mushaf, durationMs: durationMs) {
                    applyOwnedUnifiedTransition(transition)
                }
                // If Rust's Mushaf lock-screen metadata still reports durationMs == 0, push the
                // observed AVPlayerItem duration so iOS Lock Screen progress bar renders accurately.
                if let meta = lockScreen, meta.source == .mushaf, meta.durationMs == 0 {
                    let enriched = LockScreenMetadata(
                        source: meta.source,
                        title: meta.title,
                        artist: meta.artist,
                        album: meta.album,
                        artworkUrl: meta.artworkUrl,
                        durationMs: durationMs,
                        positionMs: backend.currentPositionMs(),
                        isPlaying: meta.isPlaying,
                        playbackRate: meta.playbackRate
                    )
                    lockScreen = enriched
                    _ = executeOnBackend(
                        .updateLockScreen(metadata: enriched, capabilities: capabilities),
                        playback: playbackState
                    )
                }
            } else if let source = playbackState.activeSource,
                      let transition = try? engine.audioUnifiedOnTrackReady(source: source, durationMs: durationMs) {
                let wasSuppressed = suppressLockScreenForSilentRestore
                if silentRestoreAwaitingPlay, source == .main {
                    // A queue jump also starts playback, without a `.play` command.
                    if transition.playbackState.status == .paused {
                        suppressLockScreenForSilentRestore = true
                    } else {
                        silentRestoreAwaitingPlay = false
                    }
                }
                applyOwnedUnifiedTransition(transition)
                suppressLockScreenForSilentRestore = wasSuppressed
            }
        }
    }

    public func audioBackendDidChangeBuffering(_ buffering: Bool) {
        if isBuffering != buffering {
            isBuffering = buffering
            updateBufferingSpinnerDebounce()
        }
        guard activeChannel != .idle, activeChannel != .micActive else { return }
        // Skip redundant Rust FFI when clearing buffering while already paused/idle/ended.
        if !buffering && currentPlaybackStatus != .buffering {
            return
        }
        let source: AudioSourceKind = (activeChannel == .mushaf && mushafState.active)
            ? .mushaf
            : (playbackState.activeSource ?? .main)
        if let transition = try? engine.audioUnifiedOnBuffering(source: source, buffering: buffering) {
            applyOwnedUnifiedTransition(transition)
        }
    }

    func updateBufferingSpinnerDebounce() {
        let status = currentPlaybackStatus
        let needsSpinner = status == .loading
            || status == .buffering
            || (isBuffering && status != .paused && status != .idle && status != .ended)

        if !needsSpinner {
            bufferingSpinnerTask?.cancel()
            bufferingSpinnerTask = nil
            if showBufferingSpinner {
                showBufferingSpinner = false
            }
            return
        }

        if showBufferingSpinner || bufferingSpinnerTask != nil {
            return
        }

        let delayMs: UInt64 = (status == .loading) ? 200 : 350
        bufferingSpinnerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled, let self else { return }
            self.bufferingSpinnerTask = nil
            let liveStatus = self.currentPlaybackStatus
            let stillNeedsSpinner = liveStatus == .loading
                || liveStatus == .buffering
                || (self.isBuffering && liveStatus != .paused && liveStatus != .idle && liveStatus != .ended)
            if stillNeedsSpinner && !self.showBufferingSpinner {
                self.showBufferingSpinner = true
            }
        }
    }

    public func audioBackendDidPauseExternally() {
        guard activeChannel != .micActive, audioSessionCoordinator.currentMode != .micCapture else {
            return
        }
        persistCurrentTrackProgress(force: true)
        if activeChannel == .mushaf && mushafState.active && !mushafState.paused {
            if let transition = try? engine.audioUnifiedOnExternalPause(source: .mushaf) {
                applyOwnedUnifiedTransition(transition)
                return
            }
            _ = try? mushafPause()
        } else if playbackState.status == .playing || playbackState.status == .buffering,
                  let source = playbackState.activeSource {
            if let transition = try? engine.audioUnifiedOnExternalPause(source: source) {
                applyOwnedUnifiedTransition(transition)
                return
            }
            dispatch(.pause)
        }
    }

    public func audioBackendDidFinishCurrentItem() {
        listeningAnalytics.itemFinished(self)
        persistCurrentTrackProgress(force: true, finished: true)
        if activeChannel == .mushaf && mushafState.active {
            if let transition = try? engine.mushafPlayerOnSurahEnded() {
                applyOwnedUnifiedTransition(transition)
                return
            }
        }
        if let source = playbackState.activeSource,
           let transition = try? engine.audioUnifiedOnTrackEnded(source: source) {
            applyOwnedUnifiedTransition(transition)
            refreshQueueSnapshotIfNeeded(for: transition.activeChannel)
            return
        }
        dispatch(.pause)
    }

    public func audioBackendDidEncounterError(_ message: String) {
        isBuffering = false
        updateBufferingSpinnerDebounce()
        guard activeChannel != .micActive, audioSessionCoordinator.currentMode != .micCapture else {
            return
        }
        if activeChannel == .mushaf && mushafState.active {
            reportMushafFailure(.audioLoadFailed)
            if let transition = try? engine.mushafPlayerOnLoadFailed(errorMessage: message) {
                applyOwnedUnifiedTransition(transition)
                return
            }
        }
        if let source = playbackState.activeSource,
           let transition = try? engine.audioUnifiedOnLoadFailed(source: source, errorMessage: message) {
            applyOwnedUnifiedTransition(transition)
            return
        }
        let currentLang = engine.currentLanguage()
        handleRustNotices([
            AudioNoticeModel(
                kind: .playbackFailure,
                preset: .error,
                title: BayaanPlayerStudyL10n.t(
                    "player:playback.failedTitle",
                    engine: engine,
                    language: currentLang,
                    en: "Couldn't play this recitation",
                    ar: "تعذّر تشغيل هذه التلاوة"
                ),
                message: BayaanPlayerStudyL10n.t(
                    "player:playback.failedHint",
                    engine: engine,
                    language: currentLang,
                    en: "Check your internet connection and try again.",
                    ar: "يُرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى."
                ),
                dedupeKey: "playback-failure|\(message)"
            ),
        ])
    }

    // MARK: - Private Helpers

    func handleRustNotices(_ notices: [AudioNoticeModel]) {
        let nowMs = clockMsProvider()
        for notice in notices {
            switch notice.kind {
            case .playbackFailure:
                // Enforce exact 4000 ms debounce (`audio_contract_reference.json:720`)
                if lastPlaybackFailureToastMs > 0,
                   nowMs - lastPlaybackFailureToastMs < BayaanPlaybackConstants.playbackFailureDebounceMs {
                    continue
                }
                lastPlaybackFailureToastMs = nowMs
                playbackFailureMessage = notice.message ?? notice.title
                playbackFailureCounter &+= 1
                activeNotice = notice
                onNoticeEmitted?(notice)

            case .playingRewayahSwitch, .playingRewayahFallbackToHafs, .savedRewayahFallback:
                lastRewayahNotice = notice
                activeNotice = notice
                onNoticeEmitted?(notice)

            case .mushafUntrackedSurah:
                activeNotice = notice
                onNoticeEmitted?(notice)
            }
        }
    }

    func applyingPendingInitialStartPosition(to audioEffect: AudioEffect) -> AudioEffect {
        switch audioEffect {
        case let .loadAndPlay(source, track, startPos, rate):
            let targetPos: UInt64
            if pendingInitialStartPositionMs > 0 {
                targetPos = max(startPos, pendingInitialStartPositionMs)
                pendingInitialStartPositionMs = 0
            } else {
                targetPos = startPos
            }
            let effectiveRate = (source == .main && abs(rate - 1.0) < 0.001 && abs(persistedPlaybackRate - 1.0) > 0.001)
                ? persistedPlaybackRate
                : rate
            return .loadAndPlay(source: source, track: track, startPositionMs: targetPos, playbackRate: effectiveRate)
        case let .loadPaused(source, track, startPos, rate):
            let targetPos: UInt64
            if pendingInitialStartPositionMs > 0 {
                targetPos = max(startPos, pendingInitialStartPositionMs)
                pendingInitialStartPositionMs = 0
            } else {
                targetPos = startPos
            }
            let effectiveRate = (source == .main && abs(rate - 1.0) < 0.001 && abs(persistedPlaybackRate - 1.0) > 0.001)
                ? persistedPlaybackRate
                : rate
            return .loadPaused(source: source, track: track, startPositionMs: targetPos, playbackRate: effectiveRate)
        default:
            return audioEffect
        }
    }

    func apply(_ transition: AudioTransition) {
        setPlaybackState(transition.state, immediateClock: true)
        syncMiniPlayerMetadata(from: transition.state)
        syncMainPlayerTrack(from: transition.state, effects: transition.effects)
        capabilities = transition.capabilities
        lockScreen = transition.lockScreen
        var executed: [AudioEffect] = []
        executed.reserveCapacity(transition.effects.count)
        for effect in transition.effects {
            if suppressLockScreenForSilentRestore, case .updateLockScreen = effect {
                continue
            }
            let effectiveEffect = applyingPendingInitialStartPosition(to: effect)
            if let done = executeOnBackend(effectiveEffect, playback: transition.state) {
                executed.append(done)
            }
        }
        lastEffects = executed
    }

    func updateActiveTimestamp(atMs ms: UInt64) {
        defer { syncCarAyahLabel() }
        let activeSurah = readerOwnsPlayback ? mushafState.currentSurah : playbackState.currentTrack?.surah

        // 1. Disabled / corrupt timing numbering (`TimingNumberingMode::Disabled`, e.g. doori-269/067):
        //    strictly suppress verse tracking ("no highlight is better than a wrong one").
        if currentSurahMapping?.mode == .disabled
            || (readerOwnsPlayback && mushafState.numberingMode == .disabled) {
            if isInBasmalaIntro { isInBasmalaIntro = false }
            if currentAyahTimestamp != nil { currentAyahTimestamp = nil }
            if currentMappedAyah != nil { currentMappedAyah = nil }
            if currentWordSegment != nil { currentWordSegment = nil }
            return
        }

        // 2. Single-call O(log n) Rust `timingTrackPositionCached` when timings are cached in Rust:
        //    ZERO SQLite reads, ZERO `TimingNumbering` rebuilds, authoritative `mode`,
        //    `inBasmalaIntro`, and `activeAyah` — NEVER falling through on `nil`/Basmala/Disabled.
        if let surah = activeSurah,
           let rewayatId = activeRewayatIdForTimings,
           activeSurahCachedInRust,
           let tracked = try? engine.timingTrackPositionCached(
               rewayatId: rewayatId,
               surah: surah,
               positionMs: ms,
               reciterRewayahName: activeReciterRewayahNameForTimings,
               mushafRewayah: timingDisplayRewayah
           ) {
            if tracked.mode == .disabled {
                if isInBasmalaIntro { isInBasmalaIntro = false }
                if currentAyahTimestamp != nil { currentAyahTimestamp = nil }
                if currentMappedAyah != nil { currentMappedAyah = nil }
                if currentWordSegment != nil { currentWordSegment = nil }
                return
            }
            if isInBasmalaIntro != tracked.inBasmalaIntro {
                isInBasmalaIntro = tracked.inBasmalaIntro
            }
            if tracked.inBasmalaIntro {
                if currentAyahTimestamp != nil { currentAyahTimestamp = nil }
                if currentMappedAyah != nil { currentMappedAyah = nil }
                if currentWordSegment != nil { currentWordSegment = nil }
                return
            }
            if let mapped = tracked.activeAyah {
                if currentMappedAyah != mapped {
                    currentMappedAyah = mapped
                }
                let ts = AyahTimestamp(
                    surahNumber: mapped.surah,
                    ayahNumber: mapped.primaryHafsAyah,
                    timestampFromMs: mapped.timestampFromMs,
                    timestampToMs: mapped.timestampToMs
                )
                if currentAyahTimestamp != ts {
                    currentAyahTimestamp = ts
                }
            } else {
                if currentMappedAyah != nil { currentMappedAyah = nil }
                if currentAyahTimestamp != nil { currentAyahTimestamp = nil }
            }
            return
        }

        // 3. Fallback Basmala check for non-cached raw timings.
        let nextBasmalaIntro: Bool
        if let surah = activeSurah, !currentRawTimings.isEmpty {
            nextBasmalaIntro = engine.timingIsInBasmalaIntro(
                surah: surah,
                timings: currentRawTimings,
                positionMs: ms
            )
        } else {
            nextBasmalaIntro = false
        }
        if isInBasmalaIntro != nextBasmalaIntro {
            isInBasmalaIntro = nextBasmalaIntro
        }
        if nextBasmalaIntro {
            if currentAyahTimestamp != nil { currentAyahTimestamp = nil }
            if currentMappedAyah != nil { currentMappedAyah = nil }
            if currentWordSegment != nil { currentWordSegment = nil }
            return
        }

        // 4. Direct `setTimestamps` callers (unit tests / caller-supplied `[AyahTimestamp]`):
        //    delegate O(log n) range lookup strictly to Rust `timingLookupWordAtPosition` (zero Swift binary search).
        guard !currentSurahTimestamps.isEmpty else {
            if currentAyahTimestamp != nil { currentAyahTimestamp = nil }
            if currentMappedAyah != nil { currentMappedAyah = nil }
            return
        }
        let segments = currentSurahTimestamps.map {
            WordTimingSegmentModel(
                wordPosition: $0.ayahNumber,
                timestampFromMs: $0.timestampFromMs,
                timestampToMs: $0.timestampToMs
            )
        }
        let nextAyah: AyahTimestamp? = engine.timingLookupWordAtPosition(segments: segments, positionMs: ms)
            .flatMap { seg in currentSurahTimestamps.first(where: { $0.ayahNumber == seg.wordPosition }) }
        if currentAyahTimestamp != nextAyah {
            currentAyahTimestamp = nextAyah
        }
        if currentMappedAyah != nil {
            currentMappedAyah = nil
        }
    }

    // MARK: - Car Ayah Label

    func syncCarAyahLabel() {
        setCarAyahLabel(currentCarAyahLabel())
    }

    /// "Ayah 12 of 110" (`carAyah.ts`) in the numbers of the recitation, or nil while no verse of Main's
    /// surah is known.
    private func currentCarAyahLabel() -> String? {
        guard carMode, activeChannel == .main, !isInBasmalaIntro,
              let track = discretePlaybackState.currentTrack, !track.id.hasPrefix("upload-"),
              let surah = track.surah
        else { return nil }
        let rewayah = timingDisplayRewayah
        guard let ayah = recitedAyah(surah: surah, rewayah: rewayah),
              let total = verseCount(surah: surah, rewayah: rewayah)
        else { return nil }
        let key = "player:car.ayahOf"
        let label = engine.translateWithLocalized(
            key: key,
            params: [
                TranslationParam(key: "ayah", value: String(ayah)),
                TranslationParam(key: "total", value: String(total)),
            ],
            localizeDigits: true
        )
        return label == key ? nil : label
    }

    private func recitedAyah(surah: UInt16, rewayah: RewayahId) -> UInt16? {
        if let mapped = currentMappedAyah {
            guard mapped.surah == surah else { return nil }
            return mapped.unitKeys.first.flatMap(Self.ayah(ofUnitKey:))
        }
        // Timings handed over as verses carry Hafs numbers.
        guard rewayah == .hafs, currentSurahMapping == nil, currentRawTimings.isEmpty,
              let verse = currentAyahTimestamp, verse.surahNumber == surah, verse.ayahNumber > 0
        else { return nil }
        return verse.ayahNumber
    }

    /// The number the last Hafs verse of the surah has in `rewayah`.
    private func verseCount(surah: UInt16, rewayah: RewayahId) -> UInt16? {
        let lastHafsVerse = AyahTimingModel(
            verseKey: VerseKey(surah: surah, ayah: QuranCatalog.verseCount(forSurah: surah)),
            timestampFromMs: 0,
            timestampToMs: 1
        )
        let mapping = try? engine.timingMapHafsToRewayah(rewayah: rewayah, surah: surah, timings: [lastHafsVerse])
        return mapping?.entries.first?.unitKeys.last.flatMap(Self.ayah(ofUnitKey:))
    }

    private static func ayah(ofUnitKey key: String) -> UInt16? {
        key.split(separator: ":").last.flatMap { UInt16($0) }
    }

    func updateActiveWordSegment(atMs ms: UInt64) {
        guard let ayah = activeVerseKey?.ayah,
              let segments = currentWordSegmentsByAyah[ayah],
              !segments.isEmpty
        else {
            if currentWordSegment != nil {
                currentWordSegment = nil
            }
            return
        }
        let hit = engine.timingLookupWordAtPosition(segments: segments, positionMs: ms)
        if currentWordSegment != hit {
            currentWordSegment = hit
        }
    }
}
