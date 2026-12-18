package com.bayaan.nativeapp.widget.pinnedreciter

import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.bayaan.nativeapp.R
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.widget.AppBrand
import com.bayaan.nativeapp.widget.CatalogReciter
import com.bayaan.nativeapp.widget.PinnedReciterConfig
import com.bayaan.nativeapp.widget.WidgetConfigJson
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetStorage
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.ui.BayaanWidgetConfigTheme
import com.bayaan.nativeapp.widget.ui.WidgetConfigDialogSurface
import com.bayaan.nativeapp.widget.ui.WidgetConfigHelper
import com.bayaan.nativeapp.widget.ui.WidgetConfigOption
import com.bayaan.nativeapp.widget.ui.WidgetConfigOptionList
import com.bayaan.nativeapp.widget.ui.widgetString
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * `APPWIDGET_CONFIGURE` activity for `PinnedReciterWidget`.
 * Selects any reciter from Rust's catalog (`Default reciter` clears custom pin)
 * and persists JSON under `bayaan_widgets` key `config.<appWidgetId>`.
 */
class PinnedReciterConfigActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val appWidgetId = WidgetConfigHelper.begin(this) ?: return
        val currentConfig = WidgetConfigJson.decodePinnedReciter(WidgetStorage.readConfigJson(this, appWidgetId))
        val initialReciters = WidgetWireModels.decodeCatalog(WidgetStorage.readCatalogJson(this))?.reciters.orEmpty()

        setContent {
            var reciters by remember { mutableStateOf(initialReciters) }

            LaunchedEffect(Unit) {
                val refreshed = withContext(Dispatchers.IO) {
                    WidgetEngineGateway.refreshSnapshotFromEngine(applicationContext)
                    WidgetWireModels.decodeCatalog(
                        WidgetStorage.readCatalogJson(applicationContext),
                    )?.reciters.orEmpty()
                }
                if (refreshed.isNotEmpty()) {
                    reciters = refreshed
                } else if (reciters.isEmpty()) {
                    Toast.makeText(
                        this@PinnedReciterConfigActivity,
                        WidgetConfigHelper.widgetString(
                            this@PinnedReciterConfigActivity,
                            R.string.bayaan_widget_config_open_app_reciters,
                            AppBrand.name(this@PinnedReciterConfigActivity),
                        ),
                        Toast.LENGTH_LONG,
                    ).show()
                    WidgetConfigHelper.save(
                        activity = this@PinnedReciterConfigActivity,
                        appWidgetId = appWidgetId,
                        configJson = WidgetConfigJson.encode(PinnedReciterConfig(null)),
                        widget = PinnedReciterWidget(),
                    )
                }
            }

            BayaanWidgetConfigTheme {
                PinnedReciterConfigContent(
                    initialConfig = currentConfig,
                    reciters = reciters,
                    onPick = { updated ->
                        WidgetConfigHelper.save(
                            activity = this,
                            appWidgetId = appWidgetId,
                            configJson = WidgetConfigJson.encode(updated),
                            widget = PinnedReciterWidget(),
                        )
                    },
                    onCancel = { finish() },
                )
            }
        }
    }
}

@Composable
fun PinnedReciterConfigContent(
    initialConfig: PinnedReciterConfig,
    reciters: List<CatalogReciter>,
    cancelLabel: String? = null,
    showScrim: Boolean = true,
    onPick: (PinnedReciterConfig) -> Unit,
    onCancel: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val resolvedCancel = cancelLabel ?: strings.get("common:actions.cancel", fallback = "Cancel")
    val title = widgetString(R.string.bayaan_widget_pinned_reciter_label)
    val subtitle = widgetString(R.string.bayaan_widget_config_pinned_reciter_subtitle)
    val defaultReciterLabel = widgetString(R.string.bayaan_widget_config_default_reciter)

    val options = listOf(WidgetConfigOption(primary = defaultReciterLabel)) +
        reciters.map { WidgetConfigOption(primary = it.name) }
    val selectedIdx = if (initialConfig.reciterId == null) {
        0
    } else {
        val idx = reciters.indexOfFirst { it.id == initialConfig.reciterId }
        if (idx >= 0) idx + 1 else 0
    }

    WidgetConfigDialogSurface(
        title = title,
        subtitle = subtitle,
        doneLabel = null,
        cancelLabel = resolvedCancel,
        onCancel = onCancel,
        showScrim = showScrim,
    ) {
        WidgetConfigOptionList(
            items = options,
            selectedIndex = selectedIdx,
            onSelect = { idx ->
                onPick(PinnedReciterConfig(if (idx == 0) null else reciters[idx - 1].id))
            },
        )
    }
}
