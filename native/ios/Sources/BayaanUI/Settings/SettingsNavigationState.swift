import BayaanCoreModels
import Foundation

/// The Settings pages open above the first screen (`_layout.tsx` keeps one stack for both layouts),
/// so the open page stays when an iPad window crosses the split width. An empty path is the first
/// screen: the list when stacked, Mushaf Settings beside the list in the split.
struct SettingsNavigationState: Equatable {
    private(set) var path: [SettingsRoute] = []
    /// Changes when the split must swap its page instead of pushing one.
    private(set) var splitStackResetID = UUID()

    /// Route name on show, as Rust's split navigation expects it.
    var currentRouteName: String {
        path.last?.rawValue ?? "index"
    }

    /// The page above the list in the stacked layouts.
    var pushedRoute: SettingsRoute? {
        get { path.first }
        set {
            guard newValue != path.first else { return }
            path = newValue.map { [$0] } ?? []
        }
    }

    /// The page above `pushedRoute` in the stacked iPad layout.
    var nestedRoute: SettingsRoute? {
        get { path.dropFirst().last }
        set {
            guard let parent = path.first, newValue != nestedRoute else { return }
            path = [parent] + (newValue.map { [$0] } ?? [])
        }
    }

    var splitRootRoute: SettingsRoute {
        path.first { !$0.isNestedRoute } ?? .mushafSettings
    }

    /// Pages pushed over the split's root page.
    var splitDetailPath: [SettingsRoute] {
        get { path.filter(\.isNestedRoute) }
        set { path = path.filter { !$0.isNestedRoute } + newValue }
    }

    mutating func apply(_ action: SettingsSplitNavActionModel) {
        switch action {
        case .none:
            break
        case .home:
            replacePath(with: [])
        case let .push(routeName), let .replace(routeName), let .reset(routeName):
            guard let route = SettingsRoute(rawValue: routeName) else { return }
            replacePath(with: [route])
        }
    }

    mutating func popToRoot() {
        guard !path.isEmpty else { return }
        replacePath(with: [])
    }

    private mutating func replacePath(with next: [SettingsRoute]) {
        path = next
        splitStackResetID = UUID()
    }
}
