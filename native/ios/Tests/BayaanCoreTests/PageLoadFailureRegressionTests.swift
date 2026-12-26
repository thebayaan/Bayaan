// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class PageLoadFailureSilentBackend: AudioExecutionBackend {
    func execute(effect: BayaanCoreModels.AudioEffect) {}
    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}

/// A build of the reading list's rows that fails for the pages it is told to.
private final class PageLoadFailureRows: @unchecked Sendable {
    private let lock = NSLock()
    private var unreadable: Set<UInt16>
    private var asked: [UInt16] = []

    init(unreadable: Set<UInt16>) {
        self.unreadable = unreadable
    }

    var builds: [UInt16] { lock.withLock { asked } }

    func repair() {
        lock.withLock { unreadable = [] }
    }

    var build: ReadingListRowLoader.Build {
        { page, _, _ in
            let fails = self.lock.withLock {
                self.asked.append(page)
                return self.unreadable.contains(page)
            }
            let row = VerseByVerseRowItem(
                verseKey: VerseKey(surah: 2, ayah: page),
                arabicText: "",
                translations: [],
                wbwWords: [],
                isSurahStart: false,
                showBismillah: false
            )
            return ReadingListPageContent(rows: fails ? [] : [row], shadedThemeVerses: [])
        }
    }
}

/// Pages that cannot be read say so and can be read again, on the mushaf and in the reading list.
final class PageLoadFailureRegressionTests: XCTestCase {
    /// An engine without the mushaf databases: every read of a page fails.
    @MainActor
    private func makeStore(engine: UniFfiBayaanEngine) -> MushafReaderStore {
        let player = BayaanAudioPlayer(engine: engine, backend: PageLoadFailureSilentBackend())
        return MushafReaderStore(
            engine: engine,
            player: player,
            initialPage: 5,
            deferInitialLoad: true,
            loadReciterCatalog: false
        )
    }

    // MARK: - Mushaf pages

    @MainActor
    func testUnreadablePagesAreMarkedAndSayWhy() async throws {
        let store = makeStore(engine: try UniFfiBayaanEngine.inMemory())
        XCTAssertNil(store.loadFailure(ofPage: 5))

        store.loadWindowAround(5)
        await store.awaitPendingLoads()

        XCTAssertEqual(store.failedPages, store.activeWindowPages(centerPage: 5))
        let failure = try XCTUnwrap(store.loadFailure(ofPage: 5))
        XCTAssertFalse(failure.title.isEmpty)
        XCTAssertNotNil(failure.message)
        XCTAssertFalse(failure.retryLabel.isEmpty)
    }

    @MainActor
    func testTryAgainReadsThePageAgain() async throws {
        let store = makeStore(engine: try UniFfiBayaanEngine.inMemory())
        store.loadWindowAround(5)
        await store.awaitPendingLoads()
        let dispatched = store.windowHydrationDispatchCount

        try XCTUnwrap(store.loadFailure(ofPage: 5)).retry()
        XCTAssertNil(store.loadFailure(ofPage: 5))
        XCTAssertEqual(store.windowHydrationDispatchCount, dispatched + 1)

        await store.awaitPendingLoads()
        XCTAssertTrue(store.failedPages.contains(5))
    }

    @MainActor
    func testCancelledLoadIsNotAFailure() async throws {
        let store = makeStore(engine: try UniFfiBayaanEngine.inMemory())
        store.loadWindowAround(5)
        let load = store.windowHydrationTask
        store.cancelPendingWork()
        await load?.value

        XCTAssertEqual(store.failedPages, [])
    }

    @MainActor
    func testPagesLeftBehindAndOtherTextsLoseTheirMarks() async throws {
        let store = makeStore(engine: try UniFfiBayaanEngine.inMemory())
        store.loadWindowAround(5)
        await store.awaitPendingLoads()

        store.loadWindowAround(100)
        XCTAssertEqual(store.failedPages, [])
        await store.awaitPendingLoads()
        XCTAssertTrue(store.failedPages.contains(100))

        store.setRewayah(.warsh)
        XCTAssertEqual(store.failedPages, [])
        await store.awaitPendingLoads()
    }

    @MainActor
    func testAPageThatLoadsLosesItsMark() async throws {
        let store = makeStore(engine: try Self.openStagedAssets())
        store.failedPages = [5]
        store.loadWindowAround(5)
        await store.awaitPendingLoads()

        XCTAssertNotNil(store.loadedPages[5])
        XCTAssertEqual(store.failedPages, [])
    }

    // MARK: - Reading list

    @MainActor
    func testReadingListPageGoesFromLoadingToFailedToReady() async {
        let rows = PageLoadFailureRows(unreadable: [42])
        let loader = ReadingListRowLoader()
        loader.configure(key: Self.key(), build: rows.build)
        XCTAssertEqual(loader.state(of: 42), .loading)

        loader.focus(on: 42, radius: 1, totalPages: 604)
        await loader.waitUntilIdle()
        XCTAssertEqual(loader.state(of: 42), .failed)
        XCTAssertEqual(loader.state(of: 43), .ready)
        // The failed page is not asked for over and over.
        loader.focus(on: 42, radius: 1, totalPages: 604)
        await loader.waitUntilIdle()
        XCTAssertEqual(rows.builds, [42, 43, 41])

        rows.repair()
        loader.retry(42)
        XCTAssertEqual(loader.state(of: 42), .loading)
        await loader.waitUntilIdle()
        XCTAssertEqual(loader.state(of: 42), .ready)
    }

    @MainActor
    func testRefreshedPageKeepsItsRowsAndOtherSettingsClearFailures() async {
        let rows = PageLoadFailureRows(unreadable: [43])
        let loader = ReadingListRowLoader()
        loader.configure(key: Self.key(), build: rows.build)
        loader.focus(on: 42, radius: 1, totalPages: 604)
        await loader.waitUntilIdle()

        rows.repair()
        loader.configure(key: Self.key(tajweedEnabled: true), build: rows.build)
        XCTAssertEqual(loader.state(of: 42), .ready)
        XCTAssertFalse(loader.rows(on: 42).isEmpty)
        XCTAssertEqual(loader.state(of: 43), .loading)

        loader.focus(on: 42, radius: 1, totalPages: 604)
        await loader.waitUntilIdle()
        XCTAssertEqual(loader.state(of: 43), .ready)
    }

    /// Without its verse units a rewayah's rows would carry Hafs numbers under its name.
    func testRewayahWithoutVerseUnitsHasNoRows() throws {
        struct Unreadable: Error {}
        let adapter = LiveRustMushafStudyAdapter(rust: try Self.openStagedAssets())
        func rows(_ rewayah: RewayahId) throws -> [VerseByVerseRowItem] {
            try XCTUnwrap(ReadingListRowBuilder.content(
                page: 3,
                key: Self.key(rewayah: rewayah),
                dataSource: adapter,
                canceller: MushafOperationCanceller(),
                verseUnits: { _ in throw Unreadable() }
            )).rows
        }

        XCTAssertTrue(try rows(.warsh).isEmpty)
        XCTAssertFalse(try rows(.hafs).isEmpty)
    }

    // MARK: - Fixtures

    private static func openStagedAssets() throws -> UniFfiBayaanEngine {
        let assets = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("assets-linked")
        guard FileManager.default.fileExists(atPath: assets.appendingPathComponent("mushaf").path) else {
            throw XCTSkip("needs the staged mushaf assets")
        }
        return try UniFfiBayaanEngine.openAssetsDir(assets.path)
    }

    private static func key(rewayah: RewayahId = .hafs, tajweedEnabled: Bool = false) -> ReadingListContentKey {
        ReadingListContentKey(
            script: .madani1405,
            rewayah: rewayah,
            totalPages: 604,
            isDark: false,
            tajweedEnabled: tajweedEnabled,
            showThemes: false,
            translationIds: ["saheeh"],
            language: .en,
            showTransliteration: false,
            showInlineWords: false
        )
    }
}
