import BayaanCoreModels
import Foundation

extension BayaanAudioPlayer {
    // MARK: - Rust-Driven Sleep Timer (Wall-Clock Deadline Persistence)

    func startSleepTimerPollingTask() {
        sleepTimerTask?.cancel()
        sleepTimerTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                self.syncSleepTimerWithWallClock()
            }
        }
    }

    public func setSleepTimer(minutes: Int) {
        let clamped = max(1, min(240, minutes))
        sleepTimerTask?.cancel()
        let nowMs = clockMsProvider()
        let deadlineMs = nowMs + Int64(clamped) * 60_000
        sleepTimerDeadline = Date(timeIntervalSince1970: Double(deadlineMs) / 1000.0)
        sleepTimerLastSyncedMs = nowMs
        persistSleepTimerPreference(
            PersistedSleepTimer(mode: "countdown", minutes: clamped, deadlineEpochMs: deadlineMs)
        )

        if let transition = try? engine.audioSetSleepTimerM4(mode: .minutes(UInt32(clamped))) {
            applyOwnedUnifiedTransition(transition)
        } else {
            sleepTimerMode = .countdown(minutes: clamped)
            sleepTimerRemainingSeconds = clamped * 60
            isSleepTimerActive = true
            sleepTimerDisplayMinutes = clamped
            sleepTimerSubMinuteSeconds = nil
        }

        startSleepTimerPollingTask()
    }

    public func setSleepTimerEndOfSurah() {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerDeadline = nil
        sleepTimerLastSyncedMs = 0
        persistSleepTimerPreference(
            PersistedSleepTimer(mode: "endOfSurah", minutes: nil, deadlineEpochMs: nil)
        )
        if let transition = try? engine.audioSetSleepTimerM4(mode: .endOfSurah) {
            applyOwnedUnifiedTransition(transition)
        } else {
            sleepTimerMode = .endOfSurah
            sleepTimerRemainingSeconds = nil
            isSleepTimerActive = true
            sleepTimerDisplayMinutes = nil
            sleepTimerSubMinuteSeconds = nil
        }
    }

    public func cancelSleepTimer() {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerDeadline = nil
        sleepTimerLastSyncedMs = 0
        clearSleepTimerPreference()
        if let transition = try? engine.audioSetSleepTimerM4(mode: nil) {
            applyOwnedUnifiedTransition(transition)
        } else {
            sleepTimerMode = .off
            sleepTimerRemainingSeconds = nil
            isSleepTimerActive = false
            sleepTimerDisplayMinutes = nil
            sleepTimerSubMinuteSeconds = nil
            selectedSleepTimerOption = nil
        }
    }

    /// Deterministic 1-second step (preserved for tight-loop unit tests and manual stepping).
    public func tickSleepTimerOneSecond() {
        guard case .countdown = sleepTimerMode else { return }
        if sleepTimerLastSyncedMs > 0 {
            sleepTimerLastSyncedMs &+= 1_000
        }
        advanceSleepTimer(elapsedMs: 1_000)
    }

    /// Wall-clock deadline synchronization used by the background polling task and
    /// `UIApplication.willEnterForegroundNotification` so iOS low-power / background throttling
    /// never stalls or drifts the countdown (`D2-06`).
    public func syncSleepTimerWithWallClock(nowEpochMs: Int64? = nil) {
        guard case .countdown = sleepTimerMode else { return }
        let currentMs = nowEpochMs ?? clockMsProvider()
        let elapsedMs: UInt64
        if let deadline = sleepTimerDeadline {
            let deadlineMs = Int64(deadline.timeIntervalSince1970 * 1000.0)
            if sleepTimerLastSyncedMs > 0 && currentMs > sleepTimerLastSyncedMs {
                elapsedMs = UInt64(currentMs - sleepTimerLastSyncedMs)
                sleepTimerLastSyncedMs = currentMs
            } else if currentMs >= deadlineMs {
                let fallbackRemaining = UInt64(max(1, sleepTimerRemainingSeconds ?? 1)) * 1_000
                elapsedMs = fallbackRemaining
                sleepTimerLastSyncedMs = currentMs
            } else {
                return
            }
        } else {
            elapsedMs = 1_000
        }
        guard elapsedMs > 0 else { return }
        advanceSleepTimer(elapsedMs: elapsedMs)
    }

    private func advanceSleepTimer(elapsedMs: UInt64) {
        guard case .countdown = sleepTimerMode, elapsedMs > 0 else { return }
        if let transition = try? engine.audioOnSleepTimerTick(elapsedMs: elapsedMs) {
            if transition.effects.isEmpty {
                // Non-expiring countdown tick: project state with strict equality guards
                // without broadcasting an unnecessary coordinator transition.
                syncPublishedState(from: transition)
            } else {
                applyOwnedUnifiedTransition(transition)
            }
            if transition.sleepTimer == nil {
                backend.forgetInterruption()
                sleepTimerTask?.cancel()
                sleepTimerTask = nil
                sleepTimerDeadline = nil
                sleepTimerLastSyncedMs = 0
                clearSleepTimerPreference()
            }
            return
        }
        guard let remaining = sleepTimerRemainingSeconds else { return }
        let elapsedSec = max(1, Int((elapsedMs + 500) / 1_000))
        if remaining <= elapsedSec {
            backend.forgetInterruption()
            cancelSleepTimer()
            dispatch(.pause)
            if ambientMixer.isMasterEnabled && !ambientMixer.isFadingOut {
                ambientMixer.fadeOut(durationMs: AmbientSoundsMixer.defaultFadeDurationMs, disableAfter: false)
            }
        } else {
            let nextSec = remaining - elapsedSec
            sleepTimerRemainingSeconds = nextSec
            if nextSec >= 60 {
                let mins = max(1, Int(ceil(Double(nextSec) / 60.0)))
                if sleepTimerDisplayMinutes != mins { sleepTimerDisplayMinutes = mins }
                if sleepTimerSubMinuteSeconds != nil { sleepTimerSubMinuteSeconds = nil }
            } else {
                if sleepTimerDisplayMinutes != nil { sleepTimerDisplayMinutes = nil }
                if sleepTimerSubMinuteSeconds != nextSec { sleepTimerSubMinuteSeconds = nextSec }
            }
        }
    }
}
