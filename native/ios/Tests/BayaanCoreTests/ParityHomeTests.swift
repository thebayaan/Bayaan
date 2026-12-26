// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class HomeRecordingBackend: AudioExecutionBackend {
    var loads: [(surah: UInt16?, startPositionMs: UInt64)] = []

    func execute(effect: AudioEffect) {
        if case let .loadAndPlay(_, track, startPositionMs, _) = effect {
            loads.append((track.surah, startPositionMs))
        }
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 { 0 }
}

final class ParityHomeTests: XCTestCase {
    private func row(
        _ id: String,
        reciter: String,
        surah: UInt16 = 1,
        upload: String? = nil,
        at updatedAtMs: Int64 = 0
    ) -> ListeningHistoryRecord {
        ListeningHistoryRecord(
            id: id,
            reciterId: reciter,
            rewayatId: "rw",
            surahNumber: surah,
            isUserUpload: upload != nil,
            userRecitationId: upload,
            updatedAtMs: updatedAtMs
        )
    }

    private func stream(_ id: String, surahs: [UInt16] = []) -> CatalogRewayatStream {
        CatalogRewayatStream(
            id: id,
            reciterId: "rec",
            rawName: "Hafs",
            slug: "hafs",
            displayName: "Hafs",
            serverUrl: "https://example.com/\(id)",
            surahList: surahs
        )
    }

    private func reciter(_ rewayat: [CatalogRewayatStream]) -> CatalogReciter {
        CatalogReciter(
            id: "rec",
            name: "Test Reciter",
            nameArabic: nil,
            slug: "test-reciter",
            imageUrl: nil,
            date: nil,
            rewayat: rewayat
        )
    }

    private func surah(_ id: UInt16) -> SurahMeta {
        SurahMeta(
            id: id,
            name: "Surah \(id)",
            nameArabic: "",
            translatedNameEnglish: "",
            revelationPlace: .makkah,
            versesCount: 10,
            startPage: 1,
            endPage: 1,
            juzStart: 1
        )
    }

    // MARK: - Continue Listening cards

    func testHomeRecentsKeepOneNewestCardPerReciterAndPerUpload() {
        let rows = [
            row("a-3", reciter: "a", surah: 3),
            row("upload-u1", reciter: "a", surah: 2, upload: "u1"),
            row("a-2", reciter: "a", surah: 2),
            row("b-1", reciter: "b"),
            row("upload:u1", reciter: "a", surah: 2, upload: "u1"),
            row("a:rw:3", reciter: "a", surah: 3),
        ]
        XCTAssertEqual(HomeRecents.collapse(rows).map(\.id), ["a-3", "upload-u1", "b-1"])
    }

    func testHomeRecentsShowAtMostTenCards() {
        let rows = (1...12).map { row("r\($0)", reciter: "r\($0)") }
        XCTAssertEqual(HomeRecents.collapse(rows).map(\.id), rows.prefix(10).map(\.id))
    }

    func testRemovingHomeRecentCoversEveryRowOfItsReciterOrUpload() {
        let rows = [
            row("a-3", reciter: "a", surah: 3),
            row("upload-u1", reciter: "a", upload: "u1"),
            row("a:rw:3", reciter: "a", surah: 3),
            row("b-1", reciter: "b"),
            row("upload:u1", reciter: "a", upload: "u1"),
        ]
        XCTAssertEqual(HomeRecents.rowIds(sharingCardWith: "a-3", in: rows), ["a-3", "a:rw:3"])
        XCTAssertEqual(HomeRecents.rowIds(sharingCardWith: "upload-u1", in: rows), ["upload-u1", "upload:u1"])
        XCTAssertEqual(HomeRecents.rowIds(sharingCardWith: "gone", in: rows), ["gone"])
    }

    // MARK: - Resume queue

    func testHomeResumeQueuesWholeRewayahFromTheTappedSurah() {
        let all = (1...114).map { surah(UInt16($0)) }
        let complete = HomeRecents.resumeOrder(startingAt: 36, surahList: [], allSurahs: all).map(\.id)
        XCTAssertEqual(complete.count, 114)
        XCTAssertEqual(complete.first, 36)
        XCTAssertEqual(complete[1], 37)
        XCTAssertEqual(complete.last, 35)

        let partial = HomeRecents.resumeOrder(startingAt: 67, surahList: [114, 1, 67], allSurahs: all)
        XCTAssertEqual(partial.map(\.id), [67, 114, 1])

        let unlisted = HomeRecents.resumeOrder(startingAt: 2, surahList: [1, 67], allSurahs: all)
        XCTAssertEqual(unlisted.map(\.id), [2])
    }

    func testHomeResumeNeverSubstitutesAnotherRewayah() {
        let subject = reciter([stream("first"), stream("second")])
        XCTAssertEqual(HomeRecents.stream(rewayatId: "second", in: subject)?.id, "second")
        XCTAssertEqual(HomeRecents.stream(rewayatId: nil, in: subject)?.id, "first")
        XCTAssertEqual(HomeRecents.stream(rewayatId: "", in: subject)?.id, "first")
        XCTAssertNil(HomeRecents.stream(rewayatId: "withdrawn", in: subject))
    }

    // MARK: - Playback

    @MainActor
    private func makePlayer() throws -> (UniFfiBayaanEngine, BayaanAudioPlayer, HomeRecordingBackend) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_parity_home_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suiteName = "com.bayaan.tests.parity_home.\(UUID().uuidString)"
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }

        let engine = try UniFfiBayaanEngine(userDbPath: dir.appendingPathComponent("user.db").path)
        let backend = HomeRecordingBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)),
            sessionPersistenceKey: "test.parity_home.session"
        )
        return (engine, player, backend)
    }

    @MainActor
    func testHomeResumeStartsWhereTheCardSaysNotAtAnotherRewayahsPosition() throws {
        let (engine, player, backend) = try makePlayer()
        let subject = reciter([stream("first", surahs: [1, 67, 68]), stream("second")])

        func resume(_ rewayatId: String, at positionMs: UInt64) {
            HomeRecents.resume(
                surahId: 67,
                reciter: subject,
                rewayatId: rewayatId,
                startPositionMs: positionMs,
                engine: engine,
                player: player,
                language: .en
            )
        }

        resume("second", at: 90_000)
        XCTAssertEqual(backend.loads.last?.startPositionMs, 90_000)

        resume("first", at: 0)
        XCTAssertEqual(backend.loads.last?.surah, 67)
        XCTAssertEqual(backend.loads.last?.startPositionMs, 0)
        XCTAssertEqual(player.queueTracks.map(\.surah), [67, 68, 1])

        let loadCount = backend.loads.count
        resume("withdrawn", at: 0)
        XCTAssertEqual(backend.loads.count, loadCount)
    }

    @MainActor
    func testHomeRandomRecitationAnnouncesThePickAndStartsAtItsBeginning() throws {
        let (engine, player, backend) = try makePlayer()
        let track = AudioTrack(
            id: "rec-rw-67",
            source: .main,
            title: "Al-Mulk",
            subtitle: "",
            artist: "Test Reciter",
            url: "https://example.com/067.mp3",
            durationMs: 240_000,
            surah: 67,
            reciterId: "rec",
            rewayahId: "rw"
        )
        player.loadQueue(source: .main, tracks: [track], startPositionMs: 60_000)
        XCTAssertEqual(player.savedPositionMs(for: track), 60_000)

        HomeRandomRecitation.play([track], tapId: "1", engine: engine, player: player, language: .en)
        let notice = try XCTUnwrap(player.activeNotice)
        XCTAssertEqual(notice.preset, .done)
        XCTAssertTrue(notice.title.contains("Al-Mulk"))
        XCTAssertTrue(notice.title.contains("Test Reciter"))
        XCTAssertEqual(backend.loads.last?.startPositionMs, 0)

        let loadCount = backend.loads.count
        HomeRandomRecitation.play([], tapId: "2", engine: engine, player: player, language: .en)
        XCTAssertEqual(player.activeNotice?.preset, .error)
        XCTAssertNotEqual(player.activeNotice?.id, notice.id)
        XCTAssertEqual(backend.loads.count, loadCount)
    }

    // MARK: - Card text

    private func namedRow(
        upload: String? = nil,
        surah: UInt16? = 67,
        title: String? = nil,
        artist: String? = nil
    ) -> ListeningHistoryRecord {
        ListeningHistoryRecord(
            id: "row",
            reciterId: "0a1b-raw-id",
            rewayatId: "rw",
            surahNumber: surah,
            isUserUpload: upload != nil,
            userRecitationId: upload,
            titleOverride: title,
            artistOverride: artist,
            updatedAtMs: 0
        )
    }

    func testHomeRecentCatalogueCardUsesTheCurrentLanguageNotTheSavedNames() {
        let subject = CatalogReciter(
            id: "0a1b-raw-id",
            name: "Test Reciter",
            nameArabic: "قارئ",
            slug: "test-reciter",
            rewayat: []
        )
        let row = namedRow(title: "Al-Mulk", artist: "Test Reciter")
        XCTAssertEqual(
            HomeRecentCardText.reciterName(for: row, reciter: subject, engine: nil, language: .ar),
            "قارئ"
        )
        XCTAssertEqual(HomeRecentCardText.surahTitle(for: row, surahName: "الملك"), "الملك")
        XCTAssertEqual(
            HomeRecentCardText.surahTitle(for: namedRow(surah: nil, title: "Al-Mulk"), surahName: "?"),
            "Al-Mulk"
        )
    }

    func testHomeRecentCardOfAnUnknownReciterNeverShowsTheRawId() {
        func name(_ row: ListeningHistoryRecord, _ language: LanguageCode) -> String {
            HomeRecentCardText.reciterName(for: row, reciter: nil, engine: nil, language: language)
        }
        XCTAssertEqual(name(namedRow(artist: "Saved Name"), .en), "Saved Name")
        XCTAssertEqual(name(namedRow(), .en), "Reciter")
        XCTAssertEqual(name(namedRow(artist: ""), .ar), "القارئ")
    }

    func testHomeRecentUploadCardKeepsItsOwnNamesAndFallsBackToMyRecitations() {
        let tagged = namedRow(upload: "u1", title: "Night prayer", artist: "My Imam")
        XCTAssertEqual(
            HomeRecentCardText.reciterName(for: tagged, reciter: reciter([]), engine: nil, language: .en),
            "My Imam"
        )
        XCTAssertEqual(HomeRecentCardText.surahTitle(for: tagged, surahName: "Al-Mulk"), "Night prayer")

        let untagged = namedRow(upload: "u1")
        XCTAssertEqual(
            HomeRecentCardText.reciterName(for: untagged, reciter: nil, engine: nil, language: .en),
            "My Recitations"
        )
        XCTAssertEqual(
            HomeRecentCardText.reciterName(for: untagged, reciter: nil, engine: nil, language: .ar),
            "تلاواتي"
        )
        XCTAssertEqual(
            HomeRecentCardText.surahTitle(for: untagged, surahName: "Al-Mulk", uploadTitle: "file.mp3"),
            "file.mp3"
        )
    }

    func testHomeRecentCardPrefersThePlayersDurationToALongerGuess() {
        XCTAssertEqual(HomeRecentCardText.durationMs(live: 15_000, saved: 32_000), 15_000)
        XCTAssertEqual(HomeRecentCardText.durationMs(live: 0, saved: 32_000), 32_000)
        XCTAssertEqual(HomeRecentCardText.durationMs(live: nil, saved: 32_000), 32_000)
    }

    // MARK: - Layout and launch session

    func testHomeUsesTheTabletLayoutOnEveryIPadPane() {
        XCTAssertTrue(HomeShelfSizing.usesTabletLayout(paneWidth: 656, isPad: true))
        XCTAssertTrue(HomeShelfSizing.usesTabletLayout(paneWidth: 700, isPad: false))
        XCTAssertFalse(HomeShelfSizing.usesTabletLayout(paneWidth: 430, isPad: false))
    }

    func testHomeSeedIsFixedForTheLaunchAndCanBeSetByArgument() {
        XCTAssertEqual(HomeSession.seed, HomeSession.seed)
        let now = Date(timeIntervalSince1970: 12)
        XCTAssertEqual(HomeSession.makeSeed(arguments: ["app", "-BayaanHomeSeed", "4"], now: now), 4)
        XCTAssertEqual(HomeSession.makeSeed(arguments: ["app", "-BayaanHomeSeed"], now: now), 12_000)
    }

    @MainActor
    func testHomeOpenCountIncludesThisLaunchAndCountsItOnce() throws {
        let (engine, _, _) = try makePlayer()
        for expected: UInt32 in 1...5 {
            XCTAssertEqual(HomeSession.recordOpen(engine: engine), expected)
        }
        let first = HomeSession.openCount(engine: engine)
        XCTAssertEqual(HomeSession.openCount(engine: engine), first)
    }

    @MainActor
    func testHomeResumeReportsWhenNothingCanPlay() throws {
        let (engine, player, backend) = try makePlayer()
        let started = HomeRecents.resume(
            surahId: 67,
            reciter: reciter([stream("first")]),
            rewayatId: "withdrawn",
            startPositionMs: 0,
            engine: engine,
            player: player,
            language: .en
        )
        XCTAssertFalse(started)
        XCTAssertTrue(backend.loads.isEmpty)
        XCTAssertEqual(HomeRecents.failureNotice(engine: engine, language: .en).preset, .error)
    }

    func testHomeResumeOfARecitationHeardToItsEndStartsAgain() {
        XCTAssertEqual(HomeRecents.resumePositionMs(positionMs: 15_000, durationMs: 15_000), 0)
        XCTAssertEqual(HomeRecents.resumePositionMs(positionMs: 12_000, durationMs: 15_000), 0)
        XCTAssertEqual(HomeRecents.resumePositionMs(positionMs: 6_000, durationMs: 15_000), 6_000)
        XCTAssertEqual(HomeRecents.resumePositionMs(positionMs: 6_000, durationMs: 0), 6_000)
        XCTAssertEqual(
            HomeRecents.resumePositionMs(positionMs: 90_000, durationMs: 15_000),
            90_000,
            "A position beyond a guessed duration is not the end"
        )
    }

    // MARK: - Feed refresh

    func testHomeOwesARefreshThatLeavingTheScreenCancelled() {
        var state = HomeFeedRefreshState()
        let cancelled = state.start()
        state.suspend()
        XCTAssertTrue(state.isPending)
        XCTAssertFalse(state.finish(generation: cancelled, loaded: true))
        XCTAssertFalse(state.finish(generation: cancelled, loaded: false))
        XCTAssertFalse(state.hasFailed, "A cancelled refresh is not a failure")
        XCTAssertTrue(state.isPending)

        let rerun = state.start()
        XCTAssertFalse(state.isPending)
        XCTAssertTrue(state.finish(generation: rerun, loaded: true))
        state.suspend()
        XCTAssertFalse(state.isPending, "A finished refresh is not repeated")
    }

    func testHomeFailedRefreshIsNotShownAndIsOwedOnReturn() {
        var state = HomeFeedRefreshState()
        let failed = state.start()
        XCTAssertFalse(state.finish(generation: failed, loaded: false))
        XCTAssertTrue(state.hasFailed)
        XCTAssertTrue(state.isPending)

        let retry = state.start()
        XCTAssertFalse(state.hasFailed)
        XCTAssertTrue(state.finish(generation: retry, loaded: true))
        XCTAssertFalse(state.isPending)
    }

    func testHomeIgnoresARefreshThatANewerOneReplaced() {
        var state = HomeFeedRefreshState()
        let old = state.start()
        let new = state.start()
        XCTAssertFalse(state.finish(generation: old, loaded: true))
        XCTAssertTrue(state.isRunning)
        XCTAssertTrue(state.finish(generation: new, loaded: true))
    }

    @MainActor
    func testHomeLibraryTokenFollowsDownloadedReciters() throws {
        let (engine, _, _) = try makePlayer()
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_parity_home_docs_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: dir)
        let before = HomeCollectionReactivityToken(store: store)

        store.recordDownloadedSurah(
            reciterId: "rec",
            rewayatId: "rw",
            surahNumber: 1,
            localFileURL: dir.appendingPathComponent("001.mp3")
        )
        let after = HomeCollectionReactivityToken(store: store)
        XCTAssertEqual(after.downloadedReciterIds, ["rec"])
        XCTAssertNotEqual(before, after)

        store.deleteDownloadedSurah(reciterId: "rec", rewayatId: "rw", surahNumber: 1)
        XCTAssertEqual(HomeCollectionReactivityToken(store: store), before)
    }

    // MARK: - Cards

    @MainActor
    func testHomeClockAttachmentStopsUpdatesFromItsOwnClock() {
        let clock = PlaybackTimeClock()
        var positions: [UInt64] = []
        let attachment = HomeClockAttachment(to: clock) { position, _ in positions.append(position) }
        clock.update(positionMs: 1_000, durationMs: 5_000)
        XCTAssertEqual(positions, [0, 1_000])

        attachment.detach()
        clock.update(positionMs: 2_000, durationMs: 5_000)
        XCTAssertEqual(positions, [0, 1_000])
    }

    @MainActor
    func testHomeRemainingTimeUsesTheUnitsOfTheLanguage() throws {
        let (engine, _, _) = try makePlayer()
        func label(_ rust: String, _ language: LanguageCode) -> String {
            HomeRecentCardText.remainingTime(rust, engine: engine, language: language)
        }

        engine.setLanguage(.en)
        XCTAssertEqual(label("12m", .en), "12m")

        engine.setLanguage(.ar)
        XCTAssertEqual(label("45s", .ar), "\(engine.formatNumber(45)) ث")
        XCTAssertEqual(label("12m", .ar), "\(engine.formatNumber(12)) د")
        XCTAssertEqual(label("1h", .ar), "\(engine.formatNumber(1)) س")
        XCTAssertEqual(label("—", .ar), "—")
    }

    @MainActor
    func testHomePortraitUsesTheCataloguePhotoWhenThereIsOne() {
        XCTAssertEqual(
            HomeReciterPortraitView.catalogPhotoURL("https://example.com/a.jpg")?.absoluteString,
            "https://example.com/a.jpg"
        )
        XCTAssertNil(HomeReciterPortraitView.catalogPhotoURL(""))
        XCTAssertNil(HomeReciterPortraitView.catalogPhotoURL(nil))
    }

    func testTheAdhkarReaderKeepsItsStartUntilTheListIsThere() {
        XCTAssertEqual(DhikrReaderPagerScreen.startIndex(3, itemCount: 0), 3)
        XCTAssertEqual(DhikrReaderPagerScreen.startIndex(3, itemCount: 23), 3)
        XCTAssertEqual(DhikrReaderPagerScreen.startIndex(30, itemCount: 23), 22)
        XCTAssertEqual(DhikrReaderPagerScreen.startIndex(-1, itemCount: 0), 0)
    }

    func testTheLastRemovedDhikrDoesNotComeBackInTheReader() {
        let list = ["78", "81"].map { id in
            DhikrItem(id: id, categoryId: "c", arabic: id, translation: "", transliteration: "", repeatCount: 1)
        }
        let start = DhikrReaderStart(index: 1, items: list)
        let ids = list.map(\.id)
        XCTAssertEqual(start.shownItems(savedNow: [], savedIds: ids), list, "The list has not arrived yet")
        XCTAssertEqual(start.shownItems(savedNow: [list[0]], savedIds: [ids[0]]), [list[0]])
        XCTAssertEqual(start.shownItems(savedNow: [], savedIds: [String]()), [])
    }
}
