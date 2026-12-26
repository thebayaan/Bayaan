import BayaanCoreModels
import Foundation
#if os(iOS) && canImport(UIKit)
import UIKit
#endif

extension BayaanWidgetSyncBridge {
    // MARK: - Drain Pending Widget Tasbeeh (`drainPendingWidgetTasbeehDetailed`)

    /// Off-main Tasbeeh reconciliation: acquires bounded non-blocking `flock(LOCK_EX | LOCK_NB)` on
    /// `queueLockQueue`, runs Rust reconciliation off `@MainActor`, and hops back only to publish state.
    @discardableResult
    public func drainPendingTasbeehAsync(
        time: LocalTimeContext = .now()
    ) async -> TasbeehReconciliationReportModel? {
        let suiteName = appGroupSuiteName
        let overrideContainer = overrideContainerURL
        let engineRef = engine

        let pendingJson: String? = await Self.withQueueLockAsync(
            suiteName: suiteName,
            overrideContainerURL: overrideContainer
        ) {
            guard let defaults = UserDefaults(suiteName: suiteName) else { return nil }
            let raw = defaults.string(forKey: BayaanWidgetAppGroup.pendingTasbeehKey)
            defaults.removeObject(forKey: BayaanWidgetAppGroup.pendingTasbeehKey)
            return raw?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? raw : nil
        } ?? nil

        guard let pendingJson else { return nil }
        let report = await Task.detached(priority: .utility) {
            try? engineRef.drainPendingWidgetTasbeehDetailed(pendingJson: pendingJson, time: time)
        }.value

        guard let report else {
            _ = await Self.withQueueLockAsync(
                suiteName: suiteName,
                overrideContainerURL: overrideContainer
            ) {
                guard let defaults = UserDefaults(suiteName: suiteName) else { return }
                Self.restorePendingTasbeeh(pendingJson, in: defaults)
            }
            return nil
        }

        lastTasbeehReconciliation = report
        if report.appliedIncrements > 0 || report.resetsApplied > 0 {
            scheduleSync(changedKinds: [.tasbeeh, .bayaanNow], delayMilliseconds: 0)
        }
        return report
    }

    @discardableResult
    public func drainPendingTasbeeh(time: LocalTimeContext = .now()) -> TasbeehReconciliationReportModel? {
        // Atomically read-and-clear inside a bounded non-blocking `flock` (`LOCK_EX | LOCK_NB`)
        // to eliminate both the TOCTOU lost-update race and main-thread watchdog deadlocks.
        let pendingJson: String? = withQueueLock {
            guard let defaults else { return nil }
            let raw = defaults.string(forKey: BayaanWidgetAppGroup.pendingTasbeehKey)
            defaults.removeObject(forKey: BayaanWidgetAppGroup.pendingTasbeehKey)
            return raw?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? raw : nil
        } ?? nil

        guard let pendingJson else { return nil }
        guard let report = try? engine.drainPendingWidgetTasbeehDetailed(pendingJson: pendingJson, time: time) else {
            _ = withQueueLock {
                guard let defaults else { return }
                Self.restorePendingTasbeeh(pendingJson, in: defaults)
            }
            return nil
        }

        lastTasbeehReconciliation = report

        if report.appliedIncrements > 0 || report.resetsApplied > 0 {
            scheduleSync(changedKinds: [.tasbeeh, .bayaanNow], delayMilliseconds: 0)
        }
        return report
    }

    /// Puts the taps of a failed drain back in front of the ones made since. Call it with the queue lock held.
    nonisolated static func restorePendingTasbeeh(_ pendingJson: String, in defaults: UserDefaults) {
        func entries(_ json: String?) -> [Any]? {
            json.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [Any] }
        }
        let key = BayaanWidgetAppGroup.pendingTasbeehKey
        guard let newer = entries(defaults.string(forKey: key)), !newer.isEmpty else {
            defaults.set(pendingJson, forKey: key)
            return
        }
        // A queue that is not a list can never be counted; the newer taps can.
        guard let older = entries(pendingJson),
              let merged = try? JSONSerialization.data(withJSONObject: older + newer)
        else { return }
        defaults.set(String(decoding: merged, as: UTF8.self), forKey: key)
    }

    // MARK: - Drain Pending Widget Analytics Events (`widgets.pendingEvents`, `M9-M2`)

    @discardableResult
    public func drainPendingEventsAsync() async -> [WidgetPendingEventModel] {
        guard isAnalyticsReadyToCapture?() ?? false else {
            return []
        }
        let suiteName = appGroupSuiteName
        let overrideContainer = overrideContainerURL
        let engineRef = engine

        let rawJson: String? = await Self.withQueueLockAsync(
            suiteName: suiteName,
            overrideContainerURL: overrideContainer
        ) {
            guard let defaults = UserDefaults(suiteName: suiteName) else { return nil }
            let raw = defaults.string(forKey: BayaanWidgetAppGroup.pendingEventsKey)
            defaults.removeObject(forKey: BayaanWidgetAppGroup.pendingEventsKey)
            return raw?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? raw : nil
        } ?? nil

        guard let rawJson else { return [] }
        let events = await Task.detached(priority: .utility) {
            engineRef.widgetParsePendingEvents(rawJson: rawJson)
        }.value
        guard !events.isEmpty else { return [] }
        lastPendingEventsDrainedCount += events.count
        for event in events {
            onWidgetPendingEvent?(event)
        }
        return events
    }

    /// Drains queued widget completion analytics events (e.g. `adhkar_session_completed`) once
    /// analytics consent hydration is complete (`syncConfiguredWidgets.ts:167-181`).
    @discardableResult
    public func drainPendingEvents() -> [WidgetPendingEventModel] {
        guard isAnalyticsReadyToCapture?() ?? false else {
            return []
        }
        let rawJson: String? = withQueueLock {
            guard let defaults else { return nil }
            let raw = defaults.string(forKey: BayaanWidgetAppGroup.pendingEventsKey)
            defaults.removeObject(forKey: BayaanWidgetAppGroup.pendingEventsKey)
            return raw?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? raw : nil
        } ?? nil
        guard let rawJson else { return [] }
        let events = engine.widgetParsePendingEvents(rawJson: rawJson)
        guard !events.isEmpty else { return [] }
        lastPendingEventsDrainedCount += events.count
        for event in events {
            onWidgetPendingEvent?(event)
        }
        return events
    }

    // MARK: - Drain Queued Widget Commands (`planWidgetCommandDrain`)

    private struct ExtractedWidgetCommands: Sendable {
        let rawJson: String
        let handledThrough: Int64
    }

    /// Off-main re-entrant drain of `widgets.commandQueue`: acquires non-blocking `flock` on
    /// `queueLockQueue`, plans drain in Rust off-main, executes playback commands on `@MainActor`,
    /// then advances `commandsHandledThrough` watermark off-main strictly after execution.
    public func drainQueuedCommandsAsync(nowMs: Int64? = nil) async {
        if isDrainingCommands {
            needsAnotherCommandDrain = true
            return
        }
        isDrainingCommands = true
        var takenThroughMs: Int64 = 0
        var didExecute = false
        var forceContinueListeningReload = false

        repeat {
            needsAnotherCommandDrain = false
            let suiteName = appGroupSuiteName
            let overrideContainer = overrideContainerURL
            let engineRef = engine

            let extracted: ExtractedWidgetCommands? = await Self.withQueueLockAsync(
                suiteName: suiteName,
                overrideContainerURL: overrideContainer
            ) {
                guard let defaults = UserDefaults(suiteName: suiteName) else { return nil }
                let raw = defaults.string(forKey: BayaanWidgetAppGroup.commandQueueKey) ?? ""
                guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                let handled = Int64(defaults.double(forKey: BayaanWidgetAppGroup.commandsHandledThroughKey))
                defaults.removeObject(forKey: BayaanWidgetAppGroup.commandQueueKey)
                return ExtractedWidgetCommands(rawJson: raw, handledThrough: handled)
            } ?? nil

            if let extracted {
                let currentMs = nowMs ?? Int64(Date().timeIntervalSince1970 * 1000.0)
                let plan = await Task.detached(priority: .utility) {
                    engineRef.planWidgetCommandDrain(
                        commandsJson: extracted.rawJson,
                        nowMs: currentMs,
                        maxAgeMs: BayaanWidgetAppGroup.commandMaxAgeMs
                    )
                }.value

                for command in plan.commands {
                    execute(command: command)
                }
                lastCommandsExecutedCount += plan.commands.count
                takenThroughMs = max(takenThroughMs, plan.handledThroughMs)
                didExecute = didExecute || !plan.commands.isEmpty
                forceContinueListeningReload = forceContinueListeningReload || plan.forceContinueListeningReload
            }

            if didExecute {
                await waitForBackgroundPlaybackStart()
            }
            // Another drain request ends the wait early, so go round again before any intent may
            // return: the request can be for a command that was already taken.
            if needsAnotherCommandDrain { continue }

            if takenThroughMs > 0 {
                let watermark = Double(takenThroughMs)
                _ = await Self.withQueueLockAsync(
                    suiteName: suiteName,
                    overrideContainerURL: overrideContainer
                ) {
                    guard let defaults = UserDefaults(suiteName: suiteName) else { return }
                    let current = defaults.double(forKey: BayaanWidgetAppGroup.commandsHandledThroughKey)
                    if watermark > current {
                        defaults.set(watermark, forKey: BayaanWidgetAppGroup.commandsHandledThroughKey)
                    }
                }
            }
        } while needsAnotherCommandDrain

        isDrainingCommands = false
        if forceContinueListeningReload {
            let cascade = engine.widgetExpandReloadCascades(kinds: [.continueListening])
            scheduleSync(changedKinds: cascade.widgets, delayMilliseconds: 0)
        } else if didExecute {
            scheduleSync(delayMilliseconds: 150)
        }
    }

    /// The watermark lets the waiting intent return, and iOS may then suspend an app that it
    /// launched in the background, so hold the watermark until the audio has started.
    private func waitForBackgroundPlaybackStart() async {
        #if os(iOS) && canImport(UIKit)
        let deadline = Date().addingTimeInterval(8)
        let startPositionMs = player?.timeClock.positionMs
        while Date() < deadline, !Task.isCancelled, !needsAnotherCommandDrain {
            guard UIApplication.shared.applicationState != .active, let player else { return }
            switch player.currentPlaybackStatus {
            case .loading, .buffering:
                break
            case .playing where player.timeClock.positionMs == startPositionMs:
                // A resume reads as playing at once, before the restored track has loaded.
                break
            default:
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        #endif
    }

    /// Re-entrant drain of `widgets.commandQueue` using bounded non-blocking POSIX `flock` and Rust's
    /// `planWidgetCommandDrain` (60s staleness drop + monotonic `commandsHandledThrough` watermark).
    public func drainQueuedCommands(nowMs: Int64? = nil) {
        if isDrainingCommands {
            needsAnotherCommandDrain = true
            return
        }
        isDrainingCommands = true
        defer {
            isDrainingCommands = false
            if needsAnotherCommandDrain {
                needsAnotherCommandDrain = false
                drainQueuedCommands(nowMs: nowMs)
            }
        }

        let extracted: ExtractedWidgetCommands? = withQueueLock {
            guard let defaults else { return nil }
            let raw = defaults.string(forKey: BayaanWidgetAppGroup.commandQueueKey) ?? ""
            guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let handled = Int64(defaults.double(forKey: BayaanWidgetAppGroup.commandsHandledThroughKey))
            defaults.removeObject(forKey: BayaanWidgetAppGroup.commandQueueKey)
            return ExtractedWidgetCommands(rawJson: raw, handledThrough: handled)
        } ?? nil

        guard let extracted else { return }
        let currentMs = nowMs ?? Int64(Date().timeIntervalSince1970 * 1000.0)
        let plan = engine.planWidgetCommandDrain(
            commandsJson: extracted.rawJson,
            nowMs: currentMs,
            maxAgeMs: BayaanWidgetAppGroup.commandMaxAgeMs
        )

        // Advance handled watermark strictly AFTER executing commands (`syncWidgets.ts:230-235`
        // `finally` block) so `WidgetCommandQueue.waitUntilHandled` never releases iOS to suspend
        // the backgrounded process before playback starts — while still advancing for stale drops.
        let nextWatermark = max(extracted.handledThrough, plan.handledThroughMs)
        defer {
            if nextWatermark > extracted.handledThrough {
                _ = withQueueLock {
                    guard let defaults else { return }
                    let current = defaults.double(forKey: BayaanWidgetAppGroup.commandsHandledThroughKey)
                    if Double(nextWatermark) > current {
                        defaults.set(Double(nextWatermark), forKey: BayaanWidgetAppGroup.commandsHandledThroughKey)
                    }
                }
            }
        }

        for command in plan.commands {
            execute(command: command)
        }
        lastCommandsExecutedCount += plan.commands.count

        if plan.forceContinueListeningReload {
            let cascade = engine.widgetExpandReloadCascades(kinds: [.continueListening])
            scheduleSync(changedKinds: cascade.widgets, delayMilliseconds: 0)
        } else if !plan.commands.isEmpty {
            scheduleSync(delayMilliseconds: 150)
        }
    }
}
