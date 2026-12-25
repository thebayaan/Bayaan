import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class PlayerAmbientTests: XCTestCase {
    @MainActor
    func testM4LiveRustAmbientSevenTrackMixingPauseWithMainAndZeroLockScreenTheft() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: mixer,
            audioSessionCoordinator: coord
        )

        // Verify all 7 canonical ambient tracks match audio_contract_reference.json
        XCTAssertEqual(
            AmbientSoundTrack.allCases.map(\.rawValue),
            ["rain", "forest", "ocean", "stream", "thunder", "fireplace", "wind"]
        )

        // Start Main playback
        player.loadQueue(source: .main, tracks: [makeMainTrack(id: "m1", title: "Al-Fatihah", surah: 1)], startIndex: 0, autoPlay: true)
        XCTAssertEqual(player.lockScreen?.source, .main)

        // Mix 3 concurrent ambient tracks -> must NEVER steal lock-screen ownership!
        mixer.setTrackVolume(.rain, volume: 0.7)
        mixer.setTrackVolume(.fireplace, volume: 0.5)
        mixer.setTrackVolume(.wind, volume: 0.3)
        XCTAssertEqual(player.activeChannel, .main)
        XCTAssertEqual(player.lockScreen?.source, .main)
        XCTAssertEqual(Set(mixer.activeTracks), [.rain, .fireplace, .wind])

        let rustSnap = try engine.audioUnifiedSnapshotM4()
        XCTAssertTrue(rustSnap.ambientMixer.tracks.contains { $0.soundId == .rain && $0.enabled })
        XCTAssertTrue(rustSnap.ambientMixer.tracks.contains { $0.soundId == .fireplace && $0.enabled })
        XCTAssertTrue(rustSnap.ambientMixer.tracks.contains { $0.soundId == .wind && $0.enabled })

        // pauseWithMain == true (default): pausing Main pauses ambient without discarding active tracks
        XCTAssertTrue(mixer.pauseWithMain)
        player.dispatch(.pause)
        XCTAssertTrue(mixer.isPausedWithMain)
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0)
        XCTAssertEqual(Set(mixer.activeTracks), [.rain, .fireplace, .wind])

        // Resuming Main automatically resumes ambient
        player.dispatch(.play)
        XCTAssertFalse(mixer.isPausedWithMain)
        XCTAssertGreaterThan(mixer.effectiveGain(for: .rain), 0)

        // pauseWithMain == false: pausing Main keeps ambient audible independently
        mixer.pauseWithMain = false
        player.dispatch(.pause)
        XCTAssertFalse(mixer.isPausedWithMain)
        XCTAssertGreaterThan(mixer.effectiveGain(for: .rain), 0)
    }

    @MainActor
    func testM4Gate2R2TilawaMicExitNeverAutoResumesAmbientOverSilenceAndMirrorsOwned() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        var observerAudioTransitionCount = 0
        final class CountingMirrorObserver: BayaanCoreModels.EngineObserver, @unchecked Sendable {
            let coord: BayaanAudioSessionCoordinator
            let onEvent: @MainActor () -> Void
            init(coord: BayaanAudioSessionCoordinator, onEvent: @escaping @MainActor () -> Void) {
                self.coord = coord
                self.onEvent = onEvent
            }
            func onEngineEvent(_ event: BayaanCoreModels.EngineEvent) {
                if case let .audioTransition(t) = event {
                    Task { @MainActor [coord, onEvent] in
                        onEvent()
                        coord.applyEffects(from: t)
                    }
                }
            }
        }
        let observer = CountingMirrorObserver(coord: coord) {
            observerAudioTransitionCount += 1
        }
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

        // 1. Start Main Quran + Rain ambient
        player.loadQueue(
            source: .main,
            tracks: [makeMainTrack(id: "mic-amb-1", title: "Al-Fatihah", surah: 1)],
            startIndex: 0,
            autoPlay: true
        )
        mixer.toggleTrack(.rain)
        XCTAssertTrue(mixer.isMasterEnabled)
        XCTAssertTrue(mixer.isAudible)
        XCTAssertGreaterThan(mixer.effectiveGain(for: .rain), 0)

        // 2. Enter Tilawa mic capture -> ambient pauses for mic while preserving selection
        _ = try coord.setMicActive(true, engine: engine)
        XCTAssertTrue(mixer.isPausedForMic)
        XCTAssertTrue(mixer.isMasterEnabled)
        XCTAssertEqual(mixer.activeTracks, [.rain])
        XCTAssertFalse(mixer.isAudible)
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0)

        // 3. Exit Tilawa mic capture -> Rust leaves primary idle/paused & ambient tracks playing == false;
        //    ambient MUST NOT auto-resume over silence! (MAJOR-2)
        _ = try coord.setMicActive(false, engine: engine)
        try await Task.sleep(nanoseconds: 60_000_000)
        XCTAssertFalse(mixer.isPausedForMic)
        XCTAssertTrue(mixer.isMasterEnabled, "User ambient selection remains preserved for next Play")
        XCTAssertEqual(mixer.activeTracks, [.rain])
        XCTAssertFalse(mixer.isAudible, "MAJOR-2: Exiting Tilawa mic must NEVER auto-resume ambient over silence")
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0)

        // 4. Resuming Quran playback smoothly restores ambient
        player.dispatch(.play)
        XCTAssertTrue(mixer.isAudible, "Resuming Quran playback must restore ambient cleanly")
        XCTAssertGreaterThan(mixer.effectiveGain(for: .rain), 0)

        // 5. Ambient mirrorTrackToRust & mirrorStopAllToRust route via applyOwnedEffects (zero echo re-execution)
        let listenerCountBefore = observerAudioTransitionCount
        var transitionListenerCalls = 0
        let token = coord.addTransitionListener { _ in
            transitionListenerCalls += 1
        }
        defer { coord.removeTransitionListener(token) }

        mixer.toggleTrack(.forest)
        XCTAssertEqual(transitionListenerCalls, 1, "Owned toggleTrack executes synchronously once")
        try await Task.sleep(nanoseconds: 60_000_000)
        XCTAssertGreaterThan(observerAudioTransitionCount, listenerCountBefore)
        XCTAssertEqual(transitionListenerCalls, 1, "MAJOR-2: Async EngineObserver echo for ambient toggle must be deduplicated")

        mixer.stopAll()
        XCTAssertEqual(transitionListenerCalls, 2)
        try await Task.sleep(nanoseconds: 60_000_000)
        XCTAssertEqual(transitionListenerCalls, 2, "MAJOR-2: Async EngineObserver echo for stopAllAmbient must be deduplicated")
    }

    @MainActor
    func testD2_02AmbientPersistenceRustVolumeSyncAndPausedSheetPreservation() throws {
        let dir = try makeTempDir(prefix: "d2_02_ambient_persist")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine1 = try UniFfiBayaanEngine(config: cfg)
        let coord1 = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let mixer1 = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord1)
        mixer1.bindEngine(engine1)

        // Select Ocean and set master volume to 0.65 -> Rust must receive scaled 0.65 (not 1.0).
        mixer1.selectSingleTrack(.ocean)
        mixer1.setMasterVolume(0.65)
        let snap1 = try engine1.audioUnifiedSnapshotM4()
        let oceanState = snap1.ambientMixer.tracks.first { $0.soundId == .ocean }
        XCTAssertEqual(oceanState?.playing, true)
        XCTAssertEqual(oceanState?.volume ?? 0, 0.65, accuracy: 0.01)

        // Closing the Ambient sheet while main playback is paused silences preview WITHOUT wiping selection.
        mixer1.stopSamplingIfMainIdle(isMainActivelyPlaying: false)
        XCTAssertFalse(mixer1.isAudible)
        XCTAssertTrue(mixer1.isPausedWithMain)
        XCTAssertEqual(mixer1.effectiveGain(for: .ocean), 0, accuracy: 0.0001)
        XCTAssertEqual(mixer1.activeTracks, [.ocean])
        XCTAssertEqual(mixer1.preferredTrack, .ocean)

        // Pressing Play later resumes the preserved ambient track cleanly.
        mixer1.syncWithPrimaryPlayback(isPrimaryPlaying: true)
        XCTAssertTrue(mixer1.isAudible)
        XCTAssertEqual(mixer1.effectiveGain(for: .ocean), 0.65, accuracy: 0.01)

        // @ai-start
        // After a relaunch the sound and volume are remembered, but a recitation plays without the sound
        // until the user turns it on (`store/ambientStore.ts` does not save `isEnabled`).
        let engine2 = try UniFfiBayaanEngine(config: cfg)
        let coord2 = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let mixer2 = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord2)
        mixer2.bindEngine(engine2)
        XCTAssertEqual(mixer2.preferredTrack, .ocean)
        XCTAssertEqual(mixer2.masterVolume, 0.65, accuracy: 0.01)
        mixer2.syncWithPrimaryPlayback(isPrimaryPlaying: true)
        XCTAssertFalse(mixer2.isMasterEnabled)
        XCTAssertFalse(mixer2.isAudible)
        XCTAssertEqual(mixer2.effectiveGain(for: .ocean), 0, accuracy: 0.0001)
        mixer2.setMasterEnabled(true)
        XCTAssertTrue(mixer2.isAudible)
        XCTAssertEqual(mixer2.activeTracks, [.ocean])
        XCTAssertEqual(mixer2.effectiveGain(for: .ocean), 0.65, accuracy: 0.01)
        // @ai-end

        // Explicit Stop All ("None") clears persisted selection cleanly.
        mixer2.stopAll()
        XCTAssertNil(mixer2.preferredTrack)
        let engine3 = try UniFfiBayaanEngine(config: cfg)
        let mixer3 = AmbientSoundsMixer(
            enableAudioHardware: false,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        mixer3.bindEngine(engine3)
        XCTAssertNil(mixer3.preferredTrack)
    }

    // MARK: - 13. Round D Audio & Downloads Regression Tests (RC-01, RC-02, RC-03, RC-06)

    @MainActor
    func testRC01AmbientColdRelaunchHydrationResumesWithPrimaryAndNeverSquaresVolume() throws {
        let dir = try makeTempDir(prefix: "rc01_ambient_hydrate")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)
        try engine.setPreference(
            key: AmbientSoundsMixer.preferenceKey,
            value: #"{"currentSound":"forest","volume":0.9,"pauseWithMain":true}"#,
            updatedAtMs: 1_700_000_000_000
        )

        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        mixer.bindEngine(engine)

        // @ai-start
        // The sound is remembered but off until the user turns it on, also while a recitation plays.
        XCTAssertEqual(mixer.preferredTrack, .forest)
        XCTAssertEqual(mixer.masterVolume, 0.9, accuracy: 0.001)
        mixer.syncWithPrimaryPlayback(isPrimaryPlaying: true)
        XCTAssertEqual(mixer.activeTracks, [])
        XCTAssertFalse(mixer.isMasterEnabled)
        XCTAssertFalse(mixer.isAudible, "RC-01: Hardware must remain silent after a relaunch")
        XCTAssertEqual(mixer.effectiveGain(for: .forest), 0, accuracy: 0.0001)

        // Turning it on starts Forest at exact 0.9 gain (NOT 0.81!) and mirrors to Rust.
        mixer.setMasterEnabled(true)
        XCTAssertTrue(mixer.isAudible, "RC-01: Turning ambient sound on must start the remembered Forest")
        XCTAssertEqual(mixer.channel(for: .forest).volume, 1.0, accuracy: 0.001)
        // @ai-end
        XCTAssertEqual(
            mixer.effectiveGain(for: .forest),
            0.9,
            accuracy: 0.001,
            "RC-01: Effective gain must equal masterVolume (0.9), NOT squared (0.81)"
        )
        let rustSnap = try engine.audioUnifiedSnapshotM4()
        let forestTrack = rustSnap.ambientMixer.tracks.first { $0.soundId == .forest }
        XCTAssertEqual(forestTrack?.enabled, true)
        XCTAssertEqual(forestTrack?.playing, true)
        XCTAssertEqual(forestTrack?.volume ?? 0, 0.9, accuracy: 0.01)

        // Single-track selection + master volume change also keeps channel volume at 1.0 (zero squaring).
        mixer.selectSingleTrack(.rain)
        mixer.setMasterVolume(0.75)
        XCTAssertEqual(mixer.channel(for: .rain).volume, 1.0, accuracy: 0.001)
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0.75, accuracy: 0.001)
    }
}
