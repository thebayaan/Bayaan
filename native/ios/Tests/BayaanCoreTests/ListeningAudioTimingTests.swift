// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class AudioTimingRecordingBackend: AudioExecutionBackend {
    var recordedEffects: [AudioEffect] = []

    func execute(effect: AudioEffect) {
        recordedEffects.append(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 { 0 }

    var seeks: [UInt64] {
        recordedEffects.compactMap { effect in
            if case let .seekToMs(_, positionMs) = effect { return positionMs }
            return nil
        }
    }

    var lockScreenArtists: [String] {
        recordedEffects.compactMap { effect in
            if case let .updateLockScreen(metadata, _) = effect { return metadata.artist }
            return nil
        }
    }

    var lockScreenTitles: [String] {
        recordedEffects.compactMap { effect in
            if case let .updateLockScreen(metadata, _) = effect { return metadata.title }
            return nil
        }
    }

    /// The track and the place the one native player ends up at after the recorded effects.
    var nativePlayer: (trackId: String, positionMs: UInt64, isPlaying: Bool) {
        var player: (trackId: String, positionMs: UInt64, isPlaying: Bool) = ("", 0, false)
        for effect in recordedEffects {
            switch effect {
            case let .loadAndPlay(_, track, startMs, _): player = (track.id, startMs, true)
            case let .loadPaused(_, track, startMs, _): player = (track.id, startMs, false)
            case let .seekToMs(_, positionMs): player.positionMs = positionMs
            case .resume: player.isPlaying = true
            case .pause, .stop: player.isPlaying = false
            default: break
            }
        }
        return player
    }

    var movesPlayback: Bool {
        recordedEffects.contains { effect in
            switch effect {
            case .resume, .loadAndPlay, .loadPaused, .seekToMs, .pause, .stop: true
            default: false
            }
        }
    }

    var startsPlayback: Bool {
        recordedEffects.contains { effect in
            switch effect {
            case .resume, .loadAndPlay: true
            default: false
            }
        }
    }
}

private actor AudioTimingSampleGate {
    private var isOpen = false

    func open() {
        isOpen = true
    }

    func waitUntilOpen() async throws {
        while !isOpen {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }
}

final class ListeningAudioTimingTests: XCTestCase {
    private static let recitersJson = """
    [
        {"id": "hafs-reciter", "name": "Hafs Reciter", "slug": "hafs-reciter", "rewayat": [
            {"id": "rw-hafs-t", "name": "Hafs A'n Assem", "style": "murattal",
             "server": "https://example.com/hafs", "surah_total": 114}
        ]},
        {"id": "timed-reciter", "name": "Timed Reciter", "slug": "timed-reciter", "rewayat": [
            {"id": "rw-timed", "name": "Hafs A'n Assem", "style": "murattal",
             "server": "https://example.com/timed", "surah_total": 114, "has_timestamps": true}
        ]},
        {"id": "warsh-reciter", "name": "Warsh Reciter", "slug": "warsh-reciter", "rewayat": [
            {"id": "warsh-t", "name": "Warsh A'n Nafi'", "style": "murattal",
             "server": "https://example.com/warsh", "surah_total": 114}
        ]}
    ]
    """

    /// The surahs that tell a Warsh-numbered timing set from a Hafs one, and Al-Baqarah.
    private static let warshSurahs: [UInt16] = [1, 2, 96, 99, 101, 106, 107]

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("listening_audio_timing_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeEngine() throws -> UniFfiBayaanEngine {
        var config = BayaanFFI.defaultEngineConfig()
        config.userDbPath = try makeTempDir().appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: config)
        _ = try engine.loadRecitersJson(Self.recitersJson)
        return engine
    }

    @MainActor
    private func makePlayer(
        engine: UniFfiBayaanEngine
    ) throws -> (player: BayaanAudioPlayer, backend: AudioTimingRecordingBackend) {
        let suiteName = "com.bayaan.tests.listeningAudioTiming.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = AudioTimingRecordingBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
            audioSessionCoordinator: coordinator,
            documentsDirectory: try makeTempDir(),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.listeningAudioTiming"
        )
        return (player, backend)
    }

    /// One entry each 4 seconds from `startMs`.
    private func timingsJson(surah: UInt16, ayahs: UInt16, startMs: UInt64 = 0) -> String {
        let entries = (1...ayahs).map { ayah -> String in
            let from = startMs + UInt64(ayah - 1) * 4_000
            return #"{"surah_number":\#(surah),"ayah_number":\#(ayah),"timestamp_from":\#(from),"timestamp_to":\#(from + 4_000),"duration":4000}"#
        }
        return "[\(entries.joined(separator: ","))]"
    }

    private func warshFixture(_ surah: UInt16) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // BayaanCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // ios
            .deletingLastPathComponent() // native
            .appendingPathComponent("crates/bayaan-audio/tests/fixtures/timings/warsh-14", isDirectory: true)
            .appendingPathComponent("\(String(format: "%03d", surah)).json")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func cache(_ engine: UniFfiBayaanEngine, rewayatId: String, surah: UInt16, json: String) throws {
        _ = try engine.timestampsCacheSurahJson(rewayatId: rewayatId, surah: surah, json: json, source: "r2")
    }

    @MainActor
    private func play(_ player: BayaanAudioPlayer, engine: UniFfiBayaanEngine, surah: UInt16, seekToAyah: UInt16? = nil) throws {
        player.playSurah(
            try engine.surah(number: surah),
            reciterId: "hafs-reciter",
            rewayahId: "rw-hafs-t",
            seekToAyah: seekToAyah
        )
    }

    @MainActor
    private func tick(_ player: BayaanAudioPlayer, _ ms: UInt64) {
        player.audioBackendDidUpdatePosition(ms: ms, durationMs: 2_000_000)
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(condition())
    }

    // MARK: - CarPlay ayah label

    @MainActor
    func testTheCarNamesTheRecitedAyahAndDropsItWithTheVerse() throws {
        let engine = try makeEngine()
        // The first verse starts after an isti'adha and basmala of 5 seconds.
        try cache(engine, rewayatId: "rw-hafs-t", surah: 2, json: timingsJson(surah: 2, ayahs: 286, startMs: 5_000))
        let (player, backend) = try makePlayer(engine: engine)
        player.setCarMode(true)
        try play(player, engine: engine, surah: 2)

        tick(player, 1_000)
        XCTAssertEqual(player.lockScreen?.artist, "Hafs Reciter", "No verse is recited yet")
        tick(player, 5_000 + 254 * 4_000 + 100)
        XCTAssertEqual(player.lockScreen?.artist, "Hafs Reciter · Ayah 255 of 286")

        // A surah without timings, by the same reciter.
        backend.recordedEffects.removeAll()
        try play(player, engine: engine, surah: 36)
        XCTAssertEqual(player.lockScreen?.artist, "Hafs Reciter")
        XCTAssertEqual(backend.lockScreenArtists.last, "Hafs Reciter")
        tick(player, 9_000)
        XCTAssertEqual(player.lockScreen?.artist, "Hafs Reciter")
    }

    @MainActor
    func testTheCarDoesNotKeepTheAyahOfAnEarlierConnection() throws {
        let engine = try makeEngine()
        try cache(engine, rewayatId: "rw-hafs-t", surah: 112, json: timingsJson(surah: 112, ayahs: 4))
        let (player, backend) = try makePlayer(engine: engine)
        player.setCarMode(true)
        try play(player, engine: engine, surah: 112)
        tick(player, 4_100)
        XCTAssertEqual(player.lockScreen?.artist, "Hafs Reciter · Ayah 2 of 4")

        player.setCarMode(false)
        try play(player, engine: engine, surah: 36)
        backend.recordedEffects.removeAll()
        player.setCarMode(true)
        XCTAssertFalse(backend.lockScreenArtists.contains { $0.contains("Ayah") })
    }

    @MainActor
    func testTheCarNamesTheAyahInArabic() throws {
        let engine = try makeEngine()
        engine.setLanguage(.ar)
        try cache(engine, rewayatId: "rw-hafs-t", surah: 112, json: timingsJson(surah: 112, ayahs: 4))
        let (player, _) = try makePlayer(engine: engine)
        player.setCarMode(true)
        try play(player, engine: engine, surah: 112)
        tick(player, 4_100)
        let artist = try XCTUnwrap(player.lockScreen?.artist)
        XCTAssertTrue(artist.hasSuffix("الآية ٢ من ٤"), artist)
    }

    @MainActor
    func testTheCarCountsAWarshRecitationInItsOwnVerses() throws {
        let engine = try makeEngine()
        for surah in Self.warshSurahs {
            try cache(engine, rewayatId: "warsh-t", surah: surah, json: warshFixture(surah))
        }
        let (player, _) = try makePlayer(engine: engine)
        player.setCarMode(true)
        player.playSurah(try engine.surah(number: 2), reciterId: "warsh-reciter", rewayahId: "warsh-t")
        let raw = try engine.timestampsRawForSurah(rewayatId: "warsh-t", surah: 2)
        let entry = try XCTUnwrap(raw.first { $0.ayah == 253 })
        tick(player, entry.timestampFromMs + 100)

        XCTAssertEqual(player.currentMappedAyah?.primaryHafsAyah, 255)
        XCTAssertEqual(player.lockScreen?.artist, "Warsh Reciter · Ayah 253 of 285")
    }

    @MainActor
    func testRemoteNextStepsByVerseInTheMushaf() throws {
        let engine = try makeEngine()
        try cache(engine, rewayatId: "rw-hafs-t", surah: 112, json: timingsJson(surah: 112, ayahs: 4))
        let (player, backend) = try makePlayer(engine: engine)
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "rw-hafs-t",
            reciterName: "Hafs Reciter",
            serverUrl: "https://example.com/hafs",
            surah: 112,
            startAyah: 1
        ))
        backend.recordedEffects.removeAll()
        player.handleRemoteCommand(.skipNext)
        player.setCarMode(true)
        player.handleRemoteCommand(.skipNext)
        XCTAssertEqual(backend.seeks, [4_000, 8_000])
        XCTAssertEqual(player.mushafState.currentSurah, 112)
    }

    // MARK: - Speed, repeat and the start verse

    @MainActor
    func testTheReadersSpeedLeavesTheMainPlayersAlone() throws {
        let engine = try makeEngine()
        try cache(engine, rewayatId: "rw-hafs-t", surah: 1, json: timingsJson(surah: 1, ayahs: 7))
        let (player, _) = try makePlayer(engine: engine)
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "rw-hafs-t",
            reciterName: "Hafs Reciter",
            serverUrl: "https://example.com/hafs",
            surah: 1,
            startAyah: 1
        ))
        _ = try player.mushafSetRate(0.75)
        XCTAssertEqual(player.mushafState.rate, 0.75, accuracy: 0.001)
        XCTAssertEqual(try engine.getAppSettings().playbackSpeed, 1.0, accuracy: 0.001)

        _ = try player.mushafStop()
        try play(player, engine: engine, surah: 112)
        XCTAssertEqual(player.playbackState.playbackRate, 1.0, accuracy: 0.001)
    }

    @MainActor
    func testRepeatOnAPausedOrFinishedSurahStartsIt() throws {
        let engine = try makeEngine()
        try cache(engine, rewayatId: "rw-hafs-t", surah: 112, json: timingsJson(surah: 112, ayahs: 4))
        let (player, backend) = try makePlayer(engine: engine)
        try play(player, engine: engine, surah: 112)
        let config = VerseRepeatStudioConfig(surahNumber: 112, fromAyah: 2, toAyah: 3)

        for isFinished in [false, true] {
            if isFinished {
                player.stopVerseRepeatStudio()
                player.dispatch(.setRepeatMode(mode: .off))
                player.audioBackendDidFinishCurrentItem()
                XCTAssertEqual(player.currentPlaybackStatus, .ended)
            } else {
                player.dispatch(.pause)
            }
            backend.recordedEffects.removeAll()
            player.startVerseRepeatStudio(config)

            XCTAssertTrue(backend.startsPlayback, "finished: \(isFinished)")
            XCTAssertNotEqual(player.currentPlaybackStatus, .paused)
            XCTAssertNotEqual(player.currentPlaybackStatus, .ended)
            XCTAssertEqual(player.currentTrackSummary?.surah, 112)
            XCTAssertEqual(player.playbackState.positionMs, 4_000, "finished: \(isFinished)")
        }
    }

    @MainActor
    func testADhikrInBetweenLeavesTheRepeatedRangeAlone() throws {
        let engine = try makeEngine()
        try cache(engine, rewayatId: "rw-hafs-t", surah: 112, json: timingsJson(surah: 112, ayahs: 4))
        let (player, backend) = try makePlayer(engine: engine)
        try play(player, engine: engine, surah: 112)
        player.startVerseRepeatStudio(VerseRepeatStudioConfig(surahNumber: 112, fromAyah: 2, toAyah: 3, rangeRepeatCount: 0))
        player.audioBackendDidBecomeReady(durationMs: 60_000)
        XCTAssertTrue(player.repeatStudio.isActive)

        let dhikr = BayaanCoreModels.AudioTrack(
            id: "adhkar:1", source: .adhkar, title: "Dhikr", subtitle: "Morning", artist: "Hisnul Muslim",
            url: "https://example.com/adhkar_1.mp3", durationMs: 10_000
        )
        _ = try player.startAdhkarSession(
            categoryId: "morning-adhkar", categoryTitle: "Morning Adhkar",
            items: [AdhkarItemSpecModel(track: dhikr, repeatCount: 1)]
        )
        player.audioBackendDidBecomeReady(durationMs: 10_000)
        // What the reader of the adhkar sends for each one.
        player.dispatch(.setRepeatMode(mode: .off))
        player.dispatch(.seekTo(positionMs: 0))
        for ms in stride(from: UInt64(0), through: 9_000, by: 500) { tick(player, ms) }
        XCTAssertEqual(player.playbackState.activeSource, .adhkar)
        XCTAssertEqual(player.playbackState.positionMs, 9_000, "The range does not move the dhikr")
        XCTAssertTrue(player.repeatStudio.isActive)

        // Back in the surah, 112:3 ends at 12 s and leads to 112:2 again, at 4 s.
        player.playMainPlayer()
        player.audioBackendDidBecomeReady(durationMs: 60_000)
        XCTAssertEqual(player.playbackState.currentTrack?.surah, 112)
        XCTAssertEqual(player.playbackState.repeatMode, .ayahRange)
        XCTAssertTrue(player.repeatStudio.isActive)
        backend.recordedEffects.removeAll()
        for ms in stride(from: UInt64(4_000), through: 12_400, by: 200) where backend.seeks.isEmpty { tick(player, ms) }
        XCTAssertEqual(backend.seeks, [4_000], "The range repeats")
        XCTAssertEqual(player.currentPlaybackStatus, .playing)
    }

    @MainActor
    func testARepeatedRangeThatIsThroughEndsTheListeningTime() throws {
        let engine = try makeEngine()
        try cache(engine, rewayatId: "rw-hafs-t", surah: 112, json: timingsJson(surah: 112, ayahs: 4))
        let (player, _) = try makePlayer(engine: engine)
        final class Clock: @unchecked Sendable { var nowMs: Int64 = 1_000_000 }
        let clock = Clock()
        player.clockMsProvider = { clock.nowMs }
        try play(player, engine: engine, surah: 112)
        player.startVerseRepeatStudio(
            VerseRepeatStudioConfig(surahNumber: 112, fromAyah: 2, toAyah: 2, verseRepeatCount: 1, rangeRepeatCount: 1)
        )
        player.audioBackendDidBecomeReady(durationMs: 60_000)
        let startMs = player.playbackState.positionMs
        for ms in stride(from: startMs, through: startMs + 12_000, by: 200) where player.currentPlaybackStatus == .playing {
            clock.nowMs += 200
            tick(player, ms)
        }
        XCTAssertEqual(player.currentPlaybackStatus, .paused, "The range is through")

        let listened = player.listenedMsSinceLaunch
        XCTAssertGreaterThan(listened, 0)
        clock.nowMs += 3_600_000
        XCTAssertEqual(player.listenedMsSinceLaunch, listened, "An hour of silence is not listening")
    }

    /// Warsh divides Hafs 106:4 into its verses 4 and 5.
    @MainActor
    func testRepeatingTheSecondHalfOfADividedVerseStartsAndLoopsThere() throws {
        let engine = try makeEngine()
        for surah in Self.warshSurahs {
            try cache(engine, rewayatId: "warsh-t", surah: surah, json: warshFixture(surah))
        }
        let (player, backend) = try makePlayer(engine: engine)
        player.playSurah(try engine.surah(number: 106), reciterId: "warsh-reciter", rewayahId: "warsh-t")
        let entries = try engine.timestampsRawForSurah(rewayatId: "warsh-t", surah: 106)
        let first = try XCTUnwrap(entries.first { $0.ayah == 4 })
        let second = try XCTUnwrap(entries.first { $0.ayah == 5 })

        var config = VerseRepeatStudioConfig(surahNumber: 106, fromAyah: 4, toAyah: 4, verseRepeatCount: 2)
        player.startVerseRepeatStudio(config)
        XCTAssertEqual(player.playbackState.positionMs, first.timestampFromMs, "The whole Hafs verse")
        player.stopVerseRepeatStudio()

        let half = AudioUnitTargetModel(rewayah: .warsh, surah: 106, ayah: 5, hafsFirstAyah: 4, hafsLastAyah: 4)
        config.startUnit = half
        config.endUnit = half
        player.startVerseRepeatStudio(config)
        XCTAssertEqual(player.playbackState.positionMs, second.timestampFromMs)
        backend.recordedEffects.removeAll()

        // Rust ignores positions until the start seek has settled there.
        for ms in stride(from: second.timestampFromMs, through: second.timestampToMs + 400, by: 200) {
            tick(player, ms)
        }
        XCTAssertEqual(backend.seeks.first, second.timestampFromMs, "The second pass starts at the half, not at the verse")
    }

    @MainActor
    private func playFatihaFromVerse5BeforeTheNumberingIsKnown(
        engine: UniFfiBayaanEngine,
        player: BayaanAudioPlayer,
        gate: AudioTimingSampleGate
    ) throws {
        var samples: [UInt16: String] = [:]
        for surah in Self.warshSurahs {
            samples[surah] = try warshFixture(surah)
        }
        let fixtures = samples
        player.timingVoteSampleFetcher = { _, surah in
            try await gate.waitUntilOpen()
            guard let json = fixtures[surah] else { throw URLError(.fileDoesNotExist) }
            return json
        }
        try cache(engine, rewayatId: "warsh-t", surah: 1, json: warshFixture(1))
        player.playSurah(
            try engine.surah(number: 1),
            reciterId: "warsh-reciter",
            rewayahId: "warsh-t",
            seekToAyah: 5
        )
        XCTAssertEqual(player.currentSurahMapping?.needsSetClass, true)
    }

    @MainActor
    func testAStartVerseWaitsForTheRecitersNumbering() async throws {
        let engine = try makeEngine()
        let (player, backend) = try makePlayer(engine: engine)
        let gate = AudioTimingSampleGate()
        try playFatihaFromVerse5BeforeTheNumberingIsKnown(engine: engine, player: player, gate: gate)
        XCTAssertEqual(backend.seeks, [])

        await gate.open()
        try await waitUntil { !backend.seeks.isEmpty }
        let start = try XCTUnwrap(engine.timingStartEntryForHafsAyah(
            rewayatId: "warsh-t",
            surah: 1,
            hafsAyah: 5,
            reciterRewayahName: "Warsh A'n Nafi'"
        ))
        XCTAssertEqual(start.ayah, 4, "Warsh does not count the basmala")
        XCTAssertEqual(backend.seeks, [start.timestampFromMs])
    }

    @MainActor
    func testASeekCancelsTheWaitingStartVerse() async throws {
        let engine = try makeEngine()
        let (player, backend) = try makePlayer(engine: engine)
        let gate = AudioTimingSampleGate()
        try playFatihaFromVerse5BeforeTheNumberingIsKnown(engine: engine, player: player, gate: gate)
        player.dispatch(.seekTo(positionMs: 1_000))

        await gate.open()
        try await waitUntil { player.currentSurahMapping?.mode == .riwayah }
        XCTAssertEqual(backend.seeks, [1_000])
    }

    @MainActor
    func testATimingVoteOfAPausedReaderLeavesTheSurahsTimings() async throws {
        let engine = try makeEngine()
        let (player, _) = try makePlayer(engine: engine)
        var samples: [UInt16: String] = [:]
        for surah in Self.warshSurahs {
            samples[surah] = try warshFixture(surah)
        }
        let fixtures = samples
        let gate = AudioTimingSampleGate()
        player.timingVoteSampleFetcher = { _, surah in
            try await gate.waitUntilOpen()
            guard let json = fixtures[surah] else { throw URLError(.fileDoesNotExist) }
            return json
        }
        try cache(engine, rewayatId: "warsh-t", surah: 1, json: warshFixture(1))
        try cache(engine, rewayatId: "rw-hafs-t", surah: 112, json: timingsJson(surah: 112, ayahs: 4))
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "warsh-t",
            reciterName: "Warsh Reciter",
            serverUrl: "https://example.com/warsh",
            surah: 1,
            startAyah: 1,
            reciterRewayahName: "Warsh A'n Nafi'"
        ))
        _ = try player.mushafPause()
        try play(player, engine: engine, surah: 112)

        await gate.open()
        try await waitUntil { engine.timingKnownSetClass(rewayatId: "warsh-t", reciterRewayahName: nil) != .unknown }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(player.currentSurahTimestamps.map(\.surahNumber), [112, 112, 112, 112])
    }

    // MARK: - The order of Repeat Studio's Start

    @MainActor
    private func finishedPlaylistOnIkhlas() throws -> (player: BayaanAudioPlayer, backend: AudioTimingRecordingBackend) {
        let engine = try makeEngine()
        try cache(engine, rewayatId: "rw-hafs-t", surah: 112, json: timingsJson(surah: 112, ayahs: 4))
        let (player, backend) = try makePlayer(engine: engine)
        let tracks = [111, 112].map { surah in
            BayaanCoreModels.AudioTrack(
                id: "track-\(surah)",
                source: .main,
                title: "Surah \(surah)",
                subtitle: "",
                artist: "Hafs Reciter",
                url: "https://example.com/hafs/\(surah).mp3",
                surah: UInt16(surah),
                reciterId: "hafs-reciter",
                rewayahId: "rw-hafs-t"
            )
        }
        player.playPlaylist(tracks: tracks, startIndex: 1)
        player.audioBackendDidFinishCurrentItem()
        XCTAssertEqual(player.currentPlaybackStatus, .ended)
        return (player, backend)
    }

    /// The studio's seek takes the channel out of `Ended`, so the Play after it goes on from the first verse.
    @MainActor
    func testRepeatOnAFinishedQueueSeeksThenPlays() throws {
        let (player, backend) = try finishedPlaylistOnIkhlas()
        player.startVerseRepeatStudio(VerseRepeatStudioConfig(surahNumber: 112, fromAyah: 2, toAyah: 3))

        XCTAssertEqual(player.playbackState.currentTrack?.id, "track-112")
        XCTAssertEqual(player.playbackState.positionMs, 4_000)
        XCTAssertEqual(backend.nativePlayer.trackId, "track-112")
        XCTAssertEqual(backend.nativePlayer.positionMs, 4_000)
        XCTAssertTrue(backend.nativePlayer.isPlaying)
    }

    /// Why Play may not come first: on a finished queue it moves on to another track.
    @MainActor
    func testPlayOnAFinishedQueueLeavesTheSurahToRepeat() throws {
        let (player, backend) = try finishedPlaylistOnIkhlas()
        player.dispatch(.play)

        XCTAssertEqual(player.playbackState.currentTrack?.id, "track-111")
        XCTAssertEqual(backend.nativePlayer.trackId, "track-111")
        XCTAssertEqual(backend.nativePlayer.positionMs, 0)
    }

    // MARK: - The shown mushaf

    @MainActor
    private func startWarshReader(
        engine: UniFfiBayaanEngine,
        player: BayaanAudioPlayer
    ) throws -> RawAyahTimingModel {
        for surah in Self.warshSurahs {
            try cache(engine, rewayatId: "warsh-t", surah: surah, json: warshFixture(surah))
        }
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "warsh-t",
            reciterName: "Warsh Reciter",
            serverUrl: "https://example.com/warsh",
            surah: 2,
            startAyah: 1,
            reciterRewayahName: "Warsh A'n Nafi'",
            mushafRewayah: .hafs,
            reciterId: "warsh-reciter"
        ))
        let raw = try engine.timestampsRawForSurah(rewayatId: "warsh-t", surah: 2)
        return try XCTUnwrap(raw.first { $0.ayah == 1 })
    }

    @MainActor
    func testSwitchingTheShownMushafRenumbersTheReadersSessionAtOnce() throws {
        let engine = try makeEngine()
        let (player, backend) = try makePlayer(engine: engine)
        let first = try startWarshReader(engine: engine, player: player)
        tick(player, first.timestampFromMs + 100)
        // The reciter's first verse is Hafs 2:1 and 2:2.
        let hafsLabel = try XCTUnwrap(player.mushafState.currentVerseLabel)
        XCTAssertNotEqual(hafsLabel, "2:1")
        XCTAssertEqual(player.currentMappedAyah?.unitKeys, ["2:1", "2:2"])
        XCTAssertEqual(player.activeVerseKey, BayaanCoreModels.VerseKey(surah: 2, ayah: 1))

        for isPaused in [false, true] {
            if isPaused {
                _ = try player.mushafPause()
                player.setDisplayedMushafRewayah(.hafs)
                XCTAssertEqual(player.mushafState.currentVerseLabel, hafsLabel)
                XCTAssertEqual(player.currentMappedAyah?.unitKeys, ["2:1", "2:2"])
            }
            backend.recordedEffects.removeAll()
            player.setDisplayedMushafRewayah(.warsh)

            XCTAssertEqual(player.displayedMushafRewayah, .warsh)
            XCTAssertEqual(player.mushafState.currentVerseLabel, "2:1", "paused: \(isPaused)")
            XCTAssertEqual(player.currentSurahMapping?.entries.first { $0.reciterVerseKey == "2:2" }?.unitKeys, ["2:2"])
            XCTAssertEqual(player.currentMappedAyah?.unitKeys, ["2:1"], "paused: \(isPaused)")
            XCTAssertEqual(player.activeVerseKey, BayaanCoreModels.VerseKey(surah: 2, ayah: 1))
            let title = try XCTUnwrap(backend.lockScreenTitles.last)
            XCTAssertTrue(title.hasSuffix(" · 2:1"), title)
            XCTAssertFalse(backend.movesPlayback, "paused: \(isPaused)")
            XCTAssertEqual(player.mushafState.paused, isPaused)
        }
    }

    @MainActor
    func testSwitchingTheShownMushafLeavesTheMainPlayer() throws {
        let engine = try makeEngine()
        let (player, backend) = try makePlayer(engine: engine)
        _ = try startWarshReader(engine: engine, player: player)
        _ = try player.mushafPause()
        player.setCarMode(true)
        player.playSurah(try engine.surah(number: 2), reciterId: "warsh-reciter", rewayahId: "warsh-t")
        let raw = try engine.timestampsRawForSurah(rewayatId: "warsh-t", surah: 2)
        tick(player, try XCTUnwrap(raw.first { $0.ayah == 253 }).timestampFromMs + 100)

        let mapping = player.currentSurahMapping
        let mapped = player.currentMappedAyah
        let lockScreen = player.lockScreen
        backend.recordedEffects.removeAll()
        player.setDisplayedMushafRewayah(.warsh)
        player.setDisplayedMushafRewayah(.hafs)
        player.setDisplayedMushafRewayah(.warsh)

        XCTAssertEqual(player.currentSurahMapping, mapping)
        XCTAssertEqual(player.currentMappedAyah, mapped)
        XCTAssertEqual(player.lockScreen, lockScreen)
        XCTAssertFalse(backend.movesPlayback)
        XCTAssertEqual(backend.lockScreenTitles, [])
        XCTAssertEqual(player.activeChannel, .main)
    }

    // MARK: - The reader's session

    @MainActor
    private func startIkhlasReader(
        _ player: BayaanAudioPlayer,
        rewayatId: String = "rw-hafs-t",
        reciterId: String = "hafs-reciter",
        startAyah: UInt16 = 1,
        endAyah: UInt16? = nil
    ) throws {
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: rewayatId,
            reciterName: "Hafs Reciter",
            serverUrl: "https://example.com/hafs",
            surah: 112,
            startAyah: startAyah,
            rangeStartSurah: endAyah == nil ? nil : 112,
            rangeStartAyah: endAyah == nil ? nil : startAyah,
            rangeEndSurah: endAyah == nil ? nil : 112,
            rangeEndAyah: endAyah,
            reciterId: reciterId
        ))
    }

    @MainActor
    func testRepeatStudioGivesARunningReaderThePickedHalfOfAVerse() throws {
        let engine = try makeEngine()
        for surah in Self.warshSurahs {
            try cache(engine, rewayatId: "warsh-t", surah: surah, json: warshFixture(surah))
        }
        let (player, backend) = try makePlayer(engine: engine)
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "warsh-t",
            reciterName: "Warsh Reciter",
            serverUrl: "https://example.com/warsh",
            surah: 106,
            startAyah: 1,
            mushafRewayah: .warsh,
            reciterId: "warsh-reciter"
        ))
        XCTAssertTrue(player.readerOwnsPlayback)

        let entries = try engine.timestampsRawForSurah(rewayatId: "warsh-t", surah: 106)
        let start = try XCTUnwrap(entries.first { $0.ayah == 1 }).timestampFromMs
        let second = try XCTUnwrap(entries.first { $0.ayah == 5 })

        let half = AudioUnitTargetModel(rewayah: .warsh, surah: 106, ayah: 5, hafsFirstAyah: 4, hafsLastAyah: 4)
        player.configureRepeatStudio(VerseRepeatStudioConfig(
            surahNumber: 106, fromAyah: 4, toAyah: 4, verseRepeatCount: 1, rangeRepeatCount: 2, isActive: true,
            startUnit: half, endUnit: half
        ))
        player.audioBackendDidBecomeReady(durationMs: second.timestampToMs + 1_000)
        backend.recordedEffects.removeAll()
        for ms in stride(from: start, through: second.timestampToMs + 400, by: 200) where backend.seeks.isEmpty {
            tick(player, ms)
        }
        XCTAssertEqual(backend.seeks, [second.timestampFromMs], "Back to the half, not to the whole Hafs verse")
    }

    @MainActor
    func testARangeThatEndedDoesNotStayPaused() throws {
        let engine = try makeEngine()
        try cache(engine, rewayatId: "rw-hafs-t", surah: 112, json: timingsJson(surah: 112, ayahs: 4))
        let (player, backend) = try makePlayer(engine: engine)
        try startIkhlasReader(player, startAyah: 2, endAyah: 3)
        // The first ticks confirm the seek to the range's start.
        for ms: UInt64 in [4_100, 4_200, 4_300, 4_400, 4_500, 8_100, 11_990, 12_100] {
            tick(player, ms)
        }
        XCTAssertFalse(player.mushafState.active)
        XCTAssertEqual(player.currentPlaybackStatus, .idle)
        XCTAssertFalse(backend.nativePlayer.isPlaying)
    }

    @MainActor
    func testNextWhilePausedMovesWithoutPlaying() throws {
        let engine = try makeEngine()
        try cache(engine, rewayatId: "rw-hafs-t", surah: 112, json: timingsJson(surah: 112, ayahs: 4))
        let (player, backend) = try makePlayer(engine: engine)
        try startIkhlasReader(player, startAyah: 2)
        _ = try player.mushafPause()
        backend.recordedEffects.removeAll()
        _ = try player.mushafNextVerse()

        XCTAssertEqual(backend.seeks, [8_000])
        XCTAssertFalse(backend.startsPlayback)
        XCTAssertTrue(player.mushafState.paused)
    }

    @MainActor
    func testTheReaderStartsAtAFirstVerseAndNotAtTheIntro() throws {
        let engine = try makeEngine()
        try cache(engine, rewayatId: "rw-hafs-t", surah: 112, json: timingsJson(surah: 112, ayahs: 4, startMs: 6_700))
        let (player, backend) = try makePlayer(engine: engine)
        try startIkhlasReader(player)
        XCTAssertEqual(backend.nativePlayer.positionMs, 6_700)
    }

    @MainActor
    func testPlayFromAVerseStartsAtTheReadersSpeed() throws {
        let engine = try makeEngine()
        try cache(engine, rewayatId: "rw-hafs-t", surah: 112, json: timingsJson(surah: 112, ayahs: 4))
        try engine.setPreference(key: "ui.mushafPlaybackRate", value: "1.5", updatedAtMs: 1)
        let (player, backend) = try makePlayer(engine: engine)
        player.playVerse(
            BayaanCoreModels.VerseKey(surah: 112, ayah: 2),
            surahName: "Al-Ikhlas",
            reciterId: "hafs-reciter",
            rewayahId: "rw-hafs-t"
        )
        let rates = backend.recordedEffects.compactMap { effect -> Float? in
            if case let .loadAndPlay(.mushaf, _, _, rate) = effect { return rate }
            return nil
        }
        XCTAssertEqual(rates, [1.5])
        XCTAssertEqual(try engine.getAppSettings().playbackSpeed, 1.0, accuracy: 0.001)
    }

    @MainActor
    func testTheReadersFailureSaysWhatFailed() async throws {
        let engine = try makeEngine()
        for rewayat in ["rw-hafs-t", "rw-timed"] {
            try cache(engine, rewayatId: rewayat, surah: 112, json: timingsJson(surah: 112, ayahs: 4))
        }
        let (player, _) = try makePlayer(engine: engine)
        try startIkhlasReader(player)
        player.audioBackendDidEncounterError("The stream broke")
        XCTAssertFalse(player.mushafState.active)
        XCTAssertEqual(player.lastMushafErrorMessage, "AUDIO_LOAD_FAILED_ERROR")
        XCTAssertNil(player.activeNotice, "The reader's bar says it")

        // The following surah has no timings here and none can be fetched.
        for (rewayatId, reciterId, code) in [
            ("rw-timed", "timed-reciter", "TIMESTAMPS_LOAD_FAILED_ERROR"),
            ("rw-hafs-t", "hafs-reciter", "TIMESTAMPS_UNAVAILABLE_ERROR"),
        ] {
            try startIkhlasReader(player, rewayatId: rewayatId, reciterId: reciterId)
            XCTAssertNil(player.lastMushafErrorMessage)
            tick(player, 100)
            player.audioBackendDidFinishCurrentItem()
            try await waitUntil { !player.mushafState.active }
            XCTAssertEqual(player.lastMushafErrorMessage, code)
        }
    }
}
