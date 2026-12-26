package com.bayaan.nativeapp.ui.settings

import android.content.res.Resources
import androidx.appcompat.app.AppCompatDelegate
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.os.LocaleListCompat
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.util.Locale

/**
 * Resolves [choice] into Bayaan's shipped Android language set (`en` / `ar`) strictly via Rust
 * `BayaanEngine.resolveLanguagePreference(..., shippedOnly = true)` and applies Android's
 * per-app locale via `AppCompatDelegate.setApplicationLocales`.
 */
fun applyLanguageSelection(
    choice: AppLanguageChoice,
    engine: BayaanEngine?,
    bridge: RustSettingsBridge,
    localizationController: BayaanLocalizationController?,
    onLanguageChanged: (LanguageCode) -> Unit,
    deviceLocaleTags: List<String> = currentDeviceLocaleTags(),
): LanguageCode {
    val resolved: LanguageCode = runCatching {
        engine?.resolveLanguagePreference(
            storedPreference = choice.storageValue,
            deviceLocaleTags = deviceLocaleTags,
            shippedOnly = true,
        )?.resolvedLanguage?.let { ffi ->
            if (ffi == FfiLanguageCode.AR) LanguageCode.AR else LanguageCode.EN
        }
    }.getOrNull() ?: when (choice) {
        AppLanguageChoice.EN -> LanguageCode.EN
        AppLanguageChoice.AR -> LanguageCode.AR
        AppLanguageChoice.SYSTEM -> BayaanLocalizationController.resolveSystemShippedLanguage(
            systemLocaleTag = null,
            systemLocaleTags = deviceLocaleTags,
        )
    }

    val localeList = when (choice) {
        AppLanguageChoice.SYSTEM -> LocaleListCompat.getEmptyLocaleList()
        AppLanguageChoice.EN -> LocaleListCompat.forLanguageTags(LanguageCode.EN.bcp47)
        AppLanguageChoice.AR -> LocaleListCompat.forLanguageTags(LanguageCode.AR.bcp47)
    }
    runCatching { AppCompatDelegate.setApplicationLocales(localeList) }
    val appCompatSynced = choice != AppLanguageChoice.SYSTEM &&
        BayaanLocalizationController.readAppCompatLanguageChoice() == choice

    bridge.setLanguageChoice(
        choice = choice,
        resolvedLanguage = resolved,
        appCompatLocaleSynced = appCompatSynced,
    )
    localizationController?.setLanguageChoice(
        choice = choice,
        systemLocaleTag = null,
        syncSystemLocale = false,
        systemLocaleTags = deviceLocaleTags,
    )
    onLanguageChanged(resolved)
    return resolved
}

internal fun currentDeviceLocaleTags(): List<String> {
    val configLocales = runCatching { Resources.getSystem().configuration.locales }.getOrNull()
    if (configLocales != null && !configLocales.isEmpty) {
        return List(configLocales.size()) { idx -> configLocales[idx].toLanguageTag() }
    }
    return listOf(Locale.getDefault().toLanguageTag())
}

/**
 * Production Android in-app Language screen matching `develop-ref/app/(tabs)/(d.settings)/language.tsx`:
 * strictly 3 radio choices (`System default`, `English`, `العربية`), zero untranslated locales,
 * synced with `AppCompatDelegate.setApplicationLocales` and Rust `UserDb`.
 */
@Composable
fun LanguageSettingsPage(
    bridge: RustSettingsBridge,
    onLanguageChanged: (LanguageCode) -> Unit,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    hideBackButton: Boolean = false,
    engine: BayaanEngine? = null,
    localizationController: BayaanLocalizationController? = null,
) {
    val context = LocalContext.current
    val app = context.applicationContext as? BayaanApplication
    val resolvedEngine = engine ?: bridge.engineOrNull() ?: app?.nativeEngine?.engine
    val resolvedController = localizationController ?: app?.localizationController
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val settings by bridge.state.collectAsState()

    val selectedChoice = settings.languageChoice

    fun selectChoice(choice: AppLanguageChoice) {
        applyLanguageSelection(
            choice = choice,
            engine = resolvedEngine,
            bridge = bridge,
            localizationController = resolvedController,
            onLanguageChanged = onLanguageChanged,
        )
    }

    SettingsSubPage(
        title = strings.get("common:language.title"),
        onBack = onBack,
        hideBackButton = hideBackButton,
        modifier = modifier.testTag("settings_language_page"),
    ) {
        // Unlike in RN the choice applies at once, so its note about a restart would be wrong here.
        Text(
            text = strings.get("common:language.description"),
            style = Bayaan.type.style(11.5f, FontWeight.Normal, lineHeight = 18f),
            color = colors.textTertiary,
            modifier = Modifier.padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
        )

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp)
                .selectableGroup(),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            LanguageCard(
                title = strings.get("common:language.system"),
                subtitle = strings.get("common:language.systemDescription"),
                selected = selectedChoice == AppLanguageChoice.SYSTEM,
                onClick = { selectChoice(AppLanguageChoice.SYSTEM) },
                modifier = Modifier.testTag("language_option_system"),
            )
            LanguageCard(
                title = LanguageCode.EN.nativeName,
                subtitle = null,
                selected = selectedChoice == AppLanguageChoice.EN,
                onClick = { selectChoice(AppLanguageChoice.EN) },
                modifier = Modifier.testTag("language_option_en"),
            )
            LanguageCard(
                title = LanguageCode.AR.nativeName,
                subtitle = null,
                selected = selectedChoice == AppLanguageChoice.AR,
                onClick = { selectChoice(AppLanguageChoice.AR) },
                modifier = Modifier.testTag("language_option_ar"),
            )
        }
    }
}

/** `card`, `selectedCard` and their texts in `language.tsx`. */
@Composable
private fun LanguageCard(
    title: String,
    subtitle: String?,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val shape = RoundedCornerShape(14.dp)
    Row(
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.text(if (selected) 0.08f else 0.04f), shape)
            .border(1.dp, colors.text(0.06f), shape)
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = Bayaan.type.style(13.5f, if (selected) FontWeight.SemiBold else FontWeight.Medium),
                color = colors.text(0.85f),
                modifier = Modifier.padding(bottom = 2.dp),
            )
            if (!subtitle.isNullOrBlank()) {
                Text(
                    text = subtitle,
                    style = Bayaan.type.style(11.5f, FontWeight.Normal, lineHeight = 17f),
                    color = colors.textTertiary,
                )
            }
        }
        if (selected) {
            Icon(
                imageVector = BayaanMushafIcons.Check,
                contentDescription = null,
                tint = colors.text(0.7f),
                modifier = Modifier
                    .padding(start = 12.dp)
                    .size(20.dp),
            )
        }
    }
}
