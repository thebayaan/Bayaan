// @ai-generated
import XCTest

/// What only an iPad does again and again: turning, and the full player with its panes.
@MainActor
final class AppWalkMemoryPadUITests: AppWalkMemoryCase {
    func testA_TurningTheReader() {
        flow = "memory-pad-turns"
        start(page: 50)
        var asked = 0
        var turned = 0
        repeatAndMeasure("pad-turns", warmUp: 6, each: 6) { number in
            let orientation: UIDeviceOrientation = number.isMultiple(of: 2) ? .landscapeLeft : .portrait
            XCUIDevice.shared.orientation = orientation
            asked += 1
            if waitUntil(20, {
                let frame = app.windows.firstMatch.frame
                return (frame.width > frame.height) == orientation.isLandscape
            }) { turned += 1 }
            waitUntil(1) { false }
        }
        XCUIDevice.shared.orientation = .portrait
        note(turned * 4 >= asked * 3, "pad-turns: the window turned only \(turned) of \(asked) times")
        note(readerTitleText.contains("Page 50"), "pad-turns: the reader ended on '\(readerTitleText)'")
        report()
    }

    func testB_PlayerAndPanes() {
        flow = "memory-pad-player"
        openMishary()
        play(surah: 2)
        repeatAndMeasure("pad-player", warmUp: 6, each: 6) { _ in
            tap(smallPlayer, "the player in the sidebar")
            // The closed player stays in the window with its controls listed, so `exists` says nothing.
            if !waitUntil(15, { isFullPlayerOnShow }), smallPlayer.isHittable {
                print("TAP LOST: the player in the sidebar")
                smallPlayer.tap()
            }
            require(waitUntil(30) { isFullPlayerOnShow }, "the full player")
            for pane in ["queue", "reciters", "text"] { tap(element("tablet_pane_\(pane)"), "the pane \(pane)") }
            tap(element("player_close_button"), "the button that closes the player")
            require(waitUntil(10) { smallPlayer.isHittable }, "the full player to close")
        }
        openPlayer()
        requirePlaying("after all that")
        report()
    }
}
