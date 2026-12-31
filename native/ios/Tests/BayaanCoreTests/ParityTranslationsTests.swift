// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
final class ParityTranslationsTests: XCTestCase {
    private let muyassarId = "16"

    @MainActor
    private final class Probe {
        var store: EditionDownloadStore?
        var fetchCount = 0
        var progressSeen: Double?
        var secondStartRefused: Bool?
        var stateWhileDownloading: EditionInstallStateKind?
    }

    private func page(surah: Int, nextPage: String = "null") -> String {
        #"{"tafsirs":[{"verse_key":"\#(surah):1","text":"<p>Surah \#(surah)</p>"}],"pagination":{"next_page":\#(nextPage)}}"#
    }

    private func surah(inURL url: String) throws -> Int {
        let tail = try XCTUnwrap(url.components(separatedBy: "/by_chapter/").last)
        return try XCTUnwrap(Int(tail.prefix { $0.isNumber }))
    }

    private func makeStore(
        engine: UniFfiBayaanEngine,
        fetch: @escaping EditionDownloadStore.Fetch
    ) -> EditionDownloadStore {
        EditionDownloadStore(
            engine: engine,
            documentsPath: FileManager.default.temporaryDirectory.path,
            fetch: fetch
        )
    }

    private func tafseerState(_ id: String, in engine: UniFfiBayaanEngine) throws -> EditionInstallStateKind? {
        try engine.listTafseerCatalog(language: .en).first { $0.identifier == id }?.installState
    }

    /// An edition counts as downloaded only with all 114 surahs.
    private func installTafseer(_ id: String, in engine: UniFfiBayaanEngine) throws {
        for surah in 1 ... 114 {
            _ = try engine.importTafseerChapterPagesJson(
                editionId: id,
                surah: UInt16(surah),
                pagesJson: [page(surah: surah)]
            )
        }
    }

    // MARK: - Tafseer downloads

    func testTafseerDownloadThatLosesTheConnectionStoresNothing() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let settings = AppSettingsStore(engine: engine)
        let store = makeStore(engine: engine) { url in
            let surah = try self.surah(inURL: url)
            guard surah < 20 else { throw URLError(.networkConnectionLost) }
            return Data(self.page(surah: surah).utf8)
        }

        let job = try XCTUnwrap(store.startTafseerDownload(id: muyassarId, settingsStore: settings))
        await job.value

        XCTAssertEqual(try tafseerState(muyassarId, in: engine), .available)
        XCTAssertNil(store.downloadingTafseerId)
        XCTAssertEqual(store.takeFailure(), .tafseer)
        XCTAssertNil(store.takeFailure())
    }

    func testTafseerImportThatFailsHalfWayRemovesTheEdition() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let settings = AppSettingsStore(engine: engine)
        let store = makeStore(engine: engine) { url in
            let surah = try self.surah(inURL: url)
            // Valid JSON, but Rust refuses verses of another surah when it saves the chapter.
            return Data(self.page(surah: surah == 50 ? 2 : surah).utf8)
        }

        let job = try XCTUnwrap(store.startTafseerDownload(id: muyassarId, settingsStore: settings))
        await job.value

        XCTAssertEqual(try tafseerState(muyassarId, in: engine), .available)
        XCTAssertEqual(store.unseenFailure, .tafseer)
    }

    func testTafseerDownloadInstallsEveryPageAndBecomesActiveWhenNoneIs() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let settings = AppSettingsStore(engine: engine)
        settings.setActiveTafseer(id: nil)
        let store = makeStore(engine: engine) { url in
            let surah = try self.surah(inURL: url)
            if surah == 2, url.contains("?page=2&") {
                return Data(#"{"tafsirs":[{"verse_key":"2:2","text":"<p>Second page</p>"}],"pagination":{"next_page":null}}"#.utf8)
            }
            return Data(self.page(surah: surah, nextPage: surah == 2 ? "2" : "null").utf8)
        }

        let job = try XCTUnwrap(store.startTafseerDownload(id: muyassarId, settingsStore: settings))
        await job.value

        XCTAssertNil(store.unseenFailure)
        XCTAssertEqual(store.tafseerCatalog.first { $0.identifier == muyassarId }?.installState, .installed)
        XCTAssertEqual(settings.activeTafseerId, muyassarId)
        let secondPage = try engine.fetchVerseTafaseer(surah: 2, ayah: 2, editionIds: [muyassarId])
        XCTAssertEqual(secondPage.first?.plainText.contains("Second page"), true)
        let last = try engine.fetchVerseTafaseer(surah: 114, ayah: 1, editionIds: [muyassarId])
        XCTAssertEqual(last.first?.plainText.contains("Surah 114"), true)
    }

    func testRunningTafseerDownloadIsVisibleAndRefusesASecondStartAndADelete() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        try installTafseer(muyassarId, in: engine)
        let settings = AppSettingsStore(engine: engine)
        let probe = Probe()
        let muyassarId = muyassarId
        let store = makeStore(engine: engine) { url in
            let surah = try self.surah(inURL: url)
            if surah == 57, let store = probe.store {
                probe.progressSeen = store.tafseerProgress
                probe.secondStartRefused = store.startTafseerDownload(id: "169", settingsStore: settings) == nil
                await store.deleteTafseer(id: muyassarId, settingsStore: settings)
                await store.reloadCatalogs(language: .en)
                probe.stateWhileDownloading = store.tafseerCatalog.first { $0.identifier == muyassarId }?.installState
                XCTAssertEqual(try self.tafseerState(muyassarId, in: engine), .installed)
            }
            probe.fetchCount += 1
            return Data(self.page(surah: surah).utf8)
        }
        probe.store = store

        let job = try XCTUnwrap(store.startTafseerDownload(id: muyassarId, settingsStore: settings))
        XCTAssertEqual(store.downloadingTafseerId, muyassarId)
        await job.value

        XCTAssertGreaterThan(try XCTUnwrap(probe.progressSeen), 0.4)
        XCTAssertEqual(probe.secondStartRefused, true)
        XCTAssertEqual(probe.stateWhileDownloading, .available)
        XCTAssertEqual(probe.fetchCount, 114)
        XCTAssertEqual(store.tafseerCatalog.first { $0.identifier == muyassarId }?.installState, .installed)
    }

    func testReopenedScreenFindsTheSameDownloadStore() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let executor = BayaanDownloadExecutor(engine: engine, useBackgroundSession: false)
        let other = BayaanDownloadExecutor(engine: engine, useBackgroundSession: false)
        defer {
            executor.invalidate()
            other.invalidate()
        }
        let store = EditionDownloadStore.shared(engine: engine, executor: executor)
        XCTAssertTrue(EditionDownloadStore.shared(engine: engine, executor: executor) === store)
        XCTAssertFalse(EditionDownloadStore.shared(engine: engine, executor: other) === store)
    }

    // MARK: - Deletes

    func testDeletingATranslationRemovesItFromAnyActivePosition() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let settings = AppSettingsStore(engine: engine)
        let store = makeStore(engine: engine) { _ in Data() }
        settings.activeTranslationIds = ["saheeh", "en.pickthall"]

        await store.deleteTranslation(id: "en.pickthall", settingsStore: settings)
        XCTAssertEqual(settings.activeTranslationIds, ["saheeh"])
        XCTAssertEqual(try engine.getAppSettings().activeTranslationIds, ["saheeh"])

        settings.activeTranslationIds = ["en.pickthall"]
        await store.deleteTranslation(id: "en.pickthall", settingsStore: settings)
        XCTAssertEqual(settings.activeTranslationIds, ["clear-quran"])
    }

    func testDeletingATafseerOnlyMovesTheSelectionWhenItWasActive() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        for id in ["169", muyassarId] {
            try installTafseer(id, in: engine)
        }
        let settings = AppSettingsStore(engine: engine)
        let store = makeStore(engine: engine) { _ in Data() }
        settings.setActiveTafseer(id: muyassarId)

        await store.deleteTafseer(id: muyassarId, settingsStore: settings)
        XCTAssertEqual(settings.activeTafseerId, "169")

        settings.setActiveTafseer(id: nil)
        try installTafseer(muyassarId, in: engine)
        await store.deleteTafseer(id: "169", settingsStore: settings)
        XCTAssertNil(settings.activeTafseerId)
    }

    func testTafseerFallbackOrderStartsWithTheNewestDownload() {
        func entry(_ id: String, downloadedAtMs: Int64?) -> TafseerCatalogEntryModel {
            TafseerCatalogEntryModel(
                identifier: id, language: "Arabic", name: id, englishName: id, authorName: nil,
                direction: .rtl, installState: .installed, isRecommended: false, downloadedAtMs: downloadedAtMs
            )
        }
        XCTAssertEqual(
            EditionDownloadStore.tafseerIdsNewestFirst([
                entry("unknown", downloadedAtMs: nil),
                entry("old", downloadedAtMs: 1),
                entry("new", downloadedAtMs: 3),
            ]),
            ["new", "old", "unknown"]
        )
    }

    // MARK: - Order

    func testTafaseerInTheUILanguageComeFirstThenByShownName() {
        func sorted(_ rows: [(language: String, name: String)], _ language: LanguageCode) -> [String] {
            rows.sorted { TranslationsSettingsView.tafseerPrecedes($0, $1, uiLanguage: language) }.map { $0.name }
        }
        let groups = ["Bengali", "Arabic", "Urdu", "English"].map { (language: $0, name: $0) }
        XCTAssertEqual(sorted(groups, .en), ["English", "Arabic", "Bengali", "Urdu"])
        XCTAssertEqual(sorted(groups, .ar), ["Arabic", "Bengali", "English", "Urdu"])

        let titles: [(language: String, name: String)] = [
            ("Arabic", "تفسير القرطبي"), ("English", "ابن كثير"), ("Arabic", "التفسير الميسر"),
        ]
        XCTAssertEqual(sorted(titles, .ar), ["التفسير الميسر", "تفسير القرطبي", "ابن كثير"])
    }
}
