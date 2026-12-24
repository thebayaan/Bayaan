package com.bayaan.nativeapp.ui.study

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import com.bayaan.core.ffi.analyzeTextTajweedSpans as ffiAnalyzeTextTajweedSpans
import com.bayaan.nativeapp.core.model.RewayahId

// ── Rust Tajweed Span Formatter (ZERO Kotlin regex/heuristic Tajweed!) ──────────

object RustTajweedFormatter {

    /**
     * Colors [text] strictly using Rust-computed [TajweedColorSpan] ranges (`analyzeTextTajweedSpans`
     * / `getVerseTajweedSpans` / `getWordTajweedSpans`).
     *
     * Strictly returns uncolored text when [!tajweedEnabled] or [rewayah] != [RewayahId.HAFS].
     */
    fun applySpans(
        text: String,
        spans: List<TajweedColorSpan>,
        defaultColor: Color,
        tajweedEnabled: Boolean,
        rewayah: RewayahId = RewayahId.HAFS,
    ): AnnotatedString {
        if (!tajweedEnabled || rewayah != RewayahId.HAFS || spans.isEmpty() || text.isEmpty()) {
            return AnnotatedString(text)
        }
        val cpCount = text.codePointCount(0, text.length)
        val cpToUtf16 = IntArray(cpCount + 1)
        var utf16 = 0
        var cp = 0
        while (utf16 < text.length) {
            cpToUtf16[cp++] = utf16
            utf16 += Character.charCount(text.codePointAt(utf16))
        }
        cpToUtf16[cp] = text.length

        return buildAnnotatedString {
            append(text)
            addStyle(SpanStyle(color = defaultColor), 0, text.length)
            for (span in spans) {
                val startCp = span.startChar.coerceIn(0, cpCount)
                val endCp = span.endChar.coerceIn(startCp, cpCount)
                if (endCp <= startCp) continue
                val startUtf16 = cpToUtf16[startCp]
                val endUtf16 = cpToUtf16[endCp]
                if (endUtf16 > startUtf16) {
                    addStyle(
                        style = SpanStyle(color = Color(span.colorArgb)),
                        start = startUtf16,
                        end = endUtf16,
                    )
                }
            }
        }
    }

    /**
     * Stateless Rust Tajweed analysis via `com.bayaan.core.ffi.analyzeTextTajweedSpans`.
     * Returns empty spans if disabled, non-Hafs, or if native JNI library is unavailable in
     * an isolated screenshot harness (never falls back to heuristic Kotlin regexes).
     */
    fun analyzeText(
        text: String,
        isDarkMode: Boolean,
        tajweedEnabled: Boolean,
        rewayah: RewayahId = RewayahId.HAFS,
    ): List<TajweedColorSpan> {
        if (!tajweedEnabled || rewayah != RewayahId.HAFS || text.isBlank()) return emptyList()
        return runCatching {
            ffiAnalyzeTextTajweedSpans(text, isDarkMode).map { it.toStudySpan() }
        }.getOrDefault(emptyList())
    }

    fun formatText(
        text: String,
        defaultColor: Color,
        isDarkMode: Boolean,
        tajweedEnabled: Boolean,
        rewayah: RewayahId = RewayahId.HAFS,
        precomputedSpans: List<TajweedColorSpan>? = null,
    ): AnnotatedString {
        if (!tajweedEnabled || rewayah != RewayahId.HAFS || text.isEmpty()) {
            return AnnotatedString(text)
        }
        val spans = precomputedSpans ?: analyzeText(text, isDarkMode, tajweedEnabled, rewayah)
        return applySpans(text, spans, defaultColor, tajweedEnabled, rewayah)
    }
}

/** Spans of consecutive texts joined with one space, from the spans of each text. */
internal fun joinTajweedSpans(parts: List<Pair<String, List<TajweedColorSpan>>>): List<TajweedColorSpan> {
    var offset = 0
    return parts.flatMap { (text, spans) ->
        val start = offset
        offset += text.codePointCount(0, text.length) + 1
        spans.map { it.copy(startChar = it.startChar + start, endChar = it.endChar + start) }
    }
}

/** Cuts the spans of [words] joined with one space into spans of each word, in order. */
internal fun splitTajweedSpans(
    words: List<String>,
    spans: List<TajweedColorSpan>,
): List<List<TajweedColorSpan>> {
    var offset = 0
    return words.map { word ->
        val start = offset
        val end = start + word.codePointCount(0, word.length)
        offset = end + 1
        spans.filter { it.startChar < end && it.endChar > start }.map {
            it.copy(
                startChar = (it.startChar - start).coerceAtLeast(0),
                endChar = (it.endChar - start).coerceAtMost(end - start),
            )
        }
    }
}
