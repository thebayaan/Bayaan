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
        // Below iOS 18 a button's long press runs on a timer, which has to know how far the finger went.
        if #unavailable(iOS 18.0) { BayaanPressTravel.install(on: window) }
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
    }

    /// Called at each step of a UIKit pan itself. While a pan of our own watched beside them instead, a swipe over
    /// a row still chose it now and then on iOS 18.
    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        guard pan.state == .began || pan.state == .changed, let finger else { return }
        let point = pan.location(in: nil)
        let travel = CGSize(width: point.x - start.x, height: point.y - start.y)
        // A finger that stops a moving list begins its pan at once, before it has gone any way or direction.
        guard hypot(travel.width, travel.height) >= 10 else { return }
        let sideways = setOutSideways ?? ReciterTabs.isSideways(travel)
        setOutSideways = sideways
        // A finger that set out sideways is a scroll only once it has clearly turned up or down.
        let turned = abs(travel.height) > max(abs(travel.width), ReciterTabs.minimumDrag)
        guard !(sideways && !turned && movesOnlyUpAndDown(pan)) else { return }
        // SwiftUI presses through recognizers, which `cancelsTouchesInView` does not reach. Turning one off and
        // on again is UIKit's way to cancel it in the middle of a touch.
        for recognizer in finger.gestureRecognizers ?? [] where recognizer.isEnabled && Self.isSwiftUI(recognizer) {
            recognizer.isEnabled = false
            recognizer.isEnabled = true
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
    private static func isSwiftUI(_ recognizer: UIGestureRecognizer) -> Bool {
        Bundle(for: type(of: recognizer)) != uiKit && !(recognizer.view is UIWindow)
    }

    // MARK: - UIGestureRecognizerDelegate

    /// Asked about every new touch before any recognizer gets it. The answer is no: this one only listens
    /// to the others.
    func gestureRecognizer(_: UIGestureRecognizer, shouldReceive received: UITouch) -> Bool {
        finger = nil
        setOutSideways = nil
        guard let view = received.view, let controller = sheet(around: view) else { return false }
        finger = received
        content = controller.view
        start = received.location(in: nil)
        let around = sequence(first: view, next: \.superview)
            .filter { !($0 is UIWindow) }
            .flatMap { $0.gestureRecognizers ?? [] }
        for case let pan as UIPanGestureRecognizer in around where !Self.isSwiftUI(pan) {
            pan.removeTarget(self, action: #selector(panned))
            pan.addTarget(self, action: #selector(panned))
        }
        return false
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
