import Foundation

/// The product events of `services/analytics/events.ts`, with RN's names, property names and value types.
/// No event carries audio, recognised words, or file, upload, playlist or note text.
public struct BayaanAnalyticsEvent: Equatable, Sendable {
    public let name: String
    public let properties: [String: AnalyticsPropertyValue]

    private init(_ name: String, _ properties: [String: AnalyticsPropertyValue]) {
        self.name = name
        self.properties = properties
    }
}

// MARK: - Listening

extension BayaanAnalyticsEvent {
    enum SkipDirection: String, Sendable {
        case next
        case prev
    }

    static func playbackStarted(
        _ listen: PlaybackAnalyticsTracker.Listen,
        isAutoplay: Bool,
        positionMs: Int
    ) -> Self {
        var properties = listen.properties
        properties["rewayah_id"] = .string(listen.rewayahId)
        properties["source"] = .string(isAutoplay ? "autoplay" : "queue")
        properties["position_ms"] = .int(positionMs)
        return Self("playback_started", properties)
    }

    static func playbackPaused(_ listen: PlaybackAnalyticsTracker.Listen, positionMs: Int, listenedMs: Int) -> Self {
        var properties = listen.properties
        properties["position_ms"] = .int(positionMs)
        properties["listened_ms"] = .int(listenedMs)
        return Self("playback_paused", properties)
    }

    static func playbackResumed(_ listen: PlaybackAnalyticsTracker.Listen, positionMs: Int) -> Self {
        var properties = listen.properties
        properties["position_ms"] = .int(positionMs)
        return Self("playback_resumed", properties)
    }

    static func playbackCompleted(
        _ listen: PlaybackAnalyticsTracker.Listen,
        durationMs: Int,
        listenedMs: Int
    ) -> Self {
        var properties = listen.properties
        properties["duration_ms"] = .int(durationMs)
        properties["listened_ms"] = .int(listenedMs)
        let pct = durationMs > 0 ? Int((Double(listenedMs) / Double(durationMs) * 100).rounded()) : 100
        properties["completion_pct"] = .int(pct)
        return Self("playback_completed", properties)
    }

    static func playbackSkipped(
        _ listen: PlaybackAnalyticsTracker.Listen,
        positionMs: Int,
        listenedMs: Int,
        direction: SkipDirection
    ) -> Self {
        var properties = listen.properties
        properties["position_ms"] = .int(positionMs)
        properties["listened_ms"] = .int(listenedMs)
        properties["direction"] = .string(direction.rawValue)
        return Self("playback_skipped", properties)
    }

    static func playbackSeeked(surahId: Int, fromMs: Int, toMs: Int) -> Self {
        Self("playback_seeked", ["surah_id": .int(surahId), "from_ms": .int(fromMs), "to_ms": .int(toMs)])
    }

    static func meaningfulListen(_ listen: PlaybackAnalyticsTracker.Listen) -> Self {
        var properties = listen.properties
        properties["rewayah_id"] = .string(listen.rewayahId)
        return Self("meaningful_listen", properties)
    }

    static func rateChanged(from oldRate: Float, to newRate: Float) -> Self {
        func number(_ rate: Float) -> AnalyticsPropertyValue { .double((Double(rate) * 1_000).rounded() / 1_000) }
        return Self("rate_changed", ["old_rate": number(oldRate), "new_rate": number(newRate)])
    }
}

// MARK: - Mushaf

extension BayaanAnalyticsEvent {
    static func mushafPageOpened(pageNumber: Int, surahId: Int, juzNumber: Int) -> Self {
        Self("mushaf_page_opened", [
            "page_number": .int(pageNumber),
            "surah_id": .int(surahId),
            "juz_number": .int(juzNumber),
        ])
    }

    static func mushafPageRead(pageNumber: Int, durationMs: Int, surahId: Int) -> Self {
        Self("mushaf_page_read", [
            "page_number": .int(pageNumber),
            "duration_ms": .int(durationMs),
            "surah_id": .int(surahId),
        ])
    }

    static func mushafSessionEnded(pagesOpened: Int, pagesRead: Int, totalDurationMs: Int) -> Self {
        Self("mushaf_session_ended", [
            "pages_opened": .int(pagesOpened),
            "pages_read": .int(pagesRead),
            "total_duration_ms": .int(totalDurationMs),
        ])
    }
}

// MARK: - Feature Usage

extension BayaanAnalyticsEvent {
    enum PlaylistAction: String, Sendable {
        case create
        case addTrack = "add_track"
        case removeTrack = "remove_track"
    }

    static func reciterSelected(reciterId: String, reciterName: String) -> Self {
        Self("reciter_selected", ["reciter_id": .string(reciterId), "reciter_name": .string(reciterName)])
    }

    static func downloadStarted(surahId: Int, reciterId: String) -> Self {
        Self("download_started", ["surah_id": .int(surahId), "reciter_id": .string(reciterId)])
    }

    static func downloadCompleted(surahId: Int, reciterId: String, fileSizeBytes: Int) -> Self {
        Self("download_completed", [
            "surah_id": .int(surahId),
            "reciter_id": .string(reciterId),
            "file_size_bytes": .int(fileSizeBytes),
        ])
    }

    /// `soundType` is `nil` when no sound was ever chosen.
    static func ambientToggled(soundType: String?, enabled: Bool) -> Self {
        Self("ambient_toggled", ["sound_type": .string(soundType ?? "unknown"), "enabled": .bool(enabled)])
    }

    static func favoriteToggled(surahId: Int, reciterId: String?, added: Bool) -> Self {
        Self("favorite_toggled", [
            "surah_id": .int(surahId),
            "reciter_id": .string(reciterId ?? ""),
            "action": .string(added ? "add" : "remove"),
        ])
    }

    static func playlistModified(_ action: PlaylistAction, trackCount: Int) -> Self {
        Self("playlist_modified", ["action": .string(action.rawValue), "track_count": .int(trackCount)])
    }

    /// For a shared link, read as `shareUrl` in `utils/shareUtils.ts` reads it. The link itself is not sent.
    static func shareCreated(url: String) -> Self {
        func matches(_ pattern: String) -> Bool { url.range(of: pattern, options: .regularExpression) != nil }
        let contentType: String = if matches(#"/quran/[0-9]+/[0-9]+"#) {
            "verse"
        } else if matches(#"/quran/[0-9]+"#) {
            "surah"
        } else if url.contains("/mushaf/") {
            "mushaf"
        } else if url.contains("/adhkar/") {
            "adhkar"
        } else {
            "reciter"
        }
        var properties: [String: AnalyticsPropertyValue] = ["content_type": .string(contentType)]
        if let range = url.range(of: #"(/quran/|/reciter/[^/]+/)[0-9]+"#, options: .regularExpression),
           let surah = url[range].split(separator: "/").last.flatMap({ Int($0) }) {
            properties["surah_id"] = .int(surah)
        }
        return Self("share_created", properties)
    }

    /// The only event with text the user typed: RN sends the trimmed search query.
    static func searchPerformed(query: String, resultsCount: Int) -> Self {
        Self("search_performed", ["query": .string(query), "results_count": .int(resultsCount)])
    }

    /// The language is the bundled edition's name, else the identifier's prefix (`TranslationContent.tsx`).
    static func translationViewed(translationId: String) -> Self {
        let language: String
        if translationId == "saheeh" || translationId == "clear-quran" {
            language = "English"
        } else {
            let prefix = translationId.split(separator: ".", omittingEmptySubsequences: false).first ?? ""
            language = prefix.isEmpty ? "unknown" : String(prefix)
        }
        return Self("translation_viewed", ["translation_id": .string(translationId), "language": .string(language)])
    }
}

// MARK: - Recitation Follow-Along And Which Ayah

extension BayaanAnalyticsEvent {
    enum RecitationStage: String, Sendable {
        case permission
        case download
        case modelLoad = "model_load"
        case mic
    }

    static func recitationTrackingStarted(hintSurahId: Int?, modelLoaded: Bool) -> Self {
        Self("recitation_tracking_started", [
            "hint_surah_id": hintSurahId.map(AnalyticsPropertyValue.int) ?? .null,
            "model_loaded": .bool(modelLoaded),
        ])
    }

    static func recitationTrackingLocked(timeToLockMs: Int, surahId: Int, ayah: Int, pageHintMatched: Bool) -> Self {
        Self("recitation_tracking_locked", [
            "time_to_lock_ms": .int(timeToLockMs),
            "surah_id": .int(surahId),
            "ayah": .int(ayah),
            "page_hint_matched": .bool(pageHintMatched),
        ])
    }

    static func recitationTrackingStopped(
        durationMs: Int,
        locked: Bool,
        ayatRecited: Int,
        stopReason: String,
        rtf: Double,
        maxFeedMs: Int,
        loadMs: Int
    ) -> Self {
        Self("recitation_tracking_stopped", [
            "duration_ms": .int(durationMs),
            "locked": .bool(locked),
            "ayat_recited": .int(ayatRecited),
            "stop_reason": .string(stopReason),
            "rtf": .double(rtf),
            "max_feed_ms": .int(maxFeedMs),
            "load_ms": .int(loadMs),
        ])
    }

    /// `errorMessage` comes from `RecitationAnalytics.errorText`, which drops file paths.
    static func recitationTrackingError(stage: RecitationStage, errorMessage: String) -> Self {
        Self("recitation_tracking_error", ["stage": .string(stage.rawValue), "error_message": .string(errorMessage)])
    }

    static func recitationModelDownloaded(succeeded: Bool, durationMs: Int, errorMessage: String?) -> Self {
        Self("recitation_model_downloaded", [
            "outcome": .string(succeeded ? "completed" : "failed"),
            "duration_ms": .int(durationMs),
            "error_message": errorMessage.map(AnalyticsPropertyValue.string) ?? .null,
        ])
    }

    static func recitationIdentifyStarted(modelLoaded: Bool) -> Self {
        Self("recitation_identify_started", ["model_loaded": .bool(modelLoaded)])
    }

    static func recitationIdentifyEnded(
        outcome: String,
        timeToMatchMs: Int?,
        surahId: Int?,
        listenedMs: Int
    ) -> Self {
        Self("recitation_identify_ended", [
            "outcome": .string(outcome),
            "time_to_match_ms": timeToMatchMs.map(AnalyticsPropertyValue.int) ?? .null,
            "surah_id": surahId.map(AnalyticsPropertyValue.int) ?? .null,
            "listened_ms": .int(listenedMs),
        ])
    }
}

extension PlaybackAnalyticsTracker.Listen {
    fileprivate var properties: [String: AnalyticsPropertyValue] {
        ["surah_id": .int(surahId), "reciter_id": .string(reciterId), "reciter_name": .string(reciterName)]
    }
}

// MARK: - Sending

/// The one way to the analytics coordinator for views, stores and controllers alike.
@MainActor
public enum BayaanAnalytics {
    /// Set by the app at launch. Consent is the coordinator's to check.
    public static weak var coordinator: BayaanAnalyticsPolicyCoordinator?

    static func track(_ event: BayaanAnalyticsEvent) {
        coordinator?.captureEvent(event.name, properties: event.properties)
    }

    static func track(_ events: [BayaanAnalyticsEvent]) {
        events.forEach { track($0) }
    }
}
