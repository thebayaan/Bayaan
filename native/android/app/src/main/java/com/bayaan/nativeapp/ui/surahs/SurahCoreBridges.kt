package com.bayaan.nativeapp.ui.surahs

import android.content.Context
import android.content.Intent
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiLocalTimeContext
import com.bayaan.core.models.RevelationPlace as FfiRevelationPlace
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.model.RevelationPlace
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

/** Resolves the live process [BayaanEngine] without editing `core/`. */
fun resolveBayaanEngine(
    context: Context,
    explicitEngine: BayaanEngine?,
): BayaanEngine? =
    explicitEngine ?: (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine

/** Resolves the live process [BayaanDownloadExecutor] without editing `core/`. */
fun resolveDownloadExecutor(
    context: Context,
    explicitExecutor: BayaanDownloadExecutor?,
): BayaanDownloadExecutor? =
    explicitExecutor ?: (context.applicationContext as? BayaanApplication)?.downloadExecutor

/** Converts a Rust UniFFI [FfiSurahMeta] into the Compose-stable app [SurahMeta]. */
fun FfiSurahMeta.toAppSurahMeta(): SurahMeta = SurahMeta(
    id = id.toInt(),
    name = name,
    nameArabic = nameArabic,
    translatedNameEnglish = translatedNameEnglish,
    revelationPlace = when (revelationPlace) {
        FfiRevelationPlace.MAKKAH -> RevelationPlace.MAKKAH
        FfiRevelationPlace.MADINAH -> RevelationPlace.MADINAH
    },
    revelationOrder = revelationOrder.toInt(),
    bismillahPre = bismillahPre,
    versesCount = versesCount.toInt(),
    startPage = startPage.toInt(),
    endPage = endPage.toInt(),
)

/** Pure wall-clock snapshot forwarded into Rust `surahOfTheDay(...)` (date selection runs in Rust). */
fun buildLocalTimeContext(nowMs: Long = System.currentTimeMillis()): FfiLocalTimeContext {
    val cal = Calendar.getInstance()
    cal.timeInMillis = nowMs
    val year = cal.get(Calendar.YEAR)
    val month = cal.get(Calendar.MONTH) + 1
    val day = cal.get(Calendar.DAY_OF_MONTH)
    val hour = cal.get(Calendar.HOUR_OF_DAY)
    // Calendar.SUNDAY=1..SATURDAY=7 matches Rust LocalTimeContext (1=Sun..7=Sat)
    val weekday = cal.get(Calendar.DAY_OF_WEEK).coerceIn(1, 7)
    val tzOffsetMin = TimeZone.getDefault().getOffset(nowMs) / 60_000
    val ymd = String.format(Locale.US, "%04d-%02d-%02d", year, month, day)
    return FfiLocalTimeContext(
        nowUnixMs = nowMs,
        localYmd = ymd,
        localHour = hour.toUByte(),
        localWeekday = weekday.toUByte(),
        tzOffsetMinutes = tzOffsetMin,
    )
}

/** Opens the Android system share sheet with [text]. */
fun launchSystemShareText(context: Context, text: String) {
    runCatching {
        val sendIntent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val chooser = Intent.createChooser(sendIntent, null).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(chooser)
    }
}
