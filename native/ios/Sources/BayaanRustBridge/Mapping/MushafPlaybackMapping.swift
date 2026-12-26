import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiMushafPlaybackSnapshot {
    func toCoreModel() -> BayaanCoreModels.MushafPlaybackSnapshotModel {
        BayaanCoreModels.MushafPlaybackSnapshotModel(
            active: active,
            paused: paused,
            rewayatId: rewayatId,
            reciterName: reciterName,
            currentSurah: currentSurah,
            currentAyah: currentAyah,
            rate: rate,
            inBasmalaIntro: inBasmalaIntro,
            hasTimestamps: hasTimestamps,
            numberingMode: numberingMode.toCoreModel(),
            currentVerseKeys: currentVerseKeys,
            currentVerseLabel: currentVerseLabel,
            verseRepeatCount: verseRepeatCount,
            rangeRepeatCount: rangeRepeatCount,
            versePlayCount: versePlayCount,
            rangePlayCount: rangePlayCount,
            ignoredStartVerseKey: ignoredStartVerseKey,
            reciterId: reciterId,
            rangeStartSurah: rangeStartSurah,
            rangeStartAyah: rangeStartAyah,
            rangeEndSurah: rangeEndSurah,
            rangeEndAyah: rangeEndAyah
        )
    }
}

extension BayaanCoreModels.MushafPlaybackRequestModel {
    func toFfi() -> BayaanFFI.FfiMushafPlaybackRequest {
        BayaanFFI.FfiMushafPlaybackRequest(
            rewayatId: rewayatId,
            reciterName: reciterName,
            serverUrl: serverUrl,
            surah: surah,
            startAyah: startAyah,
            rangeStartSurah: rangeStartSurah,
            rangeStartAyah: rangeStartAyah,
            rangeEndSurah: rangeEndSurah,
            rangeEndAyah: rangeEndAyah,
            verseRepeat: verseRepeat,
            rangeRepeat: rangeRepeat,
            rate: rate,
            reciterRewayahName: reciterRewayahName,
            mushafRewayah: mushafRewayah?.toFfi(),
            reciterId: reciterId,
            startUnit: startUnit?.toFfi(),
            rangeStartUnit: rangeStartUnit?.toFfi(),
            rangeEndUnit: rangeEndUnit?.toFfi()
        )
    }
}

extension BayaanCoreModels.AudioUnitTargetModel {
    func toFfi() -> BayaanFFI.FfiAudioUnitTarget {
        BayaanFFI.FfiAudioUnitTarget(
            rewayah: rewayah.toFfi(),
            surah: surah,
            ayah: ayah,
            hafsFirstAyah: hafsFirstAyah,
            hafsLastAyah: hafsLastAyah
        )
    }
}

extension BayaanFFI.FfiMushafPlayerEffect {
    func toCoreModel() -> BayaanCoreModels.MushafPlayerEffectModel {
        switch self {
        case let .fetchTimestamps(rewayatId, surah, cdnUrl):
            return .fetchTimestamps(rewayatId: rewayatId, surah: surah, cdnUrl: cdnUrl)
        case let .fetchTimingVoteSamples(rewayatId, surahs, cdnUrls):
            return .fetchTimingVoteSamples(rewayatId: rewayatId, surahs: surahs, cdnUrls: cdnUrls)
        case let .loadSurahAudio(url, surah, ayah, seekMs, rate, reciterName, reciterId, autoPlay):
            return .loadSurahAudio(
                url: url,
                surah: surah,
                ayah: ayah,
                seekMs: seekMs,
                rate: rate,
                reciterName: reciterName,
                reciterId: reciterId,
                autoPlay: autoPlay
            )
        case let .seekToMs(positionMs, surah, ayah):
            return .seekToMs(positionMs: positionMs, surah: surah, ayah: ayah)
        case let .setRate(rate): return .setRate(rate: rate)
        case .pausePlayer: return .pausePlayer
        case .resumePlayer: return .resumePlayer
        case .stopPlayer: return .stopPlayer
        case let .emitState(playbackState, surah, ayah):
            return .emitState(playbackState: playbackState, surah: surah, ayah: ayah)
        case let .emitAyah(surah, ayah, verseKey):
            return .emitAyah(surah: surah, ayah: ayah, verseKey: verseKey)
        case let .emitBasmalaIntro(surah): return .emitBasmalaIntro(surah: surah)
        case let .emitError(message): return .emitError(message: message)
        }
    }
}
