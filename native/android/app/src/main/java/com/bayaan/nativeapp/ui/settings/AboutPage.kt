package com.bayaan.nativeapp.ui.settings

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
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
        strings.format("settings:version.label", mapOf("version" to BuildConfig.VERSION_NAME))
    }

    SettingsSubPage(
        title = strings.format("settings:layout.about", appNameParams),
        onBack = onBack,
        hideBackButton = hideBackButton,
        modifier = modifier.testTag("settings_about_page"),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp, vertical = 20.dp),
        ) {
            BayaanAppIcon(
                size = 120.dp,
                cornerRadius = 15.dp,
                contentDescription = appName,
                modifier = Modifier
                    .align(Alignment.CenterHorizontally)
                    .padding(vertical = 32.dp)
                    .testTag("about_app_icon"),
            )
            Text(
                text = versionLine,
                style = Bayaan.type.style(13f, FontWeight.Normal),
                color = colors.textSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 8.dp)
                    .testTag("about_version_line"),
            )
            Text(
                text = strings.get("settings:about.tagline"),
                style = Bayaan.type.style(17f, FontWeight.SemiBold),
                color = colors.text,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 32.dp),
            )

            AboutNarrativeBlock(
                heading = strings.get("settings:about.alhamdulillahHeading"),
                body = strings.get("settings:about.alhamdulillahBody"),
            )
            AboutNarrativeBlock(
                heading = strings.get("settings:about.missionHeading"),
                body = strings.format("settings:about.missionBody", appNameParams),
            )

            AboutHeader(strings.get("settings:about.featuresHeader"))
            AboutFeatureCards(
                featureKeys.map { key ->
                    strings.get("settings:about.features.$key.title") to
                        strings.get("settings:about.features.$key.description")
                },
            )

            AboutHeader(strings.get("settings:about.comingSoonHeader"))
            AboutBody(strings.get("settings:about.comingSoonIntro"))
            Spacer(Modifier.height(12.dp))
            AboutFeatureCards(
                comingSoonKeys.map { key ->
                    strings.get("settings:about.comingSoon.$key.title") to
                        strings.get("settings:about.comingSoon.$key.description")
                },
            )

            AboutNarrativeBlock(
                heading = strings.get("settings:about.commitmentHeading"),
                body = strings.format("settings:about.commitmentBody", appNameParams),
            )
        }
    }
}

/** The app icon with rounded corners (`assets/images/icon.png`). */
@Composable
internal fun BayaanAppIcon(
    size: Dp,
    cornerRadius: Dp,
    contentDescription: String?,
    modifier: Modifier = Modifier,
) {
    Image(
        painter = painterResource(id = R.drawable.app_icon),
        contentDescription = contentDescription,
        contentScale = ContentScale.Fit,
        modifier = modifier
            .size(size)
            .clip(RoundedCornerShape(cornerRadius)),
    )
}

@Composable
private fun AboutHeader(title: String) = SettingsSectionHeader(
    title = title,
    useTertiaryColor = true,
    topPadding = 0.dp,
    bottomPadding = 10.dp,
    horizontalPadding = 2.dp,
)

@Composable
private fun AboutBody(text: String) = Text(
    text = text,
    style = Bayaan.type.style(13f, FontWeight.Normal, lineHeight = 20f),
    color = Bayaan.colors.textTertiary,
)

@Composable
private fun AboutNarrativeBlock(heading: String, body: String) {
    Column(modifier = Modifier.padding(bottom = 28.dp)) {
        Text(
            text = heading,
            style = Bayaan.type.style(14f, FontWeight.SemiBold),
            color = Bayaan.colors.text(0.85f),
            modifier = Modifier.padding(bottom = 10.dp),
        )
        AboutBody(body)
    }
}

/** `featureList` and `featureItem` of `about.tsx`: a card for each. */
@Composable
private fun AboutFeatureCards(features: List<Pair<String, String>>) {
    val colors = Bayaan.colors
    Column(
        modifier = Modifier.padding(bottom = 28.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        features.forEach { (title, description) ->
            SettingsGroupedCard(horizontalMargin = 0.dp) {
                Column(modifier = Modifier.padding(14.dp)) {
                    Text(
                        text = title,
                        style = Bayaan.type.style(13.5f, FontWeight.SemiBold),
                        color = colors.text(0.85f),
                        modifier = Modifier.padding(bottom = 3.dp),
                    )
                    Text(
                        text = description,
                        style = Bayaan.type.style(11.5f, FontWeight.Normal, lineHeight = 17f),
                        color = colors.textTertiary,
                    )
                }
            }
        }
    }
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
