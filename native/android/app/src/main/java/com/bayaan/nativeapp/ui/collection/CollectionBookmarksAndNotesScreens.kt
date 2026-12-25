package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.mushaf.MushafSearchFlash
import com.bayaan.nativeapp.ui.theme.Bayaan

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
