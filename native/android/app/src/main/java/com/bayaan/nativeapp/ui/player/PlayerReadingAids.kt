package com.bayaan.nativeapp.ui.player

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalWindowInfo
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.settings.translationLevelToScale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** What the reader wants under the Arabic (`readingAidsByLanguage.ts`), saved per app language. */
@Immutable
data class PlayerReadingAids(
    val showTranslation: Boolean,
    val showTransliteration: Boolean = false,
    val wbwShowTranslation: Boolean = showTranslation,
    val wbwShowTransliteration: Boolean = false,
    val transliterationFontScale: Float = 1f,
) {
    companion object {
        fun defaultsFor(language: LanguageCode) = PlayerReadingAids(showTranslation = language != LanguageCode.AR)
    }
}

/**
 * The saved reading aids of [language], or null until they load. The settings sheet is a window of its
 * own, so they are read again when this window regains the focus.
 */
@Composable
internal fun rememberPlayerReadingAids(repository: BayaanRepository, language: LanguageCode): PlayerReadingAids? {
    val context = LocalContext.current
    val isFocused = LocalWindowInfo.current.isWindowFocused
    val loaded by produceState<Pair<LanguageCode, PlayerReadingAids>?>(null, repository, context, language, isFocused) {
        value = language to loadPlayerReadingAids(context, repository, language)
    }
    return loaded?.takeIf { it.first == language }?.second
}

private suspend fun loadPlayerReadingAids(
    context: Context,
    repository: BayaanRepository,
    language: LanguageCode,
): PlayerReadingAids {
    val defaults = PlayerReadingAids.defaultsFor(language)
    val scale = repository.getPreference(RustSettingsBridge.KEY_TRANSLITERATION_FONT_SCALE)?.toFloatOrNull()
        ?: repository.getPreference(RustSettingsBridge.KEY_LEGACY_TRANSLITERATION_FONT_LEVEL)?.trim('"')?.toIntOrNull()
            ?.let(::translationLevelToScale)
        ?: defaults.transliterationFontScale
    val engine = (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine
    val saved = engine?.let {
        withContext(Dispatchers.IO) {
            runCatching {
                it.getReadingAidsForLanguage(if (language == LanguageCode.AR) FfiLanguageCode.AR else FfiLanguageCode.EN)
            }.getOrNull()
        }
    } ?: return defaults.copy(transliterationFontScale = scale)
    return PlayerReadingAids(
        showTranslation = saved.showTranslation,
        showTransliteration = saved.showTransliteration,
        wbwShowTranslation = saved.wbwShowTranslation,
        wbwShowTransliteration = saved.wbwShowTransliteration,
        transliterationFontScale = scale,
    )
}
