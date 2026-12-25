import Foundation

/// One stay in the app, from which Sentry counts how many are free of crashes. As in Sentry's SDK, a return
/// within 30 seconds goes on with the same one.
struct SentrySession: Equatable, Codable, Sendable {
    enum Status: String, Codable, Sendable {
        case ok
        case exited
        case crashed
    }

    static let longestBreak: TimeInterval = 30

    let id: String
    let startedAt: Date
    let releaseTag: String
    var errors = 0
    var leftAt: Date?

    init(startedAt: Date, releaseTag: String) {
        id = UUID().uuidString.lowercased()
        self.startedAt = startedAt
        self.releaseTag = releaseTag
    }

    /// What Sentry is told when the session starts or ends.
    struct Update: Equatable, Codable, Sendable {
        let session: SentrySession
        let status: Status
        let at: Date
        let isFirst: Bool

        func sentryFields(environment: String, userId: String) -> [String: Any] {
            func text(_ date: Date) -> String {
                date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
            }
            var fields: [String: Any] = [
                "sid": session.id,
                "init": isFirst,
                "started": text(session.startedAt),
                "timestamp": text(at),
                "status": status.rawValue,
                "errors": session.errors + (status == .crashed ? 1 : 0),
                "attrs": ["release": session.releaseTag, "environment": environment],
            ]
            if !userId.isEmpty { fields["did"] = userId }
            if status != .ok { fields["duration"] = max(0, at.timeIntervalSince(session.startedAt)) }
            return fields
        }
    }
}
