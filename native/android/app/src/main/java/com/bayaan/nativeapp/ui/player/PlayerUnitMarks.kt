package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.ui.mushaf.EngineUnitMarksSource
import com.bayaan.nativeapp.ui.mushaf.MushafUnitMarks
import com.bayaan.nativeapp.ui.mushaf.MushafUnitMarksSource
import com.bayaan.nativeapp.ui.mushaf.mushafUnitMarks
import com.bayaan.nativeapp.ui.mushaf.orNull
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine

@Composable
internal fun rememberEngineUnitMarksSource(): MushafUnitMarksSource {
    val context = LocalContext.current
    return remember(context) {
        EngineUnitMarksSource { (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine }
    }
}

/**
 * The marks of [surahId] by the verses of [rewayah], as the Mushaf shows them; null in Hafs and when they
 * cannot be read, where a mark counts for its whole Hafs verse.
 */
@Composable
internal fun rememberPlayerUnitMarks(
    repository: BayaanRepository,
    source: MushafUnitMarksSource,
    rewayah: RewayahId,
    surahId: Int,
): MushafUnitMarks? {
    val marks by produceState<MushafUnitMarks?>(null, repository, source, rewayah, surahId) {
        value = null
        if (rewayah == RewayahId.HAFS) return@produceState
        val units = orNull { repository.rewayahVerseUnitsForSurah(rewayah, surahId) }.orEmpty()
        if (units.isEmpty()) return@produceState
        combine(
            repository.observeBookmarks(),
            repository.observeHighlights(),
            repository.observeNotes(),
        ) { _, highlights, _ -> highlights }.collectLatest { highlights ->
            value = source.marksOf(rewayah, surahId)?.let { mushafUnitMarks(it, units, highlights, rewayah) }
        }
    }
    return marks
}
