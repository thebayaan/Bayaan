package com.bayaan.nativeapp.widget.recentlyplayed

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.SizeMode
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
import com.bayaan.nativeapp.widget.AppBrand
import com.bayaan.nativeapp.widget.GlanceState
import com.bayaan.nativeapp.widget.PlaybackOverrideState
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetInputs
import com.bayaan.nativeapp.widget.WidgetTrack
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.ui.ContentMessage
import com.bayaan.nativeapp.widget.ui.ShelfHeader
import com.bayaan.nativeapp.widget.ui.SurahTile
import com.bayaan.nativeapp.widget.ui.WidgetSizes
import com.bayaan.nativeapp.widget.ui.appLink
import com.bayaan.nativeapp.widget.ui.commandAction
import com.bayaan.nativeapp.widget.ui.contentRoot
import com.bayaan.nativeapp.widget.ui.playTrackCommand
import com.bayaan.nativeapp.widget.ui.playingTrack
import com.bayaan.nativeapp.widget.ui.recordMissingArtwork

class RecentlyPlayedWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Responsive(setOf(WidgetSizes.MEDIUM, WidgetSizes.LARGE))
    override val stateDefinition: GlanceStateDefinition<*> = PreferencesGlanceStateDefinition

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        WidgetEngineGateway.refreshSnapshotFromEngine(context)
        val stored = GlanceState.stored(context, GlanceState.appWidgetId(context, id))
        val (tracks, _) = resolveShelf(stored)
        recordMissingArtwork(context, tracks.map { it.surahId }, emptyList())
        provideContent {
            val inputs = GlanceState.current(currentState(), stored)
            val shelf = remember(inputs) { resolveShelf(inputs) }
            val playing = playingTrack(context, WidgetWireModels.decodeSnapshot(inputs.snapshotJson))
            key(inputs.pushedAt) { Content(context, shelf.first, shelf.second, playing) }
        }
    }

    private fun resolveShelf(inputs: WidgetInputs): Pair<List<WidgetTrack>, Boolean> {
        val sit = WidgetWireModels.decodeSituational(inputs.situationalJson)
        if (sit != null && sit.recentTracks.isNotEmpty()) {
            return sit.recentTracks to sit.recentIsSuggestion
        }
        val snapshot = WidgetWireModels.decodeSnapshot(inputs.snapshotJson) ?: return emptyList<WidgetTrack>() to false
        val real = snapshot.recent.filter { !it.isUserUpload && it.surahId in 1..114 }.take(6)
        return real to false
    }

    @Composable
    private fun Content(
        context: Context,
        tracks: List<WidgetTrack>,
        isSuggestion: Boolean,
        playing: WidgetTrack?,
    ) {
        val large = LocalSize.current.height >= WidgetSizes.LARGE.height
        val short = WidgetSizes.isShort(LocalSize.current)
        val root = contentRoot().clickable(appLink(context, "player"))
        if (tracks.isEmpty()) {
            ContentMessage(context, root, "Open ${AppBrand.name(context)}", "Your recent surahs show here")
            return
        }
        Column(root.padding((if (short) 12 else 14).dp)) {
            ShelfHeader(
                title = if (isSuggestion) "Start listening" else "Recently Played",
                detail = null,
                compact = short,
            )
            Spacer(GlanceModifier.height((if (short) 6 else 10).dp))
            tracks.take(if (large) 6 else 4).chunked(if (large) 3 else 4).forEach { row ->
                Row(GlanceModifier.fillMaxWidth().padding(bottom = 8.dp)) {
                    row.forEachIndexed { i, t ->
                        if (i > 0) Spacer(GlanceModifier.defaultWeight())
                        val action = commandAction(
                            context = context,
                            command = playTrackCommand(t.surahId, t.reciterId, t.rewayatId, null),
                            key = "recent/${t.surahId}/${t.reciterId}/${t.rewayatId ?: "any"}",
                        )
                        SurahTile(
                            context = context,
                            surahId = t.surahId,
                            sizeDp = if (large) 72 else if (short) 46 else 52,
                            action = action,
                            caption = if (large) t.reciterName else null,
                            playing = PlaybackOverrideState.matches(playing, t.surahId, t.reciterId),
                        )
                    }
                }
            }
        }
    }
}
