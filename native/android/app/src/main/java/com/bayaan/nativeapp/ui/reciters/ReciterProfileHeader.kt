package com.bayaan.nativeapp.ui.reciters

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanPlural
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.withRnHeight
import java.util.Locale
import kotlin.math.roundToInt

/**
 * Authoritative flat solid Phone `ReciterHeader` + `ActionButtons` matching
 * `develop-ref/components/reciter-profile/components/ReciterHeader/index.tsx` & `ActionButtons/index.tsx`
 * (`A5B-V12`).
 */
@Composable
internal fun PhoneFlatReciterHeader(
    reciter: FfiCatalogReciter,
    displayName: String,
    surahCount: Int,
    rewayatCount: Int,
    isFavorite: Boolean,
    allDownloaded: Boolean,
    downloadProgress: Float?,
    onPlayAll: () -> Unit,
    onShuffle: () -> Unit,
    onToggleFavorite: () -> Unit,
    onDownloadAll: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val surahsText = bayaanPlural("player:reciterProfile.surahCount", surahCount.toLong())
    val rewayatText = bayaanPlural("player:reciterProfile.rewayatCount", rewayatCount.toLong())
    val cancelDownloadLabel = "${bayaanString("common:actions.cancel")} ${bayaanString("common:actions.download")}"

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(colors.background)
            .padding(horizontal = 20.dp)
            .padding(top = 10.dp, bottom = 14.dp),
    ) {
        // 48dp squircle portrait + inline 12sp SemiBold metadata (ReciterHeader/index.tsx:93-116, A5B-R2-V05)
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            ReciterPortrait(
                imageUrl = reciter.imageUrl,
                reciterName = reciter.name,
                displayName = displayName,
                shape = RoundedCornerShape(12.dp),
                iconSize = 24.dp,
                modifier = Modifier.size(48.dp),
            )
            Text(
                text = "$surahsText · $rewayatText",
                style = type.style(12f, FontWeight.SemiBold),
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }

        Spacer(modifier = Modifier.height(14.dp))

        // 32sp ExtraBold reciter title (38sp lineHeight, -0.5sp LTR letterSpacing via BayaanType)
        Text(
            text = displayName,
            style = type.style(32f, FontWeight.ExtraBold, lineHeight = 38f, letterSpacing = (-0.5).sp).withRnHeight(),
            color = colors.text,
            maxLines = 3,
            overflow = TextOverflow.Ellipsis,
        )

        Spacer(modifier = Modifier.height(20.dp))

        // Full-width 50dp solid Play All CTA (15sp ExtraBold)
        Surface(
            onClick = onPlayAll,
            shape = RoundedCornerShape(12.dp),
            color = colors.text,
            modifier = Modifier
                .fillMaxWidth()
                .height(50.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxSize(),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Play,
                    contentDescription = null,
                    tint = colors.background,
                    modifier = Modifier.size(15.dp),
                )
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = bayaanString("player:reciterProfile.playAll"),
                    style = type.style(15f, FontWeight.ExtraBold),
                    color = colors.background,
                )
            }
        }

        Spacer(modifier = Modifier.height(8.dp))

        // 3 equal 44dp outlined action buttons: 12dp radius, 1dp text@16% border, 13sp Bold
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            OutlinedActionButton(
                label = bayaanString("common:actions.shuffle"),
                onClick = onShuffle,
                modifier = Modifier.weight(1f),
                leading = {
                    BayaanIconImage(
                        icon = BayaanIcon.Shuffle,
                        contentDescription = null,
                        tint = colors.text,
                        modifier = Modifier.size(16.dp),
                    )
                },
            )
            OutlinedActionButton(
                label = bayaanString(
                    if (isFavorite) "player:reciterProfile.favorited" else "player:reciterProfile.favorite",
                ),
                onClick = onToggleFavorite,
                modifier = Modifier.weight(1f),
                leading = {
                    BayaanIconImage(
                        icon = BayaanIcon.Star,
                        contentDescription = null,
                        filled = isFavorite,
                        tint = if (isFavorite) FavoriteGoldColor else colors.text,
                        modifier = Modifier.size(16.dp),
                    )
                },
            )
            OutlinedActionButton(
                label = if (downloadProgress != null) {
                    strings.format(
                        "sheets:percent",
                        mapOf("value" to strings.formatNumber((downloadProgress * 100).roundToInt())),
                    )
                } else {
                    bayaanString(
                        if (allDownloaded) "player:reciterProfile.downloaded" else "common:actions.download",
                    )
                },
                onClick = onDownloadAll,
                modifier = Modifier
                    .weight(1f)
                    .then(
                        if (downloadProgress != null) {
                            Modifier.semantics { contentDescription = cancelDownloadLabel }
                        } else {
                            Modifier
                        },
                    ),
                leading = {
                    if (downloadProgress != null) {
                        CircularProgressIndicator(
                            progress = { downloadProgress.coerceIn(0f, 1f) },
                            modifier = Modifier.size(15.dp),
                            strokeWidth = 2.dp,
                            color = colors.text,
                            trackColor = colors.text(0.18f),
                        )
                    } else {
                        BayaanIconImage(
                            icon = if (allDownloaded) BayaanIcon.Check else BayaanIcon.Download,
                            contentDescription = null,
                            tint = colors.text,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                },
            )
        }
    }
}

/**
 * A long label gets smaller before it is cut (`StableLabel` in `ActionButtons`), here by a bit more than
 * there, so that "Download" stays whole on a 360 dp phone with large text.
 */
@Composable
private fun FittingLabel(text: String, modifier: Modifier = Modifier) {
    val style = Bayaan.type.style(13f, FontWeight.Bold)
    val measurer = rememberTextMeasurer()
    BoxWithConstraints(modifier) {
        val size = remember(text, style, constraints.maxWidth, LocalDensity.current) {
            LABEL_SIZES.firstOrNull { size ->
                measurer.measure(text, style.copy(fontSize = size.sp), softWrap = false).size.width <= constraints.maxWidth
            } ?: LABEL_SIZES.last()
        }
        Text(
            text = text,
            style = style.copy(fontSize = size.sp),
            color = Bayaan.colors.text,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

private val LABEL_SIZES = listOf(13f, 12f, 11f, 10f, 9f, 8f, 7f)

@Composable
internal fun OutlinedActionButton(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    leading: @Composable () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(12.dp),
        color = Color.Transparent,
        border = BorderStroke(1.dp, colors.text(0.16f)),
        modifier = modifier.height(44.dp),
    ) {
        Row(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 8.dp),
            horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            leading()
            Spacer(modifier = Modifier.width(5.dp))
            FittingLabel(text = label, modifier = Modifier.weight(1f, fill = false))
        }
    }
}

/**
 * Authoritative start-aligned Tablet Reciter Hero matching
 * `develop-ref/components/reciter-profile/components/TabletReciterHero.tsx` (`A5B-V09`):
 * Start-aligned `200dp`/`240dp` circular avatar, `RECITER` overline, `34sp` ExtraBold title,
 * `22dp`-radius Play All (`minWidth = 140dp`) + `1.5dp text@16%` Shuffle + borderless `44dp`
 * `text@6%` circular Favorite & Download buttons.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun TabletReciterHero(
    reciter: FfiCatalogReciter,
    displayName: String,
    surahCount: Int,
    rewayatCount: Int,
    avatarSizeDp: Int,
    /** In the pinned column the name stands below the photo, above a list beside it. */
    isColumn: Boolean,
    horizontalMargin: Dp,
    isFavorite: Boolean,
    allDownloaded: Boolean,
    downloadProgress: Float?,
    onPlayAll: () -> Unit,
    onShuffle: () -> Unit,
    onToggleFavorite: () -> Unit,
    onDownloadAll: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val surahsText = bayaanPlural("player:reciterProfile.surahCount", surahCount.toLong())
    val rewayatText = bayaanPlural("player:reciterProfile.rewayatCount", rewayatCount.toLong())
    val cancelDownloadLabel = "${bayaanString("common:actions.cancel")} ${bayaanString("common:actions.download")}"
    val reciterOverline = bayaanString("common:terms.reciter").let { raw ->
        if (strings.isRtl) raw else raw.uppercase(Locale.getDefault())
    }

    val photo = @Composable {
        ReciterPortrait(
            imageUrl = reciter.imageUrl,
            reciterName = reciter.name,
            displayName = displayName,
            shape = CircleShape,
            iconSize = (avatarSizeDp * 0.30f).dp,
            modifier = Modifier.size(avatarSizeDp.dp),
        )
    }
    val details = @Composable {
        Text(
            text = reciterOverline,
            style = type.style(12f, FontWeight.Bold, letterSpacing = 0.8.sp),
            color = colors.textSecondary,
            textAlign = TextAlign.Start,
        )
        Spacer(modifier = Modifier.height(6.dp))
        Text(
            text = displayName,
            style = type.style(34f, FontWeight.ExtraBold, lineHeight = 40f, letterSpacing = (-0.5).sp),
            color = colors.text,
            textAlign = TextAlign.Start,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
        Spacer(modifier = Modifier.height(6.dp))
        Text(
            text = "$surahsText · $rewayatText",
            style = type.style(13f, FontWeight.SemiBold),
            color = colors.textSecondary,
            textAlign = TextAlign.Start,
        )
        Spacer(modifier = Modifier.height(18.dp))

        // Wraps in a narrow column or with large text (`TabletReciterHero.tsx` `actions`).
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            // Pill Play All (minWidth = 140dp, 22dp radius, 15sp Bold, 20dp h-pad, 8dp gap)
            Surface(
                onClick = onPlayAll,
                shape = RoundedCornerShape(22.dp),
                color = colors.text,
                modifier = Modifier
                    .widthIn(min = 140.dp)
                    .height(44.dp),
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 20.dp),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Play,
                        contentDescription = null,
                        tint = colors.background,
                        modifier = Modifier.size(15.dp),
                    )
                    Spacer(modifier = Modifier.width(8.dp))
                    Text(
                        text = bayaanString("player:reciterProfile.playAll"),
                        style = type.style(15f, FontWeight.Bold),
                        color = colors.background,
                    )
                }
            }

            // Pill Outlined Shuffle (1.5dp text@16% border, 22dp radius, 15sp Bold, 20dp h-pad, 8dp gap)
            Surface(
                onClick = onShuffle,
                shape = RoundedCornerShape(22.dp),
                color = Color.Transparent,
                border = BorderStroke(1.5.dp, colors.text(0.16f)),
                modifier = Modifier.height(44.dp),
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 20.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Shuffle,
                        contentDescription = null,
                        tint = colors.text,
                        modifier = Modifier.size(15.dp),
                    )
                    Text(
                        text = bayaanString("common:actions.shuffle"),
                        style = type.style(15f, FontWeight.Bold),
                        color = colors.text,
                    )
                }
            }

            // Borderless 44dp circular Favorite (text@6% fill, #FFD700 active, 20dp icon)
            Surface(
                onClick = onToggleFavorite,
                shape = CircleShape,
                color = colors.text(0.06f),
                modifier = Modifier
                    .size(44.dp)
                    .semantics { selected = isFavorite },
            ) {
                Box(contentAlignment = Alignment.Center) {
                    BayaanIconImage(
                        icon = BayaanIcon.Star,
                        contentDescription = bayaanString("player:reciterProfile.favorite"),
                        filled = isFavorite,
                        tint = if (isFavorite) FavoriteGoldColor else colors.text,
                        modifier = Modifier.size(20.dp),
                    )
                }
            }

            // Borderless 44dp circular Download (text@6% fill, 20dp progress / 21dp downloaded / 19dp icon)
            val progressValue = downloadProgress?.let { progress ->
                strings.format(
                    "sheets:percent",
                    mapOf("value" to strings.formatNumber((progress * 100).roundToInt())),
                )
            }
            Surface(
                onClick = onDownloadAll,
                shape = CircleShape,
                color = colors.text(0.06f),
                modifier = Modifier
                    .size(44.dp)
                    .then(
                        if (progressValue != null) {
                            Modifier.semantics {
                                contentDescription = cancelDownloadLabel
                                stateDescription = progressValue
                            }
                        } else {
                            Modifier
                        },
                    ),
            ) {
                Box(contentAlignment = Alignment.Center) {
                    if (downloadProgress != null) {
                        CircularProgressIndicator(
                            progress = { downloadProgress.coerceIn(0f, 1f) },
                            // The button names and reports the progress itself.
                            modifier = Modifier
                                .size(20.dp)
                                .clearAndSetSemantics {},
                            strokeWidth = 2.dp,
                            color = colors.text,
                            trackColor = colors.text(0.18f),
                        )
                    } else if (allDownloaded) {
                        Icon(
                            imageVector = A5FeatherIcons.ArrowDownCircle,
                            contentDescription = bayaanString("player:reciterProfile.downloaded"),
                            tint = colors.text,
                            modifier = Modifier.size(21.dp),
                        )
                    } else {
                        BayaanIconImage(
                            icon = BayaanIcon.Download,
                            contentDescription = bayaanString("common:actions.download"),
                            tint = colors.text,
                            modifier = Modifier.size(19.dp),
                        )
                    }
                }
            }
        }
    }
    val frame = Modifier
        .fillMaxWidth()
        .background(colors.background)
        .padding(start = horizontalMargin, end = horizontalMargin, bottom = 20.dp)
    if (isColumn) {
        Column(modifier = frame) {
            photo()
            Spacer(modifier = Modifier.height(20.dp))
            details()
        }
    } else {
        Row(
            modifier = frame,
            horizontalArrangement = Arrangement.spacedBy(28.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            photo()
            Column(modifier = Modifier.weight(1f)) { details() }
        }
    }
}
