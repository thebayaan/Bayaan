package com.bayaan.nativeapp.ui.mushaf

import androidx.lifecycle.viewModelScope
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.toAppModel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

/** A page on screen this long counts as read (`components/mushaf/main.tsx`). */
internal const val PAGE_READ_MS = 15_000L

/** The pages of one visit to the reader, for `mushaf_session_ended`. */
internal class MushafReadingSession(
    private val analytics: () -> BayaanAnalyticsEvents?,
    /** Told of each page read, with or without analytics: the reading reminder counts it. */
    private val onRead: () -> Unit = {},
) {
    private val startedAt = System.currentTimeMillis()
    private var pagesOpened = 0
    private var pagesRead = 0

    fun onPageOpened(page: Int, surah: Int) {
        pagesOpened++
        analytics()?.mushafPageOpened(page, surah, RustQuranMetadata.juzForPage(page))
    }

    fun onPageRead(page: Int, surah: Int) {
        pagesRead++
        analytics()?.mushafPageRead(page, PAGE_READ_MS, surah)
        onRead()
    }

    fun end() {
        analytics()?.mushafSessionEnded(pagesOpened, pagesRead, System.currentTimeMillis() - startedAt)
    }
}

/** Reports each page that comes on screen, and once more when it stayed long enough to be read. */
internal fun MushafViewModel.observeReadPages() {
    viewModelScope.launch {
        uiState.map { it.currentPage }.distinctUntilChanged().collectLatest { page ->
            val surah = orNull { repository.getPageBounds(uiState.value.script, page) }
                ?.firstVerse?.toAppModel()?.surah ?: 1
            readingSession.onPageOpened(page, surah)
            delay(PAGE_READ_MS)
            readingSession.onPageRead(page, surah)
        }
    }
}
