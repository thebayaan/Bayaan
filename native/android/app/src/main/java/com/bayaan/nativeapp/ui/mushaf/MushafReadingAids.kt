package com.bayaan.nativeapp.ui.mushaf

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.ffi.FfiReadingAidsSettings
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.model.LanguageCode
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Translation, transliteration and word-by-word lines, kept once per interface language and shared
 * with Settings (`store/readingAidsByLanguage.ts`).
 */
interface MushafReadingAidsStore {
    /** The saved options, or null when they cannot be read. */
    suspend fun load(language: LanguageCode): FfiReadingAidsSettings?

    suspend fun update(language: LanguageCode, patch: FfiReadingAidsPatch)
}

internal class EngineReadingAidsStore(
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val engine: () -> BayaanEngine?,
) : MushafReadingAidsStore {

    override suspend fun load(language: LanguageCode): FfiReadingAidsSettings? = withContext(ioDispatcher) {
        runCatching { engine()?.getReadingAidsForLanguage(language.toAidsLanguage()) }.getOrNull()
    }

    override suspend fun update(language: LanguageCode, patch: FfiReadingAidsPatch) {
        withContext(ioDispatcher) {
            runCatching { engine()?.updateReadingAidsForLanguage(language.toAidsLanguage(), patch) }
        }
    }

    /** Settings keeps one set for Arabic and one for every other language. */
    private fun LanguageCode.toAidsLanguage(): FfiLanguageCode =
        if (this == LanguageCode.AR) FfiLanguageCode.AR else FfiLanguageCode.EN
}
