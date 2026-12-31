import BayaanCoreModels
import Foundation

extension BayaanAudioPlayer {
    // MARK: - Rust-Driven Mushaf Ayah-by-Ayah & Offline Cross-Surah Player

    /// Starts Rust's unified Mushaf ayah-by-ayah player (consulting local `timestamps_v5.db` /
    /// bundled `timestamps.db` BEFORE CDN `FetchTimestamps` and resolving non-Hafs rewayah numbering).
    @discardableResult
    public func startMushafPlayback(
        _ request: MushafPlaybackRequestModel,
        fromReader: Bool = true
    ) throws -> UnifiedAudioTransition {
        mushafStartedByReader = fromReader
        activeRewayatIdForTimings = request.rewayatId
        activeReciterRewayahNameForTimings = request.reciterRewayahName
        mushafReciterRewayahName = request.reciterRewayahName
        activeMushafReciterId = request.reciterId
            ?? resolveReciterIdFromCatalog(rewayatId: request.rewayatId, reciterName: request.reciterName)
        lastMushafErrorMessage = nil
        let transition = try engine.mushafPlayerStartM4(request)
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafNextVerse() throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerNextVerse()
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafPreviousVerse() throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerPreviousVerse()
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafPause() throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerPauseM4()
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafResume() throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerResumeM4()
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafStop() throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerStopM4()
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    /// The reader's speed only; the main player keeps the one saved for it.
    @discardableResult
    public func mushafSetRate(_ rate: Float) throws -> UnifiedAudioTransition {
        let clamped = BayaanPlaybackConstants.clampedRate(rate)
        let transition = try engine.mushafPlayerSetRate(clamped)
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafSetRepeatCounts(verseRepeat: UInt32, rangeRepeat: UInt32) throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerSetRepeatCounts(
            verseRepeat: verseRepeat,
            rangeRepeat: rangeRepeat
        )
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    /// A running session's range in verses of a rewayah, which can begin or end inside a Hafs verse.
    @discardableResult
    public func mushafSetRange(
        first: AudioUnitTargetModel,
        last: AudioUnitTargetModel
    ) throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerSetUnitRange(start: first, end: last)
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    @discardableResult
    public func mushafSetRange(
        start: VerseKey?,
        end: VerseKey?
    ) throws -> UnifiedAudioTransition {
        let transition = try engine.mushafPlayerSetRange(
            rangeStartSurah: start?.surah,
            rangeStartAyah: start?.ayah,
            rangeEndSurah: end?.surah,
            rangeEndAyah: end?.ayah
        )
        applyOwnedUnifiedTransition(transition)
        return transition
    }

    /// The reader switched the mushaf it shows: its session takes that mushaf's verse numbers at once,
    /// without moving. Main keeps the numbers of its own track.
    public func setDisplayedMushafRewayah(_ rewayah: RewayahId) {
        guard displayedMushafRewayah != rewayah else { return }
        displayedMushafRewayah = rewayah
        guard let transition = try? engine.mushafPlayerSetDisplayedRewayah(rewayah) else { return }
        applyOwnedUnifiedTransition(transition)
        // A mapping that still waits for the reciter's numbering is resolved again when the vote ends.
        guard readerOwnsPlayback, currentSurahMapping?.needsSetClass == false else { return }
        currentSurahMapping = nil
        currentMappedAyah = nil
        hydrateTimingsFromLocalRustCache(rewayatId: mushafState.rewayatId, surah: mushafState.currentSurah)
        updateActiveTimestamp(atMs: playbackState.positionMs)
        updateActiveWordSegment(atMs: playbackState.positionMs)
    }

    // MARK: - Structured Hisnul Muslim Adhkar Session Playback

    /// Starts a structured Adhkar session in Rust (including Play-All Next/Prev lock-screen controls
    /// and bundled `bayaan_data/audio/adhkar/*.mp3` resolution).
    @discardableResult
    public func startAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: [AdhkarItemSpecModel],
        startIndex: UInt32 = 0,
        autoPlay: Bool = true,
        startPositionMs: UInt64 = 0
    ) throws -> UnifiedAudioTransition {
        let resolvedItems = items.map { item -> AdhkarItemSpecModel in
            let bundled = BayaanAudioURLResolver.resolveBundledAdhkarURL(
                audioFileOrURL: item.track.url,
                bundledDataRoots: bundledDataRoots
            )
            let updatedTrack = AudioTrack(
                id: item.track.id,
                source: .adhkar,
                title: item.track.title,
                subtitle: item.track.subtitle,
                artist: item.track.artist,
                artworkUrl: item.track.artworkUrl,
                url: bundled?.absoluteString ?? item.track.url,
                durationMs: item.track.durationMs,
                surah: item.track.surah,
                ayah: item.track.ayah,
                localPath: bundled?.path ?? item.track.localPath,
                reciterId: item.track.reciterId,
                rewayahId: item.track.rewayahId
            )
            return AdhkarItemSpecModel(track: updatedTrack, repeatCount: item.repeatCount)
        }
        pendingInitialStartPositionMs = startPositionMs
        let transition = try engine.audioUnifiedStartAdhkarSession(
            categoryId: categoryId,
            categoryTitle: categoryTitle,
            items: resolvedItems,
            startIndex: startIndex,
            autoPlay: autoPlay
        )
        applyOwnedUnifiedTransition(transition)
        if startPositionMs > 0 {
            _ = try? engine.audioUnifiedSyncPositionMs(source: .adhkar, positionMs: startPositionMs)
            livePositionMs = startPositionMs
            timeClock.update(positionMs: startPositionMs, durationMs: effectiveDurationMs, immediate: true)
            pendingInitialStartPositionMs = 0
        }
        return transition
    }

    // MARK: - CarPlay & Rewayah Notice Controls

    public func setCarMode(_ enabled: Bool) {
        if let transition = try? engine.audioSetCarMode(enabled) {
            applyOwnedUnifiedTransition(transition)
        } else {
            carMode = enabled
            (backend as? any LockScreenContextAwareAudioBackend)?.updateLockScreenContext(
                carMode: enabled,
                adhkarTrackControls: adhkarTrackControls,
                repeatMode: playbackState.repeatMode
            )
        }
    }

    public func setCarAyahLabel(_ label: String?) {
        guard lastCarAyahLabel != label else { return }
        lastCarAyahLabel = label
        if let transition = try? engine.audioSetCarAyahLabel(label) {
            applyOwnedUnifiedTransition(transition)
        }
    }

    @discardableResult
    public func skipMushafVerseIfHeld(forward: Bool) -> Bool {
        guard let transition = (try? engine.audioSkipMushafVerseIfHeld(forward: forward)) ?? nil else {
            return false
        }
        applyOwnedUnifiedTransition(transition)
        return true
    }

    public func reportSavedRewayahFallback(from rewayah: RewayahId) {
        if let transition = try? engine.audioReportSavedRewayahFallback(fromRewayah: rewayah) {
            applyOwnedUnifiedTransition(transition)
        }
    }

    /// Surfaces a user-facing notice banner through `PlayerNoticesOverlayHost`
    /// (e.g. download failures initiated from FullPlayer options).
    /// Says why verse audio did not start.
    func reportMushafFailure(_ code: MushafPlaybackErrorCode) {
        lastMushafErrorMessage = code.rawValue
        guard !mushafStartedByReader else { return }
        let language = engine.currentLanguage()
        postNotice(AudioNoticeModel(
            kind: .mushafUntrackedSurah,
            preset: .error,
            title: BayaanLocalizedText.t(
                engine,
                "player:playback.failedTitle",
                language: language,
                en: "Couldn't play this recitation",
                ar: "تعذّر تشغيل هذه التلاوة"
            ),
            message: code.localizedMessage(engine: engine, language: language),
            // A second try that fails is a new notice.
            dedupeKey: "verse-audio|\(UUID().uuidString)"
        ))
    }

    public func postNotice(_ notice: AudioNoticeModel) {
        activeNotice = notice
        onNoticeEmitted?(notice)
    }

    public func dismissActiveNotice() {
        activeNotice = nil
    }

    public func dismissPlaybackFailure() {
        playbackFailureMessage = nil
    }

    /// Resolves a track's canonical display rewayah via Rust `ReciterCatalog` + `TimingNumberingService`
    /// WITHOUT feeding Arabic surah subtitles (e.g. `"الفاتحة"`) or opaque UUID/numeric catalog IDs
    /// as explicit rewayah names (eliminating false `"Showing in Hafs"` fallback toasts).
    public func resolvedRewayah(for track: AudioTrack?) -> ResolvedTrackRewayahModel {
        guard let track else {
            return engine.audioResolveTrackRewayah(
                rewayahName: nil,
                rawRewayahId: nil,
                hadExplicitRewayah: false
            )
        }
        let catalogName: String? = {
            if let rid = track.reciterId, !rid.isEmpty, let rw = track.rewayahId, !rw.isEmpty {
                return timingRewayahName(reciterId: rid, rewayahId: rw)
            }
            return nil
        }()
        let rememberedName: String? = track.rewayahId.flatMap {
            $0.isEmpty ? nil : engine.timingGetRememberedRewayah(rewayatId: $0)
        }
        let isUpload = track.id.hasPrefix("upload-")
        let explicitName = catalogName ?? rememberedName
        let rawId = track.rewayahId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let isOpaqueCatalogId: Bool = {
            guard let rawId, !rawId.isEmpty else { return false }
            if UUID(uuidString: rawId) != nil { return true }
            return rawId.allSatisfy(\.isNumber)
        }()
        let effectiveRawId: String? = (isOpaqueCatalogId && !isUpload) ? nil : (rawId?.isEmpty == true ? nil : rawId)
        let hadExplicit = (explicitName?.isEmpty == false) || (effectiveRawId != nil)
        return engine.audioResolveTrackRewayah(
            rewayahName: explicitName,
            rawRewayahId: effectiveRawId,
            hadExplicitRewayah: hadExplicit
        )
    }

    func resolveCatalogRewayahDisplayName(reciterId: String, rewayahId: String) -> String? {
        guard !reciterId.isEmpty, !rewayahId.isEmpty else { return nil }
        if let reciter = try? engine.reciter(id: reciterId),
           let stream = reciter.rewayat.first(where: { $0.id == rewayahId }),
           !stream.displayName.isEmpty {
            return stream.displayName
        }
        return nil
    }

    /// The catalogue's own name (`rewayat.name` in RN); Rust does not know every display name.
    func timingRewayahName(reciterId: String, rewayahId: String) -> String? {
        guard !reciterId.isEmpty, !rewayahId.isEmpty,
              let reciter = try? engine.reciter(id: reciterId),
              let stream = reciter.rewayat.first(where: { $0.id == rewayahId }),
              !stream.rawName.isEmpty
        else { return nil }
        return stream.rawName
    }

    func resolveReciterRewayahNameForTimings(
        explicit: String?,
        rewayahId: String
    ) -> String? {
        // The catalogue comes first: screens pass the label they show, which Rust may not know.
        if let track = playbackState.currentTrack,
           track.rewayahId == rewayahId,
           let reciterId = track.reciterId,
           let catalogName = timingRewayahName(reciterId: reciterId, rewayahId: rewayahId)
        {
            return catalogName
        }
        if let explicit, !explicit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return explicit
        }
        if !rewayahId.isEmpty,
           let remembered = engine.timingGetRememberedRewayah(rewayatId: rewayahId),
           !remembered.isEmpty
        {
            return remembered
        }
        return nil
    }
}
