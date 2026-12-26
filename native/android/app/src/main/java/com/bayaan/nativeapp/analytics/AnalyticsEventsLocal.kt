package com.bayaan.nativeapp.analytics

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalContext
import com.bayaan.nativeapp.core.BayaanApplication

/** Events for tests; in the app they come from its [BayaanApplication]. */
internal val LocalAnalyticsEvents = staticCompositionLocalOf<BayaanAnalyticsEvents?> { null }

@Composable
internal fun currentAnalyticsEvents(): BayaanAnalyticsEvents? = LocalAnalyticsEvents.current
    ?: (LocalContext.current.applicationContext as? BayaanApplication)?.analyticsCoordinator?.events

/** Reports [event] once for the page of [key], not again when it is returned to or turned. */
@Composable
internal fun ReportPageOpened(key: String?, event: BayaanAnalyticsEvents.() -> Unit) {
    val events = currentAnalyticsEvents()
    var reportedKey by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(key) {
        if (key == null || key == reportedKey) return@LaunchedEffect
        reportedKey = key
        events?.event()
    }
}
