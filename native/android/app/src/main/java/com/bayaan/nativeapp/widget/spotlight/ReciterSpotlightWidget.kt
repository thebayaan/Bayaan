package com.bayaan.nativeapp.widget.spotlight

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.SizeMode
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
import androidx.glance.layout.padding
import androidx.glance.layout.width
import androidx.glance.state.GlanceStateDefinition
import androidx.glance.state.PreferencesGlanceStateDefinition
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.bayaan.nativeapp.widget.AppBrand
import com.bayaan.nativeapp.widget.GlanceState
import com.bayaan.nativeapp.widget.PlaybackOverrideState
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetGlyphBitmaps
import com.bayaan.nativeapp.widget.WidgetInputs
import com.bayaan.nativeapp.widget.WidgetSpotlightReciter
import com.bayaan.nativeapp.widget.WidgetText
import com.bayaan.nativeapp.widget.WidgetTrack
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.ui.ContentMessage
import com.bayaan.nativeapp.widget.ui.PrimaryButton
import com.bayaan.nativeapp.widget.ui.ReciterPhoto
import com.bayaan.nativeapp.widget.ui.ReciterSurahRow
import com.bayaan.nativeapp.widget.ui.WholeText
import com.bayaan.nativeapp.widget.ui.WidgetColors
import com.bayaan.nativeapp.widget.ui.WidgetPalette
import com.bayaan.nativeapp.widget.ui.WidgetSizes
import com.bayaan.nativeapp.widget.ui.appLink
import com.bayaan.nativeapp.widget.ui.commandAction
import com.bayaan.nativeapp.widget.ui.playOrPause
import com.bayaan.nativeapp.widget.ui.playReciterCommand
import com.bayaan.nativeapp.widget.ui.playTrackCommand
import com.bayaan.nativeapp.widget.ui.playingTrack
import com.bayaan.nativeapp.widget.ui.reciterNames
import com.bayaan.nativeapp.widget.ui.recordMissingArtwork

class ReciterSpotlightWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Responsive(setOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM))
    override val stateDefinition: GlanceStateDefinition<*> = PreferencesGlanceStateDefinition

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        WidgetEngineGateway.refreshSnapshotIfStale(context)
        val stored = GlanceState.stored(context, GlanceState.appWidgetId(context, id))
        resolve(stored)?.let { recordMissingArtwork(context, it.surahIds, listOf(it.id to it.artworkFile)) }
        provideContent {
            val inputs = GlanceState.current(currentState(), stored)
            val reciter = remember(inputs) { resolve(inputs) }
            val playing = playingTrack(context, WidgetWireModels.decodeSnapshot(inputs.snapshotJson))
            key(inputs.pushedAt) { Content(context, reciter, playing) }
        }
    }

    private fun resolve(inputs: WidgetInputs): WidgetSpotlightReciter? =
        WidgetWireModels.decodeSituational(inputs.situationalJson)?.spotlightReciter
            ?: WidgetWireModels.decodeContent(inputs.contentJson)?.spotlight?.firstOrNull()

    @Composable
    private fun Content(context: Context, r: WidgetSpotlightReciter?, playing: WidgetTrack?) {
        val root = GlanceModifier.fillMaxSize()
            .background(ColorProvider(WidgetPalette.RECITER))
            .cornerRadius(20.dp)
        if (r == null) {
            ContentMessage(context, root.clickable(appLink(context, "")), "Open ${AppBrand.name(context)}", "to meet today's reciter")
            return
        }
        val isPlaying = playing?.reciterId == r.id
        val play = playOrPause(
            context = context,
            playing = isPlaying,
            play = commandAction(context, playReciterCommand(r.id), "spotlight/${r.id}"),
        )
        if (LocalSize.current.width < WidgetSizes.MEDIUM.width) {
            val size = LocalSize.current
            val scrimBmp = remember { WidgetGlyphBitmaps.scrimInk(context) }
            Box(root.clickable(play)) {
                ReciterPhoto(
                    context = context,
                    file = r.artworkFile,
                    name = r.name,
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
                        PrimaryButton(context, isPlaying, "Play ${r.name}", action = null, sizeDp = 34)
                    }
                    Spacer(GlanceModifier.defaultWeight())
                    Text(
                        text = SPOTLIGHT_LABEL,
                        maxLines = 1,
                        modifier = GlanceModifier.padding(horizontal = 2.dp),
                        style = TextStyle(color = ColorProvider(WidgetPalette.GOLD), fontSize = 10.sp, fontWeight = FontWeight.Bold),
                    )
                    WholeText(
                        context = context,
                        names = reciterNames(r.name),
                        widthDp = size.width.value - 24f,
                        maxSp = 14,
                        color = WidgetColors.WHITE,
                        maxLines = 2,
                        modifier = GlanceModifier.padding(horizontal = 2.dp),
                    )
                }
            }
            return
        }
        Row(root.padding(12.dp)) {
            ReciterPhoto(context, r.artworkFile, r.name, 86, 86, 14)
            Spacer(GlanceModifier.width(12.dp))
            Column(GlanceModifier.defaultWeight().fillMaxHeight()) {
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Column(GlanceModifier.defaultWeight()) {
                        Text(
                            text = SPOTLIGHT_LABEL,
                            maxLines = 1,
                            style = TextStyle(color = ColorProvider(WidgetPalette.GOLD), fontSize = 10.sp, fontWeight = FontWeight.Bold),
                        )
                        WholeText(
                            context = context,
                            names = reciterNames(r.name),
                            widthDp = LocalSize.current.width.value - 24f - 86f - 12f - 42f,
                            maxSp = 14,
                            color = WidgetColors.WHITE,
                        )
                    }
                    Spacer(GlanceModifier.width(8.dp))
                    PrimaryButton(context, isPlaying, "Play ${r.name}", play, sizeDp = 34)
                }
                val visibleSurahs = if (WidgetSizes.isShort(LocalSize.current)) {
                    listOfNotNull(
                        r.surahIds.firstOrNull { PlaybackOverrideState.matches(playing, it, r.id) }
                            ?: r.surahIds.firstOrNull(),
                    )
                } else {
                    r.surahIds
                }
                visibleSurahs.forEach { surahId ->
                    val surah = WidgetEngineGateway.surahInfo(context, surahId) ?: return@forEach
                    val rowPlaying = PlaybackOverrideState.matches(playing, surahId, r.id)
                    val action = playOrPause(
                        context = context,
                        playing = rowPlaying,
                        play = commandAction(
                            context = context,
                            command = playTrackCommand(surahId, r.id, null, null),
                            key = "spotlight/${r.id}/$surahId",
                        ),
                    )
                    ReciterSurahRow(context, surah, rowPlaying, action)
                }
            }
        }
    }

    private companion object {
        const val SPOTLIGHT_LABEL = "Today's reciter"
    }
}
