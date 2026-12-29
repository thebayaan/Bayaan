// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import SQLite3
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

/// Answers every timings request with `body`, or with 404 when it is `nil`.
private final class ListeningAudioTimingsProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var body: String?
    /// The answer when there is no body.
    nonisolated(unsafe) static var failureStatus = 404

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: Self.body == nil ? Self.failureStatus : 200,
                  httpVersion: nil,
                  headerFields: nil
              )
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((Self.body ?? "").utf8))
        client?.urlProtocolDidFinishLoading(self)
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
    private func makeEngineWithTimings(in directory: URL? = nil) throws -> UniFfiBayaanEngine {
        var config = BayaanFFI.defaultEngineConfig()
        config.userDbPath = try (directory ?? makeTempDir()).appendingPathComponent("user.db").path
        return try UniFfiBayaanEngine(config: config)
    }

    private func makeDefaults() throws -> UserDefaults {
        let suiteName = "com.bayaan.tests.listeningAudio.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        addTeardownBlock { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        return defaults
    }

    @MainActor
    private func makePlayer(
        engine: UniFfiBayaanEngine,
        documentsDirectory: URL = FileManager.default.temporaryDirectory,
        downloadExecutor: BayaanDownloadExecutor? = nil,
        defaults sharedDefaults: UserDefaults? = nil
    ) throws -> (player: BayaanAudioPlayer, backend: ListeningAudioRecordingBackend) {
        let defaults = try sharedDefaults ?? makeDefaults()
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = ListeningAudioRecordingBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
            downloadExecutor: downloadExecutor,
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

    // MARK: - Repeat mode belongs to Main

    @MainActor
    func testRepeatingADhikrLeavesTheSavedRepeatModeOfTheQuranPlayer() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let (player, _) = try makePlayer(engine: engine)
        player.loadQueue(source: .main, tracks: [mainTrack()], autoPlay: true)
        player.dispatch(.setRepeatMode(mode: .all))

        try startDhikr(player)
        player.dispatch(.setRepeatMode(mode: .one))
        XCTAssertEqual(player.currentRepeatMode, .one)
        XCTAssertEqual(try engine.getPreference(key: BayaanAudioPlayer.repeatModePrefKey), "all")
        player.dispatch(.setRepeatMode(mode: .off))
        player.cycleRepeatMode()
        XCTAssertEqual(try engine.getPreference(key: BayaanAudioPlayer.repeatModePrefKey), "all")

        player.dispatch(.stop)
        player.loadQueue(source: .main, tracks: [mainTrack(id: "next", surah: 3)], autoPlay: true)
        XCTAssertEqual(player.currentRepeatMode, .all)
    }

    @MainActor
    func testASurahAfterARepeatedDhikrDoesNotRepeat() throws {
        let (player, _) = try makePlayer(engine: UniFfiBayaanEngine.inMemory())
        try startDhikr(player)
        player.dispatch(.setRepeatMode(mode: .one))
        player.dispatch(.stop)

        player.loadQueue(source: .main, tracks: [mainTrack()], autoPlay: true)
        XCTAssertEqual(player.currentRepeatMode, .off)
    }

    // MARK: - Default reciter

    @MainActor
    func testUseDefaultReciterPlaysTheBuiltInReciterUntilOneIsPicked() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let mishary = BayaanAudioPlayer.defaultReciterId
        // Al-Duri comes first in the catalogue and has Yusuf too.
        _ = try engine.loadRecitersJson("""
        [{"id": "\(mishary)", "name": "Mishary Alafasi", "slug": "mishary-alafasi", "rewayat": [
            {"id": "duri", "name": "AlDorai A'n Al-Kisa'ai", "style": "murattal",
             "server": "https://example.com/duri", "surah_total": 2, "surah_list": [12, 97]},
            {"id": "\(BayaanAudioPlayer.defaultRewayahId)", "name": "Hafs A'n Assem", "style": "murattal",
             "server": "https://example.com/hafs", "surah_total": 114,
             "surah_list": [\((1...114).map(String.init).joined(separator: ","))]}
        ]}]
        """)
        let (player, _) = try makePlayer(engine: engine)

        XCTAssertTrue(player.playSurahWithDefaultReciter(try engine.surah(number: 12)))
        XCTAssertEqual(player.currentTrackSummary?.reciterId, mishary)
        XCTAssertEqual(player.currentTrackSummary?.rewayahId, BayaanAudioPlayer.defaultRewayahId)

        // A saved reciter that left the catalogue.
        _ = try engine.updateAppSettings(AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: "gone"))
        XCTAssertTrue(player.playSurahWithDefaultReciter(try engine.surah(number: 36)))
        XCTAssertEqual(player.currentTrackSummary?.reciterId, mishary)

        player.playSurah(try engine.surah(number: 97))
        XCTAssertEqual(player.currentTrackSummary?.rewayahId, BayaanAudioPlayer.defaultRewayahId)
    }

    @MainActor
    func testDefaultReciterPlaysHafsUnlessTheUserLastChoseAnotherRewayah() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        _ = try engine.updateAppSettings(
            AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: "abdul-basit")
        )
        let (player, _) = try makePlayer(engine: engine)
        let kahf = try engine.surah(number: 18)

        XCTAssertTrue(player.playSurahWithDefaultReciter(kahf))
        XCTAssertEqual(player.currentTrackSummary?.rewayahId, "rw-hafs")

        try engine.setPreference(key: "reciterPreferences:abdul-basit", value: "rw-warsh", updatedAtMs: 1)
        XCTAssertTrue(player.playSurahWithDefaultReciter(kahf))
        XCTAssertEqual(player.currentTrackSummary?.rewayahId, "rw-warsh")
        // Warsh has no Al-Ikhlas.
        XCTAssertTrue(player.playSurahWithDefaultReciter(try engine.surah(number: 112)))
        XCTAssertEqual(player.currentTrackSummary?.rewayahId, "rw-hafs")

        try engine.setPreference(key: "reciterPreferences:abdul-basit", value: "uploads", updatedAtMs: 2)
        player.playSurah(kahf)
        XCTAssertEqual(player.currentTrackSummary?.rewayahId, "rw-hafs")
    }

    @MainActor
    func testBrowseAllAsksForTheOneSurahOnly() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        try engine.setPreference(key: "settings.defaultReciterSelection", value: "browseAll", updatedAtMs: 1)
        let (player, _) = try makePlayer(engine: engine)
        let kahf = try engine.surah(number: 18)

        for (askEveryTime, choiceMenu) in [("0", false), ("1", true)] {
            try engine.setPreference(key: "settings.askEveryTime", value: askEveryTime, updatedAtMs: 2)
            let sheets = BayaanSheetCoordinator(engine: engine)
            player.playSurahRespectingReciterChoice(kahf, sheetCoordinator: sheets)
            guard case let .selectReciter(number, _, _, _, showChoiceMenu, browseForSurah) = sheets.activeSheet?.request
            else { return XCTFail("The reciter sheet is presented") }
            XCTAssertEqual(number, 18)
            XCTAssertEqual(showChoiceMenu, choiceMenu)
            XCTAssertEqual(browseForSurah, !choiceMenu)
        }
    }

    @MainActor
    func testADefaultReciterWithoutTheSurahIsExplainedAboveTheReciterList() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson("""
        [{"id": "few", "name": "Few Surahs", "slug": "few", "rewayat": [
            {"id": "few-hafs", "name": "Hafs A'n Assem", "style": "murattal",
             "server": "https://example.com/few", "surah_total": 1, "surah_list": [1]}
        ]}]
        """)
        _ = try engine.updateAppSettings(AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: "few"))
        try engine.setPreference(key: "settings.askEveryTime", value: "0", updatedAtMs: 1)
        try engine.setPreference(key: "settings.defaultReciterSelection", value: "useDefault", updatedAtMs: 1)
        let (player, _) = try makePlayer(engine: engine)
        let sheets = BayaanSheetCoordinator(engine: engine)

        player.playSurahRespectingReciterChoice(try engine.surah(number: 18), sheetCoordinator: sheets)

        XCTAssertEqual(player.activeNotice?.surah, 18)
        guard case let .selectReciter(_, _, _, _, showChoiceMenu, browseForSurah) = sheets.activeSheet?.request
        else { return XCTFail("The reciter sheet is presented") }
        XCTAssertFalse(showChoiceMenu)
        XCTAssertTrue(browseForSurah)
    }

    // MARK: - Restored session

    @MainActor
    func testARestoredSurahCanBeSoughtPastItsEstimatedLength() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let defaults = try makeDefaults()
        let (oldPlayer, _) = try makePlayer(engine: engine, defaults: defaults)
        oldPlayer.loadQueue(source: .main, tracks: [mainTrack()], autoPlay: true)
        oldPlayer.dispatch(.seekTo(positionMs: 18_500))
        oldPlayer.flushListeningProgress(synchronous: true)

        let (player, backend) = try makePlayer(engine: UniFfiBayaanEngine.inMemory(), defaults: defaults)
        XCTAssertTrue(player.restorePersistedSessionIfNeeded())
        player.audioBackendDidBecomeReady(durationMs: 7_200_000)
        XCTAssertEqual(player.currentPlaybackStatus, .paused)
        XCTAssertEqual(player.timeClock.positionMs, 18_500)
        XCTAssertFalse(backend.recordedEffects.contains { effect in
            if case .updateLockScreen = effect { return true }
            return false
        }, "A restored session stays off the lock screen until it is played")

        player.dispatch(.play)
        player.dispatch(.seekTo(positionMs: 4_200_000))
        XCTAssertEqual(backend.playerEffects.last, .seekToMs(source: .main, positionMs: 4_200_000))
        guard case let .updateLockScreen(metadata, capabilities) = backend.recordedEffects.last else {
            return XCTFail("A seek updates the lock screen")
        }
        XCTAssertEqual(metadata.durationMs, 7_200_000)
        XCTAssertTrue(capabilities.canSeek)

        // The next launch knows the real length before the item is ready.
        player.flushListeningProgress(synchronous: true)
        let (relaunched, _) = try makePlayer(engine: UniFfiBayaanEngine.inMemory(), defaults: defaults)
        XCTAssertTrue(relaunched.restorePersistedSessionIfNeeded())
        XCTAssertEqual(relaunched.playbackState.durationMs, 7_200_000)
        XCTAssertEqual(relaunched.timeClock.positionMs, 4_200_000)
    }

    @MainActor
    func testAQueueJumpInARestoredSessionPublishesTheRealDuration() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let defaults = try makeDefaults()
        let (oldPlayer, _) = try makePlayer(engine: engine, defaults: defaults)
        oldPlayer.loadQueue(source: .main, tracks: [mainTrack(), mainTrack(id: "next", surah: 3)], autoPlay: true)
        oldPlayer.flushListeningProgress(synchronous: true)

        let (player, backend) = try makePlayer(engine: UniFfiBayaanEngine.inMemory(), defaults: defaults)
        XCTAssertTrue(player.restorePersistedSessionIfNeeded())
        player.jumpToQueueIndex(1)
        backend.recordedEffects.removeAll()
        player.audioBackendDidBecomeReady(durationMs: 900_000)

        XCTAssertTrue(backend.recordedEffects.contains { effect in
            if case let .updateLockScreen(metadata, _) = effect { return metadata.durationMs == 900_000 }
            return false
        })
    }

    // MARK: - First launch after the RN app

    private func rnPlayerStore(tracks: String, currentIndex: Int, positionSec: Double) -> String {
        """
        {"state": {
            "settings": {"repeatMode": "queue", "shuffle": false},
            "queue": {"tracks": [\(tracks)], "currentIndex": \(currentIndex), "total": 2},
            "playback": {"state": "paused", "position": \(positionSec), "duration": 1800, "rate": 1}
        }, "version": 0}
        """
    }

    @MainActor
    func testTheQueueOfTheRNAppIsRestored() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let track = { (surah: Int) in
            #"{"id": "abdul-basit-\#(surah)", "url": "file:///old/container/\#(surah).mp3", "title": "S", "artist": "A", "reciterId": "abdul-basit", "reciterName": "A", "surahId": "\#(surah)", "rewayatId": "rw-warsh", "duration": 0}"#
        }
        let deletedUpload = #"{"id": "upload-x", "url": "file:///x", "isUserUpload": true, "userRecitationId": "x", "reciterId": ""}"#
        try engine.setPreference(
            key: "player-store",
            value: rnPlayerStore(tracks: "\(deletedUpload), \(track(1)), \(track(18))", currentIndex: 2, positionSec: 754.5),
            updatedAtMs: 1
        )
        let (player, _) = try makePlayer(engine: engine)

        XCTAssertTrue(player.restorePersistedSessionIfNeeded())
        XCTAssertEqual(player.queueTracks.map(\.surah), [1, 18])
        XCTAssertEqual(player.currentTrackSummary?.surah, 18)
        XCTAssertEqual(player.currentTrackSummary?.rewayahId, "rw-warsh")
        XCTAssertEqual(player.currentTrackSummary?.url, "https://server7.mp3quran.net/basit/warsh/018.mp3")
        XCTAssertEqual(player.currentPlaybackStatus, .paused)
        XCTAssertEqual(player.timeClock.positionMs, 754_500)
        XCTAssertEqual(player.playbackState.durationMs, 1_800_000)
        XCTAssertEqual(player.currentRepeatMode, .all)
    }

    @MainActor
    func testWithoutAQueueTheNewestRecentCardOfTheRNAppIsRestored() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        try engine.recordListeningHistory(
            ListeningHistoryRecord(
                id: "abdul-basit-rw-warsh-2",
                reciterId: "abdul-basit",
                rewayatId: "rw-warsh",
                surahNumber: 2,
                positionMs: 60_000,
                durationMs: 600_000,
                updatedAtMs: 5
            ),
            incrementPlays: false
        )
        let (nativeOnly, _) = try makePlayer(engine: engine)
        XCTAssertFalse(nativeOnly.restorePersistedSessionIfNeeded(), "Only for users of the RN app")

        try engine.setPreference(
            key: "player-store",
            value: rnPlayerStore(tracks: "", currentIndex: 0, positionSec: 0),
            updatedAtMs: 6
        )
        let (player, _) = try makePlayer(engine: engine)
        XCTAssertTrue(player.restorePersistedSessionIfNeeded())
        XCTAssertEqual(player.queueTracks.map(\.surah), [2, 18, 1])
        XCTAssertEqual(player.timeClock.positionMs, 60_000)
    }

    @MainActor
    func testClearingTheCacheForgetsTheQueueOfTheRNApp() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        try engine.setPreference(
            key: "player-store",
            value: rnPlayerStore(
                tracks: #"{"reciterId": "abdul-basit", "surahId": "18", "rewayatId": "rw-warsh"}"#,
                currentIndex: 0,
                positionSec: 10
            ),
            updatedAtMs: 1
        )
        let (player, _) = try makePlayer(engine: engine)
        XCTAssertTrue(player.restorePersistedSessionIfNeeded())
        player.resetPlayerCacheState()

        let (relaunched, _) = try makePlayer(engine: engine)
        XCTAssertFalse(relaunched.restorePersistedSessionIfNeeded())
        XCTAssertEqual(relaunched.currentRepeatMode, .off)
    }

    // MARK: - Mushaf audio

    @MainActor
    private func lockScreenTitles(_ backend: ListeningAudioRecordingBackend) -> [String] {
        backend.recordedEffects.compactMap { effect in
            if case let .updateLockScreen(metadata, _) = effect { return metadata.title }
            return nil
        }
    }

    @MainActor
    func testTheLockScreenNamesTheVerseBeingRecitedInTheMushaf() throws {
        let engine = try makeEngineWithTimings()
        let ikhlas = try engine.surah(number: 112)
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: "rw-mushaf",
            surah: 112,
            json: timingsJson(surah: 112, ayahs: 4),
            source: "r2"
        )
        let (player, backend) = try makePlayer(engine: engine)
        player.playVerse(
            BayaanCoreModels.VerseKey(surah: 112, ayah: 2),
            surahName: ikhlas.name,
            reciterId: "rec",
            reciterName: "R",
            rewayahId: "rw-mushaf",
            audioBaseUrl: "https://example.com/mushaf"
        )
        XCTAssertEqual(lockScreenTitles(backend).last, "\(ikhlas.name) · 112:2")
        player.audioBackendDidBecomeReady(durationMs: 16_000)
        // Rust ignores positions until the start seek has landed.
        player.audioBackendDidUpdatePosition(ms: 4_100, durationMs: 16_000)
        player.audioBackendDidUpdatePosition(ms: 4_200, durationMs: 16_000)

        backend.recordedEffects.removeAll()
        backend.simulatedPositionMs = 8_100
        player.audioBackendDidUpdatePosition(ms: 8_100, durationMs: 16_000)
        player.audioBackendDidUpdatePosition(ms: 8_400, durationMs: 16_000)
        guard case let .updateLockScreen(metadata, _) = backend.recordedEffects.last else {
            return XCTFail("A new verse updates the lock screen")
        }
        XCTAssertEqual(lockScreenTitles(backend), ["\(ikhlas.name) · 112:3"], "Once per verse")
        XCTAssertEqual(metadata.positionMs, 8_100)
        XCTAssertEqual(metadata.durationMs, 16_000)
        XCTAssertTrue(metadata.isPlaying)

        engine.setLanguage(.ar)
        player.audioBackendDidUpdatePosition(ms: 12_100, durationMs: 16_000)
        XCTAssertEqual(lockScreenTitles(backend).last, "\(ikhlas.nameArabic) · 112:4")

        // Skipping while paused moves the verse before the player reports the new position.
        engine.setLanguage(.en)
        _ = try player.mushafPause()
        _ = try player.mushafPreviousVerse()
        XCTAssertEqual(lockScreenTitles(backend).last, "\(ikhlas.name) · 112:3")
    }

    @MainActor
    private func makePlayerWithTimingsServer(
        body: String?,
        failureStatus: Int = 404,
        engineDirectory: URL? = nil
    ) throws -> (player: BayaanAudioPlayer, backend: ListeningAudioRecordingBackend) {
        let engine = try makeEngineWithTimings(in: engineDirectory)
        ListeningAudioTimingsProtocol.body = body
        ListeningAudioTimingsProtocol.failureStatus = failureStatus
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ListeningAudioTimingsProtocol.self]
        let executor = BayaanDownloadExecutor(
            engine: engine,
            documentsDirectory: try makeTempDir(),
            cachesDirectory: try makeTempDir(),
            dataSession: URLSession(configuration: configuration)
        )
        return try makePlayer(engine: engine, downloadExecutor: executor)
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(condition())
    }

    @MainActor
    private func playIkhlasFromVerse3(_ player: BayaanAudioPlayer) {
        player.playVerse(
            BayaanCoreModels.VerseKey(surah: 112, ayah: 3),
            surahName: "Al-Ikhlas",
            reciterId: "rec",
            reciterName: "R",
            rewayahId: "rw-mushaf",
            audioBaseUrl: "https://example.com/mushaf"
        )
    }

    @MainActor
    func testMushafAudioStartsAtTheVerseOnceItsTimingsAreFetched() async throws {
        let (player, backend) = try makePlayerWithTimingsServer(body: timingsJson(surah: 112, ayahs: 4))
        playIkhlasFromVerse3(player)
        XCTAssertEqual(player.playbackState.activeSource, .mushaf)
        XCTAssertEqual(player.currentPlaybackStatus, .loading)
        XCTAssertEqual(backend.playerEffects, [], "Nothing plays before the verse is known")

        try await waitUntil { !backend.playerEffects.isEmpty }
        guard case let .loadAndPlay(.mushaf, track, startMs, _) = backend.playerEffects.first else {
            return XCTFail("The surah loads")
        }
        XCTAssertEqual(track.surah, 112)
        XCTAssertEqual(startMs, 8_000)
        XCTAssertEqual(backend.playerEffects.count, 1)
    }

    @MainActor
    func testMushafAudioWithoutTimingsIsRefusedWithANotice() async throws {
        // A server without the file has no timings to give; one that fails may have them later.
        for (status, code) in [(404, MushafPlaybackErrorCode.timestampsUnavailable), (500, .timestampsLoadFailed)] {
            try await checkRefusal(status: status, code: code)
        }
    }

    @MainActor
    private func checkRefusal(status: Int, code: MushafPlaybackErrorCode) async throws {
        let (player, backend) = try makePlayerWithTimingsServer(body: nil, failureStatus: status)
        player.loadQueue(source: .main, tracks: [mainTrack()], autoPlay: true)
        backend.recordedEffects.removeAll()
        playIkhlasFromVerse3(player)

        try await waitUntil { player.lastMushafErrorMessage != nil }
        XCTAssertEqual(player.lastMushafErrorMessage, code.rawValue)
        XCTAssertEqual(player.activeNotice?.preset, .error, "Started outside the reader, nothing else says it")
        XCTAssertEqual(player.activeNotice?.message, code.message)
        XCTAssertFalse(backend.playerEffects.contains { effect in
            if case .loadAndPlay(.mushaf, _, _, _) = effect { return true }
            return false
        })
        XCTAssertEqual(player.playbackState.activeSource, .main)
        XCTAssertEqual(player.currentPlaybackStatus, .paused)
    }

    @MainActor
    func testPausingDuringAStallEndsTheStall() throws {
        let (player, _) = try makePlayer(engine: makeEngineWithTimings())
        player.loadQueue(source: .main, tracks: [mainTrack()], autoPlay: true)
        player.audioBackendDidBecomeReady(durationMs: 60_000)
        player.audioBackendDidChangeBuffering(true)
        XCTAssertTrue(player.isBuffering)
        player.dispatch(.pause)
        XCTAssertFalse(player.isBuffering, "The backend reports nothing more of it")
    }

    /// The reader plays Al-Ikhlas over the paused Quran player.
    @MainActor
    private func makePlayerWithReaderOverMain(
        defaults: UserDefaults
    ) throws -> (player: BayaanAudioPlayer, backend: ListeningAudioRecordingBackend) {
        let engine = try makeEngineWithTimings()
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: "rw-mushaf",
            surah: 112,
            json: timingsJson(surah: 112, ayahs: 4),
            source: "r2"
        )
        let made = try makePlayer(engine: engine, defaults: defaults)
        made.player.loadQueue(source: .main, tracks: [mainTrack()], autoPlay: true)
        made.player.audioBackendDidBecomeReady(durationMs: 20_000)
        playIkhlasFromVerse3(made.player)
        XCTAssertEqual(made.player.playbackState.activeSource, .mushaf)
        return made
    }

    @MainActor
    func testTheReaderLeavesItsDurationBehind() throws {
        let (player, _) = try makePlayerWithReaderOverMain(defaults: makeDefaults())
        player.audioBackendDidBecomeReady(durationMs: 90_000)
        XCTAssertEqual(player.effectiveDurationMs, 90_000)
        _ = try player.mushafStop()
        XCTAssertEqual(player.playbackState.activeSource, .main)
        XCTAssertEqual(player.effectiveDurationMs, 20_000)
    }

    @MainActor
    func testATrackQueuedWhileTheReaderPlaysIsSaved() throws {
        let defaults = try makeDefaults()
        let (player, _) = try makePlayerWithReaderOverMain(defaults: defaults)
        let first = mainTrack()
        let added = BayaanCoreModels.AudioTrack(
            id: "added-113",
            source: .main,
            title: "Al-Falaq",
            subtitle: "",
            artist: "",
            url: "https://example.com/113.mp3",
            surah: 113
        )
        player.addToQueue([added])
        XCTAssertEqual(player.playbackState.activeSource, .mushaf)

        let (relaunched, _) = try makePlayer(engine: makeEngineWithTimings(), defaults: defaults)
        XCTAssertTrue(relaunched.restorePersistedSessionIfNeeded())
        XCTAssertEqual(relaunched.queueTracks.map(\.id), [first.id, added.id])
        XCTAssertEqual(relaunched.playbackState.currentTrack?.id, first.id)
    }

    /// Timings of Al-Ikhlas from an earlier version of the data, as an older app left them.
    private func storeOutdatedTimings(in directory: URL) throws {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(directory.appendingPathComponent("timestamps_v5.db").path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let rows = (0 ..< 4).map { "('rw-mushaf', 112, \($0 + 1), \($0 * 4_000), \($0 * 4_000 + 4_000), 4000)" }
        let sql = """
        CREATE TABLE ayah_timestamps (
            rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL,
            timestamp_from INTEGER NOT NULL, timestamp_to INTEGER NOT NULL, duration_ms INTEGER NOT NULL,
            PRIMARY KEY (rewayat_id, surah_number, ayah_number)
        );
        CREATE TABLE cached_surahs (
            rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, source TEXT NOT NULL,
            fetched_at INTEGER NOT NULL, data_version INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (rewayat_id, surah_number)
        );
        INSERT INTO ayah_timestamps VALUES \(rows.joined(separator: ", "));
        INSERT INTO cached_surahs VALUES ('rw-mushaf', 112, 'r2', 0, 1);
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
    }

    @MainActor
    func testOutdatedTimingsPlayWithoutAnErrorWhenNewOnesCannotBeFetched() async throws {
        let directory = try makeTempDir()
        try storeOutdatedTimings(in: directory)
        let (player, backend) = try makePlayerWithTimingsServer(
            body: nil,
            failureStatus: 500,
            engineDirectory: directory
        )
        playIkhlasFromVerse3(player)
        XCTAssertEqual(backend.playerEffects, [], "The current timings are asked for first")

        try await waitUntil { !backend.playerEffects.isEmpty }
        guard case let .loadAndPlay(.mushaf, _, startMs, _) = backend.playerEffects.first else {
            return XCTFail("The surah plays from the stored timings")
        }
        XCTAssertEqual(startMs, 8_000)
        XCTAssertTrue(player.mushafState.active)
        XCTAssertNil(player.activeNotice)
        XCTAssertNil(player.lastMushafErrorMessage)
    }

    @MainActor
    func testPausingWhileTheTimingsLoadKeepsTheMushafSilentUntilPlay() async throws {
        let (player, backend) = try makePlayerWithTimingsServer(body: timingsJson(surah: 112, ayahs: 4))
        playIkhlasFromVerse3(player)
        player.dispatch(.pause)

        try await waitUntil { !player.currentSurahTimestamps.isEmpty }
        XCTAssertFalse(backend.playerEffects.contains { effect in
            if case .loadAndPlay = effect { return true }
            return false
        })
        guard case let .loadPaused(.mushaf, _, startMs, _) = backend.playerEffects.last else {
            return XCTFail("The surah is cued at the verse")
        }
        XCTAssertEqual(startMs, 8_000)
        player.dispatch(.play)
        XCTAssertTrue(backend.playerEffects.contains(.resume(source: .mushaf)))
    }

    // MARK: - Reader sessions

    @MainActor
    func testAPausedReaderSessionLeavesFollowAlongToTheSurah() throws {
        let engine = try makeEngineWithTimings()
        let (player, backend) = try makePlayer(engine: engine)
        try startMushaf(player, engine: engine)
        _ = try player.mushafPause()

        player.loadQueue(source: .main, tracks: [mainTrack(surah: 112)], autoPlay: true)
        XCTAssertTrue(player.mushafState.active, "The reader's session is only paused")
        XCTAssertFalse(player.isFollowAlongAvailable, "The surah has no timings yet")
        player.applyCdnTimestampsJson(rewayahId: "rw-main", surah: 112, json: timingsJson(surah: 112, ayahs: 4))

        XCTAssertTrue(player.isFollowAlongAvailable)
        backend.simulatedPositionMs = 12_100
        player.audioBackendDidUpdatePosition(ms: 12_100, durationMs: 20_000)
        XCTAssertEqual(player.activeVerseKey, BayaanCoreModels.VerseKey(surah: 112, ayah: 4))
    }

    @MainActor
    func testPlayFromAVerseReplacesAPausedReaderSession() throws {
        let engine = try makeEngineWithTimings()
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: "rw-mushaf",
            surah: 112,
            json: timingsJson(surah: 112, ayahs: 4),
            source: "r2"
        )
        let (player, backend) = try makePlayer(engine: engine)
        try startMushaf(player, engine: engine)
        _ = try player.mushafPause()
        backend.recordedEffects.removeAll()

        playIkhlasFromVerse3(player)

        XCTAssertEqual(player.mushafState.currentSurah, 112)
        XCTAssertEqual(player.mushafState.currentAyah, 3)
        guard case let .loadAndPlay(.mushaf, track, startMs, _) = backend.playerEffects.last else {
            return XCTFail("The new surah loads")
        }
        XCTAssertEqual(track.surah, 112)
        XCTAssertEqual(startMs, 8_000)
    }

    @MainActor
    func testTimingsAreResolvedByTheCatalogueNameOfTheRewayah() throws {
        let engine = try makeEngineWithTimings()
        _ = try engine.loadRecitersJson("""
        [{"id": "duri-reciter", "name": "Duri Reciter", "slug": "duri-reciter", "rewayat": [
            {"id": "rw-duri", "name": "Aldori A'n Abi Amr", "style": "murattal",
             "server": "https://example.com/duri", "surah_total": 114}
        ]}]
        """)
        let stream = try XCTUnwrap(engine.reciter(id: "duri-reciter")?.rewayat.first)
        XCTAssertNotEqual(stream.displayName, stream.rawName)
        let (player, _) = try makePlayer(engine: engine)

        player.playVerse(
            BayaanCoreModels.VerseKey(surah: 112, ayah: 2),
            surahName: "Al-Ikhlas",
            reciterId: "duri-reciter"
        )
        XCTAssertEqual(player.activeReciterRewayahNameForTimings, stream.rawName)

        // Screens pass the label they show.
        player.playSurah(try engine.surah(number: 112), reciterId: "duri-reciter", rewayahId: "rw-duri")
        player.loadLiveTimestamps(rewayahId: "rw-duri", surah: 112, reciterRewayahName: stream.displayName)
        XCTAssertEqual(player.activeReciterRewayahNameForTimings, stream.rawName)
    }

    // MARK: - Uploads

    @MainActor
    private func playUpload(_ upload: UserUploadRecord) throws -> BayaanCoreModels.AudioTrack {
        let engine = try makeEngineWithTimings()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let documents = try makeTempDir()
        let folder = documents.appendingPathComponent("user-recitations", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data([0]).write(to: folder.appendingPathComponent(upload.localPath))
        let (player, _) = try makePlayer(engine: engine, documentsDirectory: documents)

        XCTAssertTrue(player.playUploadedRecitation(upload))
        return try XCTUnwrap(player.playbackState.currentTrack)
    }

    @MainActor
    func testATaggedUploadPlaysUnderItsSurahNameAndItsRecitersStream() throws {
        let track = try playUpload(UserUploadRecord(
            id: "tagged",
            localPath: "tagged.m4a",
            originalFilename: "voice 12.m4a",
            reciterId: "abdul-basit",
            surahNumber: 36,
            rewayah: "Hafs A'n Assem",
            style: "Murattal",
            uploadType: .surah,
            createdAtMs: 0,
            updatedAtMs: 0
        ))

        XCTAssertEqual(track.title, try makeEngineWithTimings().surah(number: 36).name)
        XCTAssertEqual(track.reciterId, "abdul-basit")
        XCTAssertEqual(track.rewayahId, "rw-hafs")
    }

    @MainActor
    func testAnUnorganizedUploadPlaysWithoutItsFileExtension() throws {
        let track = try playUpload(UserUploadRecord(
            id: "untagged",
            localPath: "untagged.m4a",
            originalFilename: "voice.m4a",
            customReciterId: "my-teacher",
            createdAtMs: 0,
            updatedAtMs: 0
        ))

        XCTAssertEqual(track.title, "voice")
        XCTAssertEqual(track.artist, "My Recitations")
        XCTAssertNil(track.reciterId, "A custom reciter has no page in the catalogue")
    }

    /// Also what CarPlay, the widgets, playlists and Loved show for it.
    @MainActor
    func testAnUploadWithoutAReciterIsNamedAsInReactNative() throws {
        let engine = try makeEngineWithTimings()
        let names: [BayaanCoreModels.LanguageCode: String] = [.en: "My Recitations", .ar: "تلاواتي"]
        for (language, name) in names {
            engine.setLanguage(language)
            XCTAssertEqual(UserAudioUpload.localizedPersonalRecordingLabel(engine: engine, language: language), name)
            XCTAssertEqual(UserAudioUpload.localizedPersonalRecordingLabel(engine: nil, language: language), name)
        }
    }

    // MARK: - Recent cards and resume positions

    @MainActor
    func testAClearedRecentCardDoesNotComeBack() throws {
        var config = BayaanFFI.defaultEngineConfig()
        config.userDbPath = try makeTempDir().appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: config)
        let defaults = try makeDefaults()
        let (player, _) = try makePlayer(engine: engine, defaults: defaults)
        player.loadQueue(source: .main, tracks: [mainTrack()])
        player.audioBackendDidBecomeReady(durationMs: 600_000)

        // The engine notes the track in the player (`dismissedKey`), so its reports make no new card.
        _ = try engine.clearListeningHistory()
        player.dispatch(.seekTo(positionMs: 60_000))
        player.flushListeningProgress(synchronous: true)
        XCTAssertTrue(try engine.listListeningHistory(limit: 10).isEmpty)

        // The next launch restores the same track.
        let relaunchedEngine = try UniFfiBayaanEngine(config: config)
        let (relaunched, _) = try makePlayer(engine: relaunchedEngine, defaults: defaults)
        XCTAssertTrue(relaunched.restorePersistedSessionIfNeeded())
        relaunched.flushListeningProgress(synchronous: true)
        XCTAssertTrue(try relaunchedEngine.listListeningHistory(limit: 10).isEmpty)

        relaunched.loadQueue(source: .main, tracks: [mainTrack()])
        relaunched.flushListeningProgress(synchronous: true)
        XCTAssertEqual(try relaunchedEngine.listListeningHistory(limit: 10).count, 1)
    }

    @MainActor
    func testARewayahDoesNotResumeAtThePositionOfAnotherOne() throws {
        let engine = try makeEngineWithTimings()
        let (player, _) = try makePlayer(engine: engine)
        player.loadQueue(source: .main, tracks: [mainTrack()], startPositionMs: 90_000)

        XCTAssertEqual(player.savedPositionMs(for: mainTrack()), 90_000)
        XCTAssertEqual(player.savedPositionMs(for: mainTrack(id: "other", rewayahId: "rw-other")), 0)
        XCTAssertEqual(player.savedPositionMs(for: mainTrack(id: "any", rewayahId: nil)), 90_000)
    }

    // MARK: - Play from Here and failed timings

    @MainActor
    private func seeks(_ backend: ListeningAudioRecordingBackend) -> [UInt64] {
        backend.recordedEffects.compactMap { effect in
            if case let .seekToMs(_, positionMs) = effect { return positionMs }
            return nil
        }
    }

    @MainActor
    func testAVerseThatCannotBeMatchedToTheTimingsIsNotSoughtTo() throws {
        let engine = try makeEngineWithTimings()
        _ = try engine.loadRecitersJson("""
        [{"id": "duri-reciter", "name": "Duri Reciter", "slug": "duri-reciter", "rewayat": [
            {"id": "rw-duri", "name": "Aldori A'n Abi Amr", "style": "murattal",
             "server": "https://example.com/duri", "surah_total": 114}
        ]}]
        """)
        let (player, backend) = try makePlayer(engine: engine)
        player.playSurah(try engine.surah(number: 112), reciterId: "duri-reciter", rewayahId: "rw-duri")
        // Seven entries are neither count of this surah.
        player.applyCdnTimestampsJson(rewayahId: "rw-duri", surah: 112, json: timingsJson(surah: 112, ayahs: 7))
        XCTAssertEqual(player.currentSurahMapping?.mode, .disabled)
        backend.recordedEffects.removeAll()

        player.seekToAyah(3)
        player.seekToRewayahUnit("112:3", rewayah: .duri, fallbackHafsAyah: 3)

        XCTAssertEqual(seeks(backend), [])
        XCTAssertEqual(player.activeNotice?.title, "Can't start at this verse")
        XCTAssertEqual(player.activeNotice?.preset, .error)

        player.loadQueue(source: .main, tracks: [mainTrack(surah: 112)])
        player.applyCdnTimestampsJson(rewayahId: "rw-main", surah: 112, json: timingsJson(surah: 112, ayahs: 4))
        backend.recordedEffects.removeAll()
        player.seekToAyah(3)
        XCTAssertEqual(seeks(backend), [8_000])
    }

    @MainActor
    func testTimingsThatFailedToLoadAreRequestedAgain() async throws {
        let (player, _) = try makePlayerWithTimingsServer(body: nil)
        player.loadQueue(source: .main, tracks: [mainTrack(surah: 112)])
        try await waitUntil { player.failedTimestampsRequest != nil }

        player.seekToAyah(3)
        XCTAssertEqual(
            player.activeNotice?.message,
            "Couldn't load the verse timings. Check your internet connection and try again."
        )
        // Saying so also asks again.
        player.seekToAyah(3)
        XCTAssertEqual(player.activeNotice?.title, "Preparing verse timing")
        try await waitUntil { player.failedTimestampsRequest != nil }

        // A page that is not a timing file is a failure as well.
        ListeningAudioTimingsProtocol.body = "<html></html>"
        player.retryFailedTimestampsIfNeeded()
        XCTAssertNil(player.failedTimestampsRequest)
        try await waitUntil { player.failedTimestampsRequest != nil }
        XCTAssertNotNil(player.failedTimestampsRequest)

        ListeningAudioTimingsProtocol.body = timingsJson(surah: 112, ayahs: 4)
        player.retryFailedTimestampsIfNeeded()
        try await waitUntil { player.currentSurahTimestamps.count == 4 }
        XCTAssertNil(player.failedTimestampsRequest)
    }

    @MainActor
    func testNoTimingsAreAskedForWhereTheCatalogueListsNone() async throws {
        let (player, _) = try makePlayerWithTimingsServer(body: timingsJson(surah: 112, ayahs: 4))
        _ = try player.engine.loadRecitersJson(Self.recitersJson)
        let unlisted = mainTrack(surah: 112, reciterId: "abdul-basit", rewayahId: "rw-hafs")
        player.loadQueue(source: .main, tracks: [unlisted])
        try await waitUntil { player.failedTimestampsRequest != nil }
        XCTAssertTrue(player.currentSurahTimestamps.isEmpty)
        XCTAssertFalse(player.isFollowAlongAvailable)
    }

    // MARK: - Downloads and uploads

    @MainActor
    func testTheFileNamedByADownloadRecordPlays() throws {
        let engine = try makeEngineWithTimings()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let documents = try makeTempDir()
        let fileName = "001_merged-reciter_rw-hafs.mp3"
        try Data("mp3".utf8).write(to: documents.appendingPathComponent(fileName))
        try engine.upsertDownloadedSurah(DownloadedSurahModel(
            reciterId: "abdul-basit",
            rewayatId: "rw-hafs",
            surahNumber: 1,
            localPath: fileName,
            fileSizeBytes: 3,
            downloadedAtMs: 0
        ))
        let executor = BayaanDownloadExecutor(
            engine: engine,
            documentsDirectory: documents,
            cachesDirectory: try makeTempDir(),
            dataSession: URLSession(configuration: .ephemeral)
        )
        let (player, _) = try makePlayer(engine: engine, documentsDirectory: documents, downloadExecutor: executor)

        player.playSurah(try engine.surah(number: 1), reciterId: "abdul-basit", rewayahId: "rw-hafs")

        let localPath = try XCTUnwrap(player.playbackState.currentTrack?.localPath)
        XCTAssertEqual((localPath as NSString).lastPathComponent, fileName)
    }

    func testAnUploadWithoutItsFileDoesNotPlayTheCatalogueDownload() throws {
        let documents = try makeTempDir()
        let download = documents.appendingPathComponent("002_rec_rw-main.mp3")
        try Data("mp3".utf8).write(to: download)

        func resolve(_ id: String) -> String? {
            BayaanAudioURLResolver.resolvePlayableURL(
                for: mainTrack(id: id),
                recordedDownload: download,
                documentsDirectory: documents,
                bundledDataRoots: []
            )?.lastPathComponent
        }

        XCTAssertEqual(resolve("catalogue"), "002_rec_rw-main.mp3")
        XCTAssertEqual(resolve("upload-gone"), "upload-gone.mp3")
    }

    @MainActor
    func testAnEstimatedDurationDoesNotReplaceTheMeasuredOne() async throws {
        let engine = try makeEngineWithTimings()
        let (player, _) = try makePlayer(engine: engine)
        player.loadQueue(source: .main, tracks: [mainTrack()])
        player.audioBackendDidBecomeReady(durationMs: 700_000)
        player.flushListeningProgress(synchronous: true)

        player.loadQueue(source: .main, tracks: [mainTrack()])

        try await waitUntil { (try? engine.listListeningHistory(limit: 1).first?.playCount) == 2 }
        XCTAssertEqual(try engine.listListeningHistory(limit: 1).first?.durationMs, 700_000)
    }

    @MainActor
    func testAShubahRecitationIsShownInShubah() throws {
        let engine = try makeEngineWithTimings()
        _ = try engine.loadRecitersJson("""
        [{"id": "shubah-reciter", "name": "Shubah Reciter", "slug": "shubah-reciter", "rewayat": [
            {"id": "rw-shubah", "name": "Shu'bah A'n Assem", "style": "murattal",
             "server": "https://example.com/shubah", "surah_total": 114}
        ]}]
        """)
        let (player, _) = try makePlayer(engine: engine)
        player.playSurah(try engine.surah(number: 112), reciterId: "shubah-reciter", rewayahId: "rw-shubah")

        let resolved = player.resolvedRewayah(for: player.playbackState.currentTrack)

        XCTAssertEqual(resolved.rewayah, .shubah)
        XCTAssertFalse(resolved.isFallback)
    }
}
