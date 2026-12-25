package com.bayaan.nativeapp.ui.theme

import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.unit.isUnspecified

/**
 * This style with the height RN gives a text on Android: with the font's own padding above and below it, or,
 * where the style has a line height, exactly that many lines. Compose leaves the padding out and keeps the first
 * and last line at least as high as the font.
 */
fun TextStyle.withRnHeight(): TextStyle =
    if (lineHeight.isUnspecified) {
        copy(platformStyle = PlatformTextStyle(includeFontPadding = true))
    } else {
        copy(lineHeightStyle = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.None))
    }
