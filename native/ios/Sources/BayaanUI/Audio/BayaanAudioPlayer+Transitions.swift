import BayaanCoreModels
import Foundation

extension BayaanAudioPlayer {
    // MARK: - Unified Transition Execution & M3 Zero-Double-Load Echo Suppression

    /// Executes every playback-channel effect inside a Rust [`UnifiedAudioTransition`]
    /// (e.g. `setMicActive(true)` pausing active `AVPlayer`, stopping word audio, pausing ambient
    /// soundscapes, and clearing Lock Screen / Now Playing metadata). Duplicate async observer
    /// echoes are deterministically suppressed inside [`BayaanAudioSessionCoordinator`].
    public func applyUnifiedTransition(_ transition: UnifiedAudioTransition) {
        if isApplyingOwnTransition {
            return
        }
        executeUnifiedPlayerEffects(transition, resetLastEffectsWhenEmpty: false)
        reloadTimestampsIfTrackChanged(for: transition)
        syncCarAyahLabel()
        takeWaitingCue()
    }

    /// Synchronously applies a player-originated [`UnifiedAudioTransition`] with strict M3 ordering:
    /// 1. Registers the transition inside `audioSessionCoordinator.applyOwnedEffects` so any async
    ///    `CoordinatorEngineObserver` echo is deterministically dropped across ALL listeners and
    ///    `AVAudioSession` (zero double `.loadAndPlay`, zero active-mic session reconfiguration).
    /// 2. Broadcasts coordination effects (`.stopRecitation`, `.stopWord`, `.pauseAllAmbient`)
    ///    and `AVAudioSession` mode transitions through `audioSessionCoordinator` FIRST while
    ///    deferring `BayaanAudioPlayer`'s own `.coordinator` playback effects — guaranteeing
    ///    `IosRecitationController` stops `AVAudioEngine` BEFORE `AVAudioSession` switches to `.playback`.
    /// 3. Executes `.coordinator` & `.mushafPlayer` playback effects ONCE.
    func applyOwnedUnifiedTransition(_ transition: UnifiedAudioTransition) {
        isApplyingOwnTransition = true
        audioSessionCoordinator.applyOwnedEffects(from: transition)
        isApplyingOwnTransition = false

        executeUnifiedPlayerEffects(transition, resetLastEffectsWhenEmpty: true)
        reloadTimestampsIfTrackChanged(for: transition)
        syncCarAyahLabel()
        // Main can come back without a command, such as when a verse range ends by itself.
        takeWaitingCue()
    }

    /// Reloads Follow-Along timestamps whenever a `.main` transition advances or skips to a new
    /// `(surah, rewayahId, reciterId)` (e.g. `.skipNext`, `.skipPrevious`, EOF auto-advance,
    /// queue removal, or lock-screen skip), preserving generation cancellation safety on rapid skips.
    private func reloadTimestampsIfTrackChanged(for transition: UnifiedAudioTransition) {
        guard transition.playbackState.activeSource == .main,
              !mushafOwnsPlayback(transition.activeChannel, transition.mushafState),
              let track = transition.playbackState.currentTrack,
              track.source == .main,
              let surah = track.surah,
              let rw = track.rewayahId,
              !rw.isEmpty
        else {
            return
        }
        let key = LoadedTimestampsKey(surah: surah, rewayahId: rw, reciterId: track.reciterId)
        guard lastRequestedTimestampsKey != key else { return }
        let rwName = track.reciterId.flatMap { timingRewayahName(reciterId: $0, rewayahId: rw) }
        loadLiveTimestamps(rewayahId: rw, surah: surah, seekToAyah: nil, reciterRewayahName: rwName)
    }

    func syncPublishedState(from transition: UnifiedAudioTransition) {
        let previousTrackId = self.activeTrackId
        let nextTrack = transition.playbackState.currentTrack
        let nextTrackId = nextTrack?.id

        if self.activeChannel != transition.activeChannel {
            self.activeChannel = transition.activeChannel
        }
        if nextTrackId != previousTrackId {
            // It belongs to the item of the previous track. Rust knows what is known of the next one.
            activeTrackDurationMs = 0
        }
        setPlaybackState(transition.playbackState, immediateClock: true)
        syncMiniPlayerMetadata(from: transition.playbackState)
        syncMainPlayerTrack(
            from: transition.playbackState,
            effects: transition.effects.compactMap { effect in
                if case let .coordinator(audioEffect) = effect { return audioEffect }
                return nil
            }
        )
        if self.mushafState != transition.mushafState {
            self.mushafState = transition.mushafState
        }
        if self.adhkarSession != transition.adhkarSession {
            self.adhkarSession = transition.adhkarSession
        }
        if self.adhkarTrackControls != transition.adhkarTrackControls {
            self.adhkarTrackControls = transition.adhkarTrackControls
        }
        if self.carMode != transition.carMode {
            self.carMode = transition.carMode
        }
        if self.capabilities != transition.capabilities {
            self.capabilities = transition.capabilities
        }
        if self.lockScreen != transition.lockScreen {
            self.lockScreen = transition.lockScreen
        }

        // Track change cleanup: clear stale per-surah mapping/timings & rapid-seek target,
        // and sync persisted loved state for the newly active track.
        if nextTrackId != previousTrackId {
            self.activeTrackId = nextTrackId
            self.pendingSeekTargetMs = nil
            self.pendingSeekTrackId = nil
            if !mushafOwnsPlayback(transition.activeChannel, transition.mushafState) {
                let nextSurah = nextTrack?.surah
                let currentTimingsSurah = self.currentSurahTimestamps.first?.surahNumber
                    ?? self.currentSurahMapping?.surah
                let nextRewayat = nextTrack?.rewayahId
                if nextTrack == nil
                    || nextSurah != currentTimingsSurah
                    || nextRewayat != self.loadedTimingsRewayatId {
                    resetTrackTimingState()
                    if nextRewayat != self.activeRewayatIdForTimings {
                        self.activeRewayatIdForTimings = nextRewayat
                        self.activeReciterRewayahNameForTimings = nextTrack.flatMap { trk in
                            guard let rw = trk.rewayahId, !rw.isEmpty else { return nil }
                            return resolveReciterRewayahNameForTimings(explicit: nil, rewayahId: rw)
                        }
                    }
                }
            }
            if let nextTrack {
                syncLovedIDForTrack(nextTrack)
            }
        }

        // Sync sleep timer projection from Rust with strict equality guards so 1 Hz countdown ticks
        // NEVER trigger spurious `@Observable` rebuilds in `FullPlayerView` / `TabletPlayerLayout` / `SleepTimerMenu`.
        let nextTimerMode: SleepTimerMode
        let nextRemainingSeconds: Int?
        let nextTimerActive: Bool
        let nextDisplayMinutes: Int?
        let nextSubMinuteSeconds: Int?
        if let rustTimer = transition.sleepTimer {
            switch rustTimer.mode {
            case .endOfSurah:
                nextTimerMode = .endOfSurah
                nextRemainingSeconds = nil
                nextTimerActive = true
                nextDisplayMinutes = nil
                nextSubMinuteSeconds = nil
            case let .minutes(minutes):
                nextTimerMode = .countdown(minutes: Int(minutes))
                let remSec: Int? = rustTimer.remainingMs.map { Int(($0 + 999) / 1000) } ?? self.sleepTimerRemainingSeconds
                nextRemainingSeconds = remSec
                let sec = max(0, remSec ?? 0)
                nextTimerActive = sec > 0
                if sec >= 60 {
                    nextDisplayMinutes = max(1, Int(ceil(Double(sec) / 60.0)))
                    nextSubMinuteSeconds = nil
                } else if sec > 0 {
                    nextDisplayMinutes = nil
                    nextSubMinuteSeconds = sec
                } else {
                    nextDisplayMinutes = nil
                    nextSubMinuteSeconds = nil
                }
            }
        } else {
            if self.sleepTimerMode != .off {
                self.sleepTimerTask?.cancel()
                self.sleepTimerTask = nil
                self.sleepTimerDeadline = nil
                self.sleepTimerLastSyncedMs = 0
                self.clearSleepTimerPreference()
            }
            nextTimerMode = .off
            nextRemainingSeconds = nil
            nextTimerActive = false
            nextDisplayMinutes = nil
            nextSubMinuteSeconds = nil
        }

        if self.sleepTimerMode != nextTimerMode {
            self.sleepTimerMode = nextTimerMode
        }
        if self.sleepTimerRemainingSeconds != nextRemainingSeconds {
            self.sleepTimerRemainingSeconds = nextRemainingSeconds
        }
        if self.isSleepTimerActive != nextTimerActive {
            self.isSleepTimerActive = nextTimerActive
        }
        if self.sleepTimerDisplayMinutes != nextDisplayMinutes {
            self.sleepTimerDisplayMinutes = nextDisplayMinutes
        }
        if self.sleepTimerSubMinuteSeconds != nextSubMinuteSeconds {
            self.sleepTimerSubMinuteSeconds = nextSubMinuteSeconds
        }
        let nextSelectedOption: String? = transition.sleepTimer != nil
            ? ((try? engine.audioSelectedSleepTimerOption()) ?? nil)
            : nil
        if self.selectedSleepTimerOption != nextSelectedOption {
            self.selectedSleepTimerOption = nextSelectedOption
        }

        if mushafOwnsPlayback(transition.activeChannel, transition.mushafState),
           self.isInBasmalaIntro != transition.mushafState.inBasmalaIntro {
            self.isInBasmalaIntro = transition.mushafState.inBasmalaIntro
        }

        // A dhikr has its own mode, and the range goes on after it.
        if self.repeatStudio.isActive,
           transition.playbackState.activeSource != .adhkar,
           !mushafOwnsPlayback(transition.activeChannel, transition.mushafState),
           transition.playbackState.repeatMode != .ayahRange {
            self.repeatStudio.isActive = false
            self.pendingRepeatStudioInitialSeekSurah = nil
        }

        // Propagate CarPlay mode, Adhkar Next/Prev controls, and repeat mode to Lock Screen backend
        (backend as? any LockScreenContextAwareAudioBackend)?.updateLockScreenContext(
            carMode: transition.carMode,
            adhkarTrackControls: transition.adhkarTrackControls,
            repeatMode: transition.playbackState.repeatMode
        )

        // Surface Rust-emitted notices (rewayah switch/fallback, playback failure, untracked surah)
        if !transition.notices.isEmpty {
            handleRustNotices(transition.notices)
        }

        updateListenClock()
        listeningAnalytics.playerChanged(self)
        onUnifiedStateChanged?(self)
    }

    // MARK: - Listening Time

    /// Milliseconds that a Quran track really played since launch (`total_listen_ms`).
    public var listenedMsSinceLaunch: Int {
        Int(listenClock.totalMs(nowMs: clockMsProvider()))
    }

    /// Opens or closes the listening segment to match what plays now; `flush` also reports one that goes on.
    func updateListenClock(flush: Bool = false) {
        guard !isReadOnlyPreview else { return }
        let state = discretePlaybackState
        let track = state.activeSource == .main && !readerOwnsPlayback ? state.currentTrack : nil
        // Uploads count towards the total only, not towards their surah.
        let surah = track.flatMap { track in
            track.id.hasPrefix("upload-") ? nil : track.surah.flatMap { (1...114).contains($0) ? $0 : nil }
        }
        let listened = listenClock.update(
            playing: track != nil && state.status == .playing && !isBuffering,
            surah: surah,
            nowMs: clockMsProvider(),
            flush: flush
        )
        guard let listened else { return }
        let engine = engine
        historyPersistQueue.async {
            try? engine.analyticsRecordSurahListening(surah: listened.surah, listenedMs: listened.ms, time: .now())
        }
    }

    private func resetTrackTimingState() {
        timestampsLoadGeneration &+= 1
        lastRequestedTimestampsKey = nil
        timestampsTask?.cancel()
        timestampsTask = nil
        sampleSurahsTask?.cancel()
        sampleSurahsTask = nil
        failedTimestampsRequest = nil
        activeSurahCachedInRust = false
        pendingRepeatStudioInitialSeekSurah = nil
        clearLoadedTimings()
    }

    func clearLoadedTimings() {
        loadedTimingsRewayatId = nil
        trackRewayahCache = nil
        if !currentSurahTimestamps.isEmpty {
            currentSurahTimestamps = []
        }
        if currentAyahTimestamp != nil {
            currentAyahTimestamp = nil
        }
        if !currentRawTimings.isEmpty {
            currentRawTimings = []
        }
        if currentSurahMapping != nil {
            currentSurahMapping = nil
        }
        if currentMappedAyah != nil {
            currentMappedAyah = nil
        }
        if currentWordSegment != nil {
            currentWordSegment = nil
        }
        if !currentWordSegmentsByAyah.isEmpty {
            currentWordSegmentsByAyah.removeAll()
        }
        if isInBasmalaIntro {
            isInBasmalaIntro = false
        }
    }

    /// Runs `effect` and returns what was executed, or `nil` when it was dropped.
    ///
    /// Rust treats Main, Mushaf and Adhkar as separate players, but they share one `AVPlayer`. A source
    /// that resumes after another one used the player gets its own track reloaded at Rust's position, and
    /// effects for a source whose item is no longer loaded must not reach the item of the other source.
    /// - Parameter mushafTrack: the Mushaf session's own track, which `playback.currentTrack` never holds.
    func executeOnBackend(
        _ effect: AudioEffect,
        playback: PlaybackState,
        mushafTrack: AudioTrack? = nil
    ) -> AudioEffect? {
        func holdsOtherSource(than source: AudioSourceKind) -> Bool {
            guard source != .ambient, let loadedPrimary else { return false }
            return loadedPrimary.source != source
        }

        var executed = effect
        switch effect {
        case let .loadAndPlay(source, track, _, _):
            if source != .ambient {
                loadedPrimary = LoadedPrimaryItem(source: source, trackId: track.id)
            }

        case let .loadPaused(source, track, _, _):
            if source != .ambient {
                if let owner = playback.activeSource, owner != source { return nil }
                loadedPrimary = LoadedPrimaryItem(source: source, trackId: track.id)
            }

        case let .resume(source):
            guard source != .ambient else { break }
            let expected = mushafTrack ?? (playback.activeSource == source ? playback.currentTrack : nil)
            if let expected {
                if loadedPrimary?.source != source || loadedPrimary?.trackId != expected.id {
                    loadedPrimary = LoadedPrimaryItem(source: source, trackId: expected.id)
                    executed = .loadAndPlay(
                        source: source,
                        track: expected,
                        startPositionMs: playback.positionMs,
                        playbackRate: playback.playbackRate
                    )
                }
            } else if holdsOtherSource(than: source) {
                return nil
            }

        case let .pause(source):
            if holdsOtherSource(than: source) { return nil }

        case let .seekToMs(source, _):
            // The target of the 15-second buttons is stale once anything else seeks.
            pendingSeekTargetMs = nil
            if holdsOtherSource(than: source) { return nil }

        case let .setPlaybackRate(source, _):
            if holdsOtherSource(than: source) { return nil }

        case let .stop(source):
            if holdsOtherSource(than: source) { return nil }
            if source != .ambient {
                loadedPrimary = nil
            }

        case let .updateLockScreen(metadata, capabilities):
            executed = .updateLockScreen(
                metadata: presentedLockScreen(metadata, playback: playback),
                capabilities: capabilities
            )

        case .setAmbientVolume, .clearLockScreen:
            break
        }
        switch executed {
        case let .loadAndPlay(source, _, _, _), let .loadPaused(source, _, _, _), let .pause(source), let .stop(source):
            // The backend forgets a stall here without a word, and reports the next one anew.
            if source != .ambient, isBuffering {
                isBuffering = false
                updateBufferingSpinnerDebounce()
            }
        default:
            break
        }
        backend.execute(effect: executed)
        return executed
    }

    // MARK: - Lock Screen Text

    /// Rust publishes the strings the track was queued with. RN names the surah and reciter in the app's
    /// language when it shows them (`LockScreenService.ts`, `i18n/format.ts`).
    private func presentedLockScreen(_ metadata: LockScreenMetadata, playback: PlaybackState) -> LockScreenMetadata {
        var title = metadata.title
        var artist = metadata.artist
        var artworkUrl = metadata.artworkUrl
        switch metadata.source {
        case .main:
            guard playback.activeSource == .main, let track = playback.currentTrack, track.source == .main else {
                return metadata
            }
            if !track.id.hasPrefix("upload-"),
               let number = track.surah,
               let surah = try? engine.surah(number: number) {
                title = localizedSurahTitle(surah)
            }
            // In the car Rust adds the verse after the reciter's name.
            if metadata.artist.hasPrefix(track.artist), let name = lockScreenReciterName(track.reciterId) {
                artist = name + metadata.artist.dropFirst(track.artist.count)
            }

        case .mushaf:
            if engine.currentLanguage() == .ar,
               let name = lockScreenReciterName(mushafState.reciterId ?? activeMushafReciterId) {
                artist = name
            }
            // The verse is the controller's, which is already the new one when a skip has not reached
            // the audio yet (`mushafLockScreenTitle`).
            if mushafState.active, let surah = try? engine.surah(number: mushafState.currentSurah) {
                title = localizedSurahTitle(surah)
                if mushafState.hasTimestamps, let label = mushafState.currentVerseLabel {
                    title += " · \(label)"
                }
            }

        case .adhkar:
            guard let session = adhkarSession else { return metadata }
            let current = Int(session.currentIndex) + 1
            let total = Int(session.totalItems)
            // Only the position Rust wrote itself; a title the app sent is already in its language.
            if title == "\(session.categoryTitle) · \(current) of \(total)" {
                let language = engine.currentLanguage()
                let position = BayaanSheetHostL10n.tWith(
                    engine,
                    "home:adhkar.position",
                    params: [
                        TranslationParam(
                            key: "current",
                            value: engine.localizeDigits(language: language, text: "\(current)")
                        ),
                        TranslationParam(
                            key: "total",
                            value: engine.localizeDigits(language: language, text: "\(total)")
                        ),
                    ],
                    language: language,
                    en: "{{current}} of {{total}}",
                    ar: "{{current}} من {{total}}"
                )
                title = "\(session.categoryTitle) · \(position)"
            }
            artworkUrl = artworkUrl ?? adhkarIllustrationURL(listId: session.categoryId)

        case .ambient:
            return metadata
        }
        return LockScreenMetadata(
            source: metadata.source,
            title: title,
            artist: artist,
            album: metadata.album,
            artworkUrl: artworkUrl,
            durationMs: metadata.durationMs,
            positionMs: metadata.positionMs,
            isPlaying: metadata.isPlaying,
            playbackRate: metadata.playbackRate
        )
    }

    private func lockScreenReciterName(_ reciterId: String?) -> String? {
        guard let reciterId, !reciterId.isEmpty, let reciter = try? engine.reciter(id: reciterId) else { return nil }
        return localizedReciterDisplayName(reciter)
    }

    /// The list's dark illustration (`adhkarArtwork.ts`); `nil` for lists without one, which show the app icon.
    private func adhkarIllustrationURL(listId: String) -> String? {
        guard !listId.isEmpty, !listId.contains("/") else { return nil }
        return bundledDataRoots.lazy
            .map { $0.appendingPathComponent("adhkar-images/\(listId)-dark.png") }
            .first { FileManager.default.fileExists(atPath: $0.path) }?
            .absoluteString
    }

    /// Live position of the active source; the player may be empty or hold another source's item.
    var activeSourcePositionMs: UInt64 {
        guard loadedPrimary?.source == playbackState.activeSource else { return livePositionMs }
        let backendPos = backend.currentPositionMs()
        return backendPos > 0 ? backendPos : livePositionMs
    }

    private func executeUnifiedPlayerEffects(
        _ transition: UnifiedAudioTransition,
        resetLastEffectsWhenEmpty: Bool
    ) {
        syncPublishedState(from: transition)

        var executedCoordinatorEffects: [AudioEffect] = []
        var pausedSources: Set<AudioSourceKind> = []
        var sawExplicitAmbientEffect = false
        let batchHasMushafPause = transition.effects.contains { effect in
            if case .mushafPlayer(.pausePlayer) = effect { return true }
            return false
        }

        for effect in transition.effects {
            switch effect {
            case let .coordinator(audioEffect):
                if suppressLockScreenForSilentRestore, case .updateLockScreen = audioEffect {
                    continue
                }
                // Cueing Main during a Mushaf session emits Main's metadata although Mushaf keeps the lock screen.
                if case let .updateLockScreen(metadata, _) = audioEffect,
                   let owner = transition.lockScreen?.source,
                   owner != metadata.source {
                    continue
                }
                if case let .pause(source) = audioEffect {
                    guard pausedSources.insert(source).inserted else { continue }
                }
                let effectiveEffect = applyingPendingInitialStartPosition(to: audioEffect)
                if let executed = executeOnBackend(effectiveEffect, playback: transition.playbackState) {
                    executedCoordinatorEffects.append(executed)
                }

            case let .pauseChannel(channel):
                switch channel {
                case .main:
                    if pausedSources.insert(.main).inserted,
                       let executed = executeOnBackend(.pause(source: .main), playback: transition.playbackState) {
                        executedCoordinatorEffects.append(executed)
                    }
                case .mushaf:
                    if pausedSources.insert(.mushaf).inserted,
                       let executed = executeOnBackend(.pause(source: .mushaf), playback: transition.playbackState) {
                        executedCoordinatorEffects.append(executed)
                    }
                case .adhkar:
                    if pausedSources.insert(.adhkar).inserted,
                       let executed = executeOnBackend(.pause(source: .adhkar), playback: transition.playbackState) {
                        executedCoordinatorEffects.append(executed)
                    }
                case .word:
                    WordPronunciationPlayer.shared.stopPlaybackOnly()
                case .micActive, .idle:
                    break
                }

            case let .mushafPlayer(mushafEffect):
                executeMushafPlayerEffect(
                    mushafEffect,
                    mushafSnapshot: transition.mushafState,
                    playback: transition.playbackState,
                    keepPausedInBatch: batchHasMushafPause || transition.mushafState.paused,
                    pausedSources: &pausedSources,
                    executedCoordinatorEffects: &executedCoordinatorEffects
                )

            case .pauseAllAmbient:
                sawExplicitAmbientEffect = true
                // Mic-driven pause is gated inside `AmbientSoundsMixer.applyUnifiedTransition` via
                // `isPausedForMic` without wiping `isMasterEnabled`; only non-mic pauses (sleep timer)
                // run fade-out (skip if `AmbientSoundsMixer` already initiated fade-out on this transition).
                if !transition.micActive && ambientMixer.isMasterEnabled && !ambientMixer.isFadingOut {
                    ambientMixer.fadeOut(
                        durationMs: AmbientSoundsMixer.defaultFadeDurationMs,
                        disableAfter: false
                    )
                }

            case .stopAllAmbient:
                sawExplicitAmbientEffect = true
                if ambientMixer.isMasterEnabled || !ambientMixer.activeTracks.isEmpty {
                    ambientMixer.stopAll()
                }

            case .stopWord:
                WordPronunciationPlayer.shared.stopPlaybackOnly()

            case .setAmbientTrack:
                sawExplicitAmbientEffect = true

            case .configureAudioSession, .stopRecitation, .playWord:
                break
            }
        }

        if resetLastEffectsWhenEmpty || !executedCoordinatorEffects.isEmpty {
            if self.lastEffects != executedCoordinatorEffects {
                self.lastEffects = executedCoordinatorEffects
            }
        }

        followPrimaryWithAmbient(transition, sawExplicitAmbientEffect: sawExplicitAmbientEffect)
    }

    /// Pauses and resumes the ambient sound with the recitation (`pauseWithMain`), unless Rust said itself what
    /// becomes of the sound. Only a real change counts (`ExpoAudioProvider.tsx`): a sound turned on by itself
    /// plays on when a sleep timer is set or a surah queued.
    func followPrimaryWithAmbient(_ transition: UnifiedAudioTransition, sawExplicitAmbientEffect: Bool) {
        let wasPlaying = previousPrimaryPlaying
        let isPlaying = isPrimaryPlayingState(transition)
        previousPrimaryPlaying = isPlaying
        guard !sawExplicitAmbientEffect, !transition.micActive else { return }
        if isPlaying {
            if !wasPlaying || ambientMixer.isPausedWithMain {
                ambientMixer.syncWithPrimaryPlayback(isPrimaryPlaying: true, primaryDidEnd: false)
            }
        } else if wasPlaying {
            let status = AudioPlaybackDecisions.ambientPrimaryStatus(
                channel: transition.activeChannel,
                status: transition.playbackState.status
            )
            ambientMixer.syncWithPrimaryPlayback(isPrimaryPlaying: false, primaryDidEnd: status == .ended)
        }
    }

    func isPrimaryPlayingState(_ transition: UnifiedAudioTransition) -> Bool {
        if transition.activeChannel == .mushaf && transition.mushafState.active {
            return !transition.mushafState.paused
        }
        let status = AudioPlaybackDecisions.ambientPrimaryStatus(
            channel: transition.activeChannel,
            status: transition.playbackState.status
        )
        return status == .playing || status == .buffering || status == .loading
    }

    private func executeMushafPlayerEffect(
        _ effect: MushafPlayerEffectModel,
        mushafSnapshot: MushafPlaybackSnapshotModel,
        playback: PlaybackState,
        keepPausedInBatch: Bool,
        pausedSources: inout Set<AudioSourceKind>,
        executedCoordinatorEffects: inout [AudioEffect]
    ) {
        switch effect {
        case let .fetchTimestamps(rewayatId, surah, _):
            fetchMushafTimestampsFromCdn(rewayatId: rewayatId, surah: surah)

        case let .fetchTimingVoteSamples(rewayatId, surahs, _):
            fetchMushafTimingVoteSamples(rewayatId: rewayatId, surahs: surahs)

        case let .loadSurahAudio(url, surah, ayah, seekMs, rate, reciterName, reciterId, autoPlay):
            let surahName: String = {
                guard let meta = try? engine.surah(number: surah) else {
                    return engine.currentLanguage() == .ar ? "سورة \(surah)" : "Surah \(surah)"
                }
                return localizedSurahTitle(meta)
            }()
            let resolvedReciterId = reciterId
                ?? mushafSnapshot.reciterId
                ?? activeMushafReciterId
                ?? resolveReciterIdFromCatalog(rewayatId: mushafSnapshot.rewayatId, reciterName: reciterName)
            let hasVersionOverride = url.contains("?v=") || url.contains("&v=")
            let offlineURL: URL? = hasVersionOverride ? nil : resolvedReciterId.flatMap {
                downloadedSurahURL(surah: surah, reciterId: $0, rewayatId: mushafSnapshot.rewayatId)
            }
            let track = AudioTrack(
                id: "mushaf-\(mushafSnapshot.rewayatId)-\(surah)",
                source: .mushaf,
                title: "\(surahName) \(surah):\(ayah)",
                subtitle: reciterName,
                artist: reciterName,
                url: url,
                durationMs: 0,
                surah: surah,
                ayah: ayah,
                localPath: offlineURL?.path,
                reciterId: resolvedReciterId,
                rewayahId: mushafSnapshot.rewayatId
            )
            lastMushafTrack = track
            // Timestamps can arrive after another channel took over; its audio and timings stay.
            let otherSourceOwnsPlayback = playback.activeSource != nil && playback.activeSource != .mushaf
            if !otherSourceOwnsPlayback {
                resetTrackTimingState()
                activeRewayatIdForTimings = mushafSnapshot.rewayatId
                activeReciterRewayahNameForTimings = mushafReciterRewayahName
            }
            let shouldLoadPaused = !autoPlay || keepPausedInBatch || activeChannel != .mushaf
            let loadEffect: AudioEffect = shouldLoadPaused
                ? .loadPaused(
                    source: .mushaf,
                    track: track,
                    startPositionMs: seekMs,
                    playbackRate: rate
                )
                : .loadAndPlay(
                    source: .mushaf,
                    track: track,
                    startPositionMs: seekMs,
                    playbackRate: rate
                )
            if let executed = executeOnBackend(loadEffect, playback: playback) {
                executedCoordinatorEffects.append(executed)
            }
            if !otherSourceOwnsPlayback {
                hydrateTimingsFromLocalRustCache(rewayatId: mushafSnapshot.rewayatId, surah: surah)
            }
            if lastMushafErrorMessage != nil {
                lastMushafErrorMessage = nil
            }

        case let .seekToMs(positionMs, _, _):
            let seekEffect = AudioEffect.seekToMs(source: .mushaf, positionMs: positionMs)
            if let executed = executeOnBackend(seekEffect, playback: playback) {
                executedCoordinatorEffects.append(executed)
            }

        case let .setRate(rate):
            let rateEffect = AudioEffect.setPlaybackRate(source: .mushaf, rate: rate)
            if let executed = executeOnBackend(rateEffect, playback: playback) {
                executedCoordinatorEffects.append(executed)
            }

        case .pausePlayer:
            if pausedSources.insert(.mushaf).inserted,
               let executed = executeOnBackend(.pause(source: .mushaf), playback: playback) {
                executedCoordinatorEffects.append(executed)
            }

        case .resumePlayer:
            // While the next surah still waits for its timestamps there is no track for it yet.
            let track = lastMushafTrack.flatMap { last in
                last.surah == mushafSnapshot.currentSurah && last.rewayahId == mushafSnapshot.rewayatId ? last : nil
            }
            if let executed = executeOnBackend(.resume(source: .mushaf), playback: playback, mushafTrack: track) {
                executedCoordinatorEffects.append(executed)
                if case .loadAndPlay = executed {
                    // The source that used the player in between replaced the timings too.
                    resetTrackTimingState()
                    activeRewayatIdForTimings = mushafSnapshot.rewayatId
                    activeReciterRewayahNameForTimings = mushafReciterRewayahName
                    hydrateTimingsFromLocalRustCache(
                        rewayatId: mushafSnapshot.rewayatId,
                        surah: mushafSnapshot.currentSurah
                    )
                }
            }

        case .stopPlayer:
            // A requested key means the running fetch is for Main's track, not for this session.
            if lastRequestedTimestampsKey == nil {
                timestampsTask?.cancel()
                timestampsTask = nil
            }
            lastMushafTrack = nil
            if let executed = executeOnBackend(.stop(source: .mushaf), playback: playback) {
                executedCoordinatorEffects.append(executed)
            }

        case let .emitAyah(surah, ayah, _):
            guard activeChannel == .mushaf else { break }
            if isInBasmalaIntro {
                isInBasmalaIntro = false
            }
            if let hit = currentSurahTimestamps.first(where: { $0.surahNumber == surah && $0.ayahNumber == ayah }) {
                if currentAyahTimestamp != hit {
                    currentAyahTimestamp = hit
                }
            } else {
                let fallbackTs = AyahTimestamp(
                    surahNumber: surah,
                    ayahNumber: ayah,
                    timestampFromMs: 0,
                    timestampToMs: 0
                )
                if currentAyahTimestamp != fallbackTs {
                    currentAyahTimestamp = fallbackTs
                }
            }

        case let .emitBasmalaIntro(surah):
            let nextIntro = (surah > 0)
            if isInBasmalaIntro != nextIntro {
                isInBasmalaIntro = nextIntro
            }
            if nextIntro {
                if currentAyahTimestamp != nil { currentAyahTimestamp = nil }
                if currentMappedAyah != nil { currentMappedAyah = nil }
            }

        case let .emitError(message):
            if lastMushafErrorMessage != message {
                lastMushafErrorMessage = message
            }

        case .emitState:
            break
        }
    }
}

/// Wall-clock time that audio really played, cut into segments as `ListenSession.ts` does.
struct ListenClock {
    private(set) var closedMs: UInt64 = 0
    /// `surah` is `nil` for audio that no surah is credited with.
    private var open: (surah: UInt16?, startedMs: Int64)?

    /// - Parameter flush: reports the open segment although it goes on.
    /// - Returns: time to credit to a surah. No millisecond is returned twice.
    mutating func update(playing: Bool, surah: UInt16?, nowMs: Int64, flush: Bool = false) -> (surah: UInt16, ms: UInt64)? {
        var listened: (surah: UInt16, ms: UInt64)?
        if let segment = open, flush || !playing || segment.surah != surah {
            let ms = UInt64(max(0, nowMs - segment.startedMs))
            closedMs += ms
            if let credited = segment.surah, ms > 0 {
                listened = (credited, ms)
            }
            open = nil
        }
        if playing, open == nil {
            open = (surah, nowMs)
        }
        return listened
    }

    func totalMs(nowMs: Int64) -> UInt64 {
        closedMs + UInt64(max(0, nowMs - (open?.startedMs ?? nowMs)))
    }
}
