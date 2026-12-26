package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.nativeapp.core.BayaanRepository

/** Rises when new files are open: on the first start the translations come after the text. */
@Composable
internal fun rememberDataRevision(repository: BayaanRepository): Int {
    val revision by produceState(0, repository) {
        repository.engineEvents.collect { if (it is FfiEngineEvent.AssetsHydrated) value += 1 }
    }
    return revision
}
