import BayaanCoreModels
import Foundation

extension BayaanAudioPlayer {
    // MARK: - Follow-Along & Verse A-B Repeat Studio

    public func setTimestamps(_ timestamps: [AyahTimestamp]) {
        activeSurahCachedInRust = false
        if currentSurahMapping != nil { currentSurahMapping = nil }
        if !currentRawTimings.isEmpty { currentRawTimings = [] }
        applySurahTimestamps(timestamps, fromRustCache: false)
    }

    @discardableResult
    func applySurahTimestamps(_ timestamps: [AyahTimestamp], fromRustCache: Bool) -> Bool {
        if fromRustCache {
            activeSurahCachedInRust = true
        }
        loadedTimingsRewayatId = fromRustCache ? activeRewayatIdForTimings : playbackState.currentTrack?.rewayahId
        let sorted = timestamps.sorted { $0.ayahNumber < $1.ayahNumber }
        if currentSurahTimestamps != sorted {
            currentSurahTimestamps = sorted
        }
        var didEmitRepeatStudioSeek = false
        if let surah = sorted.first?.surahNumber {
            didEmitRepeatStudioSeek = syncRepeatStudioTimingsToRust(surah: surah)
        }
        updateActiveTimestamp(atMs: playbackState.positionMs)
        return didEmitRepeatStudioSeek
    }

    private func currentRawTimingsForRepeatStudio(surah: UInt16) -> [RawAyahTimingModel] {
        let matchingRaw = currentRawTimings.filter { $0.surah == 0 || $0.surah == surah }
        if !matchingRaw.isEmpty {
            return matchingRaw
        }
        return currentSurahTimestamps
            .filter { $0.surahNumber == surah }
            .map {
                RawAyahTimingModel(
                    surah: $0.surahNumber,
                    ayah: $0.ayahNumber,
                    timestampFromMs: $0.timestampFromMs,
                    timestampToMs: $0.timestampToMs
                )
            }
    }

    @discardableResult
    func syncRepeatStudioTimingsToRust(surah: UInt16) -> Bool {
        guard repeatStudio.isActive,
              !readerOwnsPlayback,
              repeatStudio.surahNumber == surah
        else { return false }
        let rawTimings = currentRawTimingsForRepeatStudio(surah: surah)
        guard !rawTimings.isEmpty else { return false }
        _ = try? engine.audioRepeatStudioSetTimings(
            surah: surah,
            rewayatId: activeSurahCachedInRust ? activeRewayatIdForTimings : nil,
            reciterRewayahName: activeReciterRewayahNameForTimings,
            rawTimings: rawTimings
        )
        // `MAJOR-4`: When Repeat Studio started on an uncached surah with `fromAyah > 1`,
        // immediately consume Rust's deferred initial seek (`pending_initial_seek`) once
        // usable timestamps arrive so playback jumps to `fromAyah` instead of playing from ayah 1.
        guard pendingRepeatStudioInitialSeekSurah == surah,
              currentSurahMapping?.mode != .disabled,
              let source = playbackState.activeSource
        else { return false }

        let nowMs = UInt64(max(0, clockMsProvider()))
        guard let tickTransition = try? engine.audioRepeatStudioTick(
            source: source,
            positionMs: playbackState.positionMs,
            nowMs: nowMs,
            enforceSeekSettle: true
        ) else { return false }

        var executed: [AudioEffect] = []
        var emittedSeekPosMs: UInt64?
        for fx in tickTransition.effects {
            if case let .coordinator(audioEffect) = fx {
                if case let .seekToMs(_, posMs) = audioEffect {
                    emittedSeekPosMs = posMs
                }
                if let done = executeOnBackend(audioEffect, playback: tickTransition.playbackState) {
                    executed.append(done)
                }
            }
        }
        pendingRepeatStudioInitialSeekSurah = nil
        if let seekPosMs = emittedSeekPosMs {
            setPlaybackState(tickTransition.playbackState, immediateClock: true)
            syncMiniPlayerMetadata(from: tickTransition.playbackState)
            if self.capabilities != tickTransition.capabilities {
                self.capabilities = tickTransition.capabilities
            }
            if self.lockScreen != tickTransition.lockScreen {
                self.lockScreen = tickTransition.lockScreen
            }
            if self.lastEffects != executed {
                self.lastEffects = executed
            }
            updateActiveTimestamp(atMs: seekPosMs)
            return true
        }
        return false
    }

    /// Seeks directly to a displayed rewayah verse unit (`unitKey`, e.g. Warsh `"1:7"` or
    /// Bazzi `"112:4"`) via Rust's `TimingNumberingService` mapping so tapping the second half
    /// of a split non-Hafs verse seeks to that segment instead of jumping back to the first half
    /// (`MINOR-4`). Falls back cleanly to `seekToAyah(fallbackHafsAyah)` when unavailable.
    public func seekToRewayahUnit(
        _ unitKey: String,
        rewayah: RewayahId,
        fallbackHafsAyah: UInt16
    ) {
        guard !readerOwnsPlayback else { return }
        guard rewayah != .hafs,
              let surah = playbackState.currentTrack?.surah
        else {
            seekToAyah(fallbackHafsAyah)
            return
        }

        let resolvedMapping: SurahTimingMappingModel? = {
            if let rewayatId = activeRewayatIdForTimings,
               let local = (try? engine.timingResolveLocalSurahNumbering(
                   rewayatId: rewayatId,
                   surah: surah,
                   reciterRewayahName: activeReciterRewayahNameForTimings,
                   mushafRewayah: rewayah
               )) ?? nil {
                return local
            }
            if let current = currentSurahMapping, current.surah == surah {
                return current
            }
            return nil
        }()

        if let mapping = resolvedMapping, mapping.mode != .disabled {
            let matchedEntry: MappedAyahTimingModel? =
                mapping.entries.first(where: { $0.unitKeys.contains(unitKey) })
                ?? (mapping.mode == .riwayah
                    ? mapping.entries.first(where: { $0.reciterVerseKey == unitKey })
                    : nil)
            if let hit = matchedEntry {
                currentMappedAyah = hit
                let ts = AyahTimestamp(
                    surahNumber: hit.surah,
                    ayahNumber: hit.primaryHafsAyah,
                    timestampFromMs: hit.timestampFromMs,
                    timestampToMs: hit.timestampToMs
                )
                currentAyahTimestamp = ts
                seekOwnTrack(toMs: hit.timestampFromMs)
                return
            }
        }
        seekToAyah(fallbackHafsAyah)
    }

    /// Moves to where Hafs verse `ayah` is recited, or says why it cannot (`getPlayFromHereTarget` in
    /// `timestampUtils.ts`). It never moves to another verse instead.
    public func seekToAyah(_ ayah: UInt16, notify: Bool = true) {
        guard !readerOwnsPlayback else { return }
        let numbering = currentSurahMapping?.mode
        if numbering != .disabled {
            if let surah = playbackState.currentTrack?.surah,
               let rewayatId = activeRewayatIdForTimings,
               let startEntry = (try? engine.timingStartEntryForHafsAyah(
                   rewayatId: rewayatId,
                   surah: surah,
                   hafsAyah: ayah,
                   reciterRewayahName: activeReciterRewayahNameForTimings
               )) ?? nil {
                if let hit = currentSurahTimestamps.first(where: { $0.ayahNumber == startEntry.ayah }) {
                    currentAyahTimestamp = hit
                }
                seekOwnTrack(toMs: startEntry.timestampFromMs)
                return
            }
            // Entry numbers are Hafs verses only for Hafs-numbered and caller-supplied timings.
            if numbering == .hafs || (numbering == nil && currentRawTimings.isEmpty),
               let ts = currentSurahTimestamps.first(where: { $0.ayahNumber == ayah }) {
                currentAyahTimestamp = ts
                seekOwnTrack(toMs: ts.timestampFromMs)
                return
            }
        }
        if notify {
            postVerseStartUnavailableNotice()
            retryFailedTimestampsIfNeeded()
        }
    }

    private func postVerseStartUnavailableNotice() {
        guard let track = playbackState.currentTrack, let surah = track.surah else { return }
        let language = engine.currentLanguage()
        func text(_ key: String, _ en: String, _ ar: String) -> String {
            BayaanLocalizedText.t(engine, key, language: language, en: en, ar: ar)
        }
        let isPending = currentSurahMapping?.needsSetClass == true
            || (currentSurahTimestamps.isEmpty && timestampsTask != nil)
        let title = isPending
            ? text("native:playFromHere.preparing", "Preparing verse timing", "جارٍ تجهيز توقيت الآيات")
            : text("native:playFromHere.unavailable", "Can't start at this verse", "تعذّر البدء من هذه الآية")
        let message: String = if isPending {
            text("reader:verseUnits.tryAgainShortly", "Try again in a moment.", "حاول مرة أخرى بعد قليل.")
        } else if currentSurahMapping?.mode == .disabled || !currentSurahTimestamps.isEmpty {
            text(
                "native:playFromHere.unmatched",
                "This reciter's timings for this surah can't be matched to its verses.",
                "لا يمكن مطابقة توقيت هذا القارئ لهذه السورة مع آياتها."
            )
        } else if failedTimestampsRequest != nil,
                  catalogueHasTimings(reciterId: track.reciterId, rewayatId: track.rewayahId, surah: surah) {
            text(
                "reader:playback.timestampsLoadFailed",
                "Couldn't load the verse timings. Check your internet connection and try again.",
                "تعذّر تحميل توقيت الآيات. يُرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى."
            )
        } else {
            text(
                "native:playFromHere.noTiming",
                "This reciter has no verse timing for this surah.",
                "لا يتوفر توقيت لآيات هذه السورة لدى هذا القارئ."
            )
        }
        postNotice(AudioNoticeModel(
            kind: .mushafUntrackedSurah,
            preset: isPending ? AudioNoticePresetKind.none : .error,
            title: title,
            message: message,
            surah: surah,
            // A repeated tap is a new notice, with its full time on screen.
            dedupeKey: "play-from-here|\(UUID().uuidString)"
        ))
    }

    /// `false` only when the catalogue says the reciter has no timing for the surah.
    func catalogueHasTimings(reciterId: String?, rewayatId: String?, surah: UInt16) -> Bool {
        guard let reciterId,
              let stream = (try? engine.reciter(id: reciterId))?.rewayat.first(where: { $0.id == rewayatId })
        else { return true }
        return stream.hasTimestamps
            && (stream.timestampsSurahList.isEmpty || stream.timestampsSurahList.contains(surah))
    }

    /// Atomically applies `config` to `repeatStudio` and delegates all loop/range/settle
    /// evaluation to Rust (`MushafPlaybackController` or `RepeatStudioController`) so stale
    /// loop counters never leak and iOS/Android share identical split-verse & settle semantics.
    public func configureRepeatStudio(_ config: VerseRepeatStudioConfig) {
        configureRepeatStudio(config, seekToStart: false)
    }

    private func configureRepeatStudio(_ config: VerseRepeatStudioConfig, seekToStart: Bool) {
        var resolved = config
        resolved.clampRange()
        repeatStudio = resolved
        if resolved.isActive {
            if readerOwnsPlayback {
                if let first = resolved.startUnit, let last = resolved.endUnit {
                    _ = try? mushafSetRange(first: first, last: last)
                } else {
                    _ = try? mushafSetRange(
                        start: VerseKey(surah: resolved.surahNumber, ayah: resolved.fromAyah),
                        end: VerseKey(surah: resolved.surahNumber, ayah: resolved.toAyah)
                    )
                }
                _ = try? mushafSetRepeatCounts(
                    verseRepeat: UInt32(resolved.verseRepeatCount),
                    rangeRepeat: UInt32(resolved.rangeRepeatCount)
                )
            } else {
                let targetSource: AudioSourceKind = (playbackState.activeSource == .mushaf) ? .mushaf : .main
                let req = RepeatStudioRequestModel(
                    source: targetSource,
                    surah: resolved.surahNumber,
                    fromAyah: resolved.fromAyah,
                    toAyah: resolved.toAyah,
                    verseRepeatCount: UInt32(resolved.verseRepeatCount),
                    rangeRepeatCount: UInt32(resolved.rangeRepeatCount),
                    rewayatId: activeSurahCachedInRust
                        ? activeRewayatIdForTimings
                        : playbackState.currentTrack?.rewayahId,
                    reciterRewayahName: activeReciterRewayahNameForTimings,
                    // Without units the range is in Hafs verses, so Main must loop whole Hafs verses.
                    mushafRewayah: targetSource == .main ? .hafs : displayedMushafRewayah,
                    rawTimings: currentRawTimingsForRepeatStudio(surah: resolved.surahNumber),
                    seekToStart: seekToStart,
                    rangeStartUnit: resolved.startUnit,
                    rangeEndUnit: resolved.endUnit
                )
                if let transition = try? engine.audioRepeatStudioStart(req) {
                    applyOwnedUnifiedTransition(transition)
                    var emittedInitialSeek = false
                    if seekToStart {
                        for fx in transition.effects {
                            if case let .coordinator(effect: .seekToMs(_, posMs)) = fx {
                                emittedInitialSeek = true
                                updateActiveTimestamp(atMs: posMs)
                            }
                        }
                    }
                    pendingRepeatStudioInitialSeekSurah = (seekToStart && resolved.fromAyah > 1 && !emittedInitialSeek)
                        ? resolved.surahNumber
                        : nil
                } else {
                    pendingRepeatStudioInitialSeekSurah = nil
                    dispatch(.setRepeatMode(mode: .ayahRange))
                }
            }
        } else {
            pendingRepeatStudioInitialSeekSurah = nil
            if readerOwnsPlayback {
                _ = try? mushafSetRange(start: nil, end: nil)
                _ = try? mushafSetRepeatCounts(verseRepeat: 1, rangeRepeat: 1)
            } else if let transition = try? engine.audioRepeatStudioStop() {
                applyOwnedUnifiedTransition(transition)
            }
        }
    }

    public func startVerseRepeatStudio(_ config: VerseRepeatStudioConfig) {
        var resolved = config
        resolved.clampRange()
        resolved.isActive = true

        // 1. Ensure the target surah is loaded FIRST (preserving active reciter/rewayah when
        //    already playing) so `loadQueue` NEVER resets the repeat range/rate configured below.
        if !readerOwnsPlayback,
           playbackState.currentTrack?.surah != resolved.surahNumber,
           let surahMeta = try? engine.surah(number: resolved.surahNumber) {
            let cur = playbackState.currentTrack
            let preferred = resolvePreferredReciter(
                explicitReciterId: cur?.reciterId,
                forSurah: resolved.surahNumber,
                preferTimestamps: true
            )
            let rid = cur?.reciterId ?? preferred.reciterId
            let rname = (cur?.artist.isEmpty == false ? cur?.artist : nil) ?? preferred.reciterName
            let rwId = cur?.rewayahId ?? preferred.rewayahId
            let serverUrl: String = {
                if let rec = try? engine.reciter(id: rid),
                   let stream = rec.rewayat.first(where: { $0.id == rwId }),
                   !stream.serverUrl.isEmpty {
                    return stream.serverUrl
                }
                return preferred.audioBaseUrl
            }()
            let isCachedLocally = engine.timestampsIsSurahCachedLocally(
                rewayatId: rwId,
                surah: resolved.surahNumber
            )
            playSurah(
                surahMeta,
                reciterId: rid,
                reciterName: rname,
                rewayahId: rwId,
                audioBaseUrl: serverUrl,
                seekToAyah: (!isCachedLocally && resolved.fromAyah > 1) ? resolved.fromAyah : nil
            )
        }

        // 2. Delegate A-B repeat startup, split-verse bounds, 2,000 ms settle window, and
        //    initial start seek atomically to Rust `RepeatStudioController`.
        configureRepeatStudio(resolved, seekToStart: true)
        if readerOwnsPlayback {
            _ = try? mushafSetRate(repeatStudio.rate)
        } else {
            setPlaybackRate(repeatStudio.rate)
        }

        // Start means play (`VerseActionsSheet.tsx`), also when the surah was loaded paused or had ended.
        if readerOwnsPlayback {
            if mushafState.paused {
                _ = try? mushafResume()
            }
        } else if playbackState.status == .paused || playbackState.status == .ended {
            dispatch(.play)
        }
    }

    public func stopVerseRepeatStudio() {
        repeatStudio.isActive = false
        pendingRepeatStudioInitialSeekSurah = nil
        if readerOwnsPlayback {
            _ = try? mushafSetRange(start: nil, end: nil)
            _ = try? mushafSetRepeatCounts(verseRepeat: 1, rangeRepeat: 1)
            if playbackState.repeatMode == .ayahRange {
                dispatch(.setRepeatMode(mode: .off))
            }
        } else if let transition = try? engine.audioRepeatStudioStop() {
            applyOwnedUnifiedTransition(transition)
        } else if playbackState.repeatMode == .ayahRange {
            dispatch(.setRepeatMode(mode: .off))
        }
    }
}
