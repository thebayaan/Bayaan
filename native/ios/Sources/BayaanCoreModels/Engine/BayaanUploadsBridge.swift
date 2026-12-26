import Foundation

/// Uploaded recitations, custom reciters and the share extension.
public protocol BayaanUploadsBridge: AnyObject, Sendable {
    func listCustomReciters() throws -> [CustomReciterRecord]

    /// Custom reciters whose name matches `query`, best first.
    func searchCustomReciters(query: String, limit: UInt32) throws -> [CustomReciterRecord]

    func upsertCustomReciter(_ reciter: CustomReciterRecord) throws

    @discardableResult
    func deleteCustomReciter(id: String) throws -> Bool

    func listUserUploadsByCustomReciter(_ customReciterId: String) throws -> [UserUploadRecord]

    func listUserUploadsByType(_ uploadType: UserUploadTypeKind) throws -> [UserUploadRecord]

    func listOtherUserUploads() throws -> [UserUploadRecord]

    @discardableResult
    func organizeUserUpload(
        uploadId: String,
        update: UserUploadOrganizeUpdateModel,
        nowMs: Int64
    ) throws -> UserUploadRecord?

    @discardableResult
    func deleteUserUploadsCascade(uploadIds: [String]) throws -> UploadDeletionCascadeReportModel

    @discardableResult
    func deleteAllUserUploadsCascade() throws -> UploadDeletionCascadeReportModel

    func shouldRunUploadOrphanCheck(nowMs: Int64) throws -> Bool

    func markUploadOrphanCheckRan(nowMs: Int64) throws

    func detectOrphanUploadFiles(documentsDir: String) throws -> UploadOrphanReportModel

    func computeUploadsStorageBytes(documentsDir: String) throws -> UInt64

    func uploadRequiresLargeFileWarning(fileSizeBytes: UInt64) -> Bool

    func parseShareExtensionHandoff(
        handoffUrl: String?,
        payloadJson: String
    ) throws -> ShareExtensionHandoffModel

    @discardableResult
    func recordShareExtensionHandoff(
        id: String,
        handoff: ShareExtensionHandoffModel,
        receivedAtMs: Int64
    ) throws -> Bool

    func listPendingShareExtensionHandoffs() throws -> [ShareExtensionHandoffRecordModel]

    @discardableResult
    func markShareExtensionHandoffProcessed(id: String, processedAtMs: Int64) throws -> Bool

    func shareExtensionPostImportAction(
        importedUploadIds: [String]
    ) -> ShareExtensionPostImportActionModel
}
