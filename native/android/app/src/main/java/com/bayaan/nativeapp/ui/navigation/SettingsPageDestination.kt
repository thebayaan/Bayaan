package com.bayaan.nativeapp.ui.navigation

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.ui.settings.ContentManagerPage
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.settings.SettingsRoutes
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * The settings page behind [BayaanRoutes.SETTINGS_PAGE_PATTERN]; Back returns to what was under it
 * (`app/translations.tsx`). Only Translations is pushed this way, any other [route] goes back.
 */
@Composable
internal fun SettingsPageDestination(
    scope: BayaanDestinationScope,
    route: String,
) {
    if (route != SettingsRoutes.TRANSLATIONS) {
        LaunchedEffect(route) { scope.actions.back() }
        return
    }
    val context = LocalContext.current
    val app = context.applicationContext as? BayaanApplication
    val ownedBridge = remember(app, scope.repository) {
        if (app == null) RustSettingsBridge.forContext(context, scope.repository) else null
    }
    DisposableEffect(ownedBridge) {
        onDispose { ownedBridge?.close() }
    }
    val bridge = app?.settingsBridge ?: requireNotNull(ownedBridge)
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Bayaan.colors.background),
    ) {
        ContentManagerPage(
            repository = scope.repository,
            bridge = bridge,
            downloads = app?.downloadsController,
            onBack = scope.actions.back,
            engine = bridge.engineOrNull() ?: app?.nativeEngine?.engine,
        )
    }
}
