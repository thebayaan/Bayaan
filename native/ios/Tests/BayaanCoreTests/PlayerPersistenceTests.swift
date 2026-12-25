import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class PlayerPersistenceTests: XCTestCase {
    @MainActor
    func testColdLaunchMainSessionRestoreAndStopClear() throws {
        let suiteName = "com.bayaan.tests.coldLaunch.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = try makeTempDir(prefix: "cold_launch_restore")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = tempDir.appendingPathComponent("user.db").path

        let engine1 = try UniFfiBayaanEngine(config: cfg)
        let backend1 = RecordingPlayerBackend()
        let player1 = BayaanAudioPlayer(
            engine: engine1,
            backend: backend1,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.mainSession.v1"
        )

        let track1 = AudioTrack(
            id: "rec-1-rew-1-1",
            source: .main,
            title: "Al-Fatihah",
            subtitle: "Warsh",
            artist: "Abdelaziz sheim",
            artworkUrl: nil,
            url: "https://server16.mp3quran.net/a_sheim/Rewayat-Warsh-A-n-Nafi/001.mp3",
            durationMs: 59_000,
            surah: 1,
            ayah: nil,
            localPath: nil,
            reciterId: "rec-1",
            rewayahId: "rew-1"
        )
        let track2 = AudioTrack(
            id: "rec-1-rew-1-2",
            source: .main,
            title: "Al-Baqarah",
            subtitle: "Warsh",
            artist: "Abdelaziz sheim",
            artworkUrl: nil,
            url: "https://server16.mp3quran.net/a_sheim/Rewayat-Warsh-A-n-Nafi/002.mp3",
            durationMs: 120_000,
            surah: 2,
            ayah: nil,
            localPath: nil,
            reciterId: "rec-1",
            rewayahId: "rew-1"
        )

        player1.loadQueue(source: .main, tracks: [track1, track2], startIndex: 0, autoPlay: true)
        player1.dispatch(.setRate(rate: 1.25))
        player1.dispatch(.setRepeatMode(mode: .one))
        player1.dispatch(.seekTo(positionMs: 18_500))
        player1.flushListeningProgress(synchronous: true)

        // Simulate cold relaunch with brand-new Rust engine + player sharing the same persisted defaults.
        let engine2 = try UniFfiBayaanEngine(config: cfg)
        let backend2 = RecordingPlayerBackend()
        let player2 = BayaanAudioPlayer(
            engine: engine2,
            backend: backend2,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.mainSession.v1"
        )
        XCTAssertNil(player2.mainPlayerTrack)

        let restored = player2.restorePersistedSessionIfNeeded()
        XCTAssertTrue(restored, "Cold launch must restore saved .main session including mp3quran.net streams")
        XCTAssertNotNil(player2.mainPlayerTrack, "Restored paused session must display MiniPlayer")
        XCTAssertEqual(player2.currentTrackSummary?.id, track1.id)
        XCTAssertEqual(player2.currentQueueLen, 2)
        XCTAssertEqual(player2.currentPlaybackStatus, .paused)
        XCTAssertEqual(player2.timeClock.positionMs, 18_500)
        XCTAssertEqual(player2.currentPlaybackRate, 1.25, accuracy: 0.01)
        XCTAssertEqual(player2.currentRepeatMode, .one)
        XCTAssertFalse(
            backend2.recordedEffects.contains { if case .updateLockScreen = $0 { return true }; return false },
            "Silent cold-launch restore must NOT hijack Lock Screen / Now Playing until user taps Play"
        )

        // Explicit .stop must clear persisted session so next cold launch starts clean.
        player2.dispatch(.stop)
        let engine3 = try UniFfiBayaanEngine(config: cfg)
        let backend3 = RecordingPlayerBackend()
        let player3 = BayaanAudioPlayer(
            engine: engine3,
            backend: backend3,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.mainSession.v1"
        )
        XCTAssertFalse(player3.restorePersistedSessionIfNeeded(), "Explicit stop must clear persisted cold-launch session")
        XCTAssertNil(player3.mainPlayerTrack)
    }

    // MARK: - 12. Batch 2A Persistence, Downloads & Audio Lifecycle Regression Tests

    @MainActor
    func testD2_01DisplayOptionsPersistenceAcrossRelaunch() throws {
        let dir = try makeTempDir(prefix: "d2_01_display_opts")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine1 = try UniFfiBayaanEngine(config: cfg)

        let defaults = FullPlayerView.loadPersistedDisplayOptions(from: engine1)
        XCTAssertTrue(defaults.showTranslation)
        XCTAssertFalse(defaults.showWordByWord)
        XCTAssertEqual(defaults.arabicFontSize, 26)

        let updated = FullPlayerView.DisplayOptionsSnapshot(
            showTranslation: false,
            showWordByWord: true,
            // One of the slider's steps: 10 to 46 by 4.
            arabicFontSize: 34
        )
        FullPlayerView.savePersistedDisplayOptions(updated, to: engine1)

        // Simulate full app relaunch with a fresh Rust engine pointing at the same SQLite DB.
        let engine2 = try UniFfiBayaanEngine(config: cfg)
        let restored = FullPlayerView.loadPersistedDisplayOptions(from: engine2)
        XCTAssertEqual(restored, updated, "D2-01: Display options must survive cold relaunch via UserDb")
    }

    @MainActor
    func testD2_03D2_04D2_05RepeatSpeedAndFollowAlongPersistAcrossStopAndRelaunch() throws {
        let dir = try makeTempDir(prefix: "d2_03_04_05_prefs")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine1 = try UniFfiBayaanEngine(config: cfg)
        let player1 = BayaanAudioPlayer(
            engine: engine1,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )

        let t1 = makeMainTrack(id: "pref-1", title: "Al-Fatihah", surah: 1)
        player1.loadQueue(source: .main, tracks: [t1], startIndex: 0, autoPlay: true)
        player1.setPlaybackRate(1.5)
        XCTAssertEqual(try engine1.getAppSettings().playbackSpeed, 1.5, accuracy: 0.01)

        // Cycle repeat: .off -> .all -> .one
        player1.cycleRepeatMode()
        XCTAssertEqual(player1.currentRepeatMode, .all)
        player1.cycleRepeatMode()
        XCTAssertEqual(player1.currentRepeatMode, .one)

        // Disable Follow Along
        player1.followAlongEnabled = false

        // Dismiss MiniPlayer (.stop) -> speed & repeat mode MUST survive!
        player1.dispatch(.stop)
        XCTAssertEqual(player1.currentPlaybackRate, 1.5, accuracy: 0.01)
        XCTAssertEqual(player1.currentRepeatMode, .one)

        // Cold relaunch on fresh engine + player -> all 3 settings hydrated!
        let engine2 = try UniFfiBayaanEngine(config: cfg)
        let player2 = BayaanAudioPlayer(
            engine: engine2,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        XCTAssertEqual(player2.currentPlaybackRate, 1.5, accuracy: 0.01)
        XCTAssertEqual(player2.currentRepeatMode, .one)
        XCTAssertFalse(player2.followAlongEnabled)

        // Starting a new queue must apply the persisted speed & repeat mode to Rust playback.
        player2.loadQueue(source: .main, tracks: [t1], startIndex: 0, autoPlay: true)
        XCTAssertEqual(player2.playbackState.playbackRate, 1.5, accuracy: 0.01)
        XCTAssertEqual(player2.playbackState.repeatMode, .one)

        // @ai-start
        // The reader has its own speed; the main player's saved one stays.
        _ = try? player2.mushafSetRate(1.75)
        XCTAssertEqual(try engine2.getAppSettings().playbackSpeed, 1.5, accuracy: 0.01)
        // @ai-end

        // Follow-along parser handles both RN JSON and simple strings.
        XCTAssertEqual(BayaanAudioPlayer.parseFollowAlongPreference(#"{"state":{"followAlongEnabled":false},"version":0}"#), false)
        XCTAssertEqual(BayaanAudioPlayer.parseFollowAlongPreference(#"{"state":{"followAlongEnabled":true}}"#), true)
        XCTAssertEqual(BayaanAudioPlayer.parseFollowAlongPreference("0"), false)
        XCTAssertEqual(BayaanAudioPlayer.parseFollowAlongPreference("1"), true)
    }

    @MainActor
    func testD2_06SleepTimerWallClockDeadlinePersistenceAndAmbientFadeOut() throws {
        let dir = try makeTempDir(prefix: "d2_06_sleep_timer")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine1 = try UniFfiBayaanEngine(config: cfg)
        let coord1 = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let mixer1 = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord1)
        let player1 = BayaanAudioPlayer(
            engine: engine1,
            backend: RecordingPlayerBackend(),
            ambientMixer: mixer1,
            audioSessionCoordinator: coord1
        )
        var fakeNowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        player1.clockMsProvider = { fakeNowMs }

        let t1 = makeMainTrack(id: "sleep-1", title: "Al-Fatihah", surah: 1)
        player1.loadQueue(source: .main, tracks: [t1], startIndex: 0, autoPlay: true)
        mixer1.selectSingleTrack(.rain)
        XCTAssertTrue(mixer1.isMasterEnabled)

        player1.setSleepTimer(minutes: 5)
        XCTAssertTrue(player1.isSleepTimerActive)
        XCTAssertNotNil(player1.sleepTimerDeadline)
        XCTAssertEqual(player1.sleepTimerRemainingSeconds, 300)

        // Wall-clock sync advances by true elapsed wall time even under low-power throttling.
        fakeNowMs += 90_000
        player1.syncSleepTimerWithWallClock()
        XCTAssertEqual(player1.sleepTimerRemainingSeconds, 210)

        // Cold relaunch while deadline is still in the future restores remaining countdown.
        let engine2 = try UniFfiBayaanEngine(config: cfg)
        let coord2 = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let player2 = BayaanAudioPlayer(
            engine: engine2,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord2),
            audioSessionCoordinator: coord2
        )
        XCTAssertTrue(player2.isSleepTimerActive, "Unexpired sleep timer must restore across relaunch")
        if let rem = player2.sleepTimerRemainingSeconds {
            XCTAssertGreaterThan(rem, 0)
            XCTAssertLessThanOrEqual(rem, 300)
        } else {
            XCTFail("Expected non-nil remaining seconds after sleep timer restore")
        }
        player2.cancelSleepTimer()

        // Re-arm and expire via wall-clock jump -> ambient mixer MUST run smooth fadeOut (fadeOutCount >= 1).
        let fadeBefore = mixer1.fadeOutCount
        player1.setSleepTimer(minutes: 1)
        fakeNowMs += 61_000
        player1.syncSleepTimerWithWallClock()
        XCTAssertFalse(player1.isSleepTimerActive)
        XCTAssertEqual(player1.playbackState.status, .paused)
        // @ai-start
        XCTAssertTrue(mixer1.isMasterEnabled)
        XCTAssertTrue(mixer1.isPausedWithMain)
        XCTAssertFalse(mixer1.isAudible)
        // @ai-end
        XCTAssertGreaterThan(mixer1.fadeOutCount, fadeBefore, "D2-06: Sleep timer expiry must invoke ambient fadeOut before disabling")

        // Expired persisted deadline must be cleared on cold launch.
        let expiredJson = #"{"mode":"countdown","minutes":5,"deadlineEpochMs":1000}"#
        try engine1.setPreference(key: BayaanAudioPlayer.sleepTimerPrefKey, value: expiredJson, updatedAtMs: fakeNowMs)
        let engine3 = try UniFfiBayaanEngine(config: cfg)
        let player3 = BayaanAudioPlayer(
            engine: engine3,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        XCTAssertFalse(player3.isSleepTimerActive)
    }

    @MainActor
    func testD2_07QueueMutationsPersistAcrossRelaunchAndClearQueueClearsSession() throws {
        let suiteName = "com.bayaan.tests.d2_07.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let dir = try makeTempDir(prefix: "d2_07_queue_persist")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine1 = try UniFfiBayaanEngine(config: cfg)
        let player1 = BayaanAudioPlayer(
            engine: engine1,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.d2_07.session"
        )

        let t1 = makeMainTrack(id: "qm-1", title: "Al-Fatihah", surah: 1)
        let t2 = makeMainTrack(id: "qm-2", title: "Al-Baqarah", surah: 2)
        let t3 = makeMainTrack(id: "qm-3", title: "Ali 'Imran", surah: 3)
        let t4 = makeMainTrack(id: "qm-4", title: "An-Nisa", surah: 4)

        player1.loadQueue(source: .main, tracks: [t1], startIndex: 0, autoPlay: true)
        player1.addToQueue([t3, t4], source: .main)
        player1.playNext(t2, source: .main)
        // Expected order: [qm-1, qm-2, qm-3, qm-4]
        XCTAssertEqual(player1.queueTracks.map(\.id), ["qm-1", "qm-2", "qm-3", "qm-4"])

        player1.removeQueueTrack(at: 3) // remove qm-4 -> [qm-1, qm-2, qm-3]
        player1.jumpToQueueIndex(1, autoPlay: false) // current = qm-2

        // Cold relaunch must restore the exact mutated queue & active track index!
        let engine2 = try UniFfiBayaanEngine(config: cfg)
        let player2 = BayaanAudioPlayer(
            engine: engine2,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.d2_07.session"
        )
        XCTAssertTrue(player2.restorePersistedSessionIfNeeded())
        XCTAssertEqual(player2.queueTracks.map(\.id), ["qm-1", "qm-2", "qm-3"])
        XCTAssertEqual(player2.currentTrackSummary?.id, "qm-2")

        // `clearQueue(source: .main)` must wipe the persisted session.
        player2.clearQueue(source: .main)
        let engine3 = try UniFfiBayaanEngine(config: cfg)
        let player3 = BayaanAudioPlayer(
            engine: engine3,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.d2_07.session"
        )
        XCTAssertFalse(player3.restorePersistedSessionIfNeeded())
    }

    @MainActor
    func testD1_01ResetPlayerCacheStateClearsAllPlayerCacheAndPrefs() throws {
        let suiteName = "com.bayaan.tests.d1_01.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let dir = try makeTempDir(prefix: "d1_01_reset_cache")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.d1_01.session"
        )

        let track = makeMainTrack(id: "cache-1", title: "Al-Fatihah", surah: 1)
        player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
        player.dispatch(.seekTo(positionMs: 25_000))
        player.setPlaybackRate(1.5)
        player.dispatch(.setRepeatMode(mode: .one))
        player.setSleepTimer(minutes: 10)
        player.flushListeningProgress(synchronous: true)

        XCTAssertNotNil(defaults.data(forKey: "test.d1_01.session"))
        XCTAssertEqual(player.savedPositionMs(for: track), 25_000)

        player.resetPlayerCacheState()

        XCTAssertEqual(player.currentPlaybackStatus, .idle)
        XCTAssertTrue(player.queueTracks.isEmpty)
        XCTAssertFalse(player.isSleepTimerActive)
        XCTAssertEqual(player.currentPlaybackRate, 1.0, accuracy: 0.01)
        XCTAssertEqual(player.currentRepeatMode, .off)
        XCTAssertEqual(try engine.getAppSettings().playbackSpeed, 1.0, accuracy: 0.01)
        XCTAssertNil(defaults.data(forKey: "test.d1_01.session"))

        // Clear listening history (as StorageSettingsView does right after resetPlayerCacheState)
        _ = try engine.clearListeningHistory()
        XCTAssertEqual(player.savedPositionMs(for: track), 0)
        XCTAssertFalse(player.restorePersistedSessionIfNeeded())
    }

    @MainActor
    func testD1_05ReadOnlyPreviewPlayerNeverOverwritesRealSessionOrSettings() throws {
        let suiteName = "com.bayaan.tests.d1_05.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let dir = try makeTempDir(prefix: "d1_05_preview_readonly")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)
        let realPlayer = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.d1_05.session"
        )

        let track = makeMainTrack(id: "real-1", title: "Al-Fatihah", surah: 1)
        realPlayer.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
        realPlayer.dispatch(.seekTo(positionMs: 30_000))
        realPlayer.setPlaybackRate(1.25)
        realPlayer.dispatch(.setRepeatMode(mode: .all))
        realPlayer.flushListeningProgress(synchronous: true)

        // Spin up a throwaway read-only preview player (as MushafSettingsSubpageView does)
        let previewPlayer = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.d1_05.session",
            isReadOnlyPreview: true
        )
        previewPlayer.setPlaybackRate(0.5)
        previewPlayer.followAlongEnabled = false
        previewPlayer.dispatch(.stop)
        previewPlayer.flushListeningProgress(synchronous: true)
        previewPlayer.resetPlayerCacheState()

        // Relaunch a fresh real player -> real position, rate, repeat & followAlong MUST be untouched!
        let engine2 = try UniFfiBayaanEngine(config: cfg)
        let restoredPlayer = BayaanAudioPlayer(
            engine: engine2,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.d1_05.session"
        )
        XCTAssertTrue(restoredPlayer.restorePersistedSessionIfNeeded())
        XCTAssertEqual(restoredPlayer.timeClock.positionMs, 30_000)
        XCTAssertEqual(restoredPlayer.currentPlaybackRate, 1.25, accuracy: 0.01)
        XCTAssertEqual(restoredPlayer.currentRepeatMode, .all)
        XCTAssertTrue(restoredPlayer.followAlongEnabled)
    }
}
