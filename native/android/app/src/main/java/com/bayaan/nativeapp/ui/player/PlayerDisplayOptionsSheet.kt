package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.ffi.FfiReadingAidsSettings
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.core.toFfiAllahNameHighlightColor
import com.bayaan.nativeapp.ui.mushaf.MushafReadingMode
import com.bayaan.nativeapp.ui.mushaf.MushafSettingsSheet
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.mushaf.MushafUiState
import com.bayaan.nativeapp.ui.mushaf.MushafViewModel
import com.bayaan.nativeapp.ui.mushaf.readLastAllahNameColor
import com.bayaan.nativeapp.ui.mushaf.readTransliterationScale
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The reader's settings, opened over the player (`mushaf-layout` with `context: 'player'`). It writes the
 * settings the reader itself writes, so both show the same text.
 */
@Composable
internal fun PlayerDisplayOptionsSheet(
    repository: BayaanRepository,
    isTablet: Boolean,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    val shell = LocalPlayerShell.current
    val engine = currentPlayerEngine()
    val isDark = Bayaan.colors.isDark
    val prefs by repository.observePreferences().collectAsStateWithLifecycle()
    val settings by repository.observeAppSettings().collectAsStateWithLifecycle()
    val themeCatalog = remember(repository) { repository.getReadingThemeCatalog() }
    val lists by produceState(MushafUiState(), repository) {
        value = MushafUiState(
            allahNameHighlightOptions = repository.getAllahNameHighlightOptions(),
            rewayahMetaList = repository.getAllRewayahMeta(),
            tajweedRuleDefinitions = repository.getTajweedRuleDefinitions(),
            availableTranslations = repository.getAvailableTranslations(),
        )
    }

    var transliterationScale by remember(repository) {
        mutableFloatStateOf(readTransliterationScale(repository))
    }

    // What switching the highlight back on restores, shared with the reader.
    var lastAllahColor by remember(repository) {
        mutableStateOf(readLastAllahNameColor(repository))
    }

    var savedAids by remember(prefs.language) { mutableStateOf<FfiReadingAidsSettings?>(null) }
    val loadedAids by produceState<FfiReadingAidsSettings?>(null, engine, prefs.language) {
        value = engine?.let { withContext(Dispatchers.IO) { it.readingAids(prefs.language) } }
    }
    val aids = savedAids ?: loadedAids
    fun saveAids(patch: FfiReadingAidsPatch) {
        val target = engine ?: return
        scope.launch {
            savedAids = withContext(Dispatchers.IO) {
                runCatching { target.updateReadingAidsForLanguage(prefs.language.aidsLanguage(), patch) }.getOrNull()
            } ?: savedAids
        }
    }

    var appearanceMode by remember(repository) {
        mutableStateOf(
            AppearanceMode.fromRaw(repository.getPreferenceSync(RustSettingsBridge.KEY_APPEARANCE_MODE))
                ?: AppearanceMode.SYSTEM,
        )
    }
    fun saveAppearance(mode: AppearanceMode) {
        if (mode == appearanceMode) return
        appearanceMode = mode
        scope.launch { repository.setPreference(RustSettingsBridge.KEY_APPEARANCE_MODE, mode.name) }
        shell.onSelectAppearanceMode?.invoke(mode)
    }

    val uiState = lists.copy(
        renderer = MushafRenderer.fromScript(prefs.mushafScript),
        rewayah = prefs.rewayah,
        // The player always lists verses, so the page-only sections do not apply.
        readingMode = MushafReadingMode.VERSE_BY_VERSE,
        themeCatalog = themeCatalog,
        appearanceMode = appearanceMode,
        activeReadingThemeId = if (isDark) settings.darkReadingThemeId else settings.readingThemeId,
        tajweedEnabled = settings.tajweedEnabled,
        showRewayahDiffs = settings.rewayahHighlightsEnabled,
        showThemes = settings.showThemes,
        allahNameHighlightColorKey = prefs.allahNameHighlightColorKey,
        lastAllahNameColorKey = prefs.allahNameHighlightColorKey ?: lastAllahColor,
        wbwInlineEnabled = settings.showWbw,
        wbwShowTranslation = aids?.wbwShowTranslation ?: (prefs.language != LanguageCode.AR),
        wbwShowTransliteration = aids?.wbwShowTransliteration ?: false,
        showTranslationsInVerseMode = aids?.showTranslation ?: (prefs.language != LanguageCode.AR),
        showTransliteration = aids?.showTransliteration ?: false,
        transliterationFontScale = transliterationScale,
        fontScale = settings.arabicFontScale,
        translationFontScale = settings.translationFontScale,
        arabicTextWeight = MushafTextWeight.fromId(settings.arabicTextWeight),
        language = prefs.language,
        selectedTranslationIds = settings.activeTranslationIds.ifEmpty { listOf(prefs.translationEditionId) },
    )

    MushafSettingsSheet(
        uiState = uiState,
        isTablet = isTablet,
        isPlayerContext = true,
        onSelectReadingMode = {},
        onSelectScrollMode = {},
        onSelectPageDesign = {},
        onSelectRenderer = { renderer ->
            scope.launch {
                val resolved = repository.resolveMushafRenderer(renderer, prefs.rewayah)
                if (!resolved.hafsOnlyGated) {
                    val script = resolved.effectiveRenderer.toAppModel().toMushafScript()
                    repository.updatePreferences { it.copy(mushafScript = script) }
                }
            }
        },
        onSelectRewayah = { rewayah ->
            scope.launch {
                val current = MushafRenderer.fromScript(prefs.mushafScript)
                val gated = repository.resolveMushafRenderer(current, rewayah).hafsOnlyGated
                val script = (if (gated) MushafRenderer.DK_V2 else current).toMushafScript()
                repository.updatePreferences { it.copy(rewayah = rewayah, mushafScript = script) }
            }
        },
        onSelectReadingTheme = { theme ->
            scope.launch {
                repository.updateAppSettings(
                    if (theme.isDark) {
                        appSettingsPatch(darkReadingThemeId = theme.id)
                    } else {
                        appSettingsPatch(readingThemeId = theme.id)
                    },
                )
            }
            if (theme.isDark != isDark) {
                saveAppearance(if (theme.isDark) AppearanceMode.DARK else AppearanceMode.LIGHT)
            }
        },
        onSelectAppearanceMode = ::saveAppearance,
        onSetTajweedEnabled = { enabled ->
            scope.launch { repository.updateAppSettings(appSettingsPatch(tajweedEnabled = enabled)) }
        },
        onSetShowRewayahDiffs = { enabled ->
            scope.launch { repository.updateAppSettings(appSettingsPatch(rewayahHighlightsEnabled = enabled)) }
        },
        onSetShowThemes = { enabled ->
            scope.launch { repository.updateAppSettings(appSettingsPatch().copy(showThemes = enabled)) }
        },
        onSelectAllahNameColor = { key ->
            val color = key ?: prefs.allahNameHighlightColorKey
            if (color != null) lastAllahColor = color
            scope.launch {
                if (color != null) repository.setPreference(MushafViewModel.KEY_LAST_ALLAH_NAME_COLOR, color)
                repository.updateAppSettings(
                    appSettingsPatch(
                        setAllahNameHighlight = true,
                        allahNameHighlightColor = key?.toFfiAllahNameHighlightColor(),
                    ),
                )
            }
        },
        onSelectTextWeight = { weight ->
            scope.launch { repository.updateAppSettings(appSettingsPatch().copy(arabicTextWeight = weight.id)) }
        },
        onSetFontScale = { scale ->
            scope.launch { repository.updateAppSettings(appSettingsPatch(arabicFontScale = scale)) }
        },
        onSetTranslationFontScale = { scale ->
            scope.launch { repository.updateAppSettings(appSettingsPatch(translationFontScale = scale)) }
        },
        onSetShowTranslationsInVerseMode = { saveAids(FfiReadingAidsPatch(showTranslation = it)) },
        onSetWbwInlineEnabled = { enabled ->
            scope.launch { repository.updateAppSettings(appSettingsPatch().copy(showWbw = enabled)) }
        },
        onSetWbwShowTranslation = { saveAids(FfiReadingAidsPatch(wbwShowTranslation = it)) },
        onSetWbwShowTransliteration = { saveAids(FfiReadingAidsPatch(wbwShowTransliteration = it)) },
        onSetShowTransliteration = { saveAids(FfiReadingAidsPatch(showTransliteration = it)) },
        onSetTransliterationFontScale = { scale ->
            transliterationScale = scale
            scope.launch {
                repository.setPreference(RustSettingsBridge.KEY_TRANSLITERATION_FONT_SCALE, scale.toString())
            }
            shell.onSetTransliterationFontScale?.invoke(scale)
        },
        onToggleTranslationEdition = { id ->
            val current = uiState.selectedTranslationIds
            val next = if (id in current) current - id else current + id
            if (next.isNotEmpty()) {
                scope.launch { repository.updateAppSettings(appSettingsPatch(activeTranslationIds = next)) }
            }
        },
        onDismiss = onDismiss,
    )
}

private fun LanguageCode.aidsLanguage(): FfiLanguageCode =
    if (this == LanguageCode.AR) FfiLanguageCode.AR else FfiLanguageCode.EN

private fun BayaanEngine.readingAids(language: LanguageCode): FfiReadingAidsSettings? =
    runCatching { getReadingAidsForLanguage(language.aidsLanguage()) }.getOrNull()
