package com.bayaan.nativeapp.analytics

/**
 * The product events of `services/analytics/events.ts`, with the same names, property names and
 * types, so both apps feed the same reports. Consent is checked by [capture].
 */
class BayaanAnalyticsEvents(
    private val capture: (event: String, properties: Map<String, Any?>) -> Unit,
) {
    // ── Listening ───────────────────────────────────────────────────────────

    fun playbackStarted(track: ListenTrack, isAutoplay: Boolean, positionMs: Long) = capture(
        "playback_started",
        track.properties() + mapOf(
            "rewayah_id" to track.rewayahId,
            "source" to if (isAutoplay) "autoplay" else "queue",
            "position_ms" to positionMs,
        ),
    )

    fun playbackPaused(track: ListenTrack, positionMs: Long, listenedMs: Long) = capture(
        "playback_paused",
        track.properties() + mapOf("position_ms" to positionMs, "listened_ms" to listenedMs),
    )

    fun playbackResumed(track: ListenTrack, positionMs: Long) = capture(
        "playback_resumed",
        track.properties() + mapOf("position_ms" to positionMs),
    )

    fun playbackCompleted(
        track: ListenTrack,
        durationMs: Long,
        listenedMs: Long,
        completionPct: Int,
    ) = capture(
        "playback_completed",
        track.properties() + mapOf(
            "duration_ms" to durationMs,
            "listened_ms" to listenedMs,
            "completion_pct" to completionPct,
        ),
    )

    fun playbackSkipped(
        track: ListenTrack,
        positionMs: Long,
        listenedMs: Long,
        direction: SkipDirection,
    ) = capture(
        "playback_skipped",
        track.properties() + mapOf(
            "position_ms" to positionMs,
            "listened_ms" to listenedMs,
            "direction" to direction.wireName,
        ),
    )

    fun playbackSeeked(surahId: Int, fromMs: Long, toMs: Long) = capture(
        "playback_seeked",
        mapOf("surah_id" to surahId, "from_ms" to fromMs, "to_ms" to toMs),
    )

    fun meaningfulListen(track: ListenTrack) = capture(
        "meaningful_listen",
        track.properties() + mapOf("rewayah_id" to track.rewayahId),
    )

    fun rateChanged(oldRate: Float, newRate: Float) = capture(
        "rate_changed",
        mapOf("old_rate" to oldRate, "new_rate" to newRate),
    )

    fun ambientToggled(soundType: String, enabled: Boolean) = capture(
        "ambient_toggled",
        mapOf("sound_type" to soundType, "enabled" to enabled),
    )

    // ── Mushaf ──────────────────────────────────────────────────────────────

    fun mushafPageOpened(pageNumber: Int, surahId: Int, juzNumber: Int) = capture(
        "mushaf_page_opened",
        mapOf("page_number" to pageNumber, "surah_id" to surahId, "juz_number" to juzNumber),
    )

    fun mushafPageRead(pageNumber: Int, durationMs: Long, surahId: Int) = capture(
        "mushaf_page_read",
        mapOf("page_number" to pageNumber, "duration_ms" to durationMs, "surah_id" to surahId),
    )

    fun mushafSessionEnded(pagesOpened: Int, pagesRead: Int, totalDurationMs: Long) = capture(
        "mushaf_session_ended",
        mapOf(
            "pages_opened" to pagesOpened,
            "pages_read" to pagesRead,
            "total_duration_ms" to totalDurationMs,
        ),
    )

    // ── Adhkar ──────────────────────────────────────────────────────────────

    fun adhkarSessionStarted(category: String) = capture(
        "adhkar_session_started",
        mapOf("category" to category),
    )

    fun tasbeehCompleted(category: String, count: Int) = capture(
        "tasbeeh_completed",
        mapOf("category" to category, "count" to count),
    )

    // ── Feature usage ───────────────────────────────────────────────────────

    fun reciterSelected(reciterId: String, reciterName: String) = capture(
        "reciter_selected",
        mapOf("reciter_id" to reciterId, "reciter_name" to reciterName),
    )

    fun downloadStarted(surahId: Int, reciterId: String) = capture(
        "download_started",
        mapOf("surah_id" to surahId, "reciter_id" to reciterId),
    )

    fun downloadCompleted(surahId: Int, reciterId: String, fileSizeBytes: Long) = capture(
        "download_completed",
        mapOf("surah_id" to surahId, "reciter_id" to reciterId, "file_size_bytes" to fileSizeBytes),
    )

    fun favoriteToggled(surahId: Int, reciterId: String, isAdded: Boolean) = capture(
        "favorite_toggled",
        mapOf(
            "surah_id" to surahId,
            "reciter_id" to reciterId,
            "action" to if (isAdded) "add" else "remove",
        ),
    )

    fun playlistModified(action: PlaylistAction, trackCount: Int) = capture(
        "playlist_modified",
        mapOf("action" to action.wireName, "track_count" to trackCount),
    )

    fun shareCreated(content: ShareContent, surahId: Int? = null) = capture(
        "share_created",
        buildMap {
            put("content_type", content.wireName)
            surahId?.let { put("surah_id", it) }
        },
    )

    fun searchPerformed(query: String, resultsCount: Int) = capture(
        "search_performed",
        mapOf("query" to query, "results_count" to resultsCount),
    )

    fun translationViewed(translationId: String, language: String) = capture(
        "translation_viewed",
        mapOf("translation_id" to translationId, "language" to language),
    )

    // ── Recitation (audio and transcripts are never sent) ───────────────────

    fun recitationTrackingStarted(hintSurahId: Int?, modelLoaded: Boolean) = capture(
        "recitation_tracking_started",
        mapOf("hint_surah_id" to hintSurahId, "model_loaded" to modelLoaded),
    )

    fun recitationTrackingLocked(
        timeToLockMs: Long,
        surahId: Int,
        ayah: Int,
        pageHintMatched: Boolean,
    ) = capture(
        "recitation_tracking_locked",
        mapOf(
            "time_to_lock_ms" to timeToLockMs,
            "surah_id" to surahId,
            "ayah" to ayah,
            "page_hint_matched" to pageHintMatched,
        ),
    )

    /** [stopReason] is one of `RecitationStopReason`; [rtf] is engine busy time over audio time. */
    fun recitationTrackingStopped(
        durationMs: Long,
        locked: Boolean,
        ayatRecited: Int,
        stopReason: String,
        rtf: Double,
        maxFeedMs: Long,
        loadMs: Long,
    ) = capture(
        "recitation_tracking_stopped",
        mapOf(
            "duration_ms" to durationMs,
            "locked" to locked,
            "ayat_recited" to ayatRecited,
            "stop_reason" to stopReason,
            "rtf" to rtf,
            "max_feed_ms" to maxFeedMs,
            "load_ms" to loadMs,
        ),
    )

    fun recitationModelDownloaded(succeeded: Boolean, durationMs: Long, errorMessage: String?) = capture(
        "recitation_model_downloaded",
        mapOf(
            "outcome" to if (succeeded) "completed" else "failed",
            "duration_ms" to durationMs,
            "error_message" to errorMessage,
        ),
    )

    /** [stage]: `permission`, `download`, `model_load`, `mic` or `engine`. */
    fun recitationTrackingError(stage: String, errorMessage: String) = capture(
        "recitation_tracking_error",
        mapOf("stage" to stage, "error_message" to errorMessage),
    )

    fun recitationIdentifyStarted(modelLoaded: Boolean) = capture(
        "recitation_identify_started",
        mapOf("model_loaded" to modelLoaded),
    )

    /** [outcome]: `found`, `not_found`, `cancelled` or `error`. */
    fun recitationIdentifyEnded(
        outcome: String,
        timeToMatchMs: Long?,
        surahId: Int?,
        listenedMs: Long,
    ) = capture(
        "recitation_identify_ended",
        mapOf(
            "outcome" to outcome,
            "time_to_match_ms" to timeToMatchMs,
            "surah_id" to surahId,
            "listened_ms" to listenedMs,
        ),
    )

    private fun ListenTrack.properties(): Map<String, Any?> = mapOf(
        "surah_id" to surahId,
        "reciter_id" to reciterId,
        "reciter_name" to reciterName,
    )
}

enum class PlaylistAction(val wireName: String) {
    CREATE("create"),
    ADD_TRACK("add_track"),
    REMOVE_TRACK("remove_track"),
}

enum class ShareContent(val wireName: String) {
    VERSE("verse"),
    SURAH("surah"),
    MUSHAF("mushaf"),
    RECITER("reciter"),
    ADHKAR("adhkar"),
}
