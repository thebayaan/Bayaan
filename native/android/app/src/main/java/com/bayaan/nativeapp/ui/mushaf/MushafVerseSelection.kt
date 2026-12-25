package com.bayaan.nativeapp.ui.mushaf

import androidx.lifecycle.viewModelScope
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

fun MushafViewModel.toggleChrome() {
    _uiState.update { it.copy(isChromeVisible = !it.isChromeVisible) }
}

fun MushafViewModel.setChromeVisible(visible: Boolean) {
    _uiState.update { it.copy(isChromeVisible = visible) }
}

/** Called when user long-presses a Mushaf page while its shaping/QCF layout isn't ready yet. */
fun MushafViewModel.onLongPressNotReady() {
    emitToast(
        i18nKey = "reader:verseUnits.preparing",
        fallback = "Preparing verses, please try again",
    )
}

/**
 * Exact Android 400ms long-press handler for Digital Khatt pages (`dk_v1`, `dk_v2`,
 * `dk_indopak`, non-Hafs `qcf_v2`). Delegates verse-unit resolution to Rust
 * `selectVerseUnitsInRange` (single-unit selection -> opens `VerseActionsSheet` Actions Hub;
 * Fatiha unnumbered Basmala -> silent no-op; unready units -> `reader:verseUnits.preparing` toast).
 */
fun MushafViewModel.onLongPressDk(pageNumber: Int, hit: DkLongPressHit) {
    val state = _uiState.value
    if (hit.isBasmalaLine && hit.verseKey.surah == 1 && !state.rewayah.countsFatihahBasmala) {
        return
    }
    if (hit.wordId <= 0L) {
        if (!hit.isBasmalaLine) onLongPressNotReady()
        return
    }
    resolveSingleUnitSelection(
        script = state.script,
        rewayah = state.rewayah,
        pageNumber = pageNumber,
        wordId = hit.wordId,
        fallbackVerseKey = hit.verseKey,
    )
}

/**
 * Exact Android 400ms long-press handler for QCF 1440 (`qcf_v2`) pages.
 * Queries Rust `hitTestQcfPage` first, then resolves single-unit selection via Rust
 * `selectVerseUnitsInRange` -> opens `VerseActionsSheet` Actions Hub.
 * Non-ayah areas (Surah headers, Basmala, page margins) on a loaded page are silent no-ops.
 */
fun MushafViewModel.onLongPressQcf(pageNumber: Int, dpX: Float, dpY: Float, fallbackHit: QcfLongPressHit?) {
    val state = _uiState.value
    viewModelScope.launch {
        val rustHit = repository.hitTestQcfPage(pageNumber, dpX, dpY)
        val wordId = rustHit?.wordId?.toLong() ?: fallbackHit?.wordId
        val fallbackVerse = rustHit?.verseKey?.toAppModel() ?: fallbackHit?.verseKey
        if (wordId == null || wordId <= 0L || fallbackVerse == null) {
            // Loaded QCF page miss (Surah banner, Basmala, margin) -> silent no-op (MAJOR-4)
            return@launch
        }
        resolveSingleUnitSelection(
            script = MushafScript.QCF_V2,
            rewayah = state.rewayah,
            pageNumber = pageNumber,
            wordId = wordId,
            fallbackVerseKey = fallbackVerse,
        )
    }
}

private fun MushafViewModel.resolveSingleUnitSelection(
    script: MushafScript,
    rewayah: RewayahId,
    pageNumber: Int,
    wordId: Long,
    fallbackVerseKey: VerseKey,
) {
    viewModelScope.launch {
        val selection = repository.selectVerseUnitsInRange(
            script = script,
            rewayah = rewayah,
            pageNumber = pageNumber,
            startWordId = wordId,
            currentWordId = wordId,
        )
        if (selection == null) {
            onLongPressNotReady()
            return@launch
        }
        if (selection.isUnnumberedFatihaBasmala) {
            // Exact origin/develop contract: unnumbered Fatiha Basmala (1:0) is a silent no-op!
            return@launch
        }
        val selectedUnits = if (rewayah == RewayahId.HAFS) emptyList() else selection.units.map { it.key }
        val parsedHafs = selection.hafsKeys.mapNotNull { VerseKey.parse(it) }
        val unitKeys = selection.units.map { VerseKey(it.surah.toInt(), it.ayah.toInt()) }
        // Keep canonical Hafs keys strictly separate from Rewayah unit numbering (MAJOR-1) so a
        // single non-Hafs unit (e.g. Warsh 1:1 == Hafs 1:2) never unions into two verses/range!
        val hafsSelectionKeys = parsedHafs.ifEmpty { unitKeys }.toSet()
        if (hafsSelectionKeys.isEmpty()) {
            onLongPressNotReady()
            return@launch
        }
        val primaryKey = selection.units.firstOrNull()?.anchorKey?.let { VerseKey.parse(it) }
            ?: parsedHafs.firstOrNull()
            ?: unitKeys.firstOrNull()
            ?: fallbackVerseKey

        // Exact rendered wordIds belonging to the selected unit(s) for canvas highlighting
        val unitWordIds = buildSet<Long> {
            for (unit in selection.units) {
                val first = unit.firstWordId.toLong()
                val last = unit.lastWordId.toLong()
                if (first > 0L && last >= first) {
                    for (id in first..last) add(id)
                }
            }
            if (isEmpty() && wordId > 0L) add(wordId)
        }

        _uiState.update {
            it.copy(
                selectedVerse = primaryKey,
                selectedVerseKeys = hafsSelectionKeys,
                selectedUnitKeys = selectedUnits,
                selectedWordIds = unitWordIds,
                selectedWordPosition = null, // null -> opens Actions Hub
                wordStudyOnly = false,
            )
        }
    }
}

/** Opens `VerseActionsSheet` (Actions Hub) for a row of the verse list. */
fun MushafViewModel.openVerseActions(row: VerseByVerseDisplayEntry.VerseRow) {
    openVerseActions(row.verseKey, row.hafsVerseKeys(), row.readingVerse.unitKey)
}

/** [selection] holds every Hafs verse of the row; [unitKey] names its verse in the shown rewayah. */
fun MushafViewModel.openVerseActions(
    verseKey: VerseKey,
    selection: Set<VerseKey> = setOf(verseKey),
    unitKey: String? = null,
) {
    _uiState.update {
        it.copy(
            selectedVerse = verseKey,
            selectedVerseKeys = selection,
            selectedUnitKeys = it.unitKeys(unitKey ?: it.onlyRowWith(selection)?.readingVerse?.unitKey),
            selectedWordIds = emptySet(),
            selectedWordPosition = null,
            wordStudyOnly = false,
        )
    }
}

/**
 * Opens `VerseActionsSheet` directly to Word Study for a word tapped in `VerseByVerseScreen`.
 * Regular verse words pass `wordStudyOnly = false` (Back steps Word Study -> Actions Hub -> close
 * and Gharib/Rasm/Readings links stay enabled); unnumbered Fatiha Basmala passes `wordStudyOnly = true`.
 */
fun MushafViewModel.openWordStudy(verseKey: VerseKey, wordPosition: Int, wordStudyOnly: Boolean = false) {
    val position = wordPosition.coerceAtLeast(1)
    _uiState.update { state ->
        val row = if (wordStudyOnly) null else state.rowWithWord(verseKey, position)
        state.copy(
            selectedVerse = verseKey,
            selectedVerseKeys = setOf(verseKey),
            selectedUnitKeys = state.unitKeys(row?.readingVerse?.unitKey),
            selectedWordIds = emptySet(),
            selectedWordPosition = position,
            wordStudyOnly = wordStudyOnly,
        )
    }
}

private fun MushafUiState.unitKeys(unitKey: String?): List<String> =
    if (rewayah == RewayahId.HAFS) emptyList() else listOfNotNull(unitKey)

/** The rows of every loaded page, as the list shows several; a verse that crosses a page is on both. */
private fun MushafUiState.verseRows(): List<VerseByVerseDisplayEntry.VerseRow> =
    verseEntriesByPage.values.flatten()
        .filterIsInstance<VerseByVerseDisplayEntry.VerseRow>()
        .distinctBy { it.readingVerse.rowKey }

/** The row holding exactly [verses], when no other row shares them. */
private fun MushafUiState.onlyRowWith(verses: Set<VerseKey>): VerseByVerseDisplayEntry.VerseRow? =
    if (rewayah == RewayahId.HAFS) null else verseRows().filter { it.hafsVerseKeys() == verses }.singleOrNull()

private fun MushafUiState.rowWithWord(verseKey: VerseKey, position: Int): VerseByVerseDisplayEntry.VerseRow? =
    verseRows().firstOrNull { row ->
        row.readingVerse.words.any {
            it.qulPosition.toInt() == position && it.verseKey.toAppModel() == verseKey
        }
    }

fun MushafViewModel.dismissVerseSelection() {
    _uiState.update {
        it.copy(
            selectedVerse = null,
            selectedVerseKeys = emptySet(),
            selectedUnitKeys = emptyList(),
            selectedWordIds = emptySet(),
            selectedWordPosition = null,
            wordStudyOnly = false,
        )
    }
}

fun MushafViewModel.dismissToast() {
    _uiState.update { it.copy(toast = null) }
}

internal fun MushafViewModel.emitToast(
    i18nKey: String,
    fallback: String,
    params: Map<String, String> = emptyMap(),
    subtitle: String? = null,
) {
    emitToast(
        MushafToastMessage(
            i18nKey = i18nKey,
            fallback = fallback,
            params = params,
            subtitle = subtitle,
            nonce = System.nanoTime(),
        ),
    )
}

internal fun MushafViewModel.emitToast(message: MushafToastMessage) {
    _uiState.update { it.copy(toast = message) }
}
