package com.bayaan.nativeapp.ui.theme

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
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

/**
 * For a dialog that fills the window over a light backdrop: its bar icons stay as the screen under it has them.
 * Set once, because setting them after every composition never ends in a full-window dialog.
 */
@Composable
fun DialogSystemBarsAsBelow() {
    val view = LocalView.current
    DisposableEffect(view) {
        val dialog = (view.parent as? DialogWindowProvider)?.window
        val below = view.context.activity()?.window
        if (dialog != null && below != null) {
            val screen = WindowCompat.getInsetsController(below, below.decorView)
            WindowCompat.getInsetsController(dialog, dialog.decorView).apply {
                isAppearanceLightStatusBars = screen.isAppearanceLightStatusBars
                isAppearanceLightNavigationBars = screen.isAppearanceLightNavigationBars
            }
        }
        onDispose {}
    }
}

private tailrec fun Context.activity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.activity()
    else -> null
}
