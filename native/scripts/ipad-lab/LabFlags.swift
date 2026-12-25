import Foundation

/// Switches and counters of the iPad lab. Only the lab job puts this file into the package.
public enum LabFlags {
    private static let arguments = Set(ProcessInfo.processInfo.arguments)
    nonisolated(unsafe) private static var counts: [String: Int] = [:]
    nonisolated(unsafe) private static var values: [String: String] = [:]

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
