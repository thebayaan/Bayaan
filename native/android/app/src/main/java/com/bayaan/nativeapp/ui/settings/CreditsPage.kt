package com.bayaan.nativeapp.ui.settings

import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCreditItemSpec
import com.bayaan.core.ffi.FfiTranslationParam
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.resilience.PlayReviewHelper
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * Production Credits screen matching `develop-ref/app/(tabs)/(d.settings)/credits.tsx`.
 *
 * Hydrates all 6 categories / 26 items strictly from Rust `BayaanEngine.settingsCreditsSections()`
 * and honors `preserveLatinDigits` via Rust `translateWithLocalized(..., localizeDigits = false)`
 * so license/version identifiers (`CC BY 4.0`, `CC BY-SA 4.0`, `1.1`, `3.0`) remain Latin in Arabic.
 */
@Composable
fun CreditsPage(
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    hideBackButton: Boolean = false,
    engine: BayaanEngine? = null,
    onOpenLink: ((String) -> Unit)? = null,
) {
    val context = LocalContext.current
    val resolvedEngine = engine ?: (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors

    val aboutMeta = remember(resolvedEngine) {
        runCatching { resolvedEngine?.settingsAboutMetadata() }.getOrNull()
    }
    val sections = remember(resolvedEngine) {
        runCatching { resolvedEngine?.settingsCreditsSections() }.getOrNull().orEmpty()
    }
    val appName = aboutMeta?.appName?.takeIf { it.isNotBlank() } ?: "Bayaan"
    val supportUrl = aboutMeta?.supportUrl?.takeIf { it.isNotBlank() } ?: "https://bayaan.app/support"
    val openLink: (String) -> Unit = onOpenLink ?: { url -> PlayReviewHelper.openUrl(context, url) }

    SettingsSubPage(
        title = strings.get("settings:layout.credits"),
        onBack = onBack,
        hideBackButton = hideBackButton,
        modifier = modifier.testTag("settings_credits_page"),
    ) {
        Text(
            text = strings.format("settings:credits.intro", mapOf("appName" to appName)),
            style = Bayaan.type.style(13f, FontWeight.Normal, lineHeight = 20f),
            color = colors.textTertiary,
            textAlign = TextAlign.Center,
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 20.dp, end = 20.dp, top = 20.dp, bottom = 10.dp),
        )

        sections.forEach { section ->
            SettingsSection(
                title = strings.get(section.sectionI18nKey),
                modifier = Modifier.testTag("credits_section_${section.id}"),
            ) {
                section.items.forEachIndexed { idx, item ->
                    val title = resolveCreditTitle(item, resolvedEngine, strings, appName, supportUrl)
                    val description = resolveCreditDescription(item, resolvedEngine, strings, appName, supportUrl)
                    val link = item.link?.takeIf { it.isNotBlank() }

                    SettingsRow(
                        title = title,
                        subtitle = description,
                        isExternalLink = link != null,
                        onClick = link?.let { url -> { openLink(url) } },
                    )
                    if (idx < section.items.lastIndex) {
                        GroupedDivider(insetStart = 14.dp)
                    }
                }
            }
        }

        Spacer(Modifier.height(22.dp))
        Text(
            text = strings.format("settings:credits.footer", mapOf("appName" to appName)),
            style = Bayaan.type.style(13f, FontWeight.Medium),
            color = colors.text(0.50f),
            textAlign = TextAlign.Center,
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp, vertical = 8.dp),
        )
    }
}

internal fun resolveCreditTitle(
    item: FfiCreditItemSpec,
    engine: BayaanEngine?,
    strings: BayaanStrings,
    appName: String,
    supportUrl: String,
): String {
    item.titleLiteral?.takeIf { it.isNotBlank() }?.let { return it }
    val key = item.titleI18nKey?.takeIf { it.isNotBlank() } ?: return ""
    return resolveCreditString(key, item, engine, strings, appName, supportUrl)
}

internal fun resolveCreditDescription(
    item: FfiCreditItemSpec,
    engine: BayaanEngine?,
    strings: BayaanStrings,
    appName: String,
    supportUrl: String,
): String = resolveCreditString(item.descriptionI18nKey, item, engine, strings, appName, supportUrl)

private fun resolveCreditString(
    key: String,
    item: FfiCreditItemSpec,
    engine: BayaanEngine?,
    strings: BayaanStrings,
    appName: String,
    supportUrl: String,
): String {
    val params = buildMap {
        if (item.interpolatesAppName) put("appName", appName)
        if (item.interpolatesSupportUrl) put("supportUrl", supportUrl)
    }
    if (engine != null) {
        val ffiParams = params.entries.map { FfiTranslationParam(key = it.key, value = it.value) }
        val resolved = runCatching {
            engine.translateWithLocalized(
                key = key,
                params = ffiParams,
                localizeDigits = !item.preserveLatinDigits,
            )
        }.getOrNull()
        if (!resolved.isNullOrBlank()) return resolved
    }
    return if (params.isEmpty()) strings.get(key) else strings.format(key, params)
}
