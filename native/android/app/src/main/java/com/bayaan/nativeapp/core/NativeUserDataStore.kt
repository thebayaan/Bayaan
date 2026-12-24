package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.ffi.FfiReadingAidsSettings
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseNote

/** The user's annotations, reading position and preferences, kept in the Rust `UserDb`. */
interface NativeUserDataStore {
    fun listBookmarks(): List<Bookmark>
    fun hasBookmark(anchor: String): Boolean
    fun addBookmark(bookmark: Bookmark, rewayah: RewayahId, anchor: String? = null): Boolean
    /** Removes every bookmark on the verse, those on a part of it (`S:A:W`) included, or only [anchor]'s. */
    fun removeBookmark(verseKey: VerseKey, anchor: String? = null): Boolean
    fun listNotes(): List<VerseNote>
    /** [verseKeys] are all the verses the note covers, its own verse first. */
    fun addNote(
        note: VerseNote,
        verseKeys: List<VerseKey>,
        rewayah: RewayahId,
        anchors: List<String>? = null,
    ): Boolean
    /** Changes the text only; the note keeps its verses, tags and rewayah. */
    fun updateNote(id: String, body: String, updatedAtMs: Long): Boolean
    fun getNote(id: String): VerseNote?
    fun notesForVerse(verseKey: VerseKey): List<VerseNote>
    fun deleteNote(id: String): Boolean
    fun listAllHighlights(): List<VerseHighlight>
    /** Recolours the verse's highlight or adds one. Returns the saved row, null when the write failed. */
    fun upsertHighlight(
        highlight: VerseHighlight,
        rewayah: RewayahId,
        anchor: String? = null,
    ): VerseHighlight?
    fun highlightsForSurah(surah: Int): List<VerseHighlight>
    fun deleteHighlight(id: String): Boolean
    /**
     * [surahId] is the surah the reader opened; a page can start several. Null keeps the surah
     * already saved for this page, and forgets one saved for another page.
     */
    fun saveLastReadPage(pageNumber: Int, rewayah: RewayahId, surahId: Int? = null): Boolean
    fun getLastReadPage(): Int
    fun getPreference(key: String): String? = null
    fun setPreference(key: String, value: String, updatedAtMs: Long) {}
    fun getReadingAids(language: LanguageCode): FfiReadingAidsSettings
    fun updateReadingAids(language: LanguageCode, patch: FfiReadingAidsPatch): FfiReadingAidsSettings
}
