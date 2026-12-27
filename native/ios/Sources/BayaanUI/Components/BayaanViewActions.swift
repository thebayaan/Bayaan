import SwiftUI

/// A view's `\.dismiss` and `\.openURL`, read for it by a hidden leaf.
///
/// On iOS 17 a view that reads one of these and also presents something (a sheet, an alert, a pushed page) can
/// be run again and again without end: SwiftUI cannot compare the actions, so each run looks like a change. The
/// main thread then never returns and the memory grows. The leaf presents nothing, so it may read them.
@MainActor
final class BayaanViewActions {
    private var dismissAction: DismissAction?
    private var openURLAction: OpenURLAction?

    nonisolated init() {}

    func dismiss() {
        dismissAction?()
    }

    var openURL: OpenURLAction {
        openURLAction ?? OpenURLAction { _ in .systemAction }
    }

    fileprivate func read(dismiss: DismissAction, openURL: OpenURLAction) {
        dismissAction = dismiss
        openURLAction = openURL
    }
}

private struct BayaanViewActionsReader: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let actions: BayaanViewActions

    var body: some View {
        let _ = actions.read(dismiss: dismiss, openURL: openURL)
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    func readsViewActions(into actions: BayaanViewActions) -> some View {
        background(BayaanViewActionsReader(actions: actions))
    }
}
