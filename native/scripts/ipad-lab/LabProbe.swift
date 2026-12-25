import BayaanCoreModels
import BayaanUI
import SwiftUI
import UIKit

/// Does the steps of the lab one after another and tells how many pages each stack has after each.
@MainActor
enum LabProbe {
    static func run() async {
        guard let steps = LabFlags.value("steps") else { return }
        try? await Task.sleep(for: .seconds(2))
        for step in steps.split(separator: ",").map(String.init) {
            switch step {
            case "open", "push":
                NotificationCenter.default.post(name: Notification.Name("lab." + step), object: nil)
            default:
                NotificationCenter.default.post(name: Notification.Name("lab.step"), object: step)
            }
            let isPresentation = step.hasPrefix("reader") || step.hasPrefix("sheet")
            try? await Task.sleep(for: .seconds(isPresentation ? 2 : 1.3))
            print("LAB \(step): \(stacks())")
            fflush(stdout)
        }
        print("LAB END")
        fflush(stdout)
    }

    private static func stacks() -> String {
        var found: [String] = []
        func walk(_ controller: UIViewController) {
            if let stack = controller as? UINavigationController {
                found.append("\(stack.viewControllers.count)\(stack.viewIfLoaded?.window == nil ? "-hidden" : "")")
            }
            controller.children.forEach { walk($0) }
            if let presented = controller.presentedViewController, presented.presentingViewController === controller {
                found.append("[over it:")
                walk(presented)
                found.append("]")
            }
        }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            scene.windows.compactMap(\.rootViewController).forEach { walk($0) }
        }
        return found.isEmpty ? "no stack" : found.joined(separator: " ")
    }
}

/// The environment objects of the root view, around the smallest stack.
struct LabObjects: View {
    let runtime: BayaanAppCoordinator.LiveRuntime

    var body: some View {
        LabTry(name: "stack")
            .environment(runtime.settingsStore)
            .environment(runtime.downloadExecutor)
            .environment(runtime.analyticsCoordinator)
    }
}
