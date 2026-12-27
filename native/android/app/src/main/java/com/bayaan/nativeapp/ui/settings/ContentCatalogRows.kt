package com.bayaan.nativeapp.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.PlayArrow
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.uploads.FeatherMinusCircleIcon

// The headings, cards and rows both catalogues are drawn with.

/** Shows the editions of one language, or of all of them (null). */
@Composable
internal fun LanguageFilterStrip(
    codes: List<String>,
    allLabel: String,
    selectedCode: String?,
    displayName: (String) -> String,
    onSelect: (String?) -> Unit,
) {
    val colors = Bayaan.colors
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState())
            .padding(horizontal = 16.dp, vertical = 4.dp)
            .selectableGroup(),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        (listOf(null) + codes).forEach { code ->
            val selected = code == selectedCode
            Surface(
                modifier = Modifier
                    .clip(RoundedCornerShape(999.dp))
                    .testTag("language_chip_${code ?: "all"}")
                    .selectable(selected = selected, role = Role.Tab) { onSelect(code) },
                shape = RoundedCornerShape(999.dp),
                color = if (selected) colors.text else colors.text(0.06f),
                border = if (selected) null else SettingsTokens.cardBorder(),
                tonalElevation = 0.dp,
            ) {
                Text(
                    text = code?.let(displayName) ?: allLabel,
                    style = Bayaan.type.style(12.5f, if (selected) FontWeight.SemiBold else FontWeight.Medium),
                    color = if (selected) colors.background else colors.text(0.75f),
                    modifier = Modifier.padding(horizontal = 13.dp, vertical = 7.dp),
                )
            }
        }
    }
}

@Composable
internal fun CatalogHeader(title: String) {
    SettingsSectionHeader(
        title = title,
        useTertiaryColor = true,
        topPadding = 12.dp,
        bottomPadding = 6.dp,
        horizontalPadding = 18.dp,
    )
}

/** A language's name and how many editions it has to download. */
@Composable
internal fun LanguageHeader(name: String, count: String) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .semantics(mergeDescendants = true) { heading() }
            .padding(start = 18.dp, end = 18.dp, top = 20.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        SettingsSectionHeader(
            title = name,
            useTertiaryColor = true,
            topPadding = 0.dp,
            bottomPadding = 0.dp,
            horizontalPadding = 0.dp,
        )
        Text(
            text = count,
            style = Bayaan.type.style(10f, FontWeight.Normal),
            color = Bayaan.colors.textTertiary,
        )
    }
}

@Composable
internal fun ActiveEditionCard(
    title: String,
    language: String,
    activeBadge: String,
    onDelete: (() -> Unit)?,
) {
    val colors = Bayaan.colors
    SettingsGroupedCard {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(14.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = title,
                    style = Bayaan.type.style(15f, FontWeight.SemiBold),
                    color = colors.text(0.85f),
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    text = language,
                    style = Bayaan.type.style(11.5f, FontWeight.Normal),
                    color = colors.textTertiary,
                )
            }
            Spacer(Modifier.width(10.dp))
            Text(
                text = activeBadge,
                style = Bayaan.type.style(10.5f, FontWeight.SemiBold, letterSpacing = 0.3.sp),
                color = colors.textSecondary,
                modifier = Modifier
                    .background(colors.text(0.08f), RoundedCornerShape(8.dp))
                    .padding(horizontal = 10.dp, vertical = 4.dp),
            )
            if (onDelete != null) DeleteEditionButton(onDelete)
        }
    }
}

@Composable
private fun DeleteEditionButton(onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .padding(start = 6.dp)
            .clip(RoundedCornerShape(8.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(6.dp),
    ) {
        Icon(
            imageVector = FeatherMinusCircleIcon,
            contentDescription = LocalBayaanStrings.current.get("common:actions.delete"),
            tint = Bayaan.colors.text(0.25f),
            modifier = Modifier.size(14.dp),
        )
    }
}

/** One rounded group of rows with hairlines between them. */
@Composable
internal fun <T> EditionCard(entries: List<T>, id: (T) -> String, row: @Composable (T) -> Unit) {
    SettingsGroupedCard(cornerRadius = 12.dp) {
        entries.forEachIndexed { index, entry ->
            key(id(entry)) { row(entry) }
            if (index != entries.lastIndex) GroupedDivider(insetStart = 14.dp, insetEnd = 14.dp)
        }
    }
}

@Composable
internal fun EmptyCatalog(message: String) {
    Text(
        text = message,
        style = Bayaan.type.style(13f, FontWeight.Normal),
        color = Bayaan.colors.textTertiary,
        textAlign = TextAlign.Center,
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 20.dp),
    )
}

/** A tap chooses a downloaded edition and downloads one that is not there yet. */
@Composable
internal fun EditionListRow(
    testTag: String,
    title: String,
    subtitle: String?,
    isInstalled: Boolean,
    isDownloading: Boolean,
    isPaused: Boolean,
    progressPercent: Int,
    onClick: () -> Unit,
    onDelete: (() -> Unit)?,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier
            .testTag(testTag)
            .fillMaxWidth()
            .clickable(enabled = !isDownloading, role = Role.Button, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(
            modifier = Modifier
                .weight(1f)
                .padding(end = 10.dp),
        ) {
            Text(
                text = title,
                style = Bayaan.type.style(13.5f, FontWeight.Medium),
                color = colors.text(0.85f),
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            if (!subtitle.isNullOrBlank()) {
                Spacer(Modifier.height(1.dp))
                Text(
                    text = subtitle,
                    style = Bayaan.type.style(11.5f, FontWeight.Normal),
                    color = colors.textTertiary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        when {
            isDownloading -> {
                CircularProgressIndicator(
                    modifier = Modifier
                        .size(18.dp)
                        .testTag("edition_downloading_spinner"),
                    strokeWidth = 2.dp,
                    color = colors.text,
                )
                Spacer(Modifier.width(6.dp))
                Text(
                    text = strings.localizeDigits("$progressPercent%"),
                    style = Bayaan.type.style(11f, FontWeight.Medium),
                    color = colors.textTertiary,
                )
            }
            isInstalled -> if (onDelete != null) DeleteEditionButton(onDelete)
            // Tapping the row resumes the paused download.
            isPaused -> Icon(
                imageVector = Icons.Outlined.PlayArrow,
                contentDescription = strings.get("common:actions.play"),
                tint = colors.text(0.55f),
                modifier = Modifier.size(19.dp),
            )
            else -> Icon(
                imageVector = BayaanMushafIcons.ArrowDown,
                contentDescription = strings.get("common:actions.download"),
                tint = colors.text(0.35f),
                modifier = Modifier.size(16.dp),
            )
        }
    }
}
