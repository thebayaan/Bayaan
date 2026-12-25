package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.Bayaan

private const val NOTE_PREVIEW_LINES = 3

/** Line height of [CollectionArabicPreview]. */
private val NOTE_PREVIEW_LINE_HEIGHT = 38.sp

/**
 * Multi-verse note create/edit sheet supporting single verses (`2:255`) and verse ranges (`2:255-257`).
 * [ayahCountForSurah] gives the verse count of a surah in the rewayah named by [rewayahLabel]. Without
 * it, or when it returns null, the Hafs counts of [surahs] are used. [newNoteVerseText] gives the text
 * of a new note's verses, numbered and drawn in [newNoteRewayah].
 */
@Composable
fun VerseNoteEditorSheet(
    existingNote: ResolvedNote?,
    surahs: List<FfiSurahMeta>,
    onDismiss: () -> Unit,
    onSaveNew: (surah: Int, fromAyah: Int, toAyah: Int, content: String) -> Unit,
    onUpdate: (noteId: String, content: String) -> Unit,
    onDelete: (noteId: String) -> Unit,
    isSaving: Boolean = false,
    rewayahLabel: String? = null,
    ayahCountForSurah: (suspend (surah: Int) -> Int?)? = null,
    newNoteRewayah: FfiRewayahId = FfiRewayahId.HAFS,
    newNoteVerseText: (suspend (surah: Int, fromAyah: Int, toAyah: Int) -> String)? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val isArabic = strings.isRtl

    var selectedSurah by rememberSaveable(existingNote?.id) { mutableIntStateOf(existingNote?.surahNumber ?: 1) }
    var rewayahAyahCount by remember(selectedSurah, rewayahLabel) { mutableStateOf<Int?>(null) }
    LaunchedEffect(selectedSurah, rewayahLabel) { rewayahAyahCount = ayahCountForSurah?.invoke(selectedSurah) }
    val maxAyahForSurah = rewayahAyahCount ?: remember(surahs, selectedSurah) {
        surahs.firstOrNull { it.id.toInt() == selectedSurah }?.versesCount?.toInt()?.coerceAtLeast(1) ?: 7
    }
    var fromAyah by rememberSaveable(existingNote?.id) { mutableIntStateOf(existingNote?.ayahNumber ?: 1) }
    var toAyah by rememberSaveable(existingNote?.id) { mutableIntStateOf(existingNote?.ayahNumber ?: 1) }
    var content by rememberSaveable(existingNote?.id) { mutableStateOf(existingNote?.content.orEmpty()) }

    val clampedFrom = fromAyah.coerceIn(1, maxAyahForSurah)
    val clampedTo = toAyah.coerceIn(clampedFrom, maxAyahForSurah)
    val selectedSurahName = remember(surahs, selectedSurah, isArabic) {
        val meta = surahs.firstOrNull { it.id.toInt() == selectedSurah }
        if (meta != null) {
            if (isArabic) meta.nameArabic.ifBlank { meta.name } else meta.name
        } else {
            strings.format("common:labels.surahNumber", mapOf("number" to strings.formatNumber(selectedSurah)))
        }
    }

    val sheetTitle = if (existingNote != null) {
        strings.format(
            key = "sheets:note.editTitle",
            params = mapOf("ref" to formatSavedVerseRef(strings, existingNote)),
            fallback = strings.get("sheets:note.editTitleWithoutRef", "Edit Note"),
        )
    } else {
        val ref = if (clampedTo > clampedFrom) {
            "${strings.formatNumber(selectedSurah)}:${strings.formatNumber(clampedFrom)}–${strings.formatNumber(clampedTo)}"
        } else {
            formatSingleVerseRef(strings, selectedSurah, clampedFrom)
        }
        strings.format(
            key = "sheets:note.title",
            params = mapOf("ref" to ref),
            fallback = strings.get("sheets:note.titleWithoutRef", "Note"),
        )
    }

    // Kept while another verse of the surah loads, so the text does not blink on each step.
    var newVerseText by remember(selectedSurah, rewayahLabel) { mutableStateOf("") }
    if (existingNote == null && newNoteVerseText != null) {
        LaunchedEffect(selectedSurah, clampedFrom, clampedTo, rewayahLabel) {
            newVerseText = newNoteVerseText(selectedSurah, clampedFrom, clampedTo)
        }
    }

    val focusRequester = remember { FocusRequester() }

    CollectionAdaptiveSheet(
        onDismiss = onDismiss,
        title = sheetTitle,
        subtitle = listOfNotNull(selectedSurahName, rewayahLabel?.takeIf { it.isNotBlank() }).joinToString(" · "),
    ) {
        // Only this part scrolls, so the buttons below stay visible above the keyboard.
        Column(
            modifier = Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState()),
        ) {
            if (existingNote == null) {
                NoteSurahPicker(
                    surahs = surahs,
                    selectedSurah = selectedSurah,
                    onSelect = {
                        selectedSurah = it
                        fromAyah = 1
                        toAyah = 1
                    },
                )
                Spacer(Modifier.height(8.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    NoteRangeStepper(
                        label = strings.get("sheets:repeat.from", "From"),
                        shown = clampedFrom,
                        max = maxAyahForSurah,
                        canDecrement = clampedFrom > 1,
                        canIncrement = clampedFrom < maxAyahForSurah,
                        onDecrement = {
                            val next = (clampedFrom - 1).coerceAtLeast(1)
                            fromAyah = next
                            if (toAyah < next) toAyah = next
                        },
                        onIncrement = {
                            val next = (clampedFrom + 1).coerceAtMost(maxAyahForSurah)
                            fromAyah = next
                            if (toAyah < next) toAyah = next
                        },
                        onType = { next ->
                            fromAyah = next
                            if (toAyah < next) toAyah = next
                        },
                        modifier = Modifier.weight(1f),
                    )
                    NoteRangeStepper(
                        label = strings.get("sheets:repeat.to", "To"),
                        shown = clampedTo,
                        max = maxAyahForSurah,
                        canDecrement = clampedTo > clampedFrom,
                        canIncrement = clampedTo < maxAyahForSurah,
                        onDecrement = { toAyah = (clampedTo - 1).coerceAtLeast(clampedFrom) },
                        onIncrement = { toAyah = (clampedTo + 1).coerceAtMost(maxAyahForSurah) },
                        // A first digit below From is kept until the rest is typed.
                        onType = { toAyah = it },
                        modifier = Modifier.weight(1f),
                    )
                }
                Spacer(Modifier.height(12.dp))
            }

            val verseText = existingNote?.arabicPreview ?: newVerseText
            if (verseText.isNotBlank() || (existingNote == null && newNoteVerseText != null)) {
                // A new note keeps room for all the lines: the sheet must not move under the steppers.
                val reservedHeight = if (existingNote == null) {
                    with(LocalDensity.current) { (NOTE_PREVIEW_LINE_HEIGHT * NOTE_PREVIEW_LINES).toDp() } + 32.dp
                } else {
                    0.dp
                }
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = reservedHeight)
                        .clip(RoundedCornerShape(12.dp))
                        .background(colors.text(0.04f))
                        .padding(16.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    CollectionArabicPreview(
                        text = verseText,
                        font = rememberCollectionPreviewFont(existingNote?.rewayahId ?: newNoteRewayah),
                        maxLines = NOTE_PREVIEW_LINES,
                    )
                }
                Spacer(Modifier.height(16.dp))
            }

            OutlinedTextField(
                value = content,
                onValueChange = { content = it },
                placeholder = {
                    Text(
                        text = strings.get("sheets:note.placeholder", "Write your note here..."),
                        style = Bayaan.type.style(14f, FontWeight.Normal),
                        color = colors.textTertiary,
                    )
                },
                textStyle = Bayaan.type.style(14.5f, FontWeight.Normal, lineHeight = 22f).copy(color = colors.text),
                minLines = 4,
                maxLines = 8,
                shape = RoundedCornerShape(14.dp),
                colors = OutlinedTextFieldDefaults.colors(
                    focusedBorderColor = colors.text(0.30f),
                    unfocusedBorderColor = colors.text(0.12f),
                    focusedContainerColor = colors.text(0.03f),
                    unfocusedContainerColor = colors.text(0.03f),
                    cursorColor = colors.text,
                ),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 120.dp)
                    .focusRequester(focusRequester),
            )
            // A new note starts at the verse steppers above the field, which the keyboard would cover.
            LaunchedEffect(Unit) { if (existingNote != null) focusRequester.requestFocus() }
        }

        Spacer(Modifier.height(16.dp))

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (existingNote != null) {
                TextButton(
                    enabled = !isSaving,
                    onClick = { onDelete(existingNote.id) },
                ) {
                    Text(
                        text = strings.get("sheets:note.delete", "Delete Note"),
                        style = Bayaan.type.style(14f, FontWeight.SemiBold),
                        color = colors.error,
                    )
                }
            }
            Spacer(Modifier.weight(1f))
            TextButton(onClick = onDismiss) {
                Text(
                    text = strings.get("common:actions.cancel", "Cancel"),
                    style = Bayaan.type.style(14f, FontWeight.Medium),
                    color = colors.textSecondary,
                )
            }
            Button(
                enabled = content.isNotBlank() && !isSaving,
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = colors.text,
                    contentColor = colors.background,
                    disabledContainerColor = colors.text(0.16f),
                    disabledContentColor = colors.textSecondary,
                ),
                onClick = {
                    val trimmed = content.trim()
                    if (existingNote != null) {
                        onUpdate(existingNote.id, trimmed)
                    } else {
                        onSaveNew(selectedSurah, clampedFrom, clampedTo, trimmed)
                    }
                },
            ) {
                Text(
                    text = if (existingNote != null) {
                        strings.get("sheets:note.update", "Update Note")
                    } else {
                        strings.get("sheets:note.save", "Save Note")
                    },
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                )
            }
        }
    }
}
