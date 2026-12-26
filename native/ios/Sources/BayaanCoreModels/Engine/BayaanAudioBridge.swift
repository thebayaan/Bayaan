import Foundation

/// Extended M4 live Rust audio, `TimingNumberingService`, offline `timestamps_v5.db` cache,
/// queue/shuffle/repeat, sleep timer, Adhkar session, CarPlay, and notice bridge.
///
/// Implemented directly on `UniFfiBayaanEngine` in `BayaanRustBridge/UniFfiBayaanEngine.swift`
/// (and on `#if DEBUG PreviewBayaanEngine`) with zero silent protocol fallback defaults.
public protocol BayaanAudioBridge: AnyObject, Sendable {
    // Full M4 Unified Audio Operations
    func m4SetMicActive(_ active: Bool) throws -> UnifiedAudioTransition
    func m4AudioUnifiedSnapshot() throws -> UnifiedAudioTransition
    func m4AudioUnifiedDispatch(command: PlayerCommand) throws -> UnifiedAudioTransition
    func m4AudioUnifiedLoadQueue(
        source: AudioSourceKind,
        tracks: [AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition
    func m4AudioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: [AdhkarItemSpecModel],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition
    func m4AudioUnifiedSyncPositionMs(
        source: AudioSourceKind,
        positionMs: UInt64
    ) throws -> UnifiedAudioTransition
    func m4AudioUnifiedOnTrackReady(
        source: AudioSourceKind,
        durationMs: UInt64
    ) throws -> UnifiedAudioTransition
    func m4AudioUnifiedOnTrackEnded(source: AudioSourceKind) throws -> UnifiedAudioTransition
    func m4AudioUnifiedOnLoadFailed(
        source: AudioSourceKind,
        errorMessage: String
    ) throws -> UnifiedAudioTransition
    func m4AudioUnifiedOnBuffering(
        source: AudioSourceKind,
        buffering: Bool
    ) throws -> UnifiedAudioTransition
    func m4AudioUnifiedOnExternalPause(source: AudioSourceKind) throws -> UnifiedAudioTransition
    func m4AudioSetAmbient(
        soundId: AmbientSoundKind,
        volume: Float,
        enabled: Bool
    ) throws -> UnifiedAudioTransition
    func m4AudioStopAllAmbient() throws -> UnifiedAudioTransition
    func m4AudioSetSleepTimer(mode: SleepTimerModeModel?) throws -> UnifiedAudioTransition
    func m4AudioOnSleepTimerTick(elapsedMs: UInt64) throws -> UnifiedAudioTransition
    func m4AudioOnWordEnded() throws -> UnifiedAudioTransition

    // Queue, Shuffle, Repeat & Verse Repeat Range
    func m4AudioQueueSnapshot(source: AudioSourceKind) throws -> AudioQueueSnapshotModel
    func m4AudioQueuePlayNext(source: AudioSourceKind, track: AudioTrack) throws -> UnifiedAudioTransition
    func m4AudioQueueAdd(source: AudioSourceKind, tracks: [AudioTrack]) throws -> UnifiedAudioTransition
    func m4AudioQueueRemove(source: AudioSourceKind, index: UInt32) throws -> UnifiedAudioTransition
    func m4AudioQueueReorder(
        source: AudioSourceKind,
        fromIndex: UInt32,
        toIndex: UInt32
    ) throws -> UnifiedAudioTransition
    func m4AudioQueueJumpTo(
        source: AudioSourceKind,
        index: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition
    func m4AudioQueueClear(source: AudioSourceKind) throws -> UnifiedAudioTransition
    func m4AudioQueueClearUpNext(source: AudioSourceKind) throws -> UnifiedAudioTransition
    func m4AudioQueueShuffle(source: AudioSourceKind, seed: UInt64) throws -> UnifiedAudioTransition
    func m4AudioQueueUnshuffle(source: AudioSourceKind) throws -> UnifiedAudioTransition
    func m4AudioQueueShuffleUpNext(source: AudioSourceKind, seed: UInt64) throws -> UnifiedAudioTransition
    func m4AudioCycleRepeatMode() throws -> UnifiedAudioTransition
    func m4AudioSetVerseRepeatRange(
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remainingRepeats: UInt32
    ) throws -> UnifiedAudioTransition
    func m4AudioRepeatStudioStart(_ request: RepeatStudioRequestModel) throws -> UnifiedAudioTransition
    func m4AudioRepeatStudioSetTimings(
        surah: UInt16,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: [RawAyahTimingModel]
    ) throws -> RepeatStudioSnapshotModel
    func m4AudioRepeatStudioStop() throws -> UnifiedAudioTransition
    func m4AudioRepeatStudioSnapshot() throws -> RepeatStudioSnapshotModel
    func m4AudioRepeatStudioTick(
        source: AudioSourceKind,
        positionMs: UInt64,
        nowMs: UInt64?,
        enforceSeekSettle: Bool
    ) throws -> UnifiedAudioTransition

    // Mushaf Ayah-by-Ayah & Offline Cross-Surah Player
    func m4MushafPlayerStart(_ request: MushafPlaybackRequestModel) throws -> UnifiedAudioTransition
    func m4MushafPlayerProvideTimestampsJson(
        rewayatId: String,
        surah: UInt16,
        json: String
    ) throws -> UnifiedAudioTransition
    /// Call when the timestamp download failed, to play the timings stored on the device,
    /// stale or not. Nil and unchanged when there are none or the player no longer waits for
    /// them: report the failure then.
    func mushafPlayerProvideCachedTimestamps(
        rewayatId: String,
        surah: UInt16
    ) throws -> UnifiedAudioTransition?

    func m4MushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Bool
    ) throws -> UnifiedAudioTransition
    func m4MushafPlayerSetRepeatCounts(
        verseRepeat: UInt32,
        rangeRepeat: UInt32
    ) throws -> UnifiedAudioTransition
    func m4MushafPlayerSetRange(
        rangeStartSurah: UInt16?,
        rangeStartAyah: UInt16?,
        rangeEndSurah: UInt16?,
        rangeEndAyah: UInt16?
    ) throws -> UnifiedAudioTransition
    /// As `m4MushafPlayerSetRange`, for verses of a rewayah, which can be a part of a Hafs verse.
    /// The same verse at both ends repeats only that verse.
    func mushafPlayerSetUnitRange(
        start: AudioUnitTargetModel,
        end: AudioUnitTargetModel
    ) throws -> UnifiedAudioTransition
    func m4MushafPlayerOnLoadFailed(errorMessage: String) throws -> UnifiedAudioTransition
    func m4MushafPlayerTick(positionMs: UInt64) throws -> UnifiedAudioTransition
    func m4MushafPlayerNextVerse() throws -> UnifiedAudioTransition
    func m4MushafPlayerPreviousVerse() throws -> UnifiedAudioTransition
    func m4MushafPlayerOnSurahEnded() throws -> UnifiedAudioTransition
    func m4MushafPlayerSetRate(_ rate: Float) throws -> UnifiedAudioTransition
    /// The mushaf player's own speed, which is separate from the main player's and not saved across launches.
    func mushafPlayerRate() throws -> Float
    /// Follows a switch of the shown mushaf: verse labels, repeats and the lock screen use its numbering.
    /// Playback does not move.
    func mushafPlayerSetDisplayedRewayah(_ rewayah: RewayahId) throws -> UnifiedAudioTransition
    func m4MushafPlayerPause() throws -> UnifiedAudioTransition
    func m4MushafPlayerResume() throws -> UnifiedAudioTransition
    func m4MushafPlayerStop() throws -> UnifiedAudioTransition

    // Offline `timestamps_v5.db` Cache & `TimingNumberingService`
    func m4ConfigureTimestampsCacheDb(dbPath: String) throws
    func m4TimestampsCacheSurahJson(
        rewayatId: String,
        surah: UInt16,
        json: String,
        source: String
    ) throws -> UInt32
    func m4TimestampsIsSurahCachedLocally(rewayatId: String, surah: UInt16) -> Bool
    func m4TimestampsLocalSurahStatus(rewayatId: String, surah: UInt16) -> LocalTimestampsStatusModel
    func m4TimestampsRawForSurah(rewayatId: String, surah: UInt16) throws -> [RawAyahTimingModel]
    func m4TimingMapHafsToRewayah(
        rewayah: RewayahId,
        surah: UInt16,
        timings: [AyahTimingModel]
    ) throws -> SurahTimingMappingModel
    func m4TimingResolveSurahNumbering(
        rewayatId: String,
        surah: UInt16,
        timingsJson: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> SurahTimingMappingModel
    func m4TimingResolveLocalSurahNumbering(
        rewayatId: String,
        surah: UInt16,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> SurahTimingMappingModel?
    func m4TimingLookupAyahAtPosition(
        rewayatId: String,
        surah: UInt16,
        positionMs: UInt64,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> MappedAyahTimingModel?
    func m4TimingTrackPositionCached(
        rewayatId: String,
        surah: UInt16,
        positionMs: UInt64,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> TrackedPositionResultModel
    func m4TimingLookupWordAtPosition(
        segments: [WordTimingSegmentModel],
        positionMs: UInt64
    ) -> WordTimingSegmentModel?
    func m4TimingIsInBasmalaIntro(
        surah: UInt16,
        timings: [RawAyahTimingModel],
        positionMs: UInt64
    ) -> Bool
    func m4TimingStartEntryForHafsAyah(
        rewayatId: String,
        surah: UInt16,
        hafsAyah: UInt16,
        reciterRewayahName: String?
    ) throws -> RawAyahTimingModel?
    func m4TimingEntryRangeForHafsAyah(
        rewayatId: String,
        surah: UInt16,
        hafsAyah: UInt16,
        reciterRewayahName: String?
    ) throws -> EntryAyahRangeModel?
    func m4TimingDiscriminatingSampleSurahs(rewayah: RewayahId) -> [UInt16]
    func m4TimingMissingSampleSurahs(rewayatId: String, reciterRewayahName: String?) -> [UInt16]
    func m4TimingCompleteSetVote(
        rewayatId: String,
        reciterRewayahName: String?,
        timedOut: Bool
    ) throws -> TimingSetClassKind
    func m4TimingRememberRewayah(rewayatId: String, rewayahName: String) throws -> String?
    func m4TimingGetRememberedRewayah(rewayatId: String) -> String?
    func m4TimingKnownSetClass(
        rewayatId: String,
        reciterRewayahName: String?
    ) -> TimingSetClassKind?

    // CarPlay, Presets, Sleep Timer Highlight & Rewayah Notices
    func m4AudioSetCarMode(_ enabled: Bool) throws -> UnifiedAudioTransition
    func m4AudioSetCarAyahLabel(_ label: String?) throws -> UnifiedAudioTransition
    func m4AudioSkipMushafVerseIfHeld(forward: Bool) throws -> UnifiedAudioTransition?
    func m4AudioPlaybackSpeedPresets() -> PlaybackSpeedPresetsModel
    func m4AudioSleepTimerPresets() -> SleepTimerPresetsModel
    func m4AudioSelectedSleepTimerOption() throws -> String?
    func m4AudioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Bool
    ) -> ResolvedTrackRewayahModel
    func m4AudioReportSavedRewayahFallback(fromRewayah: RewayahId) throws -> UnifiedAudioTransition

    // Non-Hafs Rewayah Verse Units & Surah Reading Projection for Follow-Along `PlayerQuranView`
    func m4RewayahVerseUnitsForSurah(rewayah: RewayahId, surah: UInt16) throws -> [VerseUnitModel]
    func m4PlayerRewayahSurahVerses(rewayah: RewayahId, surah: UInt16) throws -> [PlayerRewayahVerseModel]
}
