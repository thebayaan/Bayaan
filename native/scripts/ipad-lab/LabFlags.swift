import BayaanCoreModels
import Combine
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Switches of the lab. Only the lab job puts this file into the package.
public enum LabFlags {
    private static let arguments = ProcessInfo.processInfo.arguments

    /// Whether this part of the app is switched off.
    public static func off(_ part: String) -> Bool {
        arguments.contains("-lab-no-" + part)
    }

    public static func on(_ flag: String) -> Bool {
        arguments.contains("-lab-" + flag)
    }

    public static func value(_ flag: String) -> String? {
        guard let index = arguments.firstIndex(of: "-lab-" + flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }
}

/// The smallest stack.
struct LabStack: View {
    @State private var path: [Int] = []

    var body: some View {
        NavigationStack(path: $path) {
            Text(verbatim: "home").navigationDestination(for: Int.self) { number in
                Text(verbatim: "page \(number)")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("lab.open"))) { _ in
            path = [1]
        }
    }
}

@MainActor
private func labSafeTop() -> CGFloat {
    #if os(iOS)
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.flatMap(\.windows).first
    return window?.safeAreaInsets.top ?? 0
    #else
    return 0
    #endif
}

private struct LabInsetsState: View {
    @State private var top: CGFloat = labSafeTop()
    var body: some View {
        LabStack().padding(.top, top * 0)
    }
}

private struct LabInsetsBody: View {
    var body: some View {
        LabStack().padding(.top, labSafeTop() * 0)
    }
}

private struct LabScenePhase: View {
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        LabStack().opacity(scenePhase == .background ? 0.99 : 1)
    }
}

private struct LabColorScheme: View {
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        LabStack().opacity(colorScheme == .dark ? 0.99 : 1)
    }
}

private struct LabMotion: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        LabStack().opacity(reduceMotion ? 0.99 : 1)
    }
}

private struct LabNamespaces: View {
    @Namespace private var first
    @Namespace private var second
    var body: some View {
        LabStack().id("\(first == second)")
    }
}

private struct LabOwnState: View {
    @State private var isOpen = false
    var body: some View {
        LabStack()
            .opacity(isOpen ? 0.99 : 1)
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("lab.open"))) { _ in
                isOpen = true
            }
    }
}

/// One property wrapper of the root view at a time, around the smallest stack.
public struct LabTry: View {
    private let name: String

    public init(name: String) {
        self.name = name
    }

    public var body: some View {
        switch name {
        case "stack": LabStack()
        case "zstack": ZStack(alignment: .topLeading) { LabStack() }
        case "insetsstate": LabInsetsState()
        case "insetsbody": LabInsetsBody()
        case "scenephase": LabScenePhase()
        case "colorscheme": LabColorScheme()
        case "motion": LabMotion()
        case "namespaces": LabNamespaces()
        case "ownstate": LabOwnState()
        case "keys": LabStack().environment(\.bayaanLanguage, .en).environment(\.bayaanCatalogRevision, 0)
        default: Text(verbatim: "unknown")
        }
    }
}
