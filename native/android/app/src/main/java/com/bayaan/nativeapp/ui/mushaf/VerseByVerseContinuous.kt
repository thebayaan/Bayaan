package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListItemInfo
import androidx.compose.foundation.lazy.LazyListLayoutInfo
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlin.math.abs
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.flow.onEach

/**
 * The verse list of the whole mushaf (`ContinuousListView.tsx`). A page that is not loaded is one waiting item,
 * so every page has its place from the start.
 */
internal class ContinuousVerseList(
    entriesByPage: Map<Int, List<VerseByVerseDisplayEntry>>,
    failedPages: Set<Int> = emptySet(),
) {
    val entries: List<VerseByVerseDisplayEntry>
    private val pages: List<Int>
    private val starts = IntArray(TOTAL_MUSHAF_PAGES + 1)
    private val loadedPages = entriesByPage.keys.toSet()
    private val settledPages = loadedPages + failedPages

    init {
        val all = ArrayList<VerseByVerseDisplayEntry>()
        val pageOf = ArrayList<Int>()
        for (page in 1..TOTAL_MUSHAF_PAGES) {
            val onPage = entriesByPage[page] ?: listOf(VerseByVerseDisplayEntry.WaitingPage(page, page in failedPages))
            // The engine gives a verse that crosses a page on both; here it is one row, on the page it starts on.
            val own = onPage.filterNot { it.startsBefore(page) }
            val isPreviousLoaded = page - 1 in entriesByPage
            starts[page] = if (own.size < onPage.size && isPreviousLoaded) all.size - 1 else all.size
            all += own
            repeat(own.size) { pageOf += page }
        }
        entries = all
        pages = pageOf
    }

    fun isLoaded(page: Int): Boolean = page in loadedPages

    /** Nothing more comes for [page] on its own: it is loaded, or could not be read. */
    fun isSettled(page: Int): Boolean = page in settledPages

    /** Index of the row that holds the first word of [page]. */
    fun startOf(page: Int): Int = starts[page.coerceIn(1, TOTAL_MUSHAF_PAGES)].coerceIn(0, entries.lastIndex)

    /** Index of the first item after [page]. */
    fun endOf(page: Int): Int = if (page >= TOTAL_MUSHAF_PAGES) entries.size else pages.indexOfFirst { it > page }

    /** Names an item by its page and verse, never by its index, which changes as pages before it load. */
    fun keyAt(index: Int): String = "${pages[index]}/" + when (val entry = entries[index]) {
        is VerseByVerseDisplayEntry.SurahHeader -> "header_${entry.banner.surahNumber}"
        is VerseByVerseDisplayEntry.VerseRow -> entry.readingVerse.rowKey
        is VerseByVerseDisplayEntry.WaitingPage -> WAITING_KEY
    }

    fun indexOf(key: String): Int? = entries.indices.firstOrNull { keyAt(it) == key }

    private fun VerseByVerseDisplayEntry.startsBefore(page: Int): Boolean =
        this is VerseByVerseDisplayEntry.VerseRow && readingVerse.pageNumber.toInt() < page
}

private const val WAITING_KEY = "waiting"

/** How far a lazy list looks for an item whose index changed, with room to spare. */
private const val NEAR_ITEMS = 50

internal fun pageOfKey(key: Any): Int? = (key as? String)?.substringBefore('/')?.toIntOrNull()

/**
 * The item being read: the first shown whole or over half of the screen, as the React Native list counts it. Items under the top bar are not shown.
 */
internal fun LazyListLayoutInfo.shownVerseItem(): LazyListItemInfo? {
    val height = viewportEndOffset - afterContentPadding
    val shown = visibleItemsInfo.filter { it.offset + it.size > 0 }
    val read = shown.firstOrNull { it.offset >= 0 || minOf(it.offset + it.size, height) * 2 >= height }
    return read ?: shown.firstOrNull()
}

/**
 * Runs a scroll that a finger on the list may refuse or stop. The caller then goes on as if it had been done;
 * only when the caller itself was cancelled does it end.
 */
internal suspend fun scrollUnlessTouched(scroll: suspend () -> Unit) {
    try {
        scroll()
    } catch (_: CancellationException) {
        currentCoroutineContext().ensureActive()
    }
}

/** Moves the continuous list to where a jump goes, holds its place while pages load, and reports its page. */
@Composable
internal fun ContinuousListPlace(
    listState: LazyListState,
    list: ContinuousVerseList,
    /** The page being read, where a list that opens starts. */
    currentPage: Int,
    jumpPage: Int,
    jumpCount: Int,
    /** The jump is the recitation going on to its next page, whose verse the list follows on its own. */
    isRecitedTurn: Boolean,
    searchedRow: Int?,
    /** The verse searched for; a new one is gone to, the same one is not gone to again. */
    searched: Any?,
    askedSurah: Int?,
    onShownPage: (Int) -> Unit,
) {
    val followedJump = remember(listState) { mutableIntStateOf(Int.MIN_VALUE) }
    val followedSearch = remember(listState) { mutableStateOf<Any?>(null) }
    val openedPage = remember(listState) { currentPage }
    // The row a turned screen or a new process comes back to.
    val savedKey = rememberSaveable { mutableStateOf<String?>(null) }
    val reopenedKey = remember(listState) { savedKey.value }
    val isOpening = followedJump.intValue == Int.MIN_VALUE
    val targetPage = if (isOpening) openedPage else jumpPage
    val isTargetSettled = list.isSettled(targetPage)
    // A page can start inside the row of a verse that began on the page before: that row then stands for it.
    val landing = remember(listState) { mutableStateOf<Pair<String, Int>?>(null) }
    LaunchedEffect(listState, jumpCount, isTargetSettled, searched, searchedRow != null) {
        if (searched == null) followedSearch.value = null
        if (searchedRow != null && searched != followedSearch.value) {
            scrollUnlessTouched { listState.scrollToItem(searchedRow) }
            followedSearch.value = searched
            followedJump.intValue = jumpCount
            return@LaunchedEffect
        }
        if (followedJump.intValue == jumpCount) return@LaunchedEffect
        if (isOpening || !isRecitedTurn || !isTargetSettled) {
            val reopenedRow = if (isOpening && reopenedKey != null) list.indexOf(reopenedKey) else null
            val surahRow = list.entries.surahHeaderIndexOf(askedSurah)
            val row = reopenedRow ?: surahRow ?: list.startOf(targetPage)
            landing.value = list.keyAt(row) to targetPage
            scrollUnlessTouched { listState.scrollToItem(row) }
        }
        // Only now may the list say which page it shows: before, it still shows the one the jump left.
        if (isTargetSettled) followedJump.intValue = jumpCount
    }

    // What is on screen stays there while the pages around it load, or all of them again.
    val shownList = remember(listState) { mutableStateOf(list) }
    SideEffect {
        if (shownList.value === list) return@SideEffect
        shownList.value = list
        val info = listState.layoutInfo
        val shown = info.shownVerseItem() ?: return@SideEffect
        // The list itself keeps its first item, also one under the top bar, when it finds it near its old index.
        val own = info.visibleItemsInfo.first()
        if (list.indexOf(own.key as String)?.let { abs(it - own.index) <= NEAR_ITEMS } == true) return@SideEffect
        val visible = info.visibleItemsInfo.filter { it.offset + it.size > 0 }
        val waiting = visible.firstOrNull { item ->
            pageOfKey(item.key)?.let { item.key == "$it/$WAITING_KEY" && list.isLoaded(it) } == true
        }
        // Scrolled up into a page while it was loading: the reader goes on from its end.
        val isComingUp = waiting != null && waiting.offset < 0 && listState.lastScrolledBackward
        val kept = (listOf(shown) + visible).firstOrNull { list.indexOf(it.key as String) != null }
        if (kept != null && (waiting == null || isComingUp)) {
            listState.requestScrollToItem(list.indexOf(kept.key as String) ?: return@SideEffect, -kept.offset)
        } else if (waiting != null && isComingUp) {
            listState.requestScrollToItem(list.endOf(pageOfKey(waiting.key) ?: return@SideEffect), -(waiting.offset + waiting.size))
        } else {
            listState.requestScrollToItem(list.startOf(pageOfKey((waiting ?: shown).key) ?: return@SideEffect))
        }
    }

    val report = rememberUpdatedState(onShownPage)
    val latestJump = rememberUpdatedState(jumpCount)
    LaunchedEffect(listState) {
        snapshotFlow { (listState.layoutInfo.shownVerseItem()?.key as? String).takeIf { followedJump.intValue == latestJump.value } }
            .filterNotNull()
            .onEach { savedKey.value = it }
            .mapNotNull { key -> landing.value?.takeIf { it.first == key }?.second ?: pageOfKey(key) }
            .distinctUntilChanged()
            .collect { report.value(it) }
    }
}

internal fun verseListFailedTitle(strings: BayaanStrings, rewayah: RewayahId): String {
    val label = strings.rewayahShortName(rewayah)
    return strings.format("reader:verseUnits.loadFailed", mapOf("rewayah" to label), fallback = "Couldn't load the $label verses.")
}

/** A screen's height for a page of the continuous list that is still loading, or could not be read. */
@Composable
internal fun VerseListWaitingPage(
    hasFailed: Boolean,
    rewayah: RewayahId,
    themeSpec: ReadingThemeSpec,
    onRetry: () -> Unit,
    modifier: Modifier = Modifier,
) {
    if (hasFailed) {
        MushafLoadFailedNotice(
            title = verseListFailedTitle(LocalBayaanStrings.current, rewayah),
            body = null,
            themeSpec = themeSpec,
            onRetry = onRetry,
            modifier = modifier,
        )
    } else {
        Box(modifier = modifier, contentAlignment = Alignment.Center) {
            CircularProgressIndicator(
                modifier = Modifier.size(28.dp),
                strokeWidth = 2.5.dp,
                color = themeSpec.text.copy(alpha = 0.45f),
            )
        }
    }
}
