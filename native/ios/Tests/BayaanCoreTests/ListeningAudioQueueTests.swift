// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class ListeningQueueBackend: AudioExecutionBackend {
    var recordedEffects: [AudioEffect] = []
    var simulatedPositionMs: UInt64 = 0

    func execute(effect: AudioEffect) {
        recordedEffects.append(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 { simulatedPositionMs }

    var loads: [(trackId: String, startPositionMs: UInt64, playing: Bool)] {
        recordedEffects.compactMap { effect in
            switch effect {
            case let .loadAndPlay(_, track, position, _): (track.id, position, true)
            case let .loadPaused(_, track, position, _): (track.id, position, false)
            default: nil
            }
        }
    }
}

private final class ListeningQueueClock: @unchecked Sendable {
    var nowMs: Int64 = 1_000_000
}

final class ListeningAudioQueueTests: XCTestCase {
    private static let recitersJson = """
    [{"id": "rec", "name": "Reciter", "name_arabic": "قارئ", "slug": "rec", "rewayat": [
        {"id": "rw-hafs", "name": "Hafs A'n Assem", "style": "Murattal",
         "server": "https://server7.mp3quran.net/rec", "surah_list": [1, 2, 18, 36], "surah_total": 4}
    ]}]
    """

    private func makeDefaults() throws -> UserDefaults {
        let suiteName = "com.bayaan.tests.listeningAudioQueue.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        addTeardownBlock { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        return defaults
    }

    @MainActor
    private func makePlayer(
        engine: UniFfiBayaanEngine,
        defaults sharedDefaults: UserDefaults? = nil
    ) throws -> (player: BayaanAudioPlayer, backend: ListeningQueueBackend) {
        let defaults = try sharedDefaults ?? makeDefaults()
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = ListeningQueueBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
            audioSessionCoordinator: coordinator,
            documentsDirectory: FileManager.default.temporaryDirectory,
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.listeningAudioQueue"
        )
        return (player, backend)
    }

    private func track(
        _ id: String,
        surah: UInt16? = 2,
        rewayahId: String = "rw-hafs",
        durationMs: UInt64? = 600_000
    ) -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: id,
            source: .main,
            title: id,
            subtitle: "Hafs",
            artist: "Reciter",
            url: "https://example.com/\(id).mp3",
            durationMs: durationMs,
            surah: surah,
            ayah: 1,
            reciterId: "rec",
            rewayahId: rewayahId
        )
    }

    @MainActor
    private func startDhikr(_ player: BayaanAudioPlayer) throws {
        let dhikr = BayaanCoreModels.AudioTrack(
            id: "adhkar:1",
            source: .adhkar,
            title: "Dhikr",
            subtitle: "Morning",
            artist: "Hisnul Muslim",
            url: "https://example.com/adhkar_1.mp3",
            durationMs: 10_000
        )
        _ = try player.startAdhkarSession(
            categoryId: "morning-adhkar",
            categoryTitle: "Morning Adhkar",
            items: [AdhkarItemSpecModel(track: dhikr, repeatCount: 1)]
        )
    }

    private func history(_ engine: UniFfiBayaanEngine) throws -> [ListeningHistoryRecord] {
        try engine.listListeningHistory(limit: 50)
    }

    // MARK: - Start positions

    @MainActor
    func testAListStartsAtTheBeginningAndOnlyAResumeUsesTheSavedPlace() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let (player, backend) = try makePlayer(engine: engine)
        let surah = try engine.surah(number: 2)
        let first = track("rec-rw-hafs-2")
        player.loadQueue(source: .main, tracks: [first])
        player.dispatch(.seekTo(positionMs: 250_000))
        player.loadQueue(source: .main, tracks: [track("rec-rw-hafs-36", surah: 36)])

        player.loadQueue(source: .main, tracks: [first], allowAutoResume: true)
        XCTAssertEqual(backend.loads.last?.startPositionMs, 250_000)

        player.playPlaylist(tracks: [first])
        XCTAssertEqual(backend.loads.last?.startPositionMs, 0)

        player.dispatch(.seekTo(positionMs: 250_000))
        player.playSurah(surah, reciterId: "rec", rewayahId: "rw-hafs")
        XCTAssertEqual(backend.loads.last?.startPositionMs, 0)
    }

    @MainActor
    func testAnotherRewayahHasNoSavedPlace() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let (player, _) = try makePlayer(engine: engine)
        player.loadQueue(source: .main, tracks: [track("a")])
        player.dispatch(.seekTo(positionMs: 250_000))
        player.flushListeningProgress(synchronous: true)

        let other = track("b", rewayahId: "rw-warsh")
        XCTAssertEqual(player.savedPositionMs(for: track("a")), 250_000)
        XCTAssertEqual(player.savedPositionMs(for: other), 0)
        let (relaunched, _) = try makePlayer(engine: engine)
        XCTAssertEqual(relaunched.savedPositionMs(for: track("a")), 250_000)
        XCTAssertEqual(relaunched.savedPositionMs(for: other), 0)
    }

    @MainActor
    func testAResumeBeyondTheEstimatedLengthKeepsThePlace() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let defaults = try makeDefaults()
        let (player, backend) = try makePlayer(engine: engine, defaults: defaults)
        let estimated = track("rec-rw-hafs-2", durationMs: 2_288_000)

        player.loadQueue(source: .main, tracks: [estimated], startPositionMs: 3_600_000)
        XCTAssertEqual(backend.loads.last?.startPositionMs, 3_600_000)
        player.dispatch(.pause)
        player.flushListeningProgress(synchronous: true)

        XCTAssertEqual(player.playbackState.positionMs, 3_600_000)
        XCTAssertEqual(try history(engine).first?.positionMs, 3_600_000)

        player.loadQueue(source: .main, tracks: [track("other", surah: 36)])
        player.loadQueue(source: .main, tracks: [estimated], allowAutoResume: true)
        XCTAssertEqual(backend.loads.last?.startPositionMs, 3_600_000)
        player.flushListeningProgress(synchronous: true)

        let (relaunched, _) = try makePlayer(engine: UniFfiBayaanEngine.inMemory(), defaults: defaults)
        XCTAssertTrue(relaunched.restorePersistedSessionIfNeeded())
        XCTAssertEqual(relaunched.timeClock.positionMs, 3_600_000)
    }

    // MARK: - Deleted uploads

    @MainActor
    func testDeletingThePlayingUploadMovesOnToTheNextTrack() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let (player, backend) = try makePlayer(engine: engine)
        let queue = [track("t1"), track("t2", surah: 3), track("upload-x", surah: 4), track("t4", surah: 5)]
        player.loadQueue(source: .main, tracks: queue, startIndex: 2)
        backend.recordedEffects.removeAll()

        player.purgeDeletedUploads(uploadIds: ["x"])

        XCTAssertEqual(player.queueTracks.map(\.id), ["t1", "t2", "t4"])
        XCTAssertEqual(player.currentTrackSummary?.id, "t4")
        XCTAssertEqual(backend.loads.map(\.trackId), ["t4"])
        XCTAssertEqual(backend.loads.last?.playing, true)
    }

    @MainActor
    func testDeletingAQueuedUploadDoesNotReloadTheCurrentTrack() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let (player, backend) = try makePlayer(engine: engine)
        // The id of a catalogue track may end like an upload id.
        let queue = [track("rec-rw-hafs-18", surah: 18), track("upload-18", surah: 3)]
        player.loadQueue(source: .main, tracks: queue)
        backend.recordedEffects.removeAll()
        player.flushListeningProgress(synchronous: true)
        let plays = try history(engine).map(\.playCount)

        player.purgeDeletedUploads(uploadIds: ["18"])
        player.flushListeningProgress(synchronous: true)

        XCTAssertEqual(player.queueTracks.map(\.id), ["rec-rw-hafs-18"])
        XCTAssertTrue(backend.loads.isEmpty)
        XCTAssertEqual(try history(engine).map(\.playCount), plays)
    }

    @MainActor
    func testDeletingAnUploadLeavesTheDhikrPlaying() throws {
        for queue in [[track("upload-x")], [track("t1"), track("upload-x")], [track("upload-x"), track("t2")]] {
            let engine = try UniFfiBayaanEngine.inMemory()
            let defaults = try makeDefaults()
            let (player, backend) = try makePlayer(engine: engine, defaults: defaults)
            player.loadQueue(source: .main, tracks: queue)
            try startDhikr(player)
            let status = player.playbackState.status
            backend.recordedEffects.removeAll()

            player.purgeDeletedUploads(uploadIds: ["x"])

            let rest = queue.map(\.id).filter { $0 != "upload-x" }
            XCTAssertEqual(player.activeChannel, .adhkar)
            XCTAssertEqual(player.playbackState.status, status)
            XCTAssertTrue(backend.loads.isEmpty)
            XCTAssertFalse(backend.recordedEffects.contains { effect in
                switch effect {
                case .stop, .pause: true
                default: false
                }
            })
            XCTAssertEqual(player.queueTracks.map(\.id), rest)
            XCTAssertEqual(player.mainPlayerTrack?.id, rest.first)

            let (relaunched, _) = try makePlayer(engine: UniFfiBayaanEngine.inMemory(), defaults: defaults)
            XCTAssertEqual(relaunched.restorePersistedSessionIfNeeded(), !rest.isEmpty)
            XCTAssertEqual(relaunched.queueTracks.map(\.id), rest)
        }
    }

    @MainActor
    func testADeletedUploadGetsNoRecentCardBack() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let (player, backend) = try makePlayer(engine: engine)
        player.loadQueue(source: .main, tracks: [track("upload-x")])
        backend.simulatedPositionMs = 20_000
        player.flushListeningProgress(synchronous: true)
        XCTAssertEqual(try history(engine).map(\.userRecitationId), ["x"])

        _ = try engine.deleteUserUploadsCascade(uploadIds: ["x"])
        player.purgeDeletedUploads(uploadIds: ["x"])
        player.flushListeningProgress(synchronous: true)

        XCTAssertTrue(try history(engine).isEmpty)
        XCTAssertNil(player.currentTrackSummary)
    }

    @MainActor
    func testClearedRecentsStayClearedWhileTheTrackIsInThePlayer() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let (player, backend) = try makePlayer(engine: engine)
        player.loadQueue(source: .main, tracks: [track("t1")])
        player.flushListeningProgress(synchronous: true)

        _ = try engine.clearListeningHistory()
        backend.simulatedPositionMs = 40_000
        player.flushListeningProgress(synchronous: true)

        XCTAssertTrue(try history(engine).isEmpty)
    }

    // MARK: - Loved uploads

    @MainActor
    func testAnUploadWithoutASurahCannotBeLoved() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        for (id, surah) in [("plain", nil), ("tagged", UInt16(36))] {
            try engine.upsertUserUpload(UserUploadRecord(
                id: id,
                localPath: "\(id).mp3",
                originalFilename: "\(id).mp3",
                surahNumber: surah,
                createdAtMs: 1,
                updatedAtMs: 1
            ))
        }
        let (player, _) = try makePlayer(engine: engine)

        player.loadQueue(source: .main, tracks: [track("upload-plain", surah: nil), track("upload-tagged", surah: nil)])
        player.toggleLoveCurrentTrack()
        player.toggleLoveTrack(id: "upload-plain")
        XCTAssertFalse(player.isCurrentTrackLoved)
        XCTAssertTrue(try engine.listFavoriteSurahs().isEmpty)

        player.toggleLoveTrack(id: "upload-tagged")
        XCTAssertEqual(try engine.listFavoriteSurahs().map(\.surahNumber), [36])
        player.toggleLoveTrack(id: "upload-tagged")
        XCTAssertTrue(try engine.listFavoriteSurahs().isEmpty)
    }

    // MARK: - Listening time

    func testTheListenClockCountsOnlyTimeThatPlayed() {
        var clock = ListenClock()
        var credited: [UInt16: UInt64] = [:]
        func update(_ playing: Bool, _ surah: UInt16?, at nowMs: Int64, flush: Bool = false) {
            if let listened = clock.update(playing: playing, surah: surah, nowMs: nowMs, flush: flush) {
                credited[listened.surah, default: 0] += listened.ms
            }
        }
        update(true, 2, at: 0)
        update(true, 2, at: 5_000, flush: true)
        // Another transition of the same playback, such as a seek or a new speed.
        update(true, 2, at: 6_000)
        update(false, 2, at: 8_000)
        update(false, 2, at: 60_000, flush: true)
        update(true, 2, at: 70_000)
        XCTAssertEqual(clock.totalMs(nowMs: 71_000), 9_000)
        // The next track is credited from here on, the outgoing one up to here.
        update(true, 3, at: 72_000)
        update(false, nil, at: 75_000)
        // An upload counts towards the total only.
        update(true, nil, at: 80_000)
        update(false, nil, at: 84_000)

        XCTAssertEqual(credited, [2: 10_000, 3: 3_000])
        XCTAssertEqual(clock.totalMs(nowMs: 90_000), 17_000)
    }

    @MainActor
    func testPlayedTimeReachesOnRepeatAndTheTotal() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let now = BayaanCoreModels.LocalTimeContext.now()
        let yesterday = BayaanCoreModels.LocalTimeContext.now(date: Date(timeIntervalSinceNow: -86_400))
        try engine.analyticsRecordSurahListening(surah: 2, listenedMs: 70_000, time: yesterday)
        let (player, _) = try makePlayer(engine: engine)
        let clock = ListeningQueueClock()
        player.clockMsProvider = { clock.nowMs }

        player.playSurah(try engine.surah(number: 2), reciterId: "rec", rewayahId: "rw-hafs")
        clock.nowMs += 30_000
        XCTAssertEqual(player.listenedMsSinceLaunch, 0, "Loading is not listening")
        player.audioBackendDidBecomeReady(durationMs: 600_000)
        clock.nowMs += 40_000
        player.audioBackendDidChangeBuffering(true)
        clock.nowMs += 50_000
        player.audioBackendDidChangeBuffering(false)
        clock.nowMs += 30_000
        player.dispatch(.pause)
        clock.nowMs += 90_000
        XCTAssertEqual(player.listenedMsSinceLaunch, 70_000)
        player.flushListeningProgress(synchronous: true)

        let sections = try engine.carBuildSnapshot(time: now).homeSections
        XCTAssertEqual(sections.first { $0.id == "on-repeat" }?.items.map(\.id), ["repeat:2"])
    }
}
