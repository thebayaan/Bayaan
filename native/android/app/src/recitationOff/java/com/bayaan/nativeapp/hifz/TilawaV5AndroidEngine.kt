package com.bayaan.nativeapp.hifz

import android.content.Context

/**
 * Zero-dependency stub compiled into default Android builds (`bayaanEnableAndroidRecitation=false`).
 * Keeps default production Release APKs/AABs 100% free of `dev.tilawa`, QuickJS, and ONNX bytecode.
 */
class TilawaV5AndroidEngine(@Suppress("UNUSED_PARAMETER") context: Context) {
    val isAvailable: Boolean = false

    fun resolveTier(): TilawaV5Tier = TilawaV5Tier.LITE

    suspend fun dispose() = Unit
}
