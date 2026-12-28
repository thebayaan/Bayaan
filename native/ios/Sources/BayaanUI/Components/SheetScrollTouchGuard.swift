import SwiftUI
#if os(iOS)
import os
import UIKit
import UIKit.UIGestureRecognizerSubclass

// TEMPORARY: the guard with log lines, to see why a run fails. Do not commit.

private let guardLog = Logger(subsystem: "com.bayaan.app", category: "DisplayLinks")

private func say(_ line: String) {
    guardLog.notice("TEMP \(line, privacy: .public)")
}

@MainActor private func stateName(_ state: UIGestureRecognizer.State) -> String {
    switch state {
    case .possible: "possible"
    case .began: "began"
    case .changed: "changed"
    case .ended: "ended"
    case .cancelled: "cancelled"
    case .failed: "failed"
    @unknown default: "unknown"
    }
}

/// One line for one recognizer: class, address, state, the two flags, its view and the framework it comes from.
@MainActor private func line(_ recognizer: UIGestureRecognizer) -> String {
    let kind = String(reflecting: type(of: recognizer))
    let address = String(describing: Unmanaged.passUnretained(recognizer).toOpaque())
    let host = recognizer.view.map { String(describing: type(of: $0)).prefix(60) } ?? "nil"
    let framework = Bundle(for: type(of: recognizer)).bundleURL.lastPathComponent
    return "\(kind.prefix(120)) \(address) state=\(stateName(recognizer.state)) enabled=\(recognizer.isEnabled)"
        + " cancelsTouchesInView=\(recognizer.cancelsTouchesInView) view=\(host) from=\(framework)"
        + " name=\(recognizer.name ?? "-")"
}

@MainActor private func list(_ title: String, _ recognizers: [UIGestureRecognizer]) {
    say("\(title): \(recognizers.count)")
    for (index, recognizer) in recognizers.enumerated() {
        say("  [\(index)] \(line(recognizer))")
    }
}

struct SheetScrollTouchGuard: UIViewRepresentable {
    func makeUIView(context _: Context) -> SheetScrollTouchGuardView { SheetScrollTouchGuardView() }
    func updateUIView(_: SheetScrollTouchGuardView, context _: Context) {}
}

final class SheetScrollTouchGuardView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let window else { return }
        SheetScrollTouchCanceller.install(on: window)
        SheetScrollTouchSpy.install(on: window)
    }
}

private final class SheetScrollTouchCanceller: UIGestureRecognizer, UIGestureRecognizerDelegate {
    /// A finger on a sheet. From iOS 18 SwiftUI's recognizers are on no view, so only the finger can name them.
    private weak var finger: UITouch?
    /// All that the touched sheet shows. The sheet's own recognizers lie above it.
    private weak var content: UIView?
    private var start = CGPoint.zero
    /// The way the finger set out, judged once: a thumb's sideways swipe often bends part way.
    private var setOutSideways: Bool?

    static func install(on window: UIWindow) {
        guard !(window.gestureRecognizers ?? []).contains(where: { $0 is SheetScrollTouchCanceller }) else { return }
        let canceller = SheetScrollTouchCanceller(target: nil, action: nil)
        canceller.delegate = canceller
        window.addGestureRecognizer(canceller)
        say("guard installed, \(ProcessInfo.processInfo.operatingSystemVersionString)")
    }

    /// Called at each step of a UIKit pan itself. While a pan of our own watched beside them instead, a swipe over
    /// a row still chose it now and then on iOS 18.
    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        guard pan.state == .began || pan.state == .changed, let finger else {
            if pan.state == .began { say("pan began, nothing to cancel (done already, or no finger): \(line(pan))") }
            return
        }
        let point = pan.location(in: nil)
        let travel = CGSize(width: point.x - start.x, height: point.y - start.y)
        // A finger that stops a moving list begins its pan at once, before it has gone any way or direction.
        let far = hypot(travel.width, travel.height) >= 10
        let sideways = setOutSideways ?? ReciterTabs.isSideways(travel)
        if far { setOutSideways = sideways }
        // A finger that set out sideways is a scroll only once it has clearly turned up or down.
        let turned = abs(travel.height) > max(abs(travel.width), ReciterTabs.minimumDrag)
        let upAndDown = movesOnlyUpAndDown(pan)
        say("pan step dx=\(Int(travel.width)) dy=\(Int(travel.height)) far=\(far) setOutSideways=\(sideways)"
            + " turned=\(turned) upAndDown=\(upAndDown): \(line(pan))")
        guard far, !(sideways && !turned && upAndDown) else { return }
        list("at cancel, recognizers of the finger", finger.gestureRecognizers ?? [])
        // SwiftUI presses through recognizers, which `cancelsTouchesInView` does not reach. Turning one off and
        // on again is UIKit's way to cancel it in the middle of a touch.
        for recognizer in finger.gestureRecognizers ?? [] where recognizer.isEnabled && Self.isSwiftUI(recognizer) {
            let before = stateName(recognizer.state)
            recognizer.isEnabled = false
            let off = stateName(recognizer.state)
            recognizer.isEnabled = true
            say("CANCEL was=\(before) off=\(off) now=\(stateName(recognizer.state)): \(line(recognizer))")
        }
        self.finger = nil
    }

    /// The page's scrolling and the pull on the sheet. A sideways finger moves these a little as well, and still
    /// belongs to a sideways swipe of SwiftUI's, such as the one between a reciter's rewayat.
    private func movesOnlyUpAndDown(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let moving = recognizer.view else { return false }
        if let content, !moving.isDescendant(of: content) { return true }
        guard let scrollView = moving as? UIScrollView, scrollView.panGestureRecognizer === recognizer else { return false }
        return scrollView.contentSize.width <= scrollView.bounds.width
    }

    private static let uiKit = Bundle(for: UIGestureRecognizer.self)

    /// Buttons and SwiftUI's own gestures, not the scroll views it makes: all that is not UIKit's, whatever its
    /// class is called. Those on the window are the app's own watchers.
    static func isSwiftUI(_ recognizer: UIGestureRecognizer) -> Bool {
        Bundle(for: type(of: recognizer)) != uiKit && !(recognizer.view is UIWindow)
    }

    // MARK: - UIGestureRecognizerDelegate

    /// Asked about every new touch before any recognizer gets it. The answer is no: this one only listens
    /// to the others.
    func gestureRecognizer(_: UIGestureRecognizer, shouldReceive received: UITouch) -> Bool {
        finger = nil
        setOutSideways = nil
        let touched = received.view.map { String(describing: type(of: $0)).prefix(120) } ?? "nil"
        let at = received.location(in: nil)
        guard let view = received.view, let controller = Self.sheet(around: view) else {
            say("touch \(touched) x=\(Int(at.x)) y=\(Int(at.y)) sheet=false")
            return false
        }
        say("touch \(touched) x=\(Int(at.x)) y=\(Int(at.y)) sheet=true")
        finger = received
        content = controller.view
        start = received.location(in: nil)
        for (depth, above) in sequence(first: view, next: \.superview).enumerated() {
            say("  view \(depth): \(String(describing: type(of: above)).prefix(160))")
        }
        let around = sequence(first: view, next: \.superview)
            .filter { !($0 is UIWindow) }
            .flatMap { $0.gestureRecognizers ?? [] }
        list("recognizers on the views", around)
        list("recognizers of the finger, before delivery", received.gestureRecognizers ?? [])
        for case let pan as UIPanGestureRecognizer in around where !Self.isSwiftUI(pan) {
            pan.removeTarget(self, action: #selector(panned))
            pan.addTarget(self, action: #selector(panned))
            say("watching pan \(line(pan))")
        }
        return false
    }

    static func sheet(around view: UIView) -> UIViewController? {
        var responder: UIResponder? = view
        while let current = responder, !(current is UIViewController) { responder = current.next }
        var controller = responder as? UIViewController
        while let parent = controller?.parent { controller = parent }
        guard let controller, controller.presentingViewController != nil,
              controller.presentationController is UISheetPresentationController
        else { return nil }
        return controller
    }
}

/// Only for the log: receives the touches on a sheet, to say which recognizers got them and which of SwiftUI's
/// fired. A recognizer of SwiftUI's that reaches "ended" after a swipe is the one that pressed.
private final class SheetScrollTouchSpy: UIGestureRecognizer, UIGestureRecognizerDelegate {
    static func install(on window: UIWindow) {
        guard !(window.gestureRecognizers ?? []).contains(where: { $0 is SheetScrollTouchSpy }) else { return }
        let spy = SheetScrollTouchSpy(target: nil, action: nil)
        spy.delegate = spy
        spy.cancelsTouchesInView = false
        spy.delaysTouchesBegan = false
        spy.delaysTouchesEnded = false
        window.addGestureRecognizer(spy)
    }

    override func canPrevent(_: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by _: UIGestureRecognizer) -> Bool { false }

    func gestureRecognizer(_: UIGestureRecognizer, shouldReceive received: UITouch) -> Bool {
        guard let view = received.view else { return false }
        return SheetScrollTouchCanceller.sheet(around: view) != nil
    }

    @objc private func fired(_ recognizer: UIGestureRecognizer) {
        say("FIRED \(line(recognizer))")
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        for touch in touches {
            let all = touch.gestureRecognizers ?? []
            list("recognizers of the finger, at touch down", all)
            for recognizer in all where SheetScrollTouchCanceller.isSwiftUI(recognizer) {
                recognizer.removeTarget(self, action: #selector(fired))
                recognizer.addTarget(self, action: #selector(fired))
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        for touch in touches {
            list("finger up, recognizers", touch.gestureRecognizers ?? [])
        }
        state = .failed
    }

    /// The system took the touch away. A view's own `touchesCancelled` is not seen from here.
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        for touch in touches {
            list("touchesCancelled, recognizers", touch.gestureRecognizers ?? [])
        }
        state = .failed
    }
}
// TEMPORARY: says where every tap goes, to see why a tap on a switch changes nothing. Do not commit.
public enum TempTapWatch {
    @MainActor public static func start() {
        NotificationCenter.default.addObserver(
            TempTapWindows.shared, selector: #selector(TempTapWindows.shown),
            name: UIWindow.didBecomeVisibleNotification, object: nil
        )
    }

    static func note(_ line: String) { say(line) }
}

@MainActor private final class TempTapWindows: NSObject {
    static let shared = TempTapWindows()
    @objc func shown(_ note: Notification) {
        guard let window = note.object as? UIWindow,
              !(window.gestureRecognizers ?? []).contains(where: { $0 is TempTapRecognizer }) else { return }
        let watch = TempTapRecognizer(target: nil, action: nil)
        watch.delegate = watch
        watch.cancelsTouchesInView = false
        watch.delaysTouchesBegan = false
        watch.delaysTouchesEnded = false
        window.addGestureRecognizer(watch)
        say("tapwatch installed on \(type(of: window))")
    }
}

private final class TempTapRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    override func canPrevent(_: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by _: UIGestureRecognizer) -> Bool { false }

    func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        for touch in touches { report("down", touch) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        for touch in touches { report("up", touch) }
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        for touch in touches { report("cancelled", touch) }
        state = .failed
    }

    private func report(_ phase: String, _ touch: UITouch) {
        let point = touch.location(in: nil)
        var chain: [String] = []
        var found: UISwitch?
        var next = touch.view
        var depth = 0
        while let view = next, depth < 14 {
            if depth < 4 { chain.append(String(String(describing: type(of: view)).prefix(48))) }
            if let toggle = view as? UISwitch { found = toggle }
            next = view.superview
            depth += 1
        }
        let states = (touch.gestureRecognizers ?? [])
            .map { "\(String(describing: type(of: $0)).prefix(48)):\(stateName($0.state))" }
            .joined(separator: ",")
        say("tap \(phase) at \(Int(point.x)),\(Int(point.y)) t=\(Int(touch.timestamp * 1000)) "
            + "view=\(chain.joined(separator: " < ")) switchOn=\(found.map { String($0.isOn) } ?? "none") [\(states)]")
        if phase == "up", let toggle = found {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                say("tap after 1 s: switchOn=\(toggle.isOn) enabled=\(toggle.isEnabled)")
            }
        }
    }
}
#endif
