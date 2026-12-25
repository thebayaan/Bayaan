package com.bayaan.nativeapp.ui.collection

import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.mushaf.MushafSearchFlash
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Multi-Verse Notes screen matching `develop-ref/app/(tabs)/(c.collection)/notes.tsx`,
 * backed strictly by Rust `listMultiVerseNotes()` / `addMultiVerseNote()` / `updateNoteContent()` / `deleteNote()`.
 */
@Composable
fun NotesScreen(
    state: CollectionUiState,
    showBack: Boolean,
    onBack: () -> Unit,
    onOpenVerse: (VerseKey) -> Unit,
    onCreateNote: suspend (surah: Int, fromAyah: Int, toAyah: Int, content: String) -> Boolean,
    onUpdateNote: suspend (noteId: String, content: String) -> Boolean,
    onDeleteNote: (noteId: String) -> Unit,
    modifier: Modifier = Modifier,
    onOpenSavedVerse: ((VerseKey, FfiRewayahId?, Int?) -> Unit)? = null,
    ayahCountForSurah: (suspend (surah: Int) -> Int?)? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val surahGlyphFont = rememberSurahNamesGlyphFontFamily()

    var showCreateSheet by remember { mutableStateOf(false) }
    var editingNote by remember { mutableStateOf<ResolvedNote?>(null) }
    var deletingNote by remember { mutableStateOf<ResolvedNote?>(null) }

    val context = LocalContext.current
    val saveScope = rememberCoroutineScope()
    // The running save. Closing its editor clears it, so a late result cannot close another editor.
    var activeSave by remember { mutableStateOf<Any?>(null) }

    fun closeEditor() {
        activeSave = null
        showCreateSheet = false
        editingNote = null
    }

    /** Runs [write] to its end and closes the editor only if the note was saved. */
    fun saveNote(write: suspend () -> Boolean) {
        if (activeSave != null) return
        val save = Any()
        activeSave = save
        saveScope.launch {
            val saved = withContext(NonCancellable) { write() }
            if (!saved) {
                Toast.makeText(
                    context.applicationContext,
                    strings.get("common:status.error", "Something went wrong"),
                    Toast.LENGTH_SHORT,
                ).show()
            }
            if (activeSave === save) {
                if (saved) closeEditor() else activeSave = null
            }
        }
    }

    val listState = rememberLazyListState()
    val headerTitleAlpha by remember(state.notes.isEmpty()) {
        derivedStateOf {
            if (state.notes.isEmpty()) {
                1f
            } else if (listState.firstVisibleItemIndex > 0) {
                1f
            } else {
                ((listState.firstVisibleItemScrollOffset - 80f) / 40f).coerceIn(0f, 1f)
            }
        }
    }

    val title = strings.get("collection:collectionScreen.notes", "Notes")
    val subtitle = strings.plural(
        key = "collection:notesScreen.count",
        count = state.notes.size.toLong(),
        params = mapOf("count" to strings.formatNumber(state.notes.size)),
    )

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        CollectionMaxWidthWrapper(modifier = Modifier.fillMaxSize()) {
            LazyColumn(
                state = listState,
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(bottom = bottomChrome + 32.dp),
            ) {
                val addNoteBar: @Composable () -> Unit = {
                    CollectionActionBar(
                        label = strings.get("sheets:verseActions.addNote", "Add Note"),
                        onClick = { showCreateSheet = true },
                        modifier = Modifier.padding(vertical = 8.dp),
                    )
                }

                if (state.notes.isEmpty()) {
                    collectionEmptyItem(key = "notes_empty", header = addNoteBar) {
                        CollectionEmptyState(
                            title = strings.get("collection:collectionScreen.empty.notes", "No notes yet"),
                            subtitle = strings.get(
                                "collection:notesScreen.emptySubtitle",
                                "Add notes to verses to see them here",
                            ),
                            icon = {
                                Icon(
                                    imageVector = BayaanMushafIcons.FileText,
                                    contentDescription = null,
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(48.dp),
                                )
                            },
                        )
                    }
                } else {
                    item(key = "notes_hero") {
                        CollectionHeroHeader(
                            title = title,
                            subtitle = subtitle,
                            topPadding = 24.dp,
                            bottomPadding = 24.dp,
                            titleSizeSp = 22f,
                            subtitleSizeSp = 14f,
                            titleBottomGap = 4.dp,
                            subtitleColor = colors.textSecondary,
                            icon = {
                                Icon(
                                    imageVector = BayaanMushafIcons.FileText,
                                    contentDescription = null,
                                    tint = colors.text,
                                    modifier = Modifier.size(30.dp),
                                )
                            },
                        )
                    }

                    item(key = "notes_add_bar") { addNoteBar() }

                    items(state.notes, key = { it.id }) { note ->
                        val refLabel = formatSavedVerseRef(strings, note)
                        val actions = listOf(
                            CollectionOptionAction(
                                label = strings.get("collection:notesScreen.openVerse", "Open Verse"),
                                vectorIcon = Icons.AutoMirrored.Filled.MenuBook,
                                onClick = {
                                    MushafSearchFlash.offer(note.domainVerseKey, emptyList(), note.verseKey)
                                    if (onOpenSavedVerse != null) {
                                        onOpenSavedVerse(note.domainVerseKey, note.rewayahId, null)
                                    } else {
                                        onOpenVerse(note.domainVerseKey)
                                    }
                                },
                            ),
                            CollectionOptionAction(
                                label = strings.get("collection:notesScreen.editNote", "Edit Note"),
                                vectorIcon = Icons.Filled.Edit,
                                onClick = { editingNote = note },
                            ),
                            CollectionOptionAction(
                                label = strings.get("collection:notesScreen.deleteNote", "Delete Note"),
                                icon = BayaanIcon.Trash,
                                destructive = true,
                                onClick = { deletingNote = note },
                            ),
                        )
                        CollectionVerseCard(
                            surahNumber = note.surahNumber,
                            verseRefLabel = refLabel,
                            rewayahId = note.rewayahId,
                            rewayahShortLabel = note.rewayahShortLabel,
                            arabicPreview = note.arabicPreview,
                            optionsTitle = note.surahName,
                            optionsSubtitle = refLabel,
                            optionsActions = actions,
                            notePreview = note.content,
                            onClick = { editingNote = note },
                            surahGlyphFont = surahGlyphFont,
                        )
                    }
                }
            }
        }

        CollectionTopBar(
            title = title,
            showBack = showBack,
            onBack = onBack,
            titleAlpha = headerTitleAlpha,
            showDivider = state.notes.isNotEmpty(),
            modifier = Modifier.align(Alignment.TopCenter),
        )
    }

    if (showCreateSheet) {
        VerseNoteEditorSheet(
            existingNote = null,
            surahs = state.surahs,
            onDismiss = ::closeEditor,
            onSaveNew = { surah, fromAyah, toAyah, text ->
                saveNote { onCreateNote(surah, fromAyah, toAyah, text) }
            },
            onUpdate = { _, _ -> },
            onDelete = {},
            isSaving = activeSave != null,
            rewayahLabel = state.activeRewayahShortLabel.takeIf { state.activeRewayah != FfiRewayahId.HAFS },
            ayahCountForSurah = ayahCountForSurah.takeIf { state.activeRewayah != FfiRewayahId.HAFS },
        )
    }

    val editing = editingNote
    if (editing != null) {
        VerseNoteEditorSheet(
            existingNote = editing,
            surahs = state.surahs,
            onDismiss = ::closeEditor,
            onSaveNew = { _, _, _, _ -> },
            onUpdate = { noteId, text -> saveNote { onUpdateNote(noteId, text) } },
            onDelete = { noteId ->
                onDeleteNote(noteId)
                closeEditor()
            },
            isSaving = activeSave != null,
            rewayahLabel = editing.rewayahShortLabel.takeIf { editing.rewayahId != FfiRewayahId.HAFS },
        )
    }

    val deleting = deletingNote
    if (deleting != null) {
        CollectionDestructiveDialog(
            title = strings.get("collection:notesScreen.deleteNote", "Delete Note"),
            message = "${deleting.surahName} · ${formatSavedVerseRef(strings, deleting)}",
            confirmLabel = strings.get("common:actions.delete", "Delete"),
            cancelLabel = strings.get("common:actions.cancel", "Cancel"),
            onDismiss = { deletingNote = null },
            onConfirm = { onDeleteNote(deleting.id) },
        )
    }
}
