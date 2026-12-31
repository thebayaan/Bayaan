package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.State
import androidx.compose.runtime.produceState
import com.bayaan.core.models.TextDirection as FfiTextDirection
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.DEFAULT_TRANSLATION_ID
import com.bayaan.nativeapp.core.model.VerseKey

@Immutable
internal data class PlayerTranslationEditionIds(
    val ids: List<String>,
)

@Immutable
internal data class PlayerTranslationItem(
    val editionId: String,
    val editionName: String,
    val plainText: String,
    val rawText: String,
    val isRtl: Boolean,
    val footnotes: Map<String, String>,
)

@Composable
internal fun rememberPlayerTranslations(
    repository: BayaanRepository,
    verseKeys: List<VerseKey>,
    editionIds: PlayerTranslationEditionIds,
    enabled: Boolean,
): State<List<PlayerTranslationItem>> = produceState(
    initialValue = emptyList(),
    repository,
    verseKeys,
    editionIds,
    enabled,
    rememberDataRevision(repository),
) {
    if (!enabled) {
        value = emptyList()
        return@produceState
    }
    val items = verseKeys.flatMap { loadTranslations(repository, it, editionIds) }
    // A row of several Hafs verses names each edition once, after the last of them.
    value = items.groupBy { it.editionId }.values.flatMap { edition ->
        edition.mapIndexed { index, item -> if (index == edition.lastIndex) item else item.copy(editionName = "") }
    }
}

/** The chosen editions' texts, or The Clear Quran when none of them is on the phone. */
private suspend fun loadTranslations(
    repository: BayaanRepository,
    verseKey: VerseKey,
    editionIds: PlayerTranslationEditionIds,
): List<PlayerTranslationItem> = richTranslations(repository, verseKey, editionIds.ids)
    .ifEmpty { richTranslations(repository, verseKey, listOf(DEFAULT_TRANSLATION_ID)) }

private suspend fun richTranslations(
    repository: BayaanRepository,
    verseKey: VerseKey,
    ids: List<String>,
): List<PlayerTranslationItem> = safeLoad { repository.verseTranslations(verseKey, ids) }.orEmpty().mapNotNull { t ->
    val plain = t.text.trim()
    if (plain.isEmpty()) {
        null
    } else {
        PlayerTranslationItem(
            editionId = t.editionId,
            editionName = t.editionName,
            plainText = plain,
            rawText = t.rawText.ifBlank { plain },
            isRtl = t.direction == FfiTextDirection.RTL,
            footnotes = t.footnotes,
        )
    }
}
