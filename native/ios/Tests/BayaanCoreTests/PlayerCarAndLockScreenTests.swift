import AVFoundation
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import MediaPlayer
import XCTest

final class PlayerCarAndLockScreenTests: XCTestCase {
    @MainActor
    func testM4LiveRust503LockScreenHandoverAdhkarCarModeAndPlaybackFailureDebounce() throws {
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

        var fakeClockMs: Int64 = 100_000
        player.clockMsProvider = { fakeClockMs }

        // 1. Main starts playing -> owns Lock Screen
        player.loadQueue(
            source: .main,
            tracks: [
                makeMainTrack(id: "m1", title: "Al-Fatihah", surah: 1),
                makeMainTrack(id: "m2", title: "Al-Baqarah", surah: 2),
            ],
            startIndex: 0,
            autoPlay: true
        )
        XCTAssertEqual(player.activeChannel, .main)
        XCTAssertEqual(player.lockScreen?.source, .main)

        // 2. Paused Mushaf cue MUST NOT steal lock screen from Main (#503 invariant 2)
        let pausedMushaf = BayaanCoreModels.AudioTrack(
            id: "mushaf-2",
            source: .mushaf,
            title: "Al-Baqarah 2:1",
            subtitle: "Alafasy",
            artist: "Alafasy",
            url: "https://cdn.thebayaan.com/audio/002.mp3",
            durationMs: 30_000,
            surah: 2,
            ayah: 1
        )
        player.loadQueue(source: .mushaf, tracks: [pausedMushaf], startIndex: 0, autoPlay: false)
        XCTAssertEqual(player.activeChannel, .main)
        XCTAssertEqual(player.lockScreen?.source, .main)

        // 3. Structured Adhkar Play-All session -> explicit Next/Prev controls & CarPlay suppression
        let d1 = BayaanCoreModels.AudioTrack(
            id: "d1", source: .adhkar, title: "Dhikr 1", subtitle: "Morning",
            artist: "Hisnul Muslim", url: "https://cdn.thebayaan.com/adhkar/1.mp3", durationMs: 10_000
        )
        let d2 = BayaanCoreModels.AudioTrack(
            id: "d2", source: .adhkar, title: "Dhikr 2", subtitle: "Morning",
            artist: "Hisnul Muslim", url: "https://cdn.thebayaan.com/adhkar/2.mp3", durationMs: 10_000
        )
        _ = try player.startAdhkarSession(
            categoryId: "morning-adhkar",
            categoryTitle: "Morning Adhkar",
            items: [
                AdhkarItemSpecModel(track: d1, repeatCount: 1),
                AdhkarItemSpecModel(track: d2, repeatCount: 1),
            ],
            startIndex: 0,
            autoPlay: true
        )
        XCTAssertEqual(player.activeChannel, .adhkar)
        XCTAssertEqual(player.adhkarTrackControls, TrackControlsModel(previous: false, next: true))
        XCTAssertEqual(backend.lastAdhkarTrackControls, TrackControlsModel(previous: false, next: true))

        // Lock screen Next advances Adhkar to item 2
        backend.remoteHandler?(.skipNext)
        XCTAssertEqual(player.adhkarTrackControls, TrackControlsModel(previous: true, next: false))

        // CarPlay mode suppresses Adhkar track controls so CarPlay owns MPRemoteCommandCenter
        player.setCarMode(true)
        XCTAssertTrue(player.carMode)
        XCTAssertNil(player.adhkarTrackControls)
        XCTAssertTrue(backend.lastCarMode)
        player.setCarMode(false)
        XCTAssertEqual(player.adhkarTrackControls, TrackControlsModel(previous: true, next: false))

        // 4. Adhkar -> Mushaf takeover MUST emit ZERO transient Main lock-screen flash (#503 invariant 1)
        backend.recordedEffects.removeAll()
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "hafs-1",
            reciterName: "Alafasy",
            serverUrl: "https://cdn.thebayaan.com/audio/hafs-1",
            surah: 112,
            startAyah: 1,
            reciterRewayahName: "Hafs",
            mushafRewayah: .hafs
        ))
        XCTAssertEqual(player.activeChannel, .mushaf)
        let flashedMainLockScreen = backend.recordedEffects.contains { effect in
            if case let .updateLockScreen(meta, _) = effect {
                return meta.source == .main && meta.title == "Al-Fatihah"
            }
            return false
        }
        XCTAssertFalse(flashedMainLockScreen, "#503 Invariant 1: Adhkar -> Mushaf must never flash Main on lock screen")

        // 5. Mushaf load failure cleanly restores Adhkar paused (#503 invariant 5)
        player.audioBackendDidEncounterError("network offline")
        XCTAssertEqual(player.activeChannel, .adhkar)
        XCTAssertEqual(player.playbackState.status, .paused)
        // @ai-start
        XCTAssertEqual(player.lastMushafErrorMessage, MushafPlaybackErrorCode.audioLoadFailed.rawValue)
        XCTAssertEqual(player.playbackFailureCounter, 0, "The reader words its own failure")

        // Debounce within 4000ms suppresses duplicate toast; > 4000ms emits next toast.
        // A paused player that fails has nothing to report, so ask for playback first.
        player.dispatch(.play)
        player.audioBackendDidEncounterError("network offline")
        XCTAssertEqual(player.playbackFailureCounter, 1)
        XCTAssertEqual(player.activeNotice?.kind, .playbackFailure)
        fakeClockMs += 1_500
        player.dispatch(.play)
        player.audioBackendDidEncounterError("second transient failure")
        XCTAssertEqual(player.playbackFailureCounter, 1, "Failures within 4000ms must be debounced")
        fakeClockMs += 4_500
        player.dispatch(.play)
        player.audioBackendDidEncounterError("persistent failure")
        XCTAssertEqual(player.playbackFailureCounter, 2, "Failures after 4000ms gap must surface cleanly")
        // @ai-end

        // 6. Clearing Main queue never clobbers active Adhkar lock screen
        player.clearQueue(source: .main)
        XCTAssertEqual(player.activeChannel, .adhkar)
    }

    @MainActor
    func testM4R4Major5CarPlayNextPrevCommandsNeverStayPermanentlyDisabledAfterPhoneStates() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let avBackend = AVFoundationAudioBackend(audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: avBackend,
            audioSessionCoordinator: coord
        )
        let center = MPRemoteCommandCenter.shared()

        // 1. Stopped phone state (`clearLockScreen`) disables phone next/prev commands
        let singleTrack = makeMainTrack(id: "cp-single", title: "Al-Fatihah", surah: 1)
        player.loadQueue(source: .main, tracks: [singleTrack], startIndex: 0, autoPlay: false)
        player.dispatch(.stop)
        XCTAssertFalse(center.nextTrackCommand.isEnabled)
        XCTAssertFalse(center.previousTrackCommand.isEnabled)

        // Connecting CarPlay after stopped state -> detaches backend targets (zero double-skip),
        // hides ±10s skip buttons, and re-enables Next/Prev for CarPlay!
        player.setCarMode(true)
        XCTAssertFalse(avBackend.ownsTrackCommands, "CarPlay must detach phone backend track command targets")
        XCTAssertFalse(center.skipForwardCommand.isEnabled)
        XCTAssertFalse(center.skipBackwardCommand.isEnabled)
        XCTAssertTrue(center.nextTrackCommand.isEnabled, "MAJOR-5: Cold CarPlay connect after stopped phone must enable nextTrackCommand")
        XCTAssertTrue(center.previousTrackCommand.isEnabled, "MAJOR-5: Cold CarPlay connect after stopped phone must enable previousTrackCommand")

        // 2. Disconnect CarPlay -> play a single-track surah on phone -> disables Next/Prev
        player.setCarMode(false)
        player.loadQueue(source: .main, tracks: [singleTrack], startIndex: 0, autoPlay: true)
        XCTAssertTrue(avBackend.ownsTrackCommands)
        XCTAssertFalse(center.nextTrackCommand.isEnabled)
        // @ai-start
        XCTAssertTrue(center.previousTrackCommand.isEnabled, "Previous restarts a single track")
        // @ai-end

        // Connect CarPlay, then start a 3-track Quran playlist at index 1 -> MUST enable Next/Prev!
        player.setCarMode(true)
        let tracks = [
            makeMainTrack(id: "cp-1", title: "Al-Fatihah", surah: 1),
            makeMainTrack(id: "cp-2", title: "Al-Baqarah", surah: 2),
            makeMainTrack(id: "cp-3", title: "Ali 'Imran", surah: 3),
        ]
        player.loadQueue(source: .main, tracks: tracks, startIndex: 1, autoPlay: true)
        XCTAssertFalse(avBackend.ownsTrackCommands, "CarPlay owns track command targets exclusively")
        XCTAssertFalse(center.skipForwardCommand.isEnabled, "CarPlay hides ±10s skip buttons")
        XCTAssertFalse(center.skipBackwardCommand.isEnabled, "CarPlay hides ±10s skip buttons")
        XCTAssertTrue(center.nextTrackCommand.isEnabled, "MAJOR-5: CarPlay 3-track playlist must enable nextTrackCommand")
        XCTAssertTrue(center.previousTrackCommand.isEnabled, "MAJOR-5: CarPlay 3-track playlist must enable previousTrackCommand")

        // 3. Disconnect CarPlay -> play single-dhikr on phone (disables Next/Prev & detaches targets)
        player.setCarMode(false)
        let dhikr1 = AdhkarItemSpecModel(
            track: BayaanCoreModels.AudioTrack(
                id: "cp-d1",
                source: .adhkar,
                title: "Dhikr 1",
                subtitle: "Morning Adhkar",
                artist: "Mishary",
                url: "https://cdn.thebayaan.com/adhkar/1.mp3",
                durationMs: 10_000
            ),
            repeatCount: 1
        )
        let dhikr2 = AdhkarItemSpecModel(
            track: BayaanCoreModels.AudioTrack(
                id: "cp-d2",
                source: .adhkar,
                title: "Dhikr 2",
                subtitle: "Morning Adhkar",
                artist: "Mishary",
                url: "https://cdn.thebayaan.com/adhkar/2.mp3",
                durationMs: 10_000
            ),
            repeatCount: 1
        )
        let dhikr3 = AdhkarItemSpecModel(
            track: BayaanCoreModels.AudioTrack(
                id: "cp-d3",
                source: .adhkar,
                title: "Dhikr 3",
                subtitle: "Morning Adhkar",
                artist: "Mishary",
                url: "https://cdn.thebayaan.com/adhkar/3.mp3",
                durationMs: 10_000
            ),
            repeatCount: 1
        )
        _ = try player.startAdhkarSession(
            categoryId: "morning-adhkar",
            categoryTitle: "Morning Adhkar",
            items: [dhikr1],
            startIndex: 0,
            autoPlay: true
        )
        XCTAssertFalse(center.nextTrackCommand.isEnabled)
        XCTAssertFalse(center.previousTrackCommand.isEnabled)

        // Connect CarPlay -> start 3-item Adhkar Play-All at index 1 -> MUST enable Next/Prev!
        player.setCarMode(true)
        _ = try player.startAdhkarSession(
            categoryId: "morning-adhkar",
            categoryTitle: "Morning Adhkar",
            items: [dhikr1, dhikr2, dhikr3],
            startIndex: 1,
            autoPlay: true
        )
        XCTAssertFalse(avBackend.ownsTrackCommands)
        XCTAssertTrue(center.nextTrackCommand.isEnabled, "MAJOR-5: CarPlay Adhkar Play-All must enable nextTrackCommand")
        XCTAssertTrue(center.previousTrackCommand.isEnabled, "MAJOR-5: CarPlay Adhkar Play-All must enable previousTrackCommand")

        // 4. Clean disconnect restores phone ownership & capabilities
        player.setCarMode(false)
        XCTAssertTrue(avBackend.ownsTrackCommands)
        XCTAssertTrue(center.nextTrackCommand.isEnabled)
        XCTAssertTrue(center.previousTrackCommand.isEnabled)
        player.dispatch(.stop)
    }
}
