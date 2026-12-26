import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func listCustomReciters() throws -> [BayaanCoreModels.CustomReciterRecord] {
        try mapError {
            try rawEngine.listCustomReciters().map { $0.toCoreModel() }
        }
    }

    public func searchCustomReciters(
        query: String,
        limit: UInt32
    ) throws -> [BayaanCoreModels.CustomReciterRecord] {
        try mapError {
            try rawEngine.searchCustomReciters(query: query, limit: limit).map { $0.toCoreModel() }
        }
    }

    public func upsertCustomReciter(_ reciter: BayaanCoreModels.CustomReciterRecord) throws {
        try mapError {
            try rawEngine.upsertCustomReciter(
                reciter: FfiCustomReciter(
                    id: reciter.id,
                    name: reciter.name,
                    imageUri: reciter.imageUri,
                    createdAtMs: reciter.createdAtMs
                )
            )
        }
    }

    public func deleteCustomReciter(id: String) throws -> Bool {
        try mapError {
            try rawEngine.deleteCustomReciter(id: id)
        }
    }

    public func listUserUploadsByCustomReciter(
        _ customReciterId: String
    ) throws -> [BayaanCoreModels.UserUploadRecord] {
        try mapError {
            try rawEngine.listUserUploadsByCustomReciter(customReciterId: customReciterId).map {
                $0.toCoreModel()
            }
        }
    }

    public func listUserUploadsByType(
        _ uploadType: BayaanCoreModels.UserUploadTypeKind
    ) throws -> [BayaanCoreModels.UserUploadRecord] {
        try mapError {
            try rawEngine.listUserUploadsByType(uploadType: uploadType.toFfi()).map {
                $0.toCoreModel()
            }
        }
    }

    public func listOtherUserUploads() throws -> [BayaanCoreModels.UserUploadRecord] {
        try mapError {
            try rawEngine.listOtherUserUploads().map { $0.toCoreModel() }
        }
    }

    @discardableResult
    public func organizeUserUpload(
        uploadId: String,
        update: BayaanCoreModels.UserUploadOrganizeUpdateModel,
        nowMs: Int64
    ) throws -> BayaanCoreModels.UserUploadRecord? {
        try mapError {
            try rawEngine.organizeUserUpload(
                uploadId: uploadId,
                update: update.toFfi(),
                nowMs: nowMs
            )?.toCoreModel()
        }
    }

    @discardableResult
    public func deleteUserUploadsCascade(
        uploadIds: [String]
    ) throws -> BayaanCoreModels.UploadDeletionCascadeReportModel {
        try mapError {
            try rawEngine.deleteUserUploadsCascade(uploadIds: uploadIds).toCoreModel()
        }
    }

    @discardableResult
    public func deleteAllUserUploadsCascade() throws -> BayaanCoreModels.UploadDeletionCascadeReportModel {
        try mapError {
            try rawEngine.deleteAllUserUploadsCascade().toCoreModel()
        }
    }

    public func shouldRunUploadOrphanCheck(nowMs: Int64) throws -> Bool {
        try mapError {
            try rawEngine.shouldRunUploadOrphanCheck(nowMs: nowMs)
        }
    }

    public func markUploadOrphanCheckRan(nowMs: Int64) throws {
        try mapError {
            try rawEngine.markUploadOrphanCheckRan(nowMs: nowMs)
        }
    }

    public func detectOrphanUploadFiles(
        documentsDir: String
    ) throws -> BayaanCoreModels.UploadOrphanReportModel {
        try mapError {
            let r = try rawEngine.detectOrphanUploadFiles(documentsDir: documentsDir)
            return BayaanCoreModels.UploadOrphanReportModel(
                orphanPaths: r.orphanPaths,
                orphanBytes: r.orphanBytes,
                trackedFileCount: r.trackedFileCount,
                missingTrackedIds: r.missingTrackedIds,
                trackedTotalBytes: r.trackedTotalBytes
            )
        }
    }

    public func computeUploadsStorageBytes(documentsDir: String) throws -> UInt64 {
        try mapError {
            try rawEngine.computeUploadsStorageBytes(documentsDir: documentsDir)
        }
    }

    public func uploadRequiresLargeFileWarning(fileSizeBytes: UInt64) -> Bool {
        rawEngine.uploadRequiresLargeFileWarning(fileSizeBytes: fileSizeBytes)
    }

    public func parseShareExtensionHandoff(
        handoffUrl: String?,
        payloadJson: String
    ) throws -> BayaanCoreModels.ShareExtensionHandoffModel {
        try mapError {
            try rawEngine.parseShareExtensionHandoff(
                handoffUrl: handoffUrl,
                payloadJson: payloadJson
            ).toCoreModel()
        }
    }

    @discardableResult
    public func recordShareExtensionHandoff(
        id: String,
        handoff: BayaanCoreModels.ShareExtensionHandoffModel,
        receivedAtMs: Int64
    ) throws -> Bool {
        try mapError {
            try rawEngine.recordShareExtensionHandoff(
                id: id,
                handoff: handoff.toFfi(),
                receivedAtMs: receivedAtMs
            )
        }
    }

    public func listPendingShareExtensionHandoffs() throws -> [BayaanCoreModels.ShareExtensionHandoffRecordModel] {
        try mapError {
            try rawEngine.listPendingShareExtensionHandoffs().map {
                BayaanCoreModels.ShareExtensionHandoffRecordModel(
                    id: $0.id,
                    handoff: $0.handoff.toCoreModel(),
                    receivedAtMs: $0.receivedAtMs,
                    processedAtMs: $0.processedAtMs
                )
            }
        }
    }

    @discardableResult
    public func markShareExtensionHandoffProcessed(id: String, processedAtMs: Int64) throws -> Bool {
        try mapError {
            try rawEngine.markShareExtensionHandoffProcessed(id: id, processedAtMs: processedAtMs)
        }
    }

    public func shareExtensionPostImportAction(
        importedUploadIds: [String]
    ) -> BayaanCoreModels.ShareExtensionPostImportActionModel {
        switch rawEngine.shareExtensionPostImportAction(importedUploadIds: importedUploadIds) {
        case let .openOrganizeSheet(uploadId):
            return .openOrganizeSheet(uploadId: uploadId)
        case let .navigateToUploadsList(importedCount):
            return .navigateToUploadsList(importedCount: importedCount)
        case .none:
            return .none
        }
    }
}
