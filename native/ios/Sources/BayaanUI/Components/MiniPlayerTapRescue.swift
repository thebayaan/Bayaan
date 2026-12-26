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
    /// The tap's place, from 0 at the leading edge to the width of the player.
    let onMissedTap: (_ fromLeading: CGFloat, _ width: CGFloat) -> Void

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
        view.onMissedTap = onMissedTap
    }
}

final class MiniPlayerPlaceView: UIView {
    var isRightToLeft = false
    var onMissedTap: ((CGFloat, CGFloat) -> Void)?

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
        let fromLeading: CGFloat
        let width: CGFloat
        let act: (CGFloat, CGFloat) -> Void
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
            guard MiniPlayerTapRescue.lastButtonAction < touch.begin else { return }
            MiniPlayerTapRescue.logger.notice("The mini player missed a tap")
            MiniPlayerTapRescue.lastRescue = Date()
            touch.act(touch.fromLeading, touch.width)
        }
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(_: UIGestureRecognizer, shouldReceive received: UITouch) -> Bool {
        seen = nil
        var touchedPlace = places.allObjects.first {
            $0.isOnShow(in: view) && $0.bounds.contains(received.location(in: $0))
        }
        #if DEBUG
        // Under test: whether a player that iOS marks as hidden, while no other is on show, is the one on screen.
        if touchedPlace == nil, ProcessInfo.processInfo.arguments.contains("-BayaanMiniPlayerCountsHidden"),
           !places.allObjects.contains(where: { $0.isOnShow(in: view) }) {
            touchedPlace = places.allObjects.first {
                $0.window != nil && $0.window === view && $0.bounds.contains(received.location(in: $0))
            }
            if touchedPlace != nil { noteTouchWithoutPlayer(received) }
        }
        #endif
        guard let place = touchedPlace, let act = place.onMissedTap else {
            noteTouchWithoutPlayer(received)
            return false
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
            fromLeading: place.isRightToLeft ? width - point.x : point.x,
            width: width,
            act: act
        )
        return true
    }

    func gestureRecognizer(
        _: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer
    ) -> Bool {
        true
    }

    /// Says where the players are when a touch low in the tabs is on none of them, so that a lost tap explains
    /// itself. The tab bar's own taps are among these.
    private func noteTouchWithoutPlayer(_ received: UITouch) {
        guard let window = view, isInTabs(received.view) else { return }
        let point = received.location(in: window)
        guard point.y > window.bounds.maxY - 160 else { return }
        let players = places.allObjects.map { $0.describe(in: window) }
        var touched: [String] = []
        var responder: UIResponder? = received.view
        while let current = responder, touched.count < 5 {
            touched.append(String(describing: type(of: current)))
            responder = current.next
        }
        MiniPlayerTapRescue.logger.notice(
            "No mini player at \(NSCoder.string(for: point), privacy: .public): \(players, privacy: .public), touched \(touched, privacy: .public)"
        )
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
#endif
