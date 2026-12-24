package com.bayaan.nativeapp.core

import android.util.Log
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAnnotatedHighlight
import com.bayaan.core.ffi.FfiAnnotationBatchChanges
import com.bayaan.core.ffi.FfiFlatBookmark
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.ffi.FfiMultiVerseNote
import com.bayaan.core.ffi.FfiMushafSessionState
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.ffi.FfiReadingAidsSettings
import com.bayaan.core.ffi.FfiReadingProgress
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.VerseHighlight as FfiVerseHighlight
import com.bayaan.core.models.VerseNote as FfiVerseNote
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseNote

/** [NativeUserDataStore] over the Rust engine's WAL-mode `UserDb`. */
internal class UniFfiUserDataStore(
    private val engine: BayaanEngine,
) : NativeUserDataStore {

    // The plain note and highlight records leave out the rewayah and the verse-unit keys.
    private fun List<FfiVerseNote>.withStoredKeys(): List<VerseNote> {
        if (isEmpty()) return emptyList()
        val stored = engine.listMultiVerseNotes().associateBy { it.id }
        return map { it.toAppModel(stored[it.id]) }
    }

    private fun List<FfiVerseHighlight>.withStoredAnchors(): List<VerseHighlight> {
        if (isEmpty()) return emptyList()
        val stored = engine.listAnnotatedHighlights().associateBy { it.id }
        return map { it.toAppModel(stored[it.id]) }
    }

    override fun listBookmarks(): List<Bookmark> =
        runCatching { engine.listFlatBookmarks().map { it.toAppModel() } }
            .onFailure { err -> Log.w(TAG, "UserDb listBookmarks failed", err) }
            .getOrDefault(emptyList())

    override fun hasBookmark(anchor: String): Boolean =
        runCatching { engine.listFlatBookmarks().any { it.verseKey == anchor } }
            .onFailure { err -> Log.w(TAG, "UserDb hasBookmark failed for $anchor", err) }
            .getOrDefault(false)

    override fun addBookmark(bookmark: Bookmark, rewayah: RewayahId, anchor: String?): Boolean =
        runCatching {
            engine.addFlatBookmark(
                FfiFlatBookmark(
                    id = bookmark.id,
                    verseKey = anchor ?: bookmark.verseKey.asKeyString(),
                    surahNumber = bookmark.verseKey.surah.toUShort(),
                    ayahNumber = bookmark.verseKey.ayah.toUShort(),
                    pageNumber = bookmark.pageNumber?.coerceIn(1, TOTAL_MUSHAF_PAGES)?.toUShort(),
                    label = bookmark.label,
                    rewayahId = rewayah.toFfi(),
                    createdAtMs = bookmark.createdAtMs,
                    updatedAtMs = bookmark.updatedAtMs,
                ),
            )
        }.onFailure { err ->
            Log.w(TAG, "UserDb addBookmark failed for ${bookmark.verseKey}", err)
        }.getOrDefault(false)

    override fun removeBookmark(verseKey: VerseKey, anchor: String?): Boolean =
        runCatching {
            val anchors = engine.listFlatBookmarks()
                .filter {
                    it.surahNumber.toInt() == verseKey.surah && it.ayahNumber.toInt() == verseKey.ayah
                }
                .map { it.verseKey }
                .filter { anchor == null || it == anchor }
            if (anchors.isEmpty()) return@runCatching false
            engine.applyAnnotationChanges(
                FfiAnnotationBatchChanges(
                    removeBookmarks = anchors,
                    addBookmarks = emptyList(),
                    removeHighlights = emptyList(),
                    upsertHighlights = emptyList(),
                ),
                System.currentTimeMillis(),
            )
            true
        }
            .onFailure { err -> Log.w(TAG, "UserDb removeBookmark failed for $verseKey", err) }
            .getOrDefault(false)

    override fun listNotes(): List<VerseNote> =
        runCatching { engine.listNotes().withStoredKeys() }
            .onFailure { err -> Log.w(TAG, "UserDb listNotes failed", err) }
            .getOrDefault(emptyList())

    override fun addNote(
        note: VerseNote,
        verseKeys: List<VerseKey>,
        rewayah: RewayahId,
        anchors: List<String>?,
    ): Boolean =
        runCatching {
            val keys = anchors?.takeIf { it.isNotEmpty() } ?: verseKeys.map { it.asKeyString() }
            engine.addMultiVerseNote(
                FfiMultiVerseNote(
                    id = note.id,
                    verseKey = keys.firstOrNull() ?: note.verseKey.asKeyString(),
                    surahNumber = note.verseKey.surah.toUShort(),
                    ayahNumber = note.verseKey.ayah.toUShort(),
                    content = note.body,
                    verseKeys = keys.takeIf { it.size > 1 }.orEmpty(),
                    tags = note.tags,
                    rewayahId = rewayah.toFfi(),
                    createdAtMs = note.createdAtMs,
                    updatedAtMs = note.updatedAtMs,
                ),
            )
            true
        }.onFailure { err ->
            Log.w(TAG, "UserDb addNote failed for ${note.id}", err)
        }.getOrDefault(false)

    override fun updateNote(id: String, body: String, updatedAtMs: Long): Boolean =
        runCatching { engine.updateNoteContent(id, body, updatedAtMs) }
            .onFailure { err -> Log.w(TAG, "UserDb updateNote failed for $id", err) }
            .getOrDefault(false)

    override fun getNote(id: String): VerseNote? =
        runCatching { engine.getNote(id)?.toAppModel(engine.getMultiVerseNote(id)) }
            .onFailure { err -> Log.w(TAG, "UserDb getNote failed for $id", err) }
            .getOrNull()

    override fun notesForVerse(verseKey: VerseKey): List<VerseNote> =
        runCatching { engine.notesForVerse(verseKey.toFfi()).withStoredKeys() }
            .onFailure { err -> Log.w(TAG, "UserDb notesForVerse failed for $verseKey", err) }
            .getOrDefault(emptyList())

    override fun deleteNote(id: String): Boolean =
        runCatching { engine.deleteNote(id) }
            .onFailure { err -> Log.w(TAG, "UserDb deleteNote failed for $id", err) }
            .getOrDefault(false)

    override fun listAllHighlights(): List<VerseHighlight> = runCatching {
        FfiHighlightColor.entries.flatMap { color -> engine.highlightsByColor(color) }
            .distinctBy { it.id }
            .withStoredAnchors()
    }.onFailure { err ->
        Log.w(TAG, "UserDb listAllHighlights failed", err)
    }.getOrDefault(emptyList())

    override fun upsertHighlight(
        highlight: VerseHighlight,
        rewayah: RewayahId,
        anchor: String?,
    ): VerseHighlight? =
        runCatching {
            val color = highlight.colorHex.toFfiHighlightColorOrNull()
            if (color == null || highlight.wordFrom != null || highlight.wordTo != null) {
                engine.upsertHighlight(highlight.toFfi(), null)
                // This table write stores neither.
                return@runCatching highlight.copy(
                    rewayah = RewayahId.HAFS,
                    anchor = highlight.verseKey.asKeyString(),
                )
            }
            val saved = engine.upsertAnnotatedHighlight(
                FfiAnnotatedHighlight(
                    id = highlight.id,
                    verseKey = anchor ?: highlight.verseKey.asKeyString(),
                    surahNumber = highlight.verseKey.surah.toUShort(),
                    ayahNumber = highlight.verseKey.ayah.toUShort(),
                    color = color,
                    pageNumber = null,
                    rewayahId = rewayah.toFfi(),
                    createdAtMs = highlight.createdAtMs,
                    updatedAtMs = highlight.updatedAtMs,
                ),
            )
            // Earlier versions could store a second highlight for one anchor. With no anchor the
            // whole Hafs verse takes the colour, so those on a part of it (`S:A:W`) go too; an anchor
            // names one verse unit, and the other units keep theirs.
            val verse = highlight.verseKey.toFfi()
            engine.highlightsForSurah(verse.surah)
                .filter {
                    it.verseKey == verse && it.id != saved.id && it.wordFrom == null && it.wordTo == null
                }
                .withStoredAnchors()
                .filter { anchor == null || it.anchor == saved.verseKey }
                .forEach { engine.deleteHighlight(it.id) }
            highlight.copy(
                id = saved.id,
                createdAtMs = saved.createdAtMs,
                updatedAtMs = saved.updatedAtMs,
                rewayah = saved.rewayahId.toAppModel(),
                anchor = saved.verseKey,
            )
        }.onFailure { err ->
            Log.w(TAG, "UserDb upsertHighlight failed for ${highlight.id}", err)
        }.getOrNull()

    override fun highlightsForSurah(surah: Int): List<VerseHighlight> =
        runCatching {
            engine.highlightsForSurah(surah.coerceIn(1, TOTAL_SURAHS).toUShort()).withStoredAnchors()
        }.onFailure { err ->
            Log.w(TAG, "UserDb highlightsForSurah failed for surah=$surah", err)
        }.getOrDefault(emptyList())

    override fun deleteHighlight(id: String): Boolean =
        runCatching { engine.deleteHighlight(id) }
            .onFailure { err -> Log.w(TAG, "UserDb deleteHighlight failed for $id", err) }
            .getOrDefault(false)

    override fun saveLastReadPage(pageNumber: Int, rewayah: RewayahId, surahId: Int?): Boolean =
        runCatching {
            val clampedPage = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort()
            val existing = engine.getReadingProgress(DEFAULT_PROGRESS_ID)
            val pagesRead = (existing?.pagesRead.orEmpty() + clampedPage)
                .distinct()
                .sorted()
            val now = System.currentTimeMillis()
            val openedSurah = surahId?.takeIf { it in 1..TOTAL_SURAHS }?.let { VerseKey(it, 1).toFfi() }
            engine.saveReadingProgress(
                FfiReadingProgress(
                    id = DEFAULT_PROGRESS_ID,
                    lastPage = clampedPage,
                    lastVerseKey = openedSurah
                        ?: existing?.takeIf { it.lastPage == clampedPage }?.lastVerseKey,
                    rewayah = rewayah.toFfi(),
                    scrollOffset = existing?.scrollOffset ?: 0.0,
                    pagesRead = pagesRead,
                    khatmCount = existing?.khatmCount ?: 0u,
                    updatedAtMs = now,
                ),
            )
            val session = engine.getMushafSessionState()
            engine.saveMushafSessionState(
                FfiMushafSessionState(
                    script = session?.script ?: FfiMushafScript.MADANI1421,
                    rewayah = rewayah.toFfi(),
                    page = clampedPage,
                    viewMode = session?.viewMode ?: "mushaf",
                    lastVerseKey = openedSurah
                        ?: session?.takeIf { it.page == clampedPage }?.lastVerseKey,
                    updatedAtMs = now,
                ),
            )
            true
        }.onFailure { err ->
            Log.w(TAG, "UserDb saveLastReadPage failed for page=$pageNumber", err)
        }.getOrDefault(false)

    override fun getLastReadPage(): Int =
        runCatching {
            engine.getMushafSessionState()?.page?.toInt()
                ?: engine.getReadingProgress(DEFAULT_PROGRESS_ID)?.lastPage?.toInt()
                ?: 1
        }.getOrDefault(1).coerceIn(1, TOTAL_MUSHAF_PAGES)

    override fun getPreference(key: String): String? =
        runCatching { engine.getPreference(key) }.getOrNull()

    override fun setPreference(key: String, value: String, updatedAtMs: Long) {
        runCatching { engine.setPreference(key, value, updatedAtMs) }
    }

    override fun getReadingAids(language: LanguageCode): FfiReadingAidsSettings =
        engine.getReadingAidsForLanguage(language.toFfi())

    override fun updateReadingAids(
        language: LanguageCode,
        patch: FfiReadingAidsPatch,
    ): FfiReadingAidsSettings = engine.updateReadingAidsForLanguage(language.toFfi(), patch)

    private companion object {
        const val DEFAULT_PROGRESS_ID = "default"
        const val TAG = "UniFfiBayaanEngine"
    }
}
