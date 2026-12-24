package com.bayaan.nativeapp.ui.hifz

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.MenuBook
import androidx.compose.material.icons.outlined.Download
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.models.RecitationShownFlag
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.hifz.HifzRecitationController
import com.bayaan.nativeapp.hifz.HifzVerseRef
import com.bayaan.nativeapp.hifz.HifzWordMark
import com.bayaan.nativeapp.hifz.HifzWordMarkKind
import com.bayaan.nativeapp.hifz.HifzWordMarkStatus
import com.bayaan.nativeapp.hifz.PracticeOutcome
import com.bayaan.nativeapp.hifz.PracticeTarget
import com.bayaan.nativeapp.hifz.PracticeUiState
import com.bayaan.nativeapp.hifz.RecitationErrorCode
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.math.roundToInt

// "May have" everywhere: these are possible slips the phone heard; tajweed and harakat are a teacher's.

@Composable
internal fun ColumnScope.SheetScroll(testTag: String, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .weight(1f, fill = false)
            .verticalScroll(rememberScrollState())
            .testTag(testTag),
        verticalArrangement = Arrangement.spacedBy(12.dp),
        content = content,
    )
}

/** First use: what follow-along does, before the microphone question and the download. */
@Composable
internal fun RecitationIntroSheet(sizeMb: Int, onStart: () -> Unit, onDismiss: () -> Unit) {
    val strings = LocalBayaanStrings.current
    val title = strings.get("sheets:recitationIntro.title")
    AdaptiveActionSheet(onDismiss = onDismiss, paneLabel = title) {
        SheetScroll("recitation_intro_sheet") {
            SheetTitle(title)
            SheetPoint(Icons.AutoMirrored.Outlined.MenuBook, strings.get("sheets:recitationIntro.follows"))
            SheetPoint(Icons.Outlined.Lock, strings.get("sheets:recitationIntro.private"))
            SheetPoint(
                Icons.Outlined.Download,
                strings.format("sheets:recitationIntro.download", mapOf("size" to strings.formatNumber(sizeMb))),
            )
            SheetPoint(Icons.Outlined.Info, strings.get("sheets:recitationIntro.hafs"))
            SheetPrimaryButton(strings.get("sheets:recitationIntro.start"), onStart)
            SheetSecondaryButton(strings.get("sheets:recitationIntro.notNow"), onDismiss)
        }
    }
}

/** After a take: the ayat recited, the words marked, and what is worth checking (`RecitationSummarySheet.tsx`). */
@Composable
internal fun RecitationSummarySheet(
    recitedAyat: List<HifzVerseRef>,
    marks: List<HifzWordMark>,
    flags: List<RecitationShownFlag>,
    onShow: (HifzVerseRef) -> Unit,
    onRetry: (HifzVerseRef) -> Unit,
    onReadCorrectly: (RecitationShownFlag) -> Unit,
    onDismiss: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val title = strings.get("sheets:recitationSummary.title")
    AdaptiveActionSheet(onDismiss = onDismiss, paneLabel = title) {
        SheetScroll("recitation_summary_sheet") {
            SheetTitle(
                title = title,
                subtitle = if (recitedAyat.isEmpty()) null else ayahRange(strings, recitedAyat.first(), recitedAyat.last()),
            )
            if (marks.isEmpty() && flags.isEmpty()) {
                SheetStatus(strings.get("sheets:recitationSummary.nothing"))
            }
            for (mark in marks) {
                val verse = HifzVerseRef(mark.surah, mark.ayah)
                val show = strings.get("sheets:recitationSummary.show")
                val retry = strings.get("sheets:recitationSummary.retry")
                SummaryRow(
                    place = markPlace(strings, mark),
                    message = markMessage(strings, mark),
                    actions = listOf(show to { onShow(verse) }, retry to { onRetry(verse) }),
                )
            }
            if (flags.isNotEmpty()) {
                Text(
                    text = strings.get("sheets:recitationSummary.worthChecking"),
                    style = Bayaan.type.style(12f, FontWeight.SemiBold),
                    color = Bayaan.colors.textSecondary(0.7f),
                )
            }
            for (flag in flags) {
                val verse = HifzVerseRef(flag.surah.toInt(), flag.ayah.toInt())
                SummaryRow(
                    place = flagPlace(strings, verse.surah, verse.ayah),
                    message = flagMessage(strings, flag.kind),
                    actions = listOf(
                        strings.get("sheets:recitationSummary.show") to { onShow(verse) },
                        strings.get("sheets:recitationSummary.retry") to { onRetry(verse) },
                        strings.get("sheets:recitationSummary.readCorrectly") to { onReadCorrectly(flag) },
                    ),
                )
            }
            SheetHint(strings.get("sheets:recitationSummary.footnote"))
            SheetPrimaryButton(strings.actionDone, onDismiss)
        }
    }
}

private fun markPlace(strings: BayaanStrings, mark: HifzWordMark): String = strings.format(
    // The word of an added mark was read correctly: the extra one came before it.
    if (mark.kind == HifzWordMarkKind.ADDED) {
        "sheets:recitationSummary.addedRef"
    } else {
        "sheets:recitationSummary.wordRef"
    },
    mapOf(
        "surah" to surahName(strings, mark.surah),
        "ayah" to strings.formatNumber(mark.ayah),
        "word" to strings.formatNumber(mark.wordPosition1Based),
    ),
)

private fun markMessage(strings: BayaanStrings, mark: HifzWordMark): String = strings.get(
    "sheets:recitationSummary.markKinds." +
        if (mark.status == HifzWordMarkStatus.CORRECTED) "corrected" else mark.kind.wireValue,
)

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SummaryRow(place: String, message: String, actions: List<Pair<String, () -> Unit>>) {
    val colors = Bayaan.colors
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(colors.text(0.04f))
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(text = place, style = Bayaan.type.style(13f, FontWeight.SemiBold), color = colors.text)
        Text(text = message, style = Bayaan.type.style(14f), color = colors.textSecondary)
        FlowRow(
            modifier = Modifier.padding(top = 6.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            for ((label, onClick) in actions) {
                Text(
                    text = label,
                    style = Bayaan.type.style(13f, FontWeight.Medium),
                    color = colors.text,
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(colors.text(0.07f))
                        .clickable(role = Role.Button, onClick = onClick)
                        // Every row has the same buttons, so each says where it is.
                        .semantics { contentDescription = "$label, $place" }
                        .padding(horizontal = 12.dp, vertical = 10.dp),
                )
            }
        }
    }
}

/** A short take on one ayah: recite it from memory, then see whether anything is still worth checking. */
@Composable
internal fun RecitationPracticeSheet(
    verse: HifzVerseRef,
    controller: HifzRecitationController,
    repository: BayaanRepository,
    script: MushafScript,
    onDismiss: () -> Unit,
) {
    val state by controller.practiceState.collectAsStateWithLifecycle()
    val begin = rememberMicrophoneAccess {
        controller.startPractice(
            target = PracticeTarget(
                fromSurah = verse.surah,
                fromAyah = verse.ayah,
                toSurah = verse.surah,
                toAyah = verse.ayah,
            ),
            allowDownload = true,
        )
    }
    LaunchedEffect(verse) { begin() }
    DisposableEffect(controller) {
        onDispose { controller.closePractice() }
    }
    val title = LocalBayaanStrings.current.get("sheets:practice.title")
    AdaptiveActionSheet(onDismiss = onDismiss, paneLabel = title) {
        SheetScroll("recitation_practice_sheet") {
            RecitationPracticeContent(
                verse = verse,
                state = state,
                onTryAgain = begin,
                onDone = onDismiss,
                verseText = {
                    HafsVerseText(
                        verse = verse,
                        repository = repository,
                        script = script,
                        fontSizeSp = 20f,
                        color = Bayaan.colors.text,
                    )
                },
            )
        }
    }
}

@Composable
internal fun RecitationPracticeContent(
    verse: HifzVerseRef,
    state: PracticeUiState,
    onTryAgain: () -> Unit,
    onDone: () -> Unit,
    verseText: @Composable () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    var isPeeking by remember(verse) { mutableStateOf(false) }
    SheetTitle(strings.get("sheets:practice.title"), ayahRange(strings, verse, verse))
    SheetStatus(strings.get("sheets:practice.reciteFromMemory"))
    SheetSecondaryButton(
        strings.get(if (isPeeking) "sheets:practice.hideAyah" else "sheets:practice.showAyah"),
    ) { isPeeking = !isPeeking }
    if (isPeeking) {
        Column(Modifier.heightIn(max = 240.dp).verticalScroll(rememberScrollState())) { verseText() }
    }

    val summary = state.summary
    val tryAgain = strings.get("common:actions.tryAgain")
    when {
        summary != null -> {
            SheetStatus(strings.get("sheets:practice.verdict." + summary.outcome.key()))
            for (flag in summary.flags) {
                SheetHint(
                    strings.format(
                        "sheets:practice.flagLine",
                        mapOf(
                            "ref" to flagPlace(strings, flag.surah, flag.ayah),
                            "message" to flagMessage(strings, flag.shownKind),
                        ),
                    ),
                )
            }
            SheetPrimaryButton(tryAgain, onTryAgain)
        }
        state.errorCode != null -> {
            SheetStatus(recitationErrorText(strings, state.errorCode))
            SheetPrimaryButton(tryAgain, onTryAgain)
        }
        // The start was given up, as when the app went to the background while the models loaded.
        state.target != null && !state.isLoading && !state.isListening && !state.isPaused &&
            state.downloadProgress == null -> {
            SheetStatus(recitationErrorText(strings, RecitationErrorCode.INTERRUPTED))
            SheetPrimaryButton(tryAgain, onTryAgain)
        }
        else -> SheetWaiting(
            when {
                state.downloadProgress != null -> downloadingText(strings, state.downloadProgress)
                state.isPaused -> strings.get("sheets:whichAyah.paused")
                state.isListening -> strings.get("sheets:whichAyah.listening")
                else -> strings.get("sheets:whichAyah.loading")
            },
        )
    }
    SheetHint(strings.get("sheets:recitationSummary.footnote"))
    SheetSecondaryButton(strings.actionDone, onDone)
}

private fun PracticeOutcome.key(): String = when (this) {
    PracticeOutcome.CLEAN -> "clean"
    PracticeOutcome.FLAGGED -> "flagged"
    PracticeOutcome.PARTIAL -> "partial"
    PracticeOutcome.OTHER -> "other"
    PracticeOutcome.NOTHING -> "nothing"
}

internal fun downloadingText(strings: BayaanStrings, progress: Float): String = strings.format(
    "sheets:whichAyah.downloading",
    mapOf("percent" to strings.formatNumber((progress * 100).roundToInt())),
)
