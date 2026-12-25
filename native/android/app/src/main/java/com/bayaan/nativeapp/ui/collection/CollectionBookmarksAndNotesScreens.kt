package com.bayaan.nativeapp.ui.collection

import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.mushaf.MushafSearchFlash
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

enum class BookmarksSectionTab {
    BOOKMARKS,
    HIGHLIGHTS,
}

/**
 * Flat Bookmarks & 5-Color Highlights screen backed strictly by Rust `BayaanEngine`.
 * - Strictly ZERO bookmark folders (exact `origin/develop/app/(tabs)/(c.collection)/bookmarks.tsx` parity).
 * - Includes integrated 5-color Highlights filterable list backed by `listAnnotatedHighlights()` & `verseHighlightPalette()`.
 */
@Composable
fun BookmarksScreen(
    state: CollectionUiState,
    showBack: Boolean,
    onBack: () -> Unit,
    onOpenVerse: (VerseKey) -> Unit,
    onOpenPage: (Int) -> Unit,
    onRemoveBookmark: (anchor: String) -> Unit,
    onChangeHighlightColor: (highlight: ResolvedHighlight, newColor: FfiHighlightColor) -> Unit,
    onRemoveHighlight: (anchor: String) -> Unit,
    initialTab: BookmarksSectionTab = BookmarksSectionTab.BOOKMARKS,
    modifier: Modifier = Modifier,
    onOpenSavedVerse: ((VerseKey, FfiRewayahId?, Int?) -> Unit)? = null,
) {
    @Suppress("UNUSED_VARIABLE")
    val unusedOpenPageCompat = onOpenPage

    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val surahGlyphFont = rememberSurahNamesGlyphFontFamily()

    val activeTab = initialTab
    var selectedColorFilter by rememberSaveable { mutableStateOf<FfiHighlightColor?>(null) }
    var editingHighlight by remember { mutableStateOf<ResolvedHighlight?>(null) }

    val openSavedVerse: (String, VerseKey, FfiRewayahId, Int?) -> Unit = { anchor, verseKey, rewayahId, pageNumber ->
        // The reader flashes the saved part of a verse that this rewayah divides.
        MushafSearchFlash.offer(verseKey, emptyList(), anchor)
        if (onOpenSavedVerse != null) {
            onOpenSavedVerse(verseKey, rewayahId, pageNumber)
        } else {
            onOpenVerse(verseKey)
        }
    }

    val listState = rememberLazyListState()
    val isEmptyActive = when (activeTab) {
        BookmarksSectionTab.BOOKMARKS -> state.bookmarks.isEmpty()
        BookmarksSectionTab.HIGHLIGHTS -> state.highlights.isEmpty()
    }
    val headerTitleAlpha by remember(isEmptyActive) {
        derivedStateOf {
            if (isEmptyActive) {
                1f
            } else if (listState.firstVisibleItemIndex > 0) {
                1f
            } else {
                ((listState.firstVisibleItemScrollOffset - 80f) / 40f).coerceIn(0f, 1f)
            }
        }
    }

    val filteredHighlights = remember(state.highlights, selectedColorFilter) {
        val filter = selectedColorFilter
        if (filter == null) state.highlights else state.highlights.filter { it.color == filter }
    }

    val topTitle = when (activeTab) {
        BookmarksSectionTab.BOOKMARKS -> strings.get("common:terms.bookmarks", "Bookmarks")
        BookmarksSectionTab.HIGHLIGHTS -> strings.get("sheets:verseActions.highlight", "Highlight")
    }

    val heroSubtitle = when (activeTab) {
        BookmarksSectionTab.BOOKMARKS -> strings.plural(
            key = "collection:bookmarksScreen.count",
            count = state.bookmarks.size.toLong(),
            params = mapOf("count" to strings.formatNumber(state.bookmarks.size)),
        )
        BookmarksSectionTab.HIGHLIGHTS -> strings.plural(
            key = "collection:collectionScreen.itemsCount",
            count = filteredHighlights.size.toLong(),
            params = mapOf("count" to strings.formatNumber(filteredHighlights.size)),
        )
    }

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
                if (!isEmptyActive) {
                    item(key = "bookmarks_hero") {
                        CollectionHeroHeader(
                            title = topTitle,
                            subtitle = heroSubtitle,
                            topPadding = 24.dp,
                            bottomPadding = 24.dp,
                            titleSizeSp = 22f,
                            subtitleSizeSp = 14f,
                            titleBottomGap = 4.dp,
                            subtitleColor = colors.textSecondary,
                            icon = {
                                when (activeTab) {
                                    BookmarksSectionTab.BOOKMARKS -> Icon(
                                        imageVector = BayaanMushafIcons.BookmarkOutline,
                                        contentDescription = null,
                                        tint = colors.text,
                                        modifier = Modifier.size(30.dp),
                                    )
                                    BookmarksSectionTab.HIGHLIGHTS -> BayaanIconImage(
                                        icon = BayaanIcon.Highlight,
                                        contentDescription = null,
                                        tint = colors.text,
                                        modifier = Modifier.size(30.dp),
                                    )
                                }
                            },
                        )
                    }
                }

                when (activeTab) {
                    BookmarksSectionTab.BOOKMARKS -> {
                        if (state.bookmarks.isEmpty()) {
                            collectionEmptyItem(key = "bookmarks_empty") {
                                CollectionEmptyState(
                                    title = strings.get(
                                        "collection:collectionScreen.empty.bookmarks",
                                        "No bookmarks yet",
                                    ),
                                    subtitle = strings.get(
                                        "collection:bookmarksScreen.emptySubtitle",
                                        "Bookmark verses to see them here",
                                    ),
                                    icon = {
                                        Icon(
                                            imageVector = BayaanMushafIcons.BookmarkOutline,
                                            contentDescription = null,
                                            tint = colors.textSecondary,
                                            modifier = Modifier.size(48.dp),
                                        )
                                    },
                                )
                            }
                        } else {
                            items(state.bookmarks, key = { it.id }) { bm ->
                                val ref = formatSavedVerseRef(strings, bm)
                                val actions = listOf(
                                    CollectionOptionAction(
                                        label = strings.get("collection:notesScreen.openVerse", "Open Verse"),
                                        vectorIcon = Icons.AutoMirrored.Filled.MenuBook,
                                        onClick = {
                                            openSavedVerse(bm.verseKey, bm.domainVerseKey, bm.rewayahId, bm.pageNumber)
                                        },
                                    ),
                                    CollectionOptionAction(
                                        label = strings.get(
                                            "collection:bookmarksScreen.removeBookmark",
                                            "Remove Bookmark",
                                        ),
                                        icon = BayaanIcon.Trash,
                                        destructive = true,
                                        onClick = { onRemoveBookmark(bm.verseKey) },
                                    ),
                                )
                                CollectionVerseCard(
                                    surahNumber = bm.surahNumber,
                                    verseRefLabel = ref,
                                    rewayahId = bm.rewayahId,
                                    rewayahShortLabel = bm.rewayahShortLabel,
                                    arabicPreview = bm.arabicPreview,
                                    optionsTitle = bm.surahName,
                                    optionsSubtitle = ref,
                                    optionsActions = actions,
                                    onClick = {
                                        openSavedVerse(bm.verseKey, bm.domainVerseKey, bm.rewayahId, bm.pageNumber)
                                    },
                                    surahGlyphFont = surahGlyphFont,
                                )
                            }
                        }
                    }

                    BookmarksSectionTab.HIGHLIGHTS -> {
                        val emptyHighlights: @Composable () -> Unit = {
                            CollectionEmptyState(
                                title = strings.get("common:status.empty", "Nothing here yet"),
                                subtitle = strings.get("sheets:highlight.chooseColor", "CHOOSE COLOR"),
                                icon = {
                                    BayaanIconImage(
                                        icon = BayaanIcon.Highlight,
                                        contentDescription = null,
                                        tint = colors.textSecondary,
                                        modifier = Modifier.size(48.dp),
                                    )
                                },
                            )
                        }

                        if (!isEmptyActive) {
                            item(key = "highlights_filter_bar") {
                                HighlightColorFilterRow(
                                    palette = state.highlightPalette,
                                    selected = selectedColorFilter,
                                    onSelect = { selectedColorFilter = it },
                                )
                            }
                        }

                        if (isEmptyActive) {
                            collectionEmptyItem(key = "highlights_empty", content = emptyHighlights)
                        } else if (filteredHighlights.isEmpty()) {
                            item(key = "highlights_no_match") { emptyHighlights() }
                        } else {
                            items(filteredHighlights, key = { it.id }) { hl ->
                                val ref = formatSavedVerseRef(strings, hl)
                                val washColor = Color(hl.colorArgb)
                                val actions = listOf(
                                    CollectionOptionAction(
                                        label = strings.get("collection:notesScreen.openVerse", "Open Verse"),
                                        vectorIcon = Icons.AutoMirrored.Filled.MenuBook,
                                        onClick = {
                                            openSavedVerse(hl.verseKey, hl.domainVerseKey, hl.rewayahId, hl.pageNumber)
                                        },
                                    ),
                                    CollectionOptionAction(
                                        label = strings.get("sheets:highlight.title", "Highlight Color"),
                                        icon = BayaanIcon.Highlight,
                                        onClick = { editingHighlight = hl },
                                    ),
                                    CollectionOptionAction(
                                        label = strings.get("sheets:highlight.remove", "Remove Highlight"),
                                        icon = BayaanIcon.Trash,
                                        destructive = true,
                                        onClick = { onRemoveHighlight(hl.verseKey) },
                                    ),
                                )
                                CollectionVerseCard(
                                    surahNumber = hl.surahNumber,
                                    verseRefLabel = ref,
                                    rewayahId = hl.rewayahId,
                                    rewayahShortLabel = hl.rewayahShortLabel,
                                    arabicPreview = hl.arabicPreview,
                                    optionsTitle = hl.surahName,
                                    optionsSubtitle = ref,
                                    optionsActions = actions,
                                    highlightWashColor = washColor,
                                    onClick = {
                                        openSavedVerse(hl.verseKey, hl.domainVerseKey, hl.rewayahId, hl.pageNumber)
                                    },
                                    surahGlyphFont = surahGlyphFont,
                                )
                            }
                        }
                    }
                }
            }
        }

        CollectionTopBar(
            title = topTitle,
            showBack = showBack,
            onBack = onBack,
            titleAlpha = headerTitleAlpha,
            showDivider = !isEmptyActive,
            modifier = Modifier.align(Alignment.TopCenter),
        )
    }

    val editing = editingHighlight
    if (editing != null) {
        HighlightColorPickerSheet(
            highlight = editing,
            palette = state.highlightPalette,
            onDismiss = { editingHighlight = null },
            onSelectColor = { newColor ->
                onChangeHighlightColor(editing, newColor)
                editingHighlight = null
            },
            onRemove = {
                onRemoveHighlight(editing.verseKey)
                editingHighlight = null
            },
        )
    }
}

/** 5-color Highlights filter chip bar (`All` + exact 5 Rust palette colors). */
@Composable
private fun HighlightColorFilterRow(
    palette: List<HighlightColorChoice>,
    selected: FfiHighlightColor?,
    onSelect: (FfiHighlightColor?) -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current

    LazyRow(
        modifier = Modifier.fillMaxWidth(),
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        item(key = "hl_filter_all") {
            val isAll = selected == null
            val shape = CircleShape
            Box(
                modifier = Modifier
                    .height(34.dp)
                    .clip(shape)
                    .background(if (isAll) colors.text else colors.text(0.06f), shape)
                    .clickable(role = Role.Button) { onSelect(null) }
                    .padding(horizontal = 14.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = strings.get("home:browse.allChip", "All"),
                    style = Bayaan.type.style(12.5f, FontWeight.SemiBold),
                    color = if (isAll) colors.background else colors.text,
                )
            }
        }

        items(palette, key = { it.id }) { choice ->
            val isSelected = selected == choice.color
            val swatchColor = parseHexColor(choice.rgbHex, Color(choice.tintArgb))
            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .background(swatchColor, CircleShape)
                    .border(
                        width = if (isSelected) 2.5.dp else 1.dp,
                        color = if (isSelected) colors.text else colors.text(0.18f),
                        shape = CircleShape,
                    )
                    .semantics { contentDescription = choice.id }
                    .clickable(role = Role.Button) {
                        onSelect(if (isSelected) null else choice.color)
                    },
                contentAlignment = Alignment.Center,
            ) {
                if (isSelected) {
                    BayaanIconImage(
                        icon = BayaanIcon.Check,
                        contentDescription = null,
                        tint = Color(0xFF111827),
                        modifier = Modifier.size(16.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun HighlightColorPickerSheet(
    highlight: ResolvedHighlight,
    palette: List<HighlightColorChoice>,
    onDismiss: () -> Unit,
    onSelectColor: (FfiHighlightColor) -> Unit,
    onRemove: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val ref = formatSavedVerseRef(strings, highlight)

    CollectionAdaptiveSheet(
        onDismiss = onDismiss,
        title = strings.get("sheets:highlight.title", "Highlight Color"),
        subtitle = "${highlight.surahName} · $ref",
    ) {
        Text(
            text = strings.get("sheets:highlight.chooseColor", "CHOOSE COLOR"),
            style = Bayaan.type.style(11f, FontWeight.SemiBold),
            color = colors.textSecondary,
            modifier = Modifier.padding(bottom = 12.dp),
        )

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceEvenly,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            palette.forEach { choice ->
                val isSelected = choice.color == highlight.color
                val swatch = parseHexColor(choice.rgbHex, Color(choice.tintArgb))
                Box(
                    modifier = Modifier
                        .size(44.dp)
                        .clip(CircleShape)
                        .background(swatch, CircleShape)
                        .border(
                            width = if (isSelected) 2.5.dp else 1.dp,
                            color = if (isSelected) colors.text else colors.text(0.18f),
                            shape = CircleShape,
                        )
                        .clickable(role = Role.Button) { onSelectColor(choice.color) },
                    contentAlignment = Alignment.Center,
                ) {
                    if (isSelected) {
                        BayaanIconImage(
                            icon = BayaanIcon.Check,
                            contentDescription = null,
                            tint = Color(0xFF111827),
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }
            }
        }

        Spacer(Modifier.height(18.dp))

        CollectionOptionsCard(
            actions = listOf(
                CollectionOptionAction(
                    label = strings.get("sheets:highlight.remove", "Remove Highlight"),
                    icon = BayaanIcon.Trash,
                    destructive = true,
                    onClick = onRemove,
                ),
            ),
            onActionExecuted = onDismiss,
        )
    }
}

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

/**
 * Multi-verse note create/edit sheet supporting single verses (`2:255`) and verse ranges (`2:255-257`).
 * [ayahCountForSurah] gives the verse count of a surah in the rewayah named by [rewayahLabel]. Without
 * it, or when it returns null, the Hafs counts of [surahs] are used.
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

            if (existingNote != null && existingNote.arabicPreview.isNotBlank()) {
                CollectionArabicPreview(
                    text = existingNote.arabicPreview,
                    font = rememberCollectionPreviewFont(existingNote.rewayahId),
                    modifier = Modifier
                        .clip(RoundedCornerShape(12.dp))
                        .background(colors.text(0.04f))
                        .padding(16.dp),
                )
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

internal fun formatSingleVerseRef(strings: BayaanStrings, surah: Int, ayah: Int): String =
    strings.format(
        key = "common:labels.verseKey",
        params = mapOf(
            "surah" to strings.formatNumber(surah),
            "ayah" to strings.formatNumber(ayah),
        ),
        fallback = "${strings.formatNumber(surah)}:${strings.formatNumber(ayah)}",
    )

internal fun formatMultiVerseRef(strings: BayaanStrings, note: SavedVerse): String {
    if (note.savedKeys.size <= 1) {
        return formatSingleVerseRef(strings, note.surahNumber, note.ayahNumber)
    }
    val parsedAyahs = note.savedKeys.mapNotNull { key ->
        val segs = key.split(':')
        val s = segs.getOrNull(0)?.toIntOrNull()
        val a = segs.getOrNull(1)?.toIntOrNull()
        if (s != null && a != null) s to a else null
    }
    if (parsedAyahs.size <= 1) {
        return formatSingleVerseRef(strings, note.surahNumber, note.ayahNumber)
    }
    val first = parsedAyahs.first()
    val last = parsedAyahs.last()
    return if (first.first == last.first) {
        "${strings.formatNumber(first.first)}:${strings.formatNumber(first.second)}–${strings.formatNumber(last.second)}"
    } else {
        "${formatSingleVerseRef(strings, first.first, first.second)}–${formatSingleVerseRef(strings, last.first, last.second)}"
    }
}
