package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.WordClipStatus
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.QuranText

/**
 * Interactive Word-by-Word sub-screen matching `origin/develop`
 * (`components/sheets/verse-actions/WBWContent.tsx`).
 *
 * - RTL [HafsWordGrid] showing Arabic (colored via Rust Tajweed on Hafs), transliteration, and gloss.
 * - Strictly gates WBW pronunciation audio to Hafs-only non-marker words using Rust `wordAudioUrl`
 *   (NEVER playing on non-Hafs rewayat or verse-end markers).
 * - Exposes tappable Root Explorer chip when morphology root is available, and drill-in to Word Study.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun WordByWordStudyTab(
    verseKey: VerseKey,
    words: List<WbwWord>,
    wordStudy: WordStudyBundle?,
    rewayah: RewayahId,
    language: LanguageCode,
    tajweedEnabled: Boolean,
    fontScale: Float,
    palette: StudyPalette,
    initialSelectedPosition: Int? = null,
    isLoading: Boolean = false,
    rewayahShortLabel: String = rewayah.displayName,
    resolveWordAudioUrl: (WbwWord) -> String?,
    tajweedSpansProvider: ((WbwWord) -> List<TajweedColorSpan>)? = null,
    onPlayWordAudio: (WbwWord, String) -> Unit,
    onOpenWordDetail: (Int) -> Unit,
    onOpenRootSearch: ((rootText: String, initialLemma: String?) -> Unit)? = null,
    /** Reports the tapped word, so that the screens opened from here can come back to it. */
    onSelectWord: (Int) -> Unit = {},
    /** The words that belong to the shown rewayah's verse, when it divides this Hafs verse. */
    ownWordRange: IntRange? = null,
    wordClip: WordClipPlayer = rememberWordClipPlayer(),
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val aids = rememberWordReadingAids(language)
    val textSettings = rememberStudyTextSettings()
    val arabicScale = textSettings.scaleOr(fontScale)
    val script = studyArabicScript(textSettings.script, RewayahId.HAFS)
    val clipControl = rememberWordClipControl(wordClip, key = verseKey)
    val allahNameColor = rememberAllahNameColor(palette.isDark)
    val mushafWords = rememberMushafWords(words, palette.isDark, tajweedEnabled && rewayah == RewayahId.HAFS)
    // The caller's spans index the text the words came with, not the mushaf's.
    val spansOf: (WbwWord) -> List<TajweedColorSpan>? = { word ->
        if (mushafWords.tajweed != null) mushafWords.tajweed[word.position].orEmpty() else tajweedSpansProvider?.invoke(word)
    }
    var selectedPos by remember(verseKey, initialSelectedPosition, words) {
        mutableStateOf(initialSelectedPosition)
    }
    val selectedWord = mushafWords.words.firstOrNull { it.position == selectedPos }
    val selectedIrab = wordStudy?.irabWords?.firstOrNull { it.position == selectedPos }
    val selectedMorph = remember(selectedIrab) {
        selectedIrab?.morph?.let { MorphSummary.from(it) }
    }
    val arabicFontFamily = rememberStudyArabicFontFamily(script)

    val annotatedPositions = remember(wordStudy) {
        buildSet {
            wordStudy?.gharibEntries?.forEach { e ->
                val from = e.wordFrom ?: return@forEach
                val to = (e.wordTo ?: from).coerceAtLeast(from)
                for (p in from..to) add(p)
            }
            wordStudy?.rasmNotes?.filter { it.basis.isShown }?.forEach { r ->
                val to = r.wordTo.coerceAtLeast(r.wordFrom)
                for (p in r.wordFrom..to) add(p)
            }
        }
    }

    if ((isLoading && words.isEmpty()) || mushafWords.isLoading) {
        Box(
            modifier = modifier
                .fillMaxWidth()
                .padding(vertical = 32.dp),
            contentAlignment = Alignment.Center,
        ) {
            CircularProgressIndicator(
                color = palette.accent,
                modifier = Modifier.size(28.dp),
            )
        }
        return
    }

    if (words.isEmpty()) {
        Text(
            text = strings.get("sheets:wordView.noWords", "Word data isn't available for this verse."),
            fontSize = 14.sp,
            color = palette.textTertiary,
            modifier = modifier.fillMaxWidth(),
        )
        return
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(start = 4.dp, end = 4.dp, top = 8.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (rewayah != RewayahId.HAFS) {
            StudyCard(palette = palette) {
                Text(
                    text = strings.format(
                        "sheets:wordView.hafsNoteReadings",
                        mapOf("rewayah" to rewayahShortLabel),
                        fallback = "Meanings, audio, i'rab, morphology and rasm are for Hafs. Readings shows how $rewayahShortLabel reads it.",
                    ),
                    fontSize = 12.sp,
                    lineHeight = 18.sp,
                    color = palette.textSecondary,
                    modifier = Modifier.padding(12.dp),
                )
            }
        }

        StudyCard(palette = palette, cornerRadiusDp = 14) {
            Box(modifier = Modifier.padding(horizontal = 6.dp, vertical = 16.dp)) {
                HafsWordGrid(
                    words = mushafWords.words,
                    selectedWordPosition = selectedPos,
                    palette = palette,
                    language = language,
                    rewayah = rewayah,
                    showTranslation = aids.showTranslation,
                    showTransliteration = aids.showTransliteration,
                    tajweedEnabled = tajweedEnabled,
                    fontScale = arabicScale,
                    annotatedPositions = annotatedPositions,
                    tajweedSpansProvider = { spansOf(it).orEmpty() },
                    allahNameColor = allahNameColor,
                    script = script,
                    textWeight = textSettings.weight,
                    endMarker = mushafWords.endMarker,
                    onWordPress = { tapped ->
                        selectedPos = tapped.position
                        onSelectWord(tapped.position)
                        val url = resolveWordAudioUrl(tapped)
                        if (url != null) {
                            clipControl.play { onPlayWordAudio(tapped, url) }
                        }
                    },
                    onWordLongPress = { pressed ->
                        if (ownWordRange == null || pressed.position in ownWordRange) onOpenWordDetail(pressed.position)
                    },
                )
            }
        }

        // Focused Word Detail Action Card
        if (selectedWord != null) {
            val playableUrl = remember(selectedWord, rewayah) {
                resolveWordAudioUrl(selectedWord)
            }
            val selectedArabic = selectedWord.textUthmani ?: selectedWord.textIndoPak.orEmpty()
            val formattedSelected = remember(selectedArabic, tajweedEnabled, rewayah, palette.isDark, mushafWords, allahNameColor) {
                val spans = if (tajweedEnabled && rewayah == RewayahId.HAFS) {
                    spansOf(selectedWord)
                } else {
                    emptyList()
                }
                val formatted = RustTajweedFormatter.formatText(
                    text = selectedArabic,
                    defaultColor = palette.text,
                    isDarkMode = palette.isDark,
                    tajweedEnabled = tajweedEnabled,
                    rewayah = rewayah,
                    precomputedSpans = spans,
                )
                withAllahNameColor(formatted, allahNameColor)
            }

            StudyCard(palette = palette) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = strings.format(
                                    "sheets:irab.wordOf",
                                    mapOf(
                                        "n" to strings.formatNumber(selectedWord.position),
                                        "total" to strings.formatNumber(words.size),
                                    ),
                                    fallback = "Word ${selectedWord.position} of ${words.size}",
                                ),
                                fontSize = 11.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = palette.textTertiary,
                            )
                            if (aids.showTranslation && selectedWord.translation.isNotBlank()) {
                                Text(
                                    text = selectedWord.translation.trim(),
                                    fontSize = 15.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = palette.text,
                                )
                            }
                            if (aids.showTransliteration && !selectedWord.transliteration.isNullOrBlank()) {
                                Text(
                                    text = selectedWord.transliteration.trim(),
                                    fontSize = 12.5.sp,
                                    color = palette.accent,
                                )
                            }
                        }

                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                            QuranText(
                                text = formattedSelected,
                                fontFamily = arabicFontFamily,
                                fontSizeSp = 28f * arabicScale,
                                fontWeight = FontWeight.SemiBold,
                                letterSpacing = 0.sp,
                                color = palette.text,
                            )
                        }
                    }

                    // Tappable Root Explorer chip when morphology root is available
                    val rootValue = selectedMorph?.root
                    if (!rootValue.isNullOrBlank() && onOpenRootSearch != null) {
                        RootExplorerChip(
                            root = rootValue,
                            palette = palette,
                            onClick = { onOpenRootSearch(rootValue, selectedMorph.lemma) },
                        )
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        if (playableUrl != null) {
                            val clipStatus = clipControl.statusOf(selectedWord.verseKey, selectedWord.position)
                            Surface(
                                shape = RoundedCornerShape(10.dp),
                                color = palette.accent.copy(alpha = 0.14f),
                                border = BorderStroke(1.dp, palette.accent.copy(alpha = 0.35f)),
                                modifier = Modifier
                                    .weight(1f)
                                    .clickable(role = Role.Button) {
                                        clipControl.toggle(selectedWord.verseKey, selectedWord.position) {
                                            onPlayWordAudio(selectedWord, playableUrl)
                                        }
                                    },
                            ) {
                                Row(
                                    modifier = Modifier.padding(vertical = 10.dp),
                                    horizontalArrangement = Arrangement.Center,
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    if (clipStatus == WordClipStatus.LOADING) {
                                        CircularProgressIndicator(
                                            modifier = Modifier.size(16.dp),
                                            strokeWidth = 2.dp,
                                            color = palette.accent,
                                        )
                                    } else if (clipStatus == WordClipStatus.PLAYING) {
                                        BayaanIconImage(
                                            icon = BayaanIcon.Pause,
                                            contentDescription = null,
                                            modifier = Modifier.size(16.dp),
                                            tint = palette.accent,
                                        )
                                    } else {
                                        Icon(
                                            imageVector = Icons.AutoMirrored.Rounded.VolumeUp,
                                            contentDescription = null,
                                            tint = palette.accent,
                                            modifier = Modifier.size(16.dp),
                                        )
                                    }
                                    Spacer(modifier = Modifier.width(6.dp))
                                    Text(
                                        text = wordClipLabel(
                                            status = clipStatus,
                                            strings = strings,
                                            idle = strings.get("sheets:wordView.playWord", "Play the word"),
                                        ),
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = palette.accent,
                                    )
                                }
                            }
                        }

                        if (ownWordRange == null || selectedWord.position in ownWordRange) {
                            Surface(
                                shape = RoundedCornerShape(10.dp),
                                color = palette.pillBackground,
                                modifier = Modifier
                                    .weight(1f)
                                    .clickable(role = Role.Button) { onOpenWordDetail(selectedWord.position) },
                            ) {
                                Box(
                                    modifier = Modifier.padding(vertical = 10.dp),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        text = strings.get("sheets:verseActions.wordStudy", "Word Study"),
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
        }
    }
}
