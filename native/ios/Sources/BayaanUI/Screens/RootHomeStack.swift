import SwiftUI

/// A page above Home: the one `homeRoute` names, or a reciter opened from it.
enum RootHomePage: Hashable {
    case route(BayaanHomeNavigationRoute)
    case reciter(ReciterPush)

    static func pages(route: BayaanHomeNavigationRoute?, reciter: ReciterPush?) -> [RootHomePage] {
        guard let route else { return [] }
        return [.route(route)] + (reciter.map { [.reciter($0)] } ?? [])
    }
}

/// Home's stack in a shell that builds its tabs itself (iPad, and iPhone before iOS 26).
///
/// There a `navigationDestination(item:)` on Home kept its item but never pushed the page, neither at
/// the start nor later. This stack is told which pages it shows, so nothing depends on a push. In a
/// `TabView` the item works, and Home keeps it there.
struct RootHomeStack<Root: View, Page: View>: View {
    @Binding private var route: BayaanHomeNavigationRoute?
    @Binding private var reciter: ReciterPush?
    private let root: Root
    private let page: (RootHomePage) -> Page

    @State private var path: [RootHomePage]

    init(
        route: Binding<BayaanHomeNavigationRoute?>,
        reciter: Binding<ReciterPush?>,
        @ViewBuilder root: () -> Root,
        @ViewBuilder page: @escaping (RootHomePage) -> Page
    ) {
        _route = route
        _reciter = reciter
        self.root = root()
        self.page = page
        _path = State(initialValue: RootHomePage.pages(route: route.wrappedValue, reciter: reciter.wrappedValue))
    }

    private var askedPages: [RootHomePage] {
        RootHomePage.pages(route: route, reciter: reciter)
    }

    var body: some View {
        NavigationStack(path: $path) {
            root.navigationDestination(for: RootHomePage.self, destination: page)
        }
        .onChange(of: askedPages, initial: true) { _, asked in
            if path != asked { path = asked }
        }
        .onChange(of: path) { _, shown in
            // Back was pressed or swiped.
            if shown.count < 2, reciter != nil { reciter = nil }
            if shown.isEmpty, route != nil { route = nil }
        }
    }
}
