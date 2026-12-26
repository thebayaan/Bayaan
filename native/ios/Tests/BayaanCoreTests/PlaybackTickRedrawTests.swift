// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import Observation
import XCTest

@MainActor
private final class TickBackend: AudioExecutionBackend {
    func execute(effect _: AudioEffect) {}
    func configureRemoteCommands(handler _: @escaping @MainActor (PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}

/// How often views are made again while a surah plays and nobody touches anything.
@MainActor
final class PlaybackTickRedrawTests: XCTestCase {
    private final class Flag: @unchecked Sendable {
        var isRaised = false
    }

    private func makePlayer() throws -> BayaanAudioPlayer {
        let suite = "com.bayaan.tests.ticks.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let player = BayaanAudioPlayer(
            engine: try UniFfiBayaanEngine.inMemory(),
            backend: TickBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
            audioSessionCoordinator: coordinator,
            documentsDirectory: FileManager.default.temporaryDirectory,
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.ticks"
        )
        let track = AudioTrack(
            id: "t1",
            source: .main,
            title: "Al-Baqarah",
            subtitle: "Hafs",
            artist: "Reciter",
            url: "https://example.com/2.mp3",
            durationMs: 600_000,
            surah: 2,
            ayah: 1,
            reciterId: "rec",
            rewayahId: "rw-hafs"
        )
        player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
        player.audioBackendDidBecomeReady(durationMs: 600_000)
        player.audioBackendDidUpdatePosition(ms: 1_000, durationMs: 600_000)
        return player
    }

    /// Plays `seconds` at the player's twenty ticks a second and counts the ticks after which a view that
    /// reads `values` would be made again.
    private func redraws(
        of player: BayaanAudioPlayer,
        seconds: UInt64,
        reading values: (BayaanAudioPlayer) -> Void
    ) -> Int {
        var count = 0
        var flag = Flag()
        func observe() {
            let current = Flag()
            flag = current
            withObservationTracking { values(player) } onChange: { current.isRaised = true }
        }
        observe()
        for tick in 1 ... seconds * 20 {
            player.audioBackendDidUpdatePosition(ms: 1_000 + tick * 50, durationMs: 600_000)
            if flag.isRaised {
                count += 1
                observe()
            }
        }
        return count
    }

    /// What the root view, the tabs, the lists and the mini player read.
    private func readWhatScreensRead(_ player: BayaanAudioPlayer) {
        _ = player.playbackState
        _ = player.currentTrackSummary
        _ = player.mainPlayerTrack
        _ = player.currentPlaybackStatus
        _ = player.currentPlaybackRate
        _ = player.currentRepeatMode
        _ = player.currentQueueIndex
        _ = player.currentQueueLen
        _ = player.isActivelyPlaying
        _ = player.isMainPlayerActive
        _ = player.activeChannel
        _ = player.mushafState
        _ = player.adhkarSession
        _ = player.queueTracks
        _ = player.isShuffled
        _ = player.isBuffering
        _ = player.showBufferingSpinner
        _ = player.lovedTrackIDs
        _ = player.capabilities
        _ = player.sleepTimerDisplayMinutes
        _ = player.activeNotice
        _ = player.effectiveDurationMs
        _ = player.progress
    }

    func testAMinuteOfPlayingRedrawsNoScreen() throws {
        let player = try makePlayer()
        XCTAssertEqual(player.currentPlaybackStatus, .playing)
        XCTAssertEqual(redraws(of: player, seconds: 60, reading: readWhatScreensRead), 0)
        XCTAssertEqual(player.playbackState.positionMs, 61_000, "The position itself went on")
    }

    /// The Quran text of the full player follows the verse, so it changes with the verse and not with the clock.
    func testTheTextOfThePlayerChangesOncePerVerse() throws {
        let player = try makePlayer()
        player.setTimestamps((0 ..< 6).map { index in
            AyahTimestamp(
                surahNumber: 2,
                ayahNumber: UInt16(index + 1),
                timestampFromMs: UInt64(index) * 10_000,
                timestampToMs: UInt64(index + 1) * 10_000
            )
        })
        player.audioBackendDidUpdatePosition(ms: 1_000, durationMs: 600_000)
        XCTAssertEqual(player.currentAyahTimestamp?.ayahNumber, 1)
        let changes = redraws(of: player, seconds: 50) { player in
            _ = player.activeVerseKey
            _ = player.currentMappedAyah
            _ = player.isInBasmalaIntro
            _ = player.currentWordSegment
        }
        XCTAssertEqual(player.currentAyahTimestamp?.ayahNumber, 6)
        XCTAssertEqual(changes, 5)
    }
}
