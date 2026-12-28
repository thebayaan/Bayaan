import SwiftUI
#if os(iOS)
import UIKit
import UIKit.UIGestureRecognizerSubclass
#endif

// Below iOS 18 a SwiftUI long-press gesture on what a scroll view holds can keep the finger from the scroll
// view. `onLongPressGesture` after a tap gesture, and a press timed by a button's own style, leave the drag
// to it. From iOS 18 the long presses are gestures, but none has `onChanged`: with one on a button, iOS 26 keeps
// a drag that starts there from the scroll view.

extension View {
    /// A long press on a view that already takes taps with `onTapGesture`. `isHighPriority` ranks it above
    /// that tap from iOS 18.
    @ViewBuilder
    func bayaanLongPress(
        minimumDuration: Double,
        isEnabled: Bool = true,
        isHighPriority: Bool = false,
        perform action: @escaping () -> Void
    ) -> some View {
        if #available(iOS 18.0, *) {
            let press = LongPressGesture(minimumDuration: minimumDuration).onEnded { _ in action() }
            let mask: GestureMask = isEnabled ? .all : .subviews
            if isHighPriority {
                highPriorityGesture(press, including: mask)
            } else {
                simultaneousGesture(press, including: mask)
            }
        } else if isEnabled {
            onLongPressGesture(minimumDuration: minimumDuration, perform: action)
        } else {
            self
        }
    }

    /// The tap and the long press of a view. Below iOS 18 the long press has to be added after the tap.
    @ViewBuilder
    func bayaanTapAndLongPress(
        minimumDuration: Double,
        onTap: @escaping () -> Void,
        onLongPress: @escaping () -> Void
    ) -> some View {
        if #available(iOS 18.0, *) {
            onLongPressGesture(minimumDuration: minimumDuration, perform: onLongPress)
                .onTapGesture(perform: onTap)
        } else {
            onTapGesture(perform: onTap)
                .onLongPressGesture(minimumDuration: minimumDuration, perform: onLongPress)
        }
    }

    /// For a view whose taps belong to parts of it: below iOS 18 a long press on all of it needs a tap of
    /// its own before it.
    @ViewBuilder
    func bayaanTapBeforeLongPress() -> some View {
        if #available(iOS 18.0, *) {
            self
        } else {
            onTapGesture {}
        }
    }

    /// A long press on a button. The button needs a style that calls `bayaanRunsHeldPresses`: below iOS 18 the
    /// style times the press, and on every iOS it is the style that calls `onBegan`.
    @ViewBuilder
    func bayaanButtonLongPress(
        minimumDuration: Double,
        isEnabled: Bool = true,
        onBegan: (() -> Void)? = nil,
        perform action: @escaping () -> Void
    ) -> some View {
        if #available(iOS 18.0, *) {
            let press = LongPressGesture(minimumDuration: minimumDuration).onEnded { _ in action() }
            simultaneousGesture(press, including: isEnabled ? .all : .subviews)
                .modifier(BayaanHeldPressAdder(
                    press: isEnabled
                        ? onBegan.map { BayaanHeldPress(minimumDuration: minimumDuration, began: $0, perform: {}) }
                        : nil
                ))
        } else {
            modifier(BayaanHeldPressAdder(
                press: isEnabled
                    ? BayaanHeldPress(minimumDuration: minimumDuration, began: onBegan, perform: action)
                    : nil
            ))
        }
    }

    /// For a button style: tells the button's long presses that a finger came down, and below iOS 18 runs them
    /// while it rests there.
    func bayaanRunsHeldPresses(whilePressed isPressed: Bool) -> some View {
        modifier(BayaanHeldPressRunner(isPressed: isPressed))
    }

    /// The look of `.plain`, from a style that can also tell the button's long presses of a press.
    func bayaanPlainPressButtonStyle() -> some View {
        buttonStyle(BayaanPlainPressButtonStyle())
    }
}

extension EnvironmentValues {
    /// Set while a swipe moves something under a resting finger, which must not count as a long press.
    var bayaanFingerIsSwiping: Bool {
        get { self[BayaanFingerIsSwipingKey.self] }
        set { self[BayaanFingerIsSwipingKey.self] = newValue }
    }
}

private struct BayaanFingerIsSwipingKey: EnvironmentKey {
    static var defaultValue: Bool { false }
}

private struct BayaanHeldPress {
    let minimumDuration: Double
    let began: (() -> Void)?
    let perform: () -> Void
}

private struct BayaanHeldPressesKey: EnvironmentKey {
    static var defaultValue: [BayaanHeldPress] { [] }
}

private extension EnvironmentValues {
    var bayaanHeldPresses: [BayaanHeldPress] {
        get { self[BayaanHeldPressesKey.self] }
        set { self[BayaanHeldPressesKey.self] = newValue }
    }
}

private struct BayaanHeldPressAdder: ViewModifier {
    let press: BayaanHeldPress?

    @Environment(\.bayaanHeldPresses) private var presses

    func body(content: Content) -> some View {
        content.environment(\.bayaanHeldPresses, presses + (press.map { [$0] } ?? []))
    }
}

private struct BayaanHeldPressRunner: ViewModifier {
    let isPressed: Bool

    @Environment(\.bayaanHeldPresses) private var presses
    @Environment(\.bayaanFingerIsSwiping) private var isSwiping

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            // The long press is a gesture here, which only the button can say has begun.
            content.onChange(of: isPressed) { _, isDown in
                if isDown { presses.forEach { $0.began?() } }
            }
        } else {
            // A scroll view takes the press away from the button, which ends the wait.
            let isHeld = isPressed && !isSwiping
            content.task(id: isHeld) {
                guard isHeld else { return }
                await wait()
            }
        }
    }

    private func wait() async {
        let held = presses.sorted { $0.minimumDuration < $1.minimumDuration }
        held.forEach { $0.began?() }
        var waited = 0.0
        for press in held {
            try? await Task.sleep(for: .seconds(press.minimumDuration - waited))
            guard !Task.isCancelled else { return }
            #if os(iOS)
            guard !BayaanPressTravel.hasGoneFar else { return }
            #endif
            waited = press.minimumDuration
            press.perform()
        }
    }
}

private struct BayaanPlainPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .bayaanRunsHeldPresses(whilePressed: configuration.isPressed)
    }
}

#if os(iOS)
/// A sideways drag that no scroll view takes leaves a button pressed, so the window watches how far the finger
/// goes. This never recognizes anything, and so keeps no touch from a scroll.
final class BayaanPressTravel: UIGestureRecognizer {
    /// Whether the last finger to come down has moved as far as fails a long-press gesture of SwiftUI's.
    private(set) static var hasGoneFar = false
    private var start = CGPoint.zero

    static func install(on window: UIWindow) {
        guard !(window.gestureRecognizers ?? []).contains(where: { $0 is BayaanPressTravel }) else { return }
        let travel = BayaanPressTravel(target: nil, action: nil)
        travel.cancelsTouchesInView = false
        travel.delaysTouchesEnded = false
        window.addGestureRecognizer(travel)
    }

    override func canBePrevented(by _: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard let point = touches.first?.location(in: nil) else { return }
        start = point
        Self.hasGoneFar = false
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let point = touches.first?.location(in: nil) else { return }
        if hypot(point.x - start.x, point.y - start.y) > 10 { Self.hasGoneFar = true }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        state = .failed
    }
}
#endif
