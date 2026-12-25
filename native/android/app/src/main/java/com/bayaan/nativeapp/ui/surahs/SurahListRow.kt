package com.bayaan.nativeapp.ui.surahs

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
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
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
    val titleStyle = type.style(if (tableColumns) 16f else 13f, FontWeight.Bold, lineHeight = if (tableColumns) null else 20.4f)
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
                onLongClickLabel = bayaanString(pressAction.longPressLabelKey),
                onLongClick = (onLongClick ?: onOptionsClick)?.let { longPress ->
                    {
                        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                        longPress()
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
                    style = type.style(if (tableColumns) 13f else 11f, FontWeight.Medium, lineHeight = if (tableColumns) null else 16.8f),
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
                        .padding(horizontal = 6.dp, vertical = 2.dp),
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
                        style = type.style(9f, FontWeight.Medium, lineHeight = 13.8f),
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
                    .width(58.dp)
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
