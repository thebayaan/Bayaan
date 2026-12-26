package com.bayaan.nativeapp.widget.libraryshelf

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.LocalSize
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.provideContent
import androidx.glance.currentState
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.state.GlanceStateDefinition
import androidx.glance.state.PreferencesGlanceStateDefinition
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import com.bayaan.nativeapp.widget.AppBrand
import com.bayaan.nativeapp.widget.GlanceState
import com.bayaan.nativeapp.widget.LibraryShelfViewState
import com.bayaan.nativeapp.widget.PlaybackOverrideState
import com.bayaan.nativeapp.widget.WidgetConfigJson
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetInputs
import com.bayaan.nativeapp.widget.WidgetShelfItem
import com.bayaan.nativeapp.widget.WidgetText
import com.bayaan.nativeapp.widget.WidgetTrack
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.ui.ContentMessage
import com.bayaan.nativeapp.widget.ui.PrimaryButton
import com.bayaan.nativeapp.widget.ui.ShelfHeader
import com.bayaan.nativeapp.widget.ui.SurahTile
import com.bayaan.nativeapp.widget.ui.WidgetColors
import com.bayaan.nativeapp.widget.ui.WidgetSizes
import com.bayaan.nativeapp.widget.ui.appLink
import com.bayaan.nativeapp.widget.ui.commandAction
import com.bayaan.nativeapp.widget.ui.contentRoot
import com.bayaan.nativeapp.widget.ui.playPlaylistCommand
import com.bayaan.nativeapp.widget.ui.playTrackCommand
import com.bayaan.nativeapp.widget.ui.playingTrack
import com.bayaan.nativeapp.widget.ui.recordMissingArtwork
import com.bayaan.nativeapp.widget.ui.widgetSp

class LibraryShelfWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Responsive(setOf(WidgetSizes.MEDIUM, WidgetSizes.LARGE))
    override val stateDefinition: GlanceStateDefinition<*> = PreferencesGlanceStateDefinition

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        WidgetEngineGateway.refreshSnapshotIfStale(context)
        val appWidgetId = GlanceState.appWidgetId(context, id)
        val stored = GlanceState.stored(context, appWidgetId)
        recordMissingArtwork(context, items(resolve(stored)).map { it.surahId }, emptyList())
        provideContent {
            val inputs = GlanceState.current(currentState(), stored)
            val state = remember(inputs) { resolve(inputs) }
            val playing = playingTrack(context, WidgetWireModels.decodeSnapshot(inputs.snapshotJson))
            key(inputs.pushedAt) { Content(context, appWidgetId, state, playing) }
        }
    }

    private fun resolve(inputs: WidgetInputs): LibraryShelfViewState = WidgetWireModels.projectLibraryShelf(
        sourceId = WidgetConfigJson.decodeLibraryShelf(inputs.configJson).sourceId,
        content = WidgetWireModels.decodeContent(inputs.contentJson),
    )

    private fun items(state: LibraryShelfViewState): List<WidgetShelfItem> = when (state) {
        is LibraryShelfViewState.Downloads -> state.items
        is LibraryShelfViewState.Playlist -> state.playlist.items
        else -> emptyList()
    }

    private fun configure(context: Context, appWidgetId: Int): Action = actionStartActivity(
        Intent(context, LibraryShelfConfigActivity::class.java)
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
            .setData(Uri.parse("bayaan-widget://configure/library/$appWidgetId")),
    )

    @Composable
    private fun Content(
        context: Context,
        appWidgetId: Int,
        state: LibraryShelfViewState,
        playing: WidgetTrack?,
    ) {
        val large = LocalSize.current.height >= WidgetSizes.LARGE.height
        val short = WidgetSizes.isShort(LocalSize.current)
        when (state) {
            is LibraryShelfViewState.Downloads -> {
                val root = contentRoot().clickable(appLink(context, "collection/downloads"))
                if (state.items.isEmpty()) {
                    ContentMessage(context, root, "No downloads yet", "Downloaded surahs show here")
                    return
                }
                Shelf(
                    context = context,
                    root = root,
                    large = large,
                    header = { ShelfHeader("Downloads", WidgetText.surahCount(state.count), compact = short) },
                    items = state.items,
                    playing = playing,
                ) { item ->
                    commandAction(
                        context = context,
                        command = playTrackCommand(item.surahId, item.reciterId, item.rewayatId, null),
                        key = "library/downloads/${item.surahId}/${item.reciterId}/${item.rewayatId ?: "any"}",
                    )
                }
            }

            is LibraryShelfViewState.Playlist -> {
                val p = state.playlist
                val root = contentRoot().clickable(appLink(context, "collection/playlists"))
                val playAll = commandAction(context, playPlaylistCommand(p.id, null), "library/playlist/${p.id}")
                val header: @Composable () -> Unit = {
                    ShelfHeader(p.name, WidgetText.surahCount(p.itemCount), compact = short) {
                        PrimaryButton(
                            context = context,
                            playing = false,
                            description = "Play ${p.name}",
                            action = playAll,
                            sizeDp = if (short) 26 else 34,
                        )
                    }
                }
                if (p.items.isEmpty()) {
                    Column(root.padding(14.dp)) {
                        header()
                        Spacer(GlanceModifier.defaultWeight())
                        Text(
                            text = "Open the playlist in ${AppBrand.name(context)}",
                            style = TextStyle(color = WidgetColors.TERTIARY, fontSize = 12.widgetSp),
                        )
                        Spacer(GlanceModifier.defaultWeight())
                    }
                    return
                }
                Shelf(context, root, large, header, p.items, playing) { item ->
                    commandAction(
                        context = context,
                        command = playPlaylistCommand(p.id, item.itemId),
                        key = "library/playlist/${p.id}/${item.itemId}",
                    )
                }
            }

            LibraryShelfViewState.PlaylistUnavailable -> ContentMessage(
                context = context,
                modifier = contentRoot().clickable(configure(context, appWidgetId)),
                title = "Playlist unavailable",
                detail = "Tap to choose another",
            )

            LibraryShelfViewState.NoContent -> ContentMessage(
                context = context,
                modifier = contentRoot().clickable(appLink(context, "")),
                title = "Open ${AppBrand.name(context)}",
                detail = "to load your library",
            )
        }
    }

    @Composable
    private fun Shelf(
        context: Context,
        root: GlanceModifier,
        large: Boolean,
        header: @Composable () -> Unit,
        items: List<WidgetShelfItem>,
        playing: WidgetTrack?,
        action: (WidgetShelfItem) -> Action,
    ) {
        val short = WidgetSizes.isShort(LocalSize.current)
        Column(root.padding((if (short) 12 else 14).dp)) {
            header()
            Spacer(GlanceModifier.height((if (short) 6 else 10).dp))
            items.take(if (large) 12 else 4).chunked(4).forEach { row ->
                Row(GlanceModifier.fillMaxWidth().padding(bottom = 8.dp)) {
                    row.forEachIndexed { i, item ->
                        if (i > 0) Spacer(GlanceModifier.defaultWeight())
                        SurahTile(
                            context = context,
                            surahId = item.surahId,
                            sizeDp = if (large) 52 else if (short) 44 else 48,
                            action = action(item),
                            caption = if (large) item.surahName else null,
                            playing = PlaybackOverrideState.matches(playing, item.surahId, item.reciterId),
                        )
                    }
                }
            }
        }
    }
}
