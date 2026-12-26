package com.bayaan.nativeapp.widget.pinnedreciter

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
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.ContentScale
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.width
import androidx.glance.state.GlanceStateDefinition
import androidx.glance.state.PreferencesGlanceStateDefinition
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextAlign
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.bayaan.nativeapp.widget.GlanceState
import com.bayaan.nativeapp.widget.PinnedReciterViewState
import com.bayaan.nativeapp.widget.PlaybackOverrideState
import com.bayaan.nativeapp.widget.WidgetConfigJson
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetGlyphBitmaps
import com.bayaan.nativeapp.widget.WidgetInputs
import com.bayaan.nativeapp.widget.WidgetTrack
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.ui.Logo
import com.bayaan.nativeapp.widget.ui.PrimaryButton
import com.bayaan.nativeapp.widget.ui.ReciterPhoto
import com.bayaan.nativeapp.widget.ui.ReciterSurahRow
import com.bayaan.nativeapp.widget.ui.WholeText
import com.bayaan.nativeapp.widget.ui.WidgetColors
import com.bayaan.nativeapp.widget.ui.WidgetPalette
import com.bayaan.nativeapp.widget.ui.WidgetSizes
import com.bayaan.nativeapp.widget.ui.commandAction
import com.bayaan.nativeapp.widget.ui.playOrPause
import com.bayaan.nativeapp.widget.ui.playReciterCommand
import com.bayaan.nativeapp.widget.ui.playTrackCommand
import com.bayaan.nativeapp.widget.ui.playingTrack
import com.bayaan.nativeapp.widget.ui.reciterNames
import com.bayaan.nativeapp.widget.ui.recordMissingArtwork
import com.bayaan.nativeapp.widget.ui.widgetSp

class PinnedReciterWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Responsive(setOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM))
    override val stateDefinition: GlanceStateDefinition<*> = PreferencesGlanceStateDefinition

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        WidgetEngineGateway.refreshSnapshotIfStale(context)
        val appWidgetId = GlanceState.appWidgetId(context, id)
        val stored = GlanceState.stored(context, appWidgetId)
        recordArtwork(context, stored)
        provideContent {
            val inputs = GlanceState.current(currentState(), stored)
            val state = remember(inputs) { resolve(inputs) }
            val playing = playingTrack(context, WidgetWireModels.decodeSnapshot(inputs.snapshotJson))
            key(inputs.pushedAt) { Content(context, appWidgetId, state, playing) }
        }
    }

    private fun resolve(inputs: WidgetInputs): PinnedReciterViewState = WidgetWireModels.projectPinnedReciter(
        config = WidgetConfigJson.decodePinnedReciter(inputs.configJson),
        catalog = WidgetWireModels.decodeCatalog(inputs.catalogJson),
        snapshot = WidgetWireModels.decodeSnapshot(inputs.snapshotJson),
    )

    private fun recordArtwork(context: Context, stored: WidgetInputs) {
        val state = resolve(stored) as? PinnedReciterViewState.Ready ?: return
        recordMissingArtwork(context, state.rows.map { it.surahId }, listOf(state.id to state.artworkFile))
    }

    @Composable
    private fun Content(
        context: Context,
        appWidgetId: Int,
        state: PinnedReciterViewState,
        playing: WidgetTrack?,
    ) {
        val root = GlanceModifier.fillMaxSize()
            .background(ColorProvider(WidgetPalette.RECITER))
            .cornerRadius(20.dp)
        when (state) {
            is PinnedReciterViewState.Ready ->
                if (LocalSize.current.width >= WidgetSizes.MEDIUM.width) {
                    Medium(context, state, root, playing)
                } else {
                    Small(context, state, root, playing)
                }
            PinnedReciterViewState.Unavailable ->
                Message(context, appWidgetId, root, "Reciter unavailable", "Tap to choose another")
            PinnedReciterViewState.Unset ->
                Message(context, appWidgetId, root, "Choose a reciter", "Tap to pick one")
        }
    }

    @Composable
    private fun Small(
        context: Context,
        state: PinnedReciterViewState.Ready,
        root: GlanceModifier,
        playing: WidgetTrack?,
    ) {
        val isPlaying = playing?.reciterId == state.id
        val play = playOrPause(
            context = context,
            playing = isPlaying,
            play = commandAction(context, playReciterCommand(state.id), "reciter/${state.id}"),
        )
        val size = LocalSize.current
        val scrimBmp = remember { WidgetGlyphBitmaps.scrimInk(context) }
        Box(root.clickable(play)) {
            ReciterPhoto(
                context = context,
                file = state.artworkFile,
                name = state.name,
                widthDp = size.width.value.toInt(),
                heightDp = size.height.value.toInt(),
                cornerDp = 20,
            )
            Image(
                provider = ImageProvider(scrimBmp),
                contentDescription = null,
                modifier = GlanceModifier.fillMaxSize(),
                contentScale = ContentScale.FillBounds,
            )
            Column(GlanceModifier.fillMaxSize().padding(10.dp)) {
                Row(GlanceModifier.fillMaxWidth()) {
                    Spacer(GlanceModifier.defaultWeight())
                    PrimaryButton(context, isPlaying, "Play ${state.name}", action = null, sizeDp = 34)
                }
                Spacer(GlanceModifier.defaultWeight())
                WholeText(
                    context = context,
                    names = reciterNames(state.name),
                    widthDp = size.width.value - 24f,
                    maxSp = 14,
                    color = WidgetColors.WHITE,
                    maxLines = 2,
                    modifier = GlanceModifier.padding(horizontal = 2.dp),
                )
            }
        }
    }

    @Composable
    private fun Medium(
        context: Context,
        state: PinnedReciterViewState.Ready,
        root: GlanceModifier,
        playing: WidgetTrack?,
    ) {
        val isPlaying = playing?.reciterId == state.id
        val play = playOrPause(
            context = context,
            playing = isPlaying,
            play = commandAction(context, playReciterCommand(state.id), "reciter/${state.id}"),
        )
        val short = WidgetSizes.isShort(LocalSize.current)
        val visibleRows = if (short) {
            listOfNotNull(
                state.rows.firstOrNull { PlaybackOverrideState.matches(playing, it.surahId, state.id) }
                    ?: state.rows.firstOrNull(),
            )
        } else {
            state.rows
        }
        Row(root.padding(12.dp)) {
            ReciterPhoto(context, state.artworkFile, state.name, 86, 86, 14)
            Spacer(GlanceModifier.width(12.dp))
            Column(GlanceModifier.defaultWeight().fillMaxHeight()) {
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    WholeText(
                        context = context,
                        names = reciterNames(state.name),
                        widthDp = LocalSize.current.width.value - 24f - 86f - 12f - 34f,
                        maxSp = 14,
                        color = WidgetColors.WHITE,
                        maxLines = 2,
                        modifier = GlanceModifier.defaultWeight(),
                    )
                    PrimaryButton(context, isPlaying, "Play ${state.name}", play, sizeDp = 34)
                }
                visibleRows.forEach { row ->
                    val surah = WidgetEngineGateway.surahInfo(context, row.surahId) ?: return@forEach
                    val rowPlaying = PlaybackOverrideState.matches(playing, row.surahId, state.id)
                    val action = playOrPause(
                        context = context,
                        playing = rowPlaying,
                        play = commandAction(
                            context = context,
                            command = playTrackCommand(row.surahId, state.id, row.rewayatId, null),
                            key = "reciter/${state.id}/${row.surahId}/${row.rewayatId ?: "any"}",
                        ),
                    )
                    ReciterSurahRow(context, surah, rowPlaying, action)
                }
            }
        }
    }

    @Composable
    private fun Message(
        context: Context,
        appWidgetId: Int,
        root: GlanceModifier,
        title: String,
        detail: String,
    ) {
        val configure = actionStartActivity(
            Intent(context, PinnedReciterConfigActivity::class.java)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
                .setData(Uri.parse("bayaan-widget://configure/reciter/$appWidgetId")),
        )
        Column(
            modifier = root.padding(12.dp).clickable(configure),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Logo(context, 20)
            Spacer(GlanceModifier.height(6.dp))
            Text(
                text = title,
                style = TextStyle(
                    color = WidgetColors.WHITE,
                    fontSize = 13.widgetSp,
                    fontWeight = FontWeight.Bold,
                    textAlign = TextAlign.Center,
                ),
            )
            Text(
                text = detail,
                style = TextStyle(
                    color = WidgetColors.TERTIARY,
                    fontSize = 11.widgetSp,
                    textAlign = TextAlign.Center,
                ),
            )
        }
    }
}
