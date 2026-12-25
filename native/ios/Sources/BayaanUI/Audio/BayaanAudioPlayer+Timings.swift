import BayaanCoreModels
import Foundation

extension BayaanAudioPlayer {
    func resolveReciterIdFromCatalog(rewayatId: String, reciterName: String) -> String? {
        guard !rewayatId.isEmpty || !reciterName.isEmpty else { return nil }
        guard let reciters = try? engine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        ) else {
            return nil
        }
        if !rewayatId.isEmpty,
           let match = reciters.first(where: { rec in rec.rewayat.contains(where: { $0.id == rewayatId }) }) {
            return match.id
        }
        if !reciterName.isEmpty,
           let match = reciters.first(where: { $0.name.caseInsensitiveCompare(reciterName) == .orderedSame }) {
            return match.id
        }
        return nil
    }

    func fetchMushafTimestampsFromCdn(rewayatId: String, surah: UInt16) {
        timestampsTask?.cancel()
        lastRequestedTimestampsKey = nil
        let engineRef = self.engine
        guard let executor = downloadExecutor else {
            // Defer failure by one MainActor turn so synchronous test harnesses that inject
            // `applyCdnTimestampsJson` immediately cancel this task cleanly, while production
            // callers without a download executor never hang indefinitely in `.loading`.
            timestampsTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled, let self, self.mushafState.active, !self.mushafState.hasTimestamps else {
                    return
                }
                let localizedTimingError = BayaanPlayerStudyL10n.t(
                    "reader:playback.timestampsLoadFailed",
                    engine: engineRef,
                    language: engineRef.currentLanguage(),
                    en: "Couldn't load the verse timings. Check your internet connection and try again.",
                    ar: "تعذّر تحميل توقيت الآيات. يُرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى."
                )
                self.reportMushafTimingsFailure(rewayatId: rewayatId, surah: surah)
                if let failed = try? engineRef.mushafPlayerOnLoadFailed(
                    errorMessage: localizedTimingError
                ) {
                    self.applyOwnedUnifiedTransition(failed)
                }
            }
            return
        }
        timestampsTask = Task { @MainActor [weak self] in
            do {
                let json = try await executor.fetchTimestampsJSON(rewayahId: rewayatId, surah: surah)
                guard !Task.isCancelled, let self else { return }
                let transition = try engineRef.mushafPlayerProvideTimestampsJsonM4(
                    rewayatId: rewayatId,
                    surah: surah,
                    json: json
                )
                self.applyOwnedUnifiedTransition(transition)
                if self.activeChannel == .mushaf, self.activeRewayatIdForTimings == rewayatId {
                    self.hydrateTimingsFromLocalRustCache(rewayatId: rewayatId, surah: surah)
                }
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.reportMushafTimingsFailure(rewayatId: rewayatId, surah: surah, error: error)
                if let failed = try? engineRef.mushafPlayerOnLoadFailed(errorMessage: error.localizedDescription) {
                    self.applyOwnedUnifiedTransition(failed)
                }
            }
        }
    }

    /// The reason the reader's bar gives (`timingsErrorFor` in `mushafPlayerStore.ts`).
    private func reportMushafTimingsFailure(rewayatId: String, surah: UInt16, error: (any Error)? = nil) {
        // `BayaanDownloadExecutor.ExecutorError.httpStatus`: the server has no such file.
        let isMissing = error.map { String(describing: $0) == "httpStatus(404)" } ?? false
        let isListed = catalogueHasTimings(reciterId: activeMushafReciterId, rewayatId: rewayatId, surah: surah)
        let code: MushafPlaybackErrorCode = isMissing || !isListed ? .timestampsUnavailable : .timestampsLoadFailed
        reportMushafFailure(code)
    }

    private func resolvedSampleSurahFetcher() -> (@Sendable (String, UInt16) async throws -> String)? {
        if let custom = timingVoteSampleFetcher {
            return custom
        }
        guard let executor = downloadExecutor else { return nil }
        return { rewayatId, surah in
            try await executor.fetchTimestampsJSON(rewayahId: rewayatId, surah: surah)
        }
    }

    /// Thread-safe one-shot race latch enabling true non-blocking `Promise.race` timeout semantics
    /// (`withTaskGroup` always awaits child tasks before returning, whereas `VoteRaceBox` resumes
    /// immediately at `SET_CLASS_VOTE_TIMEOUT_MS = 5000` while letting downloads finish caching).
    private final class VoteRaceBox: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Bool, Never>?
        private var resolved: Bool?

        func wait() async -> Bool {
            await withCheckedContinuation { cont in
                lock.lock()
                if let value = resolved {
                    lock.unlock()
                    cont.resume(returning: value)
                } else {
                    continuation = cont
                    lock.unlock()
                }
            }
        }

        func finish(_ timedOut: Bool) {
            lock.lock()
            guard resolved == nil else {
                lock.unlock()
                return
            }
            resolved = timedOut
            let cont = continuation
            continuation = nil
            lock.unlock()
            cont?.resume(returning: timedOut)
        }
    }

    /// Fetches discriminating sample surahs **in parallel** (`withTaskGroup`), raced against a real
    /// `timeoutNs` (`SET_CLASS_VOTE_TIMEOUT_MS = 5000`). If the deadline expires, returns
    /// `timedOut = true` immediately while allowing in-flight downloads to finish populating
    /// `timestamps_v5.db` in the background (`TimingNumberingService.ts:361-416`).
    private func fetchSampleSurahsWithTimeout(
        rewayatId: String,
        surahs: [UInt16],
        reciterRewayahName: String?,
        fetcher: @escaping @Sendable (String, UInt16) async throws -> String,
        engineRef: any BayaanEngineProtocol,
        timeoutNs: UInt64
    ) async -> Bool {
        let race = VoteRaceBox()
        let downloadTask = Task.detached(priority: .utility) {
            await withTaskGroup(of: Void.self) { group in
                for sampleSurah in surahs {
                    group.addTask {
                        if let sampleJson = try? await fetcher(rewayatId, sampleSurah) {
                            _ = try? engineRef.timestampsCacheSurahJson(
                                rewayatId: rewayatId,
                                surah: sampleSurah,
                                json: sampleJson,
                                source: "r2"
                            )
                        }
                    }
                }
                await group.waitForAll()
            }
            race.finish(false)
        }

        let timerTask = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: timeoutNs)
            guard !Task.isCancelled else { return }
            race.finish(true)
        }

        let timedOut = await withTaskCancellationHandler {
            await race.wait()
        } onCancel: {
            timerTask.cancel()
            race.finish(true)
        }
        timerTask.cancel()

        if timedOut && !Task.isCancelled {
            // Keep background downloads running so late-arriving sample surahs still populate
            // `timestamps_v5.db`, immediately upgrade Rust's set-level verdict (clearing the
            // 5-min retry cooldown, `MAJOR-1`), and refresh active UI/Mushaf state
            // (`TimingNumberingService.ts:362-364`).
            Task.detached(priority: .utility) { [weak self] in
                _ = await downloadTask.value
                let bgVerdict = (try? engineRef.timingCompleteSetVote(
                    rewayatId: rewayatId,
                    reciterRewayahName: reciterRewayahName,
                    timedOut: false
                )) ?? .unknown
                await MainActor.run { [weak self] in
                    self?.completeBackgroundTimingVoteOnMainActor(
                        rewayatId: rewayatId,
                        reciterRewayahName: reciterRewayahName,
                        initialVerdict: bgVerdict
                    )
                }
            }
        }
        return timedOut
    }

    private func completeBackgroundTimingVoteOnMainActor(
        rewayatId: String,
        reciterRewayahName: String?,
        initialVerdict: TimingSetClassKind
    ) {
        var verdict = initialVerdict
        if mushafState.active && mushafState.rewayatId == rewayatId {
            if let done = try? engine.mushafPlayerCompleteTimingVote(
                rewayatId: rewayatId,
                timedOut: false
            ) {
                if !done.effects.isEmpty {
                    applyOwnedUnifiedTransition(done)
                } else {
                    isApplyingOwnTransition = true
                    audioSessionCoordinator.applyOwnedEffects(from: done)
                    isApplyingOwnTransition = false
                    syncPublishedState(from: done)
                }
                if mushafOwnsPlayback(done.activeChannel, done.mushafState), done.mushafState.currentSurah > 0 {
                    hydrateTimingsFromLocalRustCache(
                        rewayatId: rewayatId,
                        surah: done.mushafState.currentSurah
                    )
                }
                if verdict == .unknown, let mapping = currentSurahMapping, mapping.mode != .disabled {
                    verdict = mapping.mode == .riwayah ? .riwayah : .hafs
                }
            }
        }
        guard verdict != .unknown else { return }
        guard activeRewayatIdForTimings == rewayatId else { return }
        let activeSurah = readerOwnsPlayback
            ? mushafState.currentSurah
            : (playbackState.currentTrack?.surah ?? 0)
        guard activeSurah > 0 else { return }
        let resolvedName = reciterRewayahName ?? activeReciterRewayahNameForTimings
        if let resolved = (try? engine.timingResolveLocalSurahNumbering(
            rewayatId: rewayatId,
            surah: activeSurah,
            reciterRewayahName: resolvedName,
            mushafRewayah: timingDisplayRewayah
        )) ?? nil {
            if currentSurahMapping != resolved {
                currentSurahMapping = resolved
            }
            _ = syncRepeatStudioTimingsToRust(surah: activeSurah)
            seekToPendingStartVerse()
            updateActiveTimestamp(atMs: playbackState.positionMs)
        }
    }

    func fetchMushafTimingVoteSamples(rewayatId: String, surahs: [UInt16]) {
        sampleSurahsTask?.cancel()
        let engineRef = self.engine
        guard !surahs.isEmpty else {
            if let done = try? engineRef.mushafPlayerCompleteTimingVote(rewayatId: rewayatId, timedOut: false) {
                applyOwnedUnifiedTransition(done)
            }
            return
        }
        guard let fetcher = resolvedSampleSurahFetcher() else {
            sampleSurahsTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled, let self, self.mushafState.active, self.mushafState.rewayatId == rewayatId else {
                    return
                }
                if let done = try? engineRef.mushafPlayerCompleteTimingVote(rewayatId: rewayatId, timedOut: true) {
                    self.applyOwnedUnifiedTransition(done)
                }
            }
            return
        }
        let reciterRewayahName = activeReciterRewayahNameForTimings
        let timeoutNs = timingVoteTimeoutNs
        sampleSurahsTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let timedOut = await self.fetchSampleSurahsWithTimeout(
                rewayatId: rewayatId,
                surahs: surahs,
                reciterRewayahName: reciterRewayahName,
                fetcher: fetcher,
                engineRef: engineRef,
                timeoutNs: timeoutNs
            )
            guard !Task.isCancelled else { return }
            if let done = try? engineRef.mushafPlayerCompleteTimingVote(rewayatId: rewayatId, timedOut: timedOut) {
                self.applyOwnedUnifiedTransition(done)
                if self.readerOwnsPlayback && self.mushafState.currentSurah > 0 {
                    self.hydrateTimingsFromLocalRustCache(
                        rewayatId: rewayatId,
                        surah: self.mushafState.currentSurah
                    )
                }
            }
        }
    }

    func hydrateTimingsFromLocalRustCache(rewayatId: String, surah: UInt16) {
        if let raw = try? engine.timestampsRawForSurah(rewayatId: rewayatId, surah: surah), !raw.isEmpty {
            activeSurahCachedInRust = true
            loadedTimingsRewayatId = rewayatId
            currentRawTimings = raw
            let mapped = raw
                .filter { $0.ayah > 0 }
                .map {
                    AyahTimestamp(
                        surahNumber: $0.surah == 0 ? surah : $0.surah,
                        ayahNumber: $0.ayah,
                        timestampFromMs: $0.timestampFromMs,
                        timestampToMs: $0.timestampToMs
                    )
                }
            currentSurahTimestamps = mapped
            resolveOfflineSurahMapping(
                rewayatId: rewayatId,
                surah: surah,
                raw: raw,
                reciterRewayahName: activeReciterRewayahNameForTimings
            )
        }
    }

    private func serializeRawTimingsJson(_ raw: [RawAyahTimingModel], fallbackSurah: UInt16) -> String {
        let items = raw.map { entry -> String in
            let s = entry.surah == 0 ? fallbackSurah : entry.surah
            return "{\"surah_number\":\(s),\"ayah_number\":\(entry.ayah),\"timestamp_from\":\(entry.timestampFromMs),\"timestamp_to\":\(entry.timestampToMs),\"duration\":\(entry.durationMs)}"
        }
        return "[\(items.joined(separator: ","))]"
    }

    private func resolveOfflineSurahMapping(
        rewayatId: String,
        surah: UInt16,
        raw: [RawAyahTimingModel],
        reciterRewayahName: String?
    ) {
        guard !raw.isEmpty else { return }
        let resolvedName = reciterRewayahName ?? activeReciterRewayahNameForTimings
        let mapping: SurahTimingMappingModel?
        if let local = (try? engine.timingResolveLocalSurahNumbering(
            rewayatId: rewayatId,
            surah: surah,
            reciterRewayahName: resolvedName,
            mushafRewayah: timingDisplayRewayah
        )) ?? nil {
            mapping = local
        } else {
            let json = serializeRawTimingsJson(raw, fallbackSurah: surah)
            mapping = try? engine.timingResolveSurahNumbering(
                rewayatId: rewayatId,
                surah: surah,
                timingsJson: json,
                reciterRewayahName: resolvedName,
                mushafRewayah: timingDisplayRewayah
            )
        }
        if let mapping {
            if currentSurahMapping != mapping {
                currentSurahMapping = mapping
            }
            syncRepeatStudioTimingsToRust(surah: surah)
            if mapping.needsSetClass {
                fetchDiscriminatingSampleSurahsIfNeeded(
                    rewayatId: rewayatId,
                    targetSurah: surah,
                    mapping: mapping,
                    reciterRewayahName: resolvedName
                )
            }
        }
    }

    private func fetchDiscriminatingSampleSurahsIfNeeded(
        rewayatId: String,
        targetSurah: UInt16,
        mapping: SurahTimingMappingModel,
        reciterRewayahName: String?
    ) {
        guard mapping.needsSetClass,
              let fetcher = resolvedSampleSurahFetcher()
        else { return }

        // Trust Rust's `timingMissingSampleSurahs` directly so the 5-minute retry cooldown
        // (`SET_CLASS_RETRY_AFTER_MS = 300_000`) is NEVER bypassed in Swift.
        let missing = engine.timingMissingSampleSurahs(
            rewayatId: rewayatId,
            reciterRewayahName: reciterRewayahName
        )
        guard !missing.isEmpty else { return }

        sampleSurahsTask?.cancel()
        let engineRef = self.engine
        let timeoutNs = timingVoteTimeoutNs
        sampleSurahsTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let timedOut = await self.fetchSampleSurahsWithTimeout(
                rewayatId: rewayatId,
                surahs: missing,
                reciterRewayahName: reciterRewayahName,
                fetcher: fetcher,
                engineRef: engineRef,
                timeoutNs: timeoutNs
            )
            guard !Task.isCancelled, self.activeRewayatIdForTimings == rewayatId else {
                return
            }
            _ = try? engineRef.timingCompleteSetVote(
                rewayatId: rewayatId,
                reciterRewayahName: reciterRewayahName,
                timedOut: timedOut
            )
            if let resolved = (try? engineRef.timingResolveLocalSurahNumbering(
                rewayatId: rewayatId,
                surah: targetSurah,
                reciterRewayahName: reciterRewayahName,
                // The shown mushaf may have changed while the samples were fetched.
                mushafRewayah: self.timingDisplayRewayah
            )) ?? nil {
                if self.currentSurahMapping != resolved {
                    self.currentSurahMapping = resolved
                }
                _ = self.syncRepeatStudioTimingsToRust(surah: targetSurah)
                self.seekToPendingStartVerse()
            }
            if self.mushafState.active && self.mushafState.currentSurah == targetSurah && self.mushafState.rewayatId == rewayatId {
                if let reVoted = try? engineRef.mushafPlayerCompleteTimingVote(
                    rewayatId: rewayatId,
                    timedOut: timedOut
                ) {
                    self.applyOwnedUnifiedTransition(reVoted)
                }
            }
            self.updateActiveTimestamp(atMs: self.playbackState.positionMs)
        }
    }

    // MARK: - Live & Offline Timestamps + TimingNumberingService + Word Sync

    /// Loads Follow-Along ayah timings offline-first from Rust `timestamps_v5.db` / bundled `timestamps.db`
    /// (`ADR-006`). Only when offline timings are absent does it fetch CDN JSON via the shared
    /// `downloadExecutor` and delegate JSON parsing & `timestamps_v5.db` caching 100% to Rust.
    public func loadLiveTimestamps(
        rewayahId: String,
        surah: UInt16,
        seekToAyah: UInt16? = nil,
        reciterRewayahName: String? = nil
    ) {
        timestampsLoadGeneration &+= 1
        let generation = timestampsLoadGeneration
        failedTimestampsRequest = nil
        pendingStartVerse = nil
        let matchedReciterId: String? = {
            guard let track = playbackState.currentTrack,
                  track.surah == surah,
                  track.rewayahId == rewayahId
            else { return nil }
            return track.reciterId
        }()
        lastRequestedTimestampsKey = LoadedTimestampsKey(
            surah: surah,
            rewayahId: rewayahId,
            reciterId: matchedReciterId
        )
        timestampsTask?.cancel()
        timestampsTask = nil
        sampleSurahsTask?.cancel()
        activeRewayatIdForTimings = rewayahId
        // Always update `activeReciterRewayahNameForTimings` so a previous reciter's non-Hafs
        // rewayah (e.g. "Warsh") never leaks into subsequent tracks whose rewayah name is nil.
        activeReciterRewayahNameForTimings = resolveReciterRewayahNameForTimings(
            explicit: reciterRewayahName,
            rewayahId: rewayahId
        )
        trackRewayahCache = nil
        if loadedTimingsRewayatId != rewayahId || currentSurahTimestamps.first?.surahNumber != surah {
            clearLoadedTimings()
        }

        // 1. Synchronous offline-first fast path in Rust `timestamps_v5.db` / bundled `timestamps.db`
        //    (zero network, immediate `currentSurahMapping` + `isFollowAlongAvailable` hydration).
        //    If cached locally with stale `data_version < 2`, serve offline immediately AND trigger
        //    a non-blocking background CDN upgrade so `timestamps_v5.db` upgrades seamlessly.
        let localStatus = engine.timestampsLocalSurahStatus(rewayatId: rewayahId, surah: surah)
        if localStatus.isCached {
            if let rawTimings = try? engine.timestampsRawForSurah(rewayatId: rewayahId, surah: surah),
               !rawTimings.isEmpty {
                activeSurahCachedInRust = true
                loadedTimingsRewayatId = rewayahId
                currentRawTimings = rawTimings
                resolveOfflineSurahMapping(
                    rewayatId: rewayahId,
                    surah: surah,
                    raw: rawTimings,
                    reciterRewayahName: activeReciterRewayahNameForTimings
                )
                applyRustRawTimings(rawTimings, surah: surah, seekToAyah: seekToAyah)
                if localStatus.isFresh {
                    return
                }
            } else if let hafsTimings = try? engine.timestampsForSurah(rewayatId: rewayahId, surah: surah),
                      !hafsTimings.isEmpty {
                activeSurahCachedInRust = true
                applyRustTimings(hafsTimings, surah: surah, seekToAyah: seekToAyah)
                if localStatus.isFresh {
                    return
                }
            }
        } else {
            activeSurahCachedInRust = false
        }

        // 2. Online CDN fallback / stale v0/v1 upgrade via shared executor.
        guard let executor = downloadExecutor else { return }
        timestampsTask = Task { @MainActor [weak self] in
            let json = try? await executor.fetchTimestampsJSON(rewayahId: rewayahId, surah: surah)
            guard !Task.isCancelled, let self, self.timestampsLoadGeneration == generation else { return }
            self.timestampsTask = nil
            guard let json else {
                if !localStatus.isCached {
                    self.failedTimestampsRequest = (rewayahId, surah, reciterRewayahName)
                }
                return
            }
            self.applyCdnTimestampsJson(
                rewayahId: rewayahId,
                surah: surah,
                json: json,
                seekToAyah: localStatus.isCached ? nil : seekToAyah,
                reciterRewayahName: reciterRewayahName
            )
            // A file with no verses in it (damaged, or a captive portal's page) is a failed load too.
            if !localStatus.isCached, self.currentSurahTimestamps.isEmpty {
                self.failedTimestampsRequest = (rewayahId, surah, reciterRewayahName)
            }
        }
    }

    /// Loads verse timings again after a failed request (`retryTimestamps` in `timestampStore.ts`). Call
    /// when the connection returns and when the app becomes active.
    public func retryFailedTimestampsIfNeeded() {
        guard let request = failedTimestampsRequest,
              playbackState.activeSource == .main,
              !readerOwnsPlayback,
              let track = playbackState.currentTrack,
              track.surah == request.surah,
              track.rewayahId == request.rewayahId
        else { return }
        loadLiveTimestamps(
            rewayahId: request.rewayahId,
            surah: request.surah,
            reciterRewayahName: request.reciterRewayahName
        )
    }

    /// Applies raw CDN timestamp JSON strictly through Rust's parser, `timestamps_v5.db` cache,
    /// `TimingNumberingService`, and Mushaf player engine (zero Swift JSON parsing).
    public func applyCdnTimestampsJson(
        rewayahId: String,
        surah: UInt16,
        json: String,
        seekToAyah: UInt16? = nil,
        reciterRewayahName: String? = nil
    ) {
        timestampsLoadGeneration &+= 1
        timestampsTask?.cancel()
        timestampsTask = nil
        failedTimestampsRequest = nil
        activeRewayatIdForTimings = rewayahId
        if playbackState.activeSource == .main,
           !readerOwnsPlayback,
           let track = playbackState.currentTrack,
           track.surah == surah,
           track.rewayahId == rewayahId
        {
            lastRequestedTimestampsKey = LoadedTimestampsKey(
                surah: surah,
                rewayahId: rewayahId,
                reciterId: track.reciterId
            )
        }
        activeReciterRewayahNameForTimings = resolveReciterRewayahNameForTimings(
            explicit: reciterRewayahName,
            rewayahId: rewayahId
        )

        // Best-effort cache into local `timestamps_v5.db` for future offline cross-surah use.
        let cachedCount = (try? engine.timestampsCacheSurahJson(rewayatId: rewayahId, surah: surah, json: json, source: "r2")) ?? 0
        if cachedCount > 0 || engine.timestampsIsSurahCachedLocally(rewayatId: rewayahId, surah: surah) {
            activeSurahCachedInRust = true
        }

        // Resolve full `TimingNumberingService` rewayah mapping in Rust.
        if let mapping = try? engine.timingResolveSurahNumbering(
            rewayatId: rewayahId,
            surah: surah,
            timingsJson: json,
            reciterRewayahName: activeReciterRewayahNameForTimings,
            mushafRewayah: timingDisplayRewayah
        ) {
            loadedTimingsRewayatId = rewayahId
            currentSurahMapping = mapping
            if mapping.needsSetClass {
                fetchDiscriminatingSampleSurahsIfNeeded(
                    rewayatId: rewayahId,
                    targetSurah: surah,
                    mapping: mapping,
                    reciterRewayahName: activeReciterRewayahNameForTimings
                )
            }
        }

        // `MINOR-6`: Only feed Mushaf player engine when Mushaf playback is active so Main
        // playback CDN timing loads never bump `transition_seq`, emit an empty observer
        // `AudioTransition`, or wipe `lastEffects`.
        if mushafState.active,
           let transition = try? engine.mushafPlayerProvideTimestampsJsonM4(
               rewayatId: rewayahId,
               surah: surah,
               json: json
           ) {
            applyOwnedUnifiedTransition(transition)
        }

        if let raw = try? engine.timestampsRawForSurah(rewayatId: rewayahId, surah: surah), !raw.isEmpty {
            activeSurahCachedInRust = true
            loadedTimingsRewayatId = rewayahId
            currentRawTimings = raw
            applyRustRawTimings(raw, surah: surah, seekToAyah: seekToAyah)
            return
        }

        guard let parsed = try? engine.parseCdnTimestampsJson(surah: surah, json: json), !parsed.isEmpty else {
            return
        }
        applyRustTimings(parsed, surah: surah, seekToAyah: seekToAyah)
    }

    /// Registers word-level timing segments for `ayah` so 50 ms position ticks highlight words via
    /// Rust's O(log n) `timingLookupWordAtPosition`.
    public func setWordTimings(ayah: UInt16, segments: [WordTimingSegmentModel]) {
        currentWordSegmentsByAyah[ayah] = segments.sorted {
            ($0.timestampFromMs, $0.wordPosition) < ($1.timestampFromMs, $1.wordPosition)
        }
        updateActiveWordSegment(atMs: playbackState.positionMs)
    }

    public func clearWordTimings() {
        currentWordSegmentsByAyah.removeAll()
        currentWordSegment = nil
    }

    private func applyRustRawTimings(_ raw: [RawAyahTimingModel], surah: UInt16, seekToAyah: UInt16?) {
        let activeSurah = readerOwnsPlayback ? mushafState.currentSurah : playbackState.currentTrack?.surah
        guard activeSurah == surah else { return }
        let mapped = raw
            .filter { $0.ayah > 0 }
            .map { timing in
                AyahTimestamp(
                    surahNumber: timing.surah == 0 ? surah : timing.surah,
                    ayahNumber: timing.ayah,
                    timestampFromMs: timing.timestampFromMs,
                    timestampToMs: timing.timestampToMs
                )
            }
        guard !mapped.isEmpty else { return }
        let didSeekForRepeatStudio = applySurahTimestamps(mapped, fromRustCache: true)
        // A start verse is the Quran player's; the reader may have taken over since.
        if !didSeekForRepeatStudio, !readerOwnsPlayback, let targetAyah = seekToAyah, targetAyah > 1 {
            isSeekingToStartVerse = true
            defer { isSeekingToStartVerse = false }
            if let rewayatId = activeRewayatIdForTimings,
               let startEntry = (try? engine.timingStartEntryForHafsAyah(
                   rewayatId: rewayatId,
                   surah: surah,
                   hafsAyah: targetAyah,
                   reciterRewayahName: activeReciterRewayahNameForTimings
               )) ?? nil {
                // First the verse, so that the lock screen update of the seek already names it.
                updateActiveTimestamp(atMs: startEntry.timestampFromMs)
                dispatch(.seekTo(positionMs: startEntry.timestampFromMs))
            } else if currentSurahMapping?.needsSetClass == true,
                      let trackId = playbackState.currentTrack?.id {
                pendingStartVerse = (trackId, targetAyah)
            } else {
                self.seekToAyah(targetAyah, notify: false)
            }
        }
    }

    /// Goes to the start verse that waited for the reciter's numbering, if its track still plays.
    private func seekToPendingStartVerse() {
        guard let pending = pendingStartVerse, currentSurahMapping?.needsSetClass == false else { return }
        pendingStartVerse = nil
        // Repeat Studio makes its own start.
        guard !repeatStudio.isActive, isMainPlayerActive, !readerOwnsPlayback,
              pending.trackId == playbackState.currentTrack?.id
        else { return }
        isSeekingToStartVerse = true
        defer { isSeekingToStartVerse = false }
        seekToAyah(pending.ayah)
    }

    private func applyRustTimings(_ timings: [AyahTimingModel], surah: UInt16, seekToAyah: UInt16?) {
        let activeSurah = readerOwnsPlayback ? mushafState.currentSurah : playbackState.currentTrack?.surah
        guard activeSurah == surah else { return }
        let mapped = timings.map { timing in
            AyahTimestamp(
                surahNumber: timing.verseKey.surah,
                ayahNumber: timing.verseKey.ayah,
                timestampFromMs: timing.timestampFromMs,
                timestampToMs: timing.timestampToMs
            )
        }
        guard !mapped.isEmpty else { return }
        let didSeekForRepeatStudio = applySurahTimestamps(mapped, fromRustCache: true)
        // A start verse is the Quran player's; the reader may have taken over since.
        if !didSeekForRepeatStudio, !readerOwnsPlayback, let targetAyah = seekToAyah, targetAyah > 1 {
            isSeekingToStartVerse = true
            defer { isSeekingToStartVerse = false }
            self.seekToAyah(targetAyah, notify: false)
        }
    }

    public func syncPositionMs(_ ms: UInt64) {
        syncPositionMsInternal(ms, enforceRepeatSeekSettle: false, timestampsAlreadyUpdatedAtMs: nil)
    }

    func syncPositionMsInternal(
        _ ms: UInt64,
        enforceRepeatSeekSettle: Bool,
        timestampsAlreadyUpdatedAtMs: UInt64?
    ) {
        if activeChannel == .mushaf && mushafState.active {
            if let transition = try? engine.mushafPlayerTick(positionMs: ms) {
                if !transition.effects.isEmpty {
                    applyOwnedUnifiedTransition(transition)
                } else if !transition.notices.isEmpty
                    || self.activeChannel != transition.activeChannel
                    || self.activeTrackId != transition.playbackState.currentTrack?.id
                {
                    syncPublishedState(from: transition)
                } else {
                    // Hot 20 Hz Mushaf tick with no effects/track change: update only the leaf
                    // `timeClock` and equality-guarded discrete fields without firing full lock-screen
                    // context sync, sleep-timer FFI, or `onUnifiedStateChanged` cascades.
                    setPlaybackState(transition.playbackState, immediateClock: false)
                    if self.mushafState != transition.mushafState {
                        self.mushafState = transition.mushafState
                    }
                    if self.isInBasmalaIntro != transition.mushafState.inBasmalaIntro {
                        self.isInBasmalaIntro = transition.mushafState.inBasmalaIntro
                    }
                    if self.lockScreen != transition.lockScreen {
                        self.lockScreen = transition.lockScreen
                    }
                }
            }
            if timestampsAlreadyUpdatedAtMs != ms {
                updateActiveTimestamp(atMs: ms)
                updateActiveWordSegment(atMs: ms)
            }
            return
        }

        guard let source = playbackState.activeSource else { return }
        var effectiveDisplayMs = ms
        let unifiedTransition: UnifiedAudioTransition?
        if repeatStudio.isActive {
            let nowMs = UInt64(max(0, clockMsProvider()))
            unifiedTransition = try? engine.audioRepeatStudioTick(
                source: source,
                positionMs: ms,
                nowMs: nowMs,
                enforceSeekSettle: enforceRepeatSeekSettle
            )
        } else {
            unifiedTransition = try? engine.audioUnifiedSyncPositionMs(source: source, positionMs: ms)
        }

        if let unified = unifiedTransition {
            setPlaybackState(unified.playbackState, immediateClock: false)
            syncMiniPlayerMetadata(from: unified.playbackState)
            if self.capabilities != unified.capabilities {
                self.capabilities = unified.capabilities
            }
            if self.lockScreen != unified.lockScreen {
                self.lockScreen = unified.lockScreen
            }
            var executed: [AudioEffect] = []
            var sawExplicitAmbientEffect = false
            for fx in unified.effects {
                switch fx {
                case let .coordinator(audioEffect):
                    if case let .seekToMs(_, seekPosMs) = audioEffect {
                        effectiveDisplayMs = seekPosMs
                    }
                    if let done = executeOnBackend(audioEffect, playback: unified.playbackState) {
                        executed.append(done)
                    }
                case .pauseAllAmbient:
                    sawExplicitAmbientEffect = true
                    if !unified.micActive && ambientMixer.isMasterEnabled && !ambientMixer.isFadingOut {
                        ambientMixer.fadeOut(
                            durationMs: AmbientSoundsMixer.defaultFadeDurationMs,
                            disableAfter: false
                        )
                    }
                default:
                    break
                }
            }
            if self.lastEffects != executed {
                self.lastEffects = executed
            }
            if repeatStudio.isActive {
                if unified.playbackState.repeatMode != .ayahRange {
                    repeatStudio.isActive = false
                    pendingRepeatStudioInitialSeekSurah = nil
                } else if let studioSnap = try? engine.audioRepeatStudioSnapshot(), !studioSnap.active {
                    repeatStudio.isActive = false
                    pendingRepeatStudioInitialSeekSurah = nil
                }
            }
            // `MINOR-2`: Route primary pause transitions (such as `RepeatStudioAction::CompleteAndPause`)
            // through `ambientMixer.syncWithPrimaryPlayback` so `ambientMixer.pauseWithMain` is honored
            // (preserving `isMasterEnabled` & selection) and `previousPrimaryPlaying` stays accurate.
            if !sawExplicitAmbientEffect && !unified.micActive {
                let nowPrimaryPlaying = isPrimaryPlayingState(unified)
                let status = AudioPlaybackDecisions.ambientPrimaryStatus(
                    channel: unified.activeChannel,
                    status: unified.playbackState.status
                )
                let primaryEnded = status == .ended
                let primaryPaused = status == .paused
                if primaryEnded {
                    ambientMixer.syncWithPrimaryPlayback(isPrimaryPlaying: false, primaryDidEnd: true)
                    previousPrimaryPlaying = false
                } else if primaryPaused && previousPrimaryPlaying {
                    ambientMixer.syncWithPrimaryPlayback(isPrimaryPlaying: false, primaryDidEnd: false)
                    previousPrimaryPlaying = false
                } else if nowPrimaryPlaying && (!previousPrimaryPlaying || ambientMixer.isPausedWithMain) {
                    ambientMixer.syncWithPrimaryPlayback(isPrimaryPlaying: true, primaryDidEnd: false)
                    previousPrimaryPlaying = true
                }
            } else {
                previousPrimaryPlaying = false
            }
        } else {
            let effects = engine.audioSyncPositionMs(source: source, positionMs: ms)
            if self.lastEffects != effects {
                self.lastEffects = effects
            }
            let updated = engine.audioState()
            for effect in effects {
                _ = executeOnBackend(effect, playback: updated)
            }
            setPlaybackState(updated, immediateClock: false)
            syncMiniPlayerMetadata(from: updated)
        }
        if timestampsAlreadyUpdatedAtMs != effectiveDisplayMs {
            updateActiveTimestamp(atMs: effectiveDisplayMs)
            updateActiveWordSegment(atMs: effectiveDisplayMs)
        }
    }
}
