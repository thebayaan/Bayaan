import BayaanCoreModels
import Foundation

extension BayaanWidgetSyncBridge {
    // MARK: - Live Activities Bridge

    public func syncLiveActivities(from snapshot: WidgetSnapshotModel) {
        guard let liveActivities = snapshot.bundle?.liveActivities else {
            // Fall back to active player / adhkar session state if bundle wasn't attached.
            syncLiveActivitiesFromLiveStores()
            return
        }

        if let np = liveActivities.nowPlaying {
            liveActivityDriver.updateNowPlaying(BayaanNowPlayingLiveActivityPayload(from: np))
        } else {
            liveActivityDriver.updateNowPlaying(nil)
        }

        syncAdhkarLiveActivity()
    }

    public func syncLiveActivitiesFromLiveStores() {
        if let player,
           let track = player.playbackState.currentTrack,
           player.activeChannel != .adhkar,
           track.source != .adhkar,
           let surahId = track.surah
        {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
            let activeAyah = player.activeVerseKey?.ayah
            let surah = try? engine.surah(number: surahId)
            // As in the snapshot: the queue keeps the names of the language it was built in.
            let isUpload = track.id.hasPrefix("upload-")
            let reciter = isUpload ? nil : track.reciterId.flatMap { try? engine.reciter(id: $0) }
            let language = engine.currentLanguage()
            let payload = BayaanNowPlayingLiveActivityPayload(
                surahId: surahId,
                surahName: isUpload
                    ? track.title
                    : surah.map { M5Formatting.surahDisplayName($0, language: language) } ?? track.title,
                reciterName: reciter.map {
                    M5Formatting.reciterDisplayName($0, engine: engine, language: language)
                } ?? track.artist,
                artworkFile: track.reciterId.map { engine.widgetReciterArtworkFilename(reciterId: $0) },
                isPlaying: player.playbackState.status == .playing,
                positionSec: Double(player.timeClock.positionMs) / 1000.0,
                durationSec: Double(player.timeClock.durationMs) / 1000.0,
                rate: Double(player.playbackState.playbackRate),
                anchorAtMs: nowMs,
                ayahNumber: activeAyah,
                ayahCount: surah?.versesCount,
                ayahText: nil,
                deepLink: "bayaan://player"
            )
            liveActivityDriver.updateNowPlaying(payload)
        } else {
            liveActivityDriver.updateNowPlaying(nil)
        }

        syncAdhkarLiveActivity()
    }

    /// Reads the session when it runs, so queued calls collapse. The session comes from
    /// `AdhkarPlaybackCoordinator`, which clears it on stop and at the end of the list; the audio
    /// engine keeps its last adhkar queue after both.
    @discardableResult
    func syncAdhkarLiveActivity() -> Task<Void, Never> {
        enqueueAdhkarActivityWork { bridge in
            await bridge.reconcileAdhkarActivity(
                session: AdhkarPlaybackCoordinator.shared.session,
                nowMs: Self.currentEpochMs()
            )
        }
    }

    func enqueueAdhkarActivityWork(
        _ work: @escaping @MainActor (BayaanWidgetSyncBridge) async -> Void
    ) -> Task<Void, Never> {
        let previous = adhkarActivityChain
        let task = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { return }
            await work(self)
        }
        adhkarActivityChain = task
        return task
    }

    func reconcileAdhkarActivity(session: AdhkarPlaybackSessionModel?, nowMs: Int64) async {
        let channel = player?.activeChannel
        let plan = adhkarActivityPlanner.plan(
            session: session,
            otherSourceActive: channel == .main || channel == .mushaf,
            nowMs: nowMs
        )
        let staleAtMs = session.map { AdhkarActivityPlanner.staleAtMs(session: $0, nowMs: nowMs) } ?? nowMs
        let staleDate = Self.date(epochMs: staleAtMs)
        switch plan {
        case let .start(key, payload):
            let result = await liveActivityDriver.startAdhkarSession(payload, staleDate: staleDate)
            adhkarActivityPlanner.didStart(key, payload, result: result, nowMs: nowMs)
        case let .update(key, payload):
            let succeeded = await liveActivityDriver.updateAdhkarSession(payload, staleDate: staleDate)
            adhkarActivityPlanner.didUpdate(key, payload, succeeded: succeeded, nowMs: nowMs)
        case .end:
            await liveActivityDriver.endAdhkarSession(dismissAt: nil)
            adhkarActivityPlanner.didEnd()
        case .nothing:
            break
        }
        scheduleAdhkarActivityTimer(session: session)
    }

    private func scheduleAdhkarActivityTimer(session: AdhkarPlaybackSessionModel?) {
        adhkarActivityTimer?.cancel()
        adhkarActivityTimer = nil
        guard let dueAtMs = adhkarActivityPlanner.nextCheckAtMs(session: session) else { return }
        let delayMs = max(0, dueAtMs - Self.currentEpochMs())
        adhkarActivityTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled else { return }
            self?.syncAdhkarLiveActivity()
        }
    }

    /// The timer does not run in a suspended app, so a paused activity is ended on the way to the
    /// background and ActivityKit removes it when the 15 minutes are over. Play starts a new one.
    func endPausedAdhkarActivity(session: AdhkarPlaybackSessionModel?) async {
        guard adhkarActivityPlanner.isLive, let session, session.status == .paused else { return }
        let dismissAtMs = session.lastActiveAtMs + AdhkarActivityPlanner.pausedEndMs
        await liveActivityDriver.endAdhkarSession(dismissAt: Self.date(epochMs: dismissAtMs))
        adhkarActivityPlanner.didEnd()
        scheduleAdhkarActivityTimer(session: session)
    }

    private static func currentEpochMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000.0)
    }

    private static func date(epochMs: Int64) -> Date {
        Date(timeIntervalSince1970: Double(epochMs) / 1000.0)
    }
}
