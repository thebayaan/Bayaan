// @ai-generated
import XCTest

/// The iPad's pane, where a row did not follow the finger.
@MainActor
final class AppWalkLabPadUITests: AppWalkLabCase {
    func testA_QueueAsItIs() { tryQueue("") }
    func testB_QueueAsItIsLikeTheWalks() { tryQueue("", likeTheWalks: true) }
    func testC_QueueWithoutSwipe() { tryQueue("noswipe") }
    func testD_QueueWithoutPullDown() { tryQueue("nopull") }
}
