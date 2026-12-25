package com.bayaan.nativeapp.ui.search

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.reciters.ReciterPortrait
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.theme.Bayaan

private val TABLET_TALL_ART_SIZE = 108.dp
private val TABLET_WIDE_ART_SIZE = 64.dp

@Composable
internal fun TabletTopResultCard(
    hit: UniversalCatalogHitItem,
    tall: Boolean,
    surahGlyphFont: FontFamily,
    onSelectSurah: (SurahMeta) -> Unit,
    onSelectReciter: (SearchReciterItem) -> Unit,
    onPlaySurah: ((SurahMeta) -> Unit)?,
    onSurahOptions: ((SurahMeta) -> Unit)?,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val artSize = if (tall) TABLET_TALL_ART_SIZE else TABLET_WIDE_ART_SIZE
    val faint = colors.text(0.06f)

    val isReciter = hit is UniversalCatalogHitItem.Reciter
    val title: String
    val meta: String?
    val kindLabel: String
    val onOpen: () -> Unit

    when (hit) {
        is UniversalCatalogHitItem.Reciter -> {
            title = hit.reciter.displayName(strings.isRtl)
            meta = if (hit.reciter.rewayatCount > 1) {
                strings.plural(
                    key = "home:reciterCard.rewayatAvailable",
                    count = hit.reciter.rewayatCount.toLong(),
                    fallback = "${hit.reciter.rewayatCount} rewayat available",
                )
            } else {
                hit.reciter.localizedPrimaryRewayah(strings.isRtl)
            }
            kindLabel = strings.get("common:terms.reciter", fallback = "Reciter")
            onOpen = { onSelectReciter(hit.reciter) }
        }
        is UniversalCatalogHitItem.Surah -> {
            val surah = hit.surah
            title = "${strings.formatNumber(surah.id)} · ${localizedSurahName(surah, strings.isRtl)}"
            val verses = strings.plural(
                key = "home:surahItem.verses",
                count = surah.versesCount.toLong(),
                fallback = "${surah.versesCount} verses",
            )
            meta = if (!strings.isRtl && surah.translatedNameEnglish.isNotBlank()) {
                "${surah.translatedNameEnglish} · $verses"
            } else {
                verses
            }
            kindLabel = strings.get("common:terms.surah", fallback = "Surah")
            onOpen = { onSelectSurah(surah) }
        }
    }

    val artSlot: @Composable () -> Unit = {
        when (hit) {
            is UniversalCatalogHitItem.Reciter -> ReciterPortrait(
                imageUrl = hit.reciter.imageUrl,
                reciterName = hit.reciter.name,
                displayName = title,
                shape = CircleShape,
                iconSize = (artSize.value * 0.42f).dp,
                modifier = Modifier.size(artSize),
            )
            is UniversalCatalogHitItem.Surah -> {
                val glyph = surahCalligraphyGlyph(hit.surah.id)
                Box(
                    modifier = Modifier
                        .size(artSize)
                        .clip(RoundedCornerShape(artSize * 0.18f))
                        .background(faint),
                    contentAlignment = Alignment.Center,
                ) {
                    if (glyph != null) {
                        // Sized from the box, not the system font scale, and shrunk when wider than it.
                        val measurer = rememberTextMeasurer()
                        val density = LocalDensity.current
                        val style = remember(glyph, surahGlyphFont, artSize, density) {
                            with(density) {
                                val base = TextStyle(fontFamily = surahGlyphFont, fontSize = (artSize * 0.36f).toSp())
                                val width = measurer.measure(glyph, base, softWrap = false).size.width
                                val room = artSize.toPx() * 0.9f
                                if (width <= room) base else base.copy(fontSize = (artSize * (0.36f * room / width)).toSp())
                            }
                        }
                        Text(
                            text = glyph,
                            style = style,
                            color = colors.text,
                            textAlign = TextAlign.Center,
                            softWrap = false,
                            maxLines = 1,
                        )
                    } else {
                        Text(
                            text = hit.surah.nameArabic,
                            style = Bayaan.type.style(16f, FontWeight.Bold, letterSpacing = 0.sp),
                            color = colors.text,
                            maxLines = 1,
                        )
                    }
                }
            }
        }
    }

    val kindChip: @Composable () -> Unit = {
        Text(
            text = kindLabel,
            style = Bayaan.type.style(12f, FontWeight.SemiBold),
            color = colors.text,
            modifier = Modifier
                .clip(RoundedCornerShape(12.dp))
                .background(faint)
                .padding(horizontal = 10.dp, vertical = 4.dp),
        )
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(18.dp))
            .background(faint)
            .clickable(role = Role.Button, onClick = onOpen)
            .testTag("tablet_search_top_result"),
    ) {
        if (tall) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(20.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                artSlot()
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        text = title,
                        style = Bayaan.type.style(25f, FontWeight.Bold, lineHeight = 31f),
                        color = colors.text,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (!meta.isNullOrBlank()) {
                        Text(
                            text = meta,
                            style = Bayaan.type.style(14f, FontWeight.Medium),
                            color = colors.textSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(47.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    kindChip()
                    if (isReciter) {
                        BayaanIconImage(
                            icon = BayaanIcon.ChevronRight,
                            contentDescription = null,
                            modifier = Modifier
                                .size(22.dp)
                                .rtlMirror(strings.isRtl),
                            tint = colors.textSecondary,
                        )
                    } else if (hit is UniversalCatalogHitItem.Surah) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            if (onSurahOptions != null) {
                                IconButton(
                                    onClick = { onSurahOptions(hit.surah) },
                                    modifier = Modifier
                                        .size(38.dp)
                                        .testTag("tablet_top_result_more"),
                                ) {
                                    Icon(
                                        imageVector = A5FeatherIcons.MoreHorizontal,
                                        contentDescription = strings.surahButtonLabel(
                                            strings.get("home:surahItem.moreOptions", fallback = "More options"),
                                            hit.surah,
                                        ),
                                        modifier = Modifier.size(18.dp),
                                        tint = colors.text,
                                    )
                                }
                            }
                            if (onPlaySurah != null) {
                                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                                    Box(
                                        modifier = Modifier
                                            .size(47.dp)
                                            .clip(CircleShape)
                                            .background(colors.text)
                                            .clickable(role = Role.Button) { onPlaySurah(hit.surah) }
                                            .testTag("tablet_top_result_play"),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Icon(
                                            imageVector = A5FeatherIcons.PlayOutline,
                                            contentDescription = strings.surahButtonLabel(
                                                strings.get("common:actions.play", fallback = "Play"),
                                                hit.surah,
                                            ),
                                            modifier = Modifier
                                                .padding(start = 2.dp)
                                                .size((47f * 0.42f).dp),
                                            tint = colors.background,
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        } else {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                artSlot()
                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(
                        text = title,
                        style = Bayaan.type.style(19f, FontWeight.Bold, lineHeight = 25f),
                        color = colors.text,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (!meta.isNullOrBlank()) {
                        Text(
                            text = meta,
                            style = Bayaan.type.style(14f, FontWeight.Medium),
                            color = colors.textSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    Spacer(Modifier.height(2.dp))
                    kindChip()
                }
                if (isReciter) {
                    BayaanIconImage(
                        icon = BayaanIcon.ChevronRight,
                        contentDescription = null,
                        modifier = Modifier
                            .size(22.dp)
                            .rtlMirror(strings.isRtl),
                        tint = colors.textSecondary,
                    )
                } else if (hit is UniversalCatalogHitItem.Surah) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        if (onPlaySurah != null) {
                            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                                Box(
                                    modifier = Modifier
                                        .size(42.dp)
                                        .clip(CircleShape)
                                        .background(colors.text)
                                        .clickable(role = Role.Button) { onPlaySurah(hit.surah) }
                                        .testTag("tablet_top_result_play"),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Icon(
                                        imageVector = A5FeatherIcons.PlayOutline,
                                        contentDescription = strings.surahButtonLabel(
                                            strings.get("common:actions.play", fallback = "Play"),
                                            hit.surah,
                                        ),
                                        modifier = Modifier
                                            .padding(start = 2.dp)
                                            .size((42f * 0.42f).dp),
                                        tint = colors.background,
                                    )
                                }
                            }
                        }
                        if (onSurahOptions != null) {
                            IconButton(
                                onClick = { onSurahOptions(hit.surah) },
                                modifier = Modifier
                                    .size(38.dp)
                                    .testTag("tablet_top_result_more"),
                            ) {
                                Icon(
                                    imageVector = A5FeatherIcons.MoreHorizontal,
                                    contentDescription = strings.surahButtonLabel(
                                        strings.get("home:surahItem.moreOptions", fallback = "More options"),
                                        hit.surah,
                                    ),
                                    modifier = Modifier.size(18.dp),
                                    tint = colors.text,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
