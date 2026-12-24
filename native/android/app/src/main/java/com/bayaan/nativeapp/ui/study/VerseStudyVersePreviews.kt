package com.bayaan.nativeapp.ui.study

import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.study.VerseStudyStateController.CancellationHandle

internal suspend fun VerseStudyStateController.previewTajweedOf(
    previews: Map<VerseKey, String>,
    rewayah: RewayahId,
    handle: CancellationHandle,
): Map<VerseKey, TajweedSpanSet> = if (rewayah == RewayahId.HAFS) {
    previews.mapValues { (key, text) -> gateway.getVerseTajweed(listOf(key to text), handle.ffiToken) }
} else {
    emptyMap()
}

internal suspend fun VerseStudyStateController.loadArabicPreviewsCancellably(
    keys: List<VerseKey>,
    existing: Map<VerseKey, String>,
    rewayah: RewayahId,
    handle: CancellationHandle,
    withMarkers: Boolean = false,
): Map<VerseKey, String> {
    val out = linkedMapOf<VerseKey, String>()
    for (vk in keys.distinct()) {
        if (handle.isCancelled) break
        if (vk in existing) continue
        val text = if (withMarkers) {
            gateway.getMarkedVerseText(vk, rewayah, handle.ffiToken)
        } else {
            gateway.getVerseArabicText(vk, activeScript, rewayah, handle.ffiToken)
        }
        if (text.isNotBlank()) {
            out[vk] = text
        }
    }
    return out
}
