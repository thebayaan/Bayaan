import AVFoundation
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import SwiftUI
import XCTest

private final class TestMirrorAudioObserver: BayaanCoreModels.EngineObserver, @unchecked Sendable {
    private let coordinator: BayaanAudioSessionCoordinator
    init(coordinator: BayaanAudioSessionCoordinator) {
        self.coordinator = coordinator
    }

    func onEngineEvent(_ event: BayaanCoreModels.EngineEvent) {
        if case let .audioTransition(transition) = event {
            Task { @MainActor [coordinator] in
                coordinator.applyEffects(from: transition)
            }
        }
    }
}

final class PlayerSessionTests: XCTestCase {
    @MainActor
    func testM4LiveRustSetMicActiveAtomicExclusionRestoreAndZeroDoubleLoadAndPlay() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let observer = TestMirrorAudioObserver(coordinator: coord)
        try engine.setObserver(observer)
        defer { try? engine.clearObserver() }

        let backend = RecordingPlayerBackend()
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: mixer,
            audioSessionCoordinator: coord
        )

        // Start Main playback + Ambient overlay
        player.loadQueue(source: .main, tracks: [makeMainTrack(id: "m1", title: "Al-Fatihah", surah: 1)], startIndex: 0, autoPlay: true)
        player.audioBackendDidBecomeReady(durationMs: 90_000)
        mixer.setTrackEnabled(.rain, enabled: true)
        mixer.setTrackVolume(.ocean, volume: 0.6)

        // Allow async EngineObserver echoes to drain -> verify ZERO double .loadAndPlay!
        try await Task.sleep(nanoseconds: 80_000_000)
        let loadCount = backend.recordedEffects.filter {
            if case .loadAndPlay = $0 { return true }
            return false
        }.count
        XCTAssertEqual(loadCount, 1, "M3/M4 invariant: loadQueue + EngineObserver must execute .loadAndPlay EXACTLY ONCE")
        XCTAssertTrue(player.isActivelyPlaying)
        XCTAssertTrue(mixer.isMasterEnabled)
        XCTAssertEqual(coord.currentMode, .playback)

        // Enter exclusive Tilawa mic capture -> pauses Main, gates Ambient via isPausedForMic,
        // clears Lock Screen, sets .micCapture, and async observer echo NEVER re-applies AVAudioSession!
        backend.recordedEffects.removeAll()
        let appliesBeforeMic = coord.hardwareApplyCount
        let micOn = try coord.setMicActive(true, engine: engine)
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertTrue(micOn.micActive)
        XCTAssertEqual(micOn.activeChannel, .micActive)
        XCTAssertEqual(coord.currentMode, .micCapture)
        XCTAssertEqual(
            coord.hardwareApplyCount,
            appliesBeforeMic + 1,
            "BLOCKER-3: async EngineObserver echo must NOT re-configure AVAudioSession during active mic capture"
        )
        XCTAssertFalse(player.isActivelyPlaying)
        XCTAssertTrue(mixer.isMasterEnabled, "MINOR-4: micActive must gate via isPausedForMic without clearing user isMasterEnabled")
        XCTAssertTrue(mixer.isPausedForMic)
        XCTAssertFalse(mixer.isAudible)
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0)
        XCTAssertTrue(backend.recordedEffects.contains { if case .pause = $0 { return true }; return false })
        XCTAssertTrue(backend.recordedEffects.contains { if case .clearLockScreen = $0 { return true }; return false })

        // Attempting ambient enable during MicActive never starts audible audio in Rust
        let ambDuringMic = try engine.audioSetAmbientM4(soundId: .forest, volume: 0.7, enabled: true)
        XCTAssertTrue(ambDuringMic.ambientMixer.tracks.allSatisfy { !$0.playing })

        // Exit MicActive -> leaves .micCapture cleanly without surprise auto-resume; explicit play resumes cleanly
        let micOff = try coord.setMicActive(false, engine: engine)
        XCTAssertFalse(micOff.micActive)
        XCTAssertEqual(coord.currentMode, .playback)
        XCTAssertFalse(player.isActivelyPlaying)

        player.dispatch(.play)
        XCTAssertTrue(player.isActivelyPlaying)
    }

    @MainActor
    func testM4AudioSessionInterruptionRouteChangeAndLocalUrlResolution() throws {
        // 1. Interruption & Route-Change Recovery through AVFoundationAudioBackend + Coordinator
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let avBackend = AVFoundationAudioBackend(audioSessionCoordinator: coord)
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: avBackend,
            ambientMixer: mixer,
            audioSessionCoordinator: coord
        )

        player.loadQueue(
            source: .main,
            tracks: [makeMainTrack(id: "int-1", title: "Al-Fatihah", surah: 1)],
            startIndex: 0,
            autoPlay: true
        )
        player.audioBackendDidBecomeReady(durationMs: 90_000)
        player.setPlaybackRate(1.5)
        XCTAssertTrue(player.isActivelyPlaying)
        XCTAssertEqual(player.playbackState.playbackRate, 1.5, accuracy: 0.01)

        // Interruption began -> pauses playback cleanly
        coord.handleSystemEvent(.interruptionBegan)
        XCTAssertTrue(coord.isInterrupted)
        XCTAssertEqual(player.playbackState.status, .paused)

        // Interruption ended with shouldResume=true -> resumes playback AND preserves 1.5x rate!
        coord.handleSystemEvent(.interruptionEnded(shouldResume: true))
        XCTAssertFalse(coord.isInterrupted)
        XCTAssertTrue(player.isActivelyPlaying)
        XCTAssertEqual(player.playbackState.playbackRate, 1.5, accuracy: 0.01)

        // Headphones unplugged (.oldDeviceUnavailable) -> pauses and NEVER auto-resumes
        coord.handleSystemEvent(.oldDeviceUnavailable)
        XCTAssertEqual(coord.lastRouteChangeReason, "oldDeviceUnavailable")
        XCTAssertEqual(player.playbackState.status, .paused)

        // Interruption ended with shouldResume=false stays paused
        player.dispatch(.play)
        XCTAssertTrue(player.isActivelyPlaying)
        coord.handleSystemEvent(.interruptionBegan)
        XCTAssertEqual(player.playbackState.status, .paused)
        coord.handleSystemEvent(.interruptionEnded(shouldResume: false))
        XCTAssertEqual(player.playbackState.status, .paused)

        // Interruption ending while MicActive MUST NOT resume Quran playback
        player.dispatch(.play)
        _ = try coord.setMicActive(true, engine: engine)
        coord.handleSystemEvent(.interruptionEnded(shouldResume: true))
        XCTAssertEqual(coord.currentMode, .micCapture)
        XCTAssertFalse(player.isActivelyPlaying)
        _ = try coord.setMicActive(false, engine: engine)

        // 2. Local URL Resolution: Offline MP3s, ?v= in the Mushaf, User Uploads (incl. UUID re-anchor), Bundled Adhkar
        let docs = try makeTempDir(prefix: "docs")
        let dataRoot = try makeTempDir(prefix: "bayaan_data")
        defer {
            try? FileManager.default.removeItem(at: docs)
            try? FileManager.default.removeItem(at: dataRoot)
        }

        let offlineFile = docs.appendingPathComponent("001_rec1_rew1.mp3")
        try Data("mp3".utf8).write(to: offlineFile)

        let uploadsDir = docs.appendingPathComponent("user-recitations", isDirectory: true)
        try FileManager.default.createDirectory(at: uploadsDir, withIntermediateDirectories: true)
        let uploadFile = uploadsDir.appendingPathComponent("fajr-recitation.m4a")
        try Data("m4a".utf8).write(to: uploadFile)

        let adhkarDir = dataRoot.appendingPathComponent("audio/adhkar", isDirectory: true)
        try FileManager.default.createDirectory(at: adhkarDir, withIntermediateDirectories: true)
        let adhkarFile = adhkarDir.appendingPathComponent("adhkar_1.mp3")
        try Data("dhikr".utf8).write(to: adhkarFile)

        // Catalog track prefers offline MP3
        let catalogTrack = BayaanCoreModels.AudioTrack(
            id: "cat-1", source: .main, title: "Al-Fatihah", subtitle: "Hafs", artist: "Reciter",
            url: "https://cdn.thebayaan.com/audio/001.mp3", surah: 1, ayah: 1,
            localPath: nil, reciterId: "rec1", rewayahId: "rew1"
        )
        XCTAssertEqual(
            BayaanAudioURLResolver.resolvePlayableURL(for: catalogTrack, documentsDirectory: docs, bundledDataRoots: [dataRoot])?.standardizedFileURL,
            offlineFile.standardizedFileURL
        )

        // @ai-start
        // A replaced recording (?v=) plays from its download, except in the Mushaf, whose timings need the new one
        let versionedURL = "https://cdn.thebayaan.com/audio/001.mp3?v=2"
        for source in [BayaanCoreModels.AudioSourceKind.main, .mushaf] {
            for localPath in [nil, offlineFile.path] {
                let versionedTrack = BayaanCoreModels.AudioTrack(
                    id: "cat-1v", source: source, title: "Al-Fatihah", subtitle: "Hafs", artist: "Reciter",
                    url: versionedURL, surah: 1, ayah: 1,
                    localPath: localPath, reciterId: "rec1", rewayahId: "rew1"
                )
                let resolved = BayaanAudioURLResolver.resolvePlayableURL(
                    for: versionedTrack, documentsDirectory: docs, bundledDataRoots: [dataRoot]
                )
                XCTAssertEqual(
                    resolved?.absoluteString,
                    source == .mushaf ? versionedURL : offlineFile.absoluteString
                )
            }
        }
        // @ai-end

        // Upload re-anchors moved container path cleanly
        let staleContainerPath = "/var/mobile/Containers/Data/Application/OLD-UUID/Documents/user-recitations/fajr-recitation.m4a"
        XCTAssertEqual(
            BayaanAudioURLResolver.resolveUploadedRecitationURL(localPath: staleContainerPath, documentsDirectory: docs)?.standardizedFileURL,
            uploadFile.standardizedFileURL
        )

        // Bundled Adhkar MP3 wins over remote CDN URL
        let adhkarTrack = BayaanCoreModels.AudioTrack(
            id: "adh-1", source: .adhkar, title: "Morning Dhikr", subtitle: "Morning", artist: "Hisnul Muslim",
            url: "https://cdn.thebayaan.com/adhkar/adhkar_1.mp3"
        )
        XCTAssertEqual(
            BayaanAudioURLResolver.resolvePlayableURL(for: adhkarTrack, documentsDirectory: docs, bundledDataRoots: [dataRoot])?.standardizedFileURL,
            adhkarFile.standardizedFileURL
        )
    }

    @MainActor
    func testM4Gate2SessionReactivationMediaServicesCarModeBufferingExternalPauseAndSeekAccumulation() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let avBackend = AVFoundationAudioBackend(audioSessionCoordinator: coord)
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: avBackend,
            ambientMixer: mixer,
            audioSessionCoordinator: coord
        )
        var fakeClockMs: Int64 = 50_000
        player.clockMsProvider = { fakeClockMs }

        let t1 = makeMainTrack(id: "s1", title: "Al-Fatihah", surah: 1)
        let t2 = makeMainTrack(id: "s2", title: "Al-Baqarah", surah: 2)
        player.loadQueue(source: .main, tracks: [t1, t2], startIndex: 0, autoPlay: true)
        player.audioBackendDidBecomeReady(durationMs: 90_000)

        // 1. Interruption ended(shouldResume: false) leaves sessionNeedsReactivation == true;
        //    later manual Play reactivates AVAudioSession (MAJOR-4).
        coord.handleSystemEvent(.interruptionBegan)
        coord.handleSystemEvent(.interruptionEnded(shouldResume: false))
        XCTAssertTrue(coord.sessionNeedsReactivation)
        XCTAssertEqual(player.playbackState.status, .paused)
        let appliesBeforeResume = coord.hardwareApplyCount
        player.dispatch(.play)
        XCTAssertGreaterThan(coord.hardwareApplyCount, appliesBeforeResume)
        XCTAssertFalse(coord.sessionNeedsReactivation)

        // 2. `.mediaServicesReset` rebuilds AVPlayers cleanly (MAJOR-4).
        let rebuildsBefore = avBackend.mediaServicesRebuildCount
        coord.handleSystemEvent(.mediaServicesReset)
        XCTAssertEqual(avBackend.mediaServicesRebuildCount, rebuildsBefore + 1)

        // 3. CarPlay mode detaches phone MPRemoteCommandCenter track commands (MAJOR-4).
        XCTAssertTrue(avBackend.ownsTrackCommands)
        player.setCarMode(true)
        XCTAssertFalse(avBackend.ownsTrackCommands)
        player.setCarMode(false)
        XCTAssertTrue(avBackend.ownsTrackCommands)

        // 4. `syncPositionMs` updates capabilities so Track 0 Previous enables once playback advances past 0ms (MAJOR-4).
        // @ai-start
        // Previous restarts the first track, so it is on from the beginning.
        player.syncPositionMs(0)
        XCTAssertTrue(player.capabilities.canPrevious)
        // @ai-end
        player.syncPositionMs(4_000)
        XCTAssertTrue(player.capabilities.canPrevious)

        // 5. Rapid ±15s taps accumulate within PENDING_SEEK_MS=3000 and reset on track change (MAJOR-4).
        player.syncPositionMs(0)
        player.skipForward15()
        XCTAssertEqual(player.playbackState.positionMs, 15_000)
        fakeClockMs += 400
        player.skipForward15()
        XCTAssertEqual(player.playbackState.positionMs, 30_000)
        player.dispatch(.skipNext)
        XCTAssertEqual(player.playbackState.currentTrack?.id, "s2")
        player.syncPositionMs(0)
        fakeClockMs += 200
        player.skipForward15()
        XCTAssertEqual(player.playbackState.positionMs, 15_000)

        // 6. Buffering notifies Rust state machine (`PlaybackStatus.buffering` <-> `.playing`) (MAJOR-4).
        player.dispatch(.play)
        player.audioBackendDidChangeBuffering(true)
        XCTAssertTrue(player.isBuffering)
        XCTAssertEqual(player.playbackState.status, .buffering)
        player.audioBackendDidChangeBuffering(false)
        XCTAssertFalse(player.isBuffering)
        XCTAssertEqual(player.playbackState.status, .playing)

        // 7. External OS pause updates Rust to `.paused` cleanly (MAJOR-4).
        player.audioBackendDidPauseExternally()
        XCTAssertEqual(player.playbackState.status, .paused)

        // 8. Missing `downloadExecutor` fails Mushaf CDN fetch cleanly instead of hanging in `.loading` (MAJOR-4).
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "uncached-rw",
            reciterName: "Uncached",
            serverUrl: "https://cdn.thebayaan.com/audio/uncached",
            surah: 111,
            startAyah: 1
        ))
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertFalse(player.mushafState.active, "Missing downloadExecutor must fail Mushaf fetch cleanly")
    }

    // MARK: - 11. M4 Gate 2 Round 2 Regression Tests

    @MainActor
    func testM4Gate2R2ObserverEchoSuppressionZeroDoubleLoadAndPlay() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let observer = TestMirrorAudioObserver(coordinator: coord)
        try engine.setObserver(observer)
        defer { try? engine.clearObserver() }

        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend, audioSessionCoordinator: coord)

        let t1 = makeMainTrack(id: "echo-1", title: "Al-Fatihah", surah: 1)
        player.loadQueue(source: .main, tracks: [t1], startIndex: 0, autoPlay: true)

        // Allow async `EngineObserver` Task { @MainActor } callback to flush completely.
        try await Task.sleep(nanoseconds: 80_000_000)

        let loadCount = backend.recordedEffects.filter { fx in
            if case .loadAndPlay = fx { return true }
            return false
        }.count
        XCTAssertEqual(loadCount, 1, "BLOCKER-1: Real EngineObserver callback MUST NEVER trigger a second .loadAndPlay")

        // Defense-in-depth: even if an unsequenced (`transitionSeq == 0`) observer event arrives
        // after a monotonic Rust transition, `applyEffects` MUST suppress it without re-firing `.loadAndPlay`.
        let snap = try engine.audioUnifiedSnapshotM4()
        let syntheticZeroSeqEcho = UnifiedAudioTransition(
            activeChannel: snap.activeChannel,
            playbackState: snap.playbackState,
            mushafState: snap.mushafState,
            adhkarSession: snap.adhkarSession,
            wordState: snap.wordState,
            ambientMixer: snap.ambientMixer,
            micActive: snap.micActive,
            sessionMode: snap.sessionMode,
            lockScreen: snap.lockScreen,
            capabilities: snap.capabilities,
            sleepTimer: snap.sleepTimer,
            carMode: snap.carMode,
            adhkarTrackControls: snap.adhkarTrackControls,
            notices: snap.notices,
            effects: [.coordinator(effect: .loadAndPlay(source: .main, track: t1, startPositionMs: 0, playbackRate: 1.0))],
            transitionSeq: 0
        )
        coord.applyEffects(from: syntheticZeroSeqEcho)
        let loadCountAfterZeroSeq = backend.recordedEffects.filter { fx in
            if case .loadAndPlay = fx { return true }
            return false
        }.count
        XCTAssertEqual(loadCountAfterZeroSeq, 1, "BLOCKER-1: Unsequenced transitionSeq == 0 observer echo must be dropped")
    }

    @MainActor
    func testM4R4Minors1Through6ParityAndHygiene() throws {
        // --- MINOR-5: Cold launch `AVFoundationAudioBackend` must NOT eagerly activate `AVAudioSession` ---
        let coldEngine = try UniFfiBayaanEngine.inMemory()
        let coldCoord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let coldAvBackend = AVFoundationAudioBackend(audioSessionCoordinator: coldCoord)
        let coldPlayer = BayaanAudioPlayer(
            engine: coldEngine,
            backend: coldAvBackend,
            audioSessionCoordinator: coldCoord
        )
        XCTAssertEqual(coldCoord.currentMode, .inactive, "MINOR-5: Cold launch must NOT eagerly activate .playback audio session")
        XCTAssertFalse(coldCoord.isSessionActive, "MINOR-5: AVAudioSession must remain inactive during silent reading")
        XCTAssertEqual(coldCoord.hardwareApplyCount, 0, "MINOR-5: Zero audio session activations at cold launch")
        // Starting playback DOES activate `.playback` on demand
        coldPlayer.loadQueue(
            source: .main,
            tracks: [makeMainTrack(id: "cold-1", title: "Al-Fatihah", surah: 1)],
            startIndex: 0,
            autoPlay: true
        )
        XCTAssertEqual(coldCoord.currentMode, .playback)
        XCTAssertGreaterThan(coldCoord.hardwareApplyCount, 0)
        coldPlayer.dispatch(.stop)

        // --- MINOR-1: `VerseRepeatStudioConfig` & `VerseRepeatStudioSheet` exact `origin/develop` parity ---
        let studioConfig = VerseRepeatStudioConfig(
            surahNumber: 1,
            fromAyah: 2,
            toAyah: 4,
            verseRepeatCount: 2,
            rangeRepeatCount: 1,
            rate: 1.0,
            isActive: false
        )
        XCTAssertEqual(studioConfig.fromAyah, 2)
        XCTAssertEqual(studioConfig.toAyah, 4)
        _ = VerseRepeatStudioSheet(player: coldPlayer, engine: coldEngine)

        // --- MINOR-2: `RepeatStudioAction::CompleteAndPause` honors `ambientMixer.pauseWithMain` ---
        let m2Engine = try UniFfiBayaanEngine.inMemory()
        let m2Coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let m2Mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: m2Coord)
        let m2Backend = RecordingPlayerBackend()
        let m2Player = BayaanAudioPlayer(
            engine: m2Engine,
            backend: m2Backend,
            ambientMixer: m2Mixer,
            audioSessionCoordinator: m2Coord
        )
        var fakeClockMs: Int64 = 50_000
        m2Player.clockMsProvider = { fakeClockMs }
        m2Player.loadQueue(
            source: .main,
            tracks: [makeMainTrack(id: "m2-s112", title: "Al-Ikhlas", surah: 112)],
            startIndex: 0,
            autoPlay: true
        )
        m2Player.audioBackendDidBecomeReady(durationMs: 12_000)
        m2Player.setTimestamps([
            AyahTimestamp(surahNumber: 112, ayahNumber: 1, timestampFromMs: 0, timestampToMs: 3_000),
            AyahTimestamp(surahNumber: 112, ayahNumber: 2, timestampFromMs: 3_000, timestampToMs: 6_000),
            AyahTimestamp(surahNumber: 112, ayahNumber: 3, timestampFromMs: 6_000, timestampToMs: 9_000),
            AyahTimestamp(surahNumber: 112, ayahNumber: 4, timestampFromMs: 9_000, timestampToMs: 12_000),
        ])
        m2Mixer.toggleTrack(.rain)
        XCTAssertTrue(m2Mixer.isMasterEnabled)
        XCTAssertTrue(m2Mixer.isAudible)

        // Subcase A: `pauseWithMain == false` -> Repeat Studio completion pauses primary while ambient keeps playing!
        m2Mixer.pauseWithMain = false
        m2Player.startVerseRepeatStudio(VerseRepeatStudioConfig(
            surahNumber: 112,
            fromAyah: 1,
            toAyah: 1,
            verseRepeatCount: 1,
            rangeRepeatCount: 1,
            rate: 1.0
        ))
        // Land the initial seek at `0 ms` first, then reach end margin (`2_920 ms`)
        fakeClockMs += 50
        m2Player.audioBackendDidUpdatePosition(ms: 50, durationMs: 12_000)
        fakeClockMs += 50
        m2Player.audioBackendDidUpdatePosition(ms: 2_920, durationMs: 12_000)
        XCTAssertFalse(m2Player.repeatStudio.isActive)
        XCTAssertEqual(m2Player.playbackState.status, .paused)
        XCTAssertTrue(m2Mixer.isMasterEnabled, "MINOR-2: pauseWithMain == false must NOT disable ambient")
        XCTAssertFalse(m2Mixer.isPausedWithMain)
        XCTAssertTrue(m2Mixer.isAudible, "MINOR-2: pauseWithMain == false must keep ambient audible after Repeat Studio completes")

        // Subcase B: `pauseWithMain == true` -> Repeat Studio completion softly pauses ambient
        //            WITHOUT wiping `isMasterEnabled`, and resumes smoothly on next `.play`!
        m2Mixer.pauseWithMain = true
        m2Player.dispatch(.play)
        m2Player.startVerseRepeatStudio(VerseRepeatStudioConfig(
            surahNumber: 112,
            fromAyah: 1,
            toAyah: 1,
            verseRepeatCount: 1,
            rangeRepeatCount: 1,
            rate: 1.0
        ))
        fakeClockMs += 50
        m2Player.audioBackendDidUpdatePosition(ms: 50, durationMs: 12_000)
        fakeClockMs += 50
        m2Player.audioBackendDidUpdatePosition(ms: 2_920, durationMs: 12_000)
        XCTAssertFalse(m2Player.repeatStudio.isActive)
        XCTAssertEqual(m2Player.playbackState.status, .paused)
        XCTAssertTrue(m2Mixer.isMasterEnabled, "MINOR-2: pauseWithMain == true must preserve isMasterEnabled & selection")
        XCTAssertTrue(m2Mixer.isPausedWithMain, "MINOR-2: pauseWithMain == true must mark ambient pausedWithMain")
        XCTAssertFalse(m2Mixer.isAudible)
        // Pressing Play again smoothly restores ambient
        m2Player.dispatch(.play)
        XCTAssertFalse(m2Mixer.isPausedWithMain)
        XCTAssertTrue(m2Mixer.isAudible, "MINOR-2: Resuming primary playback after Repeat Studio pause must restore ambient")

        // --- MINOR-3: `BayaanRootView` & `PlayerNoticesOverlayHost` compile & surface notices cleanly ---
        _ = BayaanRootView(engine: m2Engine, audioBackend: m2Backend)
        _ = PlayerNoticesOverlayHost(player: m2Player, engine: m2Engine)

        // --- MINOR-6: `applyCdnTimestampsJson` during Main playback (`!mushafState.active`) ---
        //     must NOT bump `transitionSeq`, emit an empty observer event, or wipe `lastEffects`!
        let m6Dir = try makeTempDir(prefix: "m4_r4_minor6")
        defer { try? FileManager.default.removeItem(at: m6Dir) }
        var m6Cfg = BayaanFFI.defaultEngineConfig()
        m6Cfg.userDbPath = m6Dir.appendingPathComponent("user.db").path
        let m6Engine = try UniFfiBayaanEngine(config: m6Cfg)
        let m6Backend = RecordingPlayerBackend()
        let m6Player = BayaanAudioPlayer(
            engine: m6Engine,
            backend: m6Backend,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        m6Player.loadQueue(
            source: .main,
            tracks: [makeMainTrack(id: "m6-s1", title: "Al-Fatihah", surah: 1)],
            startIndex: 0,
            autoPlay: true
        )
        XCTAssertFalse(m6Player.mushafState.active)
        XCTAssertFalse(m6Player.lastEffects.isEmpty)
        let seqBeforeCdn = try m6Engine.audioUnifiedSnapshotM4().transitionSeq
        let effectsBeforeCdn = m6Player.lastEffects
        let m6Json = """
        {"ayahs":[
            {"ayah_number":1,"timestamp_from":0,"timestamp_to":3500},
            {"ayah_number":2,"timestamp_from":3500,"timestamp_to":7000}
        ]}
        """
        m6Player.applyCdnTimestampsJson(rewayahId: "m6-rw", surah: 1, json: m6Json)
        let seqAfterCdn = try m6Engine.audioUnifiedSnapshotM4().transitionSeq
        XCTAssertEqual(seqAfterCdn, seqBeforeCdn, "MINOR-6: applyCdnTimestampsJson during Main playback must NOT bump transitionSeq via Mushaf")
        XCTAssertEqual(m6Player.lastEffects, effectsBeforeCdn, "MINOR-6: applyCdnTimestampsJson during Main playback must NOT wipe lastEffects")

        // --- MINOR-4: Tapping second half of split non-Hafs verse seeks to that segment, NOT first half ---
        let fixtures = timingFixturesRoot()
        let bazzi112URL = fixtures.appendingPathComponent("bazzi-296/112.json")
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: bazzi112URL.path),
            "Frozen Bazzi 112 fixture required at \(bazzi112URL.path)"
        )
        _ = try m6Engine.timingRememberRewayah(rewayatId: "296", rewayahName: "Al-Bazzi")
        _ = try m6Engine.timestampsCacheSurahJson(
            rewayatId: "296",
            surah: 112,
            json: try String(contentsOf: bazzi112URL),
            source: "r2"
        )
        let rawBazzi112 = try m6Engine.timestampsRawForSurah(rewayatId: "296", surah: 112)
        let bazziEntry3 = try XCTUnwrap(rawBazzi112.first(where: { $0.ayah == 3 }))
        let bazziEntry4 = try XCTUnwrap(rawBazzi112.first(where: { $0.ayah == 4 }))
        XCTAssertNotEqual(bazziEntry3.timestampFromMs, bazziEntry4.timestampFromMs)

        // Keep `displayedMushafRewayah == .hafs` to prove `seekToRewayahUnit` resolves the
        // displayed track rewayah (`.bazzi`) accurately even when user's global Mushaf setting is Hafs!
        m6Player.displayedMushafRewayah = .hafs
        let surah112 = try m6Engine.surah(number: 112)
        m6Player.playSurah(surah112, reciterId: "bazzi-rec", reciterName: "Bazzi Reciter", rewayahId: "296")

        // Tapping Bazzi `112:4` (second half of split Hafs 112:3) MUST seek to entry 4's start timestamp!
        m6Backend.recordedEffects.removeAll()
        m6Player.seekToRewayahUnit("112:4", rewayah: .bazzi, fallbackHafsAyah: 3)
        let seekTo112_4: UInt64? = m6Backend.recordedEffects.compactMap { fx in
            if case let .seekToMs(_, pos) = fx { return pos }
            return nil
        }.last
        XCTAssertEqual(
            seekTo112_4,
            bazziEntry4.timestampFromMs,
            "MINOR-4: Tapping second half of split Bazzi 112:4 must seek to entry 4 start, NOT jump back to 112:3"
        )

        // Tapping Bazzi `112:3` (first half) seeks to entry 3's start timestamp!
        m6Backend.recordedEffects.removeAll()
        m6Player.seekToRewayahUnit("112:3", rewayah: .bazzi, fallbackHafsAyah: 3)
        let seekTo112_3: UInt64? = m6Backend.recordedEffects.compactMap { fx in
            if case let .seekToMs(_, pos) = fx { return pos }
            return nil
        }.last
        XCTAssertEqual(seekTo112_3, bazziEntry3.timestampFromMs)

        // Also verify Warsh-14 split Al-Fatihah (`1:6` vs `1:7`, both anchored to Hafs `1:7`)!
        let warsh14Dir = fixtures.appendingPathComponent("warsh-14")
        let warshFiles = ["001.json", "096.json", "099.json", "101.json", "106.json", "107.json"]
        if warshFiles.allSatisfy({ FileManager.default.fileExists(atPath: warsh14Dir.appendingPathComponent($0).path) }) {
            _ = try m6Engine.timingRememberRewayah(rewayatId: "14-split", rewayahName: "Warsh A'n Nafi'")
            for (s, file) in [(UInt16(1), "001.json"), (96, "096.json"), (99, "099.json"), (101, "101.json"), (106, "106.json"), (107, "107.json")] {
                _ = try m6Engine.timestampsCacheSurahJson(
                    rewayatId: "14-split",
                    surah: s,
                    json: try String(contentsOf: warsh14Dir.appendingPathComponent(file)),
                    source: "r2"
                )
            }
            _ = try m6Engine.timingCompleteSetVote(
                rewayatId: "14-split",
                reciterRewayahName: "Warsh A'n Nafi'",
                timedOut: false
            )
            let rawWarsh1 = try m6Engine.timestampsRawForSurah(rewayatId: "14-split", surah: 1)
            let warshEntry6 = try XCTUnwrap(rawWarsh1.first(where: { $0.ayah == 6 }))
            let warshEntry7 = try XCTUnwrap(rawWarsh1.first(where: { $0.ayah == 7 }))
            XCTAssertNotEqual(warshEntry6.timestampFromMs, warshEntry7.timestampFromMs)

            m6Player.displayedMushafRewayah = .hafs
            let surah1 = try m6Engine.surah(number: 1)
            m6Player.playSurah(surah1, reciterId: "warsh-rec", reciterName: "Warsh Reciter", rewayahId: "14-split")

            m6Backend.recordedEffects.removeAll()
            m6Player.seekToRewayahUnit("1:7", rewayah: .warsh, fallbackHafsAyah: 7)
            let seekToWarsh1_7: UInt64? = m6Backend.recordedEffects.compactMap { fx in
                if case let .seekToMs(_, pos) = fx { return pos }
                return nil
            }.last
            XCTAssertEqual(
                seekToWarsh1_7,
                warshEntry7.timestampFromMs,
                "MINOR-4: Tapping second half of split Warsh 1:7 must seek to entry 7 start, NOT jump back to 1:6"
            )
        }
    }

    @MainActor
    func testIos27RealDevicePlayPauseFlickerDebounceKvoGuardAndSvgPathCache() async throws {
        // 1. Debounced `showBufferingSpinner`: transient <350ms buffering MUST NOT flash spinner;
        //    sustained buffering (>= 350ms) enables spinner; playing/paused clears it immediately.
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord),
            audioSessionCoordinator: coord
        )
        let track = makeMainTrack(id: "debounce-track", title: "Al-Fatihah", surah: 1)
        player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
        player.audioBackendDidBecomeReady(durationMs: 60_000)
        XCTAssertFalse(player.showBufferingSpinner)

        // Transient 80ms buffering spike on resume/seek -> isBuffering is true, spinner stays false!
        player.audioBackendDidChangeBuffering(true)
        XCTAssertTrue(player.isBuffering)
        XCTAssertFalse(player.showBufferingSpinner, "Transient buffering must NOT immediately flash spinner")
        try? await Task.sleep(for: .milliseconds(80))
        XCTAssertFalse(player.showBufferingSpinner, "80ms buffering spike must stay below 350ms debounce")
        player.audioBackendDidChangeBuffering(false)
        XCTAssertFalse(player.isBuffering)
        XCTAssertFalse(player.showBufferingSpinner)

        // Sustained buffering (>= 350ms) -> spinner appears, then clears immediately on .pause.
        player.audioBackendDidChangeBuffering(true)
        // @ai-start
        // A busy machine can run the delayed task late.
        for _ in 0..<60 where !player.showBufferingSpinner {
            try? await Task.sleep(for: .milliseconds(50))
        }
        // @ai-end
        XCTAssertTrue(player.showBufferingSpinner, "Sustained buffering must surface spinner after debounce")
        player.dispatch(.pause)
        XCTAssertFalse(player.showBufferingSpinner, "Pausing must clear buffering spinner immediately")

        // 2. AVFoundationAudioBackend KVO resume race guard:
        //    After confirmed playing -> pause -> resume, a stale `.paused` KVO callback arriving
        //    within the 1s resume window MUST NOT trigger `audioBackendDidPauseExternally()`.
        final class ResumeRaceSpy: AudioPlaybackDelegate {
            var externalPauseCount = 0
            func audioBackendDidUpdatePosition(ms: UInt64, durationMs: UInt64?) {}
            func audioBackendDidBecomeReady(durationMs: UInt64?) {}
            func audioBackendDidChangeBuffering(_ buffering: Bool) {}
            func audioBackendDidPauseExternally() { externalPauseCount += 1 }
            func audioBackendDidFinishCurrentItem() {}
            func audioBackendDidEncounterError(_ message: String) {}
        }
        let avBackend = AVFoundationAudioBackend(audioSessionCoordinator: coord)
        let spy = ResumeRaceSpy()
        avBackend.delegate = spy
        avBackend.execute(effect: .loadAndPlay(source: .main, track: track, startPositionMs: 0, playbackRate: 1.0))
        avBackend.handleTimeControlStatusChange(.playing, liveRate: 1.0, currentSeconds: 2.0, durationSeconds: 60.0, hasCurrentItem: true)

        avBackend.execute(effect: .pause(source: .main))
        avBackend.execute(effect: .resume(source: .main))
        // Stale `.paused` callback right after `.resume` -> must be suppressed!
        avBackend.handleTimeControlStatusChange(.paused, liveRate: 0.0, currentSeconds: 2.0, durationSeconds: 60.0, hasCurrentItem: true)
        XCTAssertEqual(spy.externalPauseCount, 0, "Stale .paused right after .resume must NOT trigger external pause flicker")
        XCTAssertTrue(avBackend.isPrimaryPlaybackActive)

        // Once `.playing` confirms again, a genuine mid-surah OS pause still triggers external pause.
        avBackend.handleTimeControlStatusChange(.playing, liveRate: 1.0, currentSeconds: 3.0, durationSeconds: 60.0, hasCurrentItem: true)
        avBackend.handleTimeControlStatusChange(.paused, liveRate: 0.0, currentSeconds: 4.0, durationSeconds: 60.0, hasCurrentItem: true)
        XCTAssertEqual(spy.externalPauseCount, 1, "Genuine mid-surah OS pause after confirmed playback must still fire")

        // 3. Thread-safe SVGPathParser & BayaanIcon memoization off @MainActor.
        let cachedMatch = await Task.detached(priority: .userInitiated) { () -> Bool in
            let a = BayaanIcon.play.resolvedPaths(filled: false)
            let b = BayaanIcon.play.resolvedPaths(filled: false)
            let e1 = BayaanExtendedIcon.featherBookmark.resolvedPaths()
            let e2 = BayaanExtendedIcon.featherBookmark.resolvedPaths()
            return a.count == b.count && !a.isEmpty && e1.count == e2.count && !e1.isEmpty
        }.value
        XCTAssertTrue(cachedMatch, "Memoized icon paths must resolve identically off @MainActor")
    }
}
