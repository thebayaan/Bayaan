// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class ListeningAudioRecordingBackend: AudioExecutionBackend {
    var recordedEffects: [AudioEffect] = []
    var simulatedPositionMs: UInt64 = 0

    func execute(effect: AudioEffect) {
        recordedEffects.append(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 { simulatedPositionMs }

    /// Every effect that reaches the shared player, i.e. all but the lock screen ones.
    var playerEffects: [AudioEffect] {
        recordedEffects.filter { effect in
            switch effect {
            case .updateLockScreen, .clearLockScreen, .setAmbientVolume: false
            default: true
            }
        }
    }
}

final class ListeningAudioTests: XCTestCase {
    /// Abdul Basit's first catalogue rewayah is Warsh, so a download saved without a rewayah holds Warsh.
    private static let recitersJson = """
    [
        {
            "id": "abdul-basit",
            "name": "Abdul Basit Abdul Samad",
            "name_arabic": "عبد الباسط عبد الصمد",
            "slug": "abdul-basit",
            "rewayat": [
                {
                    "id": "rw-warsh",
                    "name": "Warsh A'n Nafi'",
                    "style": "Murattal",
                    "server": "https://server7.mp3quran.net/basit/warsh",
                    "surah_list": [1, 2, 18],
                    "surah_total": 3
                },
                {
                    "id": "rw-hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://server7.mp3quran.net/basit",
                    "surah_list": [1, 2, 18, 36, 67, 112, 113, 114],
                    "surah_total": 114
                }
            ]
        }
    ]
    """

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("listening_audio_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// The timestamps cache is only open next to a user database on disk.
    private func makeEngineWithTimings() throws -> UniFfiBayaanEngine {
        var config = BayaanFFI.defaultEngineConfig()
        config.userDbPath = try makeTempDir().appendingPathComponent("user.db").path
        return try UniFfiBayaanEngine(config: config)
    }

    @MainActor
    private func makePlayer(
        engine: UniFfiBayaanEngine,
        documentsDirectory: URL = FileManager.default.temporaryDirectory
    ) throws -> (player: BayaanAudioPlayer, backend: ListeningAudioRecordingBackend) {
        let suiteName = "com.bayaan.tests.listeningAudio.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = ListeningAudioRecordingBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
            audioSessionCoordinator: coordinator,
            documentsDirectory: documentsDirectory,
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.listeningAudio"
        )
        return (player, backend)
    }

    private func mainTrack(
        id: String = "audio-main",
        surah: UInt16 = 2,
        reciterId: String? = "rec",
        rewayahId: String? = "rw-main"
    ) -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: id,
            source: .main,
            title: "Surah \(surah)",
            subtitle: "Hafs",
            artist: "Reciter",
            url: "https://example.com/\(id).mp3",
            durationMs: 600_000,
            surah: surah,
            ayah: 1,
            reciterId: reciterId,
            rewayahId: rewayahId
        )
    }

    private func timingsJson(surah: UInt16, ayahs: UInt16, ayahMs: UInt64 = 4_000) -> String {
        let entries = (1...ayahs).map { ayah -> String in
            let from = UInt64(ayah - 1) * ayahMs
            return #"{"surah_number":\#(surah),"ayah_number":\#(ayah),"timestamp_from":\#(from),"timestamp_to":\#(from + ayahMs),"duration":\#(ayahMs)}"#
        }
        return "[\(entries.joined(separator: ","))]"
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

    @MainActor
    private func startMushaf(
        _ player: BayaanAudioPlayer,
        engine: UniFfiBayaanEngine,
        timingsCached: Bool = true
    ) throws {
        if timingsCached {
            _ = try engine.timestampsCacheSurahJson(
                rewayatId: "rw-mushaf",
                surah: 1,
                json: timingsJson(surah: 1, ayahs: 7),
                source: "r2"
            )
        }
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "rw-mushaf",
            reciterName: "Mushaf Reciter",
            serverUrl: "https://example.com/mushaf",
            surah: 1,
            startAyah: 3,
            reciterRewayahName: "Hafs",
            mushafRewayah: .hafs
        ))
    }

    // MARK: - Downloads without a rewayah

    func testDownloadWithoutRewayahStandsInOnlyForTheFirstRewayah() throws {
        let docs = try makeTempDir()
        let file = docs.appendingPathComponent("002_rec.mp3")
        try Data("mp3".utf8).write(to: file)

        func resolve(_ rewayatId: String?, unkeyed: String?) -> URL? {
            BayaanAudioURLResolver.resolveOfflineSurahURL(
                surah: 2,
                reciterId: "rec",
                rewayatId: rewayatId,
                unkeyedRewayatId: unkeyed,
                documentsDirectory: docs
            )?.standardizedFileURL
        }
        XCTAssertNil(resolve("second", unkeyed: "first"))
        XCTAssertNil(resolve("second", unkeyed: nil), "An unknown catalogue must stream, not guess")
        XCTAssertEqual(resolve("first", unkeyed: "first"), file.standardizedFileURL)
        XCTAssertEqual(resolve(nil, unkeyed: "first"), file.standardizedFileURL)

        // A saved session can still carry the file's path under the wrong rewayah.
        func playable(_ rewayahId: String) -> String? {
            let track = BayaanCoreModels.AudioTrack(
                id: "t", source: .main, title: "", subtitle: "", artist: "",
                url: "https://example.com/002.mp3", surah: 2,
                localPath: file.path, reciterId: "rec", rewayahId: rewayahId
            )
            return BayaanAudioURLResolver.resolvePlayableURL(
                for: track,
                unkeyedRewayatId: "first",
                documentsDirectory: docs,
                bundledDataRoots: []
            )?.lastPathComponent
        }
        XCTAssertEqual(playable("second"), "002.mp3")
        XCTAssertEqual(playable("first"), "002_rec.mp3")
    }

    @MainActor
    func testPlaySurahStreamsAnotherRewayahThanTheDownloadedOne() throws {
        let docs = try makeTempDir()
        try Data("mp3".utf8).write(to: docs.appendingPathComponent("001_abdul-basit.mp3"))

        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let (player, _) = try makePlayer(engine: engine, documentsDirectory: docs)
        let fatihah = try engine.surah(number: 1)

        player.playSurah(fatihah, reciterId: "abdul-basit", rewayahId: "rw-hafs")
        XCTAssertNil(player.playbackState.currentTrack?.localPath)

        player.playSurah(fatihah, reciterId: "abdul-basit", rewayahId: "rw-warsh")
        XCTAssertEqual(
            player.playbackState.currentTrack?.localPath.map { ($0 as NSString).lastPathComponent },
            "001_abdul-basit.mp3"
        )
    }

    // MARK: - One player shared by Main, Mushaf and Adhkar

    @MainActor
    func testPlayAfterAdhkarStopReloadsTheSurahWhereItWas() throws {
        let (player, backend) = try makePlayer(engine: UniFfiBayaanEngine.inMemory())
        let surah = mainTrack()
        player.loadQueue(source: .main, tracks: [surah], autoPlay: true)
        player.audioBackendDidUpdatePosition(ms: 20_000, durationMs: 600_000)

        try startDhikr(player)
        player.dispatch(.stop)
        XCTAssertEqual(player.playbackState.activeSource, .main)
        // Emptying AVPlayer ticks at 0:00.
        player.audioBackendDidUpdatePosition(ms: 0, durationMs: nil)

        backend.recordedEffects.removeAll()
        player.dispatch(.play)
        XCTAssertEqual(
            backend.playerEffects,
            [.loadAndPlay(source: .main, track: surah, startPositionMs: 20_000, playbackRate: 1.0)]
        )

        backend.recordedEffects.removeAll()
        player.dispatch(.pause)
        player.dispatch(.play)
        XCTAssertEqual(backend.playerEffects, [.pause(source: .main), .resume(source: .main)])
    }

    @MainActor
    func testPlayAfterAFailedLoadReloadsAtTheRequestedStart() throws {
        let (player, backend) = try makePlayer(engine: UniFfiBayaanEngine.inMemory())
        let surah = mainTrack()
        player.loadQueue(source: .main, tracks: [surah], autoPlay: true, startPositionMs: 45_000)
        player.audioBackendDidEncounterError("offline")

        backend.recordedEffects.removeAll()
        player.dispatch(.play)
        XCTAssertEqual(
            backend.playerEffects,
            [.loadAndPlay(source: .main, track: surah, startPositionMs: 45_000, playbackRate: 1.0)]
        )
    }

    @MainActor
    func testMushafResumeAfterASurahPlaysTheMushafTrackWithItsTimings() throws {
        let engine = try makeEngineWithTimings()
        let (player, backend) = try makePlayer(engine: engine)
        try startMushaf(player, engine: engine)
        player.audioBackendDidUpdatePosition(ms: 9_000, durationMs: 28_000)
        XCTAssertEqual(player.activeVerseKey, BayaanCoreModels.VerseKey(surah: 1, ayah: 3))

        _ = try engine.timestampsCacheSurahJson(
            rewayatId: "rw-main",
            surah: 2,
            json: timingsJson(surah: 2, ayahs: 286),
            source: "r2"
        )
        player.playSurah(try engine.surah(number: 2), reciterId: "rec", reciterName: "R", rewayahId: "rw-main")

        backend.recordedEffects.removeAll()
        _ = try player.mushafResume()
        let loaded = backend.playerEffects.compactMap { effect -> (track: BayaanCoreModels.AudioTrack, startMs: UInt64)? in
            if case let .loadAndPlay(.mushaf, track, startMs, _) = effect { return (track, startMs) }
            return nil
        }
        XCTAssertEqual(loaded.map(\.track.surah), [1])
        XCTAssertEqual(loaded.map(\.track.rewayahId), ["rw-mushaf"])
        XCTAssertEqual(loaded.map(\.startMs), [9_000])
        XCTAssertFalse(backend.playerEffects.contains(.resume(source: .mushaf)))
        XCTAssertEqual(player.currentSurahTimestamps.map(\.surahNumber), Array(repeating: 1, count: 7))
    }

    @MainActor
    func testStoppingAPausedMushafSessionLeavesTheSurahPlaying() throws {
        let engine = try makeEngineWithTimings()
        let (player, backend) = try makePlayer(engine: engine)
        try startMushaf(player, engine: engine)
        player.loadQueue(source: .main, tracks: [mainTrack()], autoPlay: true)
        player.audioBackendDidBecomeReady(durationMs: 600_000)

        backend.recordedEffects.removeAll()
        _ = try player.mushafStop()
        XCTAssertFalse(player.mushafState.active)
        XCTAssertEqual(backend.playerEffects, [])
        XCTAssertTrue(player.isActivelyPlaying)
    }

    @MainActor
    func testTimestampsArrivingDuringADhikrDoNotStartTheMushaf() throws {
        let engine = try makeEngineWithTimings()
        let (player, backend) = try makePlayer(engine: engine)
        try startMushaf(player, engine: engine, timingsCached: false)
        XCTAssertEqual(backend.playerEffects, [], "The surah loads once its timestamps are known")
        try startDhikr(player)

        backend.recordedEffects.removeAll()
        player.applyUnifiedTransition(try engine.mushafPlayerProvideTimestampsJsonM4(
            rewayatId: "rw-mushaf",
            surah: 1,
            json: timingsJson(surah: 1, ayahs: 7)
        ))
        XCTAssertEqual(player.playbackState.activeSource, .adhkar)
        XCTAssertEqual(backend.playerEffects, [])
        XCTAssertNil(player.currentAyahTimestamp)
    }

    @MainActor
    func testAddingToAnEmptyQueueDuringMushafAudioDoesNotInterruptIt() throws {
        let engine = try makeEngineWithTimings()
        let (player, backend) = try makePlayer(engine: engine)
        try startMushaf(player, engine: engine)

        backend.recordedEffects.removeAll()
        let added = mainTrack()
        player.addToQueue([added])
        XCTAssertEqual(backend.playerEffects, [])
        XCTAssertFalse(backend.recordedEffects.contains { effect in
            if case let .updateLockScreen(metadata, _) = effect { return metadata.source == .main }
            return false
        }, "Mushaf keeps the lock screen")

        _ = try player.mushafPause()
        _ = try player.mushafResume()
        XCTAssertTrue(backend.playerEffects.contains(.resume(source: .mushaf)))

        // The added track becomes Main's paused track and loads once it is played.
        XCTAssertEqual(player.mainPlayerTrack?.id, added.id)
        backend.recordedEffects.removeAll()
        player.playMainPlayer()
        XCTAssertEqual(player.playbackState.activeSource, .main)
        XCTAssertTrue(backend.playerEffects.contains(
            .loadAndPlay(source: .main, track: added, startPositionMs: 0, playbackRate: 1.0)
        ))
    }

    // MARK: - Main's track while another source plays

    @MainActor
    func testMainPlayerTrackStaysAvailableDuringAdhkar() throws {
        let (player, backend) = try makePlayer(engine: UniFfiBayaanEngine.inMemory())
        XCTAssertNil(player.mainPlayerTrack)
        let surah = mainTrack()
        player.loadQueue(source: .main, tracks: [surah], autoPlay: true)
        player.audioBackendDidUpdatePosition(ms: 30_000, durationMs: 600_000)
        try startDhikr(player)

        XCTAssertEqual(player.currentTrackSummary?.source, .adhkar)
        XCTAssertEqual(player.mainPlayerTrack?.id, surah.id)
        XCTAssertFalse(player.isMainPlayerActive)

        backend.recordedEffects.removeAll()
        player.playMainPlayer()
        XCTAssertTrue(player.isMainPlayerActive)
        XCTAssertEqual(
            backend.playerEffects.last,
            .loadAndPlay(source: .main, track: surah, startPositionMs: 30_000, playbackRate: 1.0)
        )

        // Closing Main while a dhikr plays leaves the dhikr alone.
        try startDhikr(player)
        backend.recordedEffects.removeAll()
        player.stopMainPlayer()
        XCTAssertNil(player.mainPlayerTrack)
        XCTAssertEqual(player.playbackState.activeSource, .adhkar)
        XCTAssertEqual(backend.playerEffects, [])
    }

    // MARK: - Loved

    @MainActor
    func testLovingADhikrDoesNothing() throws {
        let (player, _) = try makePlayer(engine: UniFfiBayaanEngine.inMemory())
        try startDhikr(player)
        player.toggleLoveCurrentTrack()
        player.toggleLoveTrack(id: "adhkar:1")
        XCTAssertFalse(player.isCurrentTrackLoved)
    }

    // MARK: - Verse timings

    @MainActor
    func testTimingsOfThePreviousReciterDoNotStayOnTheSameSurah() throws {
        let engine = try makeEngineWithTimings()
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: "rw-a",
            surah: 1,
            json: timingsJson(surah: 1, ayahs: 7),
            source: "r2"
        )
        let (player, _) = try makePlayer(engine: engine)
        let fatihah = try engine.surah(number: 1)
        func playTimed() {
            player.playSurah(fatihah, reciterId: "a", reciterName: "A", rewayahId: "rw-a")
            XCTAssertTrue(player.isFollowAlongAvailable)
        }
        func assertNoTimings(line: UInt = #line) {
            player.audioBackendDidUpdatePosition(ms: 5_000, durationMs: 60_000)
            XCTAssertFalse(player.isFollowAlongAvailable, line: line)
            XCTAssertTrue(player.currentSurahTimestamps.isEmpty, line: line)
            XCTAssertNil(player.activeVerseKey, line: line)
        }

        playTimed()
        player.playSurah(fatihah, reciterId: "b", reciterName: "B", rewayahId: "rw-b")
        assertNoTimings()

        playTimed()
        player.loadQueue(
            source: .main,
            tracks: [mainTrack(id: "upload-1", surah: 1, reciterId: nil, rewayahId: nil)],
            autoPlay: true
        )
        assertNoTimings()

        // A paused Mushaf session must not keep the previous timings either.
        playTimed()
        try startMushaf(player, engine: engine)
        player.playSurah(fatihah, reciterId: "b", reciterName: "B", rewayahId: "rw-b")
        XCTAssertTrue(player.currentSurahTimestamps.isEmpty)
    }

    @MainActor
    func testMainVerseUnitsUseTheTracksOwnRewayah() throws {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("crates/bayaan-audio/tests/fixtures/timings/warsh-14", isDirectory: true)
        try XCTSkipUnless(FileManager.default.fileExists(atPath: fixtures.appendingPathComponent("001.json").path))

        let engine = try makeEngineWithTimings()
        _ = try engine.timingRememberRewayah(rewayatId: "warsh-14", rewayahName: "Warsh A'n Nafi'")
        for surah in [UInt16(1), 96, 99, 101, 106, 107] {
            let file = fixtures.appendingPathComponent(String(format: "%03d.json", surah))
            _ = try engine.timestampsCacheSurahJson(
                rewayatId: "warsh-14",
                surah: surah,
                json: String(contentsOf: file, encoding: .utf8),
                source: "r2"
            )
        }
        _ = try engine.timingCompleteSetVote(
            rewayatId: "warsh-14",
            reciterRewayahName: "Warsh A'n Nafi'",
            timedOut: false
        )
        let entry6 = try XCTUnwrap(
            engine.timestampsRawForSurah(rewayatId: "warsh-14", surah: 1).first { $0.ayah == 6 }
        )
        let (player, _) = try makePlayer(engine: engine)
        XCTAssertEqual(player.displayedMushafRewayah, .hafs)
        player.playSurah(
            try engine.surah(number: 1),
            reciterId: "warsh-rec",
            reciterName: "Warsh Reciter",
            rewayahId: "warsh-14"
        )
        player.audioBackendDidUpdatePosition(ms: entry6.timestampFromMs + 100, durationMs: 46_000)

        // Warsh 1:6 is the first half of Hafs 1:7.
        XCTAssertEqual(player.currentMappedAyah?.hafsKeys, ["1:7"])
        XCTAssertEqual(player.currentMappedAyah?.unitKeys, ["1:6"])
    }
}
