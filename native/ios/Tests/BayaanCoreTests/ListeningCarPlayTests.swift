// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class CarPlayRecordingBackend: AudioExecutionBackend {
    var effects: [AudioEffect] = []

    func execute(effect: AudioEffect) {
        effects.append(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 { 0 }

    var lastLoad: (track: AudioTrack, startPositionMs: UInt64)? {
        for effect in effects.reversed() {
            if case let .loadAndPlay(_, track, startPositionMs, _) = effect {
                return (track, startPositionMs)
            }
        }
        return nil
    }

    var seekCount: Int {
        effects.filter { effect in
            if case .seekToMs = effect { return true }
            return false
        }.count
    }
}

/// What a CarPlay tap puts in the player, checked against the rows of the same Rust snapshot.
@MainActor
final class ListeningCarPlayTests: XCTestCase {
    private struct Car {
        let engine: any BayaanEngineProtocol
        let player: BayaanAudioPlayer
        let backend: CarPlayRecordingBackend
        let controller: BayaanCarSnapshotController
        let documents: URL

        @MainActor
        func play(_ item: CarItemModel) throws {
            guard case let .play(request) = item.action else {
                return XCTFail("\(item.id) is not playable")
            }
            controller.execute(playRequest: request)
        }

        @MainActor
        func snapshot() throws -> CarSnapshotModel {
            try XCTUnwrap(controller.refreshSnapshot(time: ListeningCarPlayTests.time, allowWhenDisconnected: true))
        }
    }

    // A Wednesday morning, outside the Friday and bedtime windows.
    private nonisolated static let time = LocalTimeContext(
        nowUnixMs: 1_797_426_000_000,
        localYmd: "2026-12-16",
        localHour: 10,
        localWeekday: 4,
        tzOffsetMinutes: 0
    )

    /// `full` has a three-surah rewayah listed before its complete one.
    private static let catalogue: String = {
        let all = (1 ... 114).map(String.init).joined(separator: ",")
        func rewayah(_ id: String, _ surahs: String, _ total: Int) -> String {
            #"{"id":"\#(id)","name":"Hafs A'n Assem","style":"murattal","server":"https://example.com/\#(id)/","surah_total":\#(total),"surah_list":[\#(surahs)]}"#
        }
        let full = #"{"id":"full","name":"Full Reciter","rewayat":[\#(rewayah("short", "1,36,114", 3)),\#(rewayah("complete", all, 114))]}"#
        let other = #"{"id":"other","name":"Other Reciter","rewayat":[\#(rewayah("other-rw", all, 114))]}"#
        return "[\(full),\(other)]"
    }()

    private func makeCar() throws -> Car {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        XCTAssertEqual(try engine.loadRecitersJson(Self.catalogue), 2)
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_car_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "bayaan.car.tests.\(UUID().uuidString)"
        addTeardownBlock {
            try? FileManager.default.removeItem(at: root)
            UserDefaults().removePersistentDomain(forName: suite)
        }
        let backend = CarPlayRecordingBackend()
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
            audioSessionCoordinator: coordinator,
            documentsDirectory: root,
            sessionPersistenceDefaults: try XCTUnwrap(UserDefaults(suiteName: suite))
        )
        let controller = BayaanCarSnapshotController(
            engine: engine,
            player: player,
            overrideStorageDirectoryURL: root.appendingPathComponent("car", isDirectory: true)
        )
        return Car(engine: engine, player: player, backend: backend, controller: controller, documents: root)
    }

    private func recordHistory(
        _ engine: any BayaanEngineProtocol,
        surah: UInt16,
        rewayatId: String = "complete",
        positionMs: UInt64,
        durationMs: UInt64 = 7_200_000,
        uploadId: String? = nil,
        at updatedAtMs: Int64
    ) throws {
        try engine.recordListeningHistory(
            ListeningHistoryRecord(
                id: uploadId.map { "upload-\($0)" } ?? "full-\(rewayatId)-\(surah)",
                reciterId: uploadId == nil ? "full" : "user-upload",
                rewayatId: uploadId == nil ? rewayatId : nil,
                surahNumber: surah,
                positionMs: positionMs,
                durationMs: durationMs,
                isUserUpload: uploadId != nil,
                userRecitationId: uploadId,
                playCount: 1,
                updatedAtMs: updatedAtMs
            ),
            // Only a play adds the row of an upload; a saved position updates one that is there.
            incrementPlays: uploadId != nil
        )
    }

    private func surahOnRow(_ item: CarItemModel) throws -> UInt16 {
        var surah: UInt16?
        if case let .surah(surahId) = item.artwork {
            surah = surahId
        }
        return try XCTUnwrap(surah, "\(item.id) has no surah artwork")
    }

    private func assertEveryRowPlaysItself(_ car: Car, listId: String, rows expected: [UInt16]) throws {
        let list = try XCTUnwrap(try car.snapshot().lists.first(where: { $0.id == listId }))
        XCTAssertEqual(try list.items.map(surahOnRow), expected)
        for item in list.items {
            try car.play(item)
            XCTAssertEqual(car.player.playbackState.currentTrack?.surah, try surahOnRow(item), item.id)
            XCTAssertEqual(car.player.playbackState.currentTrack?.artist, item.subtitle, item.id)
            XCTAssertEqual(car.player.queueTracks.count, expected.count)
        }
    }

    // MARK: - Lists

    func testPlaylistRowsPlayTheSurahOnTheRow() throws {
        let car = try makeCar()
        try car.engine.createPlaylist(
            UserPlaylistRecord(id: "pl", name: "Mine", createdAtMs: 1, updatedAtMs: 1)
        )
        // An upload and a reciter who left the catalogue sit between the rows the car shows.
        let rows: [(surah: UInt16, reciter: String, upload: String?)] = [
            (67, "full", nil), (18, "other", "upload"), (36, "other", nil), (2, "gone", nil), (55, "full", nil),
        ]
        for (index, row) in rows.enumerated() {
            try car.engine.addPlaylistTrack(
                PlaylistTrackRecord(
                    id: "item-\(index)",
                    playlistId: "pl",
                    surahNumber: row.surah,
                    reciterId: row.reciter,
                    rewayatId: row.reciter == "full" ? "complete" : "other-rw",
                    userRecitationId: row.upload,
                    orderIndex: UInt32(index),
                    addedAtMs: Int64(index)
                )
            )
        }
        try assertEveryRowPlaysItself(car, listId: "playlist:pl", rows: [67, 36, 55])
    }

    func testLovedRowsSkipUploadsAndUnknownReciters() throws {
        let car = try makeCar()
        let loved: [(surah: UInt16, reciter: String, rewayah: String, upload: String?)] = [
            (1, "full", "complete", nil), (36, "other", "other-rw", nil),
            (2, "gone", "gone-rw", nil), (67, "full", "complete", nil), (18, "gone", "", "my-upload"),
        ]
        for (index, entry) in loved.enumerated() {
            try car.engine.toggleFavoriteSurah(
                surahNumber: entry.surah,
                reciterId: entry.reciter,
                rewayatId: entry.rewayah,
                userRecitationId: entry.upload,
                nowMs: Int64(1_000 + index)
            )
        }
        try assertEveryRowPlaysItself(car, listId: "loved", rows: [67, 36, 1])

        car.controller.execute(playRequest: .loved(shuffle: true, startIndex: nil))
        XCTAssertEqual(Set(car.player.queueTracks.compactMap(\.surah)), [1, 36, 67])
    }

    func testSystemPlaylistRowsMatchAReciterWithAnIncompleteRewayah() throws {
        let car = try makeCar()
        // The snapshot's specs already hold only what the top rewayah has, so their full length is
        // read while the complete one is on top.
        try recordHistory(car.engine, surah: 36, positionMs: 0, at: 500)
        let full = Dictionary(uniqueKeysWithValues: try car.snapshot().systemPlaylists.map { ($0.id, $0.surahIds) })
        try recordHistory(car.engine, surah: 36, rewayatId: "short", positionMs: 0, at: 1_000)
        let snapshot = try car.snapshot()
        var checked = 0
        for playlist in snapshot.systemPlaylists {
            let expected = playlist.surahIds
            guard !expected.isEmpty, expected.count < (full[playlist.id]?.count ?? 0) else { continue }
            XCTAssertTrue(expected.allSatisfy { [1, 36, 114].contains($0) }, playlist.id)
            try assertEveryRowPlaysItself(car, listId: "system:\(playlist.id)", rows: expected)
            XCTAssertEqual(car.player.playbackState.currentTrack?.rewayahId, "short")
            // The taps above are plays of "short" as well, so the top rewayah does not change.
            checked += 1
        }
        XCTAssertGreaterThan(checked, 0)
    }

    func testSystemPlaylistRowsKeepTheRewayahTheyWereListedWith() throws {
        let car = try makeCar()
        car.controller.setCarConnected(true)
        defer { car.controller.setCarConnected(false) }
        try recordHistory(car.engine, surah: 36, rewayatId: "short", positionMs: 0, at: 1_000)
        let list = try XCTUnwrap(
            try car.snapshot().lists.first(where: { $0.id.hasPrefix("system:") && !$0.items.isEmpty })
        )
        // The phone played another rewayah since; the car still shows these rows.
        try recordHistory(car.engine, surah: 36, positionMs: 0, at: 2_000)
        let row = try XCTUnwrap(list.items.last)
        try car.play(row)
        XCTAssertEqual(car.player.playbackState.currentTrack?.rewayahId, "short")
        XCTAssertEqual(car.player.playbackState.currentTrack?.surah, try surahOnRow(row))
        XCTAssertEqual(car.player.queueTracks.count, list.items.count)
    }

    /// Without a car no row is on show, and nothing keeps the last snapshot up to date.
    func testSiriPlaysASystemPlaylistByTheLatestReciterWithoutACar() throws {
        let car = try makeCar()
        try recordHistory(car.engine, surah: 36, rewayatId: "short", positionMs: 0, at: 1_000)
        let playlist = try XCTUnwrap(try car.snapshot().systemPlaylists.first { !$0.surahIds.isEmpty })
        try recordHistory(car.engine, surah: 36, positionMs: 0, at: 2_000)
        car.controller.execute(playRequest: .playlist(playlistId: playlist.id, system: true, startIndex: 0))
        XCTAssertEqual(car.player.playbackState.currentTrack?.rewayahId, "complete")
    }

    // MARK: - A surah

    func testASurahQueuesTheWholeRewayahFromTheChosenSurah() throws {
        let car = try makeCar()
        car.controller.execute(
            playRequest: .surah(reciterId: "full", rewayatId: "complete", surahId: 18, startAt: nil)
        )
        XCTAssertEqual(car.player.queueTracks.count, 114)
        XCTAssertEqual(car.player.playbackState.currentTrack?.surah, 18)
        XCTAssertEqual(car.player.queueTracks[1].surah, 19)
        XCTAssertEqual(car.player.queueTracks.last?.surah, 17)

        car.controller.execute(
            playRequest: .surah(reciterId: "full", rewayatId: "short", surahId: 36, startAt: nil)
        )
        XCTAssertEqual(car.player.queueTracks.compactMap(\.surah), [36, 114, 1])

        // An unknown rewayah falls back to the fullest one, not to the first.
        car.controller.execute(
            playRequest: .surah(reciterId: "full", rewayatId: "gone", surahId: 2, startAt: nil)
        )
        XCTAssertEqual(car.player.playbackState.currentTrack?.rewayahId, "complete")
    }

    func testADownloadedSurahInTheQueuePlaysFromItsFile() throws {
        let car = try makeCar()
        let file = car.documents.appendingPathComponent("067_full_complete.mp3")
        try Data([0]).write(to: file)
        car.controller.execute(
            playRequest: .surah(reciterId: "full", rewayatId: "complete", surahId: 67, startAt: nil)
        )
        let track = try XCTUnwrap(car.backend.lastLoad?.track)
        let played = BayaanAudioURLResolver.resolvePlayableURL(
            for: track,
            unkeyedRewayatId: "short",
            documentsDirectory: car.documents
        )
        XCTAssertEqual(played?.path, file.path)
    }

    func testStartPositionIsNotClampedToTheEstimatedLength() throws {
        let car = try makeCar()
        // Al-Baqarah is estimated at 286 x 8 s = 2_288_000 ms until the player knows its length.
        car.controller.execute(
            playRequest: .surah(reciterId: "full", rewayatId: "complete", surahId: 2, startAt: 3_600)
        )
        XCTAssertEqual(car.backend.lastLoad?.track.surah, 2)
        XCTAssertEqual(car.backend.lastLoad?.startPositionMs, 3_600_000)
        XCTAssertEqual(car.backend.seekCount, 0)
    }

    func testAnOldRowResumesWhereTheListenerIsNow() throws {
        let car = try makeCar()
        try recordHistory(car.engine, surah: 2, positionMs: 720_000, at: 1_000)
        let row = try XCTUnwrap(
            try car.snapshot().homeSections.first(where: { $0.id == "jump-back-in" })?.items.first
        )
        try recordHistory(car.engine, surah: 2, positionMs: 1_200_000, at: 2_000)
        try car.play(row)
        XCTAssertEqual(car.backend.lastLoad?.startPositionMs, 1_200_000)
    }

    /// Only Resume and Jump back in continue; every other row starts its surah from the top.
    func testATappedSurahStartsAtTheBeginning() throws {
        let car = try makeCar()
        try recordHistory(car.engine, surah: 67, positionMs: 120_000, at: 1_000)
        try car.engine.toggleFavoriteSurah(
            surahNumber: 67,
            reciterId: "full",
            rewayatId: "complete",
            userRecitationId: nil,
            nowMs: 1_000
        )

        car.controller.execute(
            playRequest: .surah(reciterId: "full", rewayatId: "complete", surahId: 67, startAt: nil)
        )
        XCTAssertEqual(car.backend.lastLoad?.startPositionMs, 0)

        let loved = try XCTUnwrap(try car.snapshot().lists.first(where: { $0.id == "loved" })?.items.first)
        try car.play(loved)
        XCTAssertEqual(car.backend.lastLoad?.track.surah, 67)
        XCTAssertEqual(car.backend.lastLoad?.startPositionMs, 0)
    }

    // MARK: - Reciter rows

    func testASurahOffersTheTopReciterInTheRewayahLastUsed() throws {
        let car = try makeCar()
        _ = try car.engine.updateAppSettings(
            AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: "full")
        )
        func offered(_ surahId: UInt16) throws -> String? {
            BayaanCarSnapshotController.surahShortcut(surahId: surahId, in: try car.snapshot())
                .map { "\($0.reciter.name)/\($0.rewayah.id)" }
        }
        // Nothing played yet: the fullest rewayah, not the first one holding the surah.
        XCTAssertEqual(try offered(36), "Full Reciter/complete")

        try recordHistory(car.engine, surah: 36, rewayatId: "short", positionMs: 0, at: 1_000)
        XCTAssertEqual(try offered(36), "Full Reciter/short")
        XCTAssertEqual(try offered(2), "Full Reciter/complete")
    }

    func testAReciterRowShowsItsInitialsAndAsksForItsPhoto() throws {
        let car = try makeCar()
        try car.engine.toggleFavoriteReciter(reciterId: "other", rewayatId: nil, nowMs: 1_000)
        try recordHistory(car.engine, surah: 36, positionMs: 0, at: 2_000)
        let snapshot = try car.snapshot()

        let reciter = try XCTUnwrap(snapshot.reciters.first(where: { $0.id == "other" }))
        guard case let .monogram(label, _) = reciter.artwork else {
            return XCTFail("The test catalogue has no portraits")
        }
        XCTAssertEqual(label, "OR")
        XCTAssertEqual(BayaanCarSnapshotController.monogramText(label), "OR")
        XCTAssertEqual(BayaanCarSnapshotController.monogramText("  "), "B")

        let rows = snapshot.homeSections.flatMap(\.items) + snapshot.libraryItems
        let named = rows.compactMap { BayaanCarSnapshotController.reciterPhotoName(of: $0) }
        XCTAssertFalse(named.isEmpty)
        XCTAssertEqual(Set(named), ["Other Reciter"])
    }

    // MARK: - Resume

    func testAnUploadRowResumesThatUpload() throws {
        let car = try makeCar()
        let uploads = car.documents.appendingPathComponent("user-recitations", isDirectory: true)
        try FileManager.default.createDirectory(at: uploads, withIntermediateDirectories: true)
        try Data([0]).write(to: uploads.appendingPathComponent("mine.mp3"))
        try car.engine.upsertUserUpload(
            UserUploadRecord(
                id: "mine",
                localPath: "mine.mp3",
                originalFilename: "mine.mp3",
                surahNumber: 18,
                createdAtMs: 1,
                updatedAtMs: 1
            )
        )
        try recordHistory(car.engine, surah: 18, positionMs: 90_000, durationMs: 600_000, uploadId: "mine", at: 1_000)
        try recordHistory(car.engine, surah: 2, positionMs: 720_000, at: 2_000)

        let rows = try XCTUnwrap(
            try car.snapshot().homeSections.first(where: { $0.id == "jump-back-in" })?.items
        )
        XCTAssertEqual(rows.count, 2)
        try car.play(rows[1])
        XCTAssertEqual(car.backend.lastLoad?.track.id, "upload-mine")
        XCTAssertEqual(car.backend.lastLoad?.startPositionMs, 90_000)
        XCTAssertEqual(car.backend.lastLoad?.track.title, rows[1].title)

        let loads = car.backend.effects.count
        car.controller.execute(playRequest: .resume(recitationId: "deleted"))
        XCTAssertEqual(car.backend.effects.count, loads, "A deleted upload must not start something else")
    }

    func testAnUploadOlderThanManySurahsStillResumes() throws {
        let car = try makeCar()
        _ = try addUpload(car, id: "mine", surah: 18, at: 1)
        _ = try addUpload(car, id: "never-played", surah: 36, at: 2)
        try recordHistory(car.engine, surah: 18, positionMs: 90_000, durationMs: 600_000, uploadId: "mine", at: 1_000)
        for surah in UInt16(50) ... 110 {
            try recordHistory(car.engine, surah: surah, positionMs: 5_000, at: 2_000 + Int64(surah))
        }

        car.controller.execute(playRequest: .resume(recitationId: "mine"))
        XCTAssertEqual(car.backend.lastLoad?.track.id, "upload-mine")
        XCTAssertEqual(car.backend.lastLoad?.startPositionMs, 90_000)

        car.controller.execute(playRequest: .resume(recitationId: "never-played"))
        XCTAssertEqual(car.backend.lastLoad?.track.id, "upload-never-played")
        XCTAssertEqual(car.backend.lastLoad?.startPositionMs, 0)
    }

    func testResumePlaysTheSurahOnTheCardAfterAdhkar() throws {
        let car = try makeCar()
        try recordHistory(car.engine, surah: 18, positionMs: 720_000, at: 1_000)
        // The newest row is an upload that was deleted since, so no card shows it.
        try recordHistory(car.engine, surah: 36, positionMs: 60_000, uploadId: "deleted", at: 2_000)
        car.player.loadQueue(
            source: .adhkar,
            tracks: [
                AudioTrack(
                    id: "dhikr",
                    source: .adhkar,
                    title: "Dhikr",
                    subtitle: "Morning",
                    artist: "Hisnul Muslim",
                    url: "https://example.com/dhikr.mp3"
                ),
            ]
        )
        car.player.dispatch(.pause)
        XCTAssertEqual(car.player.playbackState.currentTrack?.id, "dhikr")

        car.controller.execute(playRequest: .resume(recitationId: nil))
        XCTAssertEqual(car.player.playbackState.activeSource, .main)
        XCTAssertEqual(car.player.playbackState.currentTrack?.surah, 18)
        XCTAssertEqual(car.backend.lastLoad?.startPositionMs, 720_000)
    }

    func testAFinishedRecitationResumesFromTheStart() throws {
        let car = try makeCar()
        // Cards imported from the React Native app keep the end position.
        try recordHistory(car.engine, surah: 2, positionMs: 7_200_000, at: 1_000)
        car.controller.execute(playRequest: .resume(recitationId: nil))
        XCTAssertEqual(car.backend.lastLoad?.track.surah, 2)
        XCTAssertEqual(car.backend.lastLoad?.startPositionMs, 0)

        let file = car.documents.appendingPathComponent("mine.mp3")
        try Data([0]).write(to: file)
        try car.engine.upsertUserUpload(
            UserUploadRecord(
                id: "mine",
                localPath: file.path,
                originalFilename: "mine.mp3",
                surahNumber: 18,
                durationMs: 600_000,
                createdAtMs: 1,
                updatedAtMs: 1
            )
        )
        try recordHistory(car.engine, surah: 18, positionMs: 598_000, durationMs: 600_000, uploadId: "mine", at: 2_000)
        car.controller.execute(playRequest: .resume(recitationId: "mine"))
        XCTAssertEqual(car.backend.lastLoad?.track.id, "upload-mine")
        XCTAssertEqual(car.backend.lastLoad?.startPositionMs, 0)
    }

    func testAFinishedRowWhoseRewayahIsNotTheOneQueuedStartsFromTheTop() throws {
        // An imported row may name no rewayah (its card takes the reciter's first one), and a
        // saved rewayah may have left the catalogue (the fullest one is queued).
        for (saved, queued) in [(nil, "short"), ("gone", "complete")] as [(String?, String)] {
            let car = try makeCar()
            try car.engine.recordListeningHistory(
                ListeningHistoryRecord(
                    id: "full-36",
                    reciterId: "full",
                    rewayatId: saved,
                    surahNumber: 36,
                    positionMs: 900_000,
                    durationMs: 900_000,
                    playCount: 1,
                    updatedAtMs: 1_000
                ),
                incrementPlays: false
            )
            let rows = try car.snapshot().homeSections.first(where: { $0.id == "jump-back-in" })?.items
            try car.play(try XCTUnwrap(rows?.first))
            XCTAssertEqual(car.backend.lastLoad?.track.rewayahId, queued)
            XCTAssertEqual(car.backend.lastLoad?.startPositionMs, 0)
        }
    }

    // MARK: - Surah rows

    func testTheSurahsTabListsEachSurahOnce() throws {
        let groups = BayaanCarSnapshotController.surahTabGroups(try makeCar().snapshot())
        XCTAssertEqual(groups.flatMap(\.surahIds).sorted(), Array(1 ... 114))
        XCTAssertEqual(groups.first?.title, "Juz 1\u{2013}2")
    }

    func testSurahRowsAreWrittenInTheAppsLanguage() throws {
        let surahs = try makeCar().snapshot().surahs
        let cave = try XCTUnwrap(surahs.first(where: { $0.id == 18 }))
        XCTAssertEqual(BayaanCarSnapshotController.surahRowTitle(cave, language: .en), "18. \(cave.name)")
        XCTAssertEqual(BayaanCarSnapshotController.surahRowTitle(cave, language: .ar), "١٨. \(cave.nameArabic)")

        func detail(_ language: LanguageCode, downloaded: Bool) -> String? {
            BayaanCarSnapshotController.reciterSurahDetail(
                cave,
                isDownloaded: downloaded,
                downloadedLabel: "Saved",
                language: language
            )
        }
        XCTAssertEqual(detail(.en, downloaded: false), cave.translation)
        XCTAssertEqual(detail(.en, downloaded: true), "↓ \(cave.translation)")
        XCTAssertNil(detail(.ar, downloaded: false))
        XCTAssertEqual(detail(.ar, downloaded: true), "Saved")
    }

    func testASurahStartedFromTheCarIsNamedInArabicWhenTheAppIs() throws {
        let car = try makeCar()
        _ = try car.engine.loadRecitersJson(
            #"[{"id":"ar","name":"Latin Name","name_arabic":"قارئ","rewayat":[{"id":"ar-rw","name":"Hafs A'n Assem","style":"murattal","server":"https://example.com/ar/","surah_total":1,"surah_list":[2]}]}]"#
        )
        car.engine.setLanguage(.ar)
        car.controller.execute(playRequest: .surah(reciterId: "ar", rewayatId: "ar-rw", surahId: 2, startAt: nil))
        let track = try XCTUnwrap(car.backend.lastLoad?.track)
        XCTAssertEqual(track.title, try car.engine.surah(number: 2).nameArabic)
        XCTAssertEqual(track.artist, "قارئ")
    }

    func testAPlaylistTileKeepsAWellFormedColour() {
        XCTAssertEqual(BayaanCarSnapshotController.playlistTileHex("#1b7A5E"), "#1b7A5E")
        for malformed in [nil, "", "#FFF", "1B7A5E", "#1B7A5EFF", "teal"] {
            XCTAssertEqual(BayaanCarSnapshotController.playlistTileHex(malformed), "#6366F1", malformed ?? "none")
        }
    }

    // MARK: - Uploads

    private func addUpload(_ car: Car, id: String, surah: UInt16?, at createdAtMs: Int64) throws -> URL {
        let file = car.documents.appendingPathComponent("\(id).mp3")
        try Data([0]).write(to: file)
        try car.engine.upsertUserUpload(
            UserUploadRecord(
                id: id,
                localPath: file.path,
                originalFilename: "\(id).mp3",
                surahNumber: surah,
                uploadType: surah == nil ? nil : .surah,
                createdAtMs: createdAtMs,
                updatedAtMs: createdAtMs
            )
        )
        return file
    }

    func testAnUploadRowQueuesEveryUpload() throws {
        let car = try makeCar()
        _ = try addUpload(car, id: "a", surah: 18, at: 1)
        _ = try addUpload(car, id: "b", surah: nil, at: 2)
        let missing = try addUpload(car, id: "c", surah: 55, at: 3)
        _ = try addUpload(car, id: "d", surah: 36, at: 4)
        try FileManager.default.removeItem(at: missing)
        // The newest upload, with no path: it has no row, so it must not take a place in the queue.
        try car.engine.upsertUserUpload(
            UserUploadRecord(
                id: "blank",
                localPath: " ",
                originalFilename: "blank.mp3",
                createdAtMs: 5,
                updatedAtMs: 5
            )
        )

        let list = try XCTUnwrap(try car.snapshot().lists.first(where: { $0.id == "uploads" }))
        XCTAssertEqual(list.items.count, 4)
        for (row, id) in ["d", "c", "b", "a"].enumerated() where id != "c" {
            try car.play(list.items[row])
            XCTAssertEqual(car.player.queueTracks.map(\.id), ["upload-d", "upload-b", "upload-a"])
            XCTAssertEqual(car.player.playbackState.currentTrack?.id, "upload-\(id)")
            XCTAssertEqual(car.player.queueTracks.first { $0.id == "upload-\(id)" }?.title, list.items[row].title)
        }

        let loads = car.backend.effects.count
        try car.play(list.items[1])
        XCTAssertEqual(car.backend.effects.count, loads, "A missing file must not start another upload")
    }

    // MARK: - Surprise me

    func testSurpriseMeQueuesFifteenRandomRecitations() throws {
        let car = try makeCar()
        _ = try car.snapshot()
        car.controller.execute(playRequest: .random)
        XCTAssertEqual(car.player.queueTracks.count, 15)
        XCTAssertGreaterThan(Set(car.player.queueTracks.compactMap(\.surah)).count, 1)
    }

    // MARK: - Tab signatures

    func testOnlyTheTabThatChangedGetsANewSignature() throws {
        let car = try makeCar()
        func signatures() throws -> [String: String] {
            let snapshot = try car.snapshot()
            return [
                "home": BayaanCarTabSignature.home(snapshot),
                "library": BayaanCarTabSignature.library(snapshot),
                "reciters": BayaanCarTabSignature.reciters(snapshot),
                "surahs": BayaanCarTabSignature.surahs(snapshot),
                "search": BayaanCarTabSignature.search(snapshot.searchRecents),
            ]
        }
        func changed(_ before: [String: String], _ after: [String: String]) -> Set<String> {
            Set(before.keys.filter { before[$0] != after[$0] })
        }

        try recordHistory(car.engine, surah: 2, positionMs: 100_000, durationMs: 1_000_000, at: 1_000)
        let start = try signatures()
        try recordHistory(car.engine, surah: 2, positionMs: 105_000, durationMs: 1_000_000, at: 2_000)
        let fiveSecondsLater = try signatures()
        XCTAssertEqual(changed(start, fiveSecondsLater), [])

        try recordHistory(car.engine, surah: 2, positionMs: 250_000, durationMs: 1_000_000, at: 3_000)
        let nextTenth = try signatures()
        XCTAssertEqual(changed(fiveSecondsLater, nextTenth), ["home"])

        try car.engine.toggleFavoriteReciter(reciterId: "other", rewayatId: nil, nowMs: 4_000)
        // Home and Library list favourite reciters too.
        XCTAssertEqual(changed(nextTenth, try signatures()), ["home", "library", "reciters"])
    }

    func testTheBedtimeCardIsRebuiltWhenItsReciterChanges() throws {
        let car = try makeCar()
        let night = LocalTimeContext(
            nowUnixMs: Self.time.nowUnixMs + 12 * 3_600_000,
            localYmd: Self.time.localYmd,
            localHour: 22,
            localWeekday: Self.time.localWeekday,
            tzOffsetMinutes: 0
        )
        func home(defaultReciterId: String) throws -> String {
            _ = try car.engine.updateAppSettings(
                AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: defaultReciterId)
            )
            let snapshot = try XCTUnwrap(
                car.controller.refreshSnapshot(time: night, allowWhenDisconnected: true)
            )
            XCTAssertEqual(snapshot.topReciterId, defaultReciterId)
            XCTAssertTrue(snapshot.homeSections.contains { $0.items.contains { $0.id == "now:mulk" } })
            return BayaanCarTabSignature.home(snapshot)
        }
        // The card reads the same for both reciters, but a tap plays its own one.
        XCTAssertNotEqual(try home(defaultReciterId: "full"), try home(defaultReciterId: "other"))
    }

    // MARK: - Refreshes

    private final class NotificationCount: @unchecked Sendable {
        var value = 0
    }

    func testARebuildThatChangesNothingIsNotAnnounced() async throws {
        let car = try makeCar()
        car.controller.setCarConnected(true)
        defer { car.controller.setCarConnected(false) }
        _ = await car.controller.refreshSnapshotAsync(time: Self.time)

        let count = NotificationCount()
        let token = NotificationCenter.default.addObserver(
            forName: BayaanCarPlayNotifications.snapshotDidUpdate,
            object: nil,
            queue: nil
        ) { _ in
            count.value += 1
        }
        defer { NotificationCenter.default.removeObserver(token) }

        let fiveSecondsLater = LocalTimeContext(
            nowUnixMs: Self.time.nowUnixMs + 5_000,
            localYmd: Self.time.localYmd,
            localHour: Self.time.localHour,
            localWeekday: Self.time.localWeekday,
            tzOffsetMinutes: 0
        )
        _ = await car.controller.refreshSnapshotAsync(time: fiveSecondsLater)
        XCTAssertEqual(count.value, 0)

        try car.engine.toggleFavoriteReciter(reciterId: "other", rewayatId: nil, nowMs: 4_000)
        _ = await car.controller.refreshSnapshotAsync(time: fiveSecondsLater)
        XCTAssertEqual(count.value, 1)
    }

    func testSavedPositionsAskForARebuildOnlyEveryTenth() throws {
        let car = try makeCar()
        func key(surah: UInt16, positionMs: UInt64, at updatedAtMs: Int64) throws -> String {
            try recordHistory(
                car.engine,
                surah: surah,
                positionMs: positionMs,
                durationMs: 1_000_000,
                at: updatedAtMs
            )
            return BayaanCarSnapshotController.recentlyPlayedKey(try car.engine.listListeningHistory(limit: 50))
        }
        let start = try key(surah: 2, positionMs: 100_000, at: 1_000)
        XCTAssertEqual(try key(surah: 2, positionMs: 105_000, at: 2_000), start)
        let nextTenth = try key(surah: 2, positionMs: 200_000, at: 3_000)
        XCTAssertNotEqual(nextTenth, start)

        let twoSurahs = try key(surah: 18, positionMs: 0, at: 4_000)
        XCTAssertNotEqual(twoSurahs, nextTenth)
        // Going back to the first surah changes only the order.
        XCTAssertNotEqual(try key(surah: 2, positionMs: 200_000, at: 5_000), twoSurahs)
    }

    // MARK: - Siri vocabulary

    func testSiriGetsTheNamesWithoutACar() async throws {
        let car = try makeCar()
        var donations: [[String]] = []
        car.controller.donateVocabulary = { snapshot in
            donations.append(snapshot.voiceSearch?.reciterVocabulary ?? [])
        }
        // The second call replaces the first, so the names are donated once.
        car.controller.scheduleVocabularyDonation(delayMilliseconds: 50)
        car.controller.scheduleVocabularyDonation(delayMilliseconds: 50)
        for _ in 0 ..< 500 where donations.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(donations.map(Set.init), [["Full Reciter", "Other Reciter"]])
        XCTAssertNil(car.controller.latestSnapshot, "The car screens are still built only for a car")
    }

    func testARenamedPlaylistChangesTheVocabularyKey() throws {
        let car = try makeCar()
        try car.engine.createPlaylist(
            UserPlaylistRecord(id: "pl", name: "New", createdAtMs: 1, updatedAtMs: 1)
        )
        try car.engine.addPlaylistTrack(
            PlaylistTrackRecord(
                id: "item",
                playlistId: "pl",
                surahNumber: 67,
                reciterId: "full",
                rewayatId: "complete",
                userRecitationId: nil,
                orderIndex: 0,
                addedAtMs: 1
            )
        )
        func key(playlistName: String) throws -> String {
            _ = try car.engine.updatePlaylist(
                id: "pl",
                name: playlistName,
                description: nil,
                color: "#1B7A5E",
                updatedAtMs: 2
            )
            return BayaanCarSnapshotController.vocabularyKey(try XCTUnwrap(try car.snapshot().voiceSearch))
        }
        let fajr = try key(playlistName: "Fajr")
        XCTAssertEqual(try key(playlistName: "Fajr"), fajr)
        XCTAssertNotEqual(try key(playlistName: "Isha"), fajr)
    }
}
