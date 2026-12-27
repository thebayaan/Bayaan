import SwiftUI

/// A page's `\.openURL`, read for it by a hidden leaf.
///
/// On iOS 17 a page that reads it and also presents something (an alert, a pushed page) can be run again and
/// again without end: the action cannot be compared, so every run looks like a change. The main thread then
/// never returns. The leaf presents nothing, so it may read it.
@MainActor
final class BayaanLinkAction {
    private var action: OpenURLAction?

    nonisolated init() {}

    var openURL: OpenURLAction {
        action ?? OpenURLAction { _ in .systemAction }
    }

    fileprivate func read(_ openURL: OpenURLAction) {
        action = openURL
    }
}

private struct BayaanLinkActionReader: View {
    @Environment(\.openURL) private var openURL
    let link: BayaanLinkAction

    var body: some View {
        let _ = link.read(openURL)
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    func readsOpenURL(into link: BayaanLinkAction) -> some View {
        background(BayaanLinkActionReader(link: link))
    }
}
