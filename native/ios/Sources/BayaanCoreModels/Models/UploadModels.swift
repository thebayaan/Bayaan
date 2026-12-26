import Foundation

public struct UserUploadRecord: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public var localPath: String
    public var originalFilename: String
    public var title: String?
    public var reciterId: String?
    public var customReciterId: String?
    public var surahNumber: UInt16?
    public var startVerse: UInt16?
    public var endVerse: UInt16?
    public var durationMs: UInt64?
    public var rewayah: String?
    public var style: String?
    public var isPersonal: Bool
    public var uploadType: UserUploadTypeKind?
    public var category: UserUploadCategoryKind?
    public var recordingType: UploadRecordingTypeKind?
    public let createdAtMs: Int64
    public var updatedAtMs: Int64

    public init(
        id: String,
        localPath: String,
        originalFilename: String,
        title: String? = nil,
        reciterId: String? = nil,
        customReciterId: String? = nil,
        surahNumber: UInt16? = nil,
        startVerse: UInt16? = nil,
        endVerse: UInt16? = nil,
        durationMs: UInt64? = nil,
        rewayah: String? = "hafs",
        style: String? = nil,
        isPersonal: Bool = true,
        uploadType: UserUploadTypeKind? = nil,
        category: UserUploadCategoryKind? = nil,
        recordingType: UploadRecordingTypeKind? = nil,
        createdAtMs: Int64,
        updatedAtMs: Int64
    ) {
        self.id = id
        self.localPath = localPath
        self.originalFilename = originalFilename
        self.title = title
        self.reciterId = reciterId
        self.customReciterId = customReciterId
        self.surahNumber = surahNumber
        self.startVerse = startVerse
        self.endVerse = endVerse
        self.durationMs = durationMs
        self.rewayah = rewayah
        self.style = style
        self.isPersonal = isPersonal
        self.uploadType = uploadType
        self.category = category
        self.recordingType = recordingType
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
    }
}

public enum UserUploadTypeKind: String, CaseIterable, Hashable, Codable, Sendable {
    case surah
    case other
}

public enum UserUploadCategoryKind: String, CaseIterable, Hashable, Codable, Sendable {
    case dua
    case lecture
    case tafsir
    case other
}

public enum UploadRecordingTypeKind: String, CaseIterable, Hashable, Codable, Sendable {
    case studio
    case salah
}

public enum FieldPatchModel<Value: Hashable & Sendable>: Hashable, Sendable {
    case keep
    case set(Value)
    case clear
}

public struct UserUploadOrganizeUpdateModel: Hashable, Sendable {
    public var uploadType: FieldPatchModel<UserUploadTypeKind>
    public var title: FieldPatchModel<String>
    public var category: FieldPatchModel<UserUploadCategoryKind>
    public var reciterId: FieldPatchModel<String>
    public var customReciterId: FieldPatchModel<String>
    public var surahNumber: FieldPatchModel<UInt16>
    public var startVerse: FieldPatchModel<UInt16>
    public var endVerse: FieldPatchModel<UInt16>
    public var rewayah: FieldPatchModel<String>
    public var style: FieldPatchModel<String>
    public var recordingType: FieldPatchModel<UploadRecordingTypeKind>
    public var durationMs: FieldPatchModel<UInt64>
    public var isPersonal: Bool?

    public init(
        uploadType: FieldPatchModel<UserUploadTypeKind> = .keep,
        title: FieldPatchModel<String> = .keep,
        category: FieldPatchModel<UserUploadCategoryKind> = .keep,
        reciterId: FieldPatchModel<String> = .keep,
        customReciterId: FieldPatchModel<String> = .keep,
        surahNumber: FieldPatchModel<UInt16> = .keep,
        startVerse: FieldPatchModel<UInt16> = .keep,
        endVerse: FieldPatchModel<UInt16> = .keep,
        rewayah: FieldPatchModel<String> = .keep,
        style: FieldPatchModel<String> = .keep,
        recordingType: FieldPatchModel<UploadRecordingTypeKind> = .keep,
        durationMs: FieldPatchModel<UInt64> = .keep,
        isPersonal: Bool? = nil
    ) {
        self.uploadType = uploadType
        self.title = title
        self.category = category
        self.reciterId = reciterId
        self.customReciterId = customReciterId
        self.surahNumber = surahNumber
        self.startVerse = startVerse
        self.endVerse = endVerse
        self.rewayah = rewayah
        self.style = style
        self.recordingType = recordingType
        self.durationMs = durationMs
        self.isPersonal = isPersonal
    }
}

public struct UploadDeletionCascadeReportModel: Hashable, Codable, Sendable {
    public let uploadsDeleted: UInt32
    public let lovedRemoved: UInt32
    public let playlistItemsRemoved: UInt32
    public let listeningHistoryRemoved: UInt32
    public let filePathsToDelete: [String]

    public init(
        uploadsDeleted: UInt32 = 0,
        lovedRemoved: UInt32 = 0,
        playlistItemsRemoved: UInt32 = 0,
        listeningHistoryRemoved: UInt32 = 0,
        filePathsToDelete: [String] = []
    ) {
        self.uploadsDeleted = uploadsDeleted
        self.lovedRemoved = lovedRemoved
        self.playlistItemsRemoved = playlistItemsRemoved
        self.listeningHistoryRemoved = listeningHistoryRemoved
        self.filePathsToDelete = filePathsToDelete
    }
}

public struct UploadOrphanReportModel: Hashable, Codable, Sendable {
    public let orphanPaths: [String]
    public let orphanBytes: UInt64
    public let trackedFileCount: UInt32
    public let missingTrackedIds: [String]
    public let trackedTotalBytes: UInt64

    public init(
        orphanPaths: [String] = [],
        orphanBytes: UInt64 = 0,
        trackedFileCount: UInt32 = 0,
        missingTrackedIds: [String] = [],
        trackedTotalBytes: UInt64 = 0
    ) {
        self.orphanPaths = orphanPaths
        self.orphanBytes = orphanBytes
        self.trackedFileCount = trackedFileCount
        self.missingTrackedIds = missingTrackedIds
        self.trackedTotalBytes = trackedTotalBytes
    }
}

public struct ShareExtensionMediaFileModel: Hashable, Codable, Sendable {
    public let path: String
    public let mimeType: String?
    public let fileName: String?
    public let fileSize: UInt64?
    public let durationMs: UInt64?

    public init(
        path: String,
        mimeType: String? = nil,
        fileName: String? = nil,
        fileSize: UInt64? = nil,
        durationMs: UInt64? = nil
    ) {
        self.path = path
        self.mimeType = mimeType
        self.fileName = fileName
        self.fileSize = fileSize
        self.durationMs = durationMs
    }
}

public struct ShareExtensionHandoffModel: Hashable, Codable, Sendable {
    public let appGroupId: String
    public let defaultsKey: String
    public let nonce: String?
    public let redirectType: String?
    public let audioFiles: [ShareExtensionMediaFileModel]
    public let skippedNonAudioCount: UInt32

    public init(
        appGroupId: String,
        defaultsKey: String,
        nonce: String?,
        redirectType: String?,
        audioFiles: [ShareExtensionMediaFileModel],
        skippedNonAudioCount: UInt32
    ) {
        self.appGroupId = appGroupId
        self.defaultsKey = defaultsKey
        self.nonce = nonce
        self.redirectType = redirectType
        self.audioFiles = audioFiles
        self.skippedNonAudioCount = skippedNonAudioCount
    }
}

public struct ShareExtensionHandoffRecordModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let handoff: ShareExtensionHandoffModel
    public let receivedAtMs: Int64
    public let processedAtMs: Int64?

    public init(
        id: String,
        handoff: ShareExtensionHandoffModel,
        receivedAtMs: Int64,
        processedAtMs: Int64?
    ) {
        self.id = id
        self.handoff = handoff
        self.receivedAtMs = receivedAtMs
        self.processedAtMs = processedAtMs
    }
}

public enum ShareExtensionPostImportActionModel: Hashable, Codable, Sendable {
    case openOrganizeSheet(uploadId: String)
    case navigateToUploadsList(importedCount: UInt32)
    case none
}

public struct CustomReciterRecord: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let imageUri: String?
    public let createdAtMs: Int64

    public init(
        id: String,
        name: String,
        imageUri: String? = nil,
        createdAtMs: Int64
    ) {
        self.id = id
        self.name = name
        self.imageUri = imageUri
        self.createdAtMs = createdAtMs
    }
}
