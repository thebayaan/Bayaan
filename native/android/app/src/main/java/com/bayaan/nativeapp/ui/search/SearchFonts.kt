package com.bayaan.nativeapp.ui.search

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.ui.collection.collectionPreviewScript
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.mushaf.rememberMushafFontFamily

@Composable
internal fun rememberSurahNamesGlyphFont(): FontFamily {
    val context = LocalContext.current
    return remember(context) {
        MushafFontLoader.loadSurahNamesGlyphFontFamily(context)
    }
}

/** The Hafs face of the reader's Mushaf (`getDkFontFamily(mushafRenderer, 'hafs')`). */
@Composable
internal fun rememberQuranSnippetFont(
    script: MushafScript = LocalBayaanRepository.current?.observePreferences()
        ?.collectAsStateWithLifecycle()?.value?.mushafScript ?: MushafScript.MADANI_1421,
): FontFamily = rememberMushafFontFamily(
    script = collectionPreviewScript(script, RewayahId.HAFS),
    rewayah = RewayahId.HAFS,
)

@Composable
internal fun rememberUthmaniLemmaFont(): FontFamily {
    val context = LocalContext.current
    return remember(context) {
        MushafFontLoader.loadArabicReadingFontFamily(context)
    }
}
