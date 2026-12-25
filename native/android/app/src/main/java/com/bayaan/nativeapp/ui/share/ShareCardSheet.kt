package com.bayaan.nativeapp.ui.share

import android.graphics.Typeface
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.core.LocalShareCardPresenter
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.share.RustShareCardBridge
import com.bayaan.nativeapp.share.ShareAspect
import com.bayaan.nativeapp.share.ShareCardContent
import com.bayaan.nativeapp.share.ShareCardPlanning
import com.bayaan.nativeapp.share.ShareCardRenderer
import com.bayaan.nativeapp.share.ShareCardTheme
import com.bayaan.nativeapp.share.ShareThemeMode
import com.bayaan.nativeapp.share.StudioShareCardPresenter
import com.bayaan.nativeapp.share.toShareCardContent
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.BayaanModalSheet
import com.bayaan.nativeapp.ui.components.skipLayoutWithoutRoom
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.DialogSystemBars
import com.bayaan.nativeapp.ui.theme.windowDp
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers

/** Output mode selected in Share Card Studio (`Inline` dynamic-height 1080px or fixed aspect). */
enum class ShareCardStudioMode(val aspect: ShareAspect?) {
    INLINE(null),
    SQUARE(ShareAspect.SQUARE),
    STORY(ShareAspect.STORY),
    LANDSCAPE(ShareAspect.LANDSCAPE),
}

/** Optional string overrides; defaults resolve strictly from Rust `bayaan-i18n` ([LocalBayaanStrings]). */
data class ShareCardStrings(
    val title: String,
    val showBasmallah: String,
    val showWatermark: String,
    val translation: String,
    val readingTheme: String,
    val shareAsImage: String,
    val shareAsText: String,
    val shareLink: String,
    val watermarkText: String,
    val loading: String,
    val loadFailed: String,
) {
    companion object {
        fun fromLocalization(strings: BayaanStrings): ShareCardStrings = ShareCardStrings(
            title = strings.get("sheets:share.title", "Share Verse"),
            showBasmallah = strings.get("sheets:share.showBasmallah", "Show Basmallah"),
            showWatermark = strings.get("sheets:share.showWatermark", "Show Watermark"),
            translation = strings.get("sheets:verseActions.translation", "Translation"),
            readingTheme = strings.get("sheets:mushafLayout.readingTheme", "Reading Theme"),
            shareAsImage = strings.get("sheets:share.asImage", "Share as Image"),
            shareAsText = strings.get("sheets:share.asText", "Share as Text"),
            shareLink = strings.get("sheets:share.link", "Share Link"),
            watermarkText = strings.format(
                key = "reader:shareCard.madeWith",
                params = mapOf("appName" to "Bayaan"),
                fallback = "made with Bayaan",
            ),
            loading = strings.get("common:status.loading", "Loading…"),
            loadFailed = strings.get("common:status.error", "Something went wrong"),
        )
    }
}

/**
 * Interactive Share Card Studio sheet (Material 3 bottom sheet on phones, centered `560.dp` card on
 * tablets >= 600dp).
 *
 * Preserves the exact call signature consumed by `MainActivity.kt`:
 * `ShareCardSheet(content = ..., onDismiss = ..., initialTheme = ...)`.
 */
@Composable
fun ShareCardSheet(
    content: ShareCardContent,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    arabicTypeface: Typeface? = null,
    latinTypeface: Typeface? = null,
    initialAspect: ShareAspect = ShareAspect.SQUARE,
    initialTheme: ShareCardTheme = ShareCardTheme.Classic(ShareThemeMode.LIGHT),
    initialMode: ShareCardStudioMode = ShareCardStudioMode.INLINE,
    rewayah: RewayahId = RewayahId.HAFS,
    script: MushafScript? = null,
    watermarkText: String? = null,
    strings: ShareCardStrings? = null,
    renderer: ShareCardRenderer = remember { ShareCardRenderer() },
    planner: ShareCardPlanning = RustShareCardBridge,
    engine: BayaanEngine? = null,
    renderDispatcher: CoroutineDispatcher = Dispatchers.Default,
) {
    val configuration = LocalConfiguration.current
    val isTablet = AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )
    val bayaanStrings = LocalBayaanStrings.current
    val resolvedStrings = remember(strings, bayaanStrings, watermarkText) {
        val base = strings ?: ShareCardStrings.fromLocalization(bayaanStrings)
        if (!watermarkText.isNullOrBlank()) base.copy(watermarkText = watermarkText) else base
    }
    val colors = Bayaan.colors

    if (isTablet) {
        Dialog(
            onDismissRequest = onDismiss,
            properties = DialogProperties(usePlatformDefaultWidth = false),
        ) {
            DialogSystemBars(isDark = colors.isDark)
            Surface(
                modifier = modifier
                    .widthIn(max = windowDp(560f))
                    .fillMaxWidth(0.92f)
                    .padding(vertical = 24.dp)
                    .skipLayoutWithoutRoom(),
                shape = RoundedCornerShape(20.dp),
                color = colors.background,
                border = BorderStroke(1.dp, colors.text(0.10f)),
                tonalElevation = 0.dp,
            ) {
                InlineShareCardStudio(
                    content = content,
                    onClose = onDismiss,
                    arabicTypeface = arabicTypeface,
                    latinTypeface = latinTypeface,
                    initialAspect = initialAspect,
                    initialTheme = initialTheme,
                    initialMode = initialMode,
                    rewayah = rewayah,
                    script = script,
                    strings = resolvedStrings,
                    renderer = renderer,
                    planner = planner,
                    engine = engine,
                    renderDispatcher = renderDispatcher,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp, vertical = 18.dp),
                )
            }
        }
    } else {
        BayaanModalSheet(
            onDismiss = onDismiss,
            modifier = modifier,
        ) {
            InlineShareCardStudio(
                content = content,
                onClose = onDismiss,
                arabicTypeface = arabicTypeface,
                latinTypeface = latinTypeface,
                initialAspect = initialAspect,
                initialTheme = initialTheme,
                initialMode = initialMode,
                rewayah = rewayah,
                script = script,
                strings = resolvedStrings,
                renderer = renderer,
                planner = planner,
                engine = engine,
                renderDispatcher = renderDispatcher,
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}

/**
 * Convenience Compose host connecting [StudioShareCardPresenter] into `LocalShareCardPresenter`
 * and automatically rendering [ShareCardSheet] whenever A2 `VerseActionsSheet` invokes
 * `ShareCardPresenter.presentShare(...)`.
 */
@Composable
fun ShareCardStudioHost(
    presenter: StudioShareCardPresenter,
    renderDispatcher: CoroutineDispatcher = Dispatchers.Default,
    content: @Composable () -> Unit,
) {
    val activeRequest by presenter.pendingRequest.collectAsState()

    DisposableEffect(presenter) {
        // Attach a no-op callback so `presentShare` routes into `pendingRequest` StateFlow.
        presenter.attachStudioHost { /* observed via pendingRequest */ }
        onDispose { presenter.attachStudioHost(null) }
    }

    CompositionLocalProvider(LocalShareCardPresenter provides presenter) {
        content()
        val req = activeRequest
        if (req != null) {
            val resolvedEngine = remember(presenter) { presenter.resolveEngine() }
            ShareCardSheet(
                content = req.toShareCardContent(),
                onDismiss = { presenter.dismissPendingRequest() },
                initialTheme = ShareCardTheme.Reading(req.readingThemeId),
                rewayah = req.rewayah,
                script = null,
                engine = resolvedEngine,
                renderDispatcher = renderDispatcher,
            )
        }
    }
}
