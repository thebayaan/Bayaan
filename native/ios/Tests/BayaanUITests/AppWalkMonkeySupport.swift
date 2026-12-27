// @ai-generated
import UIKit
import XCTest

/// Random numbers that a seed repeats (SplitMix64).
struct SeededNumbers: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// Taps, swipes, presses, turns and leaves the app at random. XCTest reports a crash of the app by
/// itself. An app that hangs does not bring Home up at the end.
///
/// Every CI run uses other numbers. The log names the seed of each round, and `WALK_SEED` for
/// `scripts/walk-ios.sh` repeats it. The network stays on: without it for that long, GitHub loses the Mac.
@MainActor
class AppWalkMonkeyCase: AppWalkCase {
    private static let seconds: TimeInterval = 200
    private var random = SeededNumbers(seed: 0)

    override func endFlow() {
        super.endFlow()
        XCUIDevice.shared.orientation = .portrait
        XCUIDevice.shared.appearance = .light
    }

    func press(_ name: String, _ arguments: [String], turning: Bool = false) {
        flow = "monkey-\(name)"
        executionTimeAllowance = 600
        let seed = UInt64(ProcessInfo.processInfo.environment["BAYAAN_WALK_SEED"] ?? "") ?? 1
        random = SeededNumbers(seed: seed)
        print("Seed of \(name): \(seed)")
        launch(arguments)
        let skip = element("whats_new_onboarding_skip")
        if skip.waitForExistence(timeout: 5) { skip.tap() }

        var actions = 0
        let begin = Date()
        let end = Date().addingTimeInterval(Self.seconds)
        while Date() < end {
            // A link can lead to Safari, and a share sheet to another app.
            if app.state != .runningForeground {
                // `activate()` would start it anew, as if nothing had happened.
                require(app.state != .notRunning, "the app to live on after \(actions) actions with seed \(seed)")
                app.activate()
                require(app.wait(for: .runningForeground, timeout: 30), "the app to come back to the front")
            }
            let asked = Date()
            act(turning: turning)
            actions += 1
            if actions.isMultiple(of: 50) {
                print("by hand: \(actions) actions in \(flow) after \(Int(Date().timeIntervalSince(begin))) s")
            }
            let took = Int(Date().timeIntervalSince(asked))
            if took >= 20 { print("by hand: action \(actions) in \(name) took \(took) s with seed \(seed)") }
        }
        print("\(actions) actions in \(name)")
        shot("after-the-presses")
        require(app.state != .notRunning, "the app to live on after \(actions) actions with seed \(seed)")
        app.activate()
        for _ in 0..<3 {
            // Not `app.open`, which would start the app anew and hide one that hangs.
            openWhileRunning("bayaan://home")
            if element("home_scroll_view").waitForExistence(timeout: 15) { return }
            leaveSystemSheet()
        }
        see(element("home_scroll_view"), "Home after \(actions) random actions with seed \(seed)", timeout: 15)
    }

    /// A share sheet or file picker of the system stays above whatever a link opens.
    private func leaveSystemSheet() {
        shot("in-the-way")
        let names = ["Close", "Cancel", "Done", "OK", "header.closeButton", "إغلاق", "إلغاء", "تم", "حسنًا"]
        let button = app.buttons.matching(
            NSPredicate(format: "label IN %@ OR identifier IN %@", names, names)
        ).firstMatch
        if button.exists, button.isHittable {
            button.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        }
    }

    private func point(_ x: ClosedRange<Double> = 0.02...0.98, _ y: ClosedRange<Double> = 0.05...0.97) -> XCUICoordinate {
        app.coordinate(
            withNormalizedOffset: CGVector(dx: .random(in: x, using: &random), dy: .random(in: y, using: &random))
        )
    }

    private func act(turning: Bool) {
        switch Int.random(in: 0..<100, using: &random) {
        case 0..<62: point().tap()
        // Not from the top edge, which pulls down the notifications.
        case 62..<76: point(0.02...0.98, 0.14...0.93).press(forDuration: 0.02, thenDragTo: point())
        case 76..<82: point().press(forDuration: 0.9)
        case 82..<90: point(0.0...0.005, 0.14...0.9).press(forDuration: 0.02, thenDragTo: point(0.5...0.9))
        case 90..<93: point().doubleTap()
        case 93..<95:
            XCUIDevice.shared.press(.home)
            // Its state follows late, and a tap meant for the app would land on the phone's Home screen.
            _ = waitUntil(10) { app.state != .runningForeground }
        case 95..<97: XCUIDevice.shared.appearance = Bool.random(using: &random) ? .dark : .light
        default:
            guard turning else { return point().tap() }
            let sides: [UIDeviceOrientation] = [.portrait, .landscapeLeft, .landscapeRight, .portraitUpsideDown]
            XCUIDevice.shared.orientation = sides.randomElement(using: &random) ?? .portrait
        }
    }
}
