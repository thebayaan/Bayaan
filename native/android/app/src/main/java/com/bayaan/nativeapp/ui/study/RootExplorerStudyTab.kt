package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.QuranText
import kotlinx.coroutines.CancellationException

private const val ROOT_SEARCH_PAGE_SIZE = 30

// ═════════════════════════════════════════════════════════════════════════════
// 7. ROOT EXPLORER (`searchRoot` / `searchRootById` / `searchRootLemmas`)
// ═════════════════════════════════════════════════════════════════════════════

@Composable
fun RootExplorerStudyTab(
    target: RootSearchTarget?,
    result: RootSearchResult?,
    selectedLemmaId: Long?,
    arabicPreviews: Map<VerseKey, String>,
    rewayah: RewayahId,
    tajweedEnabled: Boolean,
    palette: StudyPalette,
    isLoading: Boolean,
    onSelectLemma: (Long?) -> Unit,
    onRequestMorePreviews: (List<VerseKey>) -> Unit,
    onJumpToVerse: (VerseKey) -> Unit,
    /** Opens an ayah on its matched words (Hafs positions); without it only the ayah is named. */
    onOpenHit: ((VerseKey, Set<Int>) -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val arabicFontFamily = rememberStudyArabicFontFamily(hafsStudyScript())
    var visibleCount by remember(result?.root?.id, selectedLemmaId) {
        mutableIntStateOf(ROOT_SEARCH_PAGE_SIZE)
    }

    if (isLoading && result == null) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (result == null) {
        val label = target?.rootText.orEmpty()
        EmptyStudyState(
            title = strings.get("sheets:verseActions.rootSearch", "Root search"),
            message = if (label.isNotBlank()) {
                strings.format(
                    "reader:quranSearch.noRoot",
                    mapOf("root" to isolated(label)),
                    fallback = "No root “$label” in the Quran",
                )
            } else {
                strings.get("common:status.noResults", "No results found")
            },
            palette = palette,
            modifier = modifier,
        )
        return
    }

    val visibleHits = remember(result.hits, visibleCount) {
        result.hits.take(visibleCount)
    }

    val units = rememberSurahUnits(rewayah, remember(visibleHits) { visibleHits.map { it.verseKey.surah }.distinct() })

    LaunchedEffect(visibleHits) {
        val missing = visibleHits.map { it.verseKey }.filter { it !in arabicPreviews }
        if (missing.isNotEmpty()) {
            onRequestMorePreviews(missing)
        }
    }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        // Root summary card (root letters + total word & ayah counts)
        StudyCard(palette = palette) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                val letters = result.root.root
                val title = strings.format(
                    "reader:quranSearch.rootTitle",
                    mapOf("root" to isolated(letters)),
                    fallback = "Root ${isolated(letters)}",
                )
                Text(
                    text = buildAnnotatedString {
                        append(title)
                        val at = title.indexOf(letters)
                        if (at >= 0) {
                            addStyle(
                                SpanStyle(fontFamily = arabicFontFamily, fontSize = 24.sp, color = palette.accent),
                                at,
                                at + letters.length,
                            )
                        }
                    },
                    fontSize = 17.sp,
                    fontWeight = FontWeight.SemiBold,
                    letterSpacing = 0.sp,
                    color = palette.text,
                    modifier = Modifier.semantics { heading() },
                )
                Text(
                    text = rootSummary(result.root, strings),
                    fontSize = 12.sp,
                    color = palette.textSecondary,
                )
                if (rewayah != RewayahId.HAFS) {
                    Text(
                        text = strings.get("reader:quranSearch.hafsNote", "Searched in the Hafs text"),
                        fontSize = 11.5.sp,
                        color = palette.textTertiary,
                    )
                }
            }
        }

        // Lemma filter chips (tapping calls Rust `searchRootById(rootId, lemmaId)`)
        if (result.lemmas.isNotEmpty()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .selectableGroup()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                val allForms = strings.get("reader:quranSearch.allForms", "All forms")
                LemmaChip(
                    name = allForms,
                    words = result.root.words,
                    isSelected = selectedLemmaId == null,
                    palette = palette,
                    onClick = { onSelectLemma(null) },
                )
                result.lemmas.forEach { lemma ->
                    LemmaChip(
                        name = lemma.lemma?.takeIf { it.isNotBlank() }
                            ?: strings.get("reader:quranSearch.otherForms", "Other forms"),
                        words = lemma.words,
                        isSelected = selectedLemmaId == lemma.id,
                        palette = palette,
                        onClick = { onSelectLemma(lemma.id) },
                    )
                }
            }
        }

        if (isLoading) {
            StudyLoadingBox(palette)
        } else if (visibleHits.isEmpty()) {
            EmptyStudyState(
                title = result.root.root,
                message = strings.get("common:status.noResults", "No results found"),
                palette = palette,
            )
        } else {
            visibleHits.forEach { hit ->
                RootOccurrenceCard(
                    hit = hit,
                    arabicText = arabicPreviews[hit.verseKey] ?: hit.snippet.orEmpty(),
                    tajweedEnabled = tajweedEnabled,
                    palette = palette,
                    arabicFontFamily = arabicFontFamily,
                    label = rootHitLabel(hit, units[hit.verseKey.surah], rewayah, strings),
                    onJump = {
                        if (onOpenHit != null) {
                            onOpenHit(hit.verseKey, hit.matchedPositions())
                        } else {
                            onJumpToVerse(hit.verseKey)
                        }
                    },
                )
            }

            if (result.hits.size > visibleCount) {
                val remaining = result.hits.size - visibleCount
                Surface(
                    shape = RoundedCornerShape(10.dp),
                    color = palette.pillBackground,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable(role = Role.Button) { visibleCount += ROOT_SEARCH_PAGE_SIZE },
                ) {
                    Box(
                        modifier = Modifier.padding(vertical = 10.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = strings.plural(
                                "sheets:similar.more",
                                count = remaining.toLong(),
                                params = mapOf("count" to strings.formatNumber(remaining)),
                                fallback = "+$remaining more",
                            ),
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.text,
                        )
                    }
                }
            }
        }
    }
}

private fun rootSummary(root: QuranRootSummary, strings: BayaanStrings): String {
    val words = wordCountLabel(root.words, strings)
    val ayahs = strings.plural(
        "reader:quranSearch.inAyahCount",
        count = root.ayahs.toLong(),
        params = mapOf("count" to strings.formatNumber(root.ayahs)),
        fallback = "${root.ayahs} ayahs",
    )
    return strings.format(
        "reader:quranSearch.rootSummary",
        mapOf("words" to words, "ayahs" to ayahs),
        fallback = "$words in $ayahs",
    )
}

private fun wordCountLabel(words: Int, strings: BayaanStrings): String = strings.plural(
    "reader:quranSearch.wordCount",
    count = words.toLong(),
    params = mapOf("count" to strings.formatNumber(words)),
    fallback = "$words words",
)

/** A form of the root and how many of the root's words have it. */
@Composable
private fun LemmaChip(
    name: String,
    words: Int,
    isSelected: Boolean,
    palette: StudyPalette,
    onClick: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    // A lemma can carry the corpus's homonym number.
    val shownName = strings.localizeDigits(name)
    val wordCount = wordCountLabel(words, strings)
    val spoken = strings.format(
        "reader:quranSearch.lemmaChip",
        mapOf("lemma" to shownName, "words" to wordCount),
        fallback = "$shownName, $wordCount",
    )
    Surface(
        shape = RoundedCornerShape(999.dp),
        color = if (isSelected) palette.text else palette.cardBackground,
        border = BorderStroke(1.dp, if (isSelected) palette.text else palette.cardBorder),
        modifier = Modifier
            .selectable(selected = isSelected, role = Role.Tab, onClick = onClick)
            .semantics { contentDescription = spoken },
    ) {
        Text(
            text = "$shownName ${strings.formatNumber(words)}",
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = 0.sp,
            color = if (isSelected) palette.background else palette.text,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
        )
    }
}

internal fun SearchHit.matchedPositions(): Set<Int> =
    matches.flatMapTo(sortedSetOf<Int>()) { it.position until it.position + it.length }

private const val SNIPPET_MAX_WORDS = 20
private const val SNIPPET_LEAD_WORDS = 5

/**
 * Indices of the words a result shows: the whole ayah up to 20 words, else 20 of them starting
 * 5 before the first match (`utils/search/verseSnippet.ts`).
 */
internal fun verseSnippetRange(wordCount: Int, matchedPositions: Set<Int>): IntRange {
    if (wordCount <= SNIPPET_MAX_WORDS) return 0 until wordCount
    val firstMatch = matchedPositions.filter { it in 1..wordCount }.minOrNull()?.minus(1) ?: 0
    val from = (firstMatch - SNIPPET_LEAD_WORDS).coerceIn(0, wordCount - SNIPPET_MAX_WORDS)
    return from until from + SNIPPET_MAX_WORDS
}

/**
 * The verse of a rewayah holding word [position] of a Hafs verse. Null for the unnumbered Fatiha
 * basmala, which no verse holds.
 */
internal fun unitHolding(units: List<FfiVerseUnit>, verseKey: VerseKey, position: Int): FfiVerseUnit? {
    val hafsKey = verseKey.asKeyString()
    return units.lastOrNull { unit ->
        val anchor = unit.anchorKey.split(':')
        val startsInVerse = anchor.take(2).joinToString(":") == hafsKey
        hafsKey in unit.hafsKeys && (!startsInVerse || (anchor.getOrNull(2)?.toIntOrNull() ?: 1) <= position)
    }
}

/**
 * Name of a root result: in another rewayah the verse there that holds its first matched word
 * ("Quraysh 106:5 · Warsh"), or the Hafs verse saying so while [units] are not known.
 */
internal fun rootHitLabel(
    hit: SearchHit,
    units: List<FfiVerseUnit>?,
    rewayah: RewayahId,
    strings: BayaanStrings,
): String {
    val surah = RustQuranMetadata.surahById(hit.verseKey.surah)
    val surahName = if (strings.isRtl) {
        surah?.nameArabic ?: "سورة ${hit.verseKey.surah}"
    } else {
        surah?.name ?: "Surah ${hit.verseKey.surah}"
    }
    val hafsLabel = strings.localizeDigits("$surahName ${hit.verseKey.asKeyString()}")
    if (rewayah == RewayahId.HAFS) return hafsLabel
    fun shortLabel(id: RewayahId) = strings.get("content:rewayah.short.${id.canonicalSlug}", id.shortLabel)
    val unit = units?.let { unitHolding(it, hit.verseKey, hit.matchedPositions().firstOrNull() ?: 1) }
        ?: return "$hafsLabel · ${shortLabel(RewayahId.HAFS)}"
    return "${strings.localizeDigits("$surahName ${unit.key}")} · ${shortLabel(rewayah)}"
}

/** The verses of [surahs] in [rewayah]'s own numbering, by surah, as they load; none for Hafs. */
@Composable
private fun rememberSurahUnits(rewayah: RewayahId, surahs: List<Int>): Map<Int, List<FfiVerseUnit>> {
    val repository = LocalBayaanRepository.current
    if (repository == null || rewayah == RewayahId.HAFS) return emptyMap()
    val loaded = remember(repository, rewayah) { mutableStateMapOf<Int, List<FfiVerseUnit>>() }
    LaunchedEffect(loaded, surahs) {
        for (surah in surahs) {
            if (surah in loaded) continue
            try {
                loaded[surah] = repository.rewayahVerseUnitsForSurah(rewayah, surah)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                // The result keeps its Hafs name.
            }
        }
    }
    return loaded
}

@Composable
private fun RootOccurrenceCard(
    hit: SearchHit,
    arabicText: String,
    tajweedEnabled: Boolean,
    palette: StudyPalette,
    arabicFontFamily: FontFamily,
    label: String,
    onJump: () -> Unit,
) {
    val strings = LocalBayaanStrings.current

    val highlightedText = remember(arabicText, hit.matches, palette.text, palette.accent, tajweedEnabled, palette.isDark) {
        if (arabicText.isBlank()) {
            AnnotatedString("")
        } else if (hit.matches.isEmpty()) {
            RustTajweedFormatter.formatText(
                text = arabicText,
                defaultColor = palette.text,
                isDarkMode = palette.isDark,
                tajweedEnabled = tajweedEnabled,
                rewayah = RewayahId.HAFS,
            )
        } else {
            val matched = hit.matchedPositions()
            val words = arabicText.trim().split(Regex("\\s+"))
            val shown = verseSnippetRange(words.size, matched)
            buildAnnotatedString {
                if (shown.first > 0) append("… ")
                for (index in shown) {
                    if (index > shown.first) append(' ')
                    val isMatch = index + 1 in matched
                    withStyle(
                        if (isMatch) {
                            SpanStyle(
                                color = palette.accent,
                                fontWeight = FontWeight.Bold,
                                background = palette.accent.copy(alpha = 0.16f),
                            )
                        } else {
                            SpanStyle(color = palette.text)
                        },
                    ) {
                        append(words[index])
                    }
                }
                if (shown.last < words.lastIndex) append(" …")
            }
        }
    }

    StudyCard(
        palette = palette,
        modifier = Modifier.clickable(role = Role.Button, onClick = onJump),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = label,
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.accent,
                    modifier = Modifier.weight(1f),
                )
                if (hit.matches.size > 1) {
                    Text(
                        text = strings.plural(
                            "reader:quranSearch.matchCount",
                            count = hit.matches.size.toLong(),
                            params = mapOf("count" to strings.formatNumber(hit.matches.size)),
                            fallback = "${hit.matches.size} matches",
                        ),
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.textSecondary,
                        modifier = Modifier.padding(horizontal = 8.dp),
                    )
                }
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.ArrowForward,
                    contentDescription = strings.get("sheets:similar.goToVerse", "Go to verse"),
                    tint = palette.accent,
                    modifier = Modifier.size(14.dp),
                )
            }

            if (highlightedText.isNotEmpty()) {
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    QuranText(
                        text = highlightedText,
                        color = palette.text,
                        fontFamily = arabicFontFamily,
                        fontSizeSp = 18f,
                        lineHeight = 32.sp,
                        letterSpacing = 0.sp,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }
        }
    }
}
