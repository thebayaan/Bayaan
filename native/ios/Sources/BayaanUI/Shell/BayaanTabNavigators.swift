import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Pressing the Tab on Show (`tabPress` in `BottomTabBar.tsx` & `sidebarNav.ts`)

/// The navigation controller of each tab. Popping it returns the tab to its first screen and keeps that
/// screen's state, such as the search text; a new `.id` on the stack would lose it.
@MainActor
final class BayaanTabNavigators {
    #if os(iOS)
    private struct WeakController {
        weak var controller: UINavigationController?
    }

    private var controllers: [BayaanTab: WeakController] = [:]

    fileprivate func register(_ controller: UINavigationController, for tab: BayaanTab) {
        controllers[tab] = WeakController(controller: controller)
    }
    #endif

    func popToRoot(_ tab: BayaanTab) {
        #if os(iOS)
        guard let controller = controllers[tab]?.controller,
              controller.viewControllers.count > 1
        else { return }
        controller.popToRootViewController(animated: true)
        #endif
    }
}

extension View {
    /// Goes on the first screen inside a tab's `NavigationStack`.
    @ViewBuilder
    func bayaanTabNavigator(_ tab: BayaanTab, in navigators: BayaanTabNavigators) -> some View {
        #if os(iOS)
        background(BayaanTabNavigatorProbe(tab: tab, navigators: navigators))
        #else
        self
        #endif
    }
}

#if os(iOS)
private struct BayaanTabNavigatorProbe: UIViewRepresentable {
    let tab: BayaanTab
    let navigators: BayaanTabNavigators

    func makeUIView(context: Context) -> BayaanTabNavigatorProbeView {
        let view = BayaanTabNavigatorProbeView()
        view.isHidden = true
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: BayaanTabNavigatorProbeView, context: Context) {
        uiView.onFind = { [weak navigators] controller in
            navigators?.register(controller, for: tab)
        }
        uiView.findNavigationController()
    }
}

private final class BayaanTabNavigatorProbeView: UIView {
    var onFind: ((UINavigationController) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        findNavigationController()
    }

    func findNavigationController() {
        var responder: UIResponder? = self
        while let current = responder {
            if let found = (current as? UIViewController)?.navigationController {
                onFind?(found)
                return
            }
            responder = current.next
        }
    }
}
#endif
