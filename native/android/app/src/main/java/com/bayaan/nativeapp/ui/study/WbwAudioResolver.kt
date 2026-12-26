package com.bayaan.nativeapp.ui.study

import com.bayaan.core.ffi.wordAudioUrl as ffiWordAudioUrl
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey

// ── 1-Based Word-Only Hafs WBW Audio Resolver (Strictly via Rust `wordAudioUrl`) ─

object WbwAudioResolver {
    private const val END_OF_AYAH_MARKER = '\u06DD'

    /**
     * True when [text] is an ayah-end marker (`۝`), blank token, or standalone pause/stop mark
     * containing no Arabic letters — MUST NEVER play WBW word audio.
     */
    fun isVerseEndOrNonWordMarker(text: String?, isAyahEnd: Boolean = false): Boolean {
        if (isAyahEnd) return true
        val trimmed = text?.trim().orEmpty()
        if (trimmed.isEmpty()) return true
        if (trimmed.indexOf(END_OF_AYAH_MARKER) >= 0) return true
        val hasArabicLetter = trimmed.any { ch ->
            ch in '\u0621'..'\u063A' || ch in '\u0641'..'\u064A' || ch == '\u0671'
        }
        return !hasArabicLetter
    }

    /**
     * Resolves the canonical 1-based word-only Hafs WBW pronunciation URL directly through Rust
     * `wordAudioUrl(surah, ayah, wordPosition)`.
     *
     * Strictly returns `null` when:
     * - [rewayah] is NOT [RewayahId.HAFS] (WBW audio recordings are Hafs-only),
     * - [wordPosition] <= 0 or [verseKey] is out of bounds, or
     * - [isAyahEnd] is true or [wordText] is a verse-end / non-word stop marker.
     */
    fun resolveHafsWordAudioUrl(
        verseKey: VerseKey,
        wordPosition: Int,
        rewayah: RewayahId,
        wordText: String? = null,
        isAyahEnd: Boolean = false,
        urlResolver: ((surah: Int, ayah: Int, wordPosition: Int) -> String)? = null,
    ): String? {
        if (rewayah != RewayahId.HAFS) return null
        if (wordPosition <= 0 || verseKey.surah <= 0 || verseKey.ayah <= 0) return null
        if (isAyahEnd) return null
        if (wordText != null && isVerseEndOrNonWordMarker(wordText, isAyahEnd = false)) return null
        return runCatching {
            if (urlResolver != null) {
                urlResolver(verseKey.surah, verseKey.ayah, wordPosition)
            } else {
                ffiWordAudioUrl(
                    surah = verseKey.surah.toUShort(),
                    ayah = verseKey.ayah.toUShort(),
                    wordPosition = wordPosition.toUShort(),
                )
            }
        }.getOrNull()
    }
}
