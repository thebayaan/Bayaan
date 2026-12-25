package com.bayaan.nativeapp.core

import android.content.Context
import android.os.Build
import android.provider.Settings
import coil.Coil
import coil.ImageLoader

/**
 * For tests on an emulator, whose graphics can lose the buffers of hardware bitmaps and hang: with
 * `settings put global bayaan_software_bitmaps 1` pictures are kept in ordinary memory. No phone that is sold
 * has a build of Android that asks for this.
 */
internal fun useSoftwareBitmapsIfAsked(context: Context) {
    if (Build.TYPE == "user") return
    val isAsked = runCatching { Settings.Global.getInt(context.contentResolver, "bayaan_software_bitmaps", 0) == 1 }
    if (isAsked.getOrDefault(false)) {
        Coil.setImageLoader(ImageLoader.Builder(context).allowHardware(false).build())
    }
}
