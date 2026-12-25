import BayaanCoreModels
import Combine
import SwiftUI

/// Switches and counters of the iPad lab. Only the lab job puts this file into the package.
public enum LabFlags {
    private static let arguments = Set(ProcessInfo.processInfo.arguments)
    nonisolated(unsafe) private static var counts: [String: Int] = [:]
    nonisolated(unsafe) private static var values: [String: String] = [:]

    /// Whether this part of the app is switched off.
    public static func off(_ part: String) -> Bool {
        arguments.contains("-lab-no-" + part)
    }

    public static func on(_ flag: String) -> Bool {
        arguments.contains("-lab-" + flag)
    }

    public static func count(_ name: String, _ value: String = "") {
        counts[name, default: 0] += 1
        values[name] = value
    }

    public static var summary: String {
        counts.keys.sorted().map { name in
            let value = values[name] ?? ""
            return "\(name) x\(counts[name] ?? 0)" + (value.isEmpty ? "" : " (\(value))")
        }.joined(separator: ", ")
    }
}

struct LabShellChange: ViewModifier {
    let isTablet: Bool
    let action: (Bool, Bool) -> Void

    func body(content: Content) -> some View {
        if LabFlags.off("shellchange") {
            content
        } else {
            content.onChange(of: isTablet, initial: true) { old, new in action(old, new) }
        }
    }
}

struct LabContainer: ViewModifier {
    func body(content: Content) -> some View {
        if LabFlags.off("container") {
            content
        } else {
            content
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("bayaan_root_shell")
        }
    }
}

struct LabRetryID: ViewModifier {
    let token: Int

    func body(content: Content) -> some View {
        if LabFlags.off("retryid") {
            content
        } else {
            content.id(token)
        }
    }
}

struct LabNetwork: ViewModifier {
    let monitor: NetworkStatusMonitor
    let language: LanguageCode

    func body(content: Content) -> some View {
        if LabFlags.off("network") {
            content
        } else {
            content.networkStatusMonitorOverlay(monitor, language: language)
        }
    }
}

struct LabTheme: ViewModifier {
    let readingTheme: BayaanReadingThemeID
    let accent: BayaanPrimaryAccent
    let language: LanguageCode

    func body(content: Content) -> some View {
        if LabFlags.off("theme") {
            content
        } else {
            content.bayaanTheme(readingTheme: readingTheme, accent: accent, language: language)
        }
    }
}

/// The smallest stack, in Home's place.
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
