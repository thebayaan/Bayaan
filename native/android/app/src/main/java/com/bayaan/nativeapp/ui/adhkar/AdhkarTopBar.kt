package com.bayaan.nativeapp.ui.adhkar

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.layoutId
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan

// ── Shared Top Navigation Bar ─────────────────────────────────────────────────

@Composable
internal fun AdhkarTopBar(
    title: String,
    subtitle: String? = null,
    onBack: () -> Unit,
    centerTitle: Boolean = false,
    trailing: @Composable (() -> Unit)? = null,
) {
    val colors = Bayaan.colors
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val backLabel = bayaanString("common:actions.back")

    if (centerTitle) {
        // True screen-centered header layout (`headerTitleAlign: 'center'` in `[superId]/index.tsx:533`
        // & `[dhikrId].tsx:321`): places the title at exact horizontal screen center whenever it fits
        // between the leading back button and asymmetric trailing actions (`Share` + `Play All`),
        // and gracefully constrains/ellipsizes long titles so icons never overlap.
        Layout(
            modifier = Modifier
                .fillMaxWidth()
                .statusBarsPadding()
                .padding(horizontal = 8.dp, vertical = 2.dp),
            content = {
                IconButton(
                    onClick = onBack,
                    modifier = Modifier
                        .layoutId("leading")
                        .testTag("adhkar_back_button"),
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.ChevronLeft,
                        contentDescription = backLabel,
                        tint = colors.text,
                        modifier = Modifier
                            .size(24.dp)
                            .graphicsLayer { scaleX = if (isRtl) -1f else 1f },
                    )
                }

                Column(
                    modifier = Modifier
                        .layoutId("title")
                        .testTag("adhkar_top_bar_title_container"),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(
                        text = title,
                        style = Bayaan.type.style(
                            size = 16f,
                            weight = FontWeight.SemiBold,
                        ),
                        color = colors.text,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.testTag("adhkar_top_bar_title"),
                    )
                    if (!subtitle.isNullOrBlank()) {
                        Spacer(modifier = Modifier.height(2.dp))
                        Text(
                            text = subtitle,
                            style = Bayaan.type.style(size = 12f, weight = FontWeight.Normal),
                            color = colors.textSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            textAlign = TextAlign.Center,
                            modifier = Modifier.testTag("adhkar_top_bar_subtitle"),
                        )
                    }
                }

                if (trailing != null) {
                    Row(
                        modifier = Modifier.layoutId("trailing"),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        trailing()
                    }
                }
            },
        ) { measurables, constraints ->
            val loose = constraints.copy(minWidth = 0, minHeight = 0)
            val leadingPlaceable = measurables.first { it.layoutId == "leading" }.measure(loose)
            val trailingPlaceable = measurables.firstOrNull { it.layoutId == "trailing" }?.measure(loose)
            val trailingWidth = trailingPlaceable?.width ?: 0
            val gapPx = 6.dp.roundToPx()
            val totalWidth = constraints.maxWidth
            val availableBetween = (totalWidth - leadingPlaceable.width - trailingWidth - gapPx * 2)
                .coerceAtLeast(0)
            val titlePlaceable = measurables.first { it.layoutId == "title" }.measure(
                loose.copy(maxWidth = availableBetween),
            )
            val barHeight = maxOf(
                leadingPlaceable.height,
                titlePlaceable.height,
                trailingPlaceable?.height ?: 0,
            )
            layout(totalWidth, barHeight) {
                leadingPlaceable.placeRelative(
                    x = 0,
                    y = (barHeight - leadingPlaceable.height) / 2,
                )
                trailingPlaceable?.placeRelative(
                    x = totalWidth - trailingPlaceable.width,
                    y = (barHeight - trailingPlaceable.height) / 2,
                )
                val minTitleStart = leadingPlaceable.width + gapPx
                val maxTitleStart = (totalWidth - trailingWidth - gapPx - titlePlaceable.width)
                    .coerceAtLeast(minTitleStart)
                val idealCenteredStart = (totalWidth - titlePlaceable.width) / 2
                val titleStart = idealCenteredStart.coerceIn(minTitleStart, maxTitleStart)
                titlePlaceable.placeRelative(
                    x = titleStart,
                    y = (barHeight - titlePlaceable.height) / 2,
                )
            }
        }
        return
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .statusBarsPadding()
            .padding(horizontal = 8.dp, vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconButton(
            onClick = onBack,
            modifier = Modifier.testTag("adhkar_back_button"),
        ) {
            BayaanIconImage(
                icon = BayaanIcon.ChevronLeft,
                contentDescription = backLabel,
                tint = colors.text,
                modifier = Modifier
                    .size(24.dp)
                    .graphicsLayer { scaleX = if (isRtl) -1f else 1f },
            )
        }

        Column(
            modifier = Modifier
                .weight(1f)
                // RN's title stands right beside the arrow.
                .offset(x = (-8).dp),
            horizontalAlignment = Alignment.Start,
        ) {
            Text(
                text = title,
                style = Bayaan.type.style(
                    size = 18f,
                    weight = FontWeight.SemiBold,
                ),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Start,
                modifier = Modifier.testTag("adhkar_top_bar_title"),
            )
            if (!subtitle.isNullOrBlank()) {
                Spacer(modifier = Modifier.height(2.dp))
                Text(
                    text = subtitle,
                    style = Bayaan.type.style(size = 12f, weight = FontWeight.Normal),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    textAlign = TextAlign.Start,
                    modifier = Modifier.testTag("adhkar_top_bar_subtitle"),
                )
            }
        }

        if (trailing != null) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                trailing()
            }
        }
    }
}
