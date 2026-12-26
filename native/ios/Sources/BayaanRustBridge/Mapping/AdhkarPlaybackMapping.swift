import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiAdhkarAudioRef {
    func toCoreModel() -> BayaanCoreModels.AdhkarAudioRefModel {
        BayaanCoreModels.AdhkarAudioRefModel(dhikrId: dhikrId, audioFile: audioFile, remoteUrl: remoteUrl)
    }
}

extension BayaanFFI.FfiAdhkarSessionState {
    func toCoreModel() -> BayaanCoreModels.AdhkarSessionStateModel {
        BayaanCoreModels.AdhkarSessionStateModel(
            categoryId: categoryId,
            categoryTitle: categoryTitle,
            currentIndex: currentIndex,
            totalItems: totalItems,
            repeatCount: repeatCount,
            currentRepeat: currentRepeat,
            currentTrack: currentTrack?.toCoreModel()
        )
    }
}

extension BayaanFFI.FfiResolvedAdhkarAudio {
    func toCoreModel() -> BayaanCoreModels.ResolvedAdhkarAudioModel {
        BayaanCoreModels.ResolvedAdhkarAudioModel(
            dhikrId: dhikrId,
            superCategoryId: superCategoryId,
            audioFile: audioFile,
            defaultAudioFile: defaultAudioFile,
            remoteUrl: remoteUrl,
            isOverride: isOverride,
            isBundled: isBundled,
            isEveningFile: isEveningFile
        )
    }
}

extension BayaanFFI.FfiAdhkarAudioAudit {
    func toCoreModel() -> BayaanCoreModels.AdhkarAudioAuditModel {
        BayaanCoreModels.AdhkarAudioAuditModel(
            totalBundledMp3s: totalBundledMp3s,
            regularMp3s: regularMp3s,
            eveningMp3s: eveningMp3s,
            activeEveningOverrides: activeEveningOverrides,
            eveningVariantRowMp3s: eveningVariantRowMp3s,
            referencedUniqueMp3s: referencedUniqueMp3s,
            dhikrWithMissingAudioFile: dhikrWithMissingAudioFile,
            unbundledReferencedFiles: unbundledReferencedFiles,
            unreferencedBundledFiles: unreferencedBundledFiles
        )
    }
}

extension BayaanFFI.FfiAdhkarPlayAllItem {
    func toCoreModel() -> BayaanCoreModels.AdhkarPlayAllItemModel {
        BayaanCoreModels.AdhkarPlayAllItemModel(
            index: index,
            dhikrId: dhikrId,
            categoryId: categoryId,
            audioFile: audioFile,
            remoteUrl: remoteUrl,
            playable: playable,
            repeatCount: repeatCount,
            preview: preview
        )
    }
}

extension BayaanCoreModels.AdhkarPlayAllItemModel {
    func toFfi() -> BayaanFFI.FfiAdhkarPlayAllItem {
        BayaanFFI.FfiAdhkarPlayAllItem(
            index: index,
            dhikrId: dhikrId,
            categoryId: categoryId,
            audioFile: audioFile,
            remoteUrl: remoteUrl,
            playable: playable,
            repeatCount: repeatCount,
            preview: preview
        )
    }
}

extension BayaanFFI.FfiAdhkarPlayAllQueue {
    func toCoreModel() -> BayaanCoreModels.AdhkarPlayAllQueueModel {
        BayaanCoreModels.AdhkarPlayAllQueueModel(
            listId: listId,
            listTitle: listTitle,
            listArabicTitle: listArabicTitle,
            items: items.map { $0.toCoreModel() },
            playableCount: playableCount,
            firstPlayableIndex: firstPlayableIndex
        )
    }
}

extension BayaanCoreModels.AdhkarPlayAllQueueModel {
    func toFfi() -> BayaanFFI.FfiAdhkarPlayAllQueue {
        BayaanFFI.FfiAdhkarPlayAllQueue(
            listId: listId,
            listTitle: listTitle,
            listArabicTitle: listArabicTitle,
            items: items.map { $0.toFfi() },
            playableCount: playableCount,
            firstPlayableIndex: firstPlayableIndex
        )
    }
}

extension BayaanFFI.FfiPlayAllButtonState {
    func toCoreModel() -> BayaanCoreModels.PlayAllButtonStateModel {
        switch self {
        case .idle: return .idle
        case .playing: return .playing
        case .paused: return .paused
        }
    }
}

extension BayaanFFI.FfiAdhkarPlaybackSession {
    func toCoreModel() -> BayaanCoreModels.AdhkarPlaybackSessionModel {
        let mappedStatus: BayaanCoreModels.AdhkarPlaybackStatusModel
        switch status {
        case .loading: mappedStatus = .loading
        case .playing: mappedStatus = .playing
        case .paused: mappedStatus = .paused
        }
        return BayaanCoreModels.AdhkarPlaybackSessionModel(
            listId: listId,
            listTitle: listTitle,
            items: items.map { $0.toCoreModel() },
            index: index,
            mode: mode == .single ? .single : .all,
            loopSingle: loopSingle,
            status: mappedStatus,
            error: error,
            trackToken: trackToken,
            positionSec: positionSec,
            durationSec: durationSec,
            lastActiveAtMs: lastActiveAtMs
        )
    }
}

extension BayaanCoreModels.AdhkarPlaybackSessionModel {
    func toFfi() -> BayaanFFI.FfiAdhkarPlaybackSession {
        let mappedStatus: BayaanFFI.FfiAdhkarPlaybackStatus
        switch status {
        case .loading: mappedStatus = .loading
        case .playing: mappedStatus = .playing
        case .paused: mappedStatus = .paused
        }
        return BayaanFFI.FfiAdhkarPlaybackSession(
            listId: listId,
            listTitle: listTitle,
            items: items.map { $0.toFfi() },
            index: index,
            mode: mode == .single ? .single : .all,
            loopSingle: loopSingle,
            status: mappedStatus,
            error: error,
            trackToken: trackToken,
            positionSec: positionSec,
            durationSec: durationSec,
            lastActiveAtMs: lastActiveAtMs
        )
    }
}

extension BayaanCoreModels.AdhkarSessionEventModel {
    func toFfi() -> BayaanFFI.FfiAdhkarSessionEvent {
        switch self {
        case let .pressCard(queue, index, loopSingle):
            return .pressCard(queue: queue.toFfi(), index: index, loopSingle: loopSingle)
        case let .pressPlayAll(queue):
            return .pressPlayAll(queue: queue.toFfi())
        case let .swipedTo(listId, dhikrId):
            return .swipedTo(listId: listId, dhikrId: dhikrId)
        case let .trackSkipped(listId, dhikrId):
            return .trackSkipped(listId: listId, dhikrId: dhikrId)
        case let .trackEnded(token):
            return .trackEnded(token: token)
        case .toggle:
            return .toggle
        case .stop:
            return .stop
        case .toggleLoop:
            return .toggleLoop
        case let .playStarted(token):
            return .playStarted(token: token)
        case let .playFailed(token):
            return .playFailed(token: token)
        case .playerPaused:
            return .playerPaused
        case .playerResumed:
            return .playerResumed
        case .otherAudioStarted:
            return .otherAudioStarted
        case let .positionSaved(positionSec, durationSec):
            return .positionSaved(positionSec: positionSec, durationSec: durationSec)
        case let .restored(session):
            return .restored(session: session?.toFfi())
        }
    }
}
