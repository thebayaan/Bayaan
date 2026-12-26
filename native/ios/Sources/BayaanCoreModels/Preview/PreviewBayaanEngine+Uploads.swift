import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func listCustomReciters() throws -> [CustomReciterRecord] { [] }

    public func searchCustomReciters(query: String, limit: UInt32) throws -> [CustomReciterRecord] { [] }

    public func upsertCustomReciter(_ reciter: CustomReciterRecord) throws {}

    public func deleteCustomReciter(id: String) throws -> Bool { false }

    public func listUserUploadsByCustomReciter(_ customReciterId: String) throws -> [UserUploadRecord] { [] }

    public func listUserUploadsByType(_ uploadType: UserUploadTypeKind) throws -> [UserUploadRecord] { [] }

    public func listOtherUserUploads() throws -> [UserUploadRecord] { [] }

    public func organizeUserUpload(uploadId: String, update: UserUploadOrganizeUpdateModel, nowMs: Int64) throws -> UserUploadRecord? { nil }

    public func deleteUserUploadsCascade(uploadIds: [String]) throws -> UploadDeletionCascadeReportModel { UploadDeletionCascadeReportModel() }

    public func deleteAllUserUploadsCascade() throws -> UploadDeletionCascadeReportModel { UploadDeletionCascadeReportModel() }

    public func shouldRunUploadOrphanCheck(nowMs: Int64) throws -> Bool { false }

    public func markUploadOrphanCheckRan(nowMs: Int64) throws {}

    public func detectOrphanUploadFiles(documentsDir: String) throws -> UploadOrphanReportModel { UploadOrphanReportModel() }

    public func computeUploadsStorageBytes(documentsDir: String) throws -> UInt64 { 0 }

    public func uploadRequiresLargeFileWarning(fileSizeBytes: UInt64) -> Bool { fileSizeBytes > 100 * 1024 * 1024 }

    public func parseShareExtensionHandoff(handoffUrl: String?, payloadJson: String) throws -> ShareExtensionHandoffModel {
        ShareExtensionHandoffModel(
            appGroupId: "group.com.bayaan.app",
            defaultsKey: "bayaanShareKey",
            nonce: nil,
            redirectType: nil,
            audioFiles: [],
            skippedNonAudioCount: 0
        )
    }

    public func recordShareExtensionHandoff(id: String, handoff: ShareExtensionHandoffModel, receivedAtMs: Int64) throws -> Bool { true }

    public func listPendingShareExtensionHandoffs() throws -> [ShareExtensionHandoffRecordModel] { [] }

    public func markShareExtensionHandoffProcessed(id: String, processedAtMs: Int64) throws -> Bool { false }

    public func shareExtensionPostImportAction(importedUploadIds: [String]) -> ShareExtensionPostImportActionModel {
        if importedUploadIds.count == 1 {
            return .openOrganizeSheet(uploadId: importedUploadIds[0])
        }
        if importedUploadIds.count > 1 {
            return .navigateToUploadsList(importedCount: UInt32(importedUploadIds.count))
        }
        return .none
    }
}
#endif
