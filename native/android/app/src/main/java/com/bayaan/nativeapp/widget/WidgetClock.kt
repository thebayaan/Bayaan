package com.bayaan.nativeapp.widget

import android.icu.util.IslamicCalendar
import android.icu.util.ULocale
import com.bayaan.core.ffi.FfiLocalTimeContext
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone

/** Umm al-Qura Hijri calendar date computed via Android API 24+ [IslamicCalendar]. */
data class WidgetHijriDate(
    val year: Int,
    val month: Int,
    val day: Int,
)

/**
 * Thin Android wall-clock bridge constructing [FfiLocalTimeContext] for shared Rust
 * widget planners and computing local alarm timestamps for permission-free
 * [android.app.AlarmManager.setAndAllowWhileIdle] scheduling.
 *
 * Always uses Gregorian wall-clock fields regardless of the device calendar setting,
 * matching Rust `bayaan_models::LocalTimeContext` (`1 = Sun .. 7 = Sat`).
 */
object WidgetClock {
    /** Canonical 8 daily context boundaries mirrored from Rust `WIDGET_CONTEXT_BOUNDARY_HOURS`. */
    val CONTEXT_BOUNDARY_HOURS: List<Int> = listOf(0, 4, 11, 12, 15, 18, 20, 21)

    private const val DAY_MS = 86_400_000L

    private fun gregorianCalendar(nowMs: Long, tz: TimeZone): GregorianCalendar =
        GregorianCalendar(tz, Locale.US).apply { timeInMillis = nowMs }

    /** Constructs a validated [FfiLocalTimeContext] for Rust FFI widget & adhkar methods. */
    fun localTimeContext(
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
    ): FfiLocalTimeContext {
        val cal = gregorianCalendar(nowMs, tz)
        val year = cal.get(Calendar.YEAR)
        val month = cal.get(Calendar.MONTH) + 1
        val day = cal.get(Calendar.DAY_OF_MONTH)
        val hour = cal.get(Calendar.HOUR_OF_DAY)
        // Calendar.DAY_OF_WEEK is 1 (Sunday) .. 7 (Saturday), matching Rust LocalTimeContext.weekday.
        val weekday = cal.get(Calendar.DAY_OF_WEEK)
        val tzOffsetMinutes = tz.getOffset(nowMs) / 60_000
        return FfiLocalTimeContext(
            nowUnixMs = nowMs,
            localYmd = String.format(Locale.US, "%04d-%02d-%02d", year, month, day),
            localHour = hour.coerceIn(0, 23).toUByte(),
            localWeekday = weekday.coerceIn(1, 7).toUByte(),
            tzOffsetMinutes = tzOffsetMinutes,
        )
    }

    /** Local Gregorian `YYYY-MM-DD` date key. */
    fun localDayKey(
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
    ): String {
        val cal = gregorianCalendar(nowMs, tz)
        return String.format(
            Locale.US,
            "%04d-%02d-%02d",
            cal.get(Calendar.YEAR),
            cal.get(Calendar.MONTH) + 1,
            cal.get(Calendar.DAY_OF_MONTH),
        )
    }

    /** Whole local days since 1970-01-01, for picks that change at local midnight. */
    fun localDayNumber(
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
    ): Long = Math.floorDiv(nowMs + tz.getOffset(nowMs), DAY_MS)

    /** Local Gregorian hour of day (`0..23`). */
    fun localHour(
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
    ): Int = gregorianCalendar(nowMs, tz).get(Calendar.HOUR_OF_DAY)

    /** Epoch ms of the next local Gregorian midnight in [tz]. */
    fun nextLocalMidnightMs(
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
    ): Long = gregorianCalendar(nowMs, tz).apply {
        set(Calendar.HOUR_OF_DAY, 0)
        set(Calendar.MINUTE, 0)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
        add(Calendar.DAY_OF_MONTH, 1)
    }.timeInMillis

    /**
     * Epoch ms of the next widget context boundary (`00:00, 04:00, 11:00, 12:00, 15:00, 18:00, 20:00, 21:00`).
     *
     * Intentionally performs ZERO SQLite/JNI I/O so it is safe to call from `BroadcastReceiver`
     * lifecycle hooks without blocking the Main thread. Callers that already hold a freshly built
     * Rust snapshot off the Main thread may pass its `nextBoundaryMinutes` directly.
     */
    fun nextContextBoundaryMs(
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
        nextBoundaryMinutes: Int? = null,
    ): Long {
        val cal = gregorianCalendar(nowMs, tz)
        val nextMinutes = nextBoundaryMinutes ?: run {
            val currentMinutes =
                cal.get(Calendar.HOUR_OF_DAY) * 60 +
                    cal.get(Calendar.MINUTE) +
                    cal.get(Calendar.SECOND) / 60.0
            CONTEXT_BOUNDARY_HOURS.firstOrNull { it * 60 > currentMinutes }?.let { it * 60 } ?: 1_440
        }
        cal.set(Calendar.HOUR_OF_DAY, 0)
        cal.set(Calendar.MINUTE, 0)
        cal.set(Calendar.SECOND, 0)
        cal.set(Calendar.MILLISECOND, 0)
        if (nextMinutes >= 1_440) {
            cal.add(Calendar.DAY_OF_MONTH, 1)
        } else {
            cal.set(Calendar.HOUR_OF_DAY, nextMinutes / 60)
            cal.set(Calendar.MINUTE, nextMinutes % 60)
        }
        return cal.timeInMillis
    }

    /**
     * Computes the Umm al-Qura Hijri date for [nowMs] in [tz] using Android API 24+
     * [android.icu.util.IslamicCalendar].
     */
    fun hijriDate(
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
    ): WidgetHijriDate {
        val icuTz = android.icu.util.TimeZone.getTimeZone(tz.id)
        val islamic = IslamicCalendar(icuTz, ULocale.US).apply {
            calculationType = IslamicCalendar.CalculationType.ISLAMIC_UMALQURA
            timeInMillis = nowMs
        }
        return WidgetHijriDate(
            year = islamic.get(IslamicCalendar.YEAR),
            month = islamic.get(IslamicCalendar.MONTH) + 1,
            day = islamic.get(IslamicCalendar.DAY_OF_MONTH),
        )
    }
}
