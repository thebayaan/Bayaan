// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import XCTest

@MainActor
private final class PageTurnSilentBackend: AudioExecutionBackend {
    func execute(effect: BayaanCoreModels.AudioEffect) {}
    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}

/// A turn slides to the neighbouring page (`navigateToPageAnimated`); a jump or a swipe does not.
final class AnimatedPageTurnRegressionTests: XCTestCase {
    @MainActor
    private func makeReader() throws -> (store: MushafReaderStore, player: BayaanAudioPlayer) {
        let engine = try UniFfiBayaanEngine.inMemory()
        let player = BayaanAudioPlayer(engine: engine, backend: PageTurnSilentBackend())
        let store = MushafReaderStore(engine: engine, player: player, initialPage: 1, deferInitialLoad: true)
        return (store, player)
    }

    @MainActor
    func testATurnIsTakenOnce() throws {
        let store = try makeReader().store
        store.turnToPage(2)
        XCTAssertEqual(store.currentPage, 2)
        XCTAssertTrue(store.takePageTurn())
        XCTAssertFalse(store.takePageTurn())
    }

    @MainActor
    func testAJumpOrASwipeIsNoTurn() throws {
        let store = try makeReader().store
        store.jumpToPage(9)
        XCTAssertFalse(store.takePageTurn())
        store.onPageSettled(10)
        XCTAssertFalse(store.takePageTurn())
    }

    @MainActor
    func testALaterPageChangeDropsATurnNoPagerShowed() throws {
        let store = try makeReader().store
        store.turnToPage(2)
        store.jumpToPage(3)
        XCTAssertFalse(store.takePageTurn())
        store.turnToPage(4)
        store.onPageSettled(5)
        XCTAssertFalse(store.takePageTurn())
    }

    @MainActor
    func testATurnToTheOpenPageIsNone() throws {
        let store = try makeReader().store
        store.turnToPage(1)
        XCTAssertFalse(store.takePageTurn())
    }

    @MainActor
    func testTheAudioFollowTurnsThePage() throws {
        let (store, player) = try makeReader()
        store.playMushafFromVerse(VerseKey(surah: 1, ayah: 1))
        player.audioBackendDidBecomeReady(durationMs: 45_000)
        store.autoPageTurnEnabled = true
        XCTAssertTrue(store.followActivePlayingVersePageIfNeeded(VerseKey(surah: 2, ayah: 1)))
        XCTAssertEqual(store.currentPage, 2)
        XCTAssertTrue(store.takePageTurn())
    }

    @MainActor
    func testOnlyATurnToTheNeighbourSlides() {
        func slides(
            turn: Bool = true,
            from: Int = 5,
            to: Int,
            onScreen: Bool = true,
            reduceMotion: Bool = false
        ) -> Bool {
            MushafPageTurn.slides(
                isTurn: turn,
                from: from,
                to: to,
                isOnScreen: onScreen,
                reduceMotion: reduceMotion
            )
        }
        XCTAssertTrue(slides(to: 6))
        XCTAssertTrue(slides(to: 4))
        XCTAssertFalse(slides(to: 7))
        XCTAssertFalse(slides(to: 50))
        XCTAssertFalse(slides(to: 5))
        XCTAssertFalse(slides(turn: false, to: 6))
        XCTAssertFalse(slides(to: 6, onScreen: false))
        XCTAssertFalse(slides(to: 6, reduceMotion: true))
    }
}
