package com.bayaan.nativeapp.ui.study

import android.graphics.Typeface
import android.graphics.fonts.Font
import android.os.Build
import android.util.Log
import androidx.annotation.RequiresApi
import java.io.File
import android.graphics.fonts.FontFamily as PlatformFontFamily

/**
 * The IndoPak font followed by the Madani one, which has the eight marks IndoPak lacks (U+06E5, 06D7, 06E0,
 * 06EC, 06E7, 065C, 06E3, 08F3), so text shows them as the page does and not from the phone's own fonts. Null
 * when a font cannot be read, and before Android 10, which has no such list of fonts.
 */
internal fun indoPakTypeface(fontsDir: File): Typeface? =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        runCatching {
            Typeface.CustomFallbackBuilder(platformFamily(File(fontsDir, "DigitalKhattIndoPak.otf")))
                .addCustomFallback(platformFamily(File(fontsDir, "DigitalKhattFont.otf")))
                .build()
        }.onFailure { Log.w("IndoPakFontFallback", "IndoPak fallback font unavailable", it) }.getOrNull()
    } else {
        null
    }

@RequiresApi(Build.VERSION_CODES.Q)
private fun platformFamily(file: File): PlatformFontFamily = PlatformFontFamily.Builder(Font.Builder(file).build()).build()
