package com.bayaan.nativeapp.ui.surahs

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiHeroColorTheme
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.nativeapp.core.model.RevelationPlace
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.reciters.ReciterPortrait
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.util.Locale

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
                    // Taller when the font is large, so that no line is cut.
                    .heightIn(min = 150.dp),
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
                onLongClickLabel = bayaanString(SurahRowPressAction.READ.longPressLabelKey),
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
            modifier = Modifier.matchParentSize(),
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
