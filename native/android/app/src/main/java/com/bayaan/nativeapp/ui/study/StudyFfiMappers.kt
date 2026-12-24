package com.bayaan.nativeapp.ui.study

import com.bayaan.core.ffi.FfiAyahTheme
import com.bayaan.core.ffi.FfiIrabBookPassages
import com.bayaan.core.ffi.FfiMemberReadingOverride
import com.bayaan.core.ffi.FfiQuranLemma
import com.bayaan.core.ffi.FfiQuranRoot
import com.bayaan.core.ffi.FfiReadingGroup
import com.bayaan.core.ffi.FfiReadingGroupKind
import com.bayaan.core.ffi.FfiRootSearchHits
import com.bayaan.core.ffi.FfiSharedPhraseGroup
import com.bayaan.core.ffi.FfiTafseerInlineSpan
import com.bayaan.core.ffi.FfiTafseerSectionNode
import com.bayaan.core.ffi.FfiTafseerSpanKind
import com.bayaan.core.ffi.FfiTajweedSpan
import com.bayaan.core.ffi.FfiVerseTafseer
import com.bayaan.core.ffi.FfiVerseTranslation
import com.bayaan.core.ffi.FfiWordReadingSlot
import com.bayaan.core.ffi.FfiWordStudyWordsTab
import com.bayaan.core.models.GharibEntry as FfiGharibEntry
import com.bayaan.core.models.IrabEntry as FfiIrabEntry
import com.bayaan.core.models.IrabEntryKind as FfiIrabEntryKind
import com.bayaan.core.models.IrabPassage as FfiIrabPassage
import com.bayaan.core.models.IrabWord as FfiIrabWord
import com.bayaan.core.models.MorphFact as FfiMorphFact
import com.bayaan.core.models.RasmBasis as FfiRasmBasis
import com.bayaan.core.models.RasmKind as FfiRasmKind
import com.bayaan.core.models.RasmNote as FfiRasmNote
import com.bayaan.core.models.SearchHit as FfiSearchHit
import com.bayaan.core.models.SearchMatchSpan as FfiSearchMatchSpan
import com.bayaan.core.models.SimilarVerseMatch as FfiSimilarVerseMatch
import com.bayaan.core.models.TextDirection as FfiTextDirection
import com.bayaan.core.models.WbwWord as FfiWbwWord
import com.bayaan.core.models.WordRange as FfiWordRange
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.IrabEntry
import com.bayaan.nativeapp.core.model.IrabEntryKind
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.MorphFact
import com.bayaan.nativeapp.core.model.RasmBasis
import com.bayaan.nativeapp.core.model.RasmKind
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.SearchMatchSpan
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordRange
import com.bayaan.nativeapp.core.toAppModel

// ── Private UniFFI -> Study UI Projection Mappers ───────────────────────────────

internal fun FfiTajweedSpan.toStudySpan(): TajweedColorSpan = TajweedColorSpan(
    ruleId = ruleId.toInt(),
    colorArgb = colorArgb.toInt(),
    startChar = startChar.toInt(),
    endChar = endChar.toInt(),
)

internal fun FfiTextDirection.toStudyAppModel(): TextDirection = when (this) {
    FfiTextDirection.LTR -> TextDirection.LTR
    FfiTextDirection.RTL -> TextDirection.RTL
}

internal fun FfiVerseTranslation.toRichModel(): RichVerseTranslation = RichVerseTranslation(
    verseKey = verseKey.toAppModel(),
    editionId = editionId,
    editionName = editionName,
    language = language,
    text = text,
    direction = direction.toStudyAppModel(),
    footnotes = footnotes,
).let { TranslationFootnotes.number(it, rawText.ifBlank { text }) }

internal fun FfiTafseerSpanKind.toStudyKind(): TafseerInlineKind = when (this) {
    FfiTafseerSpanKind.TEXT -> TafseerInlineKind.TEXT
    FfiTafseerSpanKind.NARRATOR -> TafseerInlineKind.NARRATOR
    FfiTafseerSpanKind.HADITH -> TafseerInlineKind.HADITH
    FfiTafseerSpanKind.QURAN_QUOTE -> TafseerInlineKind.QURAN_QUOTE
    FfiTafseerSpanKind.REFERENCE -> TafseerInlineKind.REFERENCE
}

internal fun FfiTafseerInlineSpan.toStudySpan(): TafseerInlineSpan = TafseerInlineSpan(
    kind = kind.toStudyKind(),
    text = text,
)

internal fun FfiTafseerSectionNode.toStudyNode(): TafseerSectionNode = when (this) {
    is FfiTafseerSectionNode.Heading -> TafseerSectionNode.Heading(
        level = level.toInt(),
        text = text,
    )
    is FfiTafseerSectionNode.Paragraph -> TafseerSectionNode.Paragraph(
        spans = spans.map { it.toStudySpan() },
    )
}

internal fun FfiVerseTafseer.toRichModel(): RichVerseTafseer = RichVerseTafseer(
    editionId = editionId,
    editionName = editionName,
    authorName = authorName.orEmpty(),
    language = language,
    direction = direction.toStudyAppModel(),
    surahNumber = surahNumber.toInt(),
    fromAyah = fromAyah.toInt(),
    toAyah = toAyah.toInt(),
    groupVerseKey = groupVerseKey,
    rawHtml = rawHtml,
    plainText = plainText,
    sections = sections.map { it.toStudyNode() },
)

internal fun FfiWbwWord.toStudyAppModel(): WbwWord = WbwWord(
    id = id.toLong(),
    verseKey = verseKey.toAppModel(),
    position = position.toInt(),
    textUthmani = textUthmani,
    textIndoPak = textIndopak,
    translation = translation,
    transliteration = transliteration,
    audioUrl = null, // Never trust raw DB audio_url (includes stop marks); resolve via Rust wordAudioUrl.
)

internal fun FfiIrabEntry.toStudyAppModel(): IrabEntry = IrabEntry(
    kind = when (kind) {
        FfiIrabEntryKind.PREFIX -> IrabEntryKind.PREFIX
        FfiIrabEntryKind.STEM -> IrabEntryKind.STEM
        FfiIrabEntryKind.SUFFIX -> IrabEntryKind.SUFFIX
        FfiIrabEntryKind.IMPLIED -> IrabEntryKind.IMPLIED
        FfiIrabEntryKind.PHRASE -> IrabEntryKind.PHRASE
        FfiIrabEntryKind.ALT -> IrabEntryKind.ALT
    },
    label = label,
    text = text,
    spanFrom = spanFrom,
    spanTo = spanTo,
)

internal fun FfiMorphFact.toStudyAppModel(): MorphFact = MorphFact(label = label, value = value)

internal fun FfiIrabWord.toStudyAppModel(): IrabWord = IrabWord(
    verseKey = verseKey.toAppModel(),
    position = position.toInt(),
    entries = entries.map { it.toStudyAppModel() },
    agreed = agreed,
    morph = morph.map { it.toStudyAppModel() },
)

internal fun FfiIrabPassage.toStudyAppModel(): IrabPassage = IrabPassage(
    id = id.toLong(),
    bookId = bookId.toLong(),
    bookNameAr = bookNameAr,
    authorAr = authorAr,
    part = part,
    page = page,
    text = text,
)

internal fun FfiGharibEntry.toStudyAppModel(): GharibEntry = GharibEntry(
    verseKey = verseKey.toAppModel(),
    sourceId = sourceId.toLong(),
    ord = ord.toInt(),
    wordFrom = wordFrom?.toInt(),
    wordTo = wordTo?.toInt(),
    tier = tier.toInt(),
    headword = headword,
    gloss = gloss,
    note = note,
    part = part,
    page = page,
)

internal fun FfiRasmNote.toStudyAppModel(): RasmNote = RasmNote(
    verseKey = verseKey.toAppModel(),
    wordFrom = wordFrom.toInt(),
    wordTo = wordTo.toInt(),
    imlaei = imlaei,
    kind = when (kind) {
        FfiRasmKind.HADHF -> RasmKind.HADHF
        FfiRasmKind.ZIYADA -> RasmKind.ZIYADA
        FfiRasmKind.BADAL -> RasmKind.BADAL
        FfiRasmKind.HAMZ -> RasmKind.HAMZ
        FfiRasmKind.WASL -> RasmKind.WASL
        FfiRasmKind.FASL -> RasmKind.FASL
    },
    standard = standard,
    mushaf = mushaf,
    markFrom = markFrom?.toInt(),
    markTo = markTo?.toInt(),
    basis = when (basis) {
        FfiRasmBasis.SIGN -> RasmBasis.SIGN
        FfiRasmBasis.RULE -> RasmBasis.RULE
        FfiRasmBasis.REVIEWED -> RasmBasis.REVIEWED
        FfiRasmBasis.UNCONFIRMED -> RasmBasis.UNCONFIRMED
    },
    reviewed = reviewed,
)

internal fun FfiReadingGroup.toStudyModel(): ReadingGroup = ReadingGroup(
    kind = when (kind) {
        FfiReadingGroupKind.AS_HAFS -> ReadingGroupKind.AS_HAFS
        FfiReadingGroupKind.DIFFERS -> ReadingGroupKind.DIFFERS
        FfiReadingGroupKind.OMITTED -> ReadingGroupKind.OMITTED
    },
    text = text,
    members = members.map { it.toAppModel() },
)

internal fun FfiMemberReadingOverride.toStudyModel(): MemberReadingOverride = MemberReadingOverride(
    rewayah = rewayah.toAppModel(),
    ownText = ownText,
    silahIndices = silahIndices.map { it.toInt() },
    verseEndOverride = verseEndOverride,
    wordCountOverride = wordCountOverride?.toInt(),
)

internal fun FfiWordReadingSlot.toStudyModel(): WordReadingSlot = WordReadingSlot(
    verseKey = verseKey.toAppModel(),
    position = position.toInt(),
    wordId = wordId.toLong(),
    texts = texts,
    groups = groups.map { it.toStudyModel() },
    memberOverrides = memberOverrides.map { it.toStudyModel() },
    unnumberedBasmalaMembers = unnumberedBasmalaMembers.map { it.toAppModel() },
)

internal fun FfiWordStudyWordsTab.toStudyModel(): WordStudyWordsTabData = WordStudyWordsTabData(
    verseKey = verseKey.toAppModel(),
    wbwWords = wbwWords.map { it.toStudyAppModel() },
    irabWords = irabWords.map { it.toStudyAppModel() },
    gharibEntries = gharibEntries.map { it.toStudyAppModel() },
    rasmNotes = rasmNotes.map { it.toStudyAppModel() },
    rewayahReadings = rewayahReadings.map { it.toStudyModel() },
    transliteration = transliteration,
)

internal fun FfiIrabBookPassages.toStudyModel(): IrabBookPassagesGroup = IrabBookPassagesGroup(
    bookId = bookId.toLong(),
    bookNameAr = bookNameAr,
    authorAr = authorAr,
    passages = passages.map { it.toStudyAppModel() },
)

internal fun FfiWordRange.toStudyAppModel(): WordRange = WordRange(
    from = from.toInt(),
    to = to.toInt(),
)

internal fun FfiSimilarVerseMatch.toStudyAppModel(): SimilarVerseMatch = SimilarVerseMatch(
    matchedVerseKey = matchedVerseKey.toAppModel(),
    matchedWordsCount = matchedWordsCount.toInt(),
    coverage = coverage.toInt(),
    score = score.toInt(),
    wordRanges = wordRanges.map { it.toStudyAppModel() },
)

internal fun FfiSharedPhraseGroup.toStudyModel(): SharedPhraseGroup = SharedPhraseGroup(
    phraseId = phraseId.toLong(),
    sourceVerseKey = sourceVerseKey.toAppModel(),
    sourceFrom = sourceFrom.toInt(),
    sourceTo = sourceTo.toInt(),
    surahsCount = surahsCount.toInt(),
    ayahsCount = ayahsCount.toInt(),
    totalOccurrences = totalOccurrences.toInt(),
    matches = matches.map { it.toStudyAppModel() },
)

internal fun FfiAyahTheme.toStudyModel(): AyahThemePassage = AyahThemePassage(
    themeTitle = theme,
    surahId = surahNumber.toInt(),
    ayahFrom = ayahFrom.toInt(),
    ayahTo = ayahTo.toInt(),
    keywords = keywords,
    totalAyahs = totalAyahs.toInt(),
)

internal fun FfiQuranRoot.toStudyModel(): QuranRootSummary = QuranRootSummary(
    id = id.toLong(),
    root = root,
    words = words.toInt(),
    ayahs = ayahs.toInt(),
)

internal fun FfiQuranLemma.toStudyModel(): QuranRootLemmaSummary = QuranRootLemmaSummary(
    id = id.toLong(),
    rootId = rootId.toLong(),
    lemma = lemma,
    words = words.toInt(),
    ayahs = ayahs.toInt(),
)

internal fun FfiSearchMatchSpan.toStudyAppModel(): SearchMatchSpan = SearchMatchSpan(
    position = position.toInt(),
    length = length.toInt(),
)

internal fun FfiSearchHit.toStudyAppModel(): SearchHit = SearchHit(
    verseKey = verseKey.toAppModel(),
    verseIndex = verseIndex.toInt(),
    score = score.toInt(),
    matches = matches.map { it.toStudyAppModel() },
    snippet = snippet,
)

internal fun FfiRootSearchHits.toStudyModel(): RootSearchResult = RootSearchResult(
    root = root.toStudyModel(),
    lemmas = lemmas.map { it.toStudyModel() },
    hits = hits.map { it.toStudyAppModel() },
)
