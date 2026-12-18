package com.bayaan.nativeapp.ui.reciters

import androidx.activity.compose.BackHandler
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor

/**
 * Single drop-in entry point for the Reciters feature: directory ⇄ detail with system back.
 * Forwards both `reciterId` and active filtered `rewayatId` (`M-02`) while remaining 100%
 * source-compatible with `MainActivity.kt`.
 */
@Composable
fun RecitersRoute(
    repository: BayaanRepository,
    playerBridge: PlayerBridge,
    modifier: Modifier = Modifier,
    initialReciterId: String? = null,
    initialRewayatId: String? = null,
    initialSurahId: Int? = null,
    initialStartSeconds: Int? = null,
    onOpenSurah: (SurahMeta) -> Unit = {},
    engine: BayaanEngine? = null,
    downloadExecutor: BayaanDownloadExecutor? = null,
) {
    var selectedId by rememberSaveable { mutableStateOf(initialReciterId) }
    var selectedRewayatId by rememberSaveable { mutableStateOf(initialRewayatId) }
    val id = selectedId
    if (id == null) {
        RecitersScreen(
            repository = repository,
            onOpenReciter = { reciterId ->
                selectedId = reciterId
                selectedRewayatId = null
            },
            onOpenReciterWithRewayah = { reciterId, rewayatId ->
                selectedId = reciterId
                selectedRewayatId = rewayatId
            },
            modifier = modifier,
            engine = engine,
        )
    } else {
        BackHandler {
            selectedId = null
            selectedRewayatId = null
        }
        ReciterDetailScreen(
            repository = repository,
            playerBridge = playerBridge,
            reciterId = id,
            onBack = {
                selectedId = null
                selectedRewayatId = null
            },
            modifier = modifier,
            initialRewayatId = selectedRewayatId ?: if (id == initialReciterId) initialRewayatId else null,
            initialSurahId = if (id == initialReciterId) initialSurahId else null,
            initialStartSeconds = if (id == initialReciterId) initialStartSeconds else null,
            onOpenSurah = onOpenSurah,
            engine = engine,
            downloadExecutor = downloadExecutor,
        )
    }
}
