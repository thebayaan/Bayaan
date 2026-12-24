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
}
