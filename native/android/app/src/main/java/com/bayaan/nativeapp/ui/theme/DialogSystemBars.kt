package com.bayaan.nativeapp.ui.theme

import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat

/**
 * Colours the status and navigation bar icons of the sheet or dialog that contains it for a
 * [isDark] surface. Material's bottom sheet takes them from the device's dark mode, which can
 * differ from the app's.
 */
@Composable
fun DialogSystemBars(isDark: Boolean) {
    val view = LocalView.current
    SideEffect {
        val window = (view.parent as? DialogWindowProvider)?.window ?: return@SideEffect
        WindowCompat.getInsetsController(window, window.decorView).apply {
            // Only a change: setting them each time asks for new insets, which can recompose the dialog without end.
            if (isAppearanceLightStatusBars == isDark) isAppearanceLightStatusBars = !isDark
            if (isAppearanceLightNavigationBars == isDark) isAppearanceLightNavigationBars = !isDark
        }
    }
}
