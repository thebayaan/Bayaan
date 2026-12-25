// @ai-generated
import UIKit
import XCTest

/// Questions that need a build of their own: `scripts/walk-ios.sh` signs the app for this class, so that it
/// shares its folder with the extensions, as an installed app does.
@MainActor
final class AppWalkLabUITests: AppWalkCase {
    // MARK: - Dragging a row of the queue

    private var queueRows: XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier MATCHES 'queue_row_[0-9]+'"))
    }

    private func titles() -> [String] {
        queueRows.allElementsBoundByIndex.prefix(4).map { $0.label.components(separatedBy: ", ").first ?? $0.label }
    }

    /// Drags the second row above the first, from its middle and then from its end, where the handle is.
    private func tryQueue(_ name: String) {
        flow = "lab-\(name.isEmpty ? "asitis" : name)"
        environment = ["BAYAAN_QUEUE_LAB": name]
        openMishary()
        showShortSurahs()
        play(surah: 114)
        openPlayer()
        tap(playPause, "Pause")
        tap(element("player_queue_button"), "Queue in the player")
        require(waitUntil(15) { queueRows.count >= 2 }, "rows up next")
        waitForStillScreen()
        let screen = app.windows.firstMatch
        var answers: [String] = []
        for (place, x) in [("middle", CGFloat(0.45)), ("handle", 0.93)] {
            let before = titles()
            let from = queueRows.element(boundBy: 1).frame, to = queueRows.element(boundBy: 0).frame
            func point(_ y: CGFloat) -> XCUICoordinate {
                screen.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y / screen.frame.height))
            }
            point(from.midY).press(
                forDuration: 1.2, thenDragTo: point(to.minY + 6), withVelocity: .slow, thenHoldForDuration: 0.8
            )
            waitUntil(3) { titles() != before }
            let after = titles()
            answers.append("\(place) \(after == before ? "NOT MOVED" : after.first == before[1] ? "moved" : "moved elsewhere \(after)")")
            shot(place)
        }
        if name == "edit" {
            let more = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'queue_row_more_'")).firstMatch
            more.tap()
            answers.append("menu \(menuOption("Play Next").waitForExistence(timeout: 5) ? "opens" : "DOES NOT OPEN")")
        }
        print("by hand: queue lab, \(name.isEmpty ? "as it is" : name): \(answers.joined(separator: ", "))")
    }

    func testA_QueueAsItIs() { tryQueue("") }
    func testB_QueueOfPlainRows() { tryQueue("plain") }
    func testC_QueueWithoutSwipe() { tryQueue("noswipe") }
    func testD_QueueWithoutPullDown() { tryQueue("nopull") }
    func testE_QueueInEditMode() { tryQueue("edit") }

    // MARK: - Widgets

    /// The file that the widgets read, after the app was swiped away in the app switcher while it played.
    func testS_WidgetsAfterSwipingTheAppAway() throws {
        flow = "ms"
        func nowPlaying() -> [String: Any]? {
            let text = scriptAnswer("widget-snapshot") ?? ""
            let root = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
            return root?["nowPlaying"] as? [String: Any]
        }
        openMishary()
        play(surah: 2)
        guard waitUntil(20, { nowPlaying()?["isPlaying"] as? Bool == true }) else {
            print("by hand: no file for the widgets in the simulator; swipe the app away while it plays, and "
                + "the Continue Listening widget has to show Play")
            throw XCTSkip("The app wrote nothing for its widgets")
        }
        waitUntil(15) { false }

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func point(_ height: CGFloat) -> XCUICoordinate {
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: height))
        }
        point(0.999).press(forDuration: 0.05, thenDragTo: point(0.6), withVelocity: .slow, thenHoldForDuration: 1.5)
        waitUntil(2) { false }
        shot("app-switcher")
        point(0.5).press(forDuration: 0.05, thenDragTo: point(0.02), withVelocity: .fast, thenHoldForDuration: 0)
        require(waitUntil(15) { app.state == .notRunning }, "the app to end after the swipe")

        let last = nowPlaying()
        note(last?["isPlaying"] as? Bool == false, "the widgets still show a surah that plays: \(String(describing: last))")
        let position = (last?["positionSec"] as? NSNumber)?.intValue ?? 0
        note(position >= 14, "the widgets show \(position) s, not where the surah was")
        launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"])
        require(waitUntil(30) { smallPlayerButton.exists }, "the mini player after the next start")
        note(smallPlayerButton.label == "Play", "after the next start the mini player says \(smallPlayerButton.label)")
        shot("next-start")
        report()
    }

    // MARK: - Two files from the Files app

    func testU_TwoFilesSharedIntoTheApp() throws {
        flow = "mu"
        launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"])
        see(element("home_scroll_view"), "Home", timeout: 30)
        // So that the share starts the app, whose Collection tab nobody has opened then.
        app.terminate()

        let files = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
        files.launch()
        func named(_ name: String) -> XCUIElement {
            files.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        }
        func press(_ names: String...) -> Bool {
            let match = files.buttons.matching(NSPredicate(format: "label IN %@ OR identifier IN %@", names, names)).firstMatch
            guard match.waitForExistence(timeout: 8), match.isHittable else { return false }
            match.tap()
            return true
        }
        if !named("walk-short").waitForExistence(timeout: 8) {
            _ = press("Browse")
            if !named("walk-short").waitForExistence(timeout: 5), named("On My iPhone").exists { named("On My iPhone").tap() }
        }
        guard named("walk-short").waitForExistence(timeout: 10) else { return try leaveFilesAlone(files, "the recordings") }
        if !press("Select") {
            guard press("More", "More options", "ellipsis"), press("Select") else {
                return try leaveFilesAlone(files, "Select")
            }
        }
        named("walk-short").tap()
        named("walk-long").tap()
        shot("two-selected")
        guard press("Share") else { return try leaveFilesAlone(files, "Share") }
        let bayaan = files.descendants(matching: .any).matching(
            NSPredicate(format: "label == 'Bayaan' AND elementType IN %@", [
                XCUIElement.ElementType.cell.rawValue, XCUIElement.ElementType.button.rawValue,
                XCUIElement.ElementType.icon.rawValue,
            ])
        ).firstMatch
        guard bayaan.waitForExistence(timeout: 15) else { return try leaveFilesAlone(files, "Bayaan in the share sheet") }
        shot("share-sheet")
        bayaan.tap()

        require(app.wait(for: .runningForeground, timeout: 30), "Bayaan to open after the share")
        for name in ["walk-short", "walk-long"] {
            see(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch, "\(name) in Uploads", timeout: 30)
        }
        waitForStillScreen()
        shot("uploads")
        tap(button("Back"), "Back on Uploads")
        see(element("collection_root_screen"), "Collection's first page after Back")
        shot("collection")
    }

    /// What the simulator's Files app does not offer is for a person to try.
    private func leaveFilesAlone(_ files: XCUIApplication, _ missing: String) throws {
        shot("files-without-\(missing.replacingOccurrences(of: " ", with: "-"))")
        files.terminate()
        print("by hand: the Files app of the simulator did not show \(missing); share two recordings into Bayaan while "
            + "it is closed, see both in Uploads, and go Back to Collection")
        throw XCTSkip("The Files app did not show \(missing)")
    }
}
