// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class HandoverBackend: AudioExecutionBackend {
    var recordedEffects: [AudioEffect] = []
    var forgottenInterruptions = 0

    func execute(effect: AudioEffect) { recordedEffects.append(effect) }
    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
    func forgetInterruption() { forgottenInterruptions += 1 }
}

private final class HandoverClock: @unchecked Sendable {
    var nowMs: Int64 = 1_000_000
}

/// Main's queue while verses hold the playback, as CarPlay and the lock screen see it, and a sleep timer that
/// ends during a call.
final class ListeningAudioHandoverTests: XCTestCase {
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
        let suiteName = "com.bayaan.tests.audioHandover.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        addTeardownBlock { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        return defaults
    }

    @MainActor
    private func makePlayer(
        engine: UniFfiBayaanEngine,
        defaults sharedDefaults: UserDefaults? = nil
    ) throws -> (player: BayaanAudioPlayer, backend: HandoverBackend, coordinator: BayaanAudioSessionCoordinator) {
        let defaults = try sharedDefaults ?? makeDefaults()
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = HandoverBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
            audioSessionCoordinator: coordinator,
            documentsDirectory: FileManager.default.temporaryDirectory,
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.audioHandover"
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

    /// A verse of the reader plays; Main has three surahs loaded.
    @MainActor
    private func playVerseOverAQueue(
        defaults: UserDefaults? = nil
    ) throws -> (player: BayaanAudioPlayer, backend: HandoverBackend, engine: UniFfiBayaanEngine) {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let (player, backend, _) = try makePlayer(engine: engine, defaults: defaults)
        player.loadQueue(source: .main, tracks: [track("t1"), track("t2", surah: 18), track("t3", surah: 36)])
        player.playVerse(BayaanCoreModels.VerseKey(surah: 2, ayah: 1), surahName: "Al-Baqarah", reciterId: "rec")
        XCTAssertTrue(player.mushafState.active)
        XCTAssertEqual(player.playbackState.activeSource, .mushaf)
        XCTAssertEqual(player.queueTracks.map(\.id), ["t1", "t2", "t3"])
        return (player, backend, engine)
    }

    private func savedQueue(_ defaults: UserDefaults) throws -> [String] {
        let data = try XCTUnwrap(defaults.data(forKey: "test.audioHandover"))
        let session = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let tracks = try XCTUnwrap(session["tracks"] as? [[String: Any]])
        return tracks.compactMap { $0["id"] as? String }
    }

    @MainActor
    func testASurahPickedInUpNextTakesOverFromTheVerses() throws {
        let (player, _, _) = try playVerseOverAQueue()

        player.jumpToQueueIndex(1)

        XCTAssertEqual(player.playbackState.activeSource, .main)
        XCTAssertEqual(player.playbackState.currentTrack?.id, "t2")
        XCTAssertFalse(player.readerOwnsPlayback)
        XCTAssertEqual(player.queueTracks.map(\.id), ["t1", "t2", "t3"])
        XCTAssertEqual(player.playbackState.queueIndex, 1)
    }

    @MainActor
    func testEditingTheQueueLeavesTheVersesAloneAndIsSaved() throws {
        let defaults = try makeDefaults()
        let (player, backend, _) = try playVerseOverAQueue(defaults: defaults)
        let reader = player.mushafState
        backend.recordedEffects.removeAll()

        player.moveQueueTracks(fromOffsets: IndexSet(integer: 2), toOffset: 1)
        XCTAssertEqual(player.queueTracks.map(\.id), ["t1", "t3", "t2"])
        XCTAssertEqual(try savedQueue(defaults), ["t1", "t3", "t2"])
        player.removeQueueTrack(at: 1)
        XCTAssertEqual(player.queueTracks.map(\.id), ["t1", "t2"])
        XCTAssertEqual(try savedQueue(defaults), ["t1", "t2"])
        player.clearUpNext()
        XCTAssertEqual(player.queueTracks.map(\.id), ["t1"])
        XCTAssertEqual(try savedQueue(defaults), ["t1"])

        XCTAssertEqual(player.mushafState, reader)
        XCTAssertFalse(backend.recordedEffects.contains { effect in
            switch effect {
            case .loadAndPlay, .loadPaused, .pause, .stop: true
            default: false
            }
        })
    }

    @MainActor
    func testRepeatAndShuffleDuringVersesKeepTheQueue() throws {
        let defaults = try makeDefaults()
        let (player, _, _) = try playVerseOverAQueue(defaults: defaults)

        player.cycleRepeatMode()
        XCTAssertEqual(player.queueTracks.map(\.id), ["t1", "t2", "t3"])
        player.shuffleUpNext(source: player.shownQueueSource)
        XCTAssertEqual(Set(player.queueTracks.map(\.id)), ["t1", "t2", "t3"])
        XCTAssertEqual(try savedQueue(defaults), player.queueTracks.map(\.id))

        player.playMainPlayer()
        XCTAssertEqual(player.playbackState.activeSource, .main)
        XCTAssertEqual(player.queueTracks.count, 3)
        XCTAssertEqual(try savedQueue(defaults).count, 3)
    }

    @MainActor
    func testTheFirstSurahOfAnEmptyQueueWaitsWhereItWasLeft() throws {
        for isNext in [false, true] {
            for duringADhikr in [false, true] {
                let engine = try UniFfiBayaanEngine.inMemory()
                _ = try engine.loadRecitersJson(Self.recitersJson)
                let surah = track("rec-rw-hafs-2")
                let (earlier, _, _) = try makePlayer(engine: engine)
                earlier.loadQueue(source: .main, tracks: [surah])
                earlier.audioBackendDidBecomeReady(durationMs: 600_000)
                earlier.dispatch(.seekTo(positionMs: 250_000))
                earlier.flushListeningProgress(synchronous: true)
                earlier.stopMainPlayer()

                let defaults = try makeDefaults()
                let (player, backend, _) = try makePlayer(engine: engine, defaults: defaults)
                XCTAssertEqual(player.savedPositionMs(for: surah), 250_000)
                if duringADhikr {
                    let dhikr = BayaanCoreModels.AudioTrack(
                        id: "adhkar:1", source: .adhkar, title: "Dhikr", subtitle: "Morning", artist: "Hisnul Muslim",
                        url: "https://example.com/adhkar_1.mp3", durationMs: 10_000
                    )
                    _ = try player.startAdhkarSession(
                        categoryId: "morning-adhkar", categoryTitle: "Morning Adhkar",
                        items: [AdhkarItemSpecModel(track: dhikr, repeatCount: 1)]
                    )
                }
                backend.recordedEffects.removeAll()

                if isNext { player.playNext(surah) } else { player.addToQueue([surah, track("t2", surah: 18)]) }
                let name = "next: \(isNext), dhikr: \(duringADhikr)"
                XCTAssertEqual(player.playbackState.activeSource, duringADhikr ? .adhkar : .main, name)
                player.flushListeningProgress(synchronous: true)
                XCTAssertEqual(player.savedPositionMs(for: surah), 250_000, name)
                XCTAssertEqual(try savedQueue(defaults).first, surah.id, name)

                player.playMainPlayer()
                XCTAssertEqual(player.playbackState.positionMs, 250_000, name)
                let starts = backend.recordedEffects.compactMap { effect -> UInt64? in
                    switch effect {
                    case let .loadPaused(.main, _, position, _), let .loadAndPlay(.main, _, position, _): position
                    default: nil
                    }
                }
                XCTAssertEqual(Set(starts), [250_000], name)

                // Only the first one: the queue then goes on from the start of each.
                backend.recordedEffects.removeAll()
                player.addToQueue([track("t9", surah: 36)])
                XCTAssertTrue(backend.recordedEffects.allSatisfy { if case .loadPaused = $0 { false } else { true } }, name)
            }
        }
    }

    private enum InFront: CaseIterable { case dhikrThatEnds, dhikrStopped, versesStopped, versesThatEnd, microphone }

    /// Something else is in front, and a surah heard up to 250 s has become the first of an empty queue.
    @MainActor
    private func queueSurahLeftAt250s(
        behind front: InFront,
        defaults: UserDefaults
    ) throws -> (player: BayaanAudioPlayer, backend: HandoverBackend, comeBack: () throws -> Void) {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let surah = track("rec-rw-hafs-2")
        let (earlier, _, _) = try makePlayer(engine: engine)
        earlier.loadQueue(source: .main, tracks: [surah])
        earlier.audioBackendDidBecomeReady(durationMs: 600_000)
        earlier.dispatch(.seekTo(positionMs: 250_000))
        earlier.flushListeningProgress(synchronous: true)
        earlier.stopMainPlayer()

        let (player, backend, coordinator) = try makePlayer(engine: engine, defaults: defaults)
        let comeBack: () throws -> Void
        switch front {
        case .dhikrThatEnds, .dhikrStopped:
            let dhikr = BayaanCoreModels.AudioTrack(
                id: "adhkar:1", source: .adhkar, title: "Dhikr", subtitle: "Morning", artist: "Hisnul Muslim",
                url: "https://example.com/adhkar_1.mp3", durationMs: 10_000
            )
            _ = try player.startAdhkarSession(
                categoryId: "morning-adhkar", categoryTitle: "Morning Adhkar",
                items: [AdhkarItemSpecModel(track: dhikr, repeatCount: 1)]
            )
            comeBack = front == .dhikrStopped
                ? { player.dispatch(.stop) }
                : { player.audioBackendDidFinishCurrentItem() }
        case .versesStopped, .versesThatEnd:
            player.playVerse(BayaanCoreModels.VerseKey(surah: 36, ayah: 1), surahName: "Ya-Sin", reciterId: "rec")
            XCTAssertTrue(player.mushafState.active)
            comeBack = front == .versesStopped
                ? { _ = try player.mushafStop() }
                : { for _ in 0..<3 where player.mushafState.active { player.audioBackendDidFinishCurrentItem() } }
        case .microphone:
            _ = try coordinator.setMicActive(true, engine: engine)
            comeBack = { _ = try coordinator.setMicActive(false, engine: engine) }
        }
        player.addToQueue([surah, track("t2", surah: 18)])
        return (player, backend, comeBack)
    }

    /// Whatever ends, and however: the player comes back with no command of its own.
    @MainActor
    func testPlayGoesOnWhereTheSurahWasLeftHoweverTheOtherAudioEnds() throws {
        for front in InFront.allCases {
            let defaults = try makeDefaults()
            let (player, backend, comeBack) = try queueSurahLeftAt250s(behind: front, defaults: defaults)
            try comeBack()
            backend.recordedEffects.removeAll()
            if player.isMainPlayerActive { player.dispatch(.play) } else { player.playMainPlayer() }

            XCTAssertEqual(player.playbackState.currentTrack?.id, "rec-rw-hafs-2", "\(front)")
            XCTAssertEqual(player.playbackState.positionMs, 250_000, "\(front)")
            // Loaded there, or loaded there before and only resumed now.
            for effect in backend.recordedEffects {
                if case let .loadAndPlay(.main, _, position, _) = effect { XCTAssertEqual(position, 250_000, "\(front)") }
            }
            player.audioBackendDidBecomeReady(durationMs: 600_000)
            player.audioBackendDidUpdatePosition(ms: 251_000, durationMs: 600_000)
            player.flushListeningProgress(synchronous: true)
            XCTAssertEqual(player.savedPositionMs(for: track("rec-rw-hafs-2")), 251_000, "\(front)")
        }
    }

    /// Picked in the list it starts from its beginning, and the place it waited at is over.
    @MainActor
    func testAPickInUpNextEndsTheWaitingPlace() throws {
        for front in [InFront.dhikrThatEnds, .versesStopped] {
            let (player, _, _) = try queueSurahLeftAt250s(behind: front, defaults: try makeDefaults())
            player.jumpToQueueIndex(0)
            player.audioBackendDidBecomeReady(durationMs: 600_000)
            XCTAssertEqual(player.playbackState.positionMs, 0, "\(front)")
            player.audioBackendDidUpdatePosition(ms: 5_000, durationMs: 600_000)
            player.dispatch(.pause)
            XCTAssertEqual(player.playbackState.positionMs, 5_000, "\(front)")
            player.flushListeningProgress(synchronous: true)
            XCTAssertEqual(player.savedPositionMs(for: track("rec-rw-hafs-2")), 5_000, "\(front)")
        }
    }

    @MainActor
    func testRepeatIsNotOfferedForVerses() throws {
        let (player, _, _) = try playVerseOverAQueue()
        XCTAssertFalse(player.offersQueueRepeat)
        player.playMainPlayer()
        XCTAssertTrue(player.offersQueueRepeat)
    }

    /// The options sheet stays with the surah it was opened for, which may have left the player since.
    @MainActor
    func testLovingASurahThatNoLongerPlays() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let (player, _, _) = try makePlayer(engine: engine)
        let first = track("t1"), second = track("t2", surah: 18)
        player.loadQueue(source: .main, tracks: [first, second])
        player.dispatch(.skipNext)
        player.removeQueueTrack(at: 0)
        XCTAssertEqual(player.playbackState.currentTrack?.id, "t2")

        player.toggleLove(first)
        XCTAssertTrue(player.isTrackLoved(first))
        XCTAssertFalse(player.isTrackLoved(second))
        XCTAssertEqual(try engine.listFavoriteSurahs().map(\.surahNumber), [2])
    }

    /// The app sleeps during a call, so the timer is only counted when the call is over.
    @MainActor
    func testATimerThatEndsDuringACallLeavesNothingToResume() throws {
        for ticksDuringCall in [false, true] {
            let engine = try UniFfiBayaanEngine.inMemory()
            let (player, backend, coordinator) = try makePlayer(engine: engine)
            let clock = HandoverClock()
            player.clockMsProvider = { clock.nowMs }
            player.loadQueue(source: .main, tracks: [track("t1")])
            player.audioBackendDidBecomeReady(durationMs: 600_000)
            player.ambientMixer.selectSingleTrack(.rain)
            player.setSleepTimer(minutes: 5)

            coordinator.handleSystemEvent(.interruptionBegan)
            player.dispatch(.pause)
            clock.nowMs += 6 * 60_000
            if ticksDuringCall { player.syncSleepTimerWithWallClock() }
            coordinator.handleSystemEvent(.interruptionEnded(shouldResume: true))

            XCTAssertFalse(player.isSleepTimerActive)
            XCTAssertEqual(backend.forgottenInterruptions, 1, "counted during the call: \(ticksDuringCall)")
            XCTAssertFalse(player.ambientMixer.isAudible)
        }
    }

    @MainActor
    func testATimerThatIsNotOverLetsTheRecitationComeBack() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let (player, backend, coordinator) = try makePlayer(engine: engine)
        let clock = HandoverClock()
        player.clockMsProvider = { clock.nowMs }
        player.loadQueue(source: .main, tracks: [track("t1")])
        player.setSleepTimer(minutes: 5)
        coordinator.handleSystemEvent(.interruptionBegan)
        player.dispatch(.pause)
        clock.nowMs += 60_000
        coordinator.handleSystemEvent(.interruptionEnded(shouldResume: true))

        XCTAssertTrue(player.isSleepTimerActive)
        XCTAssertEqual(backend.forgottenInterruptions, 0)
    }

    /// iOS does not promise the end of an interruption. Once the listener plays again it is over all the same.
    @MainActor
    func testPauseReleasesTheSessionAfterAnInterruptionThatNeverEnded() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let (player, _, coordinator) = try makePlayer(engine: engine)
        coordinator.idleReleaseDelayNs = 1_000_000
        player.loadQueue(source: .main, tracks: [track("t1")])
        player.audioBackendDidBecomeReady(durationMs: 600_000)

        coordinator.handleSystemEvent(.interruptionBegan)
        player.dispatch(.pause)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(coordinator.isInterrupted)
        XCTAssertEqual(coordinator.currentMode, .playback, "Not released during the call")

        player.dispatch(.play)
        // As the real backend does before it starts the recording.
        coordinator.apply(mode: .playback, synchronous: true)
        XCTAssertFalse(coordinator.isInterrupted)
        player.dispatch(.pause)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(coordinator.currentMode, .inactive)
    }

    #if os(iOS)
    /// The same with the real backend, which starts the recitation again after a call.
    @MainActor
    func testTheRecitationStaysSilentAfterACallThatOutlastedTheTimer() throws {
        for minutesOfCall in [1, 6] {
            let engine = try UniFfiBayaanEngine.inMemory()
            let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
            let player = BayaanAudioPlayer(
                engine: engine,
                backend: AVFoundationAudioBackend(audioSessionCoordinator: coordinator),
                ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
                audioSessionCoordinator: coordinator,
                sessionPersistenceDefaults: try makeDefaults(),
                sessionPersistenceKey: "test.audioHandover"
            )
            let clock = HandoverClock()
            player.clockMsProvider = { clock.nowMs }
            player.loadQueue(source: .main, tracks: [track("t1")])
            player.dispatch(.play)
            player.setSleepTimer(minutes: 5)
            coordinator.handleSystemEvent(.interruptionBegan)
            XCTAssertEqual(player.playbackState.status, .paused)
            clock.nowMs += Int64(minutesOfCall) * 60_000
            coordinator.handleSystemEvent(.interruptionEnded(shouldResume: true))
            XCTAssertEqual(player.playbackState.status == .paused, minutesOfCall > 5, "after \(minutesOfCall) minutes")
        }
    }
    #endif
}
