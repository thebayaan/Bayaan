package com.bayaan.nativeapp.ui.adhkar

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAdhkarArabicSegment
import com.bayaan.core.ffi.FfiAdhkarAudioAudit
import com.bayaan.core.ffi.FfiAdhkarAudioRef
import com.bayaan.core.ffi.FfiAdhkarIllustrationSet
import com.bayaan.core.ffi.FfiAdhkarPlayAllQueue
import com.bayaan.core.ffi.FfiAdhkarPlaybackSession
import com.bayaan.core.ffi.FfiAdhkarSearchResults
import com.bayaan.core.ffi.FfiAdhkarSessionEvent
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiAdhkarTextRange
import com.bayaan.core.ffi.FfiAdhkarTranslationSegment
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.core.ffi.FfiFavoriteDhikr
import com.bayaan.core.ffi.FfiHeroColorTheme
import com.bayaan.core.ffi.FfiLocalTimeContext
import com.bayaan.core.ffi.FfiPlayAllButtonState
import com.bayaan.core.ffi.FfiResolvedAdhkarAudio
import com.bayaan.core.ffi.FfiResolvedAdhkarQuranPassages
import com.bayaan.core.ffi.FfiSuperCategoryAdhkar
import com.bayaan.core.ffi.FfiSuperCategoryDailyProgress
import com.bayaan.core.ffi.FfiSuperCategorySection
import com.bayaan.core.ffi.FfiTasbihStats
import com.bayaan.core.ffi.shareAdhkarUrl as ffiShareAdhkarUrl
import com.bayaan.core.ffi.shareDhikrUrl as ffiShareDhikrUrl
import com.bayaan.core.models.AdhkarDailyEntry
import com.bayaan.core.models.AdhkarDailySummary
import com.bayaan.core.models.AdhkarTimeWindow
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

/**
 * Strictly thin typed bridge over the shared Rust [BayaanEngine] for Adhkar & Tasbeeh.
 *
 * Every piece of catalog data (29 super-categories / 134 subcategories / 412 adhkar items),
 * bundled illustration lookup (58 dark/light PNGs), audio resolution & audit (425 MP3s / 13
 * active evening overrides), Digital Khatt Quran passages, Arabic/Latin segmentation, copy
 * sanitization, Play-All queue construction, session reducer, Tasbeeh `UserDb` persistence,
 * and Saved Adhkar `UserDb` persistence lives strictly in Rust.
 */
interface AdhkarBackend {
    fun isVerifiedV9(): Boolean
    fun listSuperCategories(): List<FfiAdhkarSuperCategory>
    fun bentoInterleaved(section: FfiSuperCategorySection): List<FfiAdhkarSuperCategory>
    fun getAdhkarForSuperCategory(superId: String): FfiSuperCategoryAdhkar
    fun getAdhkarByIds(ids: List<String>): List<FfiDhikrEntry>

    fun allIllustrations(): List<FfiAdhkarIllustrationSet>
    fun illustrationForSuperCategory(superId: String): FfiAdhkarIllustrationSet?

    fun resolveAudio(superId: String?, dhikrId: String): FfiAdhkarAudioRef?
    fun resolveAudioDetailed(superId: String?, dhikrId: String): FfiResolvedAdhkarAudio?
    fun auditBundledAudio(): FfiAdhkarAudioAudit

    fun resolvedQuranPassages(dhikrId: String): FfiResolvedAdhkarQuranPassages?
    fun parseArabicSegments(
        arabic: String,
        quranRanges: List<FfiAdhkarTextRange>,
    ): List<FfiAdhkarArabicSegment>

    fun segmentTranslation(translation: String): List<FfiAdhkarTranslationSegment>
    fun copyText(arabic: String): String
    fun translationCopyText(translation: String): String
    fun cardLabel(arabic: String, translation: String?): String
    fun previewText(arabic: String): String
    fun shortenCategoryTitle(title: String): String
    fun countKey(dhikrId: String, superCategoryId: String?): String

    fun incrementAdhkarProgress(
        dhikrKey: String,
        time: FfiLocalTimeContext,
        targetCount: UInt,
        wrapAtTarget: Boolean = false,
    ): AdhkarDailyEntry

    fun resetAdhkarProgress(dhikrKey: String, time: FfiLocalTimeContext)
    fun getAdhkarDailySummary(time: FfiLocalTimeContext): AdhkarDailySummary
    fun getTasbihDailyProgress(superId: String, dateYmd: String): FfiSuperCategoryDailyProgress
    fun getTasbihStats(todayYmd: String): FfiTasbihStats

    fun listFavoriteAdhkar(): List<FfiFavoriteDhikr>
    fun isFavoriteDhikr(dhikrId: String): Boolean
    fun toggleFavoriteDhikr(dhikrId: String, nowMs: Long): Boolean

    fun buildPlayAllQueueForSuperCategory(superId: String): FfiAdhkarPlayAllQueue
    fun buildPlayAllQueueForSaved(): FfiAdhkarPlayAllQueue
    fun playAllButtonState(session: FfiAdhkarPlaybackSession?, listId: String): FfiPlayAllButtonState
    fun reduceSession(
        state: FfiAdhkarPlaybackSession?,
        event: FfiAdhkarSessionEvent,
        nowMs: Long,
    ): FfiAdhkarPlaybackSession?

    fun restoreSession(
        session: FfiAdhkarPlaybackSession,
        tzOffsetSeconds: Int,
        nowMs: Long,
    ): FfiAdhkarPlaybackSession?

    /** Whether a session last active at [lastActiveAtMs] is stale at [nowMs]. */
    fun isSessionExpired(
        listId: String,
        lastActiveAtMs: Long,
        tzOffsetSeconds: Int,
        nowMs: Long,
    ): Boolean = false

    fun searchAdhkar(query: String): FfiAdhkarSearchResults
    fun pickHeroTheme(sessionSeed: Long): FfiHeroColorTheme

    fun getPreference(key: String): String?
    fun setPreference(key: String, value: String, updatedAtMs: Long)
    fun deletePreference(key: String): Boolean

    fun shareAdhkarUrl(superId: String): String
    fun shareDhikrUrl(superId: String, dhikrId: String): String
}

/** Production [AdhkarBackend] delegating 100% of operations to the live Rust [BayaanEngine]. */
class RustAdhkarBackend(
    private val engineProvider: () -> BayaanEngine,
) : AdhkarBackend {

    constructor(engine: BayaanEngine) : this({ engine })

    private val engine: BayaanEngine get() = engineProvider()

    override fun isVerifiedV9(): Boolean = engine.adhkarIsVerifiedV9()

    override fun listSuperCategories(): List<FfiAdhkarSuperCategory> =
        engine.listAdhkarSuperCategories()

    override fun bentoInterleaved(section: FfiSuperCategorySection): List<FfiAdhkarSuperCategory> =
        engine.adhkarBentoInterleaved(section)

    override fun getAdhkarForSuperCategory(superId: String): FfiSuperCategoryAdhkar =
        engine.getAdhkarForSuperCategory(superId)

    override fun getAdhkarByIds(ids: List<String>): List<FfiDhikrEntry> =
        engine.getAdhkarByIds(ids)

    override fun allIllustrations(): List<FfiAdhkarIllustrationSet> =
        engine.adhkarAllIllustrations()

    override fun illustrationForSuperCategory(superId: String): FfiAdhkarIllustrationSet? =
        engine.adhkarIllustrationForSuperCategory(superId)

    override fun resolveAudio(superId: String?, dhikrId: String): FfiAdhkarAudioRef? =
        engine.resolveAdhkarAudio(superId, dhikrId)

    override fun resolveAudioDetailed(superId: String?, dhikrId: String): FfiResolvedAdhkarAudio? =
        engine.resolveAdhkarAudioDetailed(superId, dhikrId)

    override fun auditBundledAudio(): FfiAdhkarAudioAudit =
        engine.auditAdhkarBundledAudio()

    override fun resolvedQuranPassages(dhikrId: String): FfiResolvedAdhkarQuranPassages? =
        engine.adhkarResolvedQuranPassages(dhikrId)

    override fun parseArabicSegments(
        arabic: String,
        quranRanges: List<FfiAdhkarTextRange>,
    ): List<FfiAdhkarArabicSegment> = engine.adhkarParseArabicSegments(arabic, quranRanges)

    override fun segmentTranslation(translation: String): List<FfiAdhkarTranslationSegment> =
        engine.adhkarSegmentTranslation(translation)

    override fun copyText(arabic: String): String = engine.adhkarCopyText(arabic)

    override fun translationCopyText(translation: String): String =
        engine.adhkarTranslationCopyText(translation)

    override fun cardLabel(arabic: String, translation: String?): String =
        engine.adhkarCardLabel(arabic, translation)

    override fun previewText(arabic: String): String = engine.adhkarPreviewText(arabic)

    override fun shortenCategoryTitle(title: String): String =
        engine.adhkarShortenCategoryTitle(title)

    override fun countKey(dhikrId: String, superCategoryId: String?): String =
        engine.adhkarCountKey(dhikrId, superCategoryId)

    override fun incrementAdhkarProgress(
        dhikrKey: String,
        time: FfiLocalTimeContext,
        targetCount: UInt,
        wrapAtTarget: Boolean,
    ): AdhkarDailyEntry = engine.incrementAdhkarProgress(
        dhikrKey = dhikrKey,
        time = time,
        targetCount = targetCount.coerceAtLeast(1u),
        wrapAtTarget = wrapAtTarget,
    )

    override fun resetAdhkarProgress(dhikrKey: String, time: FfiLocalTimeContext) {
        engine.resetAdhkarProgress(dhikrKey, time)
    }

    override fun getAdhkarDailySummary(time: FfiLocalTimeContext): AdhkarDailySummary =
        engine.getAdhkarDailySummary(time)

    override fun getTasbihDailyProgress(
        superId: String,
        dateYmd: String,
    ): FfiSuperCategoryDailyProgress = engine.getTasbihDailyProgress(superId, dateYmd)

    override fun getTasbihStats(todayYmd: String): FfiTasbihStats =
        engine.getTasbihStats(todayYmd)

    override fun listFavoriteAdhkar(): List<FfiFavoriteDhikr> = engine.listFavoriteAdhkar()

    override fun isFavoriteDhikr(dhikrId: String): Boolean = engine.isFavoriteDhikr(dhikrId)

    override fun toggleFavoriteDhikr(dhikrId: String, nowMs: Long): Boolean =
        engine.toggleFavoriteDhikr(dhikrId, nowMs)

    override fun buildPlayAllQueueForSuperCategory(superId: String): FfiAdhkarPlayAllQueue =
        engine.adhkarBuildPlayAllQueueForSuperCategory(superId)

    override fun buildPlayAllQueueForSaved(): FfiAdhkarPlayAllQueue =
        engine.adhkarBuildPlayAllQueueForSaved()

    override fun playAllButtonState(
        session: FfiAdhkarPlaybackSession?,
        listId: String,
    ): FfiPlayAllButtonState = engine.adhkarPlayAllButtonState(session, listId)

    override fun reduceSession(
        state: FfiAdhkarPlaybackSession?,
        event: FfiAdhkarSessionEvent,
        nowMs: Long,
    ): FfiAdhkarPlaybackSession? = engine.adhkarReduceSession(state, event, nowMs)

    override fun restoreSession(
        session: FfiAdhkarPlaybackSession,
        tzOffsetSeconds: Int,
        nowMs: Long,
    ): FfiAdhkarPlaybackSession? = engine.adhkarRestoreSession(session, tzOffsetSeconds, nowMs)

    override fun isSessionExpired(
        listId: String,
        lastActiveAtMs: Long,
        tzOffsetSeconds: Int,
        nowMs: Long,
    ): Boolean = engine.adhkarIsSessionExpired(listId, lastActiveAtMs, tzOffsetSeconds, nowMs)

    override fun searchAdhkar(query: String): FfiAdhkarSearchResults = engine.searchAdhkar(query)

    override fun pickHeroTheme(sessionSeed: Long): FfiHeroColorTheme =
        engine.pickHeroTheme(sessionSeed)

    override fun getPreference(key: String): String? = engine.getPreference(key)

    override fun setPreference(key: String, value: String, updatedAtMs: Long) {
        engine.setPreference(key, value, updatedAtMs)
    }

    override fun deletePreference(key: String): Boolean = engine.deletePreference(key)

    override fun shareAdhkarUrl(superId: String): String = ffiShareAdhkarUrl(superId)

    override fun shareDhikrUrl(superId: String, dhikrId: String): String =
        ffiShareDhikrUrl(superId, dhikrId)
}

/** Deterministic API-24+ local calendar/clock helper for Rust [FfiLocalTimeContext]. */
object AdhkarLocalTime {
    fun now(
        nowMs: Long = System.currentTimeMillis(),
        timeZone: TimeZone = TimeZone.getDefault(),
    ): FfiLocalTimeContext {
        val cal = Calendar.getInstance(timeZone, Locale.US).apply {
            timeInMillis = nowMs
        }
        val year = cal.get(Calendar.YEAR)
        val month = cal.get(Calendar.MONTH) + 1
        val day = cal.get(Calendar.DAY_OF_MONTH)
        val hour = cal.get(Calendar.HOUR_OF_DAY)
        // Calendar.SUNDAY == 1 .. Calendar.SATURDAY == 7, matching Rust LocalTimeContext.weekday
        val weekday = cal.get(Calendar.DAY_OF_WEEK)
        val tzOffsetMinutes = timeZone.getOffset(nowMs) / 60_000
        val ymd = String.format(Locale.US, "%04d-%02d-%02d", year, month, day)
        return FfiLocalTimeContext(
            nowUnixMs = nowMs,
            localYmd = ymd,
            localHour = hour.toUByte(),
            localWeekday = weekday.toUByte(),
            tzOffsetMinutes = tzOffsetMinutes,
        )
    }

    fun tzOffsetSeconds(
        nowMs: Long = System.currentTimeMillis(),
        timeZone: TimeZone = TimeZone.getDefault(),
    ): Int = timeZone.getOffset(nowMs) / 1000
}

/**
 * Resolves deep-link & widget super-category tokens (canonical IDs, legacy widget aliases,
 * or raw Hisnul Muslim source subcategory IDs) strictly against the Rust-hydrated super-category list.
 */
internal fun resolveAdhkarSuperCategory(
    rawId: String?,
    categories: List<FfiAdhkarSuperCategory>,
): FfiAdhkarSuperCategory? {
    val clean = rawId?.trim()?.takeIf { it.isNotEmpty() } ?: return null
    categories.firstOrNull { it.id == clean }?.let { return it }
    val canonicalAlias = when (clean.lowercase(Locale.ROOT)) {
        "morning", "morning_adhkar", "morning-adhkar" -> "morning-adhkar"
        "evening", "evening_adhkar", "evening-adhkar" -> "evening-adhkar"
        "sleep", "before_sleep", "before-sleep", "night" -> "before-sleep"
        "after_salah", "after_prayer", "after-salah" -> "after-salah"
        "waking_up", "waking-up" -> "waking-up"
        else -> null
    }
    if (canonicalAlias != null) {
        categories.firstOrNull { it.id == canonicalAlias }?.let { return it }
    }
    return categories.firstOrNull { cat ->
        clean in cat.categoryIds || cat.id.equals(clean, ignoreCase = true)
    }
}

/** Maps Morning/Evening super-category aliases to Rust's canonical [AdhkarTimeWindow]. */
internal fun adhkarTimeWindowForCategory(categoryId: String): AdhkarTimeWindow? =
    when (categoryId.trim().lowercase(Locale.ROOT)) {
        "morning", "morning-adhkar", "morning_adhkar" -> AdhkarTimeWindow.MORNING
        "evening", "evening-adhkar", "evening_adhkar" -> AdhkarTimeWindow.EVENING
        else -> null
    }
