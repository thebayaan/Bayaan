package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.WordClipStatus
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.QuranText
import com.bayaan.nativeapp.ui.theme.RealDensity
import kotlin.math.roundToInt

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
            readingSlots.filter { it.hasDifferences }.forEach { add(it.position) }
        }
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(start = 4.dp, end = 4.dp, top = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        // Exact `origin/develop` segmented tab control: Words | I'rab books (borderless outer pill + elevated active tab)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(bottom = 2.dp)
                .selectableGroup()
                .clip(RoundedCornerShape(10.dp))
                .background(palette.text.copy(alpha = 0.04f))
                .padding(3.dp),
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
                        .heightIn(min = 33.dp)
                        .selectable(selected = active, role = Role.Tab, onClick = { onSelectTab(tab) }),
                ) {
                    Box(
                        modifier = Modifier.padding(vertical = 6.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = label,
                            fontSize = 13.sp,
                            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
                            color = if (active) palette.text else palette.text.copy(alpha = 0.80f),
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
            StudyCard(palette = palette, cornerRadiusDp = 14) {
                Box(modifier = Modifier.padding(horizontal = 6.dp, vertical = 14.dp)) {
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
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 4.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = strings.get("sheets:wordView.tapWord", "Tap a word to study it"),
                fontSize = 13.sp,
                fontWeight = FontWeight.Normal,
                color = palette.text.copy(alpha = 0.80f),
                modifier = Modifier.weight(1f),
            )
            Surface(
                shape = RoundedCornerShape(999.dp),
                color = palette.pillBackground,
                modifier = Modifier
                    .heightIn(min = 30.dp)
                    .clickable(role = Role.Button) { onToggleShowAll(!showAllWords) },
            ) {
                Box(modifier = Modifier.padding(horizontal = 12.dp), contentAlignment = Alignment.Center) {
                    Text(
                        text = if (showAllWords) {
                            strings.get("sheets:irab.showWord", "One word")
                        } else {
                            strings.get("sheets:irab.showAll", "Whole verse")
                        },
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.text,
                    )
                }
            }
        }

        if (showAllWords) {
            WholeVerseIrabList(
                wordStudy = wordStudy,
                words = words,
                mushafWords = mushafWords,
                orderedPositions = orderedPositions,
                chooseWord = chooseWord,
                aids = aids,
                irabRefs = irabRefs,
                strings = strings,
                palette = palette,
                arabicFontFamily = arabicFontFamily,
                irabFontFamily = irabFontFamily,
                arabicScale = arabicScale,
                fontScale = fontScale,
            )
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
                                modifier = Modifier.align(Alignment.Start),
                            ) {
                                Text(
                                    text = rewayahShortLabel(RewayahId.HAFS),
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = palette.text,
                                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.dp),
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
                        // RN draws this word at its true size, 1.4 times the reading size.
                        val headerArabicSp = (studyArabicFontSize(arabicScale) * 1.4f).roundToInt().toFloat()
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                            RealDensity {
                                QuranText(
                                    text = annotatedHeader,
                                    color = palette.text,
                                    fontSizeSp = headerArabicSp,
                                    textWeight = textSettings.weight,
                                    style = digitalKhattTightTextStyle(
                                        fontFamily = arabicFontFamily,
                                        fontSizeSp = headerArabicSp,
                                        color = palette.text,
                                    ),
                                )
                            }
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
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            if (focusedWord != null && playableUrl != null) {
                                val clipStatus = clipControl.statusOf(focusedWord.verseKey, focusedWord.position)
                                val playLabel = strings.get("sheets:wordView.playWord", "Play the word")
                                val stateLabel = wordClipLabel(
                                    status = clipStatus,
                                    strings = strings,
                                    idle = strings.get("common:actions.play", "Play"),
                                )
                                Surface(
                                    shape = RoundedCornerShape(999.dp),
                                    color = palette.text.copy(alpha = 0.08f),
                                    modifier = Modifier
                                        .heightIn(min = 40.dp)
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
                                        modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                                    ) {
                                        if (clipStatus == WordClipStatus.LOADING) {
                                            CircularProgressIndicator(
                                                modifier = Modifier.size(13.dp),
                                                strokeWidth = 2.dp,
                                                color = palette.text,
                                            )
                                        } else {
                                            BayaanIconImage(
                                                icon = if (clipStatus == WordClipStatus.PLAYING) BayaanIcon.Pause else BayaanIcon.Play,
                                                contentDescription = null,
                                                modifier = Modifier.size(13.dp),
                                                tint = palette.text,
                                            )
                                        }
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
                                fontSize = 13.sp,
                                lineHeight = 19.sp,
                                color = palette.text.copy(alpha = 0.80f),
                                textAlign = TextAlign.Center,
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
            color = palette.text.copy(alpha = 0.80f),
            modifier = Modifier.padding(start = 4.dp, end = 4.dp, top = 8.dp),
        )
    }
}
