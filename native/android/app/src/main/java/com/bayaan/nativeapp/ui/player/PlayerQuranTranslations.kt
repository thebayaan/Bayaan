package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.State
import androidx.compose.runtime.produceState
import com.bayaan.core.models.TextDirection as FfiTextDirection
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.TextDirection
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
    fallbackEditionId: String,
    enabled: Boolean,
): State<List<PlayerTranslationItem>> = produceState(
    initialValue = emptyList(),
    repository,
    verseKeys,
    editionIds,
    fallbackEditionId,
    enabled,
    rememberDataRevision(repository),
) {
    if (!enabled) {
        value = emptyList()
        return@produceState
    }
    val items = verseKeys.flatMap { loadTranslations(repository, it, editionIds, fallbackEditionId) }
    // A row of several Hafs verses names each edition once, after the last of them.
    value = items.groupBy { it.editionId }.values.flatMap { edition ->
        edition.mapIndexed { index, item -> if (index == edition.lastIndex) item else item.copy(editionName = "") }
    }
}

private suspend fun loadTranslations(
    repository: BayaanRepository,
    verseKey: VerseKey,
    editionIds: PlayerTranslationEditionIds,
    fallbackEditionId: String,
): List<PlayerTranslationItem> {
    val rich = safeLoad { repository.verseTranslations(verseKey, editionIds.ids) }.orEmpty().mapNotNull { t ->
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
    if (rich.isNotEmpty()) return rich
    val fallback = safeLoad { repository.getVerseTranslation(verseKey, fallbackEditionId) }
        ?.takeIf { it.text.isNotBlank() }
        ?: return emptyList()
    return listOf(
        PlayerTranslationItem(
            editionId = fallback.editionId,
            editionName = fallback.editionId.replaceFirstChar { it.uppercase() },
            plainText = fallback.text.trim(),
            rawText = fallback.text.trim(),
            isRtl = fallback.direction == TextDirection.RTL,
            footnotes = emptyMap(),
        ),
    )
}
