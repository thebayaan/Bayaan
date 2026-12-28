import BayaanCoreModels
import Foundation
import Observation
import OSLog

/// TEMPORARY: on iOS 17 a tap on a translation's download changed nothing on screen; these lines say why.
/// The category is one that `walk-ios.sh` already keeps (`mini-player.log`).
let downloadTapDiagnostic = Logger(subsystem: "com.bayaan.app", category: "DisplayLinks")

/// Edition catalogues and the two download jobs behind `TranslationsSettingsView`
/// (`store/translationStore.ts` + `store/tafseerStore.ts`). It outlives the screen, so a running
/// download keeps its progress, its one-at-a-time guard and its failure while the user is elsewhere.
@MainActor
@Observable
public final class EditionDownloadStore {
    public enum EditionKind: Sendable, Equatable {
        case translation
        case tafseer
    }

    typealias Fetch = @MainActor (_ url: String) async throws -> Data

    private struct Catalogs: Sendable {
        let generation: Int
        let translations: [TranslationCatalogEntryModel]?
        let tafaseer: [TafseerCatalogEntryModel]?
    }

    public private(set) var downloadingTranslationId: String?
    public private(set) var translationProgress: Double = 0
    public private(set) var downloadingTafseerId: String?
    public private(set) var tafseerProgress: Double = 0
    /// The last failure nobody has been told about yet.
    public private(set) var unseenFailure: EditionKind?

    public private(set) var hasLoadedCatalogs = false
    public private(set) var translationCatalog: [TranslationCatalogEntryModel] = []
    private var loadedTafseerCatalog: [TafseerCatalogEntryModel] = []

    /// A tafseer is imported surah by surah, so Rust already reports it as installed while its
    /// download is still running. Until then it is shown as not installed.
    public var tafseerCatalog: [TafseerCatalogEntryModel] {
        guard let downloadingTafseerId else { return loadedTafseerCatalog }
        return loadedTafseerCatalog.map { entry in
            guard entry.identifier == downloadingTafseerId else { return entry }
            return TafseerCatalogEntryModel(
                identifier: entry.identifier,
                language: entry.language,
                name: entry.name,
                englishName: entry.englishName,
                authorName: entry.authorName,
                direction: entry.direction,
                installState: .available,
                isRecommended: entry.isRecommended
            )
        }
    }

    private let engine: any BayaanEngineProtocol
    private let documentsPath: String
    private let fetch: Fetch
    @ObservationIgnored private weak var executor: BayaanDownloadExecutor?
    @ObservationIgnored private var catalogGeneration = 0

    private static var stores: [EditionDownloadStore] = []

    init(engine: any BayaanEngineProtocol, documentsPath: String, fetch: @escaping Fetch) {
        self.engine = engine
        self.documentsPath = documentsPath
        self.fetch = fetch
    }

    /// The one store of this engine and executor, kept for as long as the executor lives.
    static func shared(
        engine: any BayaanEngineProtocol,
        executor: BayaanDownloadExecutor
    ) -> EditionDownloadStore {
        stores.removeAll { $0.executor == nil }
        if let existing = stores.first(where: { $0.executor === executor && $0.engine === engine }) {
            return existing
        }
        let store = EditionDownloadStore(
            engine: engine,
            documentsPath: executor.documentsDirectory.path,
            fetch: { [weak executor] url in
                guard let executor else { throw CancellationError() }
                return try await executor.fetchData(from: url)
            }
        )
        store.executor = executor
        stores.append(store)
        return store
    }

    /// Hands over the unseen failure once.
    func takeFailure() -> EditionKind? {
        defer { unseenFailure = nil }
        return unseenFailure
    }

    // MARK: - Catalogues

    func reloadCatalogs(language: LanguageCode) async {
        apply(await readCatalogs(language: language))
    }

    private func readCatalogs(language: LanguageCode) async -> Catalogs {
        catalogGeneration += 1
        let generation = catalogGeneration
        let engine = self.engine
        return await Task.detached(priority: .userInitiated) {
            Catalogs(
                generation: generation,
                translations: try? engine.listTranslationCatalog(language: language),
                tafaseer: try? engine.listTafseerCatalog(language: language)
            )
        }.value
    }

    private func apply(_ catalogs: Catalogs) {
        // A read that started later knows more, so a slow older one must not replace it.
        guard catalogs.generation == catalogGeneration else { return }
        if let translations = catalogs.translations { translationCatalog = translations }
        if let tafaseer = catalogs.tafaseer { loadedTafseerCatalog = tafaseer }
        hasLoadedCatalogs = true
    }

    // MARK: - Downloads

    /// Returns `nil`, without starting anything, while another translation is downloading.
    @discardableResult
    func startTranslationDownload(id: String, settingsStore: AppSettingsStore) -> Task<Void, Never>? {
        guard downloadingTranslationId == nil else { return nil }
        downloadingTranslationId = id
        translationProgress = 0.05
        downloadTapDiagnostic.notice("TEMP download started \(id, privacy: .public)")
        return Task {
            var failed = false
            do {
                try await installTranslation(id: id)
            } catch {
                failed = true
                let reason = String(describing: error)
                downloadTapDiagnostic.notice("TEMP download failed: \(reason, privacy: .public)")
            }
            let catalogs = await readCatalogs(language: settingsStore.language)
            downloadingTranslationId = nil
            translationProgress = 0
            apply(catalogs)
            if failed { unseenFailure = .translation }
            downloadTapDiagnostic.notice("TEMP download finished \(id, privacy: .public)")
        }
    }

    /// Returns `nil`, without starting anything, while another tafseer is downloading.
    @discardableResult
    func startTafseerDownload(id: String, settingsStore: AppSettingsStore) -> Task<Void, Never>? {
        guard downloadingTafseerId == nil else { return nil }
        downloadingTafseerId = id
        tafseerProgress = 0
        return Task {
            var failed = false
            do {
                try await installTafseer(id: id)
            } catch {
                failed = true
            }
            let catalogs = await readCatalogs(language: settingsStore.language)
            downloadingTafseerId = nil
            tafseerProgress = 0
            apply(catalogs)
            if failed {
                unseenFailure = .tafseer
            } else if settingsStore.activeTafseerId == nil {
                settingsStore.setActiveTafseer(id: id)
            }
        }
    }

    private func installTranslation(id: String) async throws {
        let engine = self.engine
        let plan = try engine.downloadPlanTranslation(editionId: id, docsDir: documentsPath)
        guard let spec = plan.specs.first else { throw URLError(.badURL) }
        translationProgress = 0.25
        let data = try await fetch(spec.url)
        downloadTapDiagnostic.notice("TEMP download fetched \(data.count) bytes")
        translationProgress = 0.75
        try await Task.detached(priority: .utility) {
            _ = try engine.importTranslationJson(editionId: id, json: String(decoding: data, as: UTF8.self))
        }.value
        translationProgress = 1
    }

    /// Fetches all 114 surahs before the first import, so a lost connection stores nothing
    /// (`fetchFullTafseer` then one `saveTafseer`), and removes the edition if an import fails.
    private func installTafseer(id: String) async throws {
        let engine = self.engine
        let stagingDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tafseer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stagingDirectory) }

        var pagesBySurah: [(surah: UInt16, files: [URL])] = []
        for surah in UInt16(1) ... UInt16(114) {
            let files = try await stageTafseerChapter(id: id, surah: surah, in: stagingDirectory)
            pagesBySurah.append((surah, files))
            tafseerProgress = 0.9 * Double(surah) / 114
        }

        do {
            for (surah, files) in pagesBySurah {
                try await Task.detached(priority: .utility) {
                    let pages = try files.map { String(decoding: try Data(contentsOf: $0), as: UTF8.self) }
                    _ = try engine.importTafseerChapterPagesJson(editionId: id, surah: surah, pagesJson: pages)
                }.value
                tafseerProgress = 0.9 + 0.1 * Double(surah) / 114
            }
        } catch {
            await Task.detached(priority: .utility) {
                _ = try? engine.deleteDownloadedTafseer(editionId: id)
            }.value
            throw error
        }
    }

    private func stageTafseerChapter(id: String, surah: UInt16, in directory: URL) async throws -> [URL] {
        let engine = self.engine
        let plan = try engine.downloadPlanTafseerChapter(editionId: id, surah: surah, docsDir: documentsPath)
        guard let firstPageURL = plan.specs.first?.url else { throw URLError(.badURL) }

        var files: [URL] = []
        var nextPage: UInt32? = 1
        while let page = nextPage {
            let pageURL = page == 1
                ? firstPageURL
                : firstPageURL.replacingOccurrences(of: "page=1", with: "page=\(page)")
            let data = try await fetch(pageURL)
            let file = directory.appendingPathComponent("\(surah)-\(page).json")
            let parsedNext: UInt32? = try await Task.detached(priority: .utility) {
                try data.write(to: file)
                return try engine.tafseerChapterNextPage(pageJson: String(decoding: data, as: UTF8.self))
            }.value
            files.append(file)
            nextPage = parsedNext.flatMap { $0 > page ? $0 : nil }
        }
        return files
    }

    // MARK: - Deletes

    func deleteTranslation(id: String, settingsStore: AppSettingsStore) async {
        guard downloadingTranslationId != id else { return }
        let engine = self.engine
        let succeeded = await Task.detached(priority: .userInitiated) {
            (try? engine.deleteDownloadedTranslation(editionId: id)) != nil
        }.value
        await reloadCatalogs(language: settingsStore.language)
        guard succeeded else { return }

        let activeIds = settingsStore.activeTranslationIds
        let remainingIds = Self.translationIds(
            activeIds,
            afterDeleting: id,
            fallback: engine.resolveTranslationFallbackAfterDelete(activeId: id, deletedId: id)
        )
        if remainingIds != activeIds {
            settingsStore.activeTranslationIds = remainingIds
        }
    }

    func deleteTafseer(id: String, settingsStore: AppSettingsStore) async {
        guard downloadingTafseerId != id else { return }
        let engine = self.engine
        let succeeded = await Task.detached(priority: .userInitiated) {
            (try? engine.deleteDownloadedTafseer(editionId: id)) != nil
        }.value
        let catalogs = await readCatalogs(language: settingsStore.language)
        apply(catalogs)
        guard succeeded, settingsStore.activeTafseerId == id else { return }

        let installed = (catalogs.tafaseer ?? loadedTafseerCatalog).filter {
            $0.installState != .available && $0.identifier != downloadingTafseerId
        }
        settingsStore.setActiveTafseer(
            id: engine.resolveTafseerFallbackAfterDelete(
                activeId: id,
                deletedId: id,
                remainingDownloadedIds: Self.tafseerIdsNewestFirst(installed)
            )
        )
    }

    static func translationIds(_ ids: [String], afterDeleting id: String, fallback: String) -> [String] {
        guard ids.contains(id) else { return ids }
        let remaining = ids.filter { $0 != id }
        return remaining.isEmpty ? [fallback] : remaining
    }

    /// Most recent download first (`getDownloadedTafaseer`: `ORDER BY downloaded_at DESC`).
    static func tafseerIdsNewestFirst(_ entries: [TafseerCatalogEntryModel]) -> [String] {
        entries
            .sorted { ($0.downloadedAtMs ?? .min) > ($1.downloadedAtMs ?? .min) }
            .map(\.identifier)
    }
}
