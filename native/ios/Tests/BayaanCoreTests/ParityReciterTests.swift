// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class ParityReciterTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_parity_reciter_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeUpload(
        title: String = "rec_0412",
        surahId: UInt16? = nil,
        startAyah: UInt16? = nil,
        endAyah: UInt16? = nil,
        uploadType: UserUploadTypeKind? = nil,
        category: UserUploadCategoryKind? = nil
    ) -> UserAudioUpload {
        UserAudioUpload(
            title: title,
            surahId: surahId,
            startAyah: startAyah,
            endAyah: endAyah,
            localFilename: "a.m4a",
            fileSizeBytes: 1,
            originalFilename: "rec_0412.m4a",
            uploadType: uploadType,
            category: category,
            durationMs: 303_000
        )
    }

    @MainActor
    func testReciterUploadTextShowsNumberTagsAndLocalizedDigits() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = try UniFfiBayaanEngine(userDbPath: dir.appendingPathComponent("user.db").path)
        engine.setLanguage(.en)

        let tagged = makeUpload(surahId: 36, startAyah: 1, endAyah: 12, uploadType: .surah, category: .dua)
        XCTAssertEqual(
            ReciterUploadText.numberedTitle(tagged, displayTitle: "Ya-Sin", engine: engine),
            "36. Ya-Sin"
        )
        XCTAssertEqual(ReciterUploadText.tags(tagged, engine: engine, language: .en), ["1-12"])
        XCTAssertFalse(ReciterUploadText.subtitle(tagged, engine: engine, language: .en).contains("Untagged"))
        XCTAssertTrue(ReciterUploadText.subtitle(tagged, engine: engine, language: .en).hasSuffix(" · 5:03"))
        XCTAssertTrue(
            ReciterUploadText.matches(tagged, query: "ya-sin", displayTitle: "Ya-Sin", engine: engine)
        )

        let untagged = makeUpload(title: "rec_0412.m4a")
        XCTAssertEqual(
            ReciterUploadText.numberedTitle(untagged, displayTitle: "rec_0412", engine: engine),
            "rec_0412"
        )
        XCTAssertEqual(ReciterUploadText.subtitle(untagged, engine: engine, language: .en), "Untagged · 5:03")

        let surahWithoutType = makeUpload(surahId: 36)
        XCTAssertEqual(
            ReciterUploadText.subtitle(surahWithoutType, engine: engine, language: .en),
            "Untagged · 5:03"
        )

        let lecture = makeUpload(title: "Friday talk", uploadType: .other, category: .lecture)
        XCTAssertEqual(ReciterUploadText.subtitle(lecture, engine: engine, language: .en), "5:03")
        XCTAssertEqual(ReciterUploadText.tags(lecture, engine: engine, language: .en), ["Lecture"])

        engine.setLanguage(.ar)
        XCTAssertEqual(
            ReciterUploadText.numberedTitle(tagged, displayTitle: "يس", engine: engine),
            "٣٦. يس"
        )
        XCTAssertEqual(ReciterUploadText.verseLabel(tagged, engine: engine, language: .ar), "١-١٢")
        XCTAssertTrue(ReciterUploadText.subtitle(tagged, engine: engine, language: .ar).hasSuffix("٥:٠٣"))
    }

    @MainActor
    func testReciterUploadOptionsOfferLovedAndCollectionOnlyWithASurah() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = try UniFfiBayaanEngine(userDbPath: dir.appendingPathComponent("user.db").path)

        var performed: [ReciterUploadAction] = []
        let surahItems = ReciterUploadOptions.items(
            hasSurah: true,
            isLoved: false,
            engine: engine,
            language: .en,
            perform: { performed.append($0) }
        )
        XCTAssertEqual(
            surahItems.map(\.id),
            ["play", "organize", "queue", "love", "collection", "surah_info", "delete"]
        )
        XCTAssertEqual(surahItems.filter(\.isDestructive).map(\.id), ["delete"])
        surahItems.last?.action()
        XCTAssertEqual(performed, [.delete])

        let untaggedItems = ReciterUploadOptions.items(
            hasSurah: false,
            isLoved: false,
            engine: engine,
            language: .en,
            perform: { _ in }
        )
        XCTAssertEqual(untaggedItems.map(\.id), ["play", "organize", "queue", "delete"])
    }

    @MainActor
    func testReciterUploadDeleteRemovesTheAudioFile() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = try UniFfiBayaanEngine(userDbPath: dir.appendingPathComponent("user.db").path)
        let store = UserCollectionStore(
            engine: engine,
            uploadsDirectory: dir.appendingPathComponent("user-recitations", isDirectory: true)
        )
        let source = dir.appendingPathComponent("rec_0412.mp3")
        try Data("ID3-sample-audio-bytes".utf8).write(to: source)
        let upload = try store.importAudioFile(from: source)
        let path = store.localURL(for: upload).path
        XCTAssertTrue(FileManager.default.fileExists(atPath: path))

        _ = store.deleteUploadsCascade(ids: [upload.id])

        XCTAssertTrue(store.uploads.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
    }

    @MainActor
    func testReciterSurahOptionsOrderAndDownloadStates() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = try UniFfiBayaanEngine(userDbPath: dir.appendingPathComponent("user.db").path)
        engine.setLanguage(.en)

        var performed: [ReciterSurahAction] = []
        func items(
            hasRewayah: Bool = true,
            isDownloaded: Bool = false,
            isDownloading: Bool = false,
            canOpenMushaf: Bool = true,
            language: LanguageCode = .en
        ) -> [CollectionOptionItem] {
            ReciterSurahOptions.items(
                hasRewayah: hasRewayah,
                isLoved: false,
                isDownloaded: isDownloaded,
                isDownloading: isDownloading,
                downloadProgress: 0.45,
                canOpenMushaf: canOpenMushaf,
                engine: engine,
                language: language,
                perform: { performed.append($0) }
            )
        }

        let idle = items()
        XCTAssertEqual(
            idle.map(\.id),
            ["love", "download", "queue", "collection", "share", "surah_info", "play", "mushaf"]
        )
        XCTAssertTrue(idle.allSatisfy { !$0.isDisabled && !$0.isDestructive })
        idle[2].action()
        XCTAssertEqual(performed, [.queue])

        let downloading = items(isDownloading: true)
        XCTAssertEqual(downloading[1].label, "Downloading 45%")
        XCTAssertTrue(downloading[1].isDisabled)

        let downloaded = items(isDownloaded: true)
        XCTAssertEqual(downloaded[1].label, "Downloaded")
        XCTAssertTrue(downloaded[1].isDisabled)
        XCTAssertEqual(downloaded.filter(\.isDestructive).map(\.id), ["remove_download"])

        XCTAssertEqual(items(hasRewayah: false, canOpenMushaf: false).map(\.id), ["surah_info"])

        engine.setLanguage(.ar)
        XCTAssertTrue(items(isDownloading: true, language: .ar)[1].label.contains("٤٥"))
    }

    @MainActor
    func testReciterQueueGoesRoundToTheEarlierSurahs() {
        let all = Array(1...114)
        XCTAssertEqual(ReciterDetailView.rotatedQueue(all, startingAt: 113), [114] + Array(1...113))
        XCTAssertEqual(ReciterDetailView.rotatedQueue(all, startingAt: 0), all)
        XCTAssertEqual(ReciterDetailView.rotatedQueue([1, 2, 3], startingAt: 2), [3, 1, 2])
        XCTAssertEqual(ReciterDetailView.rotatedQueue([Int](), startingAt: 0), [])
    }

    @MainActor
    func testReciterTrackStreamsAgainAfterItsDownloadIsRemoved() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("036_rec_rw.mp3")
        try Data("audio".utf8).write(to: file)
        let remote = "https://cdn.thebayaan.com/rw/036.mp3"

        let address = try XCTUnwrap(ReciterDetailView.trackURL(remote: remote) { file })
        let track = AudioTrack(
            id: "rec-rw-36",
            source: .main,
            title: "Ya-Sin",
            subtitle: "Hafs",
            artist: "Reciter",
            url: address,
            surah: 36,
            reciterId: "rec",
            rewayahId: "rw"
        )
        XCTAssertEqual(
            BayaanAudioURLResolver.resolvePlayableURL(for: track, documentsDirectory: dir, bundledDataRoots: [])?.path,
            file.path
        )
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(
            BayaanAudioURLResolver.resolvePlayableURL(for: track, documentsDirectory: dir, bundledDataRoots: [])?
                .absoluteString,
            remote
        )

        // The player finds the download of a replaced recording (`?v=`) too.
        XCTAssertEqual(ReciterDetailView.trackURL(remote: remote + "?v=2") { file }, remote + "?v=2")
        XCTAssertEqual(ReciterDetailView.trackURL(remote: nil) { file }, file.absoluteString)
        XCTAssertNil(ReciterDetailView.trackURL(remote: nil) { nil })
    }

    // MARK: - Download All

    private func makeStatus(
        _ surah: UInt16,
        rewayatId: String = "rw1",
        state: DownloadTaskState,
        bytesDone: UInt64 = 0
    ) -> DownloadStatusModel {
        let padded = String(format: "%03d", Int(surah))
        return DownloadStatusModel(
            taskId: "surah:rec1:\(rewayatId):\(padded)",
            kind: .surahAudio,
            state: state,
            bytesDone: bytesDone,
            bytesTotal: 100,
            attempt: 1,
            retryAfterMs: nil,
            errorCode: nil,
            errorMessage: nil,
            finalPath: "/docs/\(padded)_rec1_\(rewayatId).mp3",
            updatedAtMs: 0
        )
    }

    private func byId(_ tasks: [DownloadStatusModel]) -> [String: DownloadStatusModel] {
        Dictionary(uniqueKeysWithValues: tasks.map { ($0.taskId, $0) })
    }

    @MainActor
    private func makeExecutor(in dir: URL) throws -> BayaanDownloadExecutor {
        BayaanDownloadExecutor(
            engine: try UniFfiBayaanEngine.inMemory(),
            documentsDirectory: dir,
            cachesDirectory: dir
        )
    }

    @MainActor
    private func download(_ surah: UInt16, with executor: BayaanDownloadExecutor) throws -> DownloadPlanModel {
        try executor.downloadSurah(
            serverUrl: "https://example.invalid/afs",
            reciterId: "rec1",
            rewayatId: "rw1",
            surah: surah
        )
    }

    @MainActor
    func testReciterHeroKeepsTheLastRewayahOnMyUploads() {
        XCTAssertEqual(ReciterDetailView.heroTabIndex(selected: 0, lastRewayat: 2), 2)
        XCTAssertEqual(ReciterDetailView.heroTabIndex(selected: 3, lastRewayat: 2), 3)
    }

    func testReciterActiveSurahTasksAreTheRunningOnesOfOneRewayah() {
        let tasks = byId([
            makeStatus(1, state: .completed),
            makeStatus(2, state: .downloading),
            makeStatus(3, state: .pending),
            makeStatus(4, rewayatId: "rw2", state: .downloading),
        ])
        let active = ReciterSurahTasks.active(in: tasks, reciterId: "rec1", rewayatId: "rw1")
        XCTAssertEqual(Set(active.keys), [2, 3])
        XCTAssertEqual(active[2]?.state, .downloading)
    }

    func testReciterLovedSurahsLeaveOutUploadsAndOtherRewayat() {
        func loved(_ surah: UInt16, rewayah: String, upload: String? = nil) -> LovedTrack {
            LovedTrack(
                surahId: surah,
                surahName: "",
                reciterId: "rec1",
                reciterName: "",
                rewayahId: rewayah,
                audioUrl: "",
                userRecitationId: upload
            )
        }
        let tracks = [
            loved(1, rewayah: "rw1"),
            loved(2, rewayah: "rw2"),
            loved(3, rewayah: ""),
            loved(4, rewayah: "rw1", upload: "u1"),
        ]
        XCTAssertEqual(
            ReciterSurahTasks.lovedSurahIds(in: tracks, reciterId: "rec1", rewayatId: "rw1"),
            [1, 3]
        )
    }

    func testReciterDownloadBatchProgressAndResult() {
        let ids = Set([1, 2, 3].map { makeStatus($0, state: .pending).taskId })
        var batch = ReciterDownloadBatch(taskIds: ids)

        let running = byId([
            makeStatus(1, state: .completed),
            makeStatus(2, state: .downloading, bytesDone: 50),
            makeStatus(3, state: .pending),
        ])
        XCTAssertFalse(batch.isFinished(in: running))
        XCTAssertEqual(batch.progress(in: running), 0.5, accuracy: 0.001)

        let ended = byId([
            makeStatus(1, state: .completed),
            makeStatus(2, state: .completed),
            makeStatus(3, state: .failed),
        ])
        XCTAssertTrue(batch.isFinished(in: ended))
        XCTAssertEqual(batch.result(in: ended), .finished(downloaded: 2, failed: 1))

        batch.isStopped = true
        XCTAssertEqual(batch.result(in: ended), .stopped(downloaded: 2))

        let all = byId([1, 2, 3].map { makeStatus($0, state: .completed) })
        XCTAssertEqual(ReciterDownloadBatch(taskIds: ids).result(in: all), .complete)
    }

    @MainActor
    func testReciterStoppingDownloadAllKeepsASurahPickedOnItsOwn() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let executor = try makeExecutor(in: dir)
        defer { executor.invalidate() }
        let tracker = ReciterDownloadTracker(network: NetworkStatusMonitor(autoStart: false))
        let key = ReciterDownloadTracker.Key(reciterId: "rec1", rewayatId: "rw1")

        tracker.startSurah(executor: executor, onFailure: { _ in }) {
            try download(2, with: executor)
        }
        XCTAssertNil(tracker.batches[key])
        XCTAssertFalse(tracker.stopBatch(key))

        tracker.startBatch(key, surahs: [1, 3], executor: executor) { try download($0, with: executor) }
        XCTAssertEqual(tracker.batches[key]?.taskIds.count, 2)
        XCTAssertTrue(tracker.stopBatch(key))
        XCTAssertNil(tracker.batches[key])
        XCTAssertEqual(tracker.lastSummary?.result, .stopped(downloaded: 0))
        XCTAssertEqual(executor.tasks["surah:rec1:rw1:001"]?.state, .cancelled)
        XCTAssertEqual(executor.tasks["surah:rec1:rw1:003"]?.state, .cancelled)
        XCTAssertEqual(executor.tasks["surah:rec1:rw1:002"]?.state.isTerminal, false)
    }

    @MainActor
    func testReciterFailedSurahDownloadIsReportedOnce() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let executor = try makeExecutor(in: dir)
        defer { executor.invalidate() }
        let tracker = ReciterDownloadTracker(network: NetworkStatusMonitor(autoStart: false))
        var reports: [Bool] = []
        for surah in [UInt16(1), 2] {
            tracker.startSurah(executor: executor, onFailure: { reports.append($0) }) {
                try download(surah, with: executor)
            }
        }

        executor.cancel(taskId: "surah:rec1:rw1:002")
        executor.simulateSessionTransportErrorForTesting(
            taskId: "surah:rec1:rw1:001",
            error: NSError(domain: "http", code: 404),
            httpStatus: 404
        )
        XCTAssertEqual(executor.tasks["surah:rec1:rw1:001"]?.state, .failed)
        for _ in 0 ..< 100 where reports.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(reports, [false])
    }

    @MainActor
    func testReciterDownloadsAreRefusedOffline() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let executor = try makeExecutor(in: dir)
        defer { executor.invalidate() }
        let network = NetworkStatusMonitor(autoStart: false)
        network.applyPathStatus(isOnline: false, isConnected: false)
        let tracker = ReciterDownloadTracker(network: network)
        var reports: [Bool] = []

        tracker.startSurah(executor: executor, onFailure: { reports.append($0) }) {
            try download(1, with: executor)
        }
        XCTAssertEqual(reports, [true])

        let key = ReciterDownloadTracker.Key(reciterId: "rec1", rewayatId: "rw1")
        tracker.startBatch(key, surahs: [1, 2], executor: executor) { try download($0, with: executor) }
        XCTAssertEqual(tracker.lastSummary?.result, .finished(downloaded: 0, failed: 2))
        XCTAssertTrue(executor.tasks.isEmpty)
    }

    @MainActor
    func testReciterDownloadRefusedByTheExecutorCountsAsOffline() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let executor = try makeExecutor(in: dir)
        defer { executor.invalidate() }
        let tracker = ReciterDownloadTracker(network: NetworkStatusMonitor(autoStart: false))
        var reports: [Bool] = []

        tracker.startSurah(executor: executor, onFailure: { reports.append($0) }) {
            throw BayaanDownloadExecutor.ExecutorError.offline
        }
        tracker.startSurah(executor: executor, onFailure: { reports.append($0) }) {
            throw BayaanDownloadExecutor.ExecutorError.httpStatus(404)
        }
        XCTAssertEqual(reports, [true, false])
    }

    @MainActor
    func testReciterLovedFilterKeepsTheJuzHeaders() {
        func shows(_ viewMode: SurahBrowseViewMode, isSearching: Bool) -> Bool {
            ReciterDetailView.showsJuzHeaders(viewMode: viewMode, sort: .asc, isSearching: isSearching)
        }
        XCTAssertTrue(shows(.list, isSearching: false))
        XCTAssertFalse(shows(.list, isSearching: true))
        XCTAssertFalse(shows(.card, isSearching: false))
    }

    @MainActor
    func testReciterEmptyListDependsOnlyOnSearch() {
        XCTAssertEqual(
            ReciterDetailView.surahEmptyTextKey(isSearching: true),
            "player:reciterProfile.noSurahsFound"
        )
        XCTAssertEqual(
            ReciterDetailView.surahEmptyTextKey(isSearching: false),
            "player:reciterProfile.noSurahsAvailable"
        )
    }

    @MainActor
    func testReciterTimingsUseTheCatalogueRewayahName() {
        func stream(rawName: String) -> CatalogRewayatStream {
            CatalogRewayatStream(
                id: "rw1",
                reciterId: "rec1",
                rawName: rawName,
                slug: "aldori-an-abi-amr",
                displayName: "Al-Duri (Abu Amr)",
                serverUrl: "https://example.invalid/afs"
            )
        }
        XCTAssertEqual(
            ReciterDetailView.timingRewayahName(for: stream(rawName: "Aldori A'n Abi Amr")),
            "Aldori A'n Abi Amr"
        )
        XCTAssertEqual(ReciterDetailView.timingRewayahName(for: stream(rawName: "")), "Al-Duri (Abu Amr)")
    }

    @MainActor
    func testReciterRemoveDownloadTakesTheRecordSavedWithoutARewayah() {
        XCTAssertEqual(ReciterDetailView.downloadRecordRewayatIds("rw1", firstRewayatId: "rw1"), ["rw1", ""])
        XCTAssertEqual(ReciterDetailView.downloadRecordRewayatIds("rw2", firstRewayatId: "rw1"), ["rw2"])
    }

    @MainActor
    func testReciterDownloadMessagesAreLocalized() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        func message(_ result: ReciterDownloadResult, _ language: LanguageCode) -> String {
            engine.setLanguage(language)
            return ReciterDownloadText.message(result, reciterName: "R", engine: engine, language: language)
        }
        XCTAssertEqual(message(.stopped(downloaded: 1), .en), "Downloaded 1 surah before stopping.")
        XCTAssertEqual(message(.stopped(downloaded: 12), .en), "Downloaded 12 surahs before stopping.")
        XCTAssertEqual(message(.stopped(downloaded: 2), .ar), "نُزِّلت سورتان قبل التوقف.")
        XCTAssertEqual(
            message(.finished(downloaded: 110, failed: 4), .en),
            "110 downloaded, 4 failed. Tap again to retry the rest."
        )
        XCTAssertTrue(message(.finished(downloaded: 110, failed: 4), .ar).contains("١١٠"))
        XCTAssertEqual(message(.complete, .en), "All surahs for R are now available offline.")
    }

    private func swipeTarget(
        from index: Int,
        _ x: CGFloat,
        _ y: CGFloat = 0,
        predictedX: CGFloat? = nil,
        startX: CGFloat = 200
    ) -> Int? {
        ReciterTabs.swipeTarget(
            from: index,
            rewayatCount: 3,
            startX: startX,
            translation: CGSize(width: x, height: y),
            predictedTranslation: CGSize(width: predictedX ?? x, height: y),
            pageX: 0 ... 400
        )
    }

    func testReciterSwipeMovesOneTabAndStopsAtTheEnds() {
        XCTAssertEqual(swipeTarget(from: 1, -80), 2)
        XCTAssertEqual(swipeTarget(from: 1, 80), 0)
        XCTAssertNil(swipeTarget(from: 0, 80))
        XCTAssertNil(swipeTarget(from: 3, -80))
        XCTAssertEqual(swipeTarget(from: 2, -30, predictedX: -300), 3, "a short flick counts")
        XCTAssertNil(swipeTarget(from: 2, -30))
        XCTAssertNil(swipeTarget(from: 2, -30, predictedX: 300))
    }

    func testReciterSwipeLeavesScrollingAndTheBackSwipeAlone() {
        XCTAssertNil(swipeTarget(from: 1, -80, 80))
        XCTAssertNil(swipeTarget(from: 1, 80, startX: 10))
        XCTAssertNil(swipeTarget(from: 1, -80, startX: 390), "the back swipe starts on the right in Arabic")
    }

    func testReciterSearchLeavesMyUploadsForTheLastRewayah() {
        XCTAssertEqual(ReciterTabs.searchTab(selected: 0, lastRewayat: 2, rewayatCount: 3), 2)
        XCTAssertEqual(ReciterTabs.searchTab(selected: 0, lastRewayat: 5, rewayatCount: 3), 3)
        XCTAssertEqual(ReciterTabs.searchTab(selected: 3, lastRewayat: 2, rewayatCount: 3), 3)
        XCTAssertEqual(ReciterTabs.searchTab(selected: 0, lastRewayat: 1, rewayatCount: 0), 0)
        // The page under the search stays on My Uploads, unless a tab is chosen in the search.
        XCTAssertEqual(ReciterTabs.tabUnderSearch(selected: 2, returnsToUploads: true), 0)
        XCTAssertEqual(ReciterTabs.tabUnderSearch(selected: 2, returnsToUploads: false), 2)
    }

    func testReciterSwipeOnARowIsNotATap() {
        let tapGuard = ReciterSwipeTapGuard()
        XCTAssertTrue(tapGuard.allowsTap(now: 10))
        tapGuard.setSwiping(true, now: 10)
        XCTAssertFalse(tapGuard.allowsTap(now: 60))
        tapGuard.setSwiping(false, now: 60)
        XCTAssertFalse(tapGuard.allowsTap(now: 60.1))
        XCTAssertTrue(tapGuard.allowsTap(now: 60.5))
    }
}
