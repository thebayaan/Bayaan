// @ai-generated
import XCTest

/// What only an iPad does again and again: turning, and the full player with its panes.
@MainActor
final class AppWalkMemoryPadUITests: AppWalkMemoryCase {
    func testA_TurningTheReader() {
        flow = "memory-pad-turns"
        start(page: 50)
        repeatAndMeasure("pad-turns", warmUp: 6, each: 6) { number in
            let orientation: UIDeviceOrientation = number.isMultiple(of: 2) ? .landscapeLeft : .portrait
            XCUIDevice.shared.orientation = orientation
            waitUntil(10) {
                let frame = app.windows.firstMatch.frame
                return (frame.width > frame.height) == orientation.isLandscape
            }
            waitUntil(1) { false }
        }
        XCUIDevice.shared.orientation = .portrait
        note(readerTitleText.contains("Page 50"), "pad-turns: the reader ended on '\(readerTitleText)'")
        report()
    }

    func testB_PlayerAndPanes() {
        flow = "memory-pad-player"
        openMishary()
        play(surah: 2)
        repeatAndMeasure("pad-player", warmUp: 6, each: 6) { _ in
            tap(smallPlayer, "the player in the sidebar")
            see(playPause, "the full player")
            for pane in ["queue", "reciters", "text"] { tap(element("tablet_pane_\(pane)"), "the pane \(pane)") }
            tap(element("player_close_button"), "the button that closes the player")
            require(waitUntil(10) { smallPlayer.isHittable }, "the full player to close")
        }
        openPlayer()
        requirePlaying("after all that")
        report()
    }
}
