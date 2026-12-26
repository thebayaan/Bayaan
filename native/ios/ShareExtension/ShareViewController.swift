import AVFoundation
import Foundation
import UIKit
import UniformTypeIdentifiers

/// Native iOS Share Extension enabling audio file, URL, and text sharing
/// into Bayaan via the App Group container (`group.com.bayaan.app` / `bayaanShareKey`)
/// and host-app handoff (`bayaan://dataUrl=bayaanShareKey?nonce=<UUID>#<text|weburl|file>`).
///
/// Matches the M7 `UploadsView` / `UserCollectionStore` pickup contract and Rust
/// `parse_share_extension_handoff` + `parse_share_handoff_deep_link` invariants.
/// Pure Swift / UIKit / UniformTypeIdentifiers / AVFoundation implementation
/// using strictly the shared App Group defaults suite.
@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private static let fallbackAppGroupIdentifier = "group.com.bayaan.app"
    private static let fallbackURLScheme = "bayaan"
    private static let sharedDefaultsKey = "bayaanShareKey"
    private static let maxSharedFiles = 10
    /// The app reads the same names (`SharedFilesNote`).
    private static let inboxDirectoryName = "ShareInbox"
    private static let noteFileName = "pending-share.json"
    private nonisolated static let staleInboxFileAge: TimeInterval = 24 * 60 * 60

    private static let audioContentType = UTType.audio.identifier
    private static let imageContentType = UTType.image.identifier
    private static let videoContentType = UTType.movie.identifier
    private static let vcardContentType = "public.vcard"
    private static let fileURLType = UTType.fileURL.identifier
    private static let pkpassContentType = "com.apple.pkpass"
    private static let pdfContentType = UTType.pdf.identifier
    /// The host imports audio only, so these are never copied into the App Group container.
    private static let unsupportedContentTypes = [
        imageContentType, videoContentType, vcardContentType, pkpassContentType, pdfContentType,
    ]
    private static let propertyListType = UTType.propertyList.identifier
    private static let urlContentType = UTType.url.identifier
    private static let textContentType = UTType.text.identifier

    private enum RedirectType: String, Sendable {
        case text
        case weburl
        case file
    }

    private enum SharedMediaType: Int, Codable, Sendable {
        case image = 0
        case video = 1
        case file = 2
    }

    private struct WebUrl: Codable, Sendable {
        let url: String
        let meta: String
    }

    private struct SharedMediaFile: Codable, Sendable {
        let path: String
        let thumbnail: String?
        let fileName: String
        let fileSize: UInt64?
        let width: Int?
        let height: Int?
        let duration: Double?
        let durationMs: UInt64?
        let mimeType: String
        let type: SharedMediaType
    }

    private enum FileOutcome: Sendable {
        case staged(SharedMediaFile)
        case unsupported
        case failed
    }

    private struct StagedFileResult: Sendable {
        let stagedURL: URL
        let fileName: String
        let fileExtension: String
    }

    private var hasStartedProcessing = false

    private var appGroupIdentifier: String {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.hasPrefix("$(") {
                return trimmed
            }
        }
        return Self.fallbackAppGroupIdentifier
    }

    private var urlScheme: String {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "BayaanURLScheme") as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if Self.isValidURLScheme(trimmed) {
                return trimmed
            }
        }
        return Self.fallbackURLScheme
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.isOpaque = false
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasStartedProcessing else { return }
        hasStartedProcessing = true
        Task { @MainActor [weak self] in
            await self?.processIncomingAttachments()
        }
    }

    // MARK: - Attachment Processing

    private func processIncomingAttachments() async {
        guard let extensionItems = extensionContext?.inputItems as? [NSExtensionItem] else {
            dismissWithError(message: String(localized: "No shared content found."))
            return
        }

        let attachments = extensionItems
            .compactMap(\.attachments)
            .flatMap { $0 }

        guard !attachments.isEmpty else {
            dismissWithError(message: String(localized: "No shared content found."))
            return
        }

        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else {
            dismissWithError(message: String(localized: "Shared storage container is unavailable."))
            return
        }

        let inboxURL = containerURL.appendingPathComponent(Self.inboxDirectoryName, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: inboxURL, withIntermediateDirectories: true)
        } catch {
            NSLog("[BayaanShareExtension] Cannot create share inbox: %@", error.localizedDescription)
            dismissWithError(message: String(localized: "Shared storage container is unavailable."))
            return
        }

        var sharedMedia: [SharedMediaFile] = []
        var sharedWebUrls: [WebUrl] = []
        var sharedText: [String] = []
        var hasUnsupportedFiles = false
        var hasFailedFiles = false

        func record(_ outcome: FileOutcome) {
            switch outcome {
            case let .staged(item): sharedMedia.append(item)
            case .unsupported: hasUnsupportedFiles = true
            case .failed: hasFailedFiles = true
            }
        }

        for attachment in attachments {
            if attachment.hasItemConformingToTypeIdentifier(Self.audioContentType) {
                guard sharedMedia.count < Self.maxSharedFiles else { continue }
                if let item = await handleAudio(attachment: attachment, containerURL: inboxURL) {
                    record(.staged(item))
                } else {
                    record(.failed)
                }
            } else if Self.unsupportedContentTypes.contains(where: { attachment.hasItemConformingToTypeIdentifier($0) }) {
                record(.unsupported)
            } else if attachment.hasItemConformingToTypeIdentifier(Self.fileURLType) {
                guard sharedMedia.count < Self.maxSharedFiles else { continue }
                record(await handleFile(attachment: attachment, containerURL: inboxURL))
            } else if attachment.hasItemConformingToTypeIdentifier(Self.propertyListType) {
                if let webUrl = await handlePreprocessing(attachment: attachment) {
                    sharedWebUrls.append(webUrl)
                }
            } else if attachment.hasItemConformingToTypeIdentifier(Self.urlContentType) {
                if let loadedURL = await loadURLObject(from: attachment) {
                    if loadedURL.isFileURL {
                        guard sharedMedia.count < Self.maxSharedFiles else { continue }
                        record(await stageSharedFile(
                            at: loadedURL,
                            preferredFileName: loadedURL.lastPathComponent,
                            fallbackExtension: "dat",
                            preferredType: nil,
                            containerURL: inboxURL
                        ))
                    } else {
                        sharedWebUrls.append(WebUrl(url: loadedURL.absoluteString, meta: ""))
                    }
                }
            } else if attachment.hasItemConformingToTypeIdentifier(Self.textContentType) {
                if let text = await loadTextObject(from: attachment) {
                    sharedText.append(text)
                }
            }
        }

        if !sharedMedia.isEmpty {
            // Only here: until the new payload replaces it, an older one can still name its files.
            Self.removeStaleInboxFiles(
                in: inboxURL,
                keeping: Set(sharedMedia.compactMap { URL(string: $0.path)?.lastPathComponent })
            )
            await persistAndRedirect(payload: sharedMedia, type: .file)
        } else if !sharedWebUrls.isEmpty {
            await persistAndRedirect(payload: sharedWebUrls, type: .weburl)
        } else if !sharedText.isEmpty {
            await persistAndRedirect(payload: sharedText, type: .text)
        } else if hasUnsupportedFiles, !hasFailedFiles {
            dismissWithError(message: String(localized: "Bayaan can only import audio files."))
        } else {
            dismissWithError(message: String(localized: "Unable to process the shared content."))
        }
    }

    // MARK: - Typed Handlers

    private func handleAudio(attachment: NSItemProvider, containerURL: URL) async -> SharedMediaFile? {
        let preferredAudioType = attachment.registeredTypeIdentifiers
            .compactMap(UTType.init)
            .first { $0.conforms(to: .audio) } ?? .audio
        let fallbackExt = preferredAudioType.preferredFilenameExtension ?? "m4a"

        var preferredFileName = Self.normalizedSuggestedName(
            attachment.suggestedName,
            fallbackExtension: fallbackExt
        )

        if attachment.canLoadObject(ofClass: NSURL.self),
           let directURL = await loadURLObject(from: attachment),
           directURL.isFileURL
        {
            if !directURL.lastPathComponent.isEmpty {
                preferredFileName = directURL.lastPathComponent
            }
            if let staged = await Self.stageExistingFileURLOffMain(
                directURL,
                preferredFileName: preferredFileName,
                fallbackExtension: fallbackExt,
                containerURL: containerURL
            ) {
                return await buildFileMediaItem(
                    from: staged,
                    forceAudioMime: true,
                    preferredType: preferredAudioType
                )
            }
        }

        if let staged = await loadAndStageFileRepresentation(
            from: attachment,
            typeIdentifier: preferredAudioType.identifier,
            preferredFileName: preferredFileName,
            fallbackExtension: fallbackExt,
            containerURL: containerURL
        ) {
            return await buildFileMediaItem(
                from: staged,
                forceAudioMime: true,
                preferredType: preferredAudioType
            )
        }

        if let data = await loadDataRepresentation(
            from: attachment,
            typeIdentifier: preferredAudioType.identifier
        ),
            let staged = await Self.stageRawDataOffMain(
                data,
                preferredFileName: preferredFileName,
                fallbackExtension: fallbackExt,
                containerURL: containerURL
            )
        {
            return await buildFileMediaItem(
                from: staged,
                forceAudioMime: true,
                preferredType: preferredAudioType
            )
        }

        return nil
    }

    private func handleFile(attachment: NSItemProvider, containerURL: URL) async -> FileOutcome {
        let concreteType = attachment.registeredTypeIdentifiers
            .compactMap(UTType.init)
            .first { !$0.conforms(to: .url) }
        let fallbackExt = concreteType?.preferredFilenameExtension ?? "txt"

        var preferredFileName = Self.normalizedSuggestedName(
            attachment.suggestedName,
            fallbackExtension: fallbackExt
        )

        if attachment.canLoadObject(ofClass: NSURL.self),
           let directURL = await loadURLObject(from: attachment),
           directURL.isFileURL
        {
            if !directURL.lastPathComponent.isEmpty {
                preferredFileName = directURL.lastPathComponent
            }
            let outcome = await stageSharedFile(
                at: directURL,
                preferredFileName: preferredFileName,
                fallbackExtension: fallbackExt,
                preferredType: concreteType,
                containerURL: containerURL
            )
            switch outcome {
            case .staged, .unsupported: return outcome
            case .failed: break
            }
        }

        guard Self.isAudioFile(
            named: preferredFileName,
            sourceURL: nil,
            fallbackExtension: fallbackExt,
            preferredType: concreteType
        ) else {
            return .unsupported
        }

        if let concreteType,
           let staged = await loadAndStageFileRepresentation(
               from: attachment,
               typeIdentifier: concreteType.identifier,
               preferredFileName: preferredFileName,
               fallbackExtension: fallbackExt,
               containerURL: containerURL
           )
        {
            return .staged(await buildFileMediaItem(
                from: staged,
                forceAudioMime: false,
                preferredType: concreteType
            ))
        }

        return .failed
    }

    private func stageSharedFile(
        at fileURL: URL,
        preferredFileName: String?,
        fallbackExtension: String,
        preferredType: UTType?,
        containerURL: URL
    ) async -> FileOutcome {
        guard Self.isAudioFile(
            named: preferredFileName,
            sourceURL: fileURL,
            fallbackExtension: fallbackExtension,
            preferredType: preferredType
        ) else {
            return .unsupported
        }
        guard let staged = await Self.stageExistingFileURLOffMain(
            fileURL,
            preferredFileName: preferredFileName,
            fallbackExtension: fallbackExtension,
            containerURL: containerURL
        ) else {
            return .failed
        }
        return .staged(await buildFileMediaItem(
            from: staged,
            forceAudioMime: false,
            preferredType: preferredType
        ))
    }

    private func handlePreprocessing(attachment: NSItemProvider) async -> WebUrl? {
        guard let data = await loadDataRepresentation(
            from: attachment,
            typeIdentifier: Self.propertyListType
        ) else {
            return nil
        }

        let dictionary: NSDictionary? =
            (try? NSKeyedUnarchiver.unarchivedObject(
                ofClasses: [NSDictionary.self, NSString.self, NSNumber.self, NSArray.self, NSURL.self],
                from: data
            ) as? NSDictionary)
            ?? (try? PropertyListSerialization.propertyList(from: data, format: nil) as? NSDictionary)

        guard let results = dictionary?[NSExtensionJavaScriptPreprocessingResultsKey] as? NSDictionary,
              let baseURI = results["baseURI"] as? String,
              !baseURI.isEmpty
        else {
            return nil
        }

        let meta = (results["meta"] as? String) ?? ""
        return WebUrl(url: baseURI, meta: meta)
    }

    // MARK: - Media Metadata Builders

    private func buildFileMediaItem(
        from staged: StagedFileResult,
        forceAudioMime: Bool,
        preferredType: UTType?
    ) async -> SharedMediaFile {
        let fileSize = Self.fileSize(at: staged.stagedURL)
        let mimeType = Self.mimeType(
            forExtension: staged.fileExtension,
            preferredType: preferredType,
            forceAudio: forceAudioMime
        )

        var durationDouble: Double?
        var durationMs: UInt64?
        if mimeType.lowercased().hasPrefix("audio/") {
            let asset = AVURLAsset(url: staged.stagedURL)
            if let cmDuration = try? await asset.load(.duration) {
                let secs = CMTimeGetSeconds(cmDuration)
                if secs.isFinite, secs > 0 {
                    let ms = (secs * 1000.0).rounded()
                    durationDouble = ms
                    durationMs = UInt64(ms)
                }
            }
        }

        return SharedMediaFile(
            path: staged.stagedURL.absoluteString,
            thumbnail: nil,
            fileName: staged.fileName,
            fileSize: fileSize,
            width: nil,
            height: nil,
            duration: durationDouble,
            durationMs: durationMs,
            mimeType: mimeType,
            type: .file
        )
    }

    // MARK: - NSItemProvider Async Bridge (Zero Deprecated APIs)

    private func loadAndStageFileRepresentation(
        from provider: NSItemProvider,
        typeIdentifier: String,
        preferredFileName: String?,
        fallbackExtension: String,
        containerURL: URL
    ) async -> StagedFileResult? {
        await withCheckedContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { tempURL, _ in
                guard let tempURL else {
                    continuation.resume(returning: nil)
                    return
                }
                let result = Self.stageExistingFileURL(
                    tempURL,
                    preferredFileName: preferredFileName,
                    fallbackExtension: fallbackExtension,
                    containerURL: containerURL
                )
                continuation.resume(returning: result)
            }
        }
    }

    private func loadDataRepresentation(
        from provider: NSItemProvider,
        typeIdentifier: String
    ) async -> Data? {
        await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: typeIdentifier) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }

    private func loadURLObject(from provider: NSItemProvider) async -> URL? {
        if provider.canLoadObject(ofClass: NSURL.self) {
            let loaded: URL? = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                    continuation.resume(returning: object as? URL)
                }
            }
            if let loaded {
                return loaded
            }
        }

        if let data = await loadDataRepresentation(from: provider, typeIdentifier: Self.urlContentType),
           let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           let parsed = URL(string: raw)
        {
            return parsed
        }

        return nil
    }

    private func loadTextObject(from provider: NSItemProvider) async -> String? {
        if provider.canLoadObject(ofClass: NSString.self) {
            let loaded: String? = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                    continuation.resume(returning: object as? String)
                }
            }
            if let loaded {
                return loaded
            }
        }

        if let data = await loadDataRepresentation(from: provider, typeIdentifier: Self.textContentType),
           let decoded = String(data: data, encoding: .utf8)
        {
            return decoded
        }

        return nil
    }

    // MARK: - App Group Persistence & Host App Handoff

    private func persistAndRedirect<T: Encodable>(payload: T, type: RedirectType) async {
        guard let encoded = try? JSONEncoder().encode(payload) else {
            dismissWithError(message: String(localized: "Unable to save shared content for Bayaan."))
            return
        }

        let suite = UserDefaults(suiteName: appGroupIdentifier)
        suite?.set(encoded, forKey: Self.sharedDefaultsKey)
        suite?.synchronize()
        // Once more as a file beside the shared ones: the settings can fail to reach the app.
        let note = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)?
            .appendingPathComponent(Self.inboxDirectoryName, isDirectory: true)
            .appendingPathComponent(Self.noteFileName)
        let isWritten = note.map { (try? encoded.write(to: $0, options: .atomic)) != nil } ?? false
        guard suite != nil || isWritten else {
            dismissWithError(message: String(localized: "Unable to save shared content for Bayaan."))
            return
        }

        let scheme = urlScheme
        let nonce = UUID().uuidString
        let handoffURLString = "\(scheme)://dataUrl=\(Self.sharedDefaultsKey)?nonce=\(nonce)#\(type.rawValue)"

        guard let url = URL(string: handoffURLString) else {
            NSLog("[BayaanShareExtension] Invalid host app URL scheme: %@", scheme)
            dismissWithError(message: String(localized: "Unable to open Bayaan."))
            return
        }

        let opened = await openHostApp(url: url)
        if opened {
            finishExtension()
        } else {
            dismissWithError(message: String(localized: "Unable to open Bayaan."))
        }
    }

    /// Opens the host app cleanly on iOS 18+/26+ via `UIApplication.open(_:options:)`
    /// (bridged to `open(_:options:completionHandler:)`) traversed through the active
    /// responder chain under `-application-extension`.
    private func openHostApp(url: URL) async -> Bool {
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                let opened = await application.open(url, options: [:])
                if opened {
                    return true
                }
                break
            }
            responder = current.next
        }

        if let context = extensionContext {
            return await context.open(url)
        }
        return false
    }

    private func finishExtension() {
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }

    private func dismissWithError(message: String) {
        NSLog("[BayaanShareExtension] Error: %@", message)
        let alert = UIAlertController(
            title: String(localized: "Error"),
            message: message,
            preferredStyle: .alert
        )
        let action = UIAlertAction(title: String(localized: "OK"), style: .cancel) { [weak self] _ in
            self?.dismiss(animated: true, completion: nil)
            self?.finishExtension()
        }
        alert.addAction(action)
        present(alert, animated: true, completion: nil)
    }

    // MARK: - File Staging & Metadata Helpers

    /// Files on a USB drive or file server cannot be cloned, so copying them can take long.
    private nonisolated static func stageExistingFileURLOffMain(
        _ sourceURL: URL,
        preferredFileName: String?,
        fallbackExtension: String,
        containerURL: URL
    ) async -> StagedFileResult? {
        await Task.detached(priority: .userInitiated) {
            Self.stageExistingFileURL(
                sourceURL,
                preferredFileName: preferredFileName,
                fallbackExtension: fallbackExtension,
                containerURL: containerURL
            )
        }.value
    }

    private nonisolated static func stageRawDataOffMain(
        _ data: Data,
        preferredFileName: String?,
        fallbackExtension: String,
        containerURL: URL
    ) async -> StagedFileResult? {
        await Task.detached(priority: .userInitiated) {
            Self.stageRawData(
                data,
                preferredFileName: preferredFileName,
                fallbackExtension: fallbackExtension,
                containerURL: containerURL
            )
        }.value
    }

    /// Removes copies the host app never imported. Uses the attribute change date because a copy
    /// keeps the modification and creation dates of its source.
    private nonisolated static func removeStaleInboxFiles(in inboxURL: URL, keeping keptNames: Set<String>) {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(
            at: inboxURL,
            includingPropertiesForKeys: [.attributeModificationDateKey]
        )) ?? []
        let cutoff = Date().addingTimeInterval(-staleInboxFileAge)
        for file in files where !keptNames.contains(file.lastPathComponent) {
            let values = try? file.resourceValues(forKeys: [.attributeModificationDateKey])
            if let stagedAt = values?.attributeModificationDate, stagedAt < cutoff {
                try? fm.removeItem(at: file)
            }
        }
    }

    private nonisolated static func stageExistingFileURL(
        _ sourceURL: URL,
        preferredFileName: String?,
        fallbackExtension: String,
        containerURL: URL
    ) -> StagedFileResult? {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let resolvedName = resolveFileName(
            preferredFileName: preferredFileName,
            sourceURL: sourceURL,
            fallbackExtension: fallbackExtension
        )
        let resolvedExt = resolveExtension(
            fromFileName: resolvedName,
            sourceURL: sourceURL,
            fallbackExtension: fallbackExtension
        )

        let stagedFileName = "\(UUID().uuidString).\(resolvedExt)"
        let destinationURL = containerURL.appendingPathComponent(stagedFileName)

        guard copyFile(at: sourceURL, to: destinationURL) else {
            return nil
        }

        return StagedFileResult(
            stagedURL: destinationURL,
            fileName: resolvedName,
            fileExtension: resolvedExt
        )
    }

    private nonisolated static func stageRawData(
        _ data: Data,
        preferredFileName: String?,
        fallbackExtension: String,
        containerURL: URL
    ) -> StagedFileResult? {
        let resolvedExt = resolveExtension(
            fromFileName: preferredFileName ?? "",
            sourceURL: nil,
            fallbackExtension: fallbackExtension
        )
        let resolvedName: String = {
            if let preferredFileName, !preferredFileName.isEmpty {
                return preferredFileName
            }
            return "\(UUID().uuidString).\(resolvedExt)"
        }()

        let stagedFileName = "\(UUID().uuidString).\(resolvedExt)"
        let destinationURL = containerURL.appendingPathComponent(stagedFileName)

        do {
            try data.write(to: destinationURL, options: .atomic)
            return StagedFileResult(
                stagedURL: destinationURL,
                fileName: resolvedName,
                fileExtension: resolvedExt
            )
        } catch {
            NSLog("[BayaanShareExtension] Failed writing staged data: %@", error.localizedDescription)
            return nil
        }
    }

    private nonisolated static func copyFile(at srcURL: URL, to dstURL: URL) -> Bool {
        do {
            if FileManager.default.fileExists(atPath: dstURL.path) {
                try FileManager.default.removeItem(at: dstURL)
            }
            try FileManager.default.copyItem(at: srcURL, to: dstURL)
            return true
        } catch {
            NSLog("[BayaanShareExtension] Cannot copy item to %@: %@", dstURL.lastPathComponent, error.localizedDescription)
            return false
        }
    }

    private nonisolated static func normalizedSuggestedName(
        _ suggestedName: String?,
        fallbackExtension: String
    ) -> String? {
        guard let raw = suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else {
            return nil
        }
        let sanitized = URL(fileURLWithPath: raw).lastPathComponent
        guard !sanitized.isEmpty else { return nil }
        if URL(fileURLWithPath: sanitized).pathExtension.isEmpty {
            return "\(sanitized).\(fallbackExtension)"
        }
        return sanitized
    }

    private nonisolated static func resolveFileName(
        preferredFileName: String?,
        sourceURL: URL,
        fallbackExtension: String
    ) -> String {
        if let preferredFileName, !preferredFileName.isEmpty {
            return preferredFileName
        }
        let candidate = sourceURL.lastPathComponent
        if !candidate.isEmpty {
            return candidate
        }
        return "\(UUID().uuidString).\(fallbackExtension)"
    }

    private nonisolated static func resolveExtension(
        fromFileName fileName: String,
        sourceURL: URL?,
        fallbackExtension: String
    ) -> String {
        let nameExt = URL(fileURLWithPath: fileName).pathExtension
        if !nameExt.isEmpty {
            return nameExt.lowercased()
        }
        if let urlExt = sourceURL?.pathExtension, !urlExt.isEmpty {
            return urlExt.lowercased()
        }
        if fileName.lowercased().contains("pkpass") {
            return "pkpass"
        }
        return fallbackExtension.lowercased()
    }

    private nonisolated static func fileSize(at url: URL) -> UInt64? {
        if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
           let size = values.fileSize,
           size >= 0
        {
            return UInt64(size)
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? NSNumber
        {
            return size.uint64Value
        }
        return nil
    }

    private nonisolated static func isValidURLScheme(_ value: String) -> Bool {
        guard !value.isEmpty,
              !value.hasPrefix("$("),
              let first = value.unicodeScalars.first,
              CharacterSet.letters.contains(first),
              first.isASCII
        else {
            return false
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "+-."))
        return value.unicodeScalars.allSatisfy { $0.isASCII && allowed.contains($0) }
    }

    /// Same test the host applies to the payload (`mimeType` starts with `audio/`).
    private nonisolated static func isAudioFile(
        named fileName: String?,
        sourceURL: URL?,
        fallbackExtension: String,
        preferredType: UTType?
    ) -> Bool {
        let ext = resolveExtension(
            fromFileName: fileName ?? "",
            sourceURL: sourceURL,
            fallbackExtension: fallbackExtension
        )
        return mimeType(forExtension: ext, preferredType: preferredType, forceAudio: false)
            .lowercased()
            .hasPrefix("audio/")
    }

    private nonisolated static func mimeType(
        forExtension ext: String,
        preferredType: UTType?,
        forceAudio: Bool
    ) -> String {
        let lower = ext.lowercased()

        if let utMime = UTType(filenameExtension: lower)?.preferredMIMEType {
            if !forceAudio || utMime.lowercased().hasPrefix("audio/") {
                return utMime
            }
        }

        if let tableMime = fallbackMimeTypes[lower] {
            if !forceAudio || tableMime.lowercased().hasPrefix("audio/") {
                return tableMime
            }
        }

        if let preferredMime = preferredType?.preferredMIMEType {
            if !forceAudio || preferredMime.lowercased().hasPrefix("audio/") {
                return preferredMime
            }
        }

        return forceAudio ? "audio/mpeg" : "application/octet-stream"
    }

    private nonisolated static let fallbackMimeTypes: [String: String] = [
        "html": "text/html",
        "htm": "text/html",
        "shtml": "text/html",
        "css": "text/css",
        "xml": "text/xml",
        "gif": "image/gif",
        "jpeg": "image/jpeg",
        "jpg": "image/jpeg",
        "js": "application/javascript",
        "atom": "application/atom+xml",
        "rss": "application/rss+xml",
        "mml": "text/mathml",
        "txt": "text/plain",
        "jad": "text/vnd.sun.j2me.app-descriptor",
        "wml": "text/vnd.wap.wml",
        "htc": "text/x-component",
        "png": "image/png",
        "tif": "image/tiff",
        "tiff": "image/tiff",
        "wbmp": "image/vnd.wap.wbmp",
        "ico": "image/x-icon",
        "jng": "image/x-jng",
        "bmp": "image/x-ms-bmp",
        "svg": "image/svg+xml",
        "svgz": "image/svg+xml",
        "webp": "image/webp",
        "heic": "image/heic",
        "heif": "image/heif",
        "woff": "application/font-woff",
        "jar": "application/java-archive",
        "war": "application/java-archive",
        "ear": "application/java-archive",
        "json": "application/json",
        "hqx": "application/mac-binhex40",
        "doc": "application/msword",
        "pdf": "application/pdf",
        "ps": "application/postscript",
        "eps": "application/postscript",
        "ai": "application/postscript",
        "rtf": "application/rtf",
        "m3u8": "application/vnd.apple.mpegurl",
        "xls": "application/vnd.ms-excel",
        "eot": "application/vnd.ms-fontobject",
        "ppt": "application/vnd.ms-powerpoint",
        "wmlc": "application/vnd.wap.wmlc",
        "kml": "application/vnd.google-earth.kml+xml",
        "kmz": "application/vnd.google-earth.kmz",
        "7z": "application/x-7z-compressed",
        "cco": "application/x-cocoa",
        "jardiff": "application/x-java-archive-diff",
        "jnlp": "application/x-java-jnlp-file",
        "pkpass": "application/vnd.apple.pkpass",
        "run": "application/x-makeself",
        "pl": "application/x-perl",
        "pm": "application/x-perl",
        "prc": "application/x-pilot",
        "pdb": "application/x-pilot",
        "rar": "application/x-rar-compressed",
        "rpm": "application/x-redhat-package-manager",
        "sea": "application/x-sea",
        "swf": "application/x-shockwave-flash",
        "sit": "application/x-stuffit",
        "tcl": "application/x-tcl",
        "tk": "application/x-tcl",
        "der": "application/x-x509-ca-cert",
        "pem": "application/x-x509-ca-cert",
        "crt": "application/x-x509-ca-cert",
        "xpi": "application/x-xpinstall",
        "xhtml": "application/xhtml+xml",
        "xspf": "application/xspf+xml",
        "zip": "application/zip",
        "epub": "application/epub+zip",
        "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        "mid": "audio/midi",
        "midi": "audio/midi",
        "kar": "audio/midi",
        "mp3": "audio/mpeg",
        "ogg": "audio/ogg",
        "opus": "audio/ogg",
        "m4a": "audio/x-m4a",
        "aac": "audio/aac",
        "wav": "audio/wav",
        "aif": "audio/aiff",
        "aiff": "audio/aiff",
        "flac": "audio/flac",
        "caf": "audio/x-caf",
        "amr": "audio/amr",
        "ra": "audio/x-realaudio",
        "3gpp": "video/3gpp",
        "3gp": "video/3gpp",
        "ts": "video/mp2t",
        "mp4": "video/mp4",
        "mpeg": "video/mpeg",
        "mpg": "video/mpeg",
        "mov": "video/quicktime",
        "webm": "video/webm",
        "flv": "video/x-flv",
        "m4v": "video/x-m4v",
        "mng": "video/x-mng",
        "asx": "video/x-ms-asf",
        "asf": "video/x-ms-asf",
        "wmv": "video/x-ms-wmv",
        "avi": "video/x-msvideo",
        "vcf": "text/vcard",
    ]
}
