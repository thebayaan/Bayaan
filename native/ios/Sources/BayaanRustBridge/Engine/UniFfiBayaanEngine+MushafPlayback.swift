import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func m4MushafPlayerStart(
        _ request: BayaanCoreModels.MushafPlaybackRequestModel
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerStart(req: request.toFfi()).toCoreModel() }
    }

    public func m4MushafPlayerProvideTimestampsJson(
        rewayatId: String,
        surah: UInt16,
        json: String
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerProvideTimestampsJson(
                rewayatId: rewayatId,
                surah: surah,
                json: json
            ).toCoreModel()
        }
    }

    public func mushafPlayerProvideCachedTimestamps(
        rewayatId: String,
        surah: UInt16
    ) throws -> BayaanCoreModels.UnifiedAudioTransition? {
        try mapError {
            try engine.mushafPlayerProvideCachedTimestamps(
                rewayatId: rewayatId,
                surah: surah
            )?.toCoreModel()
        }
    }

    public func m4MushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Bool
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerCompleteTimingVote(
                rewayatId: rewayatId,
                timedOut: timedOut
            ).toCoreModel()
        }
    }

    public func m4MushafPlayerSetRepeatCounts(
        verseRepeat: UInt32,
        rangeRepeat: UInt32
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerSetRepeatCounts(
                verseRepeat: verseRepeat,
                rangeRepeat: rangeRepeat
            ).toCoreModel()
        }
    }

    public func m4MushafPlayerSetRange(
        rangeStartSurah: UInt16?,
        rangeStartAyah: UInt16?,
        rangeEndSurah: UInt16?,
        rangeEndAyah: UInt16?
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerSetRange(
                rangeStartSurah: rangeStartSurah,
                rangeStartAyah: rangeStartAyah,
                rangeEndSurah: rangeEndSurah,
                rangeEndAyah: rangeEndAyah
            ).toCoreModel()
        }
    }

    public func mushafPlayerSetUnitRange(
        start: BayaanCoreModels.AudioUnitTargetModel,
        end: BayaanCoreModels.AudioUnitTargetModel
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError {
            try engine.mushafPlayerSetUnitRange(
                rangeStartUnit: start.toFfi(),
                rangeEndUnit: end.toFfi()
            ).toCoreModel()
        }
    }

    public func m4MushafPlayerOnLoadFailed(errorMessage: String) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerOnLoadFailed(errorMessage: errorMessage).toCoreModel() }
    }

    public func m4MushafPlayerTick(positionMs: UInt64) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerTick(positionMs: positionMs).toCoreModel() }
    }

    public func m4MushafPlayerNextVerse() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerNextVerse().toCoreModel() }
    }

    public func m4MushafPlayerPreviousVerse() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerPreviousVerse().toCoreModel() }
    }

    public func m4MushafPlayerOnSurahEnded() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerOnSurahEnded().toCoreModel() }
    }

    public func m4MushafPlayerSetRate(_ rate: Float) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerSetRate(rate: rate).toCoreModel() }
    }

    public func mushafPlayerRate() throws -> Float {
        try mapError { try engine.mushafPlayerRate() }
    }

    public func mushafPlayerSetDisplayedRewayah(
        _ rewayah: BayaanCoreModels.RewayahId
    ) throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerSetDisplayedRewayah(rewayah: rewayah.toFfi()).toCoreModel() }
    }

    public func m4MushafPlayerPause() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerPause().toCoreModel() }
    }

    public func m4MushafPlayerResume() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerResume().toCoreModel() }
    }

    public func m4MushafPlayerStop() throws -> BayaanCoreModels.UnifiedAudioTransition {
        try mapError { try engine.mushafPlayerStop().toCoreModel() }
    }

    public func m4AudioSkipMushafVerseIfHeld(forward: Bool) throws -> BayaanCoreModels.UnifiedAudioTransition? {
        try mapError { try engine.audioSkipMushafVerseIfHeld(forward: forward)?.toCoreModel() }
    }

    public func m4RewayahVerseUnitsForSurah(
        rewayah: BayaanCoreModels.RewayahId,
        surah: UInt16
    ) throws -> [BayaanCoreModels.VerseUnitModel] {
        try mapError {
            try engine.rewayahVerseUnitsForSurah(
                rewayah: rewayah.toFfi(),
                surah: surah
            ).map { u in
                BayaanCoreModels.VerseUnitModel(
                    rewayah: u.rewayah.toCoreModel(),
                    surah: u.surah,
                    ayah: u.ayah,
                    key: u.key,
                    index: u.index,
                    firstWordId: u.firstWordId,
                    lastWordId: u.lastWordId,
                    hafsKeys: u.hafsKeys,
                    anchorKey: u.anchorKey
                )
            }
        }
    }

    public func m4PlayerRewayahSurahVerses(
        rewayah: BayaanCoreModels.RewayahId,
        surah: UInt16
    ) throws -> [BayaanCoreModels.PlayerRewayahVerseModel] {
        try mapError {
            let proj = try engine.getVerseByVerseSurah(
                script: .madani1421,
                rewayah: rewayah.toFfi(),
                surah: surah,
                darkMode: false,
                tajweedEnabled: false
            )
            return proj.verses.map { v in
                let vk = v.verseKey.toCoreModel()
                let words = v.words.filter { !$0.isAyahEnd }.map { w in
                    BayaanCoreModels.WbwWord(
                        id: w.wordId,
                        verseKey: w.verseKey.toCoreModel(),
                        position: w.qulPosition > 0 ? w.qulPosition : w.dkPosition,
                        textUthmani: w.text,
                        translation: "",
                        transliteration: ""
                    )
                }
                return BayaanCoreModels.PlayerRewayahVerseModel(
                    verseKey: vk,
                    rowKey: v.rowKey,
                    unitKey: v.unitKey,
                    displayLabel: v.displayLabel,
                    rewayahAyah: v.rewayahAyah,
                    isUnnumberedBasmala: v.isUnnumberedBasmala,
                    hafsKeys: v.hafsKeys,
                    hafsAnchor: v.hafsAnchor,
                    arabicText: v.arabicText,
                    words: words,
                    translationParts: v.translationParts.map {
                        BayaanCoreModels.ReadingTranslationPartModel(
                            hafsKey: $0.hafsKey,
                            ownedHere: $0.ownedHere,
                            shared: $0.shared,
                            note: $0.note
                        )
                    }
                )
            }
        }
    }
}
