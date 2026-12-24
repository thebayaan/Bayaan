import ActivityKit
import BayaanUI
import Foundation

/// Quran Live Activity runtime mode matching `develop-ref/services/widgets/live-activity/config.ts:12-18`.
///
/// Defaults to `.off` because the iOS Lock Screen media player covers Quran recitation playback;
/// the `.surah` and `.ayah` paths remain compiled and gated so they can be re-enabled cleanly.
enum QuranLiveActivityMode: String, Hashable, Sendable {
    case off
    case surah
    case ayah
}

/// Strictly serialized ActivityKit executor preventing concurrent `Task.detached` races from
/// stranding stale or duplicate Live Activities on the Lock Screen / Dynamic Island.
private actor LiveActivityOperationQueue {
    func applyNowPlaying(state: NowPlayingActivityState, staleDate: Date?) async {
        let content = ActivityContent(state: state, staleDate: staleDate)
        let activeActivities = Activity<NowPlayingAttributes>.activities.filter {
            $0.activityState == .active || $0.activityState == .stale
        }
        if let current = activeActivities.first {
            await current.update(content)
            for extra in activeActivities.dropFirst() {
                await extra.end(nil, dismissalPolicy: .immediate)
            }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            _ = try? Activity<NowPlayingAttributes>.request(
                attributes: NowPlayingAttributes(),
                content: content,
                pushType: nil
            )
        }
    }

    func endAllNowPlaying() async {
        for activity in Activity<NowPlayingAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    func applyAdhkarSession(state: AdhkarSessionActivityState, staleDate: Date?) async {
        let content = ActivityContent(state: state, staleDate: staleDate)
        let activeActivities = Activity<AdhkarSessionAttributes>.activities.filter {
            $0.activityState == .active || $0.activityState == .stale
        }
        if let current = activeActivities.first {
            await current.update(content)
            for extra in activeActivities.dropFirst() {
                await extra.end(nil, dismissalPolicy: .immediate)
            }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            // One that ended with a delayed dismissal can still be on screen.
            await endAllAdhkar()
            _ = try? Activity<AdhkarSessionAttributes>.request(
                attributes: AdhkarSessionAttributes(),
                content: content,
                pushType: nil
            )
        }
    }

    func endAllAdhkar(dismissAt: Date? = nil) async {
        for activity in Activity<AdhkarSessionAttributes>.activities {
            if let dismissAt {
                await activity.end(nil, dismissalPolicy: .after(dismissAt))
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}

/// Production ActivityKit Live Activity manager binding `BayaanWidgetSyncBridge` payloads
/// to the shared `NowPlayingAttributes` and `AdhkarSessionAttributes` Live Activities
/// rendered by the `BayaanWidgets` extension.
///
/// Mirrors `develop-ref/services/widgets/live-activity/config.ts`:
/// - `quranLiveActivityMode` defaults to `.off` (lock screen player covers Quran playback;
///   `.surah` / `.ayah` paths stay compiled & gated).
/// - `adhkarLiveActivityEnabled` defaults to `true` (active during Adhkar audio sessions).
/// - All ActivityKit operations are strictly serialized FIFO so out-of-order updates never
///   strand zombie Live Activities.
@MainActor
final class LiveActivityManager: BayaanLiveActivityDriver {
    static let defaultQuranLiveActivityMode: QuranLiveActivityMode = .off

    private let fallbackDriver: BayaanAppGroupLiveActivityPayloadDriver
    private let quranLiveActivityMode: QuranLiveActivityMode
    private let adhkarLiveActivityEnabled: Bool
    private let operationQueue = LiveActivityOperationQueue()
    private var pendingOperationTail: Task<Void, Never>?

    private var lastNowPlaying: BayaanNowPlayingLiveActivityPayload?
    private var lastAdhkarSession: BayaanAdhkarSessionLiveActivityPayload?
    private var hasEndedNowPlayingWhenOff: Bool = false
    private var hasEndedAdhkarWhenDisabled: Bool = false

    init(
        directoryURL: URL? = BayaanWidgetSyncBridge.resolveWidgetsDirectory(),
        quranLiveActivityMode: QuranLiveActivityMode = LiveActivityManager.defaultQuranLiveActivityMode,
        adhkarLiveActivityEnabled: Bool = true
    ) {
        self.fallbackDriver = BayaanAppGroupLiveActivityPayloadDriver(directoryURL: directoryURL)
        self.quranLiveActivityMode = quranLiveActivityMode
        self.adhkarLiveActivityEnabled = adhkarLiveActivityEnabled
        // An activity left by a killed process shows a session that is no longer playing.
        enqueueOperation { queue in
            await queue.endAllAdhkar()
        }
    }

    func updateNowPlaying(_ payload: BayaanNowPlayingLiveActivityPayload?) {
        // Enforce `QURAN_LIVE_ACTIVITY_MODE = 'off'` (`config.ts:14`): end any lingering
        // Quran Live Activity once instead of enqueueing an endless Task chain every 5s.
        guard quranLiveActivityMode != .off else {
            if lastNowPlaying != nil {
                lastNowPlaying = nil
                fallbackDriver.updateNowPlaying(nil)
                hasEndedNowPlayingWhenOff = false
            }
            guard !hasEndedNowPlayingWhenOff else { return }
            hasEndedNowPlayingWhenOff = true
            enqueueOperation { queue in
                await queue.endAllNowPlaying()
            }
            return
        }

        hasEndedNowPlayingWhenOff = false
        guard payload != lastNowPlaying else { return }
        lastNowPlaying = payload
        fallbackDriver.updateNowPlaying(payload)

        guard let payload else {
            enqueueOperation { queue in
                await queue.endAllNowPlaying()
            }
            return
        }

        let ayah: NowPlayingAyah? = {
            guard quranLiveActivityMode == .ayah,
                  let number = payload.ayahNumber,
                  let count = payload.ayahCount,
                  let text = payload.ayahText,
                  !text.isEmpty
            else {
                return nil
            }
            return NowPlayingAyah(number: Int(number), count: Int(count), text: text)
        }()

        let state = NowPlayingActivityState(
            surahId: Int(payload.surahId),
            surahName: payload.surahName,
            reciterName: payload.reciterName,
            artworkFile: payload.artworkFile,
            isPlaying: payload.isPlaying,
            positionSec: payload.positionSec,
            durationSec: payload.durationSec,
            rate: payload.rate,
            anchorAt: Double(payload.anchorAtMs),
            ayah: ayah
        )

        let staleDate: Date? = payload.isPlaying
            ? max(state.wallEnd.addingTimeInterval(60), Date().addingTimeInterval(5 * 60))
            : Date().addingTimeInterval(15 * 60)

        enqueueOperation { queue in
            await queue.applyNowPlaying(state: state, staleDate: staleDate)
        }
    }

    func updateAdhkarSession(_ payload: BayaanAdhkarSessionLiveActivityPayload?) {
        guard adhkarLiveActivityEnabled else {
            if lastAdhkarSession != nil {
                lastAdhkarSession = nil
                fallbackDriver.updateAdhkarSession(nil)
                hasEndedAdhkarWhenDisabled = false
            }
            guard !hasEndedAdhkarWhenDisabled else { return }
            hasEndedAdhkarWhenDisabled = true
            enqueueOperation { queue in
                await queue.endAllAdhkar()
            }
            return
        }

        hasEndedAdhkarWhenDisabled = false
        guard payload != lastAdhkarSession else { return }
        lastAdhkarSession = payload
        fallbackDriver.updateAdhkarSession(payload)

        guard let payload else {
            enqueueOperation { queue in
                await queue.endAllAdhkar()
            }
            return
        }

        let state = AdhkarSessionActivityState(
            listTitle: payload.listTitle,
            preview: payload.preview,
            position: Int(payload.position),
            total: Int(payload.total),
            isPlaying: payload.isPlaying
        )

        // Match `AdhkarSessionLiveActivity.swift`: if app is suspended/killed while playing,
        // `staleDate` flips `context.isStale` so Lock Screen / Dynamic Island stop showing active bars.
        let staleDate = Date().addingTimeInterval(payload.isPlaying ? 10 * 60 : 15 * 60)
        enqueueOperation { queue in
            await queue.applyAdhkarSession(state: state, staleDate: staleDate)
        }
    }

    func endAdhkarSession(dismissAt: Date) {
        guard lastAdhkarSession != nil else { return }
        lastAdhkarSession = nil
        fallbackDriver.updateAdhkarSession(nil)
        enqueueOperation { queue in
            await queue.endAllAdhkar(dismissAt: dismissAt)
        }
    }

    func endAllActivities() {
        lastNowPlaying = nil
        lastAdhkarSession = nil
        hasEndedNowPlayingWhenOff = (quranLiveActivityMode == .off)
        hasEndedAdhkarWhenDisabled = !adhkarLiveActivityEnabled
        fallbackDriver.endAllActivities()
        enqueueOperation { queue in
            await queue.endAllNowPlaying()
            await queue.endAllAdhkar()
        }
    }

    // MARK: - Strict FIFO Serialization

    private func enqueueOperation(_ work: @escaping @Sendable (LiveActivityOperationQueue) async -> Void) {
        let previous = pendingOperationTail
        let queue = operationQueue
        pendingOperationTail = Task(priority: .userInitiated) {
            await previous?.value
            await work(queue)
        }
    }
}
