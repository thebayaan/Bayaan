package com.bayaan.nativeapp.ui.collection

import androidx.compose.ui.graphics.Color
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.model.RewayahId

internal fun FfiRewayahId.toAppRewayah(): RewayahId = when (this) {
    FfiRewayahId.HAFS -> RewayahId.HAFS
    FfiRewayahId.WARSH -> RewayahId.WARSH
    FfiRewayahId.QALUN -> RewayahId.QALUN
    FfiRewayahId.DURI -> RewayahId.DURI
    FfiRewayahId.SUSI -> RewayahId.SUSI
    FfiRewayahId.SHUBAH -> RewayahId.SHUBAH
    FfiRewayahId.QUNBUL -> RewayahId.QUNBUL
    FfiRewayahId.BAZZI -> RewayahId.BAZZI
}

internal fun parseHexColor(hex: String, fallback: Color = Color(0xFF6366F1)): Color {
    val clean = hex.trim().removePrefix("#")
    val parsed = clean.toLongOrNull(16) ?: return fallback
    return when (clean.length) {
        6 -> Color(0xFF000000L or parsed)
        8 -> Color(parsed)
        else -> fallback
    }
}
