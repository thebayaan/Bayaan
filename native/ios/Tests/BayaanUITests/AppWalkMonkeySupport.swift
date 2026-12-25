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
/// `scripts/walk-ios.sh` repeats it. Except where something has to play, the Mac's network is off, so that
/// a tap on "Download" fetches nothing.
@MainActor
class AppWalkMonkeyCase: AppWalkCase {
    private static let seconds: TimeInterval = 200
    private var random = SeededNumbers(seed: 0)
    private var isOffline = false

    override func endFlow() {
        super.endFlow()
        if isOffline { _ = askScript("network-on") }
        isOffline = false
        XCUIDevice.shared.orientation = .portrait
        XCUIDevice.shared.appearance = .light
    }

    func press(_ name: String, _ arguments: [String], online: Bool = false, turning: Bool = false) {
        flow = "monkey-\(name)"
        executionTimeAllowance = 600
        let seed = UInt64(ProcessInfo.processInfo.environment["BAYAAN_WALK_SEED"] ?? "") ?? 1
        random = SeededNumbers(seed: seed)
        print("Seed of \(name): \(seed)")
        if !online { isOffline = askScript("network-off") }
        launch(arguments)
        let skip = element("whats_new_onboarding_skip")
        if skip.waitForExistence(timeout: 5) { skip.tap() }

        var actions = 0
        let end = Date().addingTimeInterval(Self.seconds)
        while Date() < end {
            // A link can lead to Safari, and a share sheet to another app.
            if app.state != .runningForeground {
                app.activate()
                require(app.wait(for: .runningForeground, timeout: 30), "the app to come back to the front")
            }
            act(turning: turning)
            actions += 1
        }
        print("\(actions) actions in \(name)")
        shot("after-the-presses")
        app.activate()
        app.open(URL(string: "bayaan://home")!)
        see(element("home_scroll_view"), "Home after \(actions) random actions with seed \(seed)", timeout: 45)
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
        case 93..<95: XCUIDevice.shared.press(.home)
        case 95..<97: XCUIDevice.shared.appearance = Bool.random(using: &random) ? .dark : .light
        default:
            guard turning else { return point().tap() }
            let sides: [UIDeviceOrientation] = [.portrait, .landscapeLeft, .landscapeRight, .portraitUpsideDown]
            XCUIDevice.shared.orientation = sides.randomElement(using: &random) ?? .portrait
        }
    }
}
