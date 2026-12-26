package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiAnnotatedHighlight
import com.bayaan.core.ffi.FfiAudioEffect
import com.bayaan.core.ffi.FfiAudioTransition
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.core.ffi.FfiFlatBookmark
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.ffi.FfiMultiVerseNote
import com.bayaan.core.ffi.FfiRemoteCapabilities
import com.bayaan.core.ffi.FfiTafseerCatalogEntry
import com.bayaan.core.ffi.FfiTranslationCatalogEntry
import com.bayaan.core.ffi.FfiVerseTafseer
import com.bayaan.core.ffi.FfiVerseTranslation
import com.bayaan.core.models.AudioSourceKind as FfiAudioSourceKind
import com.bayaan.core.models.AudioTrack as FfiAudioTrack
import com.bayaan.core.models.GharibEntry as FfiGharibEntry
import com.bayaan.core.models.IrabEntry as FfiIrabEntry
import com.bayaan.core.models.IrabEntryKind as FfiIrabEntryKind
import com.bayaan.core.models.IrabPassage as FfiIrabPassage
import com.bayaan.core.models.IrabWord as FfiIrabWord
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.LockScreenMetadata as FfiLockScreenMetadata
import com.bayaan.core.models.MorphFact as FfiMorphFact
import com.bayaan.core.models.MushafLine as FfiMushafLine
import com.bayaan.core.models.MushafLineType as FfiMushafLineType
import com.bayaan.core.models.MushafRenderer as FfiMushafRenderer
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.MushafWord as FfiMushafWord
import com.bayaan.core.models.NumberingSystem as FfiNumberingSystem
import com.bayaan.core.models.PageLayout as FfiPageLayout
import com.bayaan.core.models.PlaybackState as FfiPlaybackState
import com.bayaan.core.models.PlaybackStatus as FfiPlaybackStatus
import com.bayaan.core.models.PlayerCommand as FfiPlayerCommand
import com.bayaan.core.models.RasmBasis as FfiRasmBasis
import com.bayaan.core.models.RasmKind as FfiRasmKind
import com.bayaan.core.models.RasmNote as FfiRasmNote
import com.bayaan.core.models.RecitationStyle as FfiRecitationStyle
import com.bayaan.core.models.RepeatMode as FfiRepeatMode
import com.bayaan.core.models.RevelationPlace as FfiRevelationPlace
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.SearchHit as FfiSearchHit
import com.bayaan.core.models.SearchMatchSpan as FfiSearchMatchSpan
import com.bayaan.core.models.SimilarVerseGroup as FfiSimilarVerseGroup
import com.bayaan.core.models.SimilarVerseMatch as FfiSimilarVerseMatch
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.core.models.TextDirection as FfiTextDirection
import com.bayaan.core.models.VerseHighlight as FfiVerseHighlight
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.core.models.VerseNote as FfiVerseNote
import com.bayaan.core.models.WbwWord as FfiWbwWord
import com.bayaan.core.models.WordRange as FfiWordRange
import com.bayaan.core.models.WordStudySource as FfiWordStudySource
import com.bayaan.nativeapp.core.model.AdhkarCategory
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.DhikrItem
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.IrabEntry
import com.bayaan.nativeapp.core.model.IrabEntryKind
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.MorphFact
import com.bayaan.nativeapp.core.model.MushafLine
import com.bayaan.nativeapp.core.model.MushafLineType
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.MushafWord
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.PageLayout
import com.bayaan.nativeapp.core.model.PlaybackState
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RasmBasis
import com.bayaan.nativeapp.core.model.RasmKind
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.RecitationStyle
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.ReciterRewayah
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.model.RevelationPlace
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.SearchMatchSpan
import com.bayaan.nativeapp.core.model.SimilarVerseGroup
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseNote
import com.bayaan.nativeapp.core.model.VerseTafseer
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordRange
import com.bayaan.nativeapp.core.model.WordStudySource

// ── 1:1 Bidirectional Type Mappers (App Models <-> Rust UniFFI Models) ────────

internal fun VerseKey.toFfi(): FfiVerseKey =
    FfiVerseKey(surah = surah.toUShort(), ayah = ayah.toUShort())

internal fun FfiVerseKey.toAppModel(): VerseKey =
    VerseKey(surah = surah.toInt(), ayah = ayah.toInt())

internal fun MushafRenderer.toFfi(): FfiMushafRenderer = when (this) {
    MushafRenderer.DK_V1 -> FfiMushafRenderer.DK_V1
    MushafRenderer.DK_V2 -> FfiMushafRenderer.DK_V2
    MushafRenderer.DK_INDOPAK -> FfiMushafRenderer.DK_INDOPAK
    MushafRenderer.QCF_V2 -> FfiMushafRenderer.QCF_V2
}

internal fun FfiMushafRenderer.toAppModel(): MushafRenderer = when (this) {
    FfiMushafRenderer.DK_V1 -> MushafRenderer.DK_V1
    FfiMushafRenderer.DK_V2 -> MushafRenderer.DK_V2
    FfiMushafRenderer.DK_INDOPAK -> MushafRenderer.DK_INDOPAK
    FfiMushafRenderer.QCF_V2 -> MushafRenderer.QCF_V2
}

internal fun NumberingSystem.toFfi(): FfiNumberingSystem = when (this) {
    NumberingSystem.LATN -> FfiNumberingSystem.LATN
    NumberingSystem.ARAB -> FfiNumberingSystem.ARAB
    NumberingSystem.ARAB_EXT -> FfiNumberingSystem.ARAB_EXT
    NumberingSystem.DEVA -> FfiNumberingSystem.DEVA
    NumberingSystem.BENG -> FfiNumberingSystem.BENG
}

internal fun MushafScript.toFfi(): FfiMushafScript = when (this) {
    MushafScript.MADANI_1405 -> FfiMushafScript.MADANI1405
    MushafScript.MADANI_1421 -> FfiMushafScript.MADANI1421
    MushafScript.MADANI_1441 -> FfiMushafScript.MADANI1441
    MushafScript.INDO_PAK -> FfiMushafScript.INDO_PAK
    MushafScript.QCF_V1 -> FfiMushafScript.QCF_V1
    MushafScript.QCF_V2 -> FfiMushafScript.QCF_V2
}

internal fun FfiMushafScript.toAppModel(): MushafScript = when (this) {
    FfiMushafScript.MADANI1405 -> MushafScript.MADANI_1405
    FfiMushafScript.MADANI1421 -> MushafScript.MADANI_1421
    FfiMushafScript.MADANI1441 -> MushafScript.MADANI_1441
    FfiMushafScript.INDO_PAK -> MushafScript.INDO_PAK
    FfiMushafScript.QCF_V1 -> MushafScript.QCF_V1
    FfiMushafScript.QCF_V2 -> MushafScript.QCF_V2
}

internal fun RewayahId.toFfi(): FfiRewayahId = when (this) {
    RewayahId.HAFS -> FfiRewayahId.HAFS
    RewayahId.WARSH -> FfiRewayahId.WARSH
    RewayahId.QALUN -> FfiRewayahId.QALUN
    RewayahId.DURI -> FfiRewayahId.DURI
    RewayahId.SUSI -> FfiRewayahId.SUSI
    RewayahId.SHUBAH -> FfiRewayahId.SHUBAH
    RewayahId.QUNBUL -> FfiRewayahId.QUNBUL
    RewayahId.BAZZI -> FfiRewayahId.BAZZI
}

internal fun FfiRewayahId.toAppModel(): RewayahId = when (this) {
    FfiRewayahId.HAFS -> RewayahId.HAFS
    FfiRewayahId.WARSH -> RewayahId.WARSH
    FfiRewayahId.QALUN -> RewayahId.QALUN
    FfiRewayahId.DURI -> RewayahId.DURI
    FfiRewayahId.SUSI -> RewayahId.SUSI
    FfiRewayahId.SHUBAH -> RewayahId.SHUBAH
    FfiRewayahId.QUNBUL -> RewayahId.QUNBUL
    FfiRewayahId.BAZZI -> RewayahId.BAZZI
}

internal fun LanguageCode.toFfi(): FfiLanguageCode = when (this) {
    LanguageCode.EN -> FfiLanguageCode.EN
    LanguageCode.AR -> FfiLanguageCode.AR
    LanguageCode.ID -> FfiLanguageCode.ID
    LanguageCode.UR -> FfiLanguageCode.UR
    LanguageCode.TR -> FfiLanguageCode.TR
    LanguageCode.FR -> FfiLanguageCode.FR
    LanguageCode.BN -> FfiLanguageCode.BN
    LanguageCode.MS -> FfiLanguageCode.MS
    LanguageCode.FA -> FfiLanguageCode.FA
    LanguageCode.ES -> FfiLanguageCode.ES
    LanguageCode.DE -> FfiLanguageCode.DE
    LanguageCode.RU -> FfiLanguageCode.RU
    LanguageCode.HI -> FfiLanguageCode.HI
    LanguageCode.SW -> FfiLanguageCode.SW
    LanguageCode.HA -> FfiLanguageCode.HA
    LanguageCode.UZ -> FfiLanguageCode.UZ
    LanguageCode.BS -> FfiLanguageCode.BS
    LanguageCode.NL -> FfiLanguageCode.NL
    LanguageCode.ML -> FfiLanguageCode.ML
    LanguageCode.TA -> FfiLanguageCode.TA
}

internal fun FfiLanguageCode.toAppModel(): LanguageCode = when (this) {
    FfiLanguageCode.EN -> LanguageCode.EN
    FfiLanguageCode.AR -> LanguageCode.AR
    FfiLanguageCode.ID -> LanguageCode.ID
    FfiLanguageCode.UR -> LanguageCode.UR
    FfiLanguageCode.TR -> LanguageCode.TR
    FfiLanguageCode.FR -> LanguageCode.FR
    FfiLanguageCode.BN -> LanguageCode.BN
    FfiLanguageCode.MS -> LanguageCode.MS
    FfiLanguageCode.FA -> LanguageCode.FA
    FfiLanguageCode.ES -> LanguageCode.ES
    FfiLanguageCode.DE -> LanguageCode.DE
    FfiLanguageCode.RU -> LanguageCode.RU
    FfiLanguageCode.HI -> LanguageCode.HI
    FfiLanguageCode.SW -> LanguageCode.SW
    FfiLanguageCode.HA -> LanguageCode.HA
    FfiLanguageCode.UZ -> LanguageCode.UZ
    FfiLanguageCode.BS -> LanguageCode.BS
    FfiLanguageCode.NL -> LanguageCode.NL
    FfiLanguageCode.ML -> LanguageCode.ML
    FfiLanguageCode.TA -> LanguageCode.TA
}

internal fun FfiSurahMeta.toAppModel(): SurahMeta = SurahMeta(
    id = id.toInt(),
    name = name,
    nameArabic = nameArabic,
    translatedNameEnglish = translatedNameEnglish,
    revelationPlace = when (revelationPlace) {
        FfiRevelationPlace.MAKKAH -> RevelationPlace.MAKKAH
        FfiRevelationPlace.MADINAH -> RevelationPlace.MADINAH
    },
    revelationOrder = revelationOrder.toInt(),
    bismillahPre = bismillahPre,
    versesCount = versesCount.toInt(),
    startPage = startPage.toInt(),
    endPage = endPage.toInt(),
)

internal fun FfiMushafWord.toAppModel(): MushafWord = MushafWord(
    id = id.toLong(),
    location = location,
    verseKey = verseKey.toAppModel(),
    position = position.toInt(),
    text = text,
    isAyahEnd = isAyahEnd,
    pageNumber = pageNumber.toInt(),
    lineNumber = lineNumber.toInt(),
)

internal fun FfiMushafLine.toAppModel(): MushafLine = MushafLine(
    pageNumber = pageNumber.toInt(),
    lineNumber = lineNumber.toInt(),
    lineType = when (lineType) {
        FfiMushafLineType.AYAH -> MushafLineType.AYAH
        FfiMushafLineType.BASMALLAH -> MushafLineType.BASMALLAH
        FfiMushafLineType.SURAH_NAME -> MushafLineType.SURAH_NAME
    },
    isCentered = isCentered,
    surahNumber = surahNumber?.toInt(),
    firstWordId = firstWordId?.toLong(),
    lastWordId = lastWordId?.toLong(),
    words = words.map { it.toAppModel() },
)

internal fun FfiPageLayout.toAppModel(): PageLayout = PageLayout(
    pageNumber = pageNumber.toInt(),
    script = script.toAppModel(),
    rewayah = rewayah.toAppModel(),
    juzNumber = juzNumber?.toInt(),
    hizbNumber = hizbNumber?.toInt(),
    lines = lines.map { it.toAppModel() },
)

internal fun FfiSearchMatchSpan.toAppModel(): SearchMatchSpan =
    SearchMatchSpan(position = position.toInt(), length = length.toInt())

internal fun FfiSearchHit.toAppModel(): SearchHit = SearchHit(
    verseKey = verseKey.toAppModel(),
    verseIndex = verseIndex.toInt(),
    score = score.toInt(),
    matches = matches.map { it.toAppModel() },
    snippet = snippet,
)

internal fun FfiIrabEntry.toAppModel(): IrabEntry = IrabEntry(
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

internal fun FfiMorphFact.toAppModel(): MorphFact = MorphFact(label = label, value = value)

internal fun FfiIrabWord.toAppModel(): IrabWord = IrabWord(
    verseKey = verseKey.toAppModel(),
    position = position.toInt(),
    entries = entries.map { it.toAppModel() },
    agreed = agreed,
    morph = morph.map { it.toAppModel() },
)

internal fun FfiIrabPassage.toAppModel(): IrabPassage = IrabPassage(
    id = id.toLong(),
    bookId = bookId.toLong(),
    bookNameAr = bookNameAr,
    authorAr = authorAr,
    part = part,
    page = page,
    text = text,
)

internal fun FfiWordStudySource.toAppModel(): WordStudySource = WordStudySource(
    id = id.toLong(),
    ord = ord.toInt(),
    nameAr = nameAr,
    nameEn = nameEn,
    authorAr = authorAr,
    authorEn = authorEn,
    viaAr = viaAr,
    viaEn = viaEn,
    url = url,
    version = version,
)

internal fun FfiGharibEntry.toAppModel(): GharibEntry = GharibEntry(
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

internal fun FfiRasmNote.toAppModel(): RasmNote = RasmNote(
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

internal fun FfiWordRange.toAppModel(): WordRange =
    WordRange(from = from.toInt(), to = to.toInt())

internal fun FfiSimilarVerseMatch.toAppModel(): SimilarVerseMatch = SimilarVerseMatch(
    matchedVerseKey = matchedVerseKey.toAppModel(),
    matchedWordsCount = matchedWordsCount.toInt(),
    coverage = coverage.toInt(),
    score = score.toInt(),
    wordRanges = wordRanges.map { it.toAppModel() },
)

internal fun FfiSimilarVerseGroup.toAppModel(): SimilarVerseGroup = SimilarVerseGroup(
    sourceVerseKey = sourceVerseKey.toAppModel(),
    phraseId = phraseId?.toLong(),
    sourceFrom = sourceFrom?.toInt(),
    sourceTo = sourceTo?.toInt(),
    surahsCount = surahsCount.toInt(),
    ayahsCount = ayahsCount.toInt(),
    matches = matches.map { it.toAppModel() },
)

internal fun FfiWbwWord.toAppModel(): WbwWord = WbwWord(
    id = id.toLong(),
    verseKey = verseKey.toAppModel(),
    position = position.toInt(),
    textUthmani = textUthmani,
    textIndoPak = textIndopak,
    translation = translation,
    transliteration = transliteration,
    audioUrl = audioUrl,
)

internal fun AudioSourceKind.toFfi(): FfiAudioSourceKind = when (this) {
    AudioSourceKind.MAIN -> FfiAudioSourceKind.MAIN
    AudioSourceKind.MUSHAF -> FfiAudioSourceKind.MUSHAF
    AudioSourceKind.ADHKAR -> FfiAudioSourceKind.ADHKAR
    AudioSourceKind.AMBIENT -> FfiAudioSourceKind.AMBIENT
}

internal fun FfiAudioSourceKind.toAppModel(): AudioSourceKind = when (this) {
    FfiAudioSourceKind.MAIN -> AudioSourceKind.MAIN
    FfiAudioSourceKind.MUSHAF -> AudioSourceKind.MUSHAF
    FfiAudioSourceKind.ADHKAR -> AudioSourceKind.ADHKAR
    FfiAudioSourceKind.AMBIENT -> AudioSourceKind.AMBIENT
}

internal fun RepeatMode.toFfi(): FfiRepeatMode = when (this) {
    RepeatMode.OFF -> FfiRepeatMode.OFF
    RepeatMode.ONE -> FfiRepeatMode.ONE
    RepeatMode.ALL -> FfiRepeatMode.ALL
    RepeatMode.AYAH_RANGE -> FfiRepeatMode.AYAH_RANGE
}

internal fun FfiRepeatMode.toAppModel(): RepeatMode = when (this) {
    FfiRepeatMode.OFF -> RepeatMode.OFF
    FfiRepeatMode.ONE -> RepeatMode.ONE
    FfiRepeatMode.ALL -> RepeatMode.ALL
    FfiRepeatMode.AYAH_RANGE -> RepeatMode.AYAH_RANGE
}

internal fun FfiPlaybackStatus.toAppModel(): PlaybackStatus = when (this) {
    FfiPlaybackStatus.IDLE -> PlaybackStatus.IDLE
    FfiPlaybackStatus.LOADING -> PlaybackStatus.LOADING
    FfiPlaybackStatus.BUFFERING -> PlaybackStatus.BUFFERING
    FfiPlaybackStatus.PLAYING -> PlaybackStatus.PLAYING
    FfiPlaybackStatus.PAUSED -> PlaybackStatus.PAUSED
    FfiPlaybackStatus.ENDED -> PlaybackStatus.ENDED
    FfiPlaybackStatus.ERROR -> PlaybackStatus.ERROR
}

internal fun AudioTrack.toFfi(): FfiAudioTrack = FfiAudioTrack(
    id = id,
    source = source.toFfi(),
    title = title,
    subtitle = subtitle,
    artist = artist,
    url = url,
    localPath = localPath,
    artworkUrl = artworkUrl,
    durationMs = durationMs?.coerceAtLeast(0L)?.toULong(),
    surah = surah?.coerceIn(1, TOTAL_SURAHS)?.toUShort(),
    ayah = ayah?.coerceAtLeast(1)?.toUShort(),
    reciterId = reciterId,
    rewayahId = rewayahId,
)

internal fun FfiAudioTrack.toAppModel(): AudioTrack = AudioTrack(
    id = id,
    source = source.toAppModel(),
    title = title,
    subtitle = subtitle,
    artist = artist,
    url = url,
    localPath = localPath,
    artworkUrl = artworkUrl,
    durationMs = durationMs?.toLong(),
    surah = surah?.toInt(),
    ayah = ayah?.toInt(),
    reciterId = reciterId,
    rewayahId = rewayahId,
)

internal fun FfiPlaybackState.toAppModel(): PlaybackState = PlaybackState(
    activeSource = activeSource?.toAppModel(),
    status = status.toAppModel(),
    currentTrack = currentTrack?.toAppModel(),
    positionMs = positionMs.toLong(),
    durationMs = durationMs.toLong(),
    playbackRate = playbackRate,
    repeatMode = repeatMode.toAppModel(),
    queueIndex = queueIndex.toInt(),
    queueLen = queueLen.toInt(),
    errorMessage = errorMessage,
)

internal fun FfiRemoteCapabilities.toAppModel(): RemoteCapabilities = RemoteCapabilities(
    canPlay = canPlay,
    canPause = canPause,
    canSeek = canSeek,
    canSkipNext = canNext,
    canSkipPrevious = canPrevious,
    canStop = canStop,
)

internal fun FfiLockScreenMetadata.toAppModel(): LockScreenMetadata = LockScreenMetadata(
    source = source.toAppModel(),
    title = title,
    artist = artist,
    album = album,
    artworkUrl = artworkUrl,
    durationMs = durationMs.toLong(),
    positionMs = positionMs.toLong(),
    isPlaying = isPlaying,
    playbackRate = playbackRate,
    canSkipNext = canSkipNext,
    canSkipPrevious = canSkipPrevious,
)

internal fun FfiAudioEffect.toAppModel(): AudioEffect = when (this) {
    is FfiAudioEffect.LoadAndPlay -> AudioEffect.LoadAndPlay(
        track = track.toAppModel(),
        startPositionMs = startPositionMs.toLong(),
        autoPlay = true,
        playbackRate = playbackRate,
    )
    is FfiAudioEffect.LoadPaused -> AudioEffect.LoadAndPlay(
        track = track.toAppModel(),
        startPositionMs = startPositionMs.toLong(),
        autoPlay = false,
        playbackRate = playbackRate,
    )
    is FfiAudioEffect.Pause -> AudioEffect.Pause
    is FfiAudioEffect.Resume -> AudioEffect.Resume
    is FfiAudioEffect.SeekToMs -> AudioEffect.SeekToMs(positionMs.toLong())
    is FfiAudioEffect.Stop -> AudioEffect.Stop
    is FfiAudioEffect.SetPlaybackRate -> AudioEffect.SetPlaybackRate(rate)
    is FfiAudioEffect.SetAmbientVolume -> AudioEffect.SetAmbientVolume(
        sound = null,
        volume = volume,
        enabled = volume > 0f,
    )
    is FfiAudioEffect.UpdateLockScreen -> AudioEffect.UpdateLockScreen(
        metadata = metadata.toAppModel(),
        capabilities = capabilities.toAppModel(),
    )
    FfiAudioEffect.ClearLockScreen -> AudioEffect.ClearLockScreen
}

internal fun FfiAudioTransition.toAppModel(): AudioTransition = AudioTransition(
    state = state.toAppModel(),
    capabilities = capabilities.toAppModel(),
    lockScreen = lockScreen?.toAppModel(),
    effects = effects.map { it.toAppModel() },
)

internal fun AudioCommand.toFfiOrNull(): FfiPlayerCommand? = when (this) {
    AudioCommand.Play -> FfiPlayerCommand.Play
    AudioCommand.Pause -> FfiPlayerCommand.Pause
    AudioCommand.TogglePlayPause -> FfiPlayerCommand.TogglePlayPause
    AudioCommand.Stop, AudioCommand.Dismiss -> FfiPlayerCommand.Stop
    is AudioCommand.SeekTo -> FfiPlayerCommand.SeekTo(positionMs.coerceAtLeast(0L).toULong())
    AudioCommand.SkipNext -> FfiPlayerCommand.SkipNext
    AudioCommand.SkipPrevious -> FfiPlayerCommand.SkipPrevious
    is AudioCommand.SetRate -> FfiPlayerCommand.SetRate(rate)
    is AudioCommand.SetRepeatMode -> FfiPlayerCommand.SetRepeatMode(mode.toFfi())
    is AudioCommand.LoadQueue -> FfiPlayerCommand.LoadQueue(
        source = source.toFfi(),
        tracks = tracks.map { it.toFfi() },
        startIndex = startIndex.coerceAtLeast(0).toUInt(),
        autoPlay = autoPlay,
    )
    is AudioCommand.ActivateSource -> FfiPlayerCommand.ActivateSource(source.toFfi())
    is AudioCommand.ReleaseSource -> FfiPlayerCommand.ReleaseSource(source.toFfi())
    else -> null
}

internal fun FfiFlatBookmark.toAppModel(): Bookmark = Bookmark(
    id = id,
    verseKey = VerseKey(surahNumber.toInt(), ayahNumber.toInt()),
    pageNumber = pageNumber?.toInt(),
    label = label,
    createdAtMs = createdAtMs,
    updatedAtMs = updatedAtMs,
    rewayah = rewayahId.toAppModel(),
    anchor = verseKey,
)

internal fun FfiVerseNote.toAppModel(stored: FfiMultiVerseNote?): VerseNote {
    val key = verseKey.toAppModel()
    val anchor = stored?.verseKey ?: key.asKeyString()
    return VerseNote(
        id = id,
        verseKey = key,
        body = body,
        tags = tags,
        createdAtMs = createdAtMs,
        updatedAtMs = updatedAtMs,
        rewayah = stored?.rewayahId?.toAppModel() ?: RewayahId.HAFS,
        anchor = anchor,
        anchors = stored?.verseKeys?.ifEmpty { null } ?: listOf(anchor),
    )
}

internal fun String.toFfiHighlightColorOrNull(): FfiHighlightColor? = when (uppercase()) {
    "#FFF3B0" -> FfiHighlightColor.YELLOW
    "#B8F0C0" -> FfiHighlightColor.GREEN
    "#B0D4FF" -> FfiHighlightColor.BLUE
    "#FFD4B0" -> FfiHighlightColor.ORANGE
    "#D4B0FF" -> FfiHighlightColor.PURPLE
    else -> null
}

internal fun VerseHighlight.toFfi(): FfiVerseHighlight = FfiVerseHighlight(
    id = id,
    verseKey = verseKey.toFfi(),
    wordFrom = wordFrom?.coerceAtLeast(1)?.toUShort(),
    wordTo = wordTo?.coerceAtLeast(1)?.toUShort(),
    colorHex = colorHex,
    createdAtMs = createdAtMs,
    updatedAtMs = updatedAtMs,
)

internal fun FfiVerseHighlight.toAppModel(stored: FfiAnnotatedHighlight?): VerseHighlight {
    val key = verseKey.toAppModel()
    return VerseHighlight(
        id = id,
        verseKey = key,
        wordFrom = wordFrom?.toInt(),
        wordTo = wordTo?.toInt(),
        colorHex = colorHex,
        createdAtMs = createdAtMs,
        updatedAtMs = updatedAtMs,
        rewayah = stored?.rewayahId?.toAppModel() ?: RewayahId.HAFS,
        anchor = stored?.verseKey ?: key.asKeyString(),
    )
}

internal fun FfiTextDirection.toAppModel(): TextDirection = when (this) {
    FfiTextDirection.LTR -> TextDirection.LTR
    FfiTextDirection.RTL -> TextDirection.RTL
}

internal fun FfiRecitationStyle.toAppModel(): RecitationStyle = when (this) {
    FfiRecitationStyle.MURATTAL -> RecitationStyle.MURATTAL
    FfiRecitationStyle.MUJAWWAD -> RecitationStyle.MUJAWWAD
    FfiRecitationStyle.MUALLIM -> RecitationStyle.MUALLIM
    FfiRecitationStyle.HADR -> RecitationStyle.HADR
    FfiRecitationStyle.UNKNOWN -> RecitationStyle.UNKNOWN
}

internal fun FfiTranslationCatalogEntry.toAppModel(): TranslationEdition = TranslationEdition(
    identifier = identifier,
    language = language,
    name = name,
    englishName = englishName,
    format = "text",
    direction = direction.toAppModel(),
)

internal fun FfiTafseerCatalogEntry.toAppModel(): TafseerEdition = TafseerEdition(
    identifier = identifier,
    language = language,
    name = name,
    englishName = englishName,
    authorName = authorName.orEmpty(),
    format = "text",
    direction = direction.toAppModel(),
)

internal fun FfiVerseTranslation.toAppModel(): VerseTranslation = VerseTranslation(
    verseKey = verseKey.toAppModel(),
    editionId = editionId,
    editionName = editionName,
    text = text,
    direction = direction.toAppModel(),
    footnotes = footnotes,
    rawText = rawText.ifBlank { text },
)

internal fun FfiVerseTafseer.toAppModel(requestedKey: VerseKey): VerseTafseer = VerseTafseer(
    verseKey = requestedKey,
    editionId = editionId,
    editionName = editionName,
    authorName = authorName.orEmpty(),
    text = plainText,
    direction = direction.toAppModel(),
    rawHtml = rawHtml,
    groupVerseKey = groupVerseKey,
    fromAyah = fromAyah.toInt(),
    toAyah = toAyah.toInt(),
)

internal fun FfiAdhkarSuperCategory.toAppModel(): AdhkarCategory = AdhkarCategory(
    id = id,
    title = title,
    audioUrl = audioOverrides.values.firstOrNull(),
    broadTags = categoryIds,
    dhikrCount = itemCount.toInt(),
)

internal fun FfiDhikrEntry.toAppModel(): DhikrItem = DhikrItem(
    id = id,
    categoryId = categoryId,
    categoryName = categoryName,
    arabic = arabic,
    translation = translation,
    transliteration = transliteration,
    instruction = reference,
    repeatCount = repeatCount.toInt(),
    audioUrl = audioUrl,
    audioFile = audioFile,
    orderIndex = orderIndex.toInt(),
)

internal fun FfiCatalogRewayahStream.toAppModel(): ReciterRewayah = ReciterRewayah(
    id = id,
    reciterId = reciterId,
    name = displayName,
    rewayahId = mushafRewayah?.toAppModel(),
    style = style.toAppModel(),
    serverUrl = serverUrl,
    surahTotal = surahTotal.toInt(),
    surahList = surahList.map { it.toInt() },
    hasTimestamps = hasTimestamps,
    timestampsSurahList = timestampsSurahList.map { it.toInt() },
)

internal fun FfiCatalogReciter.toAppModel(): Reciter = Reciter(
    id = id,
    name = name,
    nameArabic = nameArabic,
    imageUrl = imageUrl,
    rewayat = rewayat.map { it.toAppModel() },
)
