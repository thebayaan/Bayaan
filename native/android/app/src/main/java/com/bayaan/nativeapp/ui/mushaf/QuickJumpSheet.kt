package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.runtime.Composable
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec

/**
 * Quick Jump & Mushaf Search entrypoint delegating directly to [MushafSearchView]
 * (fullscreen overlay on phone; 560dp × 760dp dialog on tablet; strictly 604 pages).
 */
@Composable
fun QuickJumpSheet(
    currentPage: Int,
    script: MushafScript,
    bookmarks: List<Bookmark>,
    repository: BayaanRepository,
    themeSpec: ReadingThemeSpec,
    isTablet: Boolean,
    onJumpToPage: (Int) -> Unit,
    onJumpToSurah: (Int) -> Unit,
    onJumpToVerse: (VerseKey) -> Unit,
    onJumpToJuz: (Int) -> Unit,
    onDismiss: () -> Unit,
    autoFocusSearch: Boolean = false,
    rewayah: RewayahId? = null,
    onOpenVerse: ((MushafVerseTarget) -> Unit)? = null,
) {
    MushafSearchView(
        currentPage = currentPage,
        script = script,
        bookmarks = bookmarks,
        repository = repository,
        themeSpec = themeSpec,
        isTablet = isTablet,
        onJumpToPage = onJumpToPage,
        onJumpToSurah = onJumpToSurah,
        onJumpToVerse = onJumpToVerse,
        onJumpToJuz = onJumpToJuz,
        onDismiss = onDismiss,
        autoFocusSearch = autoFocusSearch,
        rewayah = rewayah,
        onOpenVerse = onOpenVerse,
    )
}
