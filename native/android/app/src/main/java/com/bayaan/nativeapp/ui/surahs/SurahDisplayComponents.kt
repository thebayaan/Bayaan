package com.bayaan.nativeapp.ui.surahs

import android.content.Context
import android.content.Intent
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiHeroColorTheme
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiLocalTimeContext
import com.bayaan.core.ffi.FfiSurahListRow
import com.bayaan.core.ffi.FfiSurahSortMode
import com.bayaan.core.models.RevelationPlace as FfiRevelationPlace
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.model.RevelationPlace
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanPlural
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.BayaanDropdownMenu
import com.bayaan.nativeapp.ui.components.BayaanMenuEntry
import com.bayaan.nativeapp.ui.components.BayaanMenuGroup
import com.bayaan.nativeapp.ui.components.BayaanMenuItem
import com.bayaan.nativeapp.ui.components.TabletSheetPresentation
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.reciters.ReciterPortrait
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone
import kotlin.math.roundToInt

/**
 * Exact `surah_names.ttf` Private Use Area codepoint table matching
 * `develop-ref/utils/surahGlyphMap.ts`.
 *
 * Notice the non-contiguous glyph slot order in `surah_names.ttf` (e.g. surahs 38–39, 48, 59–60,
 * 79–82); never compute `0xE900 + id`.
 */
object SurahGlyphMap {
    private val map: Map<Int, String> = mapOf(
        1 to "\uE904",
        2 to "\uE905",
        3 to "\uE906",
        4 to "\uE907",
        5 to "\uE908",
        6 to "\uE90B",
        7 to "\uE90C",
        8 to "\uE90D",
        9 to "\uE90E",
        10 to "\uE90F",
        11 to "\uE910",
        12 to "\uE911",
        13 to "\uE912",
        14 to "\uE913",
        15 to "\uE914",
        16 to "\uE915",
        17 to "\uE916",
        18 to "\uE917",
        19 to "\uE918",
        20 to "\uE919",
        21 to "\uE91A",
        22 to "\uE91B",
        23 to "\uE91C",
        24 to "\uE91D",
        25 to "\uE91E",
        26 to "\uE91F",
        27 to "\uE920",
        28 to "\uE921",
        29 to "\uE922",
        30 to "\uE923",
        31 to "\uE924",
        32 to "\uE925",
        33 to "\uE926",
        34 to "\uE92E",
        35 to "\uE92F",
        36 to "\uE930",
        37 to "\uE931",
        38 to "\uE909",
        39 to "\uE90A",
        40 to "\uE927",
        41 to "\uE928",
        42 to "\uE929",
        43 to "\uE92A",
        44 to "\uE92B",
        45 to "\uE92C",
        46 to "\uE92D",
        47 to "\uE932",
        48 to "\uE902",
        49 to "\uE933",
        50 to "\uE934",
        51 to "\uE935",
        52 to "\uE936",
        53 to "\uE937",
        54 to "\uE938",
        55 to "\uE939",
        56 to "\uE93A",
        57 to "\uE93B",
        58 to "\uE93C",
        59 to "\uE900",
        60 to "\uE901",
        61 to "\uE941",
        62 to "\uE942",
        63 to "\uE943",
        64 to "\uE944",
        65 to "\uE945",
        66 to "\uE946",
        67 to "\uE947",
        68 to "\uE948",
        69 to "\uE949",
        70 to "\uE94A",
        71 to "\uE94B",
        72 to "\uE94C",
        73 to "\uE94D",
        74 to "\uE94E",
        75 to "\uE94F",
        76 to "\uE950",
        77 to "\uE951",
        78 to "\uE952",
        79 to "\uE93D",
        80 to "\uE93E",
        81 to "\uE93F",
        82 to "\uE940",
        83 to "\uE953",
        84 to "\uE954",
        85 to "\uE955",
        86 to "\uE956",
        87 to "\uE957",
        88 to "\uE958",
        89 to "\uE959",
        90 to "\uE95A",
        91 to "\uE95B",
        92 to "\uE95C",
        93 to "\uE95D",
        94 to "\uE95E",
        95 to "\uE95F",
        96 to "\uE960",
        97 to "\uE961",
        98 to "\uE962",
        99 to "\uE963",
        100 to "\uE964",
        101 to "\uE965",
        102 to "\uE966",
        103 to "\uE967",
        104 to "\uE968",
        105 to "\uE969",
        106 to "\uE96A",
        107 to "\uE96B",
        108 to "\uE96C",
        109 to "\uE96D",
        110 to "\uE96E",
        111 to "\uE96F",
        112 to "\uE970",
        113 to "\uE971",
        114 to "\uE972",
    )

    fun glyphFor(surahId: Int): String = map[surahId] ?: ""

    fun allMappedSurahIds(): Set<Int> = map.keys
}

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

/** Parses `#RRGGBB` or `#AARRGGBB` returned by Rust theme/mesh/playlist APIs into Compose [Color]. */
fun parseHexColor(hex: String, fallback: Color = Color(0xFF4F46E5)): Color {
    val clean = hex.trim().removePrefix("#")
    return runCatching {
        when (clean.length) {
            6 -> Color(0xFF000000L or clean.toLong(16))
            8 -> Color(clean.toLong(16))
            else -> fallback
        }
    }.getOrDefault(fallback)
}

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

/** Locale-appropriate Surah display name (`nameArabic` in Arabic RTL, Latin `name` otherwise). */
fun surahDisplayName(surah: SurahMeta, isRtl: Boolean): String =
    if (isRtl) surah.nameArabic else surah.name

/** English meaning on LTR locales; `null` in Arabic so rows display localized ayah count. */
fun surahMeaningOrNull(surah: SurahMeta, isRtl: Boolean): String? =
    if (isRtl) null else surah.translatedNameEnglish.takeIf { it.isNotBlank() }

/**
 * Formats Juz header labels strictly via verified i18n keys + Rust localized digits (`B-01`,
 * `A5A-V06`, `A5B-V08`):
 * - Juz 30 -> `"JUZ 'AMMA"` (LTR) / `"جزء عمّ"` (AR)
 * - Juz 1..29 -> `"JUZ 1"` (LTR uppercase) / `"الجزء ١"` (AR Eastern Arabic-Indic digits)
 */
fun formatLocalizedJuzHeader(juzNum: Int, strings: BayaanStrings): String {
    val raw = if (juzNum == 30) {
        strings.get("home:juz.amma")
    } else {
        strings.format(
            key = "common:labels.juzNumber",
            params = mapOf("number" to strings.formatNumber(juzNum)),
        )
    }
    return if (strings.isRtl) raw else raw.uppercase(Locale.getDefault())
}

/** Formats seconds using verified `collection:systemPlaylist.duration*` i18n keys + Rust digits. */
fun formatPlaylistEstimatedDuration(
    estimatedDurationSecs: Long,
    strings: BayaanStrings,
): String? {
    if (estimatedDurationSecs <= 0L) return null
    val totalMinutes = (estimatedDurationSecs / 60L).coerceAtLeast(1L)
    val hours = totalMinutes / 60L
    val minutes = totalMinutes % 60L
    return when {
        hours > 0L && minutes > 0L -> strings.format(
            key = "collection:systemPlaylist.durationHoursMinutes",
            params = mapOf(
                "hours" to strings.formatNumber(hours),
                "minutes" to strings.formatNumber(minutes),
            ),
        )
        hours > 0L -> strings.format(
            key = "collection:systemPlaylist.durationHours",
            params = mapOf("hours" to strings.formatNumber(hours)),
        )
        else -> strings.format(
            key = "collection:systemPlaylist.durationMinutes",
            params = mapOf("minutes" to strings.formatNumber(minutes)),
        )
    }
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

/**
 * Four-blob radial mesh background ported 1:1 from `develop-ref/components/hero/SurahGradientMesh.tsx`,
 * fed strictly by Rust `BayaanEngine.meshPaletteForSurah(...)` / `meshPaletteForKey(...)`.
 */
@Composable
fun SurahGradientMesh(
    paletteHexColors: List<String>,
    isDark: Boolean,
    modifier: Modifier = Modifier,
) {
    val parsedColors = remember(paletteHexColors) {
        if (paletteHexColors.size >= 4) {
            paletteHexColors.take(4).map { parseHexColor(it) }
        } else {
            listOf(
                Color(0xFFE879F9),
                Color(0xFFA78BFA),
                Color(0xFF38BDF8),
                Color(0xFF34D399),
            )
        }
    }
    val mainAlpha = if (isDark) 0.12f else 0.15f
    val tertiaryAlpha = if (isDark) 0.08f else 0.10f
    val quaternaryAlpha = if (isDark) 0.06f else 0.08f

    Canvas(modifier = modifier) {
        val maxDim = maxOf(size.width, size.height)
        if (maxDim <= 0f) return@Canvas

        fun drawBlob(color: Color, cx: Float, cy: Float, radiusFraction: Float, alpha: Float) {
            val radius = (maxDim * radiusFraction).coerceAtLeast(1f)
            val center = Offset(size.width * cx, size.height * cy)
            drawRect(
                brush = Brush.radialGradient(
                    colorStops = arrayOf(
                        0f to color.copy(alpha = alpha),
                        1f to color.copy(alpha = 0f),
                    ),
                    center = center,
                    radius = radius,
                ),
            )
        }

        drawBlob(parsedColors[0], cx = 0.20f, cy = 0.30f, radiusFraction = 0.35f, alpha = mainAlpha)
        drawBlob(parsedColors[1], cx = 0.75f, cy = 0.70f, radiusFraction = 0.30f, alpha = mainAlpha)
        drawBlob(parsedColors[2], cx = 0.55f, cy = 0.20f, radiusFraction = 0.25f, alpha = tertiaryAlpha)
        drawBlob(parsedColors[3], cx = 0.35f, cy = 0.80f, radiusFraction = 0.20f, alpha = quaternaryAlpha)
    }
}

/**
 * Exact `FWRibbonBackground` ported 1:1 from
 * `develop-ref/components/hero/random-recitation/backgrounds.tsx:446-538` for `ContinueListeningHero`.
 */
@Composable
private fun FWRibbonBackgroundCanvas(
    isDark: Boolean,
    modifier: Modifier = Modifier,
) {
    val bgColor = if (isDark) Color(0xFF111118) else Color(0xFFF0EFF5)
    Canvas(modifier = modifier.background(bgColor)) {
        val w = size.width
        val h = size.height
        if (w <= 0f || h <= 0f) return@Canvas
        val sx = w / 400f
        val sy = h / 85f

        val rib1 = Brush.horizontalGradient(
            colorStops = arrayOf(
                0.00f to Color(0xFF8B5CF6).copy(alpha = if (isDark) 0.40f else 0.20f),
                0.25f to Color(0xFFEC4899).copy(alpha = if (isDark) 0.35f else 0.15f),
                0.50f to Color(0xFF38BDF8).copy(alpha = if (isDark) 0.30f else 0.15f),
                0.75f to Color(0xFF34D399).copy(alpha = if (isDark) 0.35f else 0.15f),
                1.00f to Color(0xFFFBBF24).copy(alpha = if (isDark) 0.30f else 0.15f),
            ),
            startX = 0f,
            endX = w,
        )
        val rib2 = Brush.horizontalGradient(
            colorStops = arrayOf(
                0.00f to Color(0xFF34D399).copy(alpha = if (isDark) 0.20f else 0.10f),
                0.50f to Color(0xFF8B5CF6).copy(alpha = if (isDark) 0.25f else 0.12f),
                1.00f to Color(0xFFEC4899).copy(alpha = if (isDark) 0.20f else 0.10f),
            ),
            startX = 0f,
            endX = w,
        )

        // Path 1: M0 55 Q50 20, 100 40 T200 35 T300 50 T400 30
        val p1 = Path().apply {
            moveTo(0f * sx, 55f * sy)
            quadraticTo(50f * sx, 20f * sy, 100f * sx, 40f * sy)
            quadraticTo(150f * sx, 60f * sy, 200f * sx, 35f * sy)
            quadraticTo(250f * sx, 10f * sy, 300f * sx, 50f * sy)
            quadraticTo(350f * sx, 90f * sy, 400f * sx, 30f * sy)
        }
        drawPath(
            path = p1,
            brush = rib1,
            alpha = 0.8f,
            style = Stroke(width = 3.dp.toPx(), cap = StrokeCap.Round),
        )

        // Path 2: M0 65 Q80 30, 150 50 T280 45 T400 60
        val p2 = Path().apply {
            moveTo(0f * sx, 65f * sy)
            quadraticTo(80f * sx, 30f * sy, 150f * sx, 50f * sy)
            quadraticTo(220f * sx, 70f * sy, 280f * sx, 45f * sy)
            quadraticTo(340f * sx, 20f * sy, 400f * sx, 60f * sy)
        }
        drawPath(
            path = p2,
            brush = rib2,
            alpha = 0.6f,
            style = Stroke(width = 2.dp.toPx(), cap = StrokeCap.Round),
        )

        // Path 3: M0 45 Q60 70, 120 45 T240 55 T360 40 T400 50
        val p3 = Path().apply {
            moveTo(0f * sx, 45f * sy)
            quadraticTo(60f * sx, 70f * sy, 120f * sx, 45f * sy)
            quadraticTo(180f * sx, 20f * sy, 240f * sx, 55f * sy)
            quadraticTo(300f * sx, 90f * sy, 360f * sx, 40f * sy)
            quadraticTo(420f * sx, -10f * sy, 400f * sx, 50f * sy)
        }
        drawPath(
            path = p3,
            brush = rib1,
            alpha = 0.3f,
            style = Stroke(width = 1.5.dp.toPx(), cap = StrokeCap.Round),
        )
    }
}

/**
 * 3-bar audio equalizer matching `develop-ref/components/NowPlayingIndicator.tsx`.
 * Uses deterministic Rust mesh colors for [surahId] and pauses cleanly when [isPlaying] is false.
 */
@Composable
fun NowPlayingBars(
    isPlaying: Boolean,
    paletteHexColors: List<String>,
    modifier: Modifier = Modifier,
    barWidth: Dp = 3.dp,
    maxHeight: Dp = 16.dp,
    gap: Dp = 2.dp,
) {
    val barColors = remember(paletteHexColors) {
        val c0 = paletteHexColors.getOrNull(0)?.let { parseHexColor(it) } ?: Color(0xFF38BDF8)
        val c1 = paletteHexColors.getOrNull(1)?.let { parseHexColor(it) } ?: Color(0xFF818CF8)
        listOf(c0, c1)
    }
    val h1: Float
    val h2: Float
    val h3: Float
    // The transition exists only while playing, so a paused row requests no frames.
    if (isPlaying) {
        val infinite = rememberInfiniteTransition(label = "nowPlayingBars")
        val a1 by infinite.animateFloat(
            initialValue = 0.22f,
            targetValue = 0.55f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 520, easing = FastOutSlowInEasing),
                repeatMode = RepeatMode.Reverse,
            ),
            label = "bar1",
        )
        val a2 by infinite.animateFloat(
            initialValue = 0.95f,
            targetValue = 0.55f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 440, easing = FastOutSlowInEasing),
                repeatMode = RepeatMode.Reverse,
            ),
            label = "bar2",
        )
        val a3 by infinite.animateFloat(
            initialValue = 0.48f,
            targetValue = 0.18f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 580, easing = FastOutSlowInEasing),
                repeatMode = RepeatMode.Reverse,
            ),
            label = "bar3",
        )
        h1 = a1
        h2 = a2
        h3 = a3
    } else {
        h1 = 0.22f
        h2 = 0.22f
        h3 = 0.22f
    }
    val brush = remember(barColors) { Brush.verticalGradient(barColors) }

    Row(
        modifier = modifier.height(maxHeight),
        horizontalArrangement = Arrangement.spacedBy(gap),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        listOf(h1, h2, h3).forEach { frac ->
            Box(
                modifier = Modifier
                    .width(barWidth)
                    .fillMaxHeight(frac.coerceIn(0.18f, 1f))
                    .clip(RoundedCornerShape(2.dp))
                    .background(brush),
            )
        }
    }
}

/**
 * Authoritative 3-button Sort + optional bare Loved Heart + borderless Card/List Toggle bar
 * matching `develop-ref/components/SurahsView.tsx`, `BrowseSurahs.tsx`, and `ReciterProfile.tsx`
 * (`A5A-V04`, `A5B-V07`, `m-02`):
 *
 * - Renders ALL 3 explicit sort modes (`Asc`, `Desc`, `Rev`) simultaneously as borderless `16dp`
 *   capsules (active fill `text@10%` on Surahs tab, `text@8%` on Browse Surahs & Reciter Profile).
 * - In Surahs / Browse Surahs mode (`!useReciterSortLabels`): displays `14dp` Feather `arrow-up`,
 *   `arrow-down`, and `calendar` icons beside `12sp SemiBold` labels.
 * - In Reciter Profile mode (`useReciterSortLabels = true`): `40dp` height, 3 text-only inline sort
 *   pills, bare **filled** `22dp` `HeartIcon` (`textSecondary` inactive / `colors.error` active),
 *   `15dp` gap, and bare `16dp` Feather `grid`/`list` toggle — zero bordered square boxes!
 */
@Composable
fun SurahControlsBar(
    sortMode: FfiSurahSortMode,
    isListView: Boolean,
    onSelectSort: (FfiSurahSortMode) -> Unit,
    onToggleViewMode: () -> Unit,
    modifier: Modifier = Modifier,
    useReciterSortLabels: Boolean = false,
    browseSurahsStyle: Boolean = false,
    showSortOptions: Boolean = true,
    showLovedFilter: Boolean = false,
    lovedFilterActive: Boolean = false,
    onToggleLovedFilter: (() -> Unit)? = null,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val haptics = LocalHapticFeedback.current
    val strings = LocalBayaanStrings.current

    val activeFillAlpha = if (useReciterSortLabels || browseSurahsStyle) 0.08f else 0.10f
    val pillHorizontalPadding = if (useReciterSortLabels || browseSurahsStyle) 6.dp else 8.dp
    val showSortIcons = !useReciterSortLabels

    val sortOptions = listOf(
        Triple(
            FfiSurahSortMode.ASC,
            bayaanString(if (useReciterSortLabels) "player:reciterProfile.sort.asc" else "home:sort.asc"),
            A5FeatherIcons.ArrowUp,
        ),
        Triple(
            FfiSurahSortMode.DESC,
            bayaanString(if (useReciterSortLabels) "player:reciterProfile.sort.desc" else "home:sort.desc"),
            A5FeatherIcons.ArrowDown,
        ),
        Triple(
            FfiSurahSortMode.REVELATION,
            bayaanString(if (useReciterSortLabels) "player:reciterProfile.sort.revelation" else "home:sort.revelation"),
            A5FeatherIcons.Calendar,
        ),
    )

    Row(
        modifier = modifier
            .fillMaxWidth()
            .let { base -> if (useReciterSortLabels || browseSurahsStyle) base.height(40.dp) else base },
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (showSortOptions) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                sortOptions.forEach { (mode, label, iconVector) ->
                    val isSelected = sortMode == mode
                    val fg = if (isSelected) colors.text else colors.textSecondary
                    Row(
                        modifier = Modifier
                            .clip(RoundedCornerShape(16.dp))
                            .background(if (isSelected) colors.text(activeFillAlpha) else Color.Transparent)
                            .clickable(role = Role.Tab) {
                                haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                onSelectSort(mode)
                            }
                            .padding(horizontal = pillHorizontalPadding, vertical = 6.dp)
                            .testTag("surah_sort_${mode.name.lowercase(Locale.ROOT)}")
                            .semantics { selected = isSelected },
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        if (showSortIcons) {
                            Icon(
                                imageVector = iconVector,
                                contentDescription = null,
                                tint = fg,
                                modifier = Modifier.size(14.dp),
                            )
                        }
                        Text(
                            text = label,
                            style = type.style(12f, FontWeight.SemiBold),
                            color = fg,
                            maxLines = 1,
                        )
                    }
                }
            }
        } else {
            Spacer(modifier = Modifier.weight(1f))
        }

        Row(
            horizontalArrangement = Arrangement.spacedBy(if (useReciterSortLabels) 15.dp else 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (showLovedFilter && onToggleLovedFilter != null) {
                val heartScale by animateFloatAsState(
                    targetValue = if (lovedFilterActive) 1.08f else 1f,
                    animationSpec = spring(dampingRatio = 0.55f, stiffness = 420f),
                    label = "lovedFilterScale",
                )
                val lovedA11y = bayaanString("collection:collectionScreen.loved")
                Box(
                    modifier = Modifier
                        .scale(heartScale)
                        .clip(CircleShape)
                        .clickable(
                            role = Role.Button,
                            onClickLabel = lovedA11y,
                        ) {
                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            onToggleLovedFilter()
                        }
                        .padding(vertical = 6.dp, horizontal = 2.dp)
                        .testTag("surah_controls_loved_filter")
                        .semantics { selected = lovedFilterActive },
                    contentAlignment = Alignment.Center,
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Heart,
                        contentDescription = lovedA11y,
                        filled = true,
                        tint = if (lovedFilterActive) colors.error else colors.textSecondary,
                        modifier = Modifier.size(22.dp),
                    )
                }
            }

            // Borderless transparent Feather Grid / List toggle
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .clickable(role = Role.Button) {
                        haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        onToggleViewMode()
                    }
                    .padding(
                        horizontal = when {
                            browseSurahsStyle -> 0.dp
                            useReciterSortLabels -> 2.dp
                            else -> 6.dp
                        },
                        vertical = 6.dp,
                    )
                    .testTag("surah_controls_view_toggle"),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = if (isListView) A5FeatherIcons.Grid else A5FeatherIcons.ListIcon,
                    contentDescription = when {
                        isListView -> if (strings.isRtl) "التبديل إلى عرض البطاقات" else "Switch to card grid"
                        else -> if (strings.isRtl) "التبديل إلى عرض القائمة" else "Switch to list view"
                    },
                    tint = colors.text,
                    modifier = Modifier.size(16.dp),
                )
            }
        }
    }
}

/**
 * Sticky Juz section header rendered from Rust `FfiSurahListRow.JuzHeader` (all 30 Juz sections),
 * matching `SurahsView.tsx:146-170, 419-435` (`A5A-V06`, `A5B-V08`, `B-01`):
 * - Uppercase `12sp SemiBold` (`letterSpacing = 0.8sp`) in LTR (`"JUZ 1"`, `"JUZ 'AMMA"`).
 * - Eastern Arabic-Indic digits in Arabic RTL (`"الجزء ١"`, `"جزء عمّ"`).
 * - NO unauthorized trailing `"Page N"` label.
 */
@Composable
fun JuzStickyHeader(
    header: FfiSurahListRow.JuzHeader,
    modifier: Modifier = Modifier,
    horizontalPadding: Dp = 16.dp,
    onOpenPage: ((Int) -> Unit)? = null,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val label = formatLocalizedJuzHeader(header.juz.toInt(), strings)

    Box(
        modifier = modifier
            .fillMaxWidth()
            .background(colors.background)
            .let { base ->
                if (onOpenPage != null) {
                    base.clickable { onOpenPage(header.startPage.toInt()) }
                } else {
                    base
                }
            }
            .padding(start = horizontalPadding, end = horizontalPadding, top = 14.dp, bottom = 6.dp),
    ) {
        Text(
            text = label,
            style = type.style(12f, FontWeight.SemiBold, letterSpacing = 0.8.sp),
            color = colors.textSecondary,
            maxLines = 1,
        )
    }
}

/**
 * Inline tablet Juz label placed above multi-column Surah cells when `row.hasJuzStarts == true`
 * (`SurahsView.tsx:202-231, 425-435`, `B-03`, `A5A-V01`). Renders `' '` on sibling columns where
 * `juz == null` so all rows stay horizontally aligned.
 */
@Composable
fun InlineTabletJuzLabel(
    juz: Int?,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val label = if (juz != null) formatLocalizedJuzHeader(juz, strings) else " "

    Text(
        text = label,
        style = type.style(12f, FontWeight.SemiBold, letterSpacing = 0.8.sp),
        color = if (juz != null) colors.textSecondary else Color.Transparent,
        maxLines = 1,
        modifier = modifier
            .fillMaxWidth()
            .padding(start = 12.dp, end = 12.dp, top = 14.dp, bottom = 2.dp),
    )
}

/**
 * Tablet table column header paired with `SurahListRow(tableColumns = true)`, matching
 * `ReciterProfile.tsx` (`A5B-V09`):
 * - Uppercase `12sp SemiBold` (`letterSpacing = 0.8sp`), leading `64dp` glyph spacer + `4dp` start
 *   offset, Revelation `130dp`, Verses `80dp` start-aligned, NO bottom divider.
 */
@Composable
fun SurahTableHeader(modifier: Modifier = Modifier) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current

    fun headerText(key: String): String {
        val raw = strings.get(key)
        return if (strings.isRtl) raw else raw.uppercase(Locale.getDefault())
    }

    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(start = 12.dp, end = 12.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Spacer(modifier = Modifier.width(64.dp))
        Text(
            text = headerText("home:surahItem.columnSurah"),
            style = type.style(12f, FontWeight.SemiBold, letterSpacing = 0.8.sp),
            color = colors.textSecondary,
            maxLines = 1,
            modifier = Modifier
                .weight(1f)
                .padding(start = 4.dp),
        )
        Text(
            text = headerText("home:surahItem.columnRevelation"),
            style = type.style(12f, FontWeight.SemiBold, letterSpacing = 0.8.sp),
            color = colors.textSecondary,
            maxLines = 1,
            modifier = Modifier.width(130.dp),
        )
        Text(
            text = headerText("home:surahItem.columnVerses"),
            style = type.style(12f, FontWeight.SemiBold, letterSpacing = 0.8.sp),
            color = colors.textSecondary,
            maxLines = 1,
            modifier = Modifier.width(80.dp),
        )
        Spacer(modifier = Modifier.width(50.dp))
    }
}

/** Exact `develop-ref/utils/gradientColors.ts:4-15` pool used by `SurahCard` divider (`A5A-R2-V02`). */
private val SURAH_GRADIENT_COLORS: List<Color> = listOf(
    Color(0xFF7C3AED),
    Color(0xFF2563EB),
    Color(0xFF059669),
    Color(0xFFDC2626),
    Color(0xFFEA580C),
    Color(0xFF0891B2),
    Color(0xFFBE185D),
    Color(0xFF4F46E5),
    Color(0xFFB45309),
    Color(0xFF047857),
)

/** The two title gradient colors of [surahId] (`GradientText.tsx`), fixed per surah instead of random per launch. */
internal fun activeSurahTitleColors(surahId: Int): List<Color> = listOf(
    SURAH_GRADIENT_COLORS[surahId.mod(SURAH_GRADIENT_COLORS.size)],
    SURAH_GRADIENT_COLORS[(surahId + 4).mod(SURAH_GRADIENT_COLORS.size)],
)

/** [base] painted with the surah's own gradient. Pass `Color.Unspecified` as the text color with it. */
fun activeSurahTitleStyle(base: TextStyle, surahId: Int): TextStyle =
    base.copy(brush = Brush.horizontalGradient(activeSurahTitleColors(surahId)))

/** What tapping a surah row does on the screen that shows it (`utils/surahRowA11y.ts`). */
enum class SurahRowPressAction { READ, PLAY }

private val SurahRowPressAction.hintKey: String
    get() = when (this) {
        SurahRowPressAction.READ -> "home:surahItem.a11yReadHint"
        SurahRowPressAction.PLAY -> "home:surahItem.a11yPlayHint"
    }

/** One spoken label for a surah row or card (`SurahItem.tsx:219-227`); null parts are left out. */
internal fun surahRowA11yLabel(
    name: String,
    meaning: String?,
    verses: String,
    playing: String?,
    downloaded: String?,
    separator: String,
): String = listOfNotNull(name, meaning, verses, playing, downloaded).joinToString(separator)

@Composable
private fun rememberSurahA11yLabel(
    surah: SurahMeta,
    isCurrentlyPlaying: Boolean,
    isDownloaded: Boolean,
): String {
    val strings = LocalBayaanStrings.current
    return remember(strings, surah, isCurrentlyPlaying, isDownloaded) {
        surahRowA11yLabel(
            name = strings.format(
                "home:surahItem.a11yName",
                mapOf("name" to surahDisplayName(surah, strings.isRtl)),
            ),
            meaning = surahMeaningOrNull(surah, strings.isRtl),
            verses = strings.plural("home:surahItem.verses", surah.versesCount.toLong()),
            playing = if (isCurrentlyPlaying) strings.get("home:surahItem.a11yPlaying") else null,
            downloaded = if (isDownloaded) strings.get("common:status.downloaded") else null,
            separator = strings.get("home:surahItem.a11ySeparator"),
        )
    }
}

/** Keeps visuals already covered by the row label out of TalkBack. */
private fun Modifier.coveredByRowLabel(): Modifier = semantics { hideFromAccessibility() }

/**
 * Authoritative Surah card matching `develop-ref/components/cards/SurahCard.tsx` (`A5A-V07`, `A5A-V11`, `A5A-R2-V02`):
 * - Transparent `20dp`-clipped container with `SurahGradientMesh` directly over `colors.background`
 *   (NO stark white/opaque card fill and NO hairline border!).
 * - Landscape height (`120.dp` default matching `moderateScale(120)`), corner badges at `4.dp`.
 * - Two-tone [MakkahPlaceIcon] (`secondaryColor = colors.background`) or [BayaanIcon.Madinah].
 * - Options `•••` button rendered ONLY when [onOptionsClick] is provided (omitted on Surahs tab &
 *   Browse All Surahs where long-press opens options).
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun SurahCard(
    surah: SurahMeta,
    paletteHexColors: List<String>,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    onLongClick: (() -> Unit)? = null,
    onOptionsClick: (() -> Unit)? = null,
    isCurrentTrack: Boolean = false,
    isCurrentlyPlaying: Boolean = false,
    isLoved: Boolean = false,
    isDownloaded: Boolean = false,
    cardHeight: Dp = 120.dp,
    pressAction: SurahRowPressAction = SurahRowPressAction.PLAY,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val glyphFont = rememberSurahNamesGlyphFontFamily()
    val haptics = LocalHapticFeedback.current

    val displayName = surahDisplayName(surah, strings.isRtl)
    val meaning = surahMeaningOrNull(surah, strings.isRtl)
        ?: bayaanPlural("common:counts.ayahs", surah.versesCount.toLong())
    val dividerColor = remember(surah.id) {
        SURAH_GRADIENT_COLORS[surah.id % SURAH_GRADIENT_COLORS.size].copy(alpha = 0.15f)
    }

    val shape = RoundedCornerShape(20.dp)
    val a11yDescription = rememberSurahA11yLabel(surah, isCurrentlyPlaying, isDownloaded)
    val titleStyle = type.style(12f, FontWeight.Bold, letterSpacing = 0.2.sp)
    val activeTitleStyle = remember(titleStyle, surah.id) { activeSurahTitleStyle(titleStyle, surah.id) }

    Box(
        modifier = modifier
            .height(cardHeight)
            .clip(shape)
            .combinedClickable(
                role = Role.Button,
                onClickLabel = bayaanString(pressAction.hintKey),
                onLongClickLabel = bayaanString("home:surahItem.a11yMoreAction"),
                onLongClick = (onLongClick ?: onOptionsClick)?.let { openOptions ->
                    {
                        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                        openOptions()
                    }
                },
                onClick = onClick,
            )
            .semantics { contentDescription = a11yDescription },
    ) {
        SurahGradientMesh(
            paletteHexColors = paletteHexColors,
            isDark = colors.isDark,
            modifier = Modifier.fillMaxSize(),
        )

        // Top-start plain number badge (top: 4dp, start: 4dp, min 16x16dp; SurahCard.tsx:247-268)
        Box(
            modifier = Modifier
                .align(Alignment.TopStart)
                .coveredByRowLabel()
                .padding(start = 4.dp, top = 4.dp)
                .defaultMinSize(minWidth = 16.dp, minHeight = 16.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = bayaanNumber(surah.id),
                style = type.style(10f, FontWeight.Bold),
                color = colors.text,
            )
        }

        // Top-end revelation icon (top: 4dp, end: 4dp, padding: 3dp)
        Box(
            modifier = Modifier
                .align(Alignment.TopEnd)
                .coveredByRowLabel()
                .padding(end = 4.dp, top = 4.dp)
                .padding(3.dp),
            contentAlignment = Alignment.Center,
        ) {
            if (surah.revelationPlace == RevelationPlace.MAKKAH) {
                MakkahPlaceIcon(
                    color = colors.text(0.80f),
                    secondaryColor = colors.background,
                    contentDescription = null,
                    modifier = Modifier.size(15.dp),
                )
            } else {
                BayaanIconImage(
                    icon = BayaanIcon.Madinah,
                    contentDescription = null,
                    tint = colors.text(0.80f),
                    modifier = Modifier.size(15.dp),
                )
            }
        }

        // Center calligraphic glyph + 30% divider + name + meaning (SurahCard.tsx:197-228,274-279)
        Column(
            modifier = Modifier
                .fillMaxSize()
                .coveredByRowLabel()
                .padding(horizontal = 6.dp, vertical = 6.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            Text(
                text = SurahGlyphMap.glyphFor(surah.id),
                fontFamily = glyphFont,
                fontSize = 26.sp,
                color = colors.text,
                style = androidx.compose.ui.text.TextStyle(
                    shadow = Shadow(
                        color = Color.Black.copy(alpha = 0.10f),
                        offset = Offset(0f, 1f),
                        blurRadius = 2f,
                    ),
                ),
                maxLines = 1,
            )
            Spacer(modifier = Modifier.height(2.dp))
            Box(
                modifier = Modifier
                    .fillMaxWidth(0.30f)
                    .height(1.dp)
                    .background(dividerColor),
            )
            Spacer(modifier = Modifier.height(2.dp))
            Text(
                text = displayName,
                style = if (isCurrentTrack) activeTitleStyle else titleStyle,
                color = if (isCurrentTrack) Color.Unspecified else colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Center,
            )
            Text(
                text = meaning,
                style = type.style(9f, FontWeight.Medium, letterSpacing = 0.1.sp),
                color = colors.textSecondary(0.90f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Center,
            )
        }

        // Bottom-center loved & downloaded badges
        if (isLoved || isDownloaded) {
            Row(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .coveredByRowLabel()
                    .padding(bottom = 5.dp),
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (isLoved) {
                    BayaanIconImage(
                        icon = BayaanIcon.Heart,
                        contentDescription = null,
                        filled = true,
                        tint = colors.text,
                        modifier = Modifier.size(12.dp),
                    )
                }
                if (isDownloaded) {
                    Icon(
                        imageVector = A5FeatherIcons.ArrowDownCircle,
                        contentDescription = null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(12.dp),
                    )
                }
            }
        }

        // Bottom-end NowPlayingBars or optional MoreHorizontal button
        val moreOptionsLabel = bayaanString("home:surahItem.moreOptions")
        if (isCurrentTrack) {
            Box(
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(6.dp)
                    .size(24.dp)
                    .let { m ->
                        if (onOptionsClick != null) {
                            m
                                .clickable(
                                    role = Role.Button,
                                    onClickLabel = moreOptionsLabel,
                                    onClick = onOptionsClick,
                                )
                                .semantics { contentDescription = moreOptionsLabel }
                        } else {
                            m
                        }
                    },
                contentAlignment = Alignment.Center,
            ) {
                NowPlayingBars(
                    isPlaying = isCurrentlyPlaying,
                    paletteHexColors = paletteHexColors,
                )
            }
        } else if (onOptionsClick != null) {
            Box(
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(6.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .background(colors.textSecondary(0.10f))
                    .clickable(
                        role = Role.Button,
                        onClickLabel = moreOptionsLabel,
                        onClick = onOptionsClick,
                    )
                    .semantics { contentDescription = moreOptionsLabel }
                    .padding(horizontal = 5.dp, vertical = 3.dp),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = A5FeatherIcons.MoreHorizontal,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(15.dp),
                )
            }
        }
    }
}

/**
 * Authoritative Surah list row matching `develop-ref/components/SurahItem.tsx` (`A5A-V01`,
 * `A5A-V05`, `A5A-V11`, `A5B-V08`, `A5B-V09`):
 * - Leading `60dp x 45dp` calligraphic `surah_names.ttf` glyph (`20sp` phone / `22sp` tablet).
 * - Info column:
 *   - Title `"<localizedId>. <displayName>"` (`13sp Bold` phone / `16sp Bold` tableColumns) +
 *     optional filled Heart beside title when loved.
 *   - Subtitle row: optional `12dp` download progress / `ArrowDownCircle` + `{meaning ?? verses}`
 *     in `11sp Medium` (phone) / `13sp Medium` (tableColumns) — NO `" · N verses"` suffix!
 *   - Phone (`!tableColumns`): compact `3dp`-radius bordered `Makkah`/`Madinah` chip stacked
 *     **below** the subtitle (`card@80%` fill, `1dp border@10%`, `13dp` two-tone icon, `9sp Medium`),
 *     giving multi-column tablet rows full `~215dp+` title width with zero truncation!
 * - Tablet `tableColumns`: Revelation column (`130dp`, plain `14sp Medium` `"Makkah"`/`"Madinah"`,
 *   NO icon prefix) + Verses column (`80dp`, start-aligned `14sp Medium`).
 * - Trailing `optionsZone` (`NowPlayingBars` or `•••`) rendered ONLY when `isCurrentTrack` or
 *   `onOptionsClick != null` (omitted on Surahs tab & Browse All Surahs).
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun SurahListRow(
    surah: SurahMeta,
    paletteHexColors: List<String>,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    onLongClick: (() -> Unit)? = null,
    onOptionsClick: (() -> Unit)? = null,
    isCurrentTrack: Boolean = false,
    isCurrentlyPlaying: Boolean = false,
    isLoved: Boolean = false,
    isDownloaded: Boolean = false,
    downloadProgress: Float? = null,
    tableColumns: Boolean = false,
    optionsDropdownContent: (@Composable () -> Unit)? = null,
    pressAction: SurahRowPressAction = SurahRowPressAction.PLAY,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val glyphFont = rememberSurahNamesGlyphFontFamily()
    val haptics = LocalHapticFeedback.current

    val displayName = surahDisplayName(surah, strings.isRtl)
    val titleText = "${bayaanNumber(surah.id)}. $displayName"
    val versesLabel = bayaanPlural("home:surahItem.verses", surah.versesCount.toLong())
    val meaning = surahMeaningOrNull(surah, strings.isRtl)
    val subtitle = meaning ?: versesLabel
    val revelationLabel = bayaanString(
        if (surah.revelationPlace == RevelationPlace.MAKKAH) {
            "home:surahItem.makkah"
        } else {
            "home:surahItem.madinah"
        },
    )

    val a11yDescription = rememberSurahA11yLabel(
        surah = surah,
        isCurrentlyPlaying = isCurrentlyPlaying,
        isDownloaded = isDownloaded && downloadProgress == null,
    )
    val titleStyle = type.style(if (tableColumns) 16f else 13f, FontWeight.Bold)
    val activeTitleStyle = remember(titleStyle, surah.id) { activeSurahTitleStyle(titleStyle, surah.id) }
    // Sized in dp: the glyph has a fixed box and cannot wrap, so it must not follow the font scale.
    val glyphSize = with(LocalDensity.current) { (if (tableColumns) 22.dp else 20.dp).toSp() }

    val chipBg = colors.card.copy(alpha = 0.80f)

    Row(
        modifier = modifier
            .fillMaxWidth()
            .combinedClickable(
                role = Role.Button,
                onClickLabel = bayaanString(pressAction.hintKey),
                onLongClickLabel = bayaanString("home:surahItem.a11yMoreAction"),
                onLongClick = (onLongClick ?: onOptionsClick)?.let { openOptions ->
                    {
                        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                        openOptions()
                    }
                },
                onClick = onClick,
            )
            .padding(horizontal = 12.dp, vertical = if (tableColumns) 10.dp else 8.dp)
            .semantics { contentDescription = a11yDescription },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        // Calligraphic surah_names.ttf glyph (60dp x 45dp)
        Box(
            modifier = Modifier
                .size(width = 60.dp, height = 45.dp)
                .coveredByRowLabel(),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = SurahGlyphMap.glyphFor(surah.id),
                fontFamily = glyphFont,
                fontSize = glyphSize,
                color = colors.text,
                maxLines = 1,
            )
        }

        Spacer(modifier = Modifier.width(8.dp))

        // Info column: title + subtitle + (phone/multi-col) compact revelation chip below
        Column(
            modifier = Modifier
                .weight(1f)
                .coveredByRowLabel(),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text(
                    text = titleText,
                    style = if (isCurrentTrack) activeTitleStyle else titleStyle,
                    color = if (isCurrentTrack) Color.Unspecified else colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (isLoved) {
                    BayaanIconImage(
                        icon = BayaanIcon.Heart,
                        contentDescription = null,
                        filled = true,
                        tint = colors.text,
                        modifier = Modifier.size(13.dp),
                    )
                }
            }

            Row(
                modifier = Modifier.padding(bottom = if (tableColumns) 0.dp else 3.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                when {
                    downloadProgress != null -> {
                        CircularProgressIndicator(
                            progress = { downloadProgress.coerceIn(0f, 1f) },
                            modifier = Modifier.size(12.dp),
                            strokeWidth = 1.6.dp,
                            color = colors.text,
                            trackColor = colors.text(0.15f),
                        )
                    }
                    isDownloaded -> {
                        Icon(
                            imageVector = A5FeatherIcons.ArrowDownCircle,
                            contentDescription = null,
                            tint = colors.textSecondary,
                            modifier = Modifier.size(12.dp),
                        )
                    }
                }
                Text(
                    text = subtitle,
                    style = type.style(if (tableColumns) 13f else 11f, FontWeight.Medium),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }

            if (!tableColumns) {
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(3.dp))
                        .background(chipBg)
                        .border(1.dp, colors.border.copy(alpha = 0.10f), RoundedCornerShape(3.dp))
                        .padding(horizontal = 5.dp, vertical = 1.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(3.dp),
                ) {
                    if (surah.revelationPlace == RevelationPlace.MAKKAH) {
                        MakkahPlaceIcon(
                            color = colors.textSecondary,
                            secondaryColor = chipBg,
                            modifier = Modifier.size(13.dp),
                        )
                    } else {
                        BayaanIconImage(
                            icon = BayaanIcon.Madinah,
                            contentDescription = null,
                            tint = colors.textSecondary,
                            modifier = Modifier.size(13.dp),
                        )
                    }
                    Text(
                        text = revelationLabel,
                        style = type.style(9f, FontWeight.Medium),
                        color = colors.textSecondary,
                        maxLines = 1,
                    )
                }
            }
        }

        if (tableColumns) {
            // Tablet table Revelation column (130dp): plain text, NO icon prefix
            Text(
                text = revelationLabel,
                style = type.style(14f, FontWeight.Medium),
                color = colors.text,
                maxLines = 1,
                modifier = Modifier
                    .width(130.dp)
                    .coveredByRowLabel(),
            )
            // Tablet table Verses column (80dp): start-aligned
            Text(
                text = bayaanNumber(surah.versesCount),
                style = type.style(14f, FontWeight.Medium),
                color = colors.text,
                maxLines = 1,
                modifier = Modifier
                    .width(80.dp)
                    .coveredByRowLabel(),
            )
        }

        // Trailing options zone (Reciter Profile / explicit options callers ONLY)
        if (isCurrentTrack || onOptionsClick != null) {
            val moreOptionsLabel = bayaanString("home:surahItem.moreOptions")
            Box(
                modifier = Modifier
                    .width(50.dp)
                    .height(40.dp)
                    .let { m ->
                        if (onOptionsClick != null) {
                            m
                                .clip(CircleShape)
                                .clickable(
                                    role = Role.Button,
                                    onClickLabel = moreOptionsLabel,
                                    onClick = onOptionsClick,
                                )
                                .semantics { contentDescription = moreOptionsLabel }
                        } else {
                            m
                        }
                    },
                contentAlignment = Alignment.Center,
            ) {
                if (isCurrentTrack) {
                    NowPlayingBars(
                        isPlaying = isCurrentlyPlaying,
                        paletteHexColors = paletteHexColors,
                    )
                } else {
                    Icon(
                        imageVector = A5FeatherIcons.MoreHorizontal,
                        contentDescription = null,
                        tint = colors.text,
                        modifier = Modifier.size(18.dp),
                    )
                }
                optionsDropdownContent?.invoke()
            }
        }
    }
}

/**
 * Continue Reading / Surah of the Day hero matching `ContinueReadingHero.tsx` + `SurahsHero.tsx`,
 * paired side-by-side with `ContinueListeningHero.tsx` (`fw-ribbon` + `56dp` circular reciter
 * avatar + `48dp` inline Play/Pause + `4dp` progress bar) on tablets when listening history exists
 * (`A5A-V03`).
 */
@Composable
fun ContinueReadingHeroSection(
    surah: SurahMeta,
    isContinueReading: Boolean,
    @Suppress("UNUSED_PARAMETER") resumePage: Int?,
    paletteHexColors: List<String>,
    onOpenReading: () -> Unit,
    modifier: Modifier = Modifier,
    heroTheme: FfiHeroColorTheme? = null,
    onLongPressReading: (() -> Unit)? = null,
    @Suppress("UNUSED_PARAMETER") onQuickPlay: (() -> Unit)? = null,
    isTablet: Boolean = false,
    recentListening: FfiListeningHistoryEntry? = null,
    recentListeningSurah: SurahMeta? = null,
    recentListeningReciterName: String? = null,
    recentListeningReciterCanonicalName: String? = null,
    recentListeningReciterImageUrl: String? = null,
    isListeningPlaying: Boolean = false,
    @Suppress("UNUSED_PARAMETER") recentListeningPalette: List<String> = emptyList(),
    onResumeListening: (() -> Unit)? = null,
) {
    val showTabletListening = isTablet &&
        recentListening != null &&
        recentListeningSurah != null &&
        onResumeListening != null

    if (showTabletListening) {
        val entry = recentListening!!
        val progress = if (entry.durationMs > 0uL) {
            (entry.positionMs.toDouble() / entry.durationMs.toDouble()).toFloat().coerceIn(0f, 1f)
        } else {
            0f
        }
        Row(
            modifier = modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp),
            horizontalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            ReadingHeroCard(
                surah = surah,
                isContinueReading = isContinueReading,
                heroTheme = heroTheme,
                paletteHexColors = paletteHexColors,
                onOpenReading = onOpenReading,
                onLongPress = onLongPressReading,
                modifier = Modifier
                    .weight(1f)
                    .height(150.dp),
            )
            ListeningHeroCard(
                surah = recentListeningSurah!!,
                reciterDisplayName = recentListeningReciterName.orEmpty(),
                reciterCanonicalName = recentListeningReciterCanonicalName ?: recentListeningReciterName.orEmpty(),
                reciterImageUrl = recentListeningReciterImageUrl,
                progress = progress,
                isPlaying = isListeningPlaying,
                onClick = onResumeListening!!,
                modifier = Modifier
                    .weight(1f)
                    .height(150.dp),
            )
        }
    } else {
        Box(
            modifier = modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp),
        ) {
            ReadingHeroCard(
                surah = surah,
                isContinueReading = isContinueReading,
                heroTheme = heroTheme,
                paletteHexColors = paletteHexColors,
                onOpenReading = onOpenReading,
                onLongPress = onLongPressReading,
                modifier = Modifier
                    .fillMaxWidth()
                    .height(150.dp),
            )
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ReadingHeroCard(
    surah: SurahMeta,
    isContinueReading: Boolean,
    heroTheme: FfiHeroColorTheme?,
    paletteHexColors: List<String>,
    onOpenReading: () -> Unit,
    onLongPress: (() -> Unit)?,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val glyphFont = rememberSurahNamesGlyphFontFamily()
    val haptics = LocalHapticFeedback.current
    val shape = RoundedCornerShape(20.dp)

    // Colors from Rust pickHeroTheme(sessionSeed) matching heroThemes.ts (fallback: royal theme)
    val baseBg = remember(heroTheme, colors.isDark) {
        if (heroTheme != null) {
            parseHexColor(if (colors.isDark) heroTheme.bgStart else heroTheme.bgLightStart)
        } else {
            if (colors.isDark) Color(0xFF1A1025) else Color(0xFFF3ECFA)
        }
    }
    val primaryColor = remember(heroTheme, colors.isDark) {
        if (heroTheme != null) {
            parseHexColor(if (colors.isDark) heroTheme.accentLight else heroTheme.accentDark)
        } else {
            if (colors.isDark) Color(0xFFE9D5FF) else Color(0xFF5B21B6)
        }
    }
    val titleColor = remember(heroTheme, colors.isDark) {
        if (heroTheme != null) {
            parseHexColor(if (colors.isDark) heroTheme.accentDim else heroTheme.accentDark)
        } else {
            if (colors.isDark) Color(0xFFA78BFA) else Color(0xFF5B21B6)
        }
    }
    val meaningColor = remember(heroTheme, colors.isDark) {
        if (heroTheme != null) {
            parseHexColor(if (colors.isDark) heroTheme.accent else heroTheme.accentDark)
        } else {
            if (colors.isDark) Color(0xFFC084FC) else Color(0xFF5B21B6)
        }
    }

    val overline = bayaanString(
        if (isContinueReading) "home:hero.continueReading" else "home:hero.surahOfTheDay",
    )
    val displayName = surahDisplayName(surah, strings.isRtl)
    val surahMeaning = surahMeaningOrNull(surah, strings.isRtl)
    val versesStatRaw = bayaanString("home:hero.verses")
    val numberStatRaw = bayaanString("home:hero.number")
    val versesStatLabel = if (strings.isRtl) versesStatRaw else versesStatRaw.uppercase(Locale.getDefault())
    val numberStatLabel = if (strings.isRtl) numberStatRaw else numberStatRaw.uppercase(Locale.getDefault())

    Box(
        modifier = modifier
            .clip(shape)
            .background(baseBg)
            .combinedClickable(
                onClick = onOpenReading,
                onLongClick = if (onLongPress != null) {
                    {
                        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                        onLongPress()
                    }
                } else {
                    null
                },
            ),
    ) {
        SurahGradientMesh(
            paletteHexColors = paletteHexColors,
            isDark = colors.isDark,
            modifier = Modifier.fillMaxSize(),
        )

        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(10.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            // Top section: overline + Makkah/Madinah icon + centered 30sp calligraphic glyph (SurahsHero.tsx:204-242)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 3.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(bottom = 2.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = overline,
                        style = type.style(10f, FontWeight.Bold, letterSpacing = 0.8.sp),
                        color = titleColor,
                        maxLines = 1,
                    )
                    if (surah.revelationPlace == RevelationPlace.MAKKAH) {
                        MakkahPlaceIcon(
                            color = primaryColor,
                            secondaryColor = baseBg,
                            contentDescription = bayaanString("home:surahItem.makkah"),
                            modifier = Modifier.size(20.dp),
                        )
                    } else {
                        BayaanIconImage(
                            icon = BayaanIcon.Madinah,
                            contentDescription = bayaanString("home:surahItem.madinah"),
                            tint = primaryColor,
                            modifier = Modifier.size(12.dp),
                        )
                    }
                }
                Text(
                    text = SurahGlyphMap.glyphFor(surah.id),
                    fontFamily = glyphFont,
                    fontSize = 30.sp,
                    color = primaryColor,
                    style = androidx.compose.ui.text.TextStyle(
                        shadow = Shadow(
                            color = Color.Black.copy(alpha = 0.20f),
                            offset = Offset(0f, 1f),
                            blurRadius = 4f,
                        ),
                    ),
                    textAlign = TextAlign.Center,
                    maxLines = 1,
                )
            }

            // Bottom section: centered Surah name + optional English meaning + plain stats row (SurahsHero.tsx:243-278)
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(
                    text = displayName,
                    style = type.style(18f, FontWeight.Bold),
                    color = primaryColor,
                    textAlign = TextAlign.Center,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(bottom = 1.dp),
                )
                if (surahMeaning != null) {
                    Text(
                        text = surahMeaning,
                        style = type.style(11f, FontWeight.Medium),
                        color = meaningColor,
                        textAlign = TextAlign.Center,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(bottom = 3.dp),
                    )
                }
                Row(
                    horizontalArrangement = Arrangement.spacedBy(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = bayaanNumber(surah.versesCount),
                            style = type.style(10f, FontWeight.Bold),
                            color = primaryColor,
                        )
                        Text(
                            text = versesStatLabel,
                            style = type.style(8f, FontWeight.Medium),
                            color = titleColor,
                        )
                    }
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = bayaanNumber(surah.id),
                            style = type.style(10f, FontWeight.Bold),
                            color = primaryColor,
                        )
                        Text(
                            text = numberStatLabel,
                            style = type.style(8f, FontWeight.Medium),
                            color = titleColor,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun ListeningHeroCard(
    surah: SurahMeta,
    reciterDisplayName: String,
    reciterCanonicalName: String,
    reciterImageUrl: String?,
    progress: Float,
    isPlaying: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val shape = RoundedCornerShape(20.dp)

    val labelColor = if (colors.isDark) Color.White.copy(alpha = 0.50f) else Color.Black.copy(alpha = 0.45f)
    val subtitleColor = if (colors.isDark) Color.White else Color(0xFF1A1A2E)
    val trackBg = if (colors.isDark) Color.White.copy(alpha = 0.15f) else Color.Black.copy(alpha = 0.10f)
    val surahName = surahDisplayName(surah, strings.isRtl)
    val clampedProgress = progress.coerceIn(0f, 1f)

    Box(
        modifier = modifier
            .clip(shape)
            .clickable(role = Role.Button, onClick = onClick),
    ) {
        FWRibbonBackgroundCanvas(
            isDark = colors.isDark,
            modifier = Modifier.fillMaxSize(),
        )

        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(14.dp),
            verticalArrangement = Arrangement.SpaceBetween,
        ) {
            Text(
                text = bayaanString("home:hero.continueListening"),
                style = type.style(10f, FontWeight.Bold, letterSpacing = 0.8.sp),
                color = labelColor,
                maxLines = 1,
            )

            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                ReciterPortrait(
                    imageUrl = reciterImageUrl,
                    reciterName = reciterCanonicalName,
                    displayName = reciterDisplayName,
                    shape = CircleShape,
                    iconSize = 24.dp,
                    modifier = Modifier.size(56.dp),
                )
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = surahName,
                        style = type.style(18f, FontWeight.Bold),
                        color = subtitleColor,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (reciterDisplayName.isNotBlank()) {
                        Text(
                            text = reciterDisplayName,
                            style = type.style(13f, FontWeight.Medium),
                            color = labelColor,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(top = 2.dp),
                        )
                    }
                }
                Box(
                    modifier = Modifier
                        .size(48.dp)
                        .clip(CircleShape)
                        .background(colors.text),
                    contentAlignment = Alignment.Center,
                ) {
                    BayaanIconImage(
                        icon = if (isPlaying) BayaanIcon.Pause else BayaanIcon.Play,
                        contentDescription = bayaanString(
                            if (isPlaying) "common:actions.pause" else "common:actions.play",
                        ),
                        tint = colors.background,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }

            // Bottom 4dp horizontal playback progress bar
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(4.dp)
                    .clip(RoundedCornerShape(2.dp))
                    .background(trackBg),
            ) {
                if (clampedProgress > 0f) {
                    Box(
                        modifier = Modifier
                            .fillMaxHeight()
                            .fillMaxWidth(clampedProgress)
                            .background(colors.text),
                    )
                }
            }
        }
    }
}

/** Download row label: a finished download can be removed, a running one shows its percentage. */
internal fun surahDownloadOptionLabel(
    strings: BayaanStrings,
    isDownloaded: Boolean,
    isDownloading: Boolean,
    downloadProgress: Float?,
): String = when {
    isDownloaded -> strings.get("sheets:downloadOptions.removeTitle")
    isDownloading && downloadProgress != null -> strings.format(
        "sheets:options.downloading",
        mapOf("percent" to strings.formatNumber((downloadProgress.coerceIn(0f, 1f) * 100).roundToInt())),
    )
    isDownloading -> strings.get("common:status.downloading")
    else -> strings.get("common:actions.download")
}

/**
 * Builds canonical Material 3 [BayaanMenuEntry] list for Surah options (used by anchored tablet
 * [BayaanDropdownMenu] on `•••` tap, matching `m-03` & `OptionsMenu.tsx`).
 */
fun buildSurahDropdownEntries(
    strings: BayaanStrings,
    hasOpenInMushaf: Boolean,
    hasPlayNext: Boolean,
    hasAddToQueue: Boolean,
    hasToggleLove: Boolean,
    isLoved: Boolean,
    hasAddToPlaylist: Boolean,
    hasDownloadOrRemove: Boolean,
    isDownloaded: Boolean,
    isDownloading: Boolean,
    hasShare: Boolean,
    hasSwitchReciter: Boolean = false,
    hasLearnAbout: Boolean = false,
    downloadProgress: Float? = null,
): List<BayaanMenuEntry> {
    val primary = mutableListOf<BayaanMenuItem>()
    primary += BayaanMenuItem(id = "play", title = strings.get("sheets:options.playNow"))
    if (hasOpenInMushaf) {
        primary += BayaanMenuItem(id = "mushaf", title = strings.get("sheets:whichAyah.openMushaf"))
    }
    if (hasPlayNext) {
        primary += BayaanMenuItem(id = "play_next", title = strings.get("player:queue.playNext"))
    }
    if (hasAddToQueue) {
        primary += BayaanMenuItem(id = "add_queue", title = strings.get("sheets:options.addToQueue"))
    }

    val library = mutableListOf<BayaanMenuItem>()
    if (hasToggleLove) {
        library += BayaanMenuItem(
            id = "love",
            title = strings.get(
                if (isLoved) "sheets:options.removeFromLoved" else "sheets:options.addToLoved",
            ),
            checked = isLoved,
        )
    }
    if (hasAddToPlaylist) {
        library += BayaanMenuItem(id = "playlist", title = strings.get("sheets:options.addToCollection"))
    }
    if (hasDownloadOrRemove) {
        library += BayaanMenuItem(
            id = "download",
            title = surahDownloadOptionLabel(strings, isDownloaded, isDownloading, downloadProgress),
            destructive = isDownloaded,
            enabled = isDownloaded || !isDownloading,
        )
    }
    if (hasSwitchReciter) {
        library += BayaanMenuItem(id = "switch_reciter", title = strings.get("home:reciterBrowse.title"))
    }
    if (hasShare) {
        library += BayaanMenuItem(id = "share", title = strings.get("common:actions.share"))
    }
    if (hasLearnAbout) {
        library += BayaanMenuItem(id = "info", title = strings.get("sheets:options.learnAboutSurah"))
    }

    return buildList {
        if (primary.isNotEmpty()) add(BayaanMenuGroup(id = "primary", items = primary))
        if (library.isNotEmpty()) add(BayaanMenuGroup(id = "library", items = library))
    }
}

/**
 * Anchored Material 3 [BayaanDropdownMenu] for tablet `•••` tap on Surah rows (`m-03`).
 */
@Composable
fun SurahOptionsDropdownMenu(
    expanded: Boolean,
    onDismiss: () -> Unit,
    onPlayNow: () -> Unit,
    onOpenInMushaf: (() -> Unit)? = null,
    onPlayNext: (() -> Unit)? = null,
    onAddToQueue: (() -> Unit)? = null,
    isLoved: Boolean = false,
    onToggleLove: (() -> Unit)? = null,
    onAddToPlaylist: (() -> Unit)? = null,
    isDownloaded: Boolean = false,
    isDownloading: Boolean = false,
    onDownloadOrRemove: (() -> Unit)? = null,
    onShare: (() -> Unit)? = null,
    onSwitchReciter: (() -> Unit)? = null,
    downloadProgress: Float? = null,
    onLearnAboutSurah: (() -> Unit)? = null,
) {
    val strings = LocalBayaanStrings.current
    val entries = remember(
        strings,
        onOpenInMushaf != null,
        onPlayNext != null,
        onAddToQueue != null,
        onToggleLove != null,
        isLoved,
        onAddToPlaylist != null,
        onDownloadOrRemove != null,
        isDownloaded,
        isDownloading,
        onShare != null,
        onSwitchReciter != null,
        downloadProgress,
        onLearnAboutSurah != null,
    ) {
        buildSurahDropdownEntries(
            strings = strings,
            hasOpenInMushaf = onOpenInMushaf != null,
            hasPlayNext = onPlayNext != null,
            hasAddToQueue = onAddToQueue != null,
            hasToggleLove = onToggleLove != null,
            isLoved = isLoved,
            hasAddToPlaylist = onAddToPlaylist != null,
            hasDownloadOrRemove = onDownloadOrRemove != null,
            isDownloaded = isDownloaded,
            isDownloading = isDownloading,
            hasShare = onShare != null,
            hasSwitchReciter = onSwitchReciter != null,
            hasLearnAbout = onLearnAboutSurah != null,
            downloadProgress = downloadProgress,
        )
    }

    BayaanDropdownMenu(
        expanded = expanded,
        onDismissRequest = onDismiss,
        entries = entries,
        onSelect = { id ->
            onDismiss()
            when (id) {
                "play" -> onPlayNow()
                "mushaf" -> onOpenInMushaf?.invoke()
                "play_next" -> onPlayNext?.invoke()
                "add_queue" -> onAddToQueue?.invoke()
                "love" -> onToggleLove?.invoke()
                "playlist" -> onAddToPlaylist?.invoke()
                "download" -> onDownloadOrRemove?.invoke()
                "switch_reciter" -> onSwitchReciter?.invoke()
                "share" -> onShare?.invoke()
                "info" -> onLearnAboutSurah?.invoke()
            }
        },
    )
}

/**
 * Reusable adaptive Surah actions sheet (`AdaptiveActionSheet(MENU)` — Material 3 ModalBottomSheet
 * on phones, compact `340dp` centered menu card on tablets, `m-03`) shared across Surahs tab,
 * Browse All Surahs, Reciter Profile, System Playlist Detail, and Search.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SurahOptionsModalSheet(
    surah: SurahMeta,
    onDismiss: () -> Unit,
    onPlayNow: () -> Unit,
    onOpenInMushaf: (() -> Unit)? = null,
    onPlayNext: (() -> Unit)? = null,
    onAddToQueue: (() -> Unit)? = null,
    isLoved: Boolean = false,
    onToggleLove: (() -> Unit)? = null,
    onAddToPlaylist: (() -> Unit)? = null,
    isDownloaded: Boolean = false,
    isDownloading: Boolean = false,
    onDownloadOrRemove: (() -> Unit)? = null,
    onShare: (() -> Unit)? = null,
    onSwitchReciter: (() -> Unit)? = null,
    downloadProgress: Float? = null,
    onGoToReciter: (() -> Unit)? = null,
) {
    var showInfo by rememberSaveable(surah.id) { mutableStateOf(false) }
    if (showInfo) {
        SurahInfoSheet(surah = surah, onDismiss = onDismiss)
        return
    }

    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val glyphFont = rememberSurahNamesGlyphFontFamily()
    val displayName = surahDisplayName(surah, strings.isRtl)

    AdaptiveActionSheet(
        onDismiss = onDismiss,
        tabletPresentation = TabletSheetPresentation.MENU,
        paneLabel = displayName,
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(bottom = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(width = 56.dp, height = 42.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(colors.sheetCard),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = SurahGlyphMap.glyphFor(surah.id),
                    fontFamily = glyphFont,
                    fontSize = with(LocalDensity.current) { 20.dp.toSp() },
                    color = colors.text,
                )
            }
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = "${bayaanNumber(surah.id)}. $displayName",
                    style = type.style(16f, FontWeight.Bold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = bayaanPlural("home:surahItem.verses", surah.versesCount.toLong()),
                    style = type.style(12.5f, FontWeight.Normal),
                    color = colors.textSecondary,
                )
            }
        }

        HorizontalDivider(color = colors.hairline)
        Spacer(modifier = Modifier.height(6.dp))

        // Scrolls so the last options stay reachable in landscape and at large font sizes.
        Column(
            modifier = Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState()),
        ) {
            SurahOptionRow(
                icon = BayaanIcon.Play,
                label = bayaanString("sheets:options.playNow"),
                onClick = {
                    onDismiss()
                    onPlayNow()
                },
            )
            if (onOpenInMushaf != null) {
                SurahOptionRow(
                    icon = BayaanIcon.Quran,
                    label = bayaanString("sheets:whichAyah.openMushaf"),
                    onClick = {
                        onDismiss()
                        onOpenInMushaf()
                    },
                )
            }
            if (onPlayNext != null) {
                SurahOptionRow(
                    icon = BayaanIcon.Next,
                    label = bayaanString("player:queue.playNext"),
                    onClick = {
                        onDismiss()
                        onPlayNext()
                    },
                )
            }
            if (onAddToQueue != null) {
                SurahOptionRow(
                    icon = BayaanIcon.Queue,
                    label = bayaanString("sheets:options.addToQueue"),
                    onClick = {
                        onDismiss()
                        onAddToQueue()
                    },
                )
            }
            if (onToggleLove != null) {
                SurahOptionRow(
                    icon = BayaanIcon.Heart,
                    filled = isLoved,
                    label = bayaanString(
                        if (isLoved) "sheets:options.removeFromLoved" else "sheets:options.addToLoved",
                    ),
                    onClick = {
                        onDismiss()
                        onToggleLove()
                    },
                )
            }
            if (onAddToPlaylist != null) {
                SurahOptionRow(
                    icon = BayaanIcon.Playlist,
                    label = bayaanString("sheets:options.addToCollection"),
                    onClick = {
                        onDismiss()
                        onAddToPlaylist()
                    },
                )
            }
            if (onDownloadOrRemove != null) {
                SurahOptionRow(
                    icon = if (isDownloaded) BayaanIcon.Trash else BayaanIcon.Download,
                    label = surahDownloadOptionLabel(strings, isDownloaded, isDownloading, downloadProgress),
                    enabled = isDownloaded || !isDownloading,
                    onClick = {
                        onDismiss()
                        onDownloadOrRemove()
                    },
                    modifier = Modifier.testTag("surah_option_download_or_remove"),
                )
            }
            if (onSwitchReciter != null) {
                SurahOptionRow(
                    imageVector = A5FeatherIcons.ProfileOutline,
                    label = bayaanString("home:reciterBrowse.title"),
                    onClick = {
                        onDismiss()
                        onSwitchReciter()
                    },
                )
            }
            if (onShare != null) {
                SurahOptionRow(
                    icon = BayaanIcon.Share,
                    label = bayaanString("common:actions.share"),
                    onClick = {
                        onDismiss()
                        onShare()
                    },
                )
            }
            if (onGoToReciter != null) {
                SurahOptionRow(
                    imageVector = A5FeatherIcons.ProfileOutline,
                    label = bayaanString("sheets:options.goToReciter"),
                    onClick = {
                        onDismiss()
                        onGoToReciter()
                    },
                )
            }
            SurahOptionRow(
                imageVector = A5FeatherIcons.LearnAbout,
                label = bayaanString("sheets:options.learnAboutSurah"),
                onClick = { showInfo = true },
                modifier = Modifier.testTag("surah_option_learn_about"),
            )
        }
    }
}

@Composable
private fun SurahOptionRow(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    icon: BayaanIcon? = null,
    imageVector: ImageVector? = null,
    filled: Boolean = false,
    enabled: Boolean = true,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Row(
        modifier = modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .clickable(enabled = enabled, onClick = onClick)
            .alpha(if (enabled) 1f else 0.4f)
            .padding(horizontal = 8.dp, vertical = 13.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        if (icon != null) {
            BayaanIconImage(
                icon = icon,
                contentDescription = null,
                filled = filled,
                tint = colors.text,
                modifier = Modifier.size(20.dp),
            )
        } else if (imageVector != null) {
            Icon(
                imageVector = imageVector,
                contentDescription = null,
                tint = colors.text,
                modifier = Modifier.size(20.dp),
            )
        }
        Text(
            text = label,
            style = type.style(15f, FontWeight.Medium),
            color = colors.text,
        )
    }
}
