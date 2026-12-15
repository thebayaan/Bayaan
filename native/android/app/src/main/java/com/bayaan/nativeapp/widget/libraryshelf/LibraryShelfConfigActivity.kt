package com.bayaan.nativeapp.widget.libraryshelf

import android.os.Bundle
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
import com.bayaan.nativeapp.widget.LibraryShelfConfig
import com.bayaan.nativeapp.widget.WidgetConfigJson
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetPlaylist
import com.bayaan.nativeapp.widget.WidgetStorage
import com.bayaan.nativeapp.widget.WidgetText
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
 * `APPWIDGET_CONFIGURE` activity for `LibraryShelfWidget`.
 * Selects `"downloads"` or `"playlist:<id>"` from Rust's content document and
 * persists JSON under `bayaan_widgets` key `config.<appWidgetId>`.
 */
class LibraryShelfConfigActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val appWidgetId = WidgetConfigHelper.begin(this) ?: return
        val currentConfig = WidgetConfigJson.decodeLibraryShelf(WidgetStorage.readConfigJson(this, appWidgetId))
        val initialPlaylists = WidgetWireModels.decodeContent(WidgetStorage.readContentJson(this))?.playlists.orEmpty()

        setContent {
            var playlists by remember { mutableStateOf(initialPlaylists) }

            LaunchedEffect(Unit) {
                val refreshed = withContext(Dispatchers.IO) {
                    WidgetEngineGateway.refreshSnapshotFromEngine(applicationContext)
                    WidgetWireModels.decodeContent(
                        WidgetStorage.readContentJson(applicationContext),
                    )?.playlists.orEmpty()
                }
                if (refreshed.isNotEmpty()) playlists = refreshed
            }

            BayaanWidgetConfigTheme {
                LibraryShelfConfigContent(
                    initialConfig = currentConfig,
                    playlists = playlists,
                    onPick = { updated ->
                        WidgetConfigHelper.save(
                            activity = this,
                            appWidgetId = appWidgetId,
                            configJson = WidgetConfigJson.encode(updated),
                            widget = LibraryShelfWidget(),
                        )
                    },
                    onCancel = { finish() },
                )
            }
        }
    }
}

@Composable
fun LibraryShelfConfigContent(
    initialConfig: LibraryShelfConfig,
    playlists: List<WidgetPlaylist>,
    cancelLabel: String? = null,
    showScrim: Boolean = true,
    onPick: (LibraryShelfConfig) -> Unit,
    onCancel: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val resolvedCancel = cancelLabel ?: strings.get("common:actions.cancel", fallback = "Cancel")
    val title = widgetString(R.string.bayaan_widget_library_shelf_label)
    val subtitle = widgetString(R.string.bayaan_widget_config_library_shelf_subtitle)
    val downloadsTitle = strings.get("common:terms.downloads", fallback = "Downloads")
    val downloadsSubtitle = widgetString(R.string.bayaan_widget_config_downloads_subtitle)

    val options = listOf(WidgetConfigOption(primary = downloadsTitle, secondary = downloadsSubtitle)) +
        playlists.map { p ->
            WidgetConfigOption(
                primary = p.name,
                secondary = strings.plural(
                    key = "common:counts.surahs",
                    count = p.itemCount.toLong(),
                    fallback = WidgetText.surahCount(p.itemCount),
                ),
            )
        }
    val selectedIdx = if (initialConfig.sourceId == WidgetConfigJson.DOWNLOADS_SOURCE_ID) {
        0
    } else {
        val targetId = initialConfig.sourceId.removePrefix(WidgetConfigJson.PLAYLIST_SOURCE_PREFIX)
        val idx = playlists.indexOfFirst { it.id == targetId }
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
                val source = if (idx == 0) {
                    WidgetConfigJson.DOWNLOADS_SOURCE_ID
                } else {
                    WidgetConfigJson.PLAYLIST_SOURCE_PREFIX + playlists[idx - 1].id
                }
                onPick(LibraryShelfConfig(source))
            },
        )
    }
}
