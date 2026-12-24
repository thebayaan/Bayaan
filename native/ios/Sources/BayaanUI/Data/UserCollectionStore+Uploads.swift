import AVFoundation
import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

extension UserCollectionStore {
    // MARK: - User Audio Uploads (`Documents/user-recitations/<filename>`), Organize, Cascade & ShareExtension

    private struct StagedAudioImport: Sendable {
        let uploadId: String
        let filename: String
        let originalFilename: String
        let title: String?
        let fileSizeBytes: UInt64
        let durationMs: UInt64?
    }

    /// Performs large audio file copy + `AVAudioFile` duration probing strictly off `@MainActor`,
    /// hopping back only to persist metadata into Rust `UserDb` and refresh observable state.
    /// Pass `originalFilename` when the file at `sourceURL` does not carry its real name.
    @discardableResult
    public func importAudioFileAsync(
        from sourceURL: URL,
        title: String? = nil,
        reciterId: String? = nil,
        originalFilename: String? = nil
    ) async throws -> UserAudioUpload {
        beginAudioImport()
        defer { audioImportsInFlight -= 1 }
        let staged = try await stageAudioFile(from: sourceURL, title: title, originalFilename: originalFilename)
        return try commitStagedAudioImport(staged, reciterId: reciterId)
    }

    /// Imports picked files one after another off `@MainActor`, reloading the uploads once at the
    /// end. A file that fails does not stop the others; `lastError` is the last failure.
    public func importAudioFilesAsync(
        from sourceURLs: [URL],
        reciterId: String? = nil
    ) async -> (imported: [UserAudioUpload], lastError: (any Error)?) {
        beginAudioImport()
        defer { audioImportsInFlight -= 1 }
        largeFileWarningFilename = nil
        var importedIds: [String] = []
        var lastError: (any Error)?
        for url in sourceURLs {
            do {
                let staged = try await stageAudioFile(from: url, title: nil, originalFilename: nil)
                try persistStagedAudioImport(staged, reciterId: reciterId, nowMs: Self.nowMs())
                importedIds.append(staged.uploadId)
            } catch {
                lastError = error
            }
        }
        loadUploadsFromEngine()
        refreshCollectionCounts()
        let imported = importedIds.compactMap { id in uploads.first(where: { $0.id == id }) }
        return (imported, lastError)
    }

    @discardableResult
    public func importAudioFile(
        from sourceURL: URL,
        title: String? = nil,
        reciterId: String? = nil,
        originalFilename: String? = nil
    ) throws -> UserAudioUpload {
        beginAudioImport()
        defer { audioImportsInFlight -= 1 }
        let staged = try Self.stageAudioFileOffMain(
            from: sourceURL,
            uploadsDirectory: uploadsDirectory,
            title: title,
            originalFilename: originalFilename
        )
        return try commitStagedAudioImport(staged, reciterId: reciterId)
    }

    private func beginAudioImport() {
        audioImportsStarted += 1
        audioImportsInFlight += 1
    }

    private func stageAudioFile(
        from sourceURL: URL,
        title: String?,
        originalFilename: String?
    ) async throws -> StagedAudioImport {
        let targetDir = uploadsDirectory
        return try await Task.detached(priority: .userInitiated) {
            try Self.stageAudioFileOffMain(
                from: sourceURL,
                uploadsDirectory: targetDir,
                title: title,
                originalFilename: originalFilename
            )
        }.value
    }

    private nonisolated static func stageAudioFileOffMain(
        from sourceURL: URL,
        uploadsDirectory: URL,
        title: String?,
        originalFilename: String?
    ) throws -> StagedAudioImport {
        let access = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if access { sourceURL.stopAccessingSecurityScopedResource() }
            cleanupTemporaryImportCopyIfSafeOffMain(sourceURL, uploadsDirectory: uploadsDirectory)
        }

        let fm = FileManager.default
        try fm.createDirectory(at: uploadsDirectory, withIntermediateDirectories: true)
        let ext = sourceURL.pathExtension.isEmpty ? "mp3" : sourceURL.pathExtension.lowercased()
        let uploadId = UUID().uuidString
        let filename = "\(uploadId).\(ext)"
        let dest = uploadsDirectory.appendingPathComponent(filename)
        if fm.fileExists(atPath: dest.path) {
            try fm.removeItem(at: dest)
        }
        try fm.copyItem(at: sourceURL, to: dest)

        let attrs = try fm.attributesOfItem(atPath: dest.path)
        let size = (attrs[.size] as? UInt64) ?? 0
        let durationMs = probeAudioDurationMsSync(url: dest)
        return StagedAudioImport(
            uploadId: uploadId,
            filename: filename,
            originalFilename: originalFilename ?? sourceURL.lastPathComponent,
            title: title,
            fileSizeBytes: size,
            durationMs: durationMs
        )
    }

    private func persistStagedAudioImport(
        _ staged: StagedAudioImport,
        reciterId: String?,
        nowMs: Int64
    ) throws {
        let record = UserUploadRecord(
            id: staged.uploadId,
            localPath: staged.filename,
            originalFilename: staged.originalFilename,
            // Without a title of its own an upload is shown under its file name.
            title: staged.title,
            reciterId: reciterId,
            customReciterId: nil,
            surahNumber: nil,
            startVerse: nil,
            endVerse: nil,
            durationMs: staged.durationMs,
            rewayah: "hafs",
            style: nil,
            isPersonal: reciterId == nil,
            uploadType: nil,
            category: nil,
            recordingType: nil,
            createdAtMs: nowMs,
            updatedAtMs: nowMs
        )
        try engine.upsertUserUpload(record)
        if engine.uploadRequiresLargeFileWarning(fileSizeBytes: staged.fileSizeBytes) {
            largeFileWarningFilename = staged.originalFilename
            largeFileWarningUploadId = staged.uploadId
        }
    }

    private func commitStagedAudioImport(
        _ staged: StagedAudioImport,
        reciterId: String?
    ) throws -> UserAudioUpload {
        let nowMs = Self.nowMs()
        try persistStagedAudioImport(staged, reciterId: reciterId, nowMs: nowMs)
        loadUploadsFromEngine()
        refreshCollectionCounts()
        let fallbackReciterName: String = {
            let language = engine.currentLanguage()
            if let rid = reciterId, !rid.isEmpty, let rec = try? engine.reciter(id: rid) {
                return M5Formatting.reciterDisplayName(rec, engine: engine, language: language)
            }
            return UserAudioUpload.localizedPersonalRecordingLabel(engine: engine, language: language)
        }()
        return uploads.first(where: { $0.id == staged.uploadId }) ?? UserAudioUpload(
            id: staged.uploadId,
            title: Self.uploadTitle(staged.title, originalFilename: staged.originalFilename),
            reciterName: fallbackReciterName,
            localFilename: staged.filename,
            fileSizeBytes: staged.fileSizeBytes,
            createdAtMs: nowMs,
            originalFilename: staged.originalFilename,
            reciterId: reciterId,
            durationMs: staged.durationMs,
            isPersonal: reciterId == nil
        )
    }

    public func updateUpload(_ upload: UserAudioUpload) {
        let nowMs = Self.nowMs()
        let record = UserUploadRecord(
            id: upload.id,
            localPath: upload.localFilename,
            originalFilename: upload.originalFilename,
            title: upload.title,
            reciterId: upload.reciterId,
            customReciterId: upload.customReciterId,
            surahNumber: upload.surahId,
            startVerse: upload.startAyah,
            endVerse: upload.endAyah,
            durationMs: upload.durationMs,
            rewayah: upload.rewayahId,
            style: upload.style,
            isPersonal: upload.isPersonal,
            uploadType: upload.uploadType,
            category: upload.category,
            recordingType: upload.recordingType,
            createdAtMs: upload.createdAtMs,
            updatedAtMs: nowMs
        )
        try? engine.upsertUserUpload(record)
        loadUploadsFromEngine()
    }

    @discardableResult
    public func createCustomReciter(name: String, imageUri: String? = nil) throws -> CustomReciterRecord {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = customReciters.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existing
        }
        let nowMs = Self.nowMs()
        let reciter = CustomReciterRecord(
            id: "custom-\(nowMs)-\(UUID().uuidString.prefix(8).lowercased())",
            name: trimmed,
            imageUri: imageUri,
            createdAtMs: nowMs
        )
        try engine.upsertCustomReciter(reciter)
        loadCustomRecitersFromEngine()
        return reciter
    }

    @discardableResult
    public func organizeUploadThrowing(
        uploadId: String,
        update: UserUploadOrganizeUpdateModel
    ) throws -> UserAudioUpload? {
        _ = try engine.organizeUserUpload(uploadId: uploadId, update: update, nowMs: Self.nowMs())
        loadCustomRecitersFromEngine()
        loadUploadsFromEngine()
        loadPlaylistsFromEngine()
        loadLovedTracksFromEngine()
        return uploads.first(where: { $0.id == uploadId })
    }

    @discardableResult
    public func organizeUpload(
        uploadId: String,
        update: UserUploadOrganizeUpdateModel
    ) -> UserAudioUpload? {
        try? organizeUploadThrowing(uploadId: uploadId, update: update)
    }

    public func deleteUpload(id: String) {
        _ = deleteUploadsCascade(ids: [id])
    }

    @discardableResult
    public func deleteUploadsCascade(ids: [String]) -> UploadDeletionCascadeReportModel {
        let localSnapshot = Dictionary(uniqueKeysWithValues: uploads.map { ($0.id, $0.localFilename) })
        // After a failed delete the rows remain, so their files must stay too.
        guard let report = try? engine.deleteUserUploadsCascade(uploadIds: ids) else {
            return UploadDeletionCascadeReportModel()
        }
        let fm = FileManager.default
        let pathsToRemove = report.filePathsToDelete.isEmpty
            ? ids.compactMap { localSnapshot[$0] }
            : report.filePathsToDelete
        for rel in pathsToRemove {
            let fileURL = uploadsDirectory.appendingPathComponent(URL(fileURLWithPath: rel).lastPathComponent)
            try? fm.removeItem(at: fileURL)
        }
        loadUploadsFromEngine()
        clearLargeFileWarningIfDeleted()
        loadLovedTracksFromEngine()
        loadPlaylistsFromEngine()
        loadListeningHistoryFromEngine()
        refreshCollectionCounts()
        return report
    }

    @discardableResult
    public func deleteAllUploadsCascade() -> UploadDeletionCascadeReportModel {
        let allFilenames = uploads.map(\.localFilename)
        guard let report = try? engine.deleteAllUserUploadsCascade() else {
            return UploadDeletionCascadeReportModel()
        }
        let fm = FileManager.default
        let pathsToRemove = report.filePathsToDelete.isEmpty ? allFilenames : report.filePathsToDelete
        for rel in pathsToRemove {
            let fileURL = uploadsDirectory.appendingPathComponent(URL(fileURLWithPath: rel).lastPathComponent)
            try? fm.removeItem(at: fileURL)
        }
        loadUploadsFromEngine()
        clearLargeFileWarningIfDeleted()
        loadLovedTracksFromEngine()
        loadPlaylistsFromEngine()
        loadListeningHistoryFromEngine()
        refreshCollectionCounts()
        return report
    }

    private func clearLargeFileWarningIfDeleted() {
        guard let id = largeFileWarningUploadId, !uploads.contains(where: { $0.id == id }) else { return }
        largeFileWarningFilename = nil
        largeFileWarningUploadId = nil
    }

    public func localURL(for upload: UserAudioUpload) -> URL {
        uploadsDirectory.appendingPathComponent(upload.localFilename)
    }

    /// Runs Rust's 7-day orphan file sweep inside `Documents/user-recitations/` off the main thread.
    public func runUploadOrphanCheckIfDue() {
        let nowMs = Self.nowMs()
        guard audioImportsInFlight == 0,
              (try? engine.shouldRunUploadOrphanCheck(nowMs: nowMs)) == true
        else { return }
        let importsStartedBefore = audioImportsStarted
        let engineRef = self.engine
        let docsPath = self.documentsDirectory.path
        Task.detached(priority: .utility) { [weak self] in
            guard let report = try? engineRef.detectOrphanUploadFiles(documentsDir: docsPath) else { return }
            // The scan may have seen the copy of an import that began meanwhile. Try again next time.
            guard await self?.audioImportsStarted == importsStartedBefore else { return }
            let fm = FileManager.default
            for path in report.orphanPaths {
                try? fm.removeItem(atPath: path)
            }
            try? engineRef.markUploadOrphanCheckRan(nowMs: nowMs)
        }
    }

    /// Returns true if an unprocessed ShareExtension handoff is staged in the App Group mailbox
    /// or persisted in Rust `UserDb`.
    public func hasPendingShareExtensionHandoff() -> Bool {
        if let suite = UserDefaults(suiteName: Self.shareExtensionAppGroup),
           suite.object(forKey: Self.shareExtensionDefaultsKey) != nil {
            return true
        }
        let pending = (try? engine.listPendingShareExtensionHandoffs()) ?? []
        return !pending.isEmpty
    }

    /// How many files the last share brought in, or nil. Reading it clears it, so the screen that
    /// lists the uploads announces a share once.
    public func takeShareImportCount() -> Int? {
        let count: Int
        switch pendingShareExtensionAction {
        case .openOrganizeSheet:
            count = 1
        case let .navigateToUploadsList(importedCount):
            count = Int(importedCount)
        case .none:
            return nil
        }
        pendingShareExtensionAction = .none
        return count
    }

    /// Asynchronous off-main ShareExtension audio pickup: file copies and `AVAudioFile` probes run
    /// detached so large shared audio files never stall `@MainActor`. Pickups run one after another,
    /// and each returns the action for the files that it imported itself.
    @discardableResult
    public func pickupPendingShareExtensionImportsAsync(
        handoffUrl: String? = nil
    ) async -> ShareExtensionPostImportActionModel {
        let previous = shareImportTask
        let task = Task { @MainActor in
            _ = await previous?.value
            return await self.importPendingShares(handoffUrl: handoffUrl)
        }
        shareImportTask = task
        let action = await task.value
        if shareImportTask == task {
            shareImportTask = nil
        }
        return action
    }

    private func importPendingShares(handoffUrl: String?) async -> ShareExtensionPostImportActionModel {
        let engineRef = self.engine
        let appGroup = Self.shareExtensionAppGroup
        let defaultsKey = Self.shareExtensionDefaultsKey
        let nowMs = Self.nowMs()
        let pending = await Task.detached(priority: .userInitiated) {
            Self.takePendingShareHandoffs(
                engine: engineRef,
                handoffUrl: handoffUrl,
                appGroup: appGroup,
                defaultsKey: defaultsKey,
                nowMs: nowMs
            )
        }.value

        if !pending.isEmpty { largeFileWarningFilename = nil }
        var importedIds: [String] = []
        for record in pending {
            for file in sharedAudioFiles(in: record) {
                if let uploaded = try? await importAudioFileAsync(from: file.url, originalFilename: file.name) {
                    importedIds.append(uploaded.id)
                    Self.removeAppGroupCopy(at: file.url)
                }
            }
            _ = try? engine.markShareExtensionHandoffProcessed(id: record.id, processedAtMs: Self.nowMs())
        }
        return finishShareImport(importedIds: importedIds)
    }

    /// Picks up pending iOS ShareExtension audio handoffs staged in the App Group
    /// (`group.com.bayaan.app`, key `bayaanShareKey`), persists the handoff & uploads
    /// in Rust `UserDb`, copies files into `Documents/user-recitations/`, cleans up the
    /// transient App Group staging files, and computes the Rust post-import action.
    /// Blocks the main thread while it copies; prefer `pickupPendingShareExtensionImportsAsync`.
    @discardableResult
    public func pickupPendingShareExtensionImports(
        handoffUrl: String? = nil
    ) -> ShareExtensionPostImportActionModel {
        guard shareImportTask == nil else {
            // The running pickup may have read the mailbox already, so look again after it.
            Task { await pickupPendingShareExtensionImportsAsync(handoffUrl: handoffUrl) }
            return .none
        }
        let pending = Self.takePendingShareHandoffs(
            engine: engine,
            handoffUrl: handoffUrl,
            appGroup: Self.shareExtensionAppGroup,
            defaultsKey: Self.shareExtensionDefaultsKey,
            nowMs: Self.nowMs()
        )
        if !pending.isEmpty { largeFileWarningFilename = nil }
        var importedIds: [String] = []
        for record in pending {
            for file in sharedAudioFiles(in: record) {
                if let uploaded = try? importAudioFile(from: file.url, originalFilename: file.name) {
                    importedIds.append(uploaded.id)
                    Self.removeAppGroupCopy(at: file.url)
                }
            }
            _ = try? engine.markShareExtensionHandoffProcessed(id: record.id, processedAtMs: Self.nowMs())
        }
        return finishShareImport(importedIds: importedIds)
    }

    /// Moves the App Group mailbox into Rust `UserDb` (read & clear immediately) and returns every
    /// handoff that is not processed yet.
    private nonisolated static func takePendingShareHandoffs(
        engine: any BayaanEngineProtocol,
        handoffUrl: String?,
        appGroup: String,
        defaultsKey: String,
        nowMs: Int64
    ) -> [ShareExtensionHandoffRecordModel] {
        if let suite = UserDefaults(suiteName: appGroup) {
            let rawPayload: String? = {
                if let data = suite.data(forKey: defaultsKey) {
                    return String(data: data, encoding: .utf8)
                }
                return suite.string(forKey: defaultsKey)
            }()
            if let rawPayload, !rawPayload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let handoff = try? engine.parseShareExtensionHandoff(
                    handoffUrl: handoffUrl,
                    payloadJson: rawPayload
                ) {
                    let handoffId = handoff.nonce ?? "share-\(nowMs)-\(UUID().uuidString.prefix(8))"
                    _ = try? engine.recordShareExtensionHandoff(
                        id: handoffId,
                        handoff: handoff,
                        receivedAtMs: nowMs
                    )
                }
                suite.removeObject(forKey: defaultsKey)
            }
        }
        return (try? engine.listPendingShareExtensionHandoffs()) ?? []
    }

    /// The staged files of a handoff that still exist, with their real names: the share extension
    /// stages each one under a random name.
    private func sharedAudioFiles(in record: ShareExtensionHandoffRecordModel) -> [(url: URL, name: String)] {
        let fm = FileManager.default
        let appGroupDir = fm.containerURL(forSecurityApplicationGroupIdentifier: Self.shareExtensionAppGroup)
        return record.handoff.audioFiles.compactMap { media in
            let url: URL = {
                if media.path.hasPrefix("file://"), let parsed = URL(string: media.path) {
                    return parsed
                }
                if !media.path.hasPrefix("/"), let appGroupDir {
                    return appGroupDir.appendingPathComponent(media.path)
                }
                return URL(fileURLWithPath: media.path)
            }()
            guard fm.fileExists(atPath: url.path) else { return nil }
            let name = (media.fileName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return (url: url, name: name.isEmpty ? engine.translate("common:app.sharedAudio") : name)
        }
    }

    private static func removeAppGroupCopy(at url: URL) {
        let fm = FileManager.default
        guard let appGroupDir = fm.containerURL(forSecurityApplicationGroupIdentifier: shareExtensionAppGroup),
              url.standardizedFileURL.path.hasPrefix(appGroupDir.standardizedFileURL.path)
        else { return }
        try? fm.removeItem(at: url)
    }

    private func finishShareImport(importedIds: [String]) -> ShareExtensionPostImportActionModel {
        let action = engine.shareExtensionPostImportAction(importedUploadIds: importedIds)
        if case .none = action {} else {
            pendingShareExtensionAction = action
        }
        return action
    }

    /// Cleans up temporary picker/inbox copies (`tmp/` or `Caches/`) after safely copying into `Documents/user-recitations/`.
    private nonisolated static func cleanupTemporaryImportCopyIfSafeOffMain(
        _ sourceURL: URL,
        uploadsDirectory: URL
    ) {
        let fm = FileManager.default
        let stdPath = sourceURL.standardizedFileURL.path
        let tmpPath = fm.temporaryDirectory.standardizedFileURL.path
        let cachesPath = fm.urls(for: .cachesDirectory, in: .userDomainMask).first?.standardizedFileURL.path
        let uploadsPath = uploadsDirectory.standardizedFileURL.path
        guard !stdPath.hasPrefix(uploadsPath) else { return }
        if stdPath.hasPrefix(tmpPath) || (cachesPath.map { stdPath.hasPrefix($0) } ?? false) {
            try? fm.removeItem(at: sourceURL)
        }
    }

    private nonisolated static func probeAudioDurationMsSync(url: URL) -> UInt64? {
        if let file = try? AVAudioFile(forReading: url) {
            let sr = file.processingFormat.sampleRate
            if sr > 0 {
                let secs = Double(file.length) / sr
                if secs.isFinite && secs > 0 {
                    return UInt64((secs * 1000.0).rounded())
                }
            }
        }
        return nil
    }
}
