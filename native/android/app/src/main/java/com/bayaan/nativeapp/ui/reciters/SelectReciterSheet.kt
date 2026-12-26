package com.bayaan.nativeapp.ui.reciters

import android.widget.Toast
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.BayaanModalSheet
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.settings.BayaanSettingsState
import com.bayaan.nativeapp.ui.settings.BayaanSwitch
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.resolveBayaanEngine
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Asks which reciter should play a surah (`components/sheets/SelectReciterSheet.tsx`). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SelectReciterSheet(
    askEveryTime: Boolean,
    onAskEveryTimeChange: (Boolean) -> Unit,
    onUseDefault: () -> Unit,
    onRandom: () -> Unit,
    onBrowseAll: () -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = Bayaan.colors
    BayaanModalSheet(
        onDismiss = onDismiss,
        title = bayaanString("sheets:selectReciter.title"),
    ) {
        Column(
            modifier = Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState()),
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                SelectReciterOption(
                    label = bayaanString("sheets:selectReciter.useDefault"),
                    testTag = "select_reciter_default",
                    onClick = onUseDefault,
                ) {
                    Icon(
                        imageVector = A5FeatherIcons.ProfileOutline,
                        contentDescription = null,
                        tint = colors.text,
                        modifier = Modifier.size(20.dp),
                    )
                }
                SelectReciterOption(
                    label = bayaanString("sheets:selectReciter.random"),
                    testTag = "select_reciter_random",
                    onClick = onRandom,
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Shuffle,
                        contentDescription = null,
                        tint = colors.text,
                        modifier = Modifier.size(20.dp),
                    )
                }
                SelectReciterOption(
                    label = bayaanString("sheets:selectReciter.browseAll"),
                    testTag = "select_reciter_browse_all",
                    onClick = onBrowseAll,
                ) {
                    Icon(
                        imageVector = A5FeatherIcons.ListIcon,
                        contentDescription = null,
                        tint = colors.text,
                        modifier = Modifier.size(20.dp),
                    )
                }
            }
            Spacer(modifier = Modifier.height(16.dp))
            HorizontalDivider(color = colors.text(0.06f))
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .toggleable(
                        value = askEveryTime,
                        role = Role.Switch,
                        onValueChange = onAskEveryTimeChange,
                    )
                    .testTag("select_reciter_ask")
                    .padding(vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(
                    text = bayaanString("sheets:selectReciter.askEveryTime"),
                    style = Bayaan.type.style(15f, FontWeight.SemiBold),
                    color = colors.text,
                    modifier = Modifier.weight(1f),
                )
                // The row carries the switch semantics, so TalkBack reads one control.
                BayaanSwitch(
                    checked = askEveryTime,
                    onCheckedChange = onAskEveryTimeChange,
                    modifier = Modifier.clearAndSetSemantics {},
                )
            }
        }
    }
}

@Composable
private fun SelectReciterOption(
    label: String,
    testTag: String,
    onClick: () -> Unit,
    icon: @Composable () -> Unit,
) {
    val colors = Bayaan.colors
    val shape = RoundedCornerShape(12.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.text(0.04f))
            .border(BorderStroke(1.dp, colors.text(0.06f)), shape)
            .clickable(role = Role.Button, onClick = onClick)
            .testTag(testTag)
            .padding(16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        icon()
        Text(
            text = label,
            style = Bayaan.type.style(15f, FontWeight.SemiBold),
            color = colors.text,
            modifier = Modifier.weight(1f),
        )
    }
}

/** Plays a surah the user picked without a reciter, following the "Reciter choice" setting. */
@Stable
class SurahPlaybackChooser internal constructor(private val onPlay: (SurahMeta) -> Unit) {
    fun play(surah: SurahMeta) = onPlay(surah)
}

/**
 * Returns the [SurahPlaybackChooser] for a screen and hosts its [SelectReciterSheet].
 * [onBrowseRecitersForSurah] opens the reciter browser for the surah.
 */
@Composable
fun rememberSurahPlaybackChooser(
    repository: BayaanRepository,
    playerBridge: PlayerBridge,
    onBrowseRecitersForSurah: (SurahMeta) -> Unit,
    engine: BayaanEngine? = null,
    settingsBridge: RustSettingsBridge? = null,
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
): SurahPlaybackChooser {
    val context = LocalContext.current
    val strings = LocalBayaanStrings.current
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
    val appBridge = (context.applicationContext as? BayaanApplication)?.settingsBridge
    val ownedFallbackBridge = remember(settingsBridge, appBridge, repository, resolvedEngine) {
        if (settingsBridge == null && appBridge == null) {
            RustSettingsBridge(repository = repository, engineProvider = { resolvedEngine })
        } else {
            null
        }
    }
    DisposableEffect(ownedFallbackBridge) {
        onDispose { ownedFallbackBridge?.close() }
    }
    val bridge = settingsBridge ?: appBridge ?: requireNotNull(ownedFallbackBridge)
    val settings by bridge.state.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()

    var askTarget by remember { mutableStateOf<SurahMeta?>(null) }
    var playJob by remember { mutableStateOf<Job?>(null) }

    fun playResolved(surah: SurahMeta, random: Boolean) {
        val eng = resolvedEngine ?: return
        playJob = scope.launch {
            val target = withContext(ioDispatcher) {
                if (random) {
                    resolveRandomReciterPlayback(eng, surah.id)
                } else {
                    resolveDefaultReciterPlayback(
                        engine = eng,
                        pickedId = repository.observePreferences().value.reciterId,
                        surahId = surah.id,
                    )
                }
            }
            withContext(Dispatchers.Main.immediate) {
                when (target) {
                    is SurahPlaybackTarget.Play -> {
                        val track = buildSurahPlaybackTrack(
                            surah = surah,
                            reciter = target.reciter,
                            stream = target.stream,
                            engine = eng,
                            repository = repository,
                            strings = strings,
                        ) ?: return@withContext
                        playerBridge.dispatch(
                            AudioCommand.LoadQueue(
                                source = AudioSourceKind.MAIN,
                                tracks = listOf(track),
                                startIndex = 0,
                                autoPlay = true,
                            ),
                        )
                    }
                    is SurahPlaybackTarget.Unavailable -> {
                        val message = strings.format(
                            "sheets:selectReciter.surahUnavailable",
                            mapOf(
                                "reciter" to reciterLocalizedName(target.reciter, strings.isRtl),
                                "surah" to surahDisplayName(surah, strings.isRtl),
                            ),
                        )
                        val hint = strings.get("sheets:selectReciter.surahUnavailableHint")
                        Toast.makeText(context, "$message\n$hint", Toast.LENGTH_LONG).show()
                        onBrowseRecitersForSurah(surah)
                    }
                    SurahPlaybackTarget.None -> if (random) {
                        Toast.makeText(context, strings.get("home:randomHero.findFailed"), Toast.LENGTH_LONG).show()
                    }
                }
            }
        }
    }

    fun play(surah: SurahMeta) {
        if (playJob?.isActive == true) return
        val current = bridge.state.value
        val action = resolveSurahPlaybackAction(
            askEveryTime = current.askEveryTime,
            defaultReciterSelection = current.defaultReciterSelection,
            // RN's store always holds a default reciter; an unloaded catalogue plays nothing.
            hasDefaultReciter = true,
        )
        when (action) {
            SurahPlaybackAction.ASK_RECITER -> askTarget = surah
            SurahPlaybackAction.BROWSE_ALL,
            SurahPlaybackAction.BROWSE_FAVORITES,
            -> onBrowseRecitersForSurah(surah)
            SurahPlaybackAction.PLAY_DEFAULT -> playResolved(surah, random = false)
            SurahPlaybackAction.PLAY_RANDOM -> playResolved(surah, random = true)
        }
    }

    /** Saves the option when the user is not asked every time, closes the sheet, then runs it. */
    fun choose(selection: String, run: (SurahMeta) -> Unit) {
        val surah = askTarget ?: return
        if (!bridge.state.value.askEveryTime) {
            bridge.update { it.copy(defaultReciterSelection = selection) }
        }
        askTarget = null
        run(surah)
    }

    if (askTarget != null) {
        SelectReciterSheet(
            askEveryTime = settings.askEveryTime,
            onAskEveryTimeChange = { enabled -> bridge.update { it.copy(askEveryTime = enabled) } },
            onUseDefault = {
                choose(BayaanSettingsState.RECITER_SELECTION_USE_DEFAULT) { playResolved(it, random = false) }
            },
            onRandom = {
                choose(BayaanSettingsState.RECITER_SELECTION_RANDOM) { playResolved(it, random = true) }
            },
            onBrowseAll = {
                choose(BayaanSettingsState.RECITER_SELECTION_BROWSE_ALL) { onBrowseRecitersForSurah(it) }
            },
            onDismiss = { askTarget = null },
        )
    }

    val currentPlay = rememberUpdatedState<(SurahMeta) -> Unit>(::play)
    return remember { SurahPlaybackChooser { surah -> currentPlay.value(surah) } }
}
