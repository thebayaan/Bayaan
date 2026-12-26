// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class SavedPlaceBackend: AudioExecutionBackend {
    func execute(effect: AudioEffect) {}
    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}

/// The queue is written once, the place in it every few seconds. Whenever the app ends, the next start must find
/// the right surah at the right place.
final class ListeningSavedPlaceTests: XCTestCase {
    private static let recitersJson = """
    [{"id": "rec", "name": "Reciter", "name_arabic": "قارئ", "slug": "rec", "rewayat": [
        {"id": "rw-hafs", "name": "Hafs A'n Assem", "style": "Murattal",
         "server": "https://server7.mp3quran.net/rec", "surah_list": [1, 2, 18, 36], "surah_total": 4}
    ]},
    {"id": "partial", "name": "Partial", "name_arabic": "قارئ", "slug": "partial", "rewayat": [
        {"id": "rw-partial", "name": "Hafs A'n Assem", "style": "Murattal",
         "server": "https://server7.mp3quran.net/partial", "surah_list": [1, 112], "surah_total": 2}
    ]}]
    """

    private func makeDefaults() throws -> UserDefaults {
        let suiteName = "com.bayaan.tests.savedPlace.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        addTeardownBlock { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        return defaults
    }

    @MainActor
    private func makePlayer(
        engine: UniFfiBayaanEngine,
        defaults sharedDefaults: UserDefaults? = nil
    ) throws -> (player: BayaanAudioPlayer, backend: SavedPlaceBackend, coordinator: BayaanAudioSessionCoordinator) {
        let defaults = try sharedDefaults ?? makeDefaults()
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = SavedPlaceBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
            audioSessionCoordinator: coordinator,
            documentsDirectory: FileManager.default.temporaryDirectory,
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.savedPlace"
        )
        return (player, backend, coordinator)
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

    private let queueKey = "test.savedPlace"
    private let placeKey = "test.savedPlace.place"

    @MainActor
    private func restored(_ defaults: UserDefaults) throws -> (trackId: String?, positionMs: UInt64, count: Int) {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let (player, _, _) = try makePlayer(engine: engine, defaults: defaults)
        player.restorePersistedSessionIfNeeded()
        return (player.playbackState.currentTrack?.id, player.playbackState.positionMs, player.queueTracks.count)
    }

    @MainActor
    private func playing(_ defaults: UserDefaults, count: Int = 3) throws -> BayaanAudioPlayer {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let (player, _, _) = try makePlayer(engine: engine, defaults: defaults)
        player.loadQueue(source: .main, tracks: (1...count).map { track("t\($0)") })
        player.audioBackendDidBecomeReady(durationMs: 600_000)
        return player
    }

    /// Plays on to `ms`, where the periodic write comes.
    @MainActor
    private func play(_ player: BayaanAudioPlayer, to ms: UInt64) {
        player.audioBackendDidUpdatePosition(ms: ms, durationMs: 600_000)
        player.persistCurrentTrackProgress(force: true)
    }

    @MainActor
    func testWhilePlayingOnlyTheSmallPlaceIsWritten() throws {
        let defaults = try makeDefaults()
        let player = try playing(defaults, count: 1_000)
        play(player, to: 5_000)
        let queue = try XCTUnwrap(defaults.data(forKey: queueKey))
        XCTAssertGreaterThan(queue.count, 100_000)

        for ms in stride(from: UInt64(10_000), through: 60_000, by: 5_000) {
            play(player, to: ms)
            XCTAssertEqual(defaults.data(forKey: queueKey), queue)
            XCTAssertLessThan(try XCTUnwrap(defaults.data(forKey: placeKey)).count, 400)
            // The app may end after any of them.
            let now = try restored(defaults)
            XCTAssertEqual(now.trackId, "t1")
            XCTAssertEqual(now.positionMs, ms)
            XCTAssertEqual(now.count, 1_000)
            defaults.set(queue, forKey: queueKey)
        }
    }

    @MainActor
    func testThePlaceFollowsToTheNextSurahAndThroughEveryChange() throws {
        let defaults = try makeDefaults()
        let player = try playing(defaults)
        play(player, to: 50_000)
        func check(_ id: String, _ ms: UInt64, _ count: Int, line: UInt = #line) throws {
            // Restoring writes nothing back into the running player's store.
            let suite = try makeDefaults()
            for key in [queueKey, placeKey] { suite.set(defaults.data(forKey: key), forKey: key) }
            let now = try restored(suite)
            XCTAssertEqual(now.trackId, id, line: line)
            XCTAssertEqual(now.positionMs, ms, line: line)
            XCTAssertEqual(now.count, count, line: line)
        }
        try check("t1", 50_000, 3)

        player.dispatch(.skipNext)
        player.audioBackendDidBecomeReady(durationMs: 600_000)
        try check("t2", 0, 3)
        play(player, to: 20_000)
        try check("t2", 20_000, 3)
        player.setPlaybackRate(1.5)
        try check("t2", 20_000, 3)
        play(player, to: 25_000)
        player.addToQueue([track("t4")])
        try check("t2", 25_000, 4)
        play(player, to: 30_000)
        player.removeQueueTrack(at: 0)
        try check("t2", 30_000, 3)
        play(player, to: 35_000)

        // While verses play only the queue changes, and the place stays.
        player.playVerse(BayaanCoreModels.VerseKey(surah: 2, ayah: 1), surahName: "Al-Baqarah", reciterId: "rec")
        player.addToQueue([track("t5")])
        try check("t2", 35_000, 4)

        player.stopMainPlayer()
        XCTAssertNil(defaults.data(forKey: queueKey))
        XCTAssertNil(defaults.data(forKey: placeKey))
    }

    @MainActor
    func testASessionOfAnEarlierVersionIsRestoredAsItWas() throws {
        let defaults = try makeDefaults()
        play(try playing(defaults), to: 70_000)
        var session = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try XCTUnwrap(defaults.data(forKey: queueKey))) as? [String: Any]
        )
        XCTAssertNotNil(session.removeValue(forKey: "writeId"))
        session["positionMs"] = 70_000
        defaults.removeObject(forKey: placeKey)
        defaults.set(try JSONSerialization.data(withJSONObject: session), forKey: queueKey)

        let now = try restored(defaults)
        XCTAssertEqual(now.trackId, "t1")
        XCTAssertEqual(now.positionMs, 70_000)
    }

    /// As when the app ends between the write of a new queue and the removal of the old place.
    @MainActor
    func testAPlaceOfAnotherQueueIsIgnored() throws {
        let defaults = try makeDefaults()
        let player = try playing(defaults)
        play(player, to: 5_000)
        play(player, to: 90_000)
        let oldPlace = try XCTUnwrap(defaults.data(forKey: placeKey))

        // The same surah first again, in another queue.
        player.loadQueue(source: .main, tracks: [track("t1"), track("t9")])
        XCTAssertNil(defaults.data(forKey: placeKey))
        defaults.set(oldPlace, forKey: placeKey)
        var now = try restored(defaults)
        XCTAssertEqual(now.trackId, "t1")
        XCTAssertEqual(now.positionMs, 0)
        XCTAssertEqual(now.count, 2)

        // A damaged one as well.
        defaults.set(Data("{".utf8), forKey: placeKey)
        now = try restored(defaults)
        XCTAssertEqual(now.trackId, "t1")
    }

    /// Clear Cache in Settings can remove the queue behind the player's back.
    @MainActor
    func testAQueueThatWasRemovedIsWrittenAgain() throws {
        let defaults = try makeDefaults()
        let player = try playing(defaults)
        play(player, to: 5_000)
        play(player, to: 10_000)
        defaults.removeObject(forKey: queueKey)
        play(player, to: 15_000)
        let now = try restored(defaults)
        XCTAssertEqual(now.trackId, "t1")
        XCTAssertEqual(now.positionMs, 15_000)
        XCTAssertEqual(now.count, 3)
    }
}
