import SwiftUI
#if os(iOS)
import UIKit
#endif

#if os(iOS)
/// Mirrors UIKit navigation chrome (`UIWindow`, `UITabBarController`, `UINavigationController`,
/// `UITabBar`, `UINavigationBar`, `UISearchBar`) when switching between Arabic RTL and English LTR
/// on an English-locale iPhone, without overriding explicit LTR views like the Mushaf pager or audio bars.
@MainActor
internal enum BayaanUIKitDirectionSync {
    private static var lastAppearanceRTL: Bool?
    private static var lastSyncedRTL: Bool?

    static func syncActiveWindows(isRTL: Bool, force: Bool = false) {
        // Fast-path standard LTR transitions once windows are already synced LTR so tab switches
        // and pushes never perform redundant double UIKit window/tabBar/navBar tree walks.
        if !force && !isRTL && lastSyncedRTL == false {
            return
        }
        lastSyncedRTL = isRTL
        let targetSemantics: UISemanticContentAttribute = isRTL ? .forceRightToLeft : .forceLeftToRight
        let targetDirection: UITraitEnvironmentLayoutDirection = isRTL ? .rightToLeft : .leftToRight

        if lastAppearanceRTL != isRTL {
            lastAppearanceRTL = isRTL
            UINavigationBar.appearance().semanticContentAttribute = targetSemantics
            UITabBar.appearance().semanticContentAttribute = targetSemantics
            UISearchBar.appearance().semanticContentAttribute = targetSemantics
        }

        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            for window in scene.windows where window.windowLevel == .normal {
                apply(to: window, semantics: targetSemantics, direction: targetDirection)
            }
        }
    }

    static func apply(
        to window: UIWindow,
        semantics: UISemanticContentAttribute,
        direction: UITraitEnvironmentLayoutDirection
    ) {
        var didChangeWindow = false
        if window.semanticContentAttribute != semantics {
            window.semanticContentAttribute = semantics
            didChangeWindow = true
        }
        if window.traitCollection.layoutDirection != direction {
            window.traitOverrides.layoutDirection = direction
            didChangeWindow = true
        }
        if let root = window.rootViewController {
            var visited = Set<ObjectIdentifier>()
            applyToViewControllerTree(root, semantics: semantics, direction: direction, visited: &visited)
        }
        if didChangeWindow {
            window.setNeedsLayout()
        }
    }

    private static func applyToViewControllerTree(
        _ vc: UIViewController,
        semantics: UISemanticContentAttribute,
        direction: UITraitEnvironmentLayoutDirection,
        visited: inout Set<ObjectIdentifier>
    ) {
        let id = ObjectIdentifier(vc)
        guard visited.insert(id).inserted else { return }

        if let tbc = vc as? UITabBarController {
            if tbc.view.semanticContentAttribute != semantics {
                tbc.view.semanticContentAttribute = semantics
            }
            if tbc.tabBar.semanticContentAttribute != semantics {
                tbc.tabBar.semanticContentAttribute = semantics
                tbc.tabBar.setNeedsLayout()
            }
            if tbc.traitCollection.layoutDirection != direction {
                tbc.traitOverrides.layoutDirection = direction
            }
            syncSearchBars(in: tbc.tabBar, semantics: semantics, direction: direction)
            for child in tbc.viewControllers ?? [] {
                applyToViewControllerTree(child, semantics: semantics, direction: direction, visited: &visited)
            }
        }

        if let nc = vc as? UINavigationController {
            if nc.view.semanticContentAttribute != semantics {
                nc.view.semanticContentAttribute = semantics
            }
            if nc.navigationBar.semanticContentAttribute != semantics {
                nc.navigationBar.semanticContentAttribute = semantics
                nc.navigationBar.setNeedsLayout()
            }
            if nc.traitCollection.layoutDirection != direction {
                nc.traitOverrides.layoutDirection = direction
            }
            syncSearchBars(in: nc.navigationBar, semantics: semantics, direction: direction)
            for child in nc.viewControllers {
                applyToViewControllerTree(child, semantics: semantics, direction: direction, visited: &visited)
            }
        }

        if let searchBar = vc.navigationItem.searchController?.searchBar {
            applyToSearchBar(searchBar, semantics: semantics, direction: direction)
        }

        for child in vc.children {
            applyToViewControllerTree(child, semantics: semantics, direction: direction, visited: &visited)
        }
        if let presented = vc.presentedViewController {
            applyToViewControllerTree(presented, semantics: semantics, direction: direction, visited: &visited)
        }
    }

    private static func syncSearchBars(
        in view: UIView,
        semantics: UISemanticContentAttribute,
        direction: UITraitEnvironmentLayoutDirection
    ) {
        if let searchBar = view as? UISearchBar {
            applyToSearchBar(searchBar, semantics: semantics, direction: direction)
            return
        }
        for subview in view.subviews {
            syncSearchBars(in: subview, semantics: semantics, direction: direction)
        }
    }

    private static func applyToSearchBar(
        _ searchBar: UISearchBar,
        semantics: UISemanticContentAttribute,
        direction: UITraitEnvironmentLayoutDirection
    ) {
        if searchBar.semanticContentAttribute != semantics {
            searchBar.semanticContentAttribute = semantics
            searchBar.setNeedsLayout()
        }
        if searchBar.traitCollection.layoutDirection != direction {
            searchBar.traitOverrides.layoutDirection = direction
        }
        let field = searchBar.searchTextField
        if field.semanticContentAttribute != semantics {
            field.semanticContentAttribute = semantics
        }
        let expectedAlignment: NSTextAlignment = semantics == .forceRightToLeft ? .right : .left
        if field.textAlignment != expectedAlignment {
            field.textAlignment = expectedAlignment
        }
    }
}

struct BayaanUIKitDirectionSyncView: UIViewRepresentable {
    let isRTL: Bool
    let syncRevision: Int

    final class Coordinator {
        var lastRTL: Bool?
        var lastRevision: Int?
        var lastWindowId: ObjectIdentifier?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isHidden = true
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let currentWindowId = uiView.window.map(ObjectIdentifier.init)
        if context.coordinator.lastRTL == isRTL,
           context.coordinator.lastRevision == syncRevision,
           context.coordinator.lastWindowId == currentWindowId
        {
            return
        }
        context.coordinator.lastRTL = isRTL
        context.coordinator.lastRevision = syncRevision
        context.coordinator.lastWindowId = currentWindowId

        BayaanUIKitDirectionSync.syncActiveWindows(isRTL: isRTL)
    }
}
#endif
