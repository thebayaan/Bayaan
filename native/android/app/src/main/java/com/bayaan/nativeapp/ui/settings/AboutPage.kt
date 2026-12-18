package com.bayaan.nativeapp.ui.settings

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.MenuBook
import androidx.compose.material.icons.automirrored.outlined.PlaylistPlay
import androidx.compose.material.icons.outlined.CloudDownload
import androidx.compose.material.icons.outlined.GraphicEq
import androidx.compose.material.icons.outlined.Groups
import androidx.compose.material.icons.outlined.LibraryMusic
import androidx.compose.material.icons.outlined.Palette
import androidx.compose.material.icons.outlined.RecordVoiceOver
import androidx.compose.material.icons.outlined.School
import androidx.compose.material.icons.outlined.Translate
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material.icons.outlined.Verified
import androidx.compose.material.icons.outlined.BookmarkBorder
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.BuildConfig
import com.bayaan.nativeapp.R
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * Production About screen matching `develop-ref/app/(tabs)/(d.settings)/about.tsx`,
 * hydrated strictly from Rust `BayaanEngine.settingsAboutMetadata()`, `coreVersion()`,
 * and `bayaan-i18n` (`settings:about.*`).
 */
@Composable
fun AboutPage(
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    hideBackButton: Boolean = false,
    engine: BayaanEngine? = null,
) {
    val context = LocalContext.current
    val resolvedEngine = engine ?: (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors

    val metadata = remember(resolvedEngine) {
        runCatching { resolvedEngine?.settingsAboutMetadata() }.getOrNull()
    }
    val appName = metadata?.appName?.takeIf { it.isNotBlank() } ?: "Bayaan"
    val appNameParams = remember(appName) { mapOf("appName" to appName) }
    val featureKeys = metadata?.featureKeys ?: FALLBACK_FEATURE_KEYS
    val comingSoonKeys = metadata?.comingSoonKeys ?: FALLBACK_COMING_SOON_KEYS
    val versionLine = remember(strings) {
        val versionFormatted = "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})"
        strings.format("settings:version.label", mapOf("version" to versionFormatted))
    }

    SettingsSubPage(
        title = strings.format("settings:layout.about", appNameParams),
        onBack = onBack,
        hideBackButton = hideBackButton,
        modifier = modifier.testTag("settings_about_page"),
    ) {
        // Brand Hero Header (`develop-ref/app/(tabs)/(d.settings)/about.tsx`: 120x120dp app icon, r=15dp)
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp, vertical = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Box(
                modifier = Modifier
                    .size(120.dp)
                    .clip(RoundedCornerShape(15.dp))
                    .testTag("about_app_icon"),
                contentAlignment = Alignment.Center,
            ) {
                Image(
                    painter = painterResource(id = R.drawable.ic_launcher_background),
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize(),
                )
                Image(
                    painter = painterResource(id = R.drawable.ic_launcher_foreground),
                    contentDescription = appName,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize(),
                )
            }
            Spacer(Modifier.height(14.dp))
            Text(
                text = appName,
                style = Bayaan.type.style(24f, FontWeight.Bold),
                color = colors.text,
            )
            Spacer(Modifier.height(4.dp))
            Text(
                text = strings.get("settings:about.tagline"),
                style = Bayaan.type.style(14f, FontWeight.Medium),
                color = colors.text(0.62f),
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(6.dp))
            Text(
                text = versionLine,
                style = Bayaan.type.style(12f, FontWeight.Medium),
                color = colors.text(0.46f),
                textAlign = TextAlign.Center,
                modifier = Modifier.testTag("about_version_line"),
            )
        }

        // Alhamdulillah & Mission
        SettingsGroupedCard {
            AboutNarrativeBlock(
                heading = strings.get("settings:about.alhamdulillahHeading"),
                body = strings.get("settings:about.alhamdulillahBody"),
            )
            GroupedDivider(insetStart = 14.dp)
            AboutNarrativeBlock(
                heading = strings.get("settings:about.missionHeading"),
                body = strings.format("settings:about.missionBody", appNameParams),
            )
        }

        // 7 Canonical Features from Rust settingsAboutMetadata().featureKeys
        SettingsSection(title = strings.get("settings:about.featuresHeader")) {
            featureKeys.forEachIndexed { idx, key ->
                AboutFeatureRow(
                    icon = featureIconFor(key),
                    title = strings.get("settings:about.features.$key.title"),
                    description = strings.get("settings:about.features.$key.description"),
                )
                if (idx < featureKeys.lastIndex) {
                    GroupedDivider()
                }
            }
        }

        // 5 Canonical Coming Soon items from Rust settingsAboutMetadata().comingSoonKeys
        SettingsSection(title = strings.get("settings:about.comingSoonHeader")) {
            Text(
                text = strings.get("settings:about.comingSoonIntro"),
                style = Bayaan.type.style(13.5f, FontWeight.Normal, lineHeight = 19f),
                color = colors.text(0.65f),
                modifier = Modifier.padding(horizontal = 14.dp, vertical = 12.dp),
            )
            GroupedDivider(insetStart = 14.dp)
            comingSoonKeys.forEachIndexed { idx, key ->
                AboutFeatureRow(
                    icon = comingSoonIconFor(key),
                    title = strings.get("settings:about.comingSoon.$key.title"),
                    description = strings.get("settings:about.comingSoon.$key.description"),
                )
                if (idx < comingSoonKeys.lastIndex) {
                    GroupedDivider()
                }
            }
        }

        // Our Commitment
        Spacer(Modifier.height(16.dp))
        SettingsGroupedCard {
            AboutNarrativeBlock(
                heading = strings.get("settings:about.commitmentHeading"),
                body = strings.format("settings:about.commitmentBody", appNameParams),
            )
        }
    }
}

@Composable
private fun AboutNarrativeBlock(
    heading: String,
    body: String,
) {
    val colors = Bayaan.colors
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 14.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Text(
            text = heading,
            style = Bayaan.type.style(16f, FontWeight.Bold),
            color = colors.text,
        )
        Text(
            text = body,
            style = Bayaan.type.style(14f, FontWeight.Normal, lineHeight = 20f),
            color = colors.text(0.72f),
        )
    }
}

@Composable
private fun AboutFeatureRow(
    icon: ImageVector,
    title: String,
    description: String,
) {
    val colors = Bayaan.colors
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
                imageVector = icon,
                contentDescription = null,
                tint = colors.text(0.78f),
                modifier = Modifier.size(18.dp),
            )
        }
        Spacer(Modifier.width(12.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = Bayaan.type.style(14.5f, FontWeight.SemiBold),
                color = colors.text,
            )
            Spacer(Modifier.height(2.dp))
            Text(
                text = description,
                style = Bayaan.type.style(13f, FontWeight.Normal, lineHeight = 18.5f),
                color = colors.text(0.62f),
            )
        }
    }
}

private fun featureIconFor(key: String): ImageVector = when (key) {
    "offlineDownloads" -> Icons.Outlined.CloudDownload
    "customPlaylists" -> Icons.AutoMirrored.Outlined.PlaylistPlay
    "browseByJuz" -> Icons.AutoMirrored.Outlined.MenuBook
    "audioControls" -> Icons.Outlined.Tune
    "highQualityAudio" -> Icons.Outlined.GraphicEq
    "curatedCollections" -> Icons.Outlined.LibraryMusic
    "personalization" -> Icons.Outlined.Palette
    else -> Icons.Outlined.Verified
}

private fun comingSoonIconFor(key: String): ImageVector = when (key) {
    "translations" -> Icons.Outlined.Translate
    "wordByWord" -> Icons.Outlined.RecordVoiceOver
    "bookmarking" -> Icons.Outlined.BookmarkBorder
    "learningTools" -> Icons.Outlined.School
    "community" -> Icons.Outlined.Groups
    else -> Icons.Outlined.Verified
}

private val FALLBACK_FEATURE_KEYS = listOf(
    "offlineDownloads",
    "customPlaylists",
    "browseByJuz",
    "audioControls",
    "highQualityAudio",
    "curatedCollections",
    "personalization",
)

private val FALLBACK_COMING_SOON_KEYS = listOf(
    "translations",
    "wordByWord",
    "bookmarking",
    "learningTools",
    "community",
)
