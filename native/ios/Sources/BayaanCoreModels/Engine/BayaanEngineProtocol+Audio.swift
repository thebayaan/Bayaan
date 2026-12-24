import Foundation

public extension BayaanEngineProtocol {
    // Zero silent fallback defaults: `BayaanEngineProtocol` inherits `BayaanAudioBridge`,
    // so every call forwards directly to the concrete Rust implementation (`UniFfiBayaanEngine`).

    func setMicActiveM4(_ active: Bool) throws -> UnifiedAudioTransition {
        try m4SetMicActive(active)
    }

    func audioUnifiedSnapshotM4() throws -> UnifiedAudioTransition {
        try m4AudioUnifiedSnapshot()
    }

    func audioUnifiedDispatchM4(command: PlayerCommand) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedDispatch(command: command)
    }

    func audioUnifiedLoadQueueM4(
        source: AudioSourceKind,
        tracks: [AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedLoadQueue(source: source, tracks: tracks, startIndex: startIndex, autoPlay: autoPlay)
    }

    func audioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: [AdhkarItemSpecModel],
        startIndex: UInt32 = 0,
        autoPlay: Bool = true
    ) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedStartAdhkarSession(
            categoryId: categoryId,
            categoryTitle: categoryTitle,
            items: items,
            startIndex: startIndex,
            autoPlay: autoPlay
        )
    }

    func audioUnifiedSyncPositionMs(
        source: AudioSourceKind,
        positionMs: UInt64
    ) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedSyncPositionMs(source: source, positionMs: positionMs)
    }

    func audioUnifiedOnTrackReady(
        source: AudioSourceKind,
        durationMs: UInt64
    ) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedOnTrackReady(source: source, durationMs: durationMs)
    }

    func audioUnifiedOnTrackEnded(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedOnTrackEnded(source: source)
    }

    func audioUnifiedOnLoadFailed(
        source: AudioSourceKind,
        errorMessage: String
    ) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedOnLoadFailed(source: source, errorMessage: errorMessage)
    }

    func audioUnifiedOnBuffering(
        source: AudioSourceKind,
        buffering: Bool
    ) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedOnBuffering(source: source, buffering: buffering)
    }

    func audioUnifiedOnExternalPause(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedOnExternalPause(source: source)
    }

    func audioSetAmbientM4(
        soundId: AmbientSoundKind,
        volume: Float,
        enabled: Bool
    ) throws -> UnifiedAudioTransition {
        try m4AudioSetAmbient(soundId: soundId, volume: volume, enabled: enabled)
    }

    func audioStopAllAmbientM4() throws -> UnifiedAudioTransition {
        try m4AudioStopAllAmbient()
    }

    func audioSetSleepTimerM4(mode: SleepTimerModeModel?) throws -> UnifiedAudioTransition {
        try m4AudioSetSleepTimer(mode: mode)
    }

    func audioOnSleepTimerTick(elapsedMs: UInt64) throws -> UnifiedAudioTransition {
        try m4AudioOnSleepTimerTick(elapsedMs: elapsedMs)
    }

    func audioOnWordEnded() throws -> UnifiedAudioTransition {
        try m4AudioOnWordEnded()
    }

    func audioQueueSnapshot(source: AudioSourceKind) throws -> AudioQueueSnapshotModel {
        try m4AudioQueueSnapshot(source: source)
    }

    func audioQueuePlayNext(source: AudioSourceKind, track: AudioTrack) throws -> UnifiedAudioTransition {
        try m4AudioQueuePlayNext(source: source, track: track)
    }

    func audioQueueAdd(source: AudioSourceKind, tracks: [AudioTrack]) throws -> UnifiedAudioTransition {
        try m4AudioQueueAdd(source: source, tracks: tracks)
    }

    func audioQueueRemove(source: AudioSourceKind, index: UInt32) throws -> UnifiedAudioTransition {
        try m4AudioQueueRemove(source: source, index: index)
    }

    func audioQueueReorder(
        source: AudioSourceKind,
        fromIndex: UInt32,
        toIndex: UInt32
    ) throws -> UnifiedAudioTransition {
        try m4AudioQueueReorder(source: source, fromIndex: fromIndex, toIndex: toIndex)
    }

    func audioQueueJumpTo(
        source: AudioSourceKind,
        index: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition {
        try m4AudioQueueJumpTo(source: source, index: index, autoPlay: autoPlay)
    }

    func audioQueueClear(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        try m4AudioQueueClear(source: source)
    }

    func audioQueueClearUpNext(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        try m4AudioQueueClearUpNext(source: source)
    }

    func audioQueueShuffle(source: AudioSourceKind, seed: UInt64) throws -> UnifiedAudioTransition {
        try m4AudioQueueShuffle(source: source, seed: seed)
    }

    func audioQueueUnshuffle(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        try m4AudioQueueUnshuffle(source: source)
    }

    func audioQueueShuffleUpNext(source: AudioSourceKind, seed: UInt64) throws -> UnifiedAudioTransition {
        try m4AudioQueueShuffleUpNext(source: source, seed: seed)
    }

    func audioCycleRepeatMode() throws -> UnifiedAudioTransition {
        try m4AudioCycleRepeatMode()
    }

    func audioSetVerseRepeatRange(
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remainingRepeats: UInt32
    ) throws -> UnifiedAudioTransition {
        try m4AudioSetVerseRepeatRange(source: source, start: start, end: end, remainingRepeats: remainingRepeats)
    }

    func audioRepeatStudioStart(_ request: RepeatStudioRequestModel) throws -> UnifiedAudioTransition {
        try m4AudioRepeatStudioStart(request)
    }

    @discardableResult
    func audioRepeatStudioSetTimings(
        surah: UInt16,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: [RawAyahTimingModel]
    ) throws -> RepeatStudioSnapshotModel {
        try m4AudioRepeatStudioSetTimings(
            surah: surah,
            rewayatId: rewayatId,
            reciterRewayahName: reciterRewayahName,
            rawTimings: rawTimings
        )
    }

    func audioRepeatStudioStop() throws -> UnifiedAudioTransition {
        try m4AudioRepeatStudioStop()
    }

    func audioRepeatStudioSnapshot() throws -> RepeatStudioSnapshotModel {
        try m4AudioRepeatStudioSnapshot()
    }

    func audioRepeatStudioTick(
        source: AudioSourceKind,
        positionMs: UInt64,
        nowMs: UInt64?,
        enforceSeekSettle: Bool
    ) throws -> UnifiedAudioTransition {
        try m4AudioRepeatStudioTick(
            source: source,
            positionMs: positionMs,
            nowMs: nowMs,
            enforceSeekSettle: enforceSeekSettle
        )
    }

    func mushafPlayerStartM4(_ request: MushafPlaybackRequestModel) throws -> UnifiedAudioTransition {
        try m4MushafPlayerStart(request)
    }

    func mushafPlayerProvideTimestampsJsonM4(
        rewayatId: String,
        surah: UInt16,
        json: String
    ) throws -> UnifiedAudioTransition {
        try m4MushafPlayerProvideTimestampsJson(rewayatId: rewayatId, surah: surah, json: json)
    }

    func mushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Bool
    ) throws -> UnifiedAudioTransition {
        try m4MushafPlayerCompleteTimingVote(rewayatId: rewayatId, timedOut: timedOut)
    }

    func mushafPlayerSetRepeatCounts(
        verseRepeat: UInt32,
        rangeRepeat: UInt32
    ) throws -> UnifiedAudioTransition {
        try m4MushafPlayerSetRepeatCounts(verseRepeat: verseRepeat, rangeRepeat: rangeRepeat)
    }

    func mushafPlayerSetRange(
        rangeStartSurah: UInt16?,
        rangeStartAyah: UInt16?,
        rangeEndSurah: UInt16?,
        rangeEndAyah: UInt16?
    ) throws -> UnifiedAudioTransition {
        try m4MushafPlayerSetRange(
            rangeStartSurah: rangeStartSurah,
            rangeStartAyah: rangeStartAyah,
            rangeEndSurah: rangeEndSurah,
            rangeEndAyah: rangeEndAyah
        )
    }

    func mushafPlayerOnLoadFailed(errorMessage: String) throws -> UnifiedAudioTransition {
        try m4MushafPlayerOnLoadFailed(errorMessage: errorMessage)
    }

    func mushafPlayerTick(positionMs: UInt64) throws -> UnifiedAudioTransition {
        try m4MushafPlayerTick(positionMs: positionMs)
    }

    func mushafPlayerNextVerse() throws -> UnifiedAudioTransition {
        try m4MushafPlayerNextVerse()
    }

    func mushafPlayerPreviousVerse() throws -> UnifiedAudioTransition {
        try m4MushafPlayerPreviousVerse()
    }

    func mushafPlayerOnSurahEnded() throws -> UnifiedAudioTransition {
        try m4MushafPlayerOnSurahEnded()
    }

    func mushafPlayerSetRate(_ rate: Float) throws -> UnifiedAudioTransition {
        try m4MushafPlayerSetRate(rate)
    }

    func mushafPlayerPauseM4() throws -> UnifiedAudioTransition {
        try m4MushafPlayerPause()
    }

    func mushafPlayerResumeM4() throws -> UnifiedAudioTransition {
        try m4MushafPlayerResume()
    }

    func mushafPlayerStopM4() throws -> UnifiedAudioTransition {
        try m4MushafPlayerStop()
    }

    func configureTimestampsCacheDb(dbPath: String) throws {
        try m4ConfigureTimestampsCacheDb(dbPath: dbPath)
    }

    @discardableResult
    func timestampsCacheSurahJson(
        rewayatId: String,
        surah: UInt16,
        json: String,
        source: String = "r2"
    ) throws -> UInt32 {
        try m4TimestampsCacheSurahJson(rewayatId: rewayatId, surah: surah, json: json, source: source)
    }

    func timestampsIsSurahCachedLocally(rewayatId: String, surah: UInt16) -> Bool {
        m4TimestampsIsSurahCachedLocally(rewayatId: rewayatId, surah: surah)
    }

    func timestampsLocalSurahStatus(rewayatId: String, surah: UInt16) -> LocalTimestampsStatusModel {
        m4TimestampsLocalSurahStatus(rewayatId: rewayatId, surah: surah)
    }

    func timestampsRawForSurah(rewayatId: String, surah: UInt16) throws -> [RawAyahTimingModel] {
        try m4TimestampsRawForSurah(rewayatId: rewayatId, surah: surah)
    }

    func timingMapHafsToRewayah(
        rewayah: RewayahId,
        surah: UInt16,
        timings: [AyahTimingModel]
    ) throws -> SurahTimingMappingModel {
        try m4TimingMapHafsToRewayah(rewayah: rewayah, surah: surah, timings: timings)
    }

    func timingResolveSurahNumbering(
        rewayatId: String,
        surah: UInt16,
        timingsJson: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> SurahTimingMappingModel {
        try m4TimingResolveSurahNumbering(
            rewayatId: rewayatId,
            surah: surah,
            timingsJson: timingsJson,
            reciterRewayahName: reciterRewayahName,
            mushafRewayah: mushafRewayah
        )
    }

    func timingResolveLocalSurahNumbering(
        rewayatId: String,
        surah: UInt16,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> SurahTimingMappingModel? {
        try m4TimingResolveLocalSurahNumbering(
            rewayatId: rewayatId,
            surah: surah,
            reciterRewayahName: reciterRewayahName,
            mushafRewayah: mushafRewayah
        )
    }

    func timingLookupAyahAtPosition(
        rewayatId: String,
        surah: UInt16,
        positionMs: UInt64,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> MappedAyahTimingModel? {
        try m4TimingLookupAyahAtPosition(
            rewayatId: rewayatId,
            surah: surah,
            positionMs: positionMs,
            reciterRewayahName: reciterRewayahName,
            mushafRewayah: mushafRewayah
        )
    }

    func timingTrackPositionCached(
        rewayatId: String,
        surah: UInt16,
        positionMs: UInt64,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> TrackedPositionResultModel {
        try m4TimingTrackPositionCached(
            rewayatId: rewayatId,
            surah: surah,
            positionMs: positionMs,
            reciterRewayahName: reciterRewayahName,
            mushafRewayah: mushafRewayah
        )
    }

    func timingLookupWordAtPosition(
        segments: [WordTimingSegmentModel],
        positionMs: UInt64
    ) -> WordTimingSegmentModel? {
        m4TimingLookupWordAtPosition(segments: segments, positionMs: positionMs)
    }

    func timingIsInBasmalaIntro(
        surah: UInt16,
        timings: [RawAyahTimingModel],
        positionMs: UInt64
    ) -> Bool {
        m4TimingIsInBasmalaIntro(surah: surah, timings: timings, positionMs: positionMs)
    }

    func timingStartEntryForHafsAyah(
        rewayatId: String,
        surah: UInt16,
        hafsAyah: UInt16,
        reciterRewayahName: String?
    ) throws -> RawAyahTimingModel? {
        try m4TimingStartEntryForHafsAyah(
            rewayatId: rewayatId,
            surah: surah,
            hafsAyah: hafsAyah,
            reciterRewayahName: reciterRewayahName
        )
    }

    func timingEntryRangeForHafsAyah(
        rewayatId: String,
        surah: UInt16,
        hafsAyah: UInt16,
        reciterRewayahName: String?
    ) throws -> EntryAyahRangeModel? {
        try m4TimingEntryRangeForHafsAyah(
            rewayatId: rewayatId,
            surah: surah,
            hafsAyah: hafsAyah,
            reciterRewayahName: reciterRewayahName
        )
    }

    func timingDiscriminatingSampleSurahs(rewayah: RewayahId) -> [UInt16] {
        m4TimingDiscriminatingSampleSurahs(rewayah: rewayah)
    }

    func timingMissingSampleSurahs(rewayatId: String, reciterRewayahName: String?) -> [UInt16] {
        m4TimingMissingSampleSurahs(rewayatId: rewayatId, reciterRewayahName: reciterRewayahName)
    }

    @discardableResult
    func timingCompleteSetVote(
        rewayatId: String,
        reciterRewayahName: String?,
        timedOut: Bool
    ) throws -> TimingSetClassKind {
        try m4TimingCompleteSetVote(
            rewayatId: rewayatId,
            reciterRewayahName: reciterRewayahName,
            timedOut: timedOut
        )
    }

    @discardableResult
    func timingRememberRewayah(rewayatId: String, rewayahName: String) throws -> String? {
        try m4TimingRememberRewayah(rewayatId: rewayatId, rewayahName: rewayahName)
    }

    func timingGetRememberedRewayah(rewayatId: String) -> String? {
        m4TimingGetRememberedRewayah(rewayatId: rewayatId)
    }

    func timingKnownSetClass(
        rewayatId: String,
        reciterRewayahName: String?
    ) -> TimingSetClassKind? {
        m4TimingKnownSetClass(rewayatId: rewayatId, reciterRewayahName: reciterRewayahName)
    }

    func audioSetCarMode(_ enabled: Bool) throws -> UnifiedAudioTransition {
        try m4AudioSetCarMode(enabled)
    }

    func audioSetCarAyahLabel(_ label: String?) throws -> UnifiedAudioTransition {
        try m4AudioSetCarAyahLabel(label)
    }

    func audioSkipMushafVerseIfHeld(forward: Bool) throws -> UnifiedAudioTransition? {
        try m4AudioSkipMushafVerseIfHeld(forward: forward)
    }

    func audioPlaybackSpeedPresets() -> PlaybackSpeedPresetsModel {
        m4AudioPlaybackSpeedPresets()
    }

    func audioSleepTimerPresets() -> SleepTimerPresetsModel {
        m4AudioSleepTimerPresets()
    }

    func audioSelectedSleepTimerOption() throws -> String? {
        try m4AudioSelectedSleepTimerOption()
    }

    func audioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Bool
    ) -> ResolvedTrackRewayahModel {
        m4AudioResolveTrackRewayah(
            rewayahName: rewayahName,
            rawRewayahId: rawRewayahId,
            hadExplicitRewayah: hadExplicitRewayah
        )
    }

    func audioReportSavedRewayahFallback(fromRewayah: RewayahId) throws -> UnifiedAudioTransition {
        try m4AudioReportSavedRewayahFallback(fromRewayah: fromRewayah)
    }

    func rewayahVerseUnitsForSurah(rewayah: RewayahId, surah: UInt16) throws -> [VerseUnitModel] {
        try m4RewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)
    }

    func playerRewayahSurahVerses(rewayah: RewayahId, surah: UInt16) throws -> [PlayerRewayahVerseModel] {
        try m4PlayerRewayahSurahVerses(rewayah: rewayah, surah: surah)
    }
}
