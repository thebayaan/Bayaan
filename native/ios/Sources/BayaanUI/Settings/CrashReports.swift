import Foundation
#if canImport(MetricKit)
import MetricKit
#endif

/// A crash of an earlier launch. The process that crashes cannot report it, so the system does at the
/// next start, as the Sentry SDK of the React Native app did with its own handler.
public struct CrashReport: Equatable, Codable, Sendable {
    public struct Frame: Equatable, Codable, Sendable {
        public let address: UInt64
        public let imageAddress: UInt64
        public let imageName: String
        public let imageUUID: String
    }

    /// What kind of crash, such as "EXC_BREAKPOINT".
    public let type: String
    public let details: String
    /// The version that crashed. The app can be a newer one by the time of the report.
    public let appVersion: String
    public let buildNumber: String
    public let osVersion: String
    public let deviceModel: String
    /// The thread that crashed, from its first caller to where it stopped, as Sentry orders them.
    public let frames: [Frame]
    public let crashedAt: Date
}

extension CrashReport {
    /// The first names are those of `mach/exception_types.h`.
    static func typeName(exceptionType: Int?, signal: Int?) -> String {
        let exceptions = [
            1: "EXC_BAD_ACCESS", 2: "EXC_BAD_INSTRUCTION", 3: "EXC_ARITHMETIC", 4: "EXC_EMULATION",
            5: "EXC_SOFTWARE", 6: "EXC_BREAKPOINT", 10: "EXC_CRASH", 11: "EXC_RESOURCE", 12: "EXC_GUARD",
        ]
        if let exceptionType, let name = exceptions[exceptionType] { return name }
        return signal.map { "Signal \($0)" } ?? "Crash"
    }

    /// Reads the thread that crashed from the JSON of an `MXCallStackTree`.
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
                let subFrames: [Node]?
            }

            let callStacks: [Stack]
        }
        guard let tree = try? JSONDecoder().decode(Tree.self, from: callStackTree),
              let crashed = tree.callStacks.first(where: { $0.threadAttributed == true }) ?? tree.callStacks.first
        else { return [] }

        // The outermost node is where the thread stopped, and each node holds its caller.
        var frames: [Frame] = []
        var next = crashed.callStackRootFrames.first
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
            next = node.subFrames?.first
        }
        return frames.reversed()
    }

    private static let maxFrames = 200

    /// What Sentry needs beside the message to name the functions and to group equal crashes.
    var sentryFields: [String: Any] {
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
        var exception: [String: Any] = [
            "type": type,
            "value": details,
            "mechanism": ["type": "MetricKit", "handled": false],
        ]
        if !frames.isEmpty {
            exception["stacktrace"] = ["frames": frames.map { frame in
                [
                    "instruction_addr": hex(frame.address),
                    "image_addr": hex(frame.imageAddress),
                    "package": frame.imageName,
                ]
            }]
        }
        return [
            "level": "fatal",
            "exception": ["values": [exception]],
            "debug_meta": ["images": images.keys.sorted().compactMap { images[$0] }],
            "contexts": [
                "os": ["raw_description": osVersion],
                "device": ["model": deviceModel],
            ],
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
            type: Self.typeName(exceptionType: crash.exceptionType?.intValue, signal: crash.signal?.intValue),
            details: details.compactMap { $0 }.joined(separator: ", "),
            appVersion: crash.applicationVersion,
            buildNumber: crash.metaData.applicationBuildVersion,
            osVersion: crash.metaData.osVersion,
            deviceModel: crash.metaData.deviceType,
            frames: Self.frames(callStackTree: crash.callStackTree.jsonRepresentation()),
            crashedAt: date
        )
    }
}

/// Hands on the crashes that the system reports, soon after the start that follows them.
final class CrashReportReceiver: NSObject, MXMetricManagerSubscriber {
    private let onCrash: @Sendable (CrashReport) -> Void

    init(onCrash: @escaping @Sendable (CrashReport) -> Void) {
        self.onCrash = onCrash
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
                onCrash(CrashReport(crash, at: payload.timeStampEnd))
            }
        }
    }
}
#endif
