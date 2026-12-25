import UIKit

/// Tells what is on the screen, from the inside.
@MainActor
enum LabProbe {
    nonisolated static func on(_ flag: String) -> Bool {
        ProcessInfo.processInfo.arguments.contains("-lab-" + flag)
    }

    static func run() async {
        guard on("probe") else { return }
        var last = 0.0
        for second in [4.0, 12.0] {
            try? await Task.sleep(for: .seconds(second - last))
            last = second
            report(Int(second))
        }
        print("LAB END")
        fflush(stdout)
    }

    private static func name(_ object: AnyObject) -> String {
        String(String(describing: type(of: object)).prefix(70))
    }

    private static func report(_ second: Int) {
        var lines: [String] = []
        for scene in UIApplication.shared.connectedScenes {
            lines.append("scene \(name(scene)) \(scene.activationState.rawValue) sessions \(UIApplication.shared.openSessions.count)")
            guard let scene = scene as? UIWindowScene else { continue }
            for window in scene.windows {
                lines.append(" window \(name(window)) level \(window.windowLevel.rawValue) hidden \(window.isHidden) \(window.bounds.size)")
                var known: Set<ObjectIdentifier> = []
                if let root = window.rootViewController { walk(root, 2, &known, &lines) }
                orphans(window, known, &lines)
                for point in [CGPoint(x: window.bounds.width * 0.6, y: 200), CGPoint(x: window.bounds.width * 0.6, y: window.bounds.height * 0.6)] {
                    let hit = window.hitTest(point, with: nil)
                    var responder: UIResponder? = hit
                    while let current = responder, !(current is UIViewController) { responder = current.next }
                    lines.append("  touch at \(Int(point.y)): \(hit.map(name) ?? "nothing") of \(responder.map(name) ?? "nobody")")
                }
            }
        }
        for line in lines.prefix(70) { print("LAB \(second)s \(line)") }
        fflush(stdout)
    }

    private static func walk(_ controller: UIViewController, _ depth: Int, _ known: inout Set<ObjectIdentifier>, _ lines: inout [String]) {
        known.insert(ObjectIdentifier(controller))
        let view = controller.viewIfLoaded
        var text = "\(name(controller)) \(view.map { "\(Int($0.frame.width))x\(Int($0.frame.height)) alpha \($0.alpha)\($0.isHidden ? " hidden" : "")\($0.window == nil ? " NOT IN WINDOW" : "")" } ?? "no view")"
        if let stack = controller as? UINavigationController {
            text += " PAGES \(stack.viewControllers.count) top \(stack.topViewController?.viewIfLoaded?.window == nil ? "NOT SHOWN" : "shown") transition \(stack.transitionCoordinator != nil)"
        }
        lines.append(String(repeating: " ", count: depth) + text)
        for child in controller.children { walk(child, depth + 1, &known, &lines) }
        if let presented = controller.presentedViewController, presented.presentingViewController === controller {
            lines.append(String(repeating: " ", count: depth + 1) + "presents:")
            walk(presented, depth + 2, &known, &lines)
        }
    }

    /// Views on the screen whose controller is no longer part of the tree.
    private static func orphans(_ view: UIView, _ known: Set<ObjectIdentifier>, _ lines: inout [String]) {
        if let controller = view.next as? UIViewController, controller.viewIfLoaded === view, !known.contains(ObjectIdentifier(controller)) {
            lines.append("  ORPHAN \(name(controller)) \(Int(view.frame.width))x\(Int(view.frame.height)) alpha \(view.alpha) in \(view.superview.map(name) ?? "nothing")")
        }
        for child in view.subviews { orphans(child, known, &lines) }
    }
}
