package com.bayaan.nativeapp.ui.search

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.reciters.ReciterPortrait
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.theme.Bayaan

/** "Play, Al-Fatihah": the same button on every row is told apart by its surah. */
internal fun BayaanStrings.surahButtonLabel(action: String, surah: SurahMeta): String =
    listOf(action, localizedSurahName(surah, isRtl)).joinToString(get("home:surahItem.a11ySeparator"))

@Composable
internal fun TabletSectionHeader(
    title: String,
    onSeeAll: (() -> Unit)? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(bottom = 10.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = title,
            style = Bayaan.type.style(20f, FontWeight.Bold, letterSpacing = (-0.2).sp),
            color = colors.text,
            modifier = Modifier.semantics { heading() },
        )
        if (onSeeAll != null) {
            Text(
                text = strings.get("common:actions.seeAll", fallback = "See All"),
                style = Bayaan.type.style(14f, FontWeight.SemiBold),
                color = colors.textSecondary,
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .clickable(role = Role.Button, onClick = onSeeAll)
                    .padding(vertical = 4.dp),
            )
        }
    }
}

@Composable
internal fun TabletSurahRow(
    surah: SurahMeta,
    surahGlyphFont: FontFamily,
    onSelect: () -> Unit,
    onPlay: (() -> Unit)?,
    onOptions: (() -> Unit)?,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val playLabel = strings.surahButtonLabel(strings.get("common:actions.play", fallback = "Play"), surah)
    val optionsLabel = strings.surahButtonLabel(
        strings.get("home:surahItem.moreOptions", fallback = "More options"),
        surah,
    )

    Column(modifier = Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            SurahSearchRow(
                surah = surah,
                surahGlyphFont = surahGlyphFont,
                onClick = onSelect,
                onLongClick = onPlay,
                testTagPrefix = "tablet_search_surah",
                modifier = Modifier.weight(1f),
            )
            if (onPlay != null) {
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                    Box(
                        modifier = Modifier
                            .size(38.dp)
                            .clip(CircleShape)
                            .background(colors.text)
                            .clickable(role = Role.Button, onClick = onPlay),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(
                            imageVector = A5FeatherIcons.PlayOutline,
                            contentDescription = playLabel,
                            modifier = Modifier
                                .padding(start = 2.dp)
                                .size((38f * 0.42f).dp),
                            tint = colors.background,
                        )
                    }
                }
            }
            if (onOptions != null) {
                IconButton(
                    onClick = onOptions,
                    modifier = Modifier.size(38.dp),
                ) {
                    Icon(
                        imageVector = A5FeatherIcons.MoreHorizontal,
                        contentDescription = optionsLabel,
                        modifier = Modifier.size(18.dp),
                        tint = colors.text,
                    )
                }
            }
        }
        HorizontalDivider(
            thickness = 0.5.dp,
            color = colors.text(0.08f),
        )
    }
}

@Composable
internal fun TabletReciterTile(
    reciter: SearchReciterItem,
    tileWidth: Dp,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val name = reciter.displayName(strings.isRtl)

    Column(
        modifier = Modifier
            .width(tileWidth)
            .clip(RoundedCornerShape(14.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(vertical = 4.dp)
            .testTag("tablet_search_reciter_${reciter.id}"),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        ReciterPortrait(
            imageUrl = reciter.imageUrl,
            reciterName = reciter.name,
            displayName = name,
            shape = CircleShape,
            iconSize = (tileWidth.value * 0.40f).dp,
            modifier = Modifier.size(tileWidth),
        )
        Text(
            text = name,
            style = Bayaan.type.style(13f, FontWeight.SemiBold),
            color = colors.text,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
    }
}
