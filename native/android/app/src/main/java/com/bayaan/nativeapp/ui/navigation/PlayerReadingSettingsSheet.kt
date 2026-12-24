package com.bayaan.nativeapp.ui.navigation

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.statusBars
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.settings.MushafSettingsPage
import com.bayaan.nativeapp.ui.settings.ReadingThemePage
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge

/**
 * Reading settings over the Full Player (`components/sheets/MushafLayoutPanel.tsx`), with the
 * reading-theme picker as a sub-screen. Back steps from the picker to the settings, then closes.
 */
@Composable
internal fun PlayerReadingSettingsSheet(
    repository: BayaanRepository,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val appBridge = (context.applicationContext as? BayaanApplication)?.settingsBridge
    val ownedBridge = remember(appBridge, repository) {
        if (appBridge == null) RustSettingsBridge.forContext(context, repository) else null
    }
    DisposableEffect(ownedBridge) {
        onDispose { ownedBridge?.close() }
    }
    val bridge = appBridge ?: requireNotNull(ownedBridge)
    val configuration = LocalConfiguration.current
    val isTablet = AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )
    var showReadingTheme by remember { mutableStateOf(false) }
    val stepBack: () -> Unit = {
        if (showReadingTheme) showReadingTheme = false else onDismiss()
    }

    AdaptiveActionSheet(
        onDismiss = onDismiss,
        paneLabel = LocalBayaanStrings.current.get("settings:mushafSettings.title"),
        onBack = stepBack,
        contentHorizontalPadding = 0.dp,
    ) {
        // Both pages scroll by themselves, so the sheet gives them a fixed height.
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .fillMaxHeight(if (isTablet) 1f else PHONE_HEIGHT_FRACTION)
                .consumeWindowInsets(WindowInsets.statusBars)
                .testTag("player_reading_settings_sheet"),
        ) {
            CompositionLocalProvider(LocalFloatingChromeBottomPadding provides 0.dp) {
                if (showReadingTheme) {
                    ReadingThemePage(
                        repository = repository,
                        bridge = bridge,
                        onBack = stepBack,
                    )
                } else {
                    MushafSettingsPage(
                        repository = repository,
                        bridge = bridge,
                        onOpenReadingTheme = { showReadingTheme = true },
                        onBack = stepBack,
                        hideBackButton = true,
                    )
                }
            }
        }
    }
}

private const val PHONE_HEIGHT_FRACTION = 0.85f
