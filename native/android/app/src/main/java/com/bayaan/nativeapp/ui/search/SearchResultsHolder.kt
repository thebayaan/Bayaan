package com.bayaan.nativeapp.ui.search

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel

/**
 * The last search answer and the reader's place in it. Scoped to the navigation entry, so opening a
 * result, rotating or switching tab does not lose it. RN's `SearchView.tsx` stays mounted instead.
 */
internal class SearchResultsHolder : ViewModel() {
    var payload by mutableStateOf<UniversalSearchPayload?>(null)
        private set
    var searchedQuery by mutableStateOf("")
        private set
    var searchError by mutableStateOf(false)
        private set

    /** Whether the bundled assets were ready when [payload] was searched. */
    var searchedWhileHydrated by mutableStateOf(false)
        private set

    var visibleQuranCount by mutableIntStateOf(QURAN_SEARCH_PAGE_SIZE)
        private set
    var selectedLemmaId by mutableStateOf<Int?>(null)
        private set
    var lemmaFilteredHits by mutableStateOf<List<SearchVerseHit>?>(null)

    var snippets by mutableStateOf<Map<SnippetKey, SearchHydratedVerseData>>(emptyMap())
        private set
    private var snippetsWhileHydrated = false

    /** The Explore tiles, kept so the grid has them on its first frame when it is shown again. */
    var systemPlaylists by mutableStateOf<List<SearchSystemPlaylistTile>>(emptyList())
        private set

    /** True after the first load, also an empty one: Explore is composed only then. */
    var playlistsLoaded by mutableStateOf(false)
        private set

    fun storePlaylists(loaded: List<SearchSystemPlaylistTile>) {
        if (loaded.isNotEmpty()) systemPlaylists = loaded
        playlistsLoaded = true
    }

    /** The query the phone list was last scrolled to the top for; another query's answer forgets it. */
    var scrolledQuery by mutableStateOf<String?>(null)

    /** True when [query] needs no new search: a failed answer, or one from before hydration, does. */
    fun hasAnswerFor(query: String, isHydrated: Boolean): Boolean {
        val current = payload ?: return false
        return searchedQuery == query &&
            searchedWhileHydrated == isHydrated &&
            !searchError &&
            !current.quranFailed
    }

    /** Paging, the lemma and the filtered hits belong to a query, so only another query resets them. */
    fun store(result: UniversalSearchPayload, query: String, isHydrated: Boolean, failed: Boolean = false) {
        if (payload == null || searchedQuery != query) {
            visibleQuranCount = QURAN_SEARCH_PAGE_SIZE
            selectedLemmaId = null
            lemmaFilteredHits = null
            // Also when the list was away for that query (no results), so it cannot keep its offset.
            scrolledQuery = null
            if (snippets.isNotEmpty()) {
                val kept = result.verseHits().mapTo(HashSet()) { it.snippetKey() }
                snippets = snippets.filterKeys { it in kept }
            }
        }
        payload = result
        searchedQuery = query
        searchedWhileHydrated = isHydrated
        searchError = failed
    }

    fun clear() {
        payload = null
        searchedQuery = ""
        searchError = false
        visibleQuranCount = QURAN_SEARCH_PAGE_SIZE
        selectedLemmaId = null
        lemmaFilteredHits = null
        snippets = emptyMap()
        scrolledQuery = null
    }

    fun selectLemma(lemmaId: Int?) {
        selectedLemmaId = lemmaId
        visibleQuranCount = QURAN_SEARCH_PAGE_SIZE
    }

    fun showMoreVerses() {
        visibleQuranCount += QURAN_SEARCH_PAGE_SIZE
    }

    /** Snippets made before hydration lack the Mushaf words, so they count as missing after it. */
    fun hitsMissingSnippets(hits: List<SearchVerseHit>, isHydrated: Boolean): List<SearchVerseHit> =
        if (snippetsWhileHydrated == isHydrated) hits.filter { it.snippetKey() !in snippets } else hits

    fun addSnippets(loaded: Map<SnippetKey, SearchHydratedVerseData>, isHydrated: Boolean) {
        snippets = if (snippetsWhileHydrated == isHydrated) snippets + loaded else loaded
        snippetsWhileHydrated = isHydrated
    }
}

/**
 * The chosen lemma when it is one of this root's (`quranResultRows.ts:80-95`): a chip of the last root
 * tapped while the next one searches chooses nothing instead of filtering the new root to no ayahs.
 */
internal fun effectiveLemmaId(selected: Int?, root: SearchRootResult?): Int? =
    selected?.takeIf { id -> root?.lemmas?.any { it.id == id } == true }
