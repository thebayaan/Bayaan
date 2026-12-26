import SwiftUI
#if os(iOS)
import UIKit

/// A scroll in a system sheet that starts on a button can also press the button: every time below iOS 26, and on
/// iOS 26 now and then where a list is at its end. This cancels the press as soon as something scrolls under the
/// finger or the sheet itself moves. A cover of the whole screen does not have the fault and is left alone, as are
/// controls and recognizers of UIKit.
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
    }
}

private final class SheetScrollTouchCanceller: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
    private weak var touched: UIView?
    /// All that the touched sheet shows. The sheet's own recognizers lie above it.
    private weak var content: UIView?
    private var start = CGPoint.zero

    static func install(on window: UIWindow) {
        guard !(window.gestureRecognizers ?? []).contains(where: { $0 is SheetScrollTouchCanceller }) else { return }
        let canceller = SheetScrollTouchCanceller(target: nil, action: nil)
        canceller.addTarget(canceller, action: #selector(moved))
        canceller.cancelsTouchesInView = false
        canceller.delaysTouchesEnded = false
        canceller.delegate = canceller
        window.addGestureRecognizer(canceller)
    }

    @objc private func moved() {
        guard state == .began || state == .changed, let touched else { return }
        let recognizers = Array(sequence(first: touched, next: \.superview))
            .filter { !($0 is UIWindow) }
            .flatMap { $0.gestureRecognizers ?? [] }
        let point = location(in: view)
        let isSideways = ReciterTabs.isSideways(CGSize(width: point.x - start.x, height: point.y - start.y))
        let isScrolling = recognizers.contains {
            $0 is UIPanGestureRecognizer && !Self.isSwiftUI($0) && ($0.state == .began || $0.state == .changed)
                && !(isSideways && movesOnlyUpAndDown($0))
        }
        guard isScrolling else { return }
        self.touched = nil
        for recognizer in recognizers where recognizer.isEnabled && Self.isSwiftUI(recognizer) {
            // UIKit's way to cancel a recognizer in the middle of a touch.
            recognizer.isEnabled = false
            recognizer.isEnabled = true
        }
    }

    /// The page's scrolling and the pull on the sheet. A sideways finger moves these a little as well, and still
    /// belongs to a sideways swipe of SwiftUI's, such as the one between a reciter's rewayat.
    private func movesOnlyUpAndDown(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let moving = recognizer.view else { return false }
        if let content, !moving.isDescendant(of: content) { return true }
        guard let scrollView = moving as? UIScrollView, scrollView.panGestureRecognizer === recognizer else { return false }
        return scrollView.contentSize.width <= scrollView.bounds.width
    }

    /// Buttons and SwiftUI's own gestures, not the scroll views it makes.
    private static func isSwiftUI(_ recognizer: UIGestureRecognizer) -> Bool {
        NSStringFromClass(type(of: recognizer)).contains("SwiftUI")
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(_: UIGestureRecognizer, shouldReceive received: UITouch) -> Bool {
        touched = nil
        guard let view = received.view, let controller = sheet(around: view) else { return false }
        touched = view
        content = controller.view
        start = received.location(in: self.view)
        return true
    }

    func gestureRecognizer(
        _: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer
    ) -> Bool {
        true
    }

    private func sheet(around view: UIView) -> UIViewController? {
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
#endif
