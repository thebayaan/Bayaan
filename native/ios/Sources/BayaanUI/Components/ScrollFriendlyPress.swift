import SwiftUI

// None of these long presses has `onChanged`: with one on a button, iOS 26 keeps a drag that starts there from
// the scroll view.

extension View {
    /// A long press on a button. `onBegan` runs as a finger comes down, which only the button's style can tell,
    /// so that style has to call `bayaanRunsHeldPresses`.
    func bayaanButtonLongPress(
        minimumDuration: Double,
        isEnabled: Bool = true,
        onBegan: (() -> Void)? = nil,
        perform action: @escaping () -> Void
    ) -> some View {
        let press = LongPressGesture(minimumDuration: minimumDuration).onEnded { _ in action() }
        return simultaneousGesture(press, including: isEnabled ? .all : .subviews)
            .modifier(BayaanHeldPressAdder(began: isEnabled ? onBegan : nil))
    }

    /// For a button style: tells the button's long presses that a finger came down.
    func bayaanRunsHeldPresses(whilePressed isPressed: Bool) -> some View {
        modifier(BayaanHeldPressRunner(isPressed: isPressed))
    }

    /// The look of `.plain`, from a style that can also tell the button's long presses of a press.
    func bayaanPlainPressButtonStyle() -> some View {
        buttonStyle(BayaanPlainPressButtonStyle())
    }
}

private struct BayaanHeldPressesKey: EnvironmentKey {
    static var defaultValue: [() -> Void] { [] }
}

private extension EnvironmentValues {
    var bayaanHeldPresses: [() -> Void] {
        get { self[BayaanHeldPressesKey.self] }
        set { self[BayaanHeldPressesKey.self] = newValue }
    }
}

private struct BayaanHeldPressAdder: ViewModifier {
    let began: (() -> Void)?

    @Environment(\.bayaanHeldPresses) private var presses

    func body(content: Content) -> some View {
        content.environment(\.bayaanHeldPresses, presses + (began.map { [$0] } ?? []))
    }
}

private struct BayaanHeldPressRunner: ViewModifier {
    let isPressed: Bool

    @Environment(\.bayaanHeldPresses) private var presses

    func body(content: Content) -> some View {
        content.onChange(of: isPressed) { _, isDown in
            if isDown { presses.forEach { $0() } }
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
