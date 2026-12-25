import SwiftUI

extension View {
    /// `navigationDestination(item:)` for a page that can be asked for while its `NavigationStack` is
    /// still being built: by a link, widget or notification that starts the app, or by a press that also
    /// mounts the tab.
    ///
    /// The iPad shell builds its stacks together with the root view. An item set in that same update is
    /// kept, but the stack does not push it. So the stack sees the item only once its first screen is up.
    func readyStackDestination<Item: Hashable & Sendable, Destination: View>(
        item: Binding<Item?>,
        @ViewBuilder destination: @escaping (Item) -> Destination
    ) -> some View {
        modifier(ReadyStackDestination(item: item, destination: destination))
    }
}

/// The state lives with the stack's first screen, so a stack built anew waits again.
private struct ReadyStackDestination<Item: Hashable & Sendable, Destination: View>: ViewModifier {
    @Binding var item: Item?
    let destination: (Item) -> Destination

    @State private var isStackReady = false

    func body(content: Content) -> some View {
        // Read here, so that a change of either updates the stack.
        let isReady = isStackReady
        _ = item
        return content
            .navigationDestination(
                item: Binding(
                    get: { isReady ? item : nil },
                    set: { next in
                        // A stack that is not ready shows nothing, so it has nothing to close either.
                        if isReady { item = next }
                    }
                ),
                destination: destination
            )
            .task {
                guard !isStackReady else { return }
                try? await Task.sleep(for: .milliseconds(50))
                if !Task.isCancelled { isStackReady = true }
            }
    }
}
