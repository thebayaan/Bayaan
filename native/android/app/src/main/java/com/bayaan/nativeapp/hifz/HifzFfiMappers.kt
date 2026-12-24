package com.bayaan.nativeapp.hifz

import com.bayaan.core.ffi.FfiHifzAutoPageTurn
import com.bayaan.core.ffi.FfiHifzAyahSummary
import com.bayaan.core.ffi.FfiHifzJudgeAnswer
import com.bayaan.core.ffi.FfiHifzJudgePass
import com.bayaan.core.ffi.FfiHifzJudgeRequestLe
import com.bayaan.core.ffi.FfiHifzJudgeStats
import com.bayaan.core.ffi.FfiHifzJudgeStep
import com.bayaan.core.ffi.FfiHifzLifecycleState
import com.bayaan.core.ffi.FfiHifzLineWordCharSpan
import com.bayaan.core.ffi.FfiHifzMistakeKind
import com.bayaan.core.ffi.FfiHifzMistakeLogEntry
import com.bayaan.core.ffi.FfiHifzPcmStepLe
import com.bayaan.core.ffi.FfiHifzRecitedAyah
import com.bayaan.core.ffi.FfiHifzRevealedThrough
import com.bayaan.core.ffi.FfiHifzSessionSummary
import com.bayaan.core.ffi.FfiHifzStepDiffLe
import com.bayaan.core.ffi.FfiHifzStopReason
import com.bayaan.core.ffi.FfiHifzTailWindows
import com.bayaan.core.ffi.FfiHifzVerseRef
import com.bayaan.core.ffi.FfiHifzWordMark
import com.bayaan.core.ffi.FfiHifzWordMarkKind
import com.bayaan.core.ffi.FfiHifzWordMarkStatus
import com.bayaan.core.ffi.FfiHifzWordState
import com.bayaan.core.ffi.FfiHifzWordStatus
import com.bayaan.core.ffi.FfiHifzWordVisibility
import com.bayaan.core.ffi.FfiIdentifyCandidate
import com.bayaan.core.ffi.FfiIdentifyConfig
import com.bayaan.core.ffi.FfiIdentifyStatus
import com.bayaan.core.ffi.FfiIdentifySummary
import com.bayaan.core.ffi.FfiIdentifyUpdate
import com.bayaan.core.ffi.FfiIdentifyWordProgress
import com.bayaan.core.ffi.FfiPracticeCorrectionFlag
import com.bayaan.core.ffi.FfiPracticeCorrectionKind
import com.bayaan.core.ffi.FfiPracticeCorrectionSource
import com.bayaan.core.ffi.FfiPracticeMode
import com.bayaan.core.ffi.FfiPracticeOutcome
import com.bayaan.core.ffi.FfiPracticeStopReason
import com.bayaan.core.ffi.FfiPracticeSummary
import com.bayaan.core.ffi.FfiPracticeTarget
import com.bayaan.core.ffi.FfiPracticeUpdate
import com.bayaan.core.ffi.FfiTilawaEngineVersion
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.nativeapp.core.model.MushafScript

// ── FFI <-> App Model Projections (Zero Boxing) ───────────────────────────────

internal fun MushafScript.toFfi(): FfiMushafScript = when (this) {
    MushafScript.MADANI_1405 -> FfiMushafScript.MADANI1405
    MushafScript.MADANI_1421 -> FfiMushafScript.MADANI1421
    MushafScript.MADANI_1441 -> FfiMushafScript.MADANI1441
    MushafScript.INDO_PAK -> FfiMushafScript.INDO_PAK
    MushafScript.QCF_V1 -> FfiMushafScript.QCF_V1
    MushafScript.QCF_V2 -> FfiMushafScript.QCF_V2
}

private fun TilawaEngineVersion.toFfi(): FfiTilawaEngineVersion = when (this) {
    TilawaEngineVersion.V1 -> FfiTilawaEngineVersion.V1
    TilawaEngineVersion.V0 -> FfiTilawaEngineVersion.V0
}

private fun FfiTilawaEngineVersion.toAppModel(): TilawaEngineVersion = when (this) {
    FfiTilawaEngineVersion.V1 -> TilawaEngineVersion.V1
    FfiTilawaEngineVersion.V0 -> TilawaEngineVersion.V0
}

private fun FfiHifzWordStatus.toAppModel(): HifzWordStatus = when (this) {
    FfiHifzWordStatus.PENDING -> HifzWordStatus.PENDING
    FfiHifzWordStatus.REVEALED -> HifzWordStatus.REVEALED
    FfiHifzWordStatus.CURRENT -> HifzWordStatus.CURRENT
    FfiHifzWordStatus.MISTAKE -> HifzWordStatus.MISTAKE
    FfiHifzWordStatus.SKIPPED -> HifzWordStatus.SKIPPED
}

private fun FfiHifzWordVisibility.toAppModel(): HifzWordVisibility = when (this) {
    FfiHifzWordVisibility.HIDDEN -> HifzWordVisibility.HIDDEN
    FfiHifzWordVisibility.BLURRED -> HifzWordVisibility.BLURRED
    FfiHifzWordVisibility.VISIBLE -> HifzWordVisibility.VISIBLE
}

private fun FfiHifzMistakeKind.toAppModel(): HifzMistakeKind = when (this) {
    FfiHifzMistakeKind.WRONG -> HifzMistakeKind.WRONG
    FfiHifzMistakeKind.OMITTED -> HifzMistakeKind.OMITTED
    FfiHifzMistakeKind.ADDED -> HifzMistakeKind.ADDED
}

private fun FfiHifzWordMarkKind.toAppModel(): HifzWordMarkKind = when (this) {
    FfiHifzWordMarkKind.MISSED -> HifzWordMarkKind.MISSED
    FfiHifzWordMarkKind.WRONG -> HifzWordMarkKind.WRONG
    FfiHifzWordMarkKind.ADDED -> HifzWordMarkKind.ADDED
}

private fun FfiHifzWordMarkStatus.toAppModel(): HifzWordMarkStatus = when (this) {
    FfiHifzWordMarkStatus.SUSPECT -> HifzWordMarkStatus.SUSPECT
    FfiHifzWordMarkStatus.CHECKING -> HifzWordMarkStatus.CHECKING
    FfiHifzWordMarkStatus.MISTAKE -> HifzWordMarkStatus.MISTAKE
    FfiHifzWordMarkStatus.CORRECTED -> HifzWordMarkStatus.CORRECTED
    FfiHifzWordMarkStatus.NOTED -> HifzWordMarkStatus.NOTED
}

private fun HifzWordMarkStatus.toFfi(): FfiHifzWordMarkStatus = when (this) {
    HifzWordMarkStatus.SUSPECT -> FfiHifzWordMarkStatus.SUSPECT
    HifzWordMarkStatus.CHECKING -> FfiHifzWordMarkStatus.CHECKING
    HifzWordMarkStatus.MISTAKE -> FfiHifzWordMarkStatus.MISTAKE
    HifzWordMarkStatus.CORRECTED -> FfiHifzWordMarkStatus.CORRECTED
    HifzWordMarkStatus.NOTED -> FfiHifzWordMarkStatus.NOTED
}

private fun FfiHifzJudgePass.toAppModel(): HifzJudgePass = when (this) {
    FfiHifzJudgePass.FIRST_PASS -> HifzJudgePass.FIRST_PASS
    FfiHifzJudgePass.PADDED_WORD -> HifzJudgePass.PADDED_WORD
}

private fun FfiHifzJudgeAnswer.toAppModel(): HifzJudgeAnswer = when (this) {
    FfiHifzJudgeAnswer.FITS -> HifzJudgeAnswer.FITS
    FfiHifzJudgeAnswer.WRONG -> HifzJudgeAnswer.WRONG
    FfiHifzJudgeAnswer.ABSENT -> HifzJudgeAnswer.ABSENT
    FfiHifzJudgeAnswer.NEITHER -> HifzJudgeAnswer.NEITHER
}

internal fun FfiHifzLifecycleState.toAppModel(): HifzLifecycleState = when (this) {
    FfiHifzLifecycleState.IDLE -> HifzLifecycleState.IDLE
    FfiHifzLifecycleState.DOWNLOADING -> HifzLifecycleState.DOWNLOADING
    FfiHifzLifecycleState.LOADING -> HifzLifecycleState.LOADING
    FfiHifzLifecycleState.LISTENING -> HifzLifecycleState.LISTENING
    FfiHifzLifecycleState.PAUSED -> HifzLifecycleState.PAUSED
    FfiHifzLifecycleState.HELD -> HifzLifecycleState.HELD
    FfiHifzLifecycleState.STOPPING -> HifzLifecycleState.STOPPING
    FfiHifzLifecycleState.ERROR -> HifzLifecycleState.ERROR
}

internal fun FfiHifzStopReason.toAppModel(): HifzStopReason = when (this) {
    FfiHifzStopReason.USER -> HifzStopReason.USER
    FfiHifzStopReason.COMPLETED -> HifzStopReason.COMPLETED
    FfiHifzStopReason.NOT_FOUND -> HifzStopReason.NOT_FOUND
    FfiHifzStopReason.MIC_SILENT -> HifzStopReason.MIC_SILENT
    FfiHifzStopReason.INTERRUPTION -> HifzStopReason.INTERRUPTION
    FfiHifzStopReason.BACKGROUND -> HifzStopReason.BACKGROUND
    FfiHifzStopReason.SUPERSEDED -> HifzStopReason.SUPERSEDED
    FfiHifzStopReason.MODEL_REMOVED -> HifzStopReason.MODEL_REMOVED
}

internal fun FfiHifzVerseRef.toAppModel(): HifzVerseRef =
    HifzVerseRef(surah = surah.toInt(), ayah = ayah.toInt())

internal fun HifzVerseRef.toFfi(): FfiHifzVerseRef =
    FfiHifzVerseRef(surah = surah.toUShort(), ayah = ayah.toUShort())

internal fun FfiHifzWordState.toAppModel(passage: List<HifzPassageWord>): HifzWordState {
    val idx = index.toInt()
    val s = surah.toInt()
    val a = ayah.toInt()
    val w = wordInAyah.toInt()
    val matchedText = passage.getOrNull(idx)
        ?.takeIf { it.surah == s && it.ayah == a && it.wordInAyah == w }
        ?.arabicText
        ?: passage.firstOrNull { it.surah == s && it.ayah == a && it.wordInAyah == w }?.arabicText
        ?: ""
    return HifzWordState(
        index = idx,
        surah = s,
        ayah = a,
        wordInAyah = w,
        arabicText = matchedText,
        status = status.toAppModel(),
        visibility = visibility.toAppModel(),
        peeked = peeked,
    )
}

internal fun FfiHifzWordMark.toAppModel(): HifzWordMark = HifzWordMark(
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    word = word.toInt(),
    totalWords = totalWords.toInt(),
    kind = kind.toAppModel(),
    status = status.toAppModel(),
    sinceMs = sinceMs.toLong(),
)

internal fun HifzWordMark.toFfi(): FfiHifzWordMark = FfiHifzWordMark(
    surah = surah.toUShort(),
    ayah = ayah.toUShort(),
    word = word.toUShort(),
    totalWords = totalWords.toUShort(),
    kind = kind.toFfi(),
    status = status.toFfi(),
    sinceMs = sinceMs.coerceAtLeast(0L).toULong(),
)

internal fun HifzLineWordCharSpan.toFfi(): FfiHifzLineWordCharSpan = FfiHifzLineWordCharSpan(
    startChar = startChar.coerceAtLeast(0).toUInt(),
    wordEndChar = wordEndChar.coerceAtLeast(0).toUInt(),
    surah = surah.toUShort(),
    ayah = ayah.toUShort(),
    wordPosition1based = wordPosition1Based.toUShort(),
)

internal fun FfiHifzRevealedThrough.toAppModel(): HifzRevealedThrough = HifzRevealedThrough(
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    position = position.toInt(),
)

internal fun FfiHifzAutoPageTurn.toAppModel(): HifzAutoPageTurn = HifzAutoPageTurn(
    fromPage = fromPage.toInt(),
    toPage = toPage.toInt(),
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    wordInAyah = wordInAyah.toInt(),
)

internal fun FfiHifzMistakeLogEntry.toAppModel(): HifzMistakeEntry = HifzMistakeEntry(
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    wordInAyah = wordInAyah.toInt(),
    index = index.toInt(),
    kind = kind.toAppModel(),
    confidence = confidence,
    resolved = resolved,
    dismissed = dismissed,
)

private fun FfiHifzAyahSummary.toAppModel(): HifzAyahSummary = HifzAyahSummary(
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    words = words.toInt(),
    correct = correct.toInt(),
    mistakes = mistakes.toInt(),
    peeked = peeked.toInt(),
)

internal fun FfiHifzSessionSummary.toAppModel(): HifzSessionSummary = HifzSessionSummary(
    totalWords = totalWords.toInt(),
    attempted = attempted.toInt(),
    correct = correct.toInt(),
    wrong = wrong.toInt(),
    skipped = skipped.toInt(),
    peeks = peeks.toInt(),
    accuracyPercent = accuracyPercent,
    progress = progress,
    ayahs = ayahs.map { it.toAppModel() },
    mistakeLog = mistakeLog.map { it.toAppModel() },
)

internal fun FfiHifzJudgeStats.toAppModel(): HifzJudgeStats = HifzJudgeStats(
    wakes = wakes.toInt(),
    firstPasses = firstPasses.toInt(),
    paddedLooks = paddedLooks.toInt(),
    shown = shown.toInt(),
    cancelled = cancelled.toInt(),
    failedOpen = failedOpen.toInt(),
    timeouts = timeouts.toInt(),
    droppedQueueFull = droppedQueueFull.toInt(),
    pendingCount = pendingCount.toInt(),
)

private fun FfiHifzJudgeRequestLe.toAppModel(): HifzJudgeRequestLe = HifzJudgeRequestLe(
    pass = pass.toAppModel(),
    wordIndex = wordIndex.toInt(),
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    wordInAyah = wordInAyah.toInt(),
    fbankF32Le = fbankF32Le,
    fbankFrames = fbankFrames.toInt(),
    timeoutMs = timeoutMs.toLong(),
    checkId = checkId.toLong(),
    isAdded = isAdded,
)

internal fun FfiHifzPcmStepLe.toAppModel(passage: List<HifzPassageWord>): HifzPcmStepLe =
    HifzPcmStepLe(
        level = level,
        isSpeech = isSpeech,
        snrDb = snrDb,
        fbankWindowsF32Le = fbankWindowsF32Le,
        windowCount = windowCount.toInt(),
        wordUpdates = wordUpdates.map { it.toAppModel(passage) },
        judgeRequests = judgeRequests.map { it.toAppModel() },
        shouldStopReason = shouldStopReason?.toAppModel(),
    )

internal fun FfiHifzTailWindows.toAppModel(): HifzTailWindowsLe = HifzTailWindowsLe(
    fbankWindowsF32Le = fbankWindowsF32Le,
    windowCount = windowCount.toInt(),
)

internal fun FfiHifzStepDiffLe.toAppModel(passage: List<HifzPassageWord>): HifzStepDiffLe =
    HifzStepDiffLe(
        wordUpdates = wordUpdates.map { it.toAppModel(passage) },
        newMistakes = newMistakes.map { it.toAppModel() },
        judgeRequests = judgeRequests.map { it.toAppModel() },
        restartedAt = restartedAt?.toInt(),
        summary = summary.toAppModel(),
    )

internal fun FfiHifzJudgeStep.toAppModel(passage: List<HifzPassageWord>): HifzJudgeStepLe =
    HifzJudgeStepLe(
        diff = diff.toAppModel(passage),
        answer = answer.toAppModel(),
        perLetter = perLetter,
        startFrame = startFrame,
        endFrame = endFrame,
        paddedRequest = paddedRequest?.toAppModel(),
    )

private fun FfiHifzRecitedAyah.toAppModel(): HifzRecitedAyah = HifzRecitedAyah(
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    confidence = confidence,
)

internal fun IdentifyConfig.toFfi(): FfiIdentifyConfig = FfiIdentifyConfig(
    hintSurah = hintSurah?.toUShort(),
    hintAyah = hintAyah?.toUShort(),
    timeoutMs = timeoutMs.coerceAtLeast(0L).toULong(),
    engineVersion = engineVersion.toFfi(),
)

private fun FfiIdentifyStatus.toAppModel(): IdentifyStatus = when (this) {
    FfiIdentifyStatus.LISTENING -> IdentifyStatus.LISTENING
    FfiIdentifyStatus.FOUND -> IdentifyStatus.FOUND
    FfiIdentifyStatus.NOT_FOUND -> IdentifyStatus.NOT_FOUND
    FfiIdentifyStatus.STOPPED -> IdentifyStatus.STOPPED
}

private fun FfiIdentifyCandidate.toAppModel(): IdentifyCandidate = IdentifyCandidate(
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    confidence = confidence,
    matchedWords = matchedWords.toInt(),
    totalWords = totalWords.toInt(),
    twins = twins.map { it.toAppModel() },
)

private fun FfiIdentifyWordProgress.toAppModel(): IdentifyWordProgress = IdentifyWordProgress(
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    wordIndex = wordIndex.toInt(),
    totalWords = totalWords.toInt(),
    matchedIndices = matchedIndices.map { it.toInt() },
)

internal fun FfiIdentifyUpdate.toAppModel(): IdentifyUpdate = IdentifyUpdate(
    status = status.toAppModel(),
    verseCandidates = verseCandidates.map { it.toAppModel() },
    wordProgress = wordProgress?.toAppModel(),
    matched = matched?.toAppModel(),
    current = current?.toAppModel(),
    twins = twins.map { it.toAppModel() },
    elapsedMs = elapsedMs.toLong(),
)

internal fun FfiIdentifySummary.toAppModel(): IdentifySummary = IdentifySummary(
    status = status.toAppModel(),
    matched = matched?.toAppModel(),
    current = current?.toAppModel(),
    twins = twins.map { it.toAppModel() },
    candidates = candidates.map { it.toAppModel() },
    recitedAyat = recitedAyat.map { it.toAppModel() },
    timeToMatchMs = timeToMatchMs?.toLong(),
    listenedMs = listenedMs.toLong(),
    engineVersion = engineVersion.toAppModel(),
)

private fun PracticeMode.toFfi(): FfiPracticeMode = when (this) {
    PracticeMode.CORRECTION -> FfiPracticeMode.CORRECTION
    PracticeMode.TRACKING -> FfiPracticeMode.TRACKING
}

internal fun PracticeTarget.toFfi(): FfiPracticeTarget = FfiPracticeTarget(
    fromSurah = fromSurah?.toUShort(),
    fromAyah = fromAyah?.toUShort(),
    toSurah = toSurah?.toUShort(),
    toAyah = toAyah?.toUShort(),
    mode = mode.toFfi(),
    accept = accept.map { it.toFfi() },
    timeoutMs = timeoutMs.coerceAtLeast(0L).toULong(),
    dismissedFlagKeys = dismissedFlagKeys,
    engineVersion = engineVersion.toFfi(),
)

private fun FfiPracticeOutcome.toAppModel(): PracticeOutcome = when (this) {
    FfiPracticeOutcome.CLEAN -> PracticeOutcome.CLEAN
    FfiPracticeOutcome.FLAGGED -> PracticeOutcome.FLAGGED
    FfiPracticeOutcome.PARTIAL -> PracticeOutcome.PARTIAL
    FfiPracticeOutcome.OTHER -> PracticeOutcome.OTHER
    FfiPracticeOutcome.NOTHING -> PracticeOutcome.NOTHING
}

private fun FfiPracticeStopReason.toAppModel(): PracticeStopReason = when (this) {
    FfiPracticeStopReason.NOT_FOUND -> PracticeStopReason.NOT_FOUND
    FfiPracticeStopReason.COMPLETED -> PracticeStopReason.COMPLETED
    FfiPracticeStopReason.USER -> PracticeStopReason.USER
}

private fun FfiPracticeCorrectionKind.toAppModel(): PracticeCorrectionKind = when (this) {
    FfiPracticeCorrectionKind.POSSIBLE_SKIPPED_AYAH -> PracticeCorrectionKind.POSSIBLE_SKIPPED_AYAH
    FfiPracticeCorrectionKind.POSSIBLE_OMISSION -> PracticeCorrectionKind.POSSIBLE_OMISSION
    FfiPracticeCorrectionKind.POSSIBLE_SUBSTITUTION -> PracticeCorrectionKind.POSSIBLE_SUBSTITUTION
}

private fun FfiPracticeCorrectionSource.toAppModel(): PracticeCorrectionSource = when (this) {
    FfiPracticeCorrectionSource.AYAH_ORDER -> PracticeCorrectionSource.AYAH_ORDER
    FfiPracticeCorrectionSource.SIMILAR_VERSE -> PracticeCorrectionSource.SIMILAR_VERSE
    FfiPracticeCorrectionSource.WORD -> PracticeCorrectionSource.WORD
}

private fun FfiPracticeCorrectionFlag.toAppModel(): PracticeCorrectionFlag = PracticeCorrectionFlag(
    kind = kind.toAppModel(),
    shownKind = shownKind,
    surah = surah.toInt(),
    ayah = ayah.toInt(),
    word = word.toInt(),
    totalWords = totalWords.toInt(),
    source = source.toAppModel(),
    key = key,
)

internal fun FfiPracticeUpdate.toAppModel(passage: List<HifzPassageWord>): PracticeUpdate =
    PracticeUpdate(
        wordUpdates = wordUpdates.map { it.toAppModel(passage) },
        current = current?.toAppModel(),
        wordProgress = wordProgress?.toAppModel(),
        verseMatches = verseMatches.map { it.toAppModel() },
        newFlags = newFlags.map { it.toAppModel() },
        attempt = attempt.toInt(),
        completedGraceStarted = completedGraceStarted,
        shouldStopReason = shouldStopReason?.toAppModel(),
        elapsedMs = elapsedMs.toLong(),
    )

internal fun FfiPracticeSummary.toAppModel(): PracticeSummary = PracticeSummary(
    outcome = outcome.toAppModel(),
    flags = flags.map { it.toAppModel() },
    recited = recited.map { it.toAppModel() },
    attempt = attempt.toInt(),
    totalWords = totalWords.toInt(),
    correctWords = correctWords.toInt(),
    accuracyPercent = accuracyPercent,
    listenedMs = listenedMs.toLong(),
    engineVersion = engineVersion.toAppModel(),
)
