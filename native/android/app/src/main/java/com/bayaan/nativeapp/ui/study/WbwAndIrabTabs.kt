package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.absolutePadding
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.Font as ComposeFont
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.IrabEntry
import com.bayaan.nativeapp.core.model.IrabEntryKind
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.arabicTextWeight
import com.bayaan.nativeapp.ui.mushaf.rememberScheherazadeFontFamily
import java.io.File

private const val LONG_PASSAGE_CHAR_LIMIT = 700
private const val LRM = '\u200E'
private val LATIN_CHAR_REGEX = Regex("[A-Za-z]")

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
        mutableStateOf(initialSelectedPosition ?: words.firstOrNull()?.position)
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
        modifier = modifier.fillMaxWidth(),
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

        StudyCard(palette = palette) {
            Box(modifier = Modifier.padding(12.dp)) {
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
                            Text(
                                text = formattedSelected,
                                fontFamily = arabicFontFamily,
                                fontSize = (28f * arabicScale).sp,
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
                            val isPlaying = clipControl.isPlaying(selectedWord.verseKey, selectedWord.position)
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
                                    if (isPlaying) {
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
                                        text = if (isPlaying) {
                                            strings.get("common:actions.pause", "Pause")
                                        } else {
                                            strings.get("sheets:wordView.playWord", "Play the word")
                                        },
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

/** Scrolls back up to the word card when the word changes while its top is above the visible part. */
private class WordCardReveal {
    val header = BringIntoViewRequester()
    var card: LayoutCoordinates? = null
    var shownWord: Pair<VerseKey, Int>? = null

    suspend fun show(word: Pair<VerseKey, Int>) {
        val previous = shownWord
        shownWord = word
        if (previous == null || previous == word) return
        // The new word's card is laid out by the next frame.
        withFrameNanos {}
        val placed = card?.takeIf { it.isAttached } ?: return
        if (placed.positionInWindow().y < placed.boundsInWindow().top) header.bringIntoView()
    }
}

/**
 * Complete `origin/develop` Word Study sub-screen (`WordStudyContent.tsx` + `WordCard.tsx` + `IrabContent.tsx`):
 * - Segmented 2-tab header: **`Words`** ([WordStudyInternalTab.WORDS]) & **`I'rab books`** ([WordStudyInternalTab.BOOKS]).
 * - **`Words` tab**: Interactive RTL [HafsWordGrid], Whole-verse / One-word mode toggle, rich `WordCard`
 *   containing:
 *   1. Header (Hafs note on non-Hafs, Rust Tajweed Arabic calligraphy, transliteration + meaning,
 *      strictly Hafs-only 1-based word audio pill from Rust `wordAudioUrl`)
 *   2. Inline Qira'at / 8 Rewayat Readings (`mushafVerseReadings`) + jump to full Readings sub-screen
 *   3. Collapsible I'rab grammatical analysis (`irabForVerse`) + agreed cross-check badge
 *   4. Collapsible Morphology (`الصرف`) with tappable Root Explorer chip (`الجذر`)
 *   5. Inline Gharib (`gharibForVerse`) + jump to full Gharib sub-screen
 *   6. Inline Rasm (`rasmForVerse`, strictly `basis.isShown`, UTF-16 `[markFrom, markTo)` on `imlaei`) +
 *      jump to full Rasm sub-screen
 *   7. RTL Bottom Word Stepper bar (physical left = Next Word, physical right = Previous Word)
 * - **`I'rab books` tab**: Lazily loaded classical I'rab passages grouped by book (`getWordStudyBooksTab`).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun WordStudyTab(
    verseKey: VerseKey,
    rewayah: RewayahId,
    activeTab: WordStudyInternalTab,
    showAllWords: Boolean,
    words: List<WbwWord>,
    wordStudy: WordStudyBundle?,
    booksTab: WordStudyBooksTabData?,
    rewayahReadings: List<WordReadingSlot>,
    gharibSources: List<WordStudySource>,
    rasmSources: List<WordStudySource>,
    selectedWordPosition: Int?,
    language: LanguageCode,
    tajweedEnabled: Boolean,
    fontScale: Float,
    palette: StudyPalette,
    isLoadingWords: Boolean = false,
    isLoadingBooks: Boolean = false,
    rewayahShortLabel: (RewayahId) -> String = { it.displayName },
    resolveWordAudioUrl: (WbwWord) -> String?,
    tajweedSpansProvider: ((WbwWord) -> List<TajweedColorSpan>)? = null,
    onSelectTab: (WordStudyInternalTab) -> Unit,
    onToggleShowAll: (Boolean) -> Unit,
    onSelectWord: (Int) -> Unit,
    onPlayWordAudio: (WbwWord, String) -> Unit,
    onOpenRootSearch: (rootText: String, initialLemma: String?) -> Unit,
    onOpenReadingsScreen: (() -> Unit)? = null,
    onOpenGharibScreen: (() -> Unit)? = null,
    onOpenRasmScreen: (() -> Unit)? = null,
    /** Shows only these words of the verse, when the shown rewayah divides it. */
    ownWordRange: IntRange? = null,
    /** The studied words over all verses of the selection: i'rab links to those of other verses. */
    wordSequence: List<Pair<VerseKey, Int>> = emptyList(),
    onOpenOtherVerseWord: (VerseKey, Int) -> Unit = { _, _ -> },
    wordClip: WordClipPlayer = rememberWordClipPlayer(),
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val aids = rememberWordReadingAids(language)
    val textSettings = rememberStudyTextSettings()
    val arabicScale = textSettings.scaleOr(fontScale)
    val script = studyArabicScript(textSettings.script, RewayahId.HAFS)
    val allahNameColor = rememberAllahNameColor(palette.isDark)
    val mushafWords = rememberMushafWords(words, palette.isDark, tajweedEnabled && rewayah == RewayahId.HAFS)
    // The caller's spans index the text the words came with, not the mushaf's.
    val spansOf: (WbwWord) -> List<TajweedColorSpan>? = { word ->
        if (mushafWords.tajweed != null) mushafWords.tajweed[word.position].orEmpty() else tajweedSpansProvider?.invoke(word)
    }
    var irabSectionExpanded by rememberSaveable { mutableStateOf(true) }
    var morphSectionExpanded by rememberSaveable { mutableStateOf(true) }
    var morphShowMore by rememberSaveable { mutableStateOf(false) }

    val arabicFontFamily = rememberStudyArabicFontFamily(script)
    val irabFontFamily = rememberIrabScheherazadeFontFamily()
    val orderedPositions = remember(words, wordStudy, ownWordRange) {
        val all = words.map { it.position }.ifEmpty {
            wordStudy?.irabWords?.map { it.position }?.distinct()?.sorted().orEmpty()
        }
        if (ownWordRange == null) all else all.filter { it in ownWordRange }
    }

    val effectiveSelectedPos = selectedWordPosition
        ?.takeIf { it in orderedPositions }
        ?: orderedPositions.firstOrNull()
        ?: 1

    val verseReadings = rememberVerseReadings(
        verseKey = verseKey,
        known = remember(verseKey, rewayahReadings) { rewayahReadings.filter { it.verseKey == verseKey } },
    )
    val cardReveal = remember { WordCardReveal() }
    // A word chosen inside the tab leaves the scroll position alone; only a step from outside reveals the card.
    val chooseWord: (Int) -> Unit = { position ->
        cardReveal.shownWord = verseKey to position
        onSelectWord(position)
        onToggleShowAll(false)
    }

    val readingSlots = (verseReadings as? VerseReadingsState.Ready)?.slots.orEmpty()
    val currentWords = rememberRewayahWords(verseKey, rewayah)
    val wordText: (Int) -> String? = { position ->
        mushafWords.words.firstOrNull { it.position == position }?.textUthmani
    }
    val otherVerseTexts = rememberHafsWordTexts(
        remember(wordStudy, verseKey) { otherReferredVerses(wordStudy?.irabWords.orEmpty(), verseKey) },
    )
    val irabRefs = IrabRefContext(
        verseKey = verseKey,
        rewayah = rewayah,
        strings = strings,
        linkColor = palette.accent,
        wordText = { verse, position ->
            if (verse == verseKey) wordText(position) else otherVerseTexts[verse]?.get(position)
        },
        canOpen = { verse, position ->
            if (verse == verseKey) position in orderedPositions else (verse to position) in wordSequence
        },
        onOpenWord = { verse, position ->
            if (verse == verseKey) {
                chooseWord(position)
            } else {
                cardReveal.shownWord = verse to position
                onOpenOtherVerseWord(verse, position)
            }
        },
    )

    val annotatedPositions = remember(verseKey, wordStudy, readingSlots) {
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
            readingSlots.filter { it.hasDifferences }.forEach { add(wbwPositionOf(verseKey, it.position)) }
        }
    }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        // Exact `origin/develop` segmented tab control: Words | I'rab books (borderless outer pill + elevated active tab)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .selectableGroup()
                .clip(RoundedCornerShape(10.dp))
                .background(palette.text.copy(alpha = 0.05f))
                .padding(3.dp),
            horizontalArrangement = Arrangement.spacedBy(3.dp),
        ) {
            WordStudyInternalTab.entries.forEach { tab ->
                val active = activeTab == tab
                val label = when (tab) {
                    WordStudyInternalTab.WORDS -> strings.get("sheets:wordView.tabWords", "Words")
                    WordStudyInternalTab.BOOKS -> {
                        val base = strings.get("sheets:irab.tabBooks", "I'rab books")
                        val count = booksTab?.books?.sumOf { it.passages.size }
                            ?: wordStudy?.irabPassages?.size ?: 0
                        if (count > 0) "$base (${strings.formatNumber(count)})" else base
                    }
                }
                Surface(
                    shape = RoundedCornerShape(8.dp),
                    color = if (active) palette.background else Color.Transparent,
                    shadowElevation = if (active) 1.dp else 0.dp,
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = 36.dp)
                        .selectable(selected = active, role = Role.Tab, onClick = { onSelectTab(tab) }),
                ) {
                    Box(
                        modifier = Modifier.padding(vertical = 8.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = label,
                            fontSize = 13.sp,
                            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
                            color = if (active) palette.text else palette.textSecondary,
                        )
                    }
                }
            }
        }

        if (activeTab == WordStudyInternalTab.BOOKS) {
            IrabBooksPassagesView(
                booksTab = booksTab,
                fallbackPassages = wordStudy?.irabPassages.orEmpty(),
                isLoading = isLoadingBooks,
                rewayah = rewayah,
                palette = palette,
                fontScale = fontScale,
            )
            return
        }

        if ((isLoadingWords && words.isEmpty() && wordStudy == null) || mushafWords.isLoading) {
            Box(
                modifier = Modifier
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

        // Interactive HafsWordGrid word selector
        if (words.isNotEmpty()) {
            StudyCard(palette = palette) {
                Box(modifier = Modifier.padding(12.dp)) {
                    HafsWordGrid(
                        words = mushafWords.words.filter { it.position in orderedPositions },
                        selectedWordPosition = if (showAllWords) null else effectiveSelectedPos,
                        palette = palette,
                        language = language,
                        rewayah = rewayah,
                        showTranslation = false,
                        showTransliteration = false,
                        tajweedEnabled = tajweedEnabled,
                        fontScale = arabicScale,
                        annotatedPositions = annotatedPositions,
                        tajweedSpansProvider = { spansOf(it).orEmpty() },
                        allahNameColor = allahNameColor,
                        script = script,
                        textWeight = textSettings.weight,
                        endMarker = mushafWords.endMarker.takeIf { words.last().position in orderedPositions },
                        onWordPress = { tapped -> chooseWord(tapped.position) },
                    )
                }
            }
        }

        // Mode row: hint + "One word / Whole verse" toggle
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = strings.get("sheets:wordView.tapWord", "Tap a word to study it"),
                fontSize = 13.sp,
                fontWeight = FontWeight.Normal,
                color = palette.text.copy(alpha = 0.80f),
            )
            Surface(
                shape = RoundedCornerShape(999.dp),
                color = palette.pillBackground,
                modifier = Modifier.clickable(role = Role.Button) { onToggleShowAll(!showAllWords) },
            ) {
                Text(
                    text = if (showAllWords) {
                        strings.get("sheets:irab.showWord", "One word")
                    } else {
                        strings.get("sheets:irab.showAll", "Whole verse")
                    },
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.text,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp),
                )
            }
        }

        if (showAllWords) {
            val irabByPos = remember(wordStudy) {
                wordStudy?.irabWords?.associateBy { it.position }.orEmpty()
            }
            if (words.isEmpty() && irabByPos.isEmpty()) {
                Text(
                    text = strings.get("sheets:wordView.noWords", "Word data isn't available for this verse."),
                    fontSize = 14.sp,
                    color = palette.textTertiary,
                )
            } else {
                orderedPositions.forEach { pos ->
                    val wbw = mushafWords.words.firstOrNull { it.position == pos }
                    val irab = irabByPos[pos]
                    StudyCard(
                        palette = palette,
                        modifier = Modifier.clickable { chooseWord(pos) },
                    ) {
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(12.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text(
                                        text = wbw?.textUthmani ?: wbw?.textIndoPak ?: wordNumberLabel(pos, strings),
                                        fontFamily = arabicFontFamily,
                                        fontSize = (22f * arabicScale).sp,
                                        fontWeight = FontWeight.SemiBold,
                                        letterSpacing = 0.sp,
                                        color = palette.text,
                                    )
                                    Column(
                                        horizontalAlignment = Alignment.End,
                                        modifier = Modifier
                                            .weight(1f)
                                            .padding(start = 12.dp),
                                    ) {
                                        val meaning = wbw?.translation?.trim().orEmpty()
                                        if (aids.showTranslation && meaning.isNotEmpty()) {
                                            Text(
                                                text = meaning,
                                                fontSize = 13.sp,
                                                color = palette.textSecondary,
                                            )
                                        }
                                        Text(
                                            text = wordNumberLabel(pos, strings),
                                            fontSize = 11.5.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = palette.textTertiary,
                                        )
                                    }
                                }
                                if (irab != null) {
                                    IrabEntryList(irab, irabRefs, palette, irabFontFamily, fontScale)
                                }
                            }
                        }
                    }
                }
            }
        } else {
            val focusedWord = mushafWords.words.firstOrNull { it.position == effectiveSelectedPos }
            val focusedIrab = wordStudy?.irabWords?.firstOrNull { it.position == effectiveSelectedPos }
            val focusedMorph = remember(focusedIrab) {
                focusedIrab?.morph?.let { MorphSummary.from(it) }
            }
            val wordGharib = remember(wordStudy, effectiveSelectedPos) {
                wordStudy?.gharibEntries?.filter { e ->
                    val from = e.wordFrom ?: return@filter false
                    val to = (e.wordTo ?: from).coerceAtLeast(from)
                    effectiveSelectedPos in from..to
                }.orEmpty()
            }
            val wordRasm = remember(wordStudy, effectiveSelectedPos) {
                wordStudy?.rasmNotes?.filter { r ->
                    r.basis.isShown && effectiveSelectedPos in r.wordFrom..r.wordTo
                }.orEmpty()
            }
            val playableUrl = remember(focusedWord, rewayah) {
                focusedWord?.let { resolveWordAudioUrl(it) }
            }

            val clipControl = rememberWordClipControl(wordClip, key = verseKey to effectiveSelectedPos)

            LaunchedEffect(verseKey, effectiveSelectedPos, orderedPositions.isEmpty()) {
                if (orderedPositions.isNotEmpty()) cardReveal.show(verseKey to effectiveSelectedPos)
            }

            // Exact `WordCard.tsx` surface hierarchy: transparent outer card with hairline text@8% border
            // so inner Readings card (`text@4%`) stands out distinctly.
            Surface(
                shape = RoundedCornerShape(14.dp),
                color = Color.Transparent,
                border = BorderStroke(1.dp, palette.text.copy(alpha = 0.08f)),
                modifier = Modifier
                    .fillMaxWidth()
                    .onGloballyPositioned { cardReveal.card = it },
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 14.dp, end = 14.dp, top = 10.dp, bottom = 14.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    // 1. WordCard Header: Hafs badge, Rust Tajweed Arabic word, gloss, Play Pill (44dp min), ref
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .bringIntoViewRequester(cardReveal.header),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        if (rewayah != RewayahId.HAFS) {
                            Surface(
                                shape = RoundedCornerShape(999.dp),
                                color = palette.text.copy(alpha = 0.08f),
                            ) {
                                Text(
                                    text = rewayahShortLabel(RewayahId.HAFS),
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = palette.text,
                                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 3.dp),
                                )
                            }
                        }

                        val headerArabic = focusedWord?.textUthmani
                            ?: focusedWord?.textIndoPak
                            ?: wordNumberLabel(effectiveSelectedPos, strings)
                        val annotatedHeader = remember(
                            headerArabic,
                            tajweedEnabled,
                            rewayah,
                            palette.isDark,
                            effectiveSelectedPos,
                            mushafWords,
                            allahNameColor,
                        ) {
                            val spans = if (tajweedEnabled && rewayah == RewayahId.HAFS && focusedWord != null) {
                                spansOf(focusedWord)
                            } else {
                                emptyList()
                            }
                            val formatted = RustTajweedFormatter.formatText(
                                text = headerArabic,
                                defaultColor = palette.text,
                                isDarkMode = palette.isDark,
                                tajweedEnabled = tajweedEnabled,
                                rewayah = rewayah,
                                precomputedSpans = spans,
                            )
                            withAllahNameColor(formatted, allahNameColor)
                        }
                        val headerArabicSp = 32f * arabicScale
                        var headerLayout by remember { mutableStateOf<TextLayoutResult?>(null) }
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                            Text(
                                text = annotatedHeader,
                                style = digitalKhattTightTextStyle(
                                    fontFamily = arabicFontFamily,
                                    fontSizeSp = headerArabicSp,
                                    color = palette.text,
                                    fontWeight = FontWeight.SemiBold,
                                ),
                                onTextLayout = { headerLayout = it },
                                modifier = Modifier
                                    .trimDigitalKhattVerticalPadding(
                                        fontSizeSp = headerArabicSp,
                                        ascentEm = 0.82f,
                                        descentEm = 0.34f,
                                    )
                                    .arabicTextWeight(textSettings.weight, headerArabicSp) { headerLayout },
                            )
                        }

                        if (focusedWord != null) {
                            val tr = focusedWord.transliteration?.trim()?.takeIf { aids.showTransliteration }.orEmpty()
                            val meaning = focusedWord.translation.trim().takeIf { aids.showTranslation }.orEmpty()
                            if (tr.isNotEmpty() || meaning.isNotEmpty()) {
                                val styledGloss = remember(tr, meaning, palette.text) {
                                    buildAnnotatedString {
                                        if (tr.isNotEmpty()) {
                                            withStyle(
                                                SpanStyle(
                                                    fontStyle = FontStyle.Italic,
                                                    fontWeight = FontWeight.Normal,
                                                    color = palette.text.copy(alpha = 0.80f),
                                                ),
                                            ) {
                                                append(tr)
                                            }
                                        }
                                        if (meaning.isNotEmpty()) {
                                            if (tr.isNotEmpty()) {
                                                append(" · ")
                                            }
                                            append("“$meaning”")
                                        }
                                    }
                                }
                                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                                    Text(
                                        text = styledGloss,
                                        fontSize = 14.sp,
                                        lineHeight = 20.sp,
                                        fontWeight = FontWeight.Medium,
                                        color = palette.text,
                                        textAlign = TextAlign.Center,
                                    )
                                }
                            }
                        }

                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            if (focusedWord != null && playableUrl != null) {
                                val isPlaying = clipControl.isPlaying(focusedWord.verseKey, focusedWord.position)
                                val playLabel = strings.get("sheets:wordView.playWord", "Play the word")
                                val stateLabel = if (isPlaying) {
                                    strings.get("common:actions.pause", "Pause")
                                } else {
                                    strings.get("common:actions.play", "Play")
                                }
                                Surface(
                                    shape = RoundedCornerShape(999.dp),
                                    color = palette.text.copy(alpha = 0.08f),
                                    modifier = Modifier
                                        .heightIn(min = 44.dp)
                                        .clickable(role = Role.Button) {
                                            clipControl.toggle(focusedWord.verseKey, focusedWord.position) {
                                                onPlayWordAudio(focusedWord, playableUrl)
                                            }
                                        }
                                        .semantics {
                                            contentDescription = playLabel
                                            stateDescription = stateLabel
                                        },
                                ) {
                                    Row(
                                        modifier = Modifier.padding(horizontal = 18.dp, vertical = 10.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    ) {
                                        BayaanIconImage(
                                            icon = if (isPlaying) BayaanIcon.Pause else BayaanIcon.Play,
                                            contentDescription = null,
                                            modifier = Modifier.size(13.dp),
                                            tint = palette.text,
                                        )
                                        Text(
                                            text = stateLabel,
                                            fontSize = 14.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = palette.text,
                                        )
                                    }
                                }
                            }
                            Text(
                                text = wordReference(verseKey, effectiveSelectedPos, rewayah, strings),
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium,
                                color = palette.text.copy(alpha = 0.80f),
                            )
                        }

                        if (rewayah != RewayahId.HAFS) {
                            Text(
                                text = strings.format(
                                    "sheets:wordView.hafsNoteReadings",
                                    mapOf("rewayah" to rewayahShortLabel(rewayah)),
                                    fallback = "Meanings, audio, i'rab, morphology and rasm are for Hafs. Readings shows how ${rewayahShortLabel(rewayah)} reads it.",
                                ),
                                fontSize = 11.5.sp,
                                lineHeight = 17.sp,
                                color = palette.textTertiary,
                            )
                        }
                    }

                    // 2. Inline Qira'at / 8 Rewayat Readings
                    WordReadingsSection(
                        readings = verseReadings,
                        verseKey = verseKey,
                        wbwPosition = effectiveSelectedPos,
                        currentRewayah = rewayah,
                        currentWords = currentWords,
                        script = textSettings.script,
                        palette = palette,
                        fontScale = fontScale,
                        onViewAllVerseReadings = onOpenReadingsScreen.takeIf { readingSlots.isNotEmpty() },
                    )

                    // 3. Collapsible I'rab Grammatical Analysis Section
                    val irabFailed = wordStudy != null && wordStudy.irabWords.isEmpty() && !isLoadingWords
                    val hasIrab = focusedIrab != null && (focusedIrab.entries.isNotEmpty() || focusedIrab.agreed)
                    if (irabFailed || hasIrab) {
                        HorizontalDivider(color = palette.rowDivider)
                        CollapsibleWordStudySection(
                            title = strings.get("sheets:verseActions.irab", "I'rab"),
                            expanded = irabSectionExpanded,
                            palette = palette,
                            onToggle = { irabSectionExpanded = !irabSectionExpanded },
                        ) {
                            if (focusedIrab == null) {
                                Text(
                                    text = strings.get("sheets:irab.loadFailed", "Couldn't load the i'rab."),
                                    fontSize = 13.sp,
                                    color = palette.textTertiary,
                                )
                            } else {
                                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                                    Column(modifier = Modifier.fillMaxWidth()) {
                                        IrabEntryList(focusedIrab, irabRefs, palette, irabFontFamily, fontScale)
                                    }
                                }
                            }
                        }
                    }

                    // 4. Collapsible Morphology (`الصرف`) with Tappable Root Explorer Chip
                    if (focusedMorph != null && !focusedMorph.isEmpty) {
                        HorizontalDivider(color = palette.rowDivider)
                        CollapsibleWordStudySection(
                            title = strings.get("sheets:irab.morphology", "Morphology (ṣarf)"),
                            expanded = morphSectionExpanded,
                            palette = palette,
                            onToggle = { morphSectionExpanded = !morphSectionExpanded },
                        ) {
                            Column(
                                modifier = Modifier.fillMaxWidth(),
                                verticalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                if (!focusedMorph.root.isNullOrBlank()) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        Text(
                                            text = MORPH_ROOT_LABEL,
                                            fontSize = 12.5.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            letterSpacing = 0.sp,
                                            color = palette.textTertiary,
                                        )
                                        RootExplorerChip(
                                            root = focusedMorph.root,
                                            palette = palette,
                                            onClick = {
                                                onOpenRootSearch(focusedMorph.root, focusedMorph.lemma)
                                            },
                                        )
                                    }
                                }
                                if (!focusedMorph.lemma.isNullOrBlank()) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        Text(
                                            text = MORPH_LEMMA_LABEL,
                                            fontSize = 12.5.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            letterSpacing = 0.sp,
                                            color = palette.textTertiary,
                                        )
                                        Text(
                                            text = irabText(focusedMorph.lemma, irabRefs),
                                            fontFamily = arabicFontFamily,
                                            fontSize = 16.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            letterSpacing = 0.sp,
                                            color = palette.text,
                                        )
                                    }
                                }
                                if (focusedMorph.rest.isNotEmpty()) {
                                    // A particle has neither root nor lemma: its facts are all there is.
                                    val isHeaded = !focusedMorph.root.isNullOrBlank() || !focusedMorph.lemma.isNullOrBlank()
                                    val visibleRest = if (morphShowMore || !isHeaded) focusedMorph.rest else emptyList()
                                    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                                        Column(
                                            modifier = Modifier.fillMaxWidth(),
                                            verticalArrangement = Arrangement.spacedBy(6.dp),
                                        ) {
                                            visibleRest.forEachIndexed { idx, fact ->
                                                if (idx > 0) HorizontalDivider(color = palette.rowDivider)
                                                Row(
                                                    modifier = Modifier
                                                        .fillMaxWidth()
                                                        .padding(vertical = 3.dp),
                                                    horizontalArrangement = Arrangement.SpaceBetween,
                                                ) {
                                                    Text(
                                                        text = fact.label,
                                                        fontSize = 12.5.sp,
                                                        fontWeight = FontWeight.SemiBold,
                                                        letterSpacing = 0.sp,
                                                        color = palette.textTertiary,
                                                    )
                                                    Text(
                                                        text = irabText(fact.value, irabRefs),
                                                        fontSize = 13.5.sp,
                                                        fontWeight = FontWeight.SemiBold,
                                                        letterSpacing = 0.sp,
                                                        color = palette.text,
                                                    )
                                                }
                                            }
                                        }
                                    }
                                    if (isHeaded) {
                                        ShowMoreButton(
                                            isOpen = morphShowMore,
                                            palette = palette,
                                            onToggle = { morphShowMore = !morphShowMore },
                                        )
                                    }
                                }
                            }
                        }
                    }

                    // 5. Inline Gharib for focused word + link to full verse Gharib screen
                    if (wordGharib.isNotEmpty()) {
                        HorizontalDivider(color = palette.rowDivider)
                        InlineWordGharibSection(
                            entries = wordGharib,
                            sources = gharibSources,
                            palette = palette,
                            arabicFontFamily = arabicFontFamily,
                            fontScale = fontScale,
                            wordText = wordText,
                            onOpenAllGharib = onOpenGharibScreen,
                        )
                    }

                    // 6. Inline Rasm for focused word + link to full verse Rasm screen
                    if (wordRasm.isNotEmpty()) {
                        HorizontalDivider(color = palette.rowDivider)
                        InlineWordRasmSection(
                            notes = wordRasm,
                            sources = rasmSources,
                            palette = palette,
                            arabicFontFamily = arabicFontFamily,
                            fontScale = fontScale,
                            wordText = wordText,
                            onOpenAllRasm = onOpenRasmScreen,
                        )
                    }

                    // Quick links when verse has verse-wide Gharib / Rasm / Readings not on this specific word
                    val hasVerseWideLinks = (wordGharib.isEmpty() && wordStudy?.gharibEntries?.isNotEmpty() == true && onOpenGharibScreen != null) ||
                        (wordRasm.isEmpty() && wordStudy?.rasmNotes?.any { it.basis.isShown } == true && onOpenRasmScreen != null)
                    if (hasVerseWideLinks) {
                        HorizontalDivider(color = palette.rowDivider)
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            if (wordGharib.isEmpty() && wordStudy?.gharibEntries?.isNotEmpty() == true && onOpenGharibScreen != null) {
                                StudyJumpChip(
                                    label = "${strings.get("sheets:wordStudy.gharib.title", "Arabic meaning")} (${strings.formatNumber(wordStudy.gharibEntries.size)})",
                                    palette = palette,
                                    onClick = onOpenGharibScreen,
                                )
                            }
                            if (wordRasm.isEmpty() && wordStudy?.rasmNotes?.any { it.basis.isShown } == true && onOpenRasmScreen != null) {
                                val count = rasmUnits(wordStudy.rasmNotes).size
                                StudyJumpChip(
                                    label = "${strings.get("sheets:wordStudy.rasm.title", "Rasm")} (${strings.formatNumber(count)})",
                                    palette = palette,
                                    onClick = onOpenRasmScreen,
                                )
                            }
                        }
                    }
                }
            }
            // Bottom RTL Word Stepper bar is rendered as a pinned footer in VerseActionsSheet
        }

        Text(
            text = strings.get("sheets:irab.sources", "Word i'rab from The Quranic Treebank, checked against MASAQ."),
            fontSize = 12.sp,
            lineHeight = 20.sp,
            color = palette.textSecondary,
        )
    }
}

/** A word's i'rab entries, then the mark that both analyses agree. */
@Composable
private fun IrabEntryList(
    word: IrabWord,
    refs: IrabRefContext,
    palette: StudyPalette,
    irabFontFamily: FontFamily,
    fontScale: Float,
) {
    val strings = LocalBayaanStrings.current
    word.entries.forEach { entry ->
        IrabEntryLine(
            entry = entry,
            refs = refs,
            palette = palette,
            irabFontFamily = irabFontFamily,
            fontScale = fontScale,
        )
    }
    if (word.agreed) {
        Row(
            modifier = Modifier.padding(top = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp),
        ) {
            Icon(
                imageVector = Icons.Filled.CheckCircle,
                contentDescription = null,
                tint = palette.accent,
                modifier = Modifier.size(14.dp),
            )
            Text(
                text = strings.get("sheets:irab.agreed", "Confirmed by two independent analyses"),
                fontSize = 11.5.sp,
                letterSpacing = 0.sp,
                color = palette.accent,
            )
        }
    }
}

private fun irabText(text: String, refs: IrabRefContext): AnnotatedString =
    buildAnnotatedString { appendIrabText(text, refs) }

/** Tappable root chip (`الجذر`) that opens Root Explorer (`VerseSheetScreen.ROOT_SEARCH`). */
@Composable
internal fun RootExplorerChip(
    root: String,
    palette: StudyPalette,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    Surface(
        shape = RoundedCornerShape(999.dp),
        color = palette.accent.copy(alpha = 0.14f),
        border = BorderStroke(1.dp, palette.accent.copy(alpha = 0.35f)),
        modifier = modifier.clickable(role = Role.Button, onClick = onClick),
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 11.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(
                imageVector = Icons.Filled.Search,
                contentDescription = strings.format(
                    "sheets:wordView.morphology.searchRoot",
                    mapOf("root" to root),
                    fallback = "Search the root $root",
                ),
                tint = palette.accent,
                modifier = Modifier.size(14.dp),
            )
            Text(
                text = root,
                fontSize = 14.sp,
                fontWeight = FontWeight.Bold,
                letterSpacing = 0.sp,
                color = palette.accent,
            )
        }
    }
}

@Composable
internal fun StudyJumpChip(
    label: String,
    palette: StudyPalette,
    onClick: () -> Unit,
) {
    Surface(
        shape = RoundedCornerShape(8.dp),
        color = palette.accent.copy(alpha = 0.14f),
        modifier = Modifier.clickable(role = Role.Button, onClick = onClick),
    ) {
        Text(
            text = label,
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.accent,
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
        )
    }
}

/**
 * Loads upright `ScheherazadeNew-Regular` with matching SemiBold/Bold weights for I'rab analysis
 * (`origin/develop` `IrabContent.tsx:35-36,388-408`), falling back to [rememberScheherazadeFontFamily].
 */
@Composable
internal fun rememberIrabScheherazadeFontFamily(): FontFamily {
    val context = LocalContext.current
    val fallback = rememberScheherazadeFontFamily()
    return remember(context, fallback) {
        val appContext = context.applicationContext ?: context
        val fontsDir = File(appContext.filesDir, "bayaan_data/fonts")
        fun loadWeight(candidates: List<String>, weight: FontWeight): ComposeFont? {
            for (filename in candidates) {
                val extracted = File(fontsDir, filename)
                if (extracted.isFile && extracted.length() > 0L) {
                    runCatching { ComposeFont(file = extracted, weight = weight) }.getOrNull()?.let { return it }
                }
                val direct = File(appContext.filesDir, "fonts/$filename")
                if (direct.isFile && direct.length() > 0L) {
                    runCatching { ComposeFont(file = direct, weight = weight) }.getOrNull()?.let { return it }
                }
                runCatching {
                    appContext.assets.open("fonts/$filename").close()
                    ComposeFont(path = "fonts/$filename", assetManager = appContext.assets, weight = weight)
                }.getOrNull()?.let { return it }
            }
            return null
        }
        val loaded = listOfNotNull(
            loadWeight(listOf("ScheherazadeNew-Regular.ttf"), FontWeight.Normal),
            loadWeight(
                listOf("ScheherazadeNew-SemiBold.ttf", "ScheherazadeNew-Bold.ttf"),
                FontWeight.SemiBold,
            ),
            loadWeight(
                listOf("ScheherazadeNew-Bold.ttf", "ScheherazadeNew-SemiBold.ttf"),
                FontWeight.Bold,
            ),
        )
        if (loaded.isNotEmpty()) FontFamily(loaded) else fallback
    }
}

@Composable
private fun IrabEntryLine(
    entry: IrabEntry,
    refs: IrabRefContext,
    palette: StudyPalette,
    irabFontFamily: FontFamily,
    fontScale: Float,
) {
    val strings = LocalBayaanStrings.current
    val label = when (entry.kind) {
        IrabEntryKind.IMPLIED -> strings.get(
            "sheets:irab.implied",
            fallback = if (strings.isRtl) "مقدَّر" else "Implied",
        )
        else -> entry.label.takeIf { it.isNotBlank() }
    }
    val bodyColor = when (entry.kind) {
        IrabEntryKind.IMPLIED -> palette.text.copy(alpha = 0.75f)
        IrabEntryKind.PHRASE -> palette.text.copy(alpha = 0.82f)
        else -> palette.text
    }
    val scaled = fontScale.coerceIn(0.85f, 1.5f)
    val annotated = buildAnnotatedString {
        if (!label.isNullOrBlank()) {
            val sep = if (LATIN_CHAR_REGEX.containsMatchIn(label)) ":$LRM " else ": "
            withStyle(
                SpanStyle(
                    fontWeight = FontWeight.SemiBold,
                    color = palette.accent,
                ),
            ) {
                append(label)
                append(sep)
            }
        }
        appendIrabText(entry.text, refs)
    }

    val phraseRuleColor = palette.accent.copy(alpha = 0.45f)
    val containerModifier = when (entry.kind) {
        IrabEntryKind.PHRASE -> Modifier
            .fillMaxWidth()
            .padding(vertical = 2.dp)
            .drawBehind {
                val ruleWidth = 2.dp.toPx()
                drawRect(
                    color = phraseRuleColor,
                    topLeft = Offset(size.width - ruleWidth, 0f),
                    size = Size(ruleWidth, size.height),
                )
            }
            .absolutePadding(right = 8.dp, top = 3.dp, bottom = 3.dp)
        IrabEntryKind.ALT -> Modifier
            .fillMaxWidth()
            .padding(vertical = 3.dp)
            .background(
                color = palette.accent.copy(alpha = 0.07f),
                shape = RoundedCornerShape(8.dp),
            )
            .padding(horizontal = 8.dp, vertical = 3.dp)
        else -> Modifier
            .fillMaxWidth()
            .padding(vertical = 3.dp)
    }

    Box(modifier = containerModifier) {
        Text(
            text = annotated,
            modifier = Modifier.fillMaxWidth(),
            style = TextStyle(
                fontFamily = irabFontFamily,
                fontSize = (17f * scaled).sp,
                lineHeight = (30f * scaled).sp,
                fontWeight = FontWeight.Normal,
                fontStyle = FontStyle.Normal,
                letterSpacing = 0.sp,
                color = bodyColor,
                textAlign = TextAlign.Right,
                textDirection = TextDirection.Rtl,
            ),
        )
    }
}

@Composable
private fun CollapsibleWordStudySection(
    title: String,
    expanded: Boolean,
    palette: StudyPalette,
    onToggle: () -> Unit,
    content: @Composable () -> Unit,
) {
    Column(
        modifier = Modifier.fillMaxWidth(),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 44.dp)
                .clickable(role = Role.Button, onClick = onToggle)
                .expandable(expanded, onToggle),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = title,
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                letterSpacing = 0.sp,
                color = palette.text,
            )
            Icon(
                imageVector = if (expanded) BayaanMushafIcons.ChevronUp else BayaanMushafIcons.ChevronDown,
                contentDescription = null,
                tint = palette.textSecondary,
                modifier = Modifier.size(16.dp),
            )
        }
        if (expanded) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 4.dp),
            ) {
                content()
            }
        }
    }
}

@Composable
private fun IrabBooksPassagesView(
    booksTab: WordStudyBooksTabData?,
    fallbackPassages: List<IrabPassage>,
    isLoading: Boolean,
    rewayah: RewayahId,
    palette: StudyPalette,
    fontScale: Float,
) {
    val strings = LocalBayaanStrings.current
    val bookFont = rememberIrabScheherazadeFontFamily()
    val textScale = fontScale.coerceIn(0.85f, 1.5f)
    var expandedIds by remember { mutableStateOf<Set<Long>>(emptySet()) }

    val groups = remember(booksTab, fallbackPassages) {
        booksTab?.groups.orEmpty()
            .map { group -> group.verseKeys to group.books.flatMap { it.passages } }
            .filter { it.second.isNotEmpty() }
            .ifEmpty { if (fallbackPassages.isEmpty()) emptyList() else listOf(emptyList<VerseKey>() to fallbackPassages) }
    }
    // Which verses a page discusses is plain only when the reader selected one Hafs verse.
    val showsVerses = rewayah != RewayahId.HAFS || booksTab?.verseKeys.orEmpty().size > 1

    if (isLoading && groups.isEmpty()) {
        Box(
            modifier = Modifier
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

    if (groups.isEmpty()) {
        Text(
            text = strings.get("sheets:irab.noBooks", "These books have no passage for this verse."),
            fontSize = 14.sp,
            color = palette.textTertiary,
        )
        return
    }

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(
            text = strings.get(
                "sheets:irab.booksNote",
                "Each passage is the page of the book that discusses this verse, so it can also cover the verses around it.",
            ),
            fontSize = 12.sp,
            lineHeight = 18.sp,
            color = palette.textTertiary,
        )

        groups.forEach { (verseKeys, passages) ->
            if (showsVerses && verseKeys.isNotEmpty()) {
                Text(
                    text = hafsVerseRef(strings.localizeDigits(verseRangeLabel(verseKeys)), rewayah, strings),
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.textSecondary,
                    modifier = Modifier.semantics { heading() },
                )
            }
            passages.forEach { passage ->
                val isLong = passage.text.length > LONG_PASSAGE_CHAR_LIMIT
                val isOpen = passage.id in expandedIds
                val toggle = { expandedIds = if (isOpen) expandedIds - passage.id else expandedIds + passage.id }
                StudyCard(palette = palette) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                            Text(
                                text = passage.bookNameAr,
                                fontSize = 14.5.sp,
                                fontWeight = FontWeight.Bold,
                                letterSpacing = 0.sp,
                                color = palette.accent,
                                modifier = Modifier.fillMaxWidth(),
                            )
                            Text(
                                text = passage.authorAr,
                                fontSize = 12.sp,
                                letterSpacing = 0.sp,
                                color = palette.textSecondary,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                        passageReference(passage, strings)?.let { reference ->
                            Text(
                                text = reference,
                                fontSize = 12.sp,
                                letterSpacing = 0.sp,
                                color = palette.textSecondary,
                            )
                        }
                        HorizontalDivider(color = palette.rowDivider)
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                            Text(
                                text = if (isLong && !isOpen) {
                                    passage.text.take(LONG_PASSAGE_CHAR_LIMIT).trimEnd() + "…"
                                } else {
                                    passage.text
                                },
                                style = TextStyle(textAlign = TextAlign.Right, textDirection = TextDirection.Rtl),
                                fontFamily = bookFont,
                                fontSize = (17f * textScale).sp,
                                lineHeight = (31f * textScale).sp,
                                letterSpacing = 0.sp,
                                color = palette.text,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                        if (isLong) {
                            Box(
                                contentAlignment = Alignment.CenterStart,
                                modifier = Modifier
                                    .heightIn(min = 44.dp)
                                    .clickable(role = Role.Button, onClick = toggle)
                                    .expandable(isOpen, toggle),
                            ) {
                                Text(
                                    text = if (isOpen) {
                                        strings.get("sheets:irab.readLess", "Show less")
                                    } else {
                                        strings.get("sheets:irab.readMore", "Read more")
                                    },
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    letterSpacing = 0.sp,
                                    color = palette.accent,
                                )
                            }
                        }
                    }
                }
            }
        }

        Text(
            text = strings.get("sheets:irab.booksSources", "Text from Quranpedia (quranpedia.net)."),
            fontSize = 11.5.sp,
            color = palette.textTertiary,
        )
    }
}

/** "Vol. 1, p. 23"; null when the book gives neither. */
internal fun passageReference(passage: IrabPassage, strings: BayaanStrings): String? {
    val part = passage.part?.takeIf { it.isNotBlank() } ?: return null
    val page = passage.page?.takeIf { it.isNotBlank() } ?: return null
    // Digit by digit: a page number takes no thousands separator.
    fun digits(value: String) = value.map { if (it in '0'..'9') strings.formatNumber(it - '0') else it.toString() }.joinToString("")
    return strings.format(
        "sheets:irab.passageRef",
        mapOf("part" to digits(part), "page" to digits(page)),
        fallback = "Vol. ${digits(part)}, p. ${digits(page)}",
    )
}
