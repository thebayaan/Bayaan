import SwiftUI
#if os(iOS)
import OSLog
import UIKit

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
        MiniPlayerTapWatcher.of(window).place = self
    }
}

private final class MiniPlayerTapWatcher: UITapGestureRecognizer, UIGestureRecognizerDelegate {
    /// The newest player of this window.
    weak var place: MiniPlayerPlaceView?

    private struct SeenTouch {
        let begin: Date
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
        guard let place, place.window != nil, let act = place.onMissedTap else { return false }
        let point = received.location(in: place)
        guard place.bounds.contains(point) else { return false }
        guard isInTabs(received.view) else {
            let touched = received.view.map { String(describing: type(of: $0)) } ?? "nothing"
            MiniPlayerTapRescue.logger.notice("A touch over the mini player went to \(touched, privacy: .public)")
            return false
        }
        let width = place.bounds.width
        seen = SeenTouch(
            begin: Date(),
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

    /// A sheet, a menu or the full player over the tabs takes its own taps.
    private func isInTabs(_ touched: UIView?) -> Bool {
        var responder: UIResponder? = touched
        while let current = responder {
            if current is UITabBarController { return true }
            responder = current.next
        }
        return false
    }
}
#endif
