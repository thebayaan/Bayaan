package com.bayaan.nativeapp.ui.hifz

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.HapticFeedbackConstants
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiHifzWordMarkKind
import com.bayaan.core.ffi.FfiHifzWordMarkStatus
import com.bayaan.core.models.RecitationShownFlag
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.PageLayout
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.hifz.AppRecitation
import com.bayaan.nativeapp.hifz.HifzPassageWord
import com.bayaan.nativeapp.hifz.HifzRecitationController
import com.bayaan.nativeapp.hifz.HifzRecitationPhase
import com.bayaan.nativeapp.hifz.HifzUiState
import com.bayaan.nativeapp.hifz.HifzVerseRef
import com.bayaan.nativeapp.hifz.HifzWordMark
import com.bayaan.nativeapp.hifz.HifzWordMarkKind
import com.bayaan.nativeapp.hifz.HifzWordMarkStatus
import com.bayaan.nativeapp.hifz.RecitationErrorCode
import com.bayaan.nativeapp.hifz.RecitationRuntime
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.mushaf.RecitationModelInfo
import com.bayaan.nativeapp.ui.mushaf.toBayaanColors
import com.bayaan.nativeapp.ui.settings.SettingsConfirmDialog
import com.bayaan.nativeapp.ui.theme.LocalBayaanColors
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Follow-along as the Mushaf screen shows and drives it. */
@Stable
class MushafRecitation internal constructor(
    internal val controller: HifzRecitationController,
    val state: MushafRecitationOverlayState,
    val actions: MushafRecitationOverlayActions,
    val modelInfo: RecitationModelInfo,
    internal val startWithDownload: () -> Unit,
    /** Ends any session and deletes the downloaded models. */
    val removeModels: () -> Unit,
)

/**
 * Follow-along for the Mushaf on screen (`useRecitationFollowAlong`): points it at the open page, turns
 * the page with the reader, vibrates, reports errors, and ends the take when the Mushaf closes.
 *
 * Null in the default build, which has no recitation.
 */
@Composable
fun rememberMushafRecitation(
    repository: BayaanRepository,
    currentPage: Int,
    script: MushafScript,
    rewayah: RewayahId,
    onTurnPage: (Int) -> Unit,
): MushafRecitation? {
    val context = LocalContext.current
    val recitation = remember(context) { RecitationRuntime.of(context) } ?: return null
    return rememberMushafRecitation(recitation, repository, currentPage, script, rewayah, onTurnPage)
}

@Composable
private fun rememberMushafRecitation(
    recitation: AppRecitation,
    repository: BayaanRepository,
    currentPage: Int,
    script: MushafScript,
    rewayah: RewayahId,
    onTurnPage: (Int) -> Unit,
): MushafRecitation {
    val controller = recitation.controller
    val context = LocalContext.current
    val view = LocalView.current
    val strings = LocalBayaanStrings.current
    val scope = rememberCoroutineScope()
    val latestOnTurnPage by rememberUpdatedState(onTurnPage)

    // The controller speaks ten times a second while it listens; the page only needs what it draws.
    val overlay by remember(controller) {
        controller.uiState.map { it.toOverlayState() }.distinctUntilChanged().flowOn(Dispatchers.Default)
    }.collectAsStateWithLifecycle(remember(controller) { controller.uiState.value.toOverlayState() })
    val isLocked by remember(controller) {
        controller.uiState.map { it.isLocked }.distinctUntilChanged()
    }.collectAsStateWithLifecycle(remember(controller) { controller.uiState.value.isLocked })
    val errorCode by remember(controller) {
        controller.uiState.map { it.errorCode }.distinctUntilChanged()
    }.collectAsStateWithLifecycle(remember(controller) { controller.uiState.value.errorCode })
    val state = remember(overlay, isLocked, strings) {
        overlay.copy(statusLabel = overlay.statusLabel(strings, isLocked))
    }

    LaunchedEffect(controller, repository, currentPage, script, rewayah) {
        if (rewayah != RewayahId.HAFS) return@LaunchedEffect
        val words = try {
            repository.getMushafPage(currentPage, script, RewayahId.HAFS).passageWords()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            emptyList()
        }
        controller.setOpenPage(currentPage, words, script)
    }
    LaunchedEffect(controller, rewayah) {
        // Another rewayah's page has no microphone controls, so nothing could stop the take there.
        if (rewayah != RewayahId.HAFS) controller.handleDidLeaveMushaf()
    }
    LaunchedEffect(controller) {
        controller.pageTurns.collect { latestOnTurnPage(it.toPage) }
    }
    LaunchedEffect(controller, view) {
        controller.mistakeHaptics.collect {
            view.performHapticFeedback(
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    HapticFeedbackConstants.REJECT
                } else {
                    HapticFeedbackConstants.LONG_PRESS
                },
            )
        }
    }
    LaunchedEffect(controller, errorCode) {
        val message = when (errorCode) {
            // MushafRecitationSheets asks about the microphone.
            null, RecitationErrorCode.PERMISSION -> return@LaunchedEffect
            RecitationErrorCode.MIC -> strings.get("reader:recitation.errorMicSilent")
            RecitationErrorCode.INTERRUPTED -> strings.get("reader:recitation.errorInterruption")
            RecitationErrorCode.DOWNLOAD, RecitationErrorCode.OTHER -> recitationErrorText(strings, errorCode)
        }
        controller.clearError()
        val title = strings.get("reader:recitation.stoppedTitle")
        Toast.makeText(context, "$title\n$message", Toast.LENGTH_LONG).show()
    }
    DisposableEffect(controller) {
        controller.handleDidEnterMushaf()
        onDispose {
            if (context.findActivity()?.isChangingConfigurations != true) controller.handleDidLeaveMushaf()
        }
    }

    val startWithDownload = rememberMicrophoneAccess { controller.startRecitation(allowDownload = true) }
    var filesVersion by remember { mutableStateOf(0) }
    val modelInfo = remember(recitation, overlay.status, overlay.downloadProgress, filesVersion) {
        RecitationModelInfo(
            isDownloaded = recitation.models.isDownloaded(includeSecondLook = true),
            sizeMb = recitation.models.sizeMb(includeSecondLook = true),
            downloadProgress = overlay.downloadProgress
                .takeIf { overlay.status == MushafRecitationStatus.DOWNLOADING },
        )
    }
    val actions = remember(controller, repository, startWithDownload) {
        object : MushafRecitationOverlayActions {
            override fun onToggleMic(currentPage: Int) {
                when (controller.uiState.value.toOverlayState().status) {
                    MushafRecitationStatus.LISTENING, MushafRecitationStatus.PAUSED -> controller.stopRecitation()
                    MushafRecitationStatus.DOWNLOADING, MushafRecitationStatus.LOADING -> Unit
                    MushafRecitationStatus.OFF, MushafRecitationStatus.ERROR ->
                        if (recitation.models.isDownloaded(includeSecondLook = true)) {
                            startWithDownload()
                        } else {
                            controller.openModelDownloadSheet()
                        }
                }
            }

            override fun onPeekWord(currentPage: Int) = controller.peekNextWord()
            override fun onPeekAyah(currentPage: Int) = controller.peekNextAyah()

            override fun onMistakeMarkTap(mark: MushafRecitationWordMark) {
                controller.holdRecitationTracking()
            }

            override fun onMistakeSheetClosed() = controller.releaseRecitationTracking()

            override fun onDismissMistake(mark: MushafRecitationWordMark) = controller.dismissMistake(
                wordIndex = -1,
                surah = mark.surah,
                ayah = mark.ayah,
                wordPosition1Based = mark.wordPosition1Based,
                kind = when (mark.kind) {
                    FfiHifzWordMarkKind.MISSED -> HifzWordMarkKind.MISSED
                    FfiHifzWordMarkKind.WRONG -> HifzWordMarkKind.WRONG
                    FfiHifzWordMarkKind.ADDED -> HifzWordMarkKind.ADDED
                },
            )

            override fun onStop() = controller.stopRecitation()

            override fun onToggleHideText() {
                val isHidden = controller.uiState.value.hideText
                scope.launch { repository.updateAppSettings(appSettingsPatch(recitationHideText = !isHidden)) }
            }
        }
    }
    val removeModels = remember(recitation) {
        {
            scope.launch {
                withContext(NonCancellable + Dispatchers.IO) {
                    controller.releaseModels()
                    recitation.models.remove()
                }
                filesVersion += 1
            }
            Unit
        }
    }
    return remember(controller, state, actions, modelInfo, startWithDownload, removeModels) {
        MushafRecitation(controller, state, actions, modelInfo, startWithDownload, removeModels)
    }
}

/** What the recitation sheets need to know, without the parts that change with every sound. */
private data class SheetsState(
    val showsIntro: Boolean,
    val showsSummary: Boolean,
    val isMicrophoneOff: Boolean,
    val recitedAyat: List<HifzVerseRef>,
    val marks: List<HifzWordMark>,
    val flags: List<RecitationShownFlag>,
)

private fun HifzUiState.toSheetsState() = SheetsState(
    showsIntro = showModelDownloadSheet,
    showsSummary = showSummarySheet,
    isMicrophoneOff = errorCode == RecitationErrorCode.PERMISSION,
    recitedAyat = if (showSummarySheet) recitedAyat else emptyList(),
    marks = if (showSummarySheet) activeMarks else emptyList(),
    flags = if (showSummarySheet) shownFlags else emptyList(),
)

/** The intro, the microphone question, the summary after a take and practice from it. */
@Composable
fun MushafRecitationSheets(
    recitation: MushafRecitation,
    repository: BayaanRepository,
    script: MushafScript,
    themeSpec: ReadingThemeSpec,
    onShowVerse: (VerseKey) -> Unit,
) {
    val controller = recitation.controller
    val context = LocalContext.current
    val strings = LocalBayaanStrings.current
    val state by remember(controller) {
        controller.uiState.map { it.toSheetsState() }.distinctUntilChanged()
    }.collectAsStateWithLifecycle(remember(controller) { controller.uiState.value.toSheetsState() })
    var practiceVerse by remember { mutableStateOf<HifzVerseRef?>(null) }

    CompositionLocalProvider(LocalBayaanColors provides themeSpec.toBayaanColors()) {
        if (state.showsIntro) {
            RecitationIntroSheet(
                sizeMb = recitation.modelInfo.sizeMb,
                onStart = {
                    controller.dismissModelDownloadSheet()
                    recitation.startWithDownload()
                },
                onDismiss = controller::dismissModelDownloadSheet,
            )
        }
        if (state.isMicrophoneOff) {
            SettingsConfirmDialog(
                title = strings.get("reader:recitation.micOffTitle"),
                message = strings.get("reader:recitation.micPermission"),
                confirmLabel = strings.get("reader:recitation.openSettings"),
                cancelLabel = strings.get("reader:recitation.notNow"),
                destructive = false,
                onConfirm = {
                    controller.clearError()
                    context.openAppSettings()
                },
                onDismiss = controller::clearError,
            )
        }
        if (state.showsSummary) {
            RecitationSummarySheet(
                recitedAyat = state.recitedAyat,
                marks = state.marks,
                flags = state.flags,
                onShow = { verse ->
                    controller.dismissSummarySheet()
                    onShowVerse(VerseKey(verse.surah, verse.ayah))
                },
                onRetry = { verse ->
                    controller.dismissSummarySheet()
                    practiceVerse = verse
                },
                onReadCorrectly = controller::dismissShownFlag,
                onDismiss = controller::dismissSummarySheet,
            )
        }
        practiceVerse?.let { verse ->
            RecitationPracticeSheet(
                verse = verse,
                controller = controller,
                repository = repository,
                script = script,
                onDismiss = { practiceVerse = null },
            )
        }
    }
}

/**
 * Asks for the microphone if needed, then calls [onAnswer]. It is called after a refusal too: the
 * controller then reports the missing permission.
 */
@Composable
internal fun rememberMicrophoneAccess(onAnswer: () -> Unit): () -> Unit {
    val latestOnAnswer by rememberUpdatedState(onAnswer)
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
        latestOnAnswer()
    }
    // Answers at once when the permission is there already.
    return remember(launcher) { { launcher.launch(Manifest.permission.RECORD_AUDIO) } }
}

internal fun Context.openAppSettings() {
    val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    runCatching { startActivity(intent) }
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

/** The words of a page in reading order, with Tilawa's 0-based word indexes. */
internal fun PageLayout.passageWords(): List<HifzPassageWord> = lines
    .flatMap { it.words }
    .filterNot { it.isAyahEnd }
    .map { HifzPassageWord(it.verseKey.surah, it.verseKey.ayah, it.position - 1, it.text) }

/** What the page and the bar draw. The status line is worded separately, see [statusLabel]. */
internal fun HifzUiState.toOverlayState(): MushafRecitationOverlayState = MushafRecitationOverlayState(
    status = when (phase) {
        HifzRecitationPhase.DOWNLOADING -> MushafRecitationStatus.DOWNLOADING
        HifzRecitationPhase.LOADING_ENGINE -> MushafRecitationStatus.LOADING
        HifzRecitationPhase.LISTENING -> MushafRecitationStatus.LISTENING
        HifzRecitationPhase.PAUSED -> MushafRecitationStatus.PAUSED
        HifzRecitationPhase.ERROR -> MushafRecitationStatus.ERROR
        HifzRecitationPhase.IDLE,
        HifzRecitationPhase.UNAVAILABLE,
        HifzRecitationPhase.MODELS_REQUIRED,
        HifzRecitationPhase.COMPLETED,
        -> MushafRecitationStatus.OFF
    },
    hideText = hideText,
    revealedThrough = revealedThrough?.let { MushafRecitationRevealCursor(it.surah, it.ayah, it.position) },
    activeWord = currentWord?.let { MushafRecitationActiveWord(it.surah, it.ayah, it.word, it.totalWords) },
    recitedVerseKeys = recitedAyat.mapTo(LinkedHashSet()) { "${it.surah}:${it.ayah}" },
    marks = activeMarks.map { it.toOverlayMark() },
    downloadProgress = downloadProgress,
    flaggedVerseKeys = shownFlags
        .filter { it.kind == "skippedAyah" || it.kind == "similarAyah" }
        .mapTo(LinkedHashSet()) { "${it.surah}:${it.ayah}" },
)

private fun HifzWordMark.toOverlayMark() = MushafRecitationWordMark(
    surah = surah,
    ayah = ayah,
    wordIndex0Based = word,
    totalWords = totalWords,
    kind = when (kind) {
        HifzWordMarkKind.MISSED -> FfiHifzWordMarkKind.MISSED
        HifzWordMarkKind.WRONG -> FfiHifzWordMarkKind.WRONG
        HifzWordMarkKind.ADDED -> FfiHifzWordMarkKind.ADDED
    },
    status = when (status) {
        HifzWordMarkStatus.SUSPECT -> FfiHifzWordMarkStatus.SUSPECT
        HifzWordMarkStatus.CHECKING -> FfiHifzWordMarkStatus.CHECKING
        HifzWordMarkStatus.MISTAKE -> FfiHifzWordMarkStatus.MISTAKE
        HifzWordMarkStatus.CORRECTED -> FfiHifzWordMarkStatus.CORRECTED
        HifzWordMarkStatus.NOTED -> FfiHifzWordMarkStatus.NOTED
    },
    sinceMs = sinceMs,
)

/** "Getting ready…", "Finding your place…" or "Ya-Sin 36:4" (`useRecitationStatusText`). */
internal fun MushafRecitationOverlayState.statusLabel(strings: BayaanStrings, isLocked: Boolean): String? {
    val word = activeWord
    return when (status) {
        MushafRecitationStatus.LOADING -> strings.get("reader:recitation.gettingReady")
        MushafRecitationStatus.PAUSED -> strings.get("reader:recitation.paused")
        MushafRecitationStatus.LISTENING -> if (!isLocked || word == null) {
            strings.get("reader:recitation.findingPlace")
        } else {
            strings.format(
                "reader:recitation.barLabel",
                mapOf(
                    "surah" to surahName(strings, word.surah),
                    "verseKey" to "${strings.formatNumber(word.surah)}:${strings.formatNumber(word.ayah)}",
                ),
            )
        }
        MushafRecitationStatus.OFF, MushafRecitationStatus.DOWNLOADING, MushafRecitationStatus.ERROR -> null
    }
}
