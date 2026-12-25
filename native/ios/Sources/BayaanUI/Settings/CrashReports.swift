import Foundation
#if canImport(MetricKit)
import MetricKit
#endif

/// A crash or hang that the system recorded. The process that crashes cannot report it, so the system does
/// at the next start, as the Sentry SDK of the React Native app did with its own handler.
public struct CrashReport: Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case crash
        case hang
    }

    public struct Frame: Equatable, Codable, Sendable {
        public let address: UInt64
        public let imageAddress: UInt64
        public let imageName: String
        public let imageUUID: String
    }

    public let kind: Kind
    /// What Sentry groups by, such as "EXC_BREAKPOINT".
    public let type: String
    public let details: String
    /// The version that crashed. The app can be a newer one by the time of the report.
    public let appVersion: String
    public let buildNumber: String
    public let osVersion: String
    public let deviceModel: String
    /// The thread that crashed or hung, from its first caller to where it stopped, as Sentry orders them.
    public let frames: [Frame]
    public let happenedAt: Date
}

extension CrashReport {
    /// The React Native app's SDK reports a main thread that stands still for longer (`appHangTimeoutInterval`).
    static let shortestHangSeconds = 2.0
    /// The type that SDK gives to a hang.
    static let hangType = "App Hang Fully Blocked"

    /// The names of `mach/exception_types.h`.
    static func typeName(exceptionType: Int?, signal: Int?) -> String {
        let exceptions = [
            1: "EXC_BAD_ACCESS", 2: "EXC_BAD_INSTRUCTION", 3: "EXC_ARITHMETIC", 4: "EXC_EMULATION",
            5: "EXC_SOFTWARE", 6: "EXC_BREAKPOINT", 10: "EXC_CRASH", 11: "EXC_RESOURCE", 12: "EXC_GUARD",
        ]
        if let exceptionType, let name = exceptions[exceptionType] { return name }
        return signal.map { "Signal \($0)" } ?? "Crash"
    }

    static func hangDetails(seconds: Double) -> String {
        String(format: "App hanging for %.1f seconds.", locale: Locale(identifier: "en_US_POSIX"), seconds)
    }

    /// Reads the thread that crashed, or the most frequent stack of a hang, from the JSON of an
    /// `MXCallStackTree`.
    static func frames(callStackTree: Data) -> [Frame] {
        struct Tree: Decodable {
            struct Stack: Decodable {
                let threadAttributed: Bool?
                let callStackRootFrames: [Node]
            }

            final class Node: Decodable {
                let binaryUUID: String?
                let binaryName: String?
                let address: UInt64?
                let offsetIntoBinaryTextSegment: UInt64?
                let sampleCount: Int?
                let subFrames: [Node]?
            }

            let callStacks: [Stack]
            let callStackPerThread: Bool?
        }
        guard let tree = try? JSONDecoder().decode(Tree.self, from: callStackTree),
              let stack = tree.callStacks.first(where: { $0.threadAttributed == true }) ?? tree.callStacks.first
        else { return [] }

        func mostSampled(_ nodes: [Tree.Node]?) -> Tree.Node? {
            nodes?.max { ($0.sampleCount ?? 0) < ($1.sampleCount ?? 0) }
        }
        var frames: [Frame] = []
        var next = mostSampled(stack.callStackRootFrames)
        while let node = next, frames.count < maxFrames {
            if let address = node.address, let uuid = node.binaryUUID {
                let offset = node.offsetIntoBinaryTextSegment ?? 0
                frames.append(Frame(
                    address: address,
                    imageAddress: address >= offset ? address - offset : 0,
                    imageName: node.binaryName ?? "",
                    imageUUID: uuid.lowercased()
                ))
            }
            next = mostSampled(node.subFrames)
        }

        // Apple does not say which end comes first, and Sentry's own reader has changed its mind. A thread
        // starts in one of these; without them, a tree of single threads begins where the thread stopped.
        let starts = ["dyld", "libdyld.dylib", "libsystem_pthread.dylib"]
        func isStart(_ frame: Frame?) -> Bool { frame.map { starts.contains($0.imageName) } ?? false }
        let isReversed = isStart(frames.last) != isStart(frames.first)
            ? isStart(frames.last)
            : tree.callStackPerThread != false
        return isReversed ? frames.reversed() : frames
    }

    private static let maxFrames = 200

    /// "iPhone OS 18.5 (22F76)" as Sentry's SDK sends it.
    private var osContext: [String: Any] {
        guard let match = osVersion.firstMatch(of: #/([0-9][0-9.]*)(?: \(([^)]+)\))?/#) else {
            return ["raw_description": osVersion]
        }
        var context: [String: Any] = ["name": "iOS", "version": String(match.1)]
        if let build = match.2 { context["build"] = String(build) }
        return context
    }

    /// What Sentry needs beside the message to name the functions and to group equal reports.
    func sentryFields(appBinary: String = Bundle.main.executableURL?.lastPathComponent ?? "Bayaan") -> [String: Any] {
        func hex(_ value: UInt64) -> String { "0x" + String(value, radix: 16) }
        var images: [String: [String: Any]] = [:]
        for frame in frames where images[frame.imageUUID] == nil {
            images[frame.imageUUID] = [
                "type": "macho",
                "debug_id": frame.imageUUID,
                "image_addr": hex(frame.imageAddress),
                "code_file": frame.imageName,
            ]
        }
        let mechanism: [String: Any] = switch kind {
        case .crash: ["type": "mach", "handled": false]
        case .hang: ["type": "AppHang"]
        }
        var exception: [String: Any] = ["type": type, "value": details, "mechanism": mechanism]
        if !frames.isEmpty {
            let list: [[String: Any]] = frames.map { frame in
                [
                    "instruction_addr": hex(frame.address),
                    "image_addr": hex(frame.imageAddress),
                    "package": frame.imageName,
                    // The system names the app's own binary only sometimes, and others always.
                    "in_app": frame.imageName.isEmpty || frame.imageName == appBinary,
                ]
            }
            exception["stacktrace"] = ["frames": list, "snapshot": kind == .hang] as [String: Any]
        }
        return [
            "level": kind == .crash ? "fatal" : "error",
            "exception": ["values": [exception]],
            "debug_meta": ["images": images.keys.sorted().compactMap { images[$0] }],
            "contexts": ["os": osContext, "device": ["model": deviceModel]],
        ]
    }
}

#if canImport(MetricKit)
extension CrashReport {
    init(_ crash: MXCrashDiagnostic, at date: Date) {
        let details = [
            crash.terminationReason,
            crash.virtualMemoryRegionInfo,
            crash.exceptionCode.map { "code \($0)" },
            crash.signal.map { "signal \($0)" },
        ]
        self.init(
            kind: .crash,
            type: Self.typeName(exceptionType: crash.exceptionType?.intValue, signal: crash.signal?.intValue),
            details: details.compactMap { $0 }.joined(separator: ", "),
            appVersion: crash.applicationVersion,
            buildNumber: crash.metaData.applicationBuildVersion,
            osVersion: crash.metaData.osVersion,
            deviceModel: crash.metaData.deviceType,
            frames: Self.frames(callStackTree: crash.callStackTree.jsonRepresentation()),
            happenedAt: date
        )
    }

    /// Nil for a hang that is too short to report.
    init?(_ hang: MXHangDiagnostic, at date: Date) {
        let seconds = hang.hangDuration.converted(to: .seconds).value
        guard seconds >= Self.shortestHangSeconds else { return nil }
        self.init(
            kind: .hang,
            type: Self.hangType,
            details: Self.hangDetails(seconds: seconds),
            appVersion: hang.applicationVersion,
            buildNumber: hang.metaData.applicationBuildVersion,
            osVersion: hang.metaData.osVersion,
            deviceModel: hang.metaData.deviceType,
            frames: Self.frames(callStackTree: hang.callStackTree.jsonRepresentation()),
            happenedAt: date
        )
    }
}

/// Hands on what the system reports: a crash soon after the next start, a hang soon after it.
final class CrashReportReceiver: NSObject, MXMetricManagerSubscriber {
    private let onReport: @Sendable (CrashReport) -> Void

    init(onReport: @escaping @Sendable (CrashReport) -> Void) {
        self.onReport = onReport
        super.init()
        MXMetricManager.shared.add(self)
    }

    deinit {
        MXMetricManager.shared.remove(self)
    }

    #if os(iOS)
    func didReceive(_ payloads: [MXMetricPayload]) {}
    #endif

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            for crash in payload.crashDiagnostics ?? [] {
                onReport(CrashReport(crash, at: payload.timeStampBegin))
            }
            for hang in payload.hangDiagnostics ?? [] {
                if let report = CrashReport(hang, at: payload.timeStampBegin) { onReport(report) }
            }
        }
    }
}
#endif
