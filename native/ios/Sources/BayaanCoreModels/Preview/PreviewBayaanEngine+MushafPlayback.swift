import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func m4MushafPlayerStart(_ request: MushafPlaybackRequestModel) throws -> UnifiedAudioTransition {
        try mushafPlayerStart(request)
    }

    public func m4MushafPlayerProvideTimestampsJson(
        rewayatId: String,
        surah: UInt16,
        json: String
    ) throws -> UnifiedAudioTransition {
        try mushafPlayerProvideTimestampsJson(rewayatId: rewayatId, surah: surah, json: json)
    }

    public func mushafPlayerProvideCachedTimestamps(
        rewayatId: String,
        surah: UInt16
    ) throws -> UnifiedAudioTransition? {
        nil
    }

    public func m4MushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Bool
    ) throws -> UnifiedAudioTransition {
        _ = (rewayatId, timedOut)
        return try audioUnifiedSnapshot()
    }

    public func m4MushafPlayerSetRepeatCounts(
        verseRepeat: UInt32,
        rangeRepeat: UInt32
    ) throws -> UnifiedAudioTransition {
        _ = (verseRepeat, rangeRepeat)
        return try audioUnifiedSnapshot()
    }

    public func m4MushafPlayerSetRange(
        rangeStartSurah: UInt16?,
        rangeStartAyah: UInt16?,
        rangeEndSurah: UInt16?,
        rangeEndAyah: UInt16?
    ) throws -> UnifiedAudioTransition {
        _ = (rangeStartSurah, rangeStartAyah, rangeEndSurah, rangeEndAyah)
        return try audioUnifiedSnapshot()
    }

    public func mushafPlayerSetUnitRange(
        start: AudioUnitTargetModel,
        end: AudioUnitTargetModel
    ) throws -> UnifiedAudioTransition {
        _ = (start, end)
        return try audioUnifiedSnapshot()
    }

    public func m4MushafPlayerOnLoadFailed(errorMessage: String) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedOnLoadFailed(source: .mushaf, errorMessage: errorMessage)
    }

    public func m4MushafPlayerTick(positionMs: UInt64) throws -> UnifiedAudioTransition {
        _ = positionMs
        return try audioUnifiedSnapshot()
    }

    public func m4MushafPlayerNextVerse() throws -> UnifiedAudioTransition {
        try audioUnifiedSnapshot()
    }

    public func m4MushafPlayerPreviousVerse() throws -> UnifiedAudioTransition {
        try audioUnifiedSnapshot()
    }

    public func m4MushafPlayerOnSurahEnded() throws -> UnifiedAudioTransition {
        try mushafPlayerStop()
    }

    public func m4MushafPlayerSetRate(_ rate: Float) throws -> UnifiedAudioTransition {
        try audioUnifiedDispatch(command: .setRate(rate: rate))
    }

    public func mushafPlayerRate() throws -> Float {
        1
    }

    public func mushafPlayerSetDisplayedRewayah(_ rewayah: RewayahId) throws -> UnifiedAudioTransition {
        try audioUnifiedSnapshot()
    }

    public func m4MushafPlayerPause() throws -> UnifiedAudioTransition {
        try mushafPlayerPause()
    }

    public func m4MushafPlayerResume() throws -> UnifiedAudioTransition {
        try mushafPlayerResume()
    }

    public func m4MushafPlayerStop() throws -> UnifiedAudioTransition {
        try mushafPlayerStop()
    }

    public func m4AudioSkipMushafVerseIfHeld(forward: Bool) throws -> UnifiedAudioTransition? {
        _ = forward
        return nil
    }

    public func m4RewayahVerseUnitsForSurah(rewayah: RewayahId, surah: UInt16) throws -> [VerseUnitModel] {
        _ = (rewayah, surah)
        return []
    }

    public func m4PlayerRewayahSurahVerses(rewayah: RewayahId, surah: UInt16) throws -> [PlayerRewayahVerseModel] {
        _ = (rewayah, surah)
        return []
    }
}
#endif
