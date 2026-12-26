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

    var rates: [Float] {
        recordedEffects.compactMap { effect in
            switch effect {
            case let .loadAndPlay(_, _, _, rate), let .loadPaused(_, _, _, rate): rate
            case let .setPlaybackRate(_, rate): rate
            default: nil
            }
        }
    }

    func interrupts(_ source: BayaanCoreModels.AudioSourceKind) -> Bool {
        recordedEffects.contains { effect in
            switch effect {
            case let .stop(stopped): stopped == source
            case let .pause(paused): paused == source
            default: false
            }
        }
    }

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
    ]},
    {"id": "partial", "name": "Partial", "name_arabic": "قارئ", "slug": "partial", "rewayat": [
        {"id": "rw-partial", "name": "Hafs A'n Assem", "style": "Murattal",
         "server": "https://server7.mp3quran.net/partial", "surah_list": [1, 112], "surah_total": 2}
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

    // MARK: - Reciter choice

    @MainActor
    func testADefaultReciterWithoutTheSurahGivesWayToTheNext() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        _ = try engine.updateAppSettings(AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: "partial"))
        let (player, _) = try makePlayer(engine: engine)

        XCTAssertEqual(player.resolvePreferredReciter(forSurah: 112, preferTimestamps: true).reciterId, "partial")
        XCTAssertEqual(
            player.resolvePreferredReciter(forSurah: 36, preferTimestamps: true).reciterId,
            BayaanAudioPlayer.defaultReciterId
        )
        let asked = player.resolvePreferredReciter(explicitReciterId: "partial", forSurah: 36)
        XCTAssertEqual(asked.reciterId, "partial")
    }

    @MainActor
    func testVerseAudioPlaysTheRecordingChosenInTheMushaf() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson("""
        [{"id": "two", "name": "Two Recordings", "slug": "two", "rewayat": [
            {"id": "two-a", "name": "Hafs A'n Assem", "style": "Murattal",
             "server": "https://example.com/a", "surah_total": 114, "has_timestamps": true},
            {"id": "two-b", "name": "Hafs A'n Assem", "style": "Mojawwad",
             "server": "https://example.com/b", "surah_total": 114}
        ]}]
        """)
        _ = try engine.updateAppSettings(AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: "two"))
        let (player, _) = try makePlayer(engine: engine)
        try engine.setPreference(key: MushafReaderStore.reciterPrefKey, value: "two", updatedAtMs: 1)
        XCTAssertEqual(player.resolvePreferredReciter(forSurah: 2, preferTimestamps: true).rewayahId, "two-a")

        try engine.setPreference(key: MushafReaderStore.rewayatPrefKey, value: "two-b", updatedAtMs: 1)
        player.playVerse(BayaanCoreModels.VerseKey(surah: 2, ayah: 1), surahName: "Al-Baqarah")
        XCTAssertEqual(player.mushafState.rewayatId, "two-b")

        // A reciter asked for by name, and the main player, do not take it over.
        let asked = player.resolvePreferredReciter(explicitReciterId: "two", forSurah: 2, preferTimestamps: true)
        XCTAssertEqual(asked.rewayahId, "two-a")
        XCTAssertEqual(player.resolvePreferredReciter(forSurah: 2, preferMushafReciter: false).rewayahId, "two-a")
    }

    // MARK: - Seeking

    @MainActor
    func testA15SecondTapStartsFromTheClockOnceTheLastSeekIsOver() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let (player, backend) = try makePlayer(engine: engine)
        player.loadQueue(source: .main, tracks: [track("t1")], startPositionMs: 60_000)
        backend.simulatedPositionMs = 60_000

        player.skipForward15()
        player.skipForward15()
        XCTAssertEqual(player.playbackState.positionMs, 90_000, "Taps in flight add up")

        // A drag of the slider.
        player.dispatch(.seekTo(positionMs: 300_000))
        backend.simulatedPositionMs = 300_000
        player.skipForward15()
        XCTAssertEqual(player.playbackState.positionMs, 315_000)

        // The seek lands and the audio goes on.
        backend.simulatedPositionMs = 315_100
        player.audioBackendDidUpdatePosition(ms: 315_100, durationMs: nil)
        backend.simulatedPositionMs = 317_500
        player.audioBackendDidUpdatePosition(ms: 317_500, durationMs: nil)
        player.skipBackward15()
        XCTAssertEqual(player.playbackState.positionMs, 302_500)
    }

    // MARK: - Loved

    @MainActor
    func testAnUnloveElsewhereEmptiesThePlayersHeart() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let (player, _) = try makePlayer(engine: engine)
        let queue = [track("t1"), track("t2", surah: 36)]
        player.loadQueue(source: .main, tracks: queue)
        player.toggleLoveCurrentTrack()
        player.jumpToQueueIndex(1)

        _ = try engine.toggleLovedRecitation(
            surahNumber: 2, reciterId: "rec", rewayatId: "rw-hafs", userRecitationId: nil, nowMs: 2
        )
        player.refreshLovedTracksFromEngine()

        XCTAssertFalse(player.isTrackLoved(queue[0]))
        XCTAssertFalse(player.isTrackLoved("t1"))
    }

    // MARK: - Speed and repeat

    @MainActor
    func testTheFirstSurahAddedToAnEmptyPlayerTakesTheSavedSpeedAndRepeat() throws {
        for addsNext in [false, true] {
            let engine = try UniFfiBayaanEngine.inMemory()
            let (player, backend) = try makePlayer(engine: engine)
            player.setPlaybackRate(1.5)
            player.dispatch(.setRepeatMode(mode: .all))
            backend.recordedEffects.removeAll()

            if addsNext {
                player.playNext(track("t1"))
            } else {
                player.addToQueue([track("t1")])
            }

            XCTAssertEqual(player.currentPlaybackRate, 1.5)
            XCTAssertEqual(player.currentRepeatMode, .all)
            XCTAssertEqual(backend.rates.last, 1.5)
        }
    }

    @MainActor
    func testASpeedChosenWhileAdhkarPlaysSurvivesARelaunch() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let defaults = try makeDefaults()
        let (player, _) = try makePlayer(engine: engine, defaults: defaults)
        player.loadQueue(source: .main, tracks: [track("t1")])
        player.setPlaybackRate(1.5)
        try startDhikr(player)
        player.setPlaybackRate(1.0)

        let fresh = try UniFfiBayaanEngine.inMemory()
        let (relaunched, _) = try makePlayer(engine: fresh, defaults: defaults)
        XCTAssertTrue(relaunched.restorePersistedSessionIfNeeded())
        XCTAssertEqual(relaunched.currentPlaybackRate, 1.0)
        XCTAssertEqual(try fresh.getAppSettings().playbackSpeed, 1.0)
    }

    /// The mini player's Play after a start that restored the last recitation.
    @MainActor
    func testTheMiniPlayerPlaysARestoredRecitation() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let defaults = try makeDefaults()
        let (player, _) = try makePlayer(engine: engine, defaults: defaults)
        player.loadQueue(source: .main, tracks: [track("t1"), track("t2")])
        player.dispatch(.seekTo(positionMs: 18_500))
        player.flushListeningProgress(synchronous: true)

        let (relaunched, backend) = try makePlayer(engine: UniFfiBayaanEngine.inMemory(), defaults: defaults)
        XCTAssertTrue(relaunched.restorePersistedSessionIfNeeded())
        XCTAssertEqual(relaunched.currentPlaybackStatus, .paused)
        backend.recordedEffects.removeAll()

        relaunched.playMainPlayer()

        XCTAssertTrue(relaunched.isMainPlayerActive)
        XCTAssertNotEqual(relaunched.currentPlaybackStatus, .paused)
        XCTAssertFalse(backend.recordedEffects.isEmpty, "Play reaches the audio backend")
    }

    // MARK: - Clear Cache

    @MainActor
    func testClearCacheEmptiesThePlayingQuranPlayer() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let defaults = try makeDefaults()
        let (player, backend) = try makePlayer(engine: engine, defaults: defaults)
        player.loadQueue(source: .main, tracks: [track("t1"), track("t2")])
        player.setPlaybackRate(1.5)
        player.dispatch(.setRepeatMode(mode: .one))

        player.resetPlayerCacheState()

        XCTAssertNil(player.mainPlayerTrack)
        XCTAssertNil(player.currentTrackSummary)
        XCTAssertTrue(player.queueTracks.isEmpty)
        XCTAssertEqual(player.currentPlaybackStatus, .idle)
        XCTAssertEqual(player.currentRepeatMode, .off)
        XCTAssertEqual(player.currentPlaybackRate, 1.0)
        XCTAssertNil(defaults.data(forKey: "test.listeningAudioQueue"))

        backend.recordedEffects.removeAll()
        player.loadQueue(source: .main, tracks: [track("t3"), track("t4")])
        XCTAssertEqual(player.currentRepeatMode, .off)
        XCTAssertEqual(player.playbackState.repeatMode, .off)
        XCTAssertEqual(player.currentPlaybackRate, 1.0)
        XCTAssertEqual(backend.rates.last, 1.0)
        player.audioBackendDidFinishCurrentItem()
        XCTAssertEqual(player.currentTrackSummary?.id, "t4")
    }

    @MainActor
    func testClearCacheLeavesAdhkarPlaying() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let defaults = try makeDefaults()
        let (player, backend) = try makePlayer(engine: engine, defaults: defaults)
        player.loadQueue(source: .main, tracks: [track("t1")])
        player.dispatch(.setRepeatMode(mode: .one))
        try startDhikr(player)
        player.audioBackendDidBecomeReady(durationMs: 10_000)
        backend.simulatedPositionMs = 4_000
        player.audioBackendDidUpdatePosition(ms: 4_000, durationMs: nil)
        let session = player.adhkarSession
        let status = player.playbackState.status
        backend.recordedEffects.removeAll()

        player.resetPlayerCacheState()

        XCTAssertEqual(player.activeChannel, .adhkar)
        XCTAssertEqual(player.playbackState.status, status)
        XCTAssertEqual(player.playbackState.positionMs, 4_000)
        XCTAssertEqual(player.effectiveDurationMs, 10_000)
        XCTAssertNotNil(session)
        XCTAssertEqual(player.adhkarSession, session)
        XCTAssertFalse(backend.interrupts(.adhkar))
        XCTAssertNil(player.mainPlayerTrack)
        XCTAssertNil(defaults.data(forKey: "test.listeningAudioQueue"))

        player.loadQueue(source: .main, tracks: [track("t2")])
        XCTAssertEqual(player.playbackState.repeatMode, .off)
    }

    @MainActor
    func testClearCacheLeavesTheReaderPlaying() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let (player, backend) = try makePlayer(engine: engine)
        player.loadQueue(source: .main, tracks: [track("t1")])
        player.setPlaybackRate(1.5)
        player.playVerse(BayaanCoreModels.VerseKey(surah: 2, ayah: 1), surahName: "Al-Baqarah", reciterId: "rec")
        let reader = player.mushafState
        XCTAssertTrue(reader.active)
        backend.recordedEffects.removeAll()

        player.resetPlayerCacheState()

        XCTAssertEqual(player.activeChannel, .mushaf)
        XCTAssertEqual(player.mushafState, reader)
        XCTAssertFalse(backend.interrupts(.mushaf))
        XCTAssertNil(player.mainPlayerTrack)
        XCTAssertEqual(try engine.getAppSettings().playbackSpeed, 1.0)
    }

    @MainActor
    func testTheQuranPlayersSeeksNeverMoveTheReader() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let (player, backend) = try makePlayer(engine: engine)
        player.loadQueue(source: .main, tracks: [track("t1")])
        player.playVerse(BayaanCoreModels.VerseKey(surah: 2, ayah: 1), surahName: "Al-Baqarah", reciterId: "rec")
        player.audioBackendDidBecomeReady(durationMs: 600_000)
        XCTAssertTrue(player.readerOwnsPlayback)
        backend.recordedEffects.removeAll()

        player.seekOwnTrack(toMs: 30_000)
        player.skipForward15()
        player.seekToAyah(3)
        player.seekToRewayahUnit("2:3", rewayah: .warsh, fallbackHafsAyah: 4)

        XCTAssertFalse(backend.recordedEffects.contains { effect in
            if case .seekToMs = effect { return true }
            return false
        })
    }

    // MARK: - Finished recitations

    @MainActor
    func testASurahHeardToItsEndIsSavedAsCompleteAndStartsOver() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let (player, backend) = try makePlayer(engine: engine)
        let surah = track("rec-rw-hafs-2")
        player.loadQueue(source: .main, tracks: [surah])
        player.audioBackendDidBecomeReady(durationMs: 600_000)
        backend.simulatedPositionMs = 600_000

        player.audioBackendDidFinishCurrentItem()
        player.flushListeningProgress(synchronous: true)

        XCTAssertEqual(try history(engine).map(\.positionMs), [600_000])
        XCTAssertEqual(try history(engine).map(\.durationMs), [600_000])
        XCTAssertEqual(player.savedPositionMs(for: surah), 0)

        let (relaunched, later) = try makePlayer(engine: engine)
        XCTAssertEqual(relaunched.savedPositionMs(for: surah), 0)
        relaunched.loadQueue(source: .main, tracks: [surah], allowAutoResume: true)
        XCTAssertEqual(later.loads.last?.startPositionMs, 0)
    }

    @MainActor
    func testTheFullLengthOnACardIsNoPlaceToResume() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let surah = track("rec-rw-hafs-2")
        for (saved, started) in [(UInt64(15_000), UInt64(0)), (6_000, 6_000)] {
            try engine.recordListeningHistory(
                ListeningHistoryRecord(
                    id: "rec-rw-hafs-2",
                    reciterId: "rec",
                    rewayatId: "rw-hafs",
                    surahNumber: 2,
                    positionMs: saved,
                    durationMs: 15_000,
                    updatedAtMs: Int64(saved)
                ),
                incrementPlays: false
            )
            let (player, backend) = try makePlayer(engine: engine)
            player.loadQueue(source: .main, tracks: [surah], startPositionMs: saved)
            XCTAssertEqual(backend.loads.last?.startPositionMs, started)
            _ = try engine.clearListeningHistory()
        }
    }

    // MARK: - Upload labels

    @MainActor
    func testAnUntaggedUploadIsLabelledInTheAppsLanguage() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        engine.setLanguage(.ar)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp3")
        try Data([0]).write(to: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        let (player, _) = try makePlayer(engine: engine)
        let upload = UserUploadRecord(
            id: "plain",
            localPath: file.path,
            originalFilename: "plain.mp3",
            rewayah: nil,
            createdAtMs: 1,
            updatedAtMs: 1
        )

        XCTAssertTrue(player.playUploadedRecitation(upload, reciterName: ""))

        XCTAssertEqual(player.currentTrackSummary?.artist, "تلاواتي")
        XCTAssertEqual(player.currentTrackSummary?.subtitle, "ملف مرفوع")
    }

    // MARK: - Ambient sound

    @MainActor
    func testTheAmbientSoundPausesAfterAFailedLoadAndStaysPausedUnderAdhkar() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let (player, backend) = try makePlayer(engine: engine)
        player.ambientMixer.toggleTrack(.rain)
        player.loadQueue(source: .main, tracks: [track("t1")])
        player.audioBackendDidBecomeReady(durationMs: 600_000)
        XCTAssertTrue(player.ambientMixer.isMasterEnabled)
        XCTAssertFalse(player.ambientMixer.isPausedWithMain)

        player.audioBackendDidEncounterError("offline")
        XCTAssertEqual(player.currentPlaybackStatus, .error)
        XCTAssertTrue(player.ambientMixer.isPausedWithMain)

        player.loadQueue(source: .main, tracks: [track("t2")])
        player.audioBackendDidBecomeReady(durationMs: 600_000)
        XCTAssertFalse(player.ambientMixer.isPausedWithMain)

        try startDhikr(player)
        player.audioBackendDidBecomeReady(durationMs: 10_000)
        backend.simulatedPositionMs = 4_000
        player.audioBackendDidUpdatePosition(ms: 4_000, durationMs: nil)
        XCTAssertEqual(player.activeChannel, .adhkar)
        XCTAssertEqual(player.currentPlaybackStatus, .playing)
        XCTAssertTrue(player.ambientMixer.isPausedWithMain)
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
