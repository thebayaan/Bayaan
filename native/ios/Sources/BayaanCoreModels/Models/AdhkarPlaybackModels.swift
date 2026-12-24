import Foundation

public struct AdhkarSessionStateModel: Hashable, Codable, Sendable {
    public let categoryId: String
    public let categoryTitle: String
    public let currentIndex: UInt32
    public let totalItems: UInt32
    public let repeatCount: UInt16
    public let currentRepeat: UInt16
    public let currentTrack: AudioTrack?

    public init(
        categoryId: String,
        categoryTitle: String,
        currentIndex: UInt32,
        totalItems: UInt32,
        repeatCount: UInt16,
        currentRepeat: UInt16,
        currentTrack: AudioTrack?
    ) {
        self.categoryId = categoryId
        self.categoryTitle = categoryTitle
        self.currentIndex = currentIndex
        self.totalItems = totalItems
        self.repeatCount = repeatCount
        self.currentRepeat = currentRepeat
        self.currentTrack = currentTrack
    }
}

public struct AdhkarAudioRefModel: Hashable, Codable, Sendable {
    public let dhikrId: String
    public let audioFile: String?
    public let remoteUrl: String?

    public init(dhikrId: String, audioFile: String?, remoteUrl: String?) {
        self.dhikrId = dhikrId
        self.audioFile = audioFile
        self.remoteUrl = remoteUrl
    }
}

public struct ResolvedAdhkarAudioModel: Hashable, Codable, Sendable {
    public let dhikrId: String
    public let superCategoryId: String?
    public let audioFile: String?
    public let defaultAudioFile: String?
    public let remoteUrl: String?
    public let isOverride: Bool
    public let isBundled: Bool
    public let isEveningFile: Bool

    public init(
        dhikrId: String,
        superCategoryId: String?,
        audioFile: String?,
        defaultAudioFile: String?,
        remoteUrl: String?,
        isOverride: Bool,
        isBundled: Bool,
        isEveningFile: Bool
    ) {
        self.dhikrId = dhikrId
        self.superCategoryId = superCategoryId
        self.audioFile = audioFile
        self.defaultAudioFile = defaultAudioFile
        self.remoteUrl = remoteUrl
        self.isOverride = isOverride
        self.isBundled = isBundled
        self.isEveningFile = isEveningFile
    }
}

public struct AdhkarAudioAuditModel: Hashable, Codable, Sendable {
    public let totalBundledMp3s: UInt32
    public let regularMp3s: UInt32
    public let eveningMp3s: UInt32
    public let activeEveningOverrides: UInt32
    public let eveningVariantRowMp3s: UInt32
    public let referencedUniqueMp3s: UInt32
    public let dhikrWithMissingAudioFile: [String]
    public let unbundledReferencedFiles: [String]
    public let unreferencedBundledFiles: [String]

    public init(
        totalBundledMp3s: UInt32,
        regularMp3s: UInt32,
        eveningMp3s: UInt32,
        activeEveningOverrides: UInt32,
        eveningVariantRowMp3s: UInt32,
        referencedUniqueMp3s: UInt32,
        dhikrWithMissingAudioFile: [String],
        unbundledReferencedFiles: [String],
        unreferencedBundledFiles: [String]
    ) {
        self.totalBundledMp3s = totalBundledMp3s
        self.regularMp3s = regularMp3s
        self.eveningMp3s = eveningMp3s
        self.activeEveningOverrides = activeEveningOverrides
        self.eveningVariantRowMp3s = eveningVariantRowMp3s
        self.referencedUniqueMp3s = referencedUniqueMp3s
        self.dhikrWithMissingAudioFile = dhikrWithMissingAudioFile
        self.unbundledReferencedFiles = unbundledReferencedFiles
        self.unreferencedBundledFiles = unreferencedBundledFiles
    }
}

public struct AdhkarPlayAllItemModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(index):\(dhikrId)" }
    public let index: UInt32
    public let dhikrId: String
    public let categoryId: String
    public let audioFile: String?
    public let remoteUrl: String?
    public let playable: Bool
    public let repeatCount: UInt16
    public let preview: String

    public init(
        index: UInt32,
        dhikrId: String,
        categoryId: String,
        audioFile: String?,
        remoteUrl: String?,
        playable: Bool,
        repeatCount: UInt16,
        preview: String
    ) {
        self.index = index
        self.dhikrId = dhikrId
        self.categoryId = categoryId
        self.audioFile = audioFile
        self.remoteUrl = remoteUrl
        self.playable = playable
        self.repeatCount = repeatCount
        self.preview = preview
    }
}

public struct AdhkarPlayAllQueueModel: Hashable, Codable, Sendable {
    public let listId: String
    public let listTitle: String
    public let listArabicTitle: String?
    public let items: [AdhkarPlayAllItemModel]
    public let playableCount: UInt32
    public let firstPlayableIndex: UInt32?

    public init(
        listId: String,
        listTitle: String,
        listArabicTitle: String?,
        items: [AdhkarPlayAllItemModel],
        playableCount: UInt32,
        firstPlayableIndex: UInt32?
    ) {
        self.listId = listId
        self.listTitle = listTitle
        self.listArabicTitle = listArabicTitle
        self.items = items
        self.playableCount = playableCount
        self.firstPlayableIndex = firstPlayableIndex
    }
}

public enum AdhkarPlaybackModeModel: String, Hashable, Codable, Sendable {
    case single
    case all
}

public enum AdhkarPlaybackStatusModel: String, Hashable, Codable, Sendable {
    case loading
    case playing
    case paused
}

public enum PlayAllButtonStateModel: String, Hashable, Codable, Sendable {
    case idle
    case playing
    case paused
}

public struct AdhkarPlaybackSessionModel: Hashable, Codable, Sendable {
    public let listId: String
    public let listTitle: String
    public let items: [AdhkarPlayAllItemModel]
    public let index: UInt32
    public let mode: AdhkarPlaybackModeModel
    public let loopSingle: Bool
    public let status: AdhkarPlaybackStatusModel
    public let error: Bool
    public let trackToken: UInt64
    public let positionSec: Double
    public let durationSec: Double?
    public let lastActiveAtMs: Int64

    public init(
        listId: String,
        listTitle: String,
        items: [AdhkarPlayAllItemModel],
        index: UInt32,
        mode: AdhkarPlaybackModeModel,
        loopSingle: Bool,
        status: AdhkarPlaybackStatusModel,
        error: Bool,
        trackToken: UInt64,
        positionSec: Double,
        durationSec: Double?,
        lastActiveAtMs: Int64
    ) {
        self.listId = listId
        self.listTitle = listTitle
        self.items = items
        self.index = index
        self.mode = mode
        self.loopSingle = loopSingle
        self.status = status
        self.error = error
        self.trackToken = trackToken
        self.positionSec = positionSec
        self.durationSec = durationSec
        self.lastActiveAtMs = lastActiveAtMs
    }
}

public enum AdhkarSessionEventModel: Hashable, Sendable {
    case pressCard(queue: AdhkarPlayAllQueueModel, index: UInt32, loopSingle: Bool)
    case pressPlayAll(queue: AdhkarPlayAllQueueModel)
    case swipedTo(listId: String, dhikrId: String)
    case trackSkipped(listId: String, dhikrId: String)
    case trackEnded(token: UInt64)
    case toggle
    case stop
    case toggleLoop
    case playStarted(token: UInt64)
    case playFailed(token: UInt64)
    case playerPaused
    case playerResumed
    case otherAudioStarted
    case positionSaved(positionSec: Double, durationSec: Double?)
    case restored(session: AdhkarPlaybackSessionModel?)
}
