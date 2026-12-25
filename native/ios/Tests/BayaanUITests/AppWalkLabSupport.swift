// @ai-generated
import UIKit
import XCTest

@MainActor
class AppWalkLabCase: AppWalkCase {
    // MARK: - Dragging a row of the queue

    private var queueRows: XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier MATCHES 'queue_row_[0-9]+'"))
    }

    private func titles() -> [String] {
        queueRows.allElementsBoundByIndex.prefix(4).map { $0.label.components(separatedBy: ", ").first ?? $0.label }
    }

    /// Drags the second row above the first, from its middle and then from its end, where the handle is.
    ///
    /// `likeTheWalks` drags as the walks do, by the row's own button.
    func tryQueue(_ name: String, likeTheWalks: Bool = false) {
        flow = "lab-\(name.isEmpty ? "asitis" : name)\(likeTheWalks ? "-walks" : "")"
        environment = ["BAYAAN_QUEUE_LAB": name]
        openMishary()
        showShortSurahs()
        play(surah: 114)
        waitForStillScreen()
        openPlayer()
        tap(playPause, "Pause")
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        tap(element(isPad ? "tablet_pane_queue" : "player_queue_button"), "the queue")
        require(waitUntil(15) { queueRows.count >= 2 }, "rows up next")
        waitForStillScreen()
        let screen = app.windows.firstMatch
        var answers: [String] = []
        let handle = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Reorder'")).firstMatch
        for place in ["middle", "handle"] {
            let before = titles()
            let from = queueRows.element(boundBy: 1).frame, to = queueRows.element(boundBy: 0).frame
            let x = place == "handle" && handle.exists ? handle.frame.midX : from.midX
            func point(_ y: CGFloat) -> XCUICoordinate {
                screen.coordinate(withNormalizedOffset: CGVector(dx: x / screen.frame.width, dy: y / screen.frame.height))
            }
            if likeTheWalks, place == "middle" {
                dragToTopOfQueue(row: 1)
            } else {
                point(from.midY).press(
                    forDuration: 1.2, thenDragTo: point(to.minY + 6), withVelocity: .slow, thenHoldForDuration: 0.8
                )
            }
            waitUntil(3) { titles() != before }
            let after = titles()
            answers.append("\(place) \(after == before ? "NOT MOVED" : after.first == before[1] ? "moved" : "moved elsewhere \(after)")")
            shot(place)
        }
        print("by hand: queue lab, \(isPad ? "iPad" : "iPhone") \(name.isEmpty ? "as it is" : name)\(likeTheWalks ? ", dragged like the walks" : ""): \(answers.joined(separator: ", "))")
    }
}
