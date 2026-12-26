package com.bayaan.nativeapp.ui.surahs

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.RevelationPlace
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanPlural
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.withRnHeight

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
    val titleStyle = type.style(12f, FontWeight.Bold, letterSpacing = 0.2.sp).withRnHeight()
    val activeTitleStyle = remember(titleStyle, surah.id) { activeSurahTitleStyle(titleStyle, surah.id) }

    Box(
        modifier = modifier
            .height(cardHeight)
            .clip(shape)
            .combinedClickable(
                role = Role.Button,
                onClickLabel = bayaanString(pressAction.hintKey),
                onLongClickLabel = bayaanString(pressAction.longPressLabelKey),
                onLongClick = (onLongClick ?: onOptionsClick)?.let { longPress ->
                    {
                        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                        longPress()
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
                style = type.style(9f, FontWeight.Medium, letterSpacing = 0.1.sp).withRnHeight(),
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
