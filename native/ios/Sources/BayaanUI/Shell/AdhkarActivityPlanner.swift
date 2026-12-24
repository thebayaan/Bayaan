import BayaanCoreModels
import Foundation

// MARK: - Adhkar Live Activity Policy

/// Adhkar activity policy of `planAdhkarActivity.ts`: what to ask ActivityKit for given what was
/// last sent, and how each result changes that memory.
struct AdhkarActivityPlanner {
    /// A paused session's activity ends this long after the pause (`ADHKAR_PAUSED_END_MS`).
    static let pausedEndMs: Int64 = 15 * 60 * 1_000
    /// A playing activity goes stale this long after its last update (`ADHKAR_PLAYING_STALE_MS`).
    static let playingStaleMs: Int64 = 10 * 60 * 1_000
    /// A single dhikr on repeat never changes what is shown, so its activity is sent again this
    /// long before it would go stale and read as paused (`ADHKAR_STALE_REFRESH_MARGIN_MS`).
    static let staleRefreshMarginMs: Int64 = 2 * 60 * 1_000

    /// A single session also keys on its dhikr: another card in the list starts a new session.
    struct SessionKey: Hashable {
        let listId: String
        let mode: AdhkarPlaybackModeModel
        let dhikrId: String?

        init(_ session: AdhkarPlaybackSessionModel) {
            listId = session.listId
            mode = session.mode
            let index = Int(session.index)
            dhikrId = session.mode == .single && session.items.indices.contains(index)
                ? session.items[index].dhikrId
                : nil
        }
    }

    enum Plan: Equatable {
        case start(SessionKey, BayaanAdhkarSessionLiveActivityPayload)
        case update(SessionKey, BayaanAdhkarSessionLiveActivityPayload)
        case end
        case nothing
    }

    private struct Shown {
        let key: SessionKey
        let payload: BayaanAdhkarSessionLiveActivityPayload
        let sentAtMs: Int64
    }

    private var shown: Shown?
    /// The session whose activity was dismissed or refused; not started again until the session
    /// changes or ends.
    private var suppressedSession: SessionKey?

    var isLive: Bool { shown != nil }

    mutating func plan(
        session: AdhkarPlaybackSessionModel?,
        otherSourceActive: Bool,
        nowMs: Int64
    ) -> Plan {
        guard let session, let payload = Self.payload(for: session) else {
            suppressedSession = nil
            return isLive ? .end : .nothing
        }
        let key = SessionKey(session)
        let isPaused = session.status == .paused
        guard let shown else {
            guard session.status == .playing, key != suppressedSession else { return .nothing }
            return .start(key, payload)
        }
        if isPaused, otherSourceActive || nowMs - session.lastActiveAtMs >= Self.pausedEndMs {
            return .end
        }
        let isUnchanged = shown.key == key && shown.payload == payload
        if isUnchanged, isPaused || nowMs < Self.refreshDueAtMs(shown) { return .nothing }
        return .update(key, payload)
    }

    mutating func didStart(
        _ key: SessionKey,
        _ payload: BayaanAdhkarSessionLiveActivityPayload,
        result: BayaanLiveActivityStartResult,
        nowMs: Int64
    ) {
        switch result {
        case .started, .updated:
            shown = Shown(key: key, payload: payload, sentAtMs: nowMs)
            suppressedSession = nil
        case .deferred:
            shown = nil
        case .failed:
            shown = nil
            suppressedSession = key
        }
    }

    mutating func didUpdate(
        _ key: SessionKey,
        _ payload: BayaanAdhkarSessionLiveActivityPayload,
        succeeded: Bool,
        nowMs: Int64
    ) {
        shown = succeeded ? Shown(key: key, payload: payload, sentAtMs: nowMs) : nil
        suppressedSession = succeeded ? nil : key
    }

    mutating func didEnd() {
        shown = nil
        suppressedSession = nil
    }

    /// When the plan changes without the session changing: the end of a long pause or the refresh.
    func nextCheckAtMs(session: AdhkarPlaybackSessionModel?) -> Int64? {
        guard let shown, let session else { return nil }
        return session.status == .paused
            ? session.lastActiveAtMs + Self.pausedEndMs
            : Self.refreshDueAtMs(shown)
    }

    static func staleAtMs(session: AdhkarPlaybackSessionModel, nowMs: Int64) -> Int64 {
        session.status == .paused ? session.lastActiveAtMs + pausedEndMs : nowMs + playingStaleMs
    }

    private static func refreshDueAtMs(_ shown: Shown) -> Int64 {
        shown.sentAtMs + playingStaleMs - staleRefreshMarginMs
    }

    private static func payload(
        for session: AdhkarPlaybackSessionModel
    ) -> BayaanAdhkarSessionLiveActivityPayload? {
        let index = Int(session.index)
        guard session.items.indices.contains(index) else { return nil }
        return BayaanAdhkarSessionLiveActivityPayload(
            listTitle: session.listTitle,
            preview: session.items[index].preview,
            position: session.index + 1,
            total: UInt32(session.items.count),
            // Loading between tracks reads as playing, so the activity does not flash.
            isPlaying: session.status != .paused,
            deepLink: "bayaan://adhkar-playing"
        )
    }
}
