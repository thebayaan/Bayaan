package com.bayaan.nativeapp.ui.hifz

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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Download
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.hifz.AppRecitation
import com.bayaan.nativeapp.hifz.HifzVerseRef
import com.bayaan.nativeapp.hifz.IdentifyStatus
import com.bayaan.nativeapp.hifz.IdentifyUiState
import com.bayaan.nativeapp.hifz.RecitationErrorCode
import com.bayaan.nativeapp.hifz.RecitationRuntime
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.launch

/** Places worded the same that are shown as chips; the rest are counted. */
private const val TWIN_CHIPS = 3

/** Long ayat scroll inside this share of the screen, so the buttons stay in view. */
private const val AYAH_MAX_HEIGHT_SHARE = 0.35f

/**
 * Which ayah? (`WhichAyahSheet.tsx`): listens and names the ayah being recited, by the reader or anyone
 * nearby, then offers to open or play it. Opened by Recite to search, which only the opt-in build shows.
 */
@Composable
fun WhichAyahSheet(
    repository: BayaanRepository,
    playerBridge: PlayerBridge,
    onOpenVerse: (VerseKey) -> Unit,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val recitation = remember(context) { RecitationRuntime.of(context) }
    if (recitation == null) {
        LaunchedEffect(Unit) { onDismiss() }
        return
    }
    WhichAyahSheet(recitation, repository, playerBridge, onOpenVerse, onDismiss)
}

@Composable
private fun WhichAyahSheet(
    recitation: AppRecitation,
    repository: BayaanRepository,
    playerBridge: PlayerBridge,
    onOpenVerse: (VerseKey) -> Unit,
    onDismiss: () -> Unit,
) {
    val controller = recitation.controller
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val state by controller.identifyState.collectAsStateWithLifecycle()
    val prefs by repository.observePreferences().collectAsStateWithLifecycle()
    var asksFirst by remember { mutableStateOf(!recitation.models.isDownloaded(includeSecondLook = false)) }
    var hasStarted by remember { mutableStateOf(false) }
    val begin = rememberMicrophoneAccess {
        controller.startWhichAyah(allowDownload = true)
        hasStarted = true
    }
    LaunchedEffect(asksFirst) { if (!asksFirst) begin() }
    DisposableEffect(controller) {
        onDispose { controller.closeWhichAyah() }
    }

    fun open(ayah: HifzVerseRef, isPlaying: Boolean) {
        scope.launch {
            controller.closeWhichAyah().join()
            onDismiss()
            val verse = VerseKey(ayah.surah, ayah.ayah)
            onOpenVerse(verse)
            if (isPlaying) {
                val lastAyah = RustQuranMetadata.maxAyahForSurah(ayah.surah) ?: ayah.ayah
                playerBridge.dispatch(
                    AudioCommand.PlayMushafFromVerse(
                        start = verse,
                        rangeStart = verse,
                        rangeEnd = VerseKey(ayah.surah, lastAyah),
                    ),
                )
            }
        }
    }

    val strings = LocalBayaanStrings.current
    val title = strings.get("sheets:whichAyah.title")
    AdaptiveActionSheet(onDismiss = onDismiss, paneLabel = title) {
        SheetScroll("which_ayah_sheet") {
            SheetTitle(title)
            if (asksFirst) {
                SheetPoint(Icons.Outlined.Lock, strings.get("sheets:whichAyah.intro.onDevice"))
                SheetPoint(
                    Icons.Outlined.Download,
                    strings.format(
                        "sheets:whichAyah.intro.download",
                        mapOf("size" to strings.formatNumber(recitation.models.sizeMb(includeSecondLook = false))),
                    ),
                )
                SheetPoint(Icons.Outlined.Info, strings.get("sheets:whichAyah.intro.hafs"))
                SheetPrimaryButton(strings.get("sheets:whichAyah.intro.start")) { asksFirst = false }
                SheetSecondaryButton(strings.get("sheets:whichAyah.intro.notNow"), onDismiss)
            } else {
                WhichAyahContent(
                    state = if (hasStarted) state else IdentifyUiState(isLoading = true),
                    canPlay = prefs.rewayah == RewayahId.HAFS,
                    onOpen = { open(it, isPlaying = false) },
                    onPlay = { open(it, isPlaying = true) },
                    onRetry = begin,
                    onOpenSettings = { context.openAppSettings() },
                    ayahText = { ayah ->
                        HafsVerseText(
                            verse = ayah,
                            repository = repository,
                            script = prefs.mushafScript,
                            fontSizeSp = 22f,
                            color = Bayaan.colors.text,
                        )
                    },
                )
            }
        }
    }
}

@Composable
internal fun WhichAyahContent(
    state: IdentifyUiState,
    canPlay: Boolean,
    onOpen: (HifzVerseRef) -> Unit,
    onPlay: (HifzVerseRef) -> Unit,
    onRetry: () -> Unit,
    onOpenSettings: () -> Unit,
    ayahText: @Composable (HifzVerseRef) -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val tryAgain = strings.get("common:actions.tryAgain")
    val shown = state.current ?: state.matched
    when {
        state.downloadProgress != null -> SheetWaiting(downloadingText(strings, state.downloadProgress))
        state.isLoading -> SheetWaiting(strings.get("sheets:whichAyah.loading"))
        state.errorCode != null -> {
            SheetStatus(recitationErrorText(strings, state.errorCode))
            if (state.errorCode == RecitationErrorCode.PERMISSION) {
                SheetPrimaryButton(strings.get("sheets:whichAyah.openSettings"), onOpenSettings)
            } else {
                SheetPrimaryButton(tryAgain, onRetry)
            }
        }
        state.isPaused -> Listening(BayaanIcon.Pause, strings.get("sheets:whichAyah.paused"), hint = null)
        state.matched != null && shown != null -> FoundAyah(state, shown, canPlay, onOpen, onPlay, onRetry, ayahText)
        state.isListening -> Listening(
            icon = BayaanIcon.Microphone,
            status = strings.get("sheets:whichAyah.listening"),
            hint = strings.get("sheets:whichAyah.listeningHint"),
        )
        state.status == IdentifyStatus.NOT_FOUND -> {
            SheetStatus(strings.get("sheets:whichAyah.notFound"))
            SheetHint(strings.get("sheets:whichAyah.notFoundHint"))
            SheetPrimaryButton(tryAgain, onRetry)
        }
        else -> {
            SheetStatus(strings.get("sheets:whichAyah.stopped"))
            SheetPrimaryButton(strings.get("sheets:whichAyah.listenAgain"), onRetry)
        }
    }
}

@Composable
private fun Listening(icon: BayaanIcon, status: String, hint: String?) {
    Column(
        modifier = Modifier.fillMaxWidth().padding(vertical = 12.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Box(
            modifier = Modifier.size(72.dp).clip(CircleShape).background(Bayaan.colors.text(0.06f)),
            contentAlignment = Alignment.Center,
        ) {
            BayaanIconImage(
                icon = icon,
                contentDescription = null,
                modifier = Modifier.size(28.dp),
                tint = Bayaan.colors.text,
            )
        }
        SheetStatus(status)
        if (hint != null) SheetHint(hint)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FoundAyah(
    state: IdentifyUiState,
    ayah: HifzVerseRef,
    canPlay: Boolean,
    onOpen: (HifzVerseRef) -> Unit,
    onPlay: (HifzVerseRef) -> Unit,
    onRetry: () -> Unit,
    ayahText: @Composable (HifzVerseRef) -> Unit,
) {
    val strings = LocalBayaanStrings.current
    SheetStatus(
        strings.format(
            "sheets:whichAyah.ayahHeading",
            mapOf("surah" to surahName(strings, ayah.surah), "ayah" to strings.formatNumber(ayah.ayah)),
        ),
    )
    val maxTextHeight = (LocalConfiguration.current.screenHeightDp * AYAH_MAX_HEIGHT_SHARE).dp
    Column(Modifier.heightIn(max = maxTextHeight).verticalScroll(rememberScrollState())) { ayahText(ayah) }
    if (state.twins.isNotEmpty()) {
        SheetHint(strings.get("sheets:whichAyah.twinsTitle"))
        FlowRow(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            for (twin in state.twins.take(TWIN_CHIPS)) {
                Chip("${strings.formatNumber(twin.surah)}:${strings.formatNumber(twin.ayah)}") { onOpen(twin) }
            }
            if (state.twins.size > TWIN_CHIPS) {
                val more = strings.formatNumber(state.twins.size - TWIN_CHIPS)
                Chip(strings.format("sheets:whichAyah.twinsMore", mapOf("n" to more)), onClick = null)
            }
        }
    }
    SheetPrimaryButton(strings.get("sheets:whichAyah.openMushaf")) { onOpen(ayah) }
    if (canPlay) {
        SheetSecondaryButton(strings.get("sheets:verseActions.playFromHere")) { onPlay(ayah) }
    }
    if (state.isListening) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            CircularProgressIndicator(
                modifier = Modifier.size(14.dp),
                strokeWidth = 2.dp,
                color = Bayaan.colors.textSecondary,
            )
            Text(
                text = strings.get("sheets:whichAyah.following"),
                style = Bayaan.type.style(13f),
                color = Bayaan.colors.textSecondary,
            )
        }
    } else {
        SheetSecondaryButton(strings.get("sheets:whichAyah.listenAgain"), onRetry)
    }
}

@Composable
private fun Chip(label: String, onClick: (() -> Unit)?) {
    Text(
        text = label,
        style = Bayaan.type.style(13f, FontWeight.Medium),
        color = Bayaan.colors.text,
        modifier = Modifier
            .clip(RoundedCornerShape(999.dp))
            .background(Bayaan.colors.text(0.07f))
            .then(if (onClick != null) Modifier.clickable(role = Role.Button, onClick = onClick) else Modifier)
            .padding(horizontal = 12.dp, vertical = 8.dp)
            .testTag("which_ayah_twin"),
    )
}
