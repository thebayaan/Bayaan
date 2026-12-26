// @ai-generated
package com.bayaan.nativeapp.analytics

import com.bayaan.nativeapp.hifz.FollowTakeAnalytics
import com.bayaan.nativeapp.hifz.HifzStopReason
import com.bayaan.nativeapp.hifz.IdentifyRunAnalytics
import com.bayaan.nativeapp.hifz.RecitationFeedStats
import com.bayaan.nativeapp.hifz.analyticsErrorText
import org.junit.Assert.assertEquals
import org.junit.Test

/** The recitation events have the names, properties and types of `services/analytics/events.ts`. */
class RecitationAnalyticsTest {

    private val sent = mutableListOf<Pair<String, Map<String, Any?>>>()
    private val events = BayaanAnalyticsEvents { event, properties -> sent += event to properties }

    private fun only(): Pair<String, Map<String, Any?>> = sent.single().also { sent.clear() }

    @Test
    fun errorAndModelDownloadEvents() {
        events.recitationTrackingError("model_load", "x")
        assertEquals("recitation_tracking_error" to mapOf("stage" to "model_load", "error_message" to "x"), only())
        events.recitationModelDownloaded(succeeded = true, durationMs = 7L, errorMessage = null)
        assertEquals(
            "recitation_model_downloaded" to
                mapOf("outcome" to "completed", "duration_ms" to 7L, "error_message" to null),
            only(),
        )
        events.recitationModelDownloaded(succeeded = false, durationMs = 9L, errorMessage = "HTTP 404")
        assertEquals(
            "recitation_model_downloaded" to
                mapOf("outcome" to "failed", "duration_ms" to 9L, "error_message" to "HTTP 404"),
            only(),
        )
    }

    @Test
    fun aTakeReportsItsStartItsFirstLockAndItsEnd() {
        val take = FollowTakeAnalytics(events, hintSurahId = null, startedMs = 1_000L)
        take.started(modelLoaded = true)
        assertEquals(
            "recitation_tracking_started" to mapOf("hint_surah_id" to null, "model_loaded" to true),
            only(),
        )
        take.locked(surahId = 2, ayah = 5, nowMs = 1_800L)
        assertEquals(
            "recitation_tracking_locked" to
                mapOf("time_to_lock_ms" to 800L, "surah_id" to 2, "ayah" to 5, "page_hint_matched" to false),
            only(),
        )
        take.locked(surahId = 3, ayah = 1, nowMs = 2_000L)
        assertEquals("only the first lock", 0, sent.size)

        val stats = RecitationFeedStats()
        stats.fed(byteCount = 32_000, elapsedMs = 100.4)
        stats.fed(byteCount = 32_000, elapsedMs = 300.6)
        take.stopped("mushaf_closed", ayatRecited = 3, stats = stats, loadMs = 40L, stoppedMs = 6_000L)
        assertEquals(
            "recitation_tracking_stopped" to mapOf(
                "duration_ms" to 5_000L,
                "locked" to true,
                "ayat_recited" to 3,
                "stop_reason" to "mushaf_closed",
                "rtf" to 0.201,
                "max_feed_ms" to 301L,
                "load_ms" to 40L,
            ),
            only(),
        )
    }

    @Test
    fun feedStatsStartOverWithEachTake() {
        val stats = RecitationFeedStats()
        assertEquals(0.0, stats.realTimeFactor, 0.0)
        stats.fed(byteCount = 3_200, elapsedMs = 50.0)
        assertEquals(0.5, stats.realTimeFactor, 0.0)
        stats.reset()
        assertEquals(0.0, stats.realTimeFactor, 0.0)
        assertEquals(0L, stats.maxFeedMs)
    }

    @Test
    fun aWhichAyahRunReportsTheFirstAyahPlaced() {
        val run = IdentifyRunAnalytics(events, listeningMs = 100L)
        run.started(modelLoaded = false)
        assertEquals("recitation_identify_started" to mapOf("model_loaded" to false), only())
        run.matched(surahId = 36, nowMs = 400L)
        run.matched(surahId = 37, nowMs = 900L)
        run.ended(HifzStopReason.USER, nowMs = 1_100L)
        assertEquals(
            "recitation_identify_ended" to
                mapOf("outcome" to "found", "time_to_match_ms" to 300L, "surah_id" to 36, "listened_ms" to 1_000L),
            only(),
        )
    }

    @Test
    fun aWhichAyahRunThatPlacedNothingSaysWhy() {
        for ((reason, outcome) in listOf(
            HifzStopReason.NOT_FOUND to "not_found",
            HifzStopReason.MIC_SILENT to "error",
            HifzStopReason.INTERRUPTION to "error",
            HifzStopReason.USER to "cancelled",
            HifzStopReason.SUPERSEDED to "cancelled",
            HifzStopReason.BACKGROUND to "cancelled",
        )) {
            IdentifyRunAnalytics(events, listeningMs = 0L).ended(reason, nowMs = 5L)
            assertEquals(
                reason.name,
                "recitation_identify_ended" to
                    mapOf("outcome" to outcome, "time_to_match_ms" to null, "surah_id" to null, "listened_ms" to 5L),
                only(),
            )
        }
    }

    @Test
    fun errorTextCarriesNoPathsOrAddresses() {
        val message = "Could not open /data/user/0/com.bayaan.app/files/model.onnx from https://x.example/y?k=1"
        assertEquals("Could not open <path> from <url>", analyticsErrorText(message))
        assertEquals("Download failed with HTTP 404.", analyticsErrorText("Download failed with HTTP 404."))
        assertEquals("unknown", analyticsErrorText(null))
    }

    @Test
    fun errorTextCarriesNoNetworkAddresses() {
        assertEquals(
            "failed to connect to host.example/<ip> (port 443) from /<ip> (port 40000) after 10000ms",
            analyticsErrorText(
                "failed to connect to host.example/13.224.1.2 (port 443) " +
                    "from /192.168.1.20 (port 40000) after 10000ms",
            ),
        )
        assertEquals(
            "Failed to connect to host.example/[<ip>]:443 from <ip>:5000.",
            analyticsErrorText("Failed to connect to host.example/[2600:9000:2000::1]:443 from 10.0.0.5:5000."),
        )
        // Names with colons and version numbers are no addresses.
        assertEquals("Ort::Exception in 1.24.3", analyticsErrorText("Ort::Exception in 1.24.3"))
    }
}
