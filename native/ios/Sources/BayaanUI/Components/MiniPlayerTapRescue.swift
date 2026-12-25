import SwiftUI
#if os(iOS)
import OSLog
import UIKit

/// Finds the taps that the mini player's buttons miss inside the system's tab accessory.
///
/// Soon after the accessory has got new content, iOS 26 sometimes shows a tap on its glass and never hands it
/// to the SwiftUI button there. The window still sees the tap. When no button has acted shortly after it, this
/// acts in its place.
struct MiniPlayerTapRescue: UIViewRepresentable {
    /// Notes when a button acted, so that no tap counts twice.
    @MainActor
    final class Journal {
        private(set) var lastAction = Date.distantPast
        func buttonActed() { lastAction = Date() }
    }

    let journal: Journal
    /// The tap's place, from 0 at the leading edge to the width of the player.
    let onMissedTap: (_ fromLeading: CGFloat, _ width: CGFloat) -> Void

    func makeUIView(context _: Context) -> TapRescueView { TapRescueView() }

    func updateUIView(_ view: TapRescueView, context: Context) {
        view.journal = journal
        view.isRightToLeft = context.environment.layoutDirection == .rightToLeft
        view.onMissedTap = onMissedTap
    }

    static func dismantleUIView(_ view: TapRescueView, coordinator _: ()) {
        view.stopWatching()
    }
}

final class TapRescueView: UIView, UIGestureRecognizerDelegate {
    var journal: MiniPlayerTapRescue.Journal?
    var isRightToLeft = false
    var onMissedTap: ((CGFloat, CGFloat) -> Void)?

    /// Longer than a button takes to act after the finger has left.
    private static let patience: Duration = .milliseconds(150)
    private static let logger = Logger(subsystem: "com.bayaan.app", category: "MiniPlayer")

    private var touchedAt = Date.distantPast
    private lazy var recognizer: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(tapped))
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = self
        return recognizer
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        stopWatching()
        window?.addGestureRecognizer(recognizer)
    }

    func stopWatching() {
        recognizer.view?.removeGestureRecognizer(recognizer)
    }

    @objc private func tapped() {
        let place = recognizer.location(in: self)
        let touchedAt = touchedAt
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.patience)
            guard let self, self.window != nil, let journal = self.journal, journal.lastAction < touchedAt else { return }
            Self.logger.notice("The mini player missed a tap")
            journal.buttonActed()
            let width = self.bounds.width
            self.onMissedTap?(self.isRightToLeft ? width - place.x : place.x, width)
        }
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(_: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        touchedAt = Date()
        return bounds.contains(touch.location(in: self)) && isReachable(touch.view)
    }

    func gestureRecognizer(
        _: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer
    ) -> Bool {
        true
    }

    /// A sheet, a menu or the full player over the tabs takes its own taps.
    private func isReachable(_ touched: UIView?) -> Bool {
        var responder: UIResponder? = self
        while let current = responder, !(current is UITabBarController) { responder = current.next }
        guard let tabs = responder as? UITabBarController, let touched else { return false }
        return touched.isDescendant(of: tabs.view)
    }
}
#endif
