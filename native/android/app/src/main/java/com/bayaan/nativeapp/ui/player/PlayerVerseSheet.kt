package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.bayaan.core.ffi.FfiAudioUnitTarget
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.mushaf.MushafSearchFlash
import com.bayaan.nativeapp.ui.player.sheets.RepeatSeed
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.verse.VerseActionsSheet

/** Word Study / Verse Actions of the chosen row. */
@Composable
internal fun PlayerVerseSheet(
    verseSelectionState: MutableState<PlayerVerseSelection?>,
    overlayState: MutableState<PlayerOverlayState>,
    repeatSeedState: MutableState<RepeatSeed?>,
    repository: BayaanRepository?,
    trackRewayah: RewayahId?,
    surahMeta: SurahMeta?,
    prefs: UserPreferences,
    bookmarkedVerseKeys: Set<VerseKey>,
    highlightedByVerse: Map<VerseKey, VerseHighlight>,
    playFromVerse: (PlayerVerseSelection) -> Unit,
    /** False, and said to the user, when the player has gone on to another surah. */
    isOfPlayingSurah: (PlayerVerseSelection) -> Boolean,
    actions: PlayerActions,
    followAlongSupported: Boolean,
    shell: PlayerShell,
    onDismiss: () -> Unit,
) {
    var verseSelection by verseSelectionState
    var overlay by overlayState
    var repeatSeed by repeatSeedState
    val selected = verseSelection
    if (selected != null && repository != null) {
        val sheetVerse = selected.wordVerseKey ?: selected.verseKey
        // The next track may be in another rewayah.
        val sheetRewayah = remember(selected) { trackRewayah ?: RewayahId.HAFS }
        val pageNumber by produceState(
            initialValue = surahMeta?.startPage ?: 1,
            sheetVerse,
            prefs.mushafScript,
            repository,
        ) {
            value = runCatching {
                repository.getPageForVerse(sheetVerse, prefs.mushafScript)
            }.getOrDefault(surahMeta?.startPage ?: 1)
        }
        val selectedUnit by produceState<FfiAudioUnitTarget?>(null, selected, sheetRewayah, repository) {
            value = repository.audioUnitOf(sheetRewayah, selected.unitKeys.singleOrNull())
        }
        VerseActionsSheet(
            verseKey = sheetVerse,
            pageNumber = pageNumber,
            isBookmarked = sheetVerse in bookmarkedVerseKeys,
            activeHighlight = highlightedByVerse[sheetVerse],
            repository = repository,
            onPlayVerse = {
                verseSelection = null
                playFromVerse(selected)
            },
            onJumpToVerse = { destination ->
                verseSelection = null
                actions.onJumpToMushaf(destination.surah, destination.ayah)
            },
            onJumpToWords = { destination, positions ->
                verseSelection = null
                MushafSearchFlash.offer(destination, positions)
                actions.onJumpToMushaf(destination.surah, destination.ayah)
            },
            onDismiss = { verseSelection = null },
            initialWordPosition = selected.wordPosition,
            initialScreen = if (selected.wordPosition != null) VerseSheetScreen.WORD_STUDY else VerseSheetScreen.MENU,
            wordStudyOnly = selected.isWordStudyOnly,
            selectionVerseKeys = selected.hafsKeys,
            selectionUnitKeys = selected.unitKeys,
            rewayah = sheetRewayah,
            selectedTranslationIds = prefs.activeTranslationIds,
            tajweedEnabled = prefs.tajweedEnabled && sheetRewayah == RewayahId.HAFS,
            onRepeatVerse = { repeatKey ->
                verseSelection = null
                if (!isOfPlayingSurah(selected)) {
                    // Said already.
                } else if (followAlongSupported) {
                    val verses = selected.hafsKeys.takeIf { repeatKey in it } ?: listOf(repeatKey)
                    repeatSeed = RepeatSeed(verses.first().ayah, verses.last().ayah, selectedUnit)
                    overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.REPEAT_STUDIO))
                } else {
                    overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.FOLLOW_ALONG_INFO))
                }
            },
            onOpenContentSettings = shell.openContentSettings?.let { open ->
                {
                    verseSelection = null
                    onDismiss()
                    open()
                }
            },
            onPlayWordAudio = { wordVerseKey, wordPos, url ->
                actions.onDispatch(
                    AudioCommand.PlayWord(
                        verseKey = wordVerseKey,
                        wordPosition = wordPos,
                        urlOverride = url.takeIf { it.isNotBlank() },
                    ),
                )
            },
        )
    }
}
