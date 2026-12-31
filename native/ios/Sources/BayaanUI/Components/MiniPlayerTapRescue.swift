import SwiftUI
#if os(iOS)
import OSLog
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Finds the taps that the mini player's buttons miss inside the system's tab accessory.
///
/// Soon after the accessory has got new content, iOS 26 sometimes never hands a tap on it to the SwiftUI button
/// there. The window still sees the tap. When no button has acted shortly after it, this acts in its place.
/// This view only marks the player's place. The recognizer stays on the window, because the system may build
/// the accessory anew while the finger is down.
struct MiniPlayerTapRescue: UIViewRepresentable {
    /// What a tap at this place does now, from 0 at the leading edge to the width of the player. Asked when the
    /// finger goes down, as the button on show promises it.
    let actionOfTap: (_ fromLeading: CGFloat, _ width: CGFloat) -> () -> Void
    let onSwipeUp: () -> Void

    fileprivate static let logger = Logger(subsystem: "com.bayaan.app", category: "MiniPlayer")
    fileprivate static var lastButtonAction = Date.distantPast
    fileprivate static var lastRescue = Date.distantPast

    /// Call first in a button's action. False when the rescue has just done the same for a button that was late.
    static func buttonMayAct() -> Bool {
        guard Date().timeIntervalSince(lastRescue) > 0.6 else {
            logger.notice("The mini player's button came after the rescue")
            return false
        }
        lastButtonAction = Date()
        logger.notice("The mini player's button acted")
        return true
    }

    func makeUIView(context _: Context) -> MiniPlayerPlaceView { MiniPlayerPlaceView() }

    func updateUIView(_ view: MiniPlayerPlaceView, context: Context) {
        view.isRightToLeft = context.environment.layoutDirection == .rightToLeft
        view.actionOfTap = actionOfTap
        view.onSwipeUp = onSwipeUp
    }
}

final class MiniPlayerPlaceView: UIView {
    var isRightToLeft = false
    var actionOfTap: ((CGFloat, CGFloat) -> () -> Void)?
    var onSwipeUp: (() -> Void)?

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
        MiniPlayerTapWatcher.of(window).places.add(self)
        #if DEBUG
        MiniPlayerActivationTest.runOnce(in: window)
        #endif
    }

    /// For the log: where this player is, and what hides it.
    func describe(in window: UIView) -> String {
        guard self.window != nil else { return "gone" }
        guard self.window === window else { return "in another window" }
        let frame = NSCoder.string(for: convert(bounds, to: window))
        var view: UIView? = self
        while let current = view {
            if current.isHidden || current.alpha < 0.01 {
                return "\(frame) hidden by \(type(of: current)), alpha \(current.alpha)"
            }
            view = current.superview
        }
        return frame
    }

    /// False for a player that the system keeps, hidden, for the bar's other form: a tab may lie there now.
    func isOnShow(in window: UIView?) -> Bool {
        guard let window, self.window === window else { return false }
        var view: UIView? = self
        while let current = view {
            if current.isHidden || current.alpha < 0.01 { return false }
            view = current.superview
        }
        return true
    }
}

private final class MiniPlayerTapWatcher: UITapGestureRecognizer, UIGestureRecognizerDelegate {
    /// All players of this window: the system makes one for each form of the accessory, and the newest is not
    /// always the one on show.
    let places = NSHashTable<MiniPlayerPlaceView>.weakObjects()

    private struct SeenTouch {
        let begin: Date
        let start: CGPoint
        let act: () -> Void
    }

    /// Longer than a button takes to act after the finger has left.
    private static let patience: Duration = .milliseconds(150)

    private var seen: SeenTouch?

    static func of(_ window: UIWindow) -> MiniPlayerTapWatcher {
        for case let watcher as MiniPlayerTapWatcher in window.gestureRecognizers ?? [] { return watcher }
        let watcher = MiniPlayerTapWatcher(target: nil, action: nil)
        watcher.addTarget(watcher, action: #selector(tapped))
        watcher.cancelsTouchesInView = false
        watcher.delaysTouchesEnded = false
        watcher.delegate = watcher
        window.addGestureRecognizer(watcher)
        MiniPlayerSwipeWatcher.add(to: window, besides: watcher)
        return watcher
    }

    /// UIKit also calls a short, quick swipe a tap. The mini player's swipe answers for that one.
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let start = seen?.start, let point = touches.first?.location(in: view) else { return }
        if hypot(point.x - start.x, point.y - start.y) >= MiniPlayerView.swipeDistance { seen = nil }
    }

    @objc private func tapped() {
        guard let touch = seen else { return }
        seen = nil
        Task { @MainActor in
            try? await Task.sleep(for: Self.patience)
            guard MiniPlayerTapRescue.lastButtonAction < touch.begin, !isCovered else { return }
            MiniPlayerTapRescue.logger.notice("The mini player missed a tap")
            MiniPlayerTapRescue.lastRescue = Date()
            touch.act()
        }
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(_: UIGestureRecognizer, shouldReceive received: UITouch) -> Bool {
        seen = nil
        // VoiceOver presses the buttons themselves, wherever their views are.
        guard !UIAccessibility.isVoiceOverRunning, !isCovered else { return false }
        let touchedPlace = places.allObjects.first {
            $0.isOnShow(in: view) && $0.bounds.contains(received.location(in: $0))
        }
        guard let place = touchedPlace, let action = place.actionOfTap else {
            noteTouchWithoutPlayer(received)
            return seeTouchOnEmptyBar(received)
        }
        let point = received.location(in: place)
        // A tab's button answers for itself.
        guard !(received.view is UIControl), isInTabs(received.view) else {
            let touched = received.view.map { String(describing: type(of: $0)) } ?? "nothing"
            MiniPlayerTapRescue.logger.notice("A touch over the mini player went to \(touched, privacy: .public)")
            return false
        }
        let width = place.bounds.width
        seen = SeenTouch(
            begin: Date(),
            start: received.location(in: view),
            act: action(place.isRightToLeft ? width - point.x : point.x, width)
        )
        return true
    }

    func gestureRecognizer(
        _: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer
    ) -> Bool {
        true
    }

    /// After a start iOS 26 shows the mini player without having its views in the window: the finger then lands
    /// on the bar's own empty container, and nothing of the player can answer. The container has its place.
    func emptyBar(under received: UITouch) -> (bar: UIView, player: MiniPlayerPlaceView)? {
        guard !UIAccessibility.isVoiceOverRunning, !isCovered,
              let window = view,
              !places.allObjects.contains(where: { $0.window != nil }),
              let player = places.allObjects.first(where: { $0.actionOfTap != nil }),
              let bar = received.view, !(bar is UIControl), isInTabs(bar),
              Self.isMiniPlayerBar(bar.convert(bar.bounds, to: window), in: window.bounds)
        else { return nil }
        var parent = bar.superview
        while let current = parent {
            // The tab bar's own views, and whatever a page shows.
            if current is UITabBar || current is UIScrollView { return nil }
            parent = current.superview
        }
        return (bar, player)
    }

    private func seeTouchOnEmptyBar(_ received: UITouch) -> Bool {
        guard let (bar, player) = emptyBar(under: received), let action = player.actionOfTap else { return false }
        let width = bar.bounds.width
        let x = received.location(in: bar).x
        seen = SeenTouch(
            begin: Date(),
            start: received.location(in: view),
            act: action(player.isRightToLeft ? width - x : x, width)
        )
        return true
    }

    /// The bar is a row at the bottom, as high as the player and nearly as wide as the window, or shorter
    /// between the shrunken tab and Search.
    static func isMiniPlayerBar(_ frame: CGRect, in window: CGRect) -> Bool {
        (40...64).contains(frame.height)
            && frame.width > 150 && frame.width < window.width
            && frame.minY > window.maxY - 160 && frame.maxY <= window.maxY
    }

    /// Says where the players are when a touch low in the tabs is on none of them, so that a lost tap explains
    /// itself. The tab bar's own taps are among these.
    private func noteTouchWithoutPlayer(_ received: UITouch) {
        guard let window = view, isInTabs(received.view) else { return }
        let point = received.location(in: window)
        guard point.y > window.bounds.maxY - 160 else { return }
        let players = places.allObjects.map { $0.describe(in: window) }
        var touched = [received.view.map { NSCoder.string(for: $0.convert($0.bounds, to: window)) } ?? "nothing"]
        var responder: UIResponder? = received.view
        while let current = responder, touched.count < 6 {
            touched.append(String(describing: type(of: current)))
            responder = current.next
        }
        MiniPlayerTapRescue.logger.notice(
            "No mini player at \(NSCoder.string(for: point), privacy: .public): \(players, privacy: .public), touched \(touched, privacy: .public)"
        )
    }

    /// A sheet, an alert or the reader is up, and not on its way out.
    var isCovered: Bool {
        guard let presented = (view as? UIWindow)?.rootViewController?.presentedViewController else { return false }
        return !presented.isBeingDismissed
    }

    /// A sheet, a menu or the full player over the tabs takes its own taps.
    private func isInTabs(_ touched: UIView?) -> Bool {
        var responder: UIResponder? = touched
        while let current = responder {
            if current is UITabBarController { return true }
            // What is presented leads back to the tabs behind it.
            if let controller = current as? UIViewController, controller.presentingViewController != nil { return false }
            responder = current.next
        }
        return false
    }
}

/// Opens the player for a swipe up on the bar while its views are gone. It does not follow the finger: more than
/// 20 points up are enough, as for a mini player that cannot be followed.
///
/// It reads the touch itself and never recognizes anything, so that no recognizer of the bar can take the swipe
/// from it. What the swipe does is asked as the finger goes down, as for a tap: the player's view may be gone
/// before the finger leaves.
private final class MiniPlayerSwipeWatcher: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private weak var taps: MiniPlayerTapWatcher?
    private var swipe: (start: CGPoint, open: () -> Void)?

    static func add(to window: UIWindow, besides taps: MiniPlayerTapWatcher) {
        let watcher = MiniPlayerSwipeWatcher(target: nil, action: nil)
        watcher.taps = taps
        watcher.cancelsTouchesInView = false
        watcher.delaysTouchesEnded = false
        watcher.delegate = watcher
        window.addGestureRecognizer(watcher)
    }

    override func canBePrevented(by _: UIGestureRecognizer) -> Bool { false }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        follow(touches)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        // On a busy phone a quick flick may show how far it went only as the finger leaves.
        follow(touches)
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        if swipe != nil { MiniPlayerTapRescue.logger.notice("The mini player's bar lost a touch to iOS") }
        swipe = nil
        state = .failed
    }

    private func follow(_ touches: Set<UITouch>) {
        guard let swipe, let point = touches.first?.location(in: view) else { return }
        let up = swipe.start.y - point.y, aside = abs(point.x - swipe.start.x)
        guard max(abs(up), aside) >= MiniPlayerView.swipeDistance else { return }
        // A finger that goes another way first is not swiping up, whatever it does later.
        guard up > aside else {
            self.swipe = nil
            return
        }
        guard up > 20 else { return }
        self.swipe = nil
        guard taps?.isCovered == false else { return }
        MiniPlayerTapRescue.logger.notice("The mini player missed a swipe")
        swipe.open()
    }

    func gestureRecognizer(_: UIGestureRecognizer, shouldReceive received: UITouch) -> Bool {
        swipe = nil
        guard let open = taps?.emptyBar(under: received)?.player.onSwipeUp else { return false }
        swipe = (received.location(in: view), open)
        return true
    }

    func gestureRecognizer(
        _: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

#if DEBUG
/// Activates Play in the mini player as VoiceOver does, by its accessibility element and without a touch, some
/// seconds after a start. A UI test can only touch.
@MainActor
enum MiniPlayerActivationTest {
    private static var hasRun = false

    static func runOnce(in window: UIWindow) {
        guard !hasRun, ProcessInfo.processInfo.arguments.contains("-BayaanActivateMiniPlayer") else { return }
        hasRun = true
        Task { [weak window] in
            try? await Task.sleep(for: .seconds(5))
            guard let window else { return }
            let places = MiniPlayerTapWatcher.of(window).places.allObjects.map { $0.describe(in: window) }
            var left = 20_000
            let button = element("mini_player_play_pause_button", in: window, &left)
            let result = button.map { "found, activated: \($0.accessibilityActivate())" } ?? "not found"
            MiniPlayerTapRescue.logger.notice(
                "Activation without a touch: \(result, privacy: .public), players \(places, privacy: .public)"
            )
        }
    }

    private static func element(_ identifier: String, in parent: NSObject, _ left: inout Int) -> NSObject? {
        left -= 1
        guard left > 0 else { return nil }
        // SwiftUI's elements have the property without saying so.
        let name = NSSelectorFromString("accessibilityIdentifier")
        if parent.responds(to: name), parent.perform(name)?.takeUnretainedValue() as? String == identifier { return parent }
        var children = (parent.accessibilityElements ?? []).compactMap { $0 as? NSObject }
        if children.isEmpty {
            let count = parent.accessibilityElementCount()
            if count != NSNotFound, count > 0 {
                children = (0..<count).compactMap { parent.accessibilityElement(at: $0) as? NSObject }
            }
        }
        if let view = parent as? UIView { children += view.subviews }
        for child in children {
            if let found = element(identifier, in: child, &left) { return found }
        }
        return nil
    }
}
#endif
#endif
