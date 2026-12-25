package com.bayaan.nativeapp.ui.settings

import androidx.compose.foundation.background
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiChangelogRelease
import com.bayaan.core.ffi.FfiChangelogSectionDisplaySpec
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone

/**
 * Production 5-release What's New / Changelog screen matching
 * `develop-ref/app/(tabs)/(d.settings)/whats-new.tsx` & `ChangelogContent.tsx`.
 *
 * Hydrates all 5 releases (`v2.3`..`v1.3`) strictly from Rust `settingsChangelogReleases()`
 * and renders strictly the 3 user-facing sections (`features`, `improvements`, `fixes` —
 * never `technical`) from `settingsChangelogDisplaySections()`.
 */
@Composable
fun WhatsNewPage(
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    hideBackButton: Boolean = false,
    engine: BayaanEngine? = null,
    onReplayOnboarding: (() -> Unit)? = null,
) {
    val context = LocalContext.current
    val resolvedEngine = engine ?: (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors

    val releases: List<FfiChangelogRelease> = remember(resolvedEngine) {
        runCatching { resolvedEngine?.settingsChangelogReleases() }.getOrNull().orEmpty()
    }
    val displaySections: List<FfiChangelogSectionDisplaySpec> = remember(resolvedEngine) {
        runCatching { resolvedEngine?.settingsChangelogDisplaySections() }.getOrNull().orEmpty()
    }
    val appName = remember(resolvedEngine) {
        runCatching { resolvedEngine?.settingsAboutMetadata()?.appName }
            .getOrNull()?.takeIf { it.isNotBlank() } ?: "Bayaan"
    }

    var selectedReleaseIdx by remember(releases) { mutableIntStateOf(0) }
    val activeRelease = releases.getOrNull(selectedReleaseIdx)

    SettingsSubPage(
        title = strings.get("settings:layout.whatsNew"),
        onBack = onBack,
        hideBackButton = hideBackButton,
        trailingAction = onReplayOnboarding?.let { replay ->
            {
                IconButton(
                    onClick = replay,
                    modifier = Modifier.testTag("whats_new_replay_tour"),
                ) {
                    Icon(
                        imageVector = Icons.Outlined.AutoAwesome,
                        contentDescription = strings.get("settings:layout.whatsNew"),
                        tint = colors.readablePrimaryIcon,
                    )
                }
            }
        },
        modifier = modifier.testTag("settings_whats_new_page"),
    ) {
        if (activeRelease == null) {
            Text(
                text = strings.get("settings:whatsNew.empty"),
                style = Bayaan.type.style(14.5f, FontWeight.Medium),
                color = colors.text(0.55f),
                modifier = Modifier.padding(horizontal = 18.dp, vertical = 24.dp),
            )
            return@SettingsSubPage
        }

        // Brand title header ("What's new in Bayaan")
        Spacer(Modifier.height(14.dp))
        Text(
            text = parseBrandAnnotatedString(
                raw = strings.format("settings:whatsNew.title", mapOf("appName" to appName)),
                brandColor = colors.readablePrimary,
            ),
            style = Bayaan.type.style(22f, FontWeight.Bold),
            color = colors.text,
            modifier = Modifier.padding(horizontal = 18.dp),
        )

        // 5-release version selector strip
        if (releases.size > 1) {
            Spacer(Modifier.height(12.dp))
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState())
                    .padding(horizontal = 16.dp)
                    .selectableGroup()
                    .testTag("whats_new_release_pills"),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                releases.forEachIndexed { idx, release ->
                    val selected = idx == selectedReleaseIdx
                    val label = strings.format(
                        "settings:whatsNew.versionShort",
                        mapOf("version" to release.version),
                    )
                    Surface(
                        modifier = Modifier
                            .clip(RoundedCornerShape(999.dp))
                            .selectable(selected = selected, role = Role.Tab) { selectedReleaseIdx = idx }
                            .testTag("whats_new_release_${release.version}"),
                        shape = RoundedCornerShape(999.dp),
                        color = if (selected) colors.text else colors.text(0.06f),
                        border = if (selected) null else SettingsTokens.cardBorder(),
                        tonalElevation = 0.dp,
                    ) {
                        Text(
                            text = label,
                            style = Bayaan.type.style(12.5f, if (selected) FontWeight.SemiBold else FontWeight.Medium),
                            color = if (selected) colors.background else colors.text(0.72f),
                            modifier = Modifier.padding(horizontal = 13.dp, vertical = 7.dp),
                        )
                    }
                }
            }
        }

        // Active release title + UTC formatted date
        Spacer(Modifier.height(14.dp))
        val formattedDate = remember(activeRelease.releaseDate, strings.language, resolvedEngine) {
            formatUtcReleaseDate(activeRelease.releaseDate, strings.language, resolvedEngine)
        }
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 18.dp),
        ) {
            Text(
                text = strings.format(
                    "settings:changelog.versionDate",
                    mapOf(
                        "version" to activeRelease.version,
                        "date" to formattedDate,
                    ),
                ),
                style = Bayaan.type.style(12.5f, FontWeight.SemiBold),
                color = colors.readablePrimary,
            )
            Spacer(Modifier.height(4.dp))
            Text(
                text = activeRelease.title,
                style = Bayaan.type.style(18f, FontWeight.Bold),
                color = colors.text,
            )
        }

        // Release Highlights Card
        if (activeRelease.highlights.isNotEmpty()) {
            Spacer(Modifier.height(12.dp))
            SettingsGroupedCard {
                activeRelease.highlights.forEachIndexed { idx, highlight ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 14.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.Top,
                    ) {
                        Box(
                            modifier = Modifier
                                .size(30.dp)
                                .clip(RoundedCornerShape(8.dp))
                                .background(SettingsTokens.iconTileFill()),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(
                                imageVector = resolveWhatsNewIcon(highlight.icon, customIconName = null),
                                contentDescription = null,
                                tint = colors.text(0.80f),
                                modifier = Modifier.size(18.dp),
                            )
                        }
                        Spacer(Modifier.width(12.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = highlight.title,
                                style = Bayaan.type.style(14.5f, FontWeight.SemiBold),
                                color = colors.text,
                            )
                            Spacer(Modifier.height(2.dp))
                            Text(
                                text = highlight.description,
                                style = Bayaan.type.style(13f, FontWeight.Normal, lineHeight = 18.5f),
                                color = colors.text(0.64f),
                            )
                        }
                    }
                    if (idx < activeRelease.highlights.lastIndex) {
                        GroupedDivider()
                    }
                }
            }
        }

        // Categorized Sections from Rust settingsChangelogDisplaySections() (never technical!)
        val details = activeRelease.fullChangelog
        if (details != null) {
            displaySections.forEach { sectionSpec ->
                val entries = when (sectionSpec.key) {
                    "features" -> details.features
                    "improvements" -> details.improvements
                    "fixes" -> details.fixes
                    else -> emptyList()
                }
                if (entries.isNotEmpty()) {
                    SettingsSection(
                        title = "${sectionSpec.icon} ${strings.get(sectionSpec.i18nKey)}",
                        modifier = Modifier.testTag("whats_new_section_${sectionSpec.key}"),
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 14.dp, vertical = 12.dp),
                            verticalArrangement = Arrangement.spacedBy(9.dp),
                        ) {
                            entries.forEach { bullet ->
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.Top,
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .padding(top = 7.dp)
                                            .size(5.dp)
                                            .clip(CircleShape)
                                            .background(colors.text(0.45f)),
                                    )
                                    Spacer(Modifier.width(10.dp))
                                    Text(
                                        text = bullet,
                                        style = Bayaan.type.style(13.5f, FontWeight.Normal, lineHeight = 19.5f),
                                        color = colors.text(0.78f),
                                        modifier = Modifier.weight(1f),
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

internal fun formatUtcReleaseDate(
    isoDate: String,
    language: LanguageCode,
    engine: BayaanEngine?,
): String {
    val parsed = runCatching {
        val parser = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }
        parser.parse(isoDate)
    }.getOrNull() ?: return isoDate

    val locale = if (language == LanguageCode.AR) Locale.forLanguageTag("ar") else Locale.US
    // Day first in Arabic, as `toLocaleDateString` writes it (`ChangelogContent.tsx`).
    val pattern = if (language == LanguageCode.AR) "d MMMM yyyy" else "MMMM d, yyyy"
    val formatter = SimpleDateFormat(pattern, locale).apply {
        timeZone = TimeZone.getTimeZone("UTC")
    }
    val formatted = formatter.format(parsed)
    return if (engine != null) {
        val ffiLang = if (language == LanguageCode.AR) FfiLanguageCode.AR else FfiLanguageCode.EN
        runCatching { engine.localizeDigits(ffiLang, formatted) }.getOrDefault(formatted)
    } else {
        formatted
    }
}
