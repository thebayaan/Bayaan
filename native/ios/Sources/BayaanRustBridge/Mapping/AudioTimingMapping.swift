import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiTimingNumberingMode {
    func toCoreModel() -> BayaanCoreModels.TimingNumberingModeKind {
        switch self {
        case .hafs: return .hafs
        case .riwayah: return .riwayah
        case .disabled: return .disabled
        }
    }
}

extension BayaanFFI.FfiTimingSetClass {
    func toCoreModel() -> BayaanCoreModels.TimingSetClassKind {
        switch self {
        case .hafs: return .hafs
        case .riwayah: return .riwayah
        case .unknown: return .unknown
        }
    }
}

extension BayaanFFI.FfiAudioNotice {
    func toCoreModel() -> BayaanCoreModels.AudioNoticeModel {
        let mappedKind: BayaanCoreModels.AudioNoticeKindModel = switch kind {
        case .playingRewayahSwitch: .playingRewayahSwitch
        case .playingRewayahFallbackToHafs: .playingRewayahFallbackToHafs
        case .savedRewayahFallback: .savedRewayahFallback
        case .mushafUntrackedSurah: .mushafUntrackedSurah
        case .playbackFailure: .playbackFailure
        }
        let mappedPreset: BayaanCoreModels.AudioNoticePresetKind = switch preset {
        case .done: .done
        case .error: .error
        case .none: .none
        }
        return BayaanCoreModels.AudioNoticeModel(
            kind: mappedKind,
            preset: mappedPreset,
            title: title,
            message: message,
            rewayah: rewayah?.toCoreModel(),
            surah: surah,
            dedupeKey: dedupeKey
        )
    }
}

extension BayaanFFI.FfiRawAyahTiming {
    func toCoreModel() -> BayaanCoreModels.RawAyahTimingModel {
        BayaanCoreModels.RawAyahTimingModel(
            surah: surah,
            ayah: ayah,
            timestampFromMs: timestampFromMs,
            timestampToMs: timestampToMs,
            durationMs: durationMs
        )
    }
}

extension BayaanCoreModels.RawAyahTimingModel {
    func toFfi() -> BayaanFFI.FfiRawAyahTiming {
        BayaanFFI.FfiRawAyahTiming(
            surah: surah,
            ayah: ayah,
            timestampFromMs: timestampFromMs,
            timestampToMs: timestampToMs,
            durationMs: durationMs
        )
    }
}

extension BayaanFFI.FfiMappedAyahTiming {
    func toCoreModel() -> BayaanCoreModels.MappedAyahTimingModel {
        BayaanCoreModels.MappedAyahTimingModel(
            surah: surah,
            entryAyah: entryAyah,
            timestampFromMs: timestampFromMs,
            timestampToMs: timestampToMs,
            durationMs: durationMs,
            reciterVerseKey: reciterVerseKey,
            primaryHafsAyah: primaryHafsAyah,
            primaryHafsKey: primaryHafsKey,
            hafsKeys: hafsKeys,
            unitKeys: unitKeys,
            displayLabel: displayLabel
        )
    }
}

extension BayaanFFI.FfiSurahTimingMapping {
    func toCoreModel() -> BayaanCoreModels.SurahTimingMappingModel {
        BayaanCoreModels.SurahTimingMappingModel(
            surah: surah,
            mode: mode.toCoreModel(),
            reciterRewayahSlug: reciterRewayahSlug,
            reason: reason,
            needsSetClass: needsSetClass,
            hasBasmalaIntro: hasBasmalaIntro,
            entries: entries.map { $0.toCoreModel() }
        )
    }
}

extension BayaanFFI.FfiRepeatStudioSnapshot {
    func toCoreModel() -> BayaanCoreModels.RepeatStudioSnapshotModel {
        BayaanCoreModels.RepeatStudioSnapshotModel(
            active: active,
            source: source.toCoreModel(),
            surah: surah,
            fromAyah: fromAyah,
            toAyah: toAyah,
            verseRepeatCount: verseRepeatCount,
            rangeRepeatCount: rangeRepeatCount,
            versePlayCount: versePlayCount,
            rangePlayCount: rangePlayCount,
            currentEntryAyah: currentEntryAyah,
            numberingMode: numberingMode.toCoreModel(),
            pendingSeekTargetMs: pendingSeekTargetMs
        )
    }
}
