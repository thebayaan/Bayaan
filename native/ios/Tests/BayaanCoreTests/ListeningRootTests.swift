// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class ListeningRootRecordingBackend: AudioExecutionBackend {
    var recordedEffects: [BayaanCoreModels.AudioEffect] = []

    func execute(effect: BayaanCoreModels.AudioEffect) {
        recordedEffects.append(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 { 0 }
}

final class ListeningRootTests: XCTestCase {
    private func track(
        id: String,
        source: BayaanCoreModels.AudioSourceKind,
        surah: UInt16? = nil
    ) -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: id,
            source: source,
            title: "Title",
            subtitle: "Subtitle",
            artist: "Artist",
            url: "https://example.com/\(surah ?? 0).mp3",
            durationMs: 90_000,
            surah: surah
        )
    }

    // MARK: - Mini player while a dhikr has the audio

    /// The root view shows the mini player while `mainPlayerTrack` is set, and activates Main before
    /// it opens the full player, which otherwise goes to the dhikr.
    @MainActor
    func testMiniPlayerStaysDuringADhikrAndOpensTheSurah() throws {
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = ListeningRootRecordingBackend()
        let player = BayaanAudioPlayer(
            engine: try UniFfiBayaanEngine.inMemory(),
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
            audioSessionCoordinator: coordinator
        )
        let surah = track(id: "root-main", source: .main, surah: 2)
        player.loadQueue(source: .main, tracks: [surah], autoPlay: true)
        _ = try player.startAdhkarSession(
            categoryId: "morning-adhkar",
            categoryTitle: "Morning Adhkar",
            items: [AdhkarItemSpecModel(track: track(id: "adhkar:1", source: .adhkar), repeatCount: 1)]
        )
        XCTAssertEqual(player.activeChannel, .adhkar)
        XCTAssertEqual(player.mainPlayerTrack?.id, surah.id)

        backend.recordedEffects.removeAll()
        player.activateMainPlayer()
        XCTAssertEqual(player.activeChannel, .main)
        XCTAssertEqual(player.currentTrackSummary?.id, surah.id)
        XCTAssertFalse(player.isActivelyPlaying, "Opening the player does not start the surah")
        XCTAssertFalse(backend.recordedEffects.contains { effect in
            if case .loadAndPlay = effect { return true }
            return false
        })
    }

    // MARK: - Swipe up on the mini player

    func testPlayerFollowsTheFingerOnASwipeUp() {
        func progress(_ translationY: CGFloat) -> CGFloat {
            BayaanRootView.miniPlayerSwipeProgress(translationY: translationY, openDistance: 800)
        }
        XCTAssertEqual(progress(0), 0)
        XCTAssertEqual(progress(-200), 0.25, accuracy: 0.0001)
        XCTAssertEqual(progress(-900), 1)
        XCTAssertEqual(progress(50), 0, "Back below where it started")
    }

    func testSwipeSettlesByItsProjectedVelocity() {
        func opens(_ translationY: CGFloat, _ velocityY: CGFloat) -> Bool {
            BayaanRootView.miniPlayerSwipeOpens(
                translationY: translationY,
                velocityY: velocityY,
                openDistance: 800
            )
        }
        XCTAssertTrue(opens(-500, 0))
        XCTAssertFalse(opens(-300, 0))
        XCTAssertTrue(opens(-100, -1_600), "A flick opens it early")
        XCTAssertFalse(opens(-500, 800), "Thrown back down")
        XCTAssertFalse(opens(0, 0), "A swipe the system cancels closes it")
    }
}
