package com.bayaan.nativeapp.widget.bayaannow

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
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
import com.bayaan.core.ffi.FfiWidgetBayaanNowMode
import com.bayaan.nativeapp.widget.AppBrand
import com.bayaan.nativeapp.widget.GlanceState
import com.bayaan.nativeapp.widget.PlaybackOverrideState
import com.bayaan.nativeapp.widget.WidgetConfigJson
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetInputs
import com.bayaan.nativeapp.widget.WidgetSnapshot
import com.bayaan.nativeapp.widget.WidgetText
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.adhkar.AdhkarContent
import com.bayaan.nativeapp.widget.bedtime.BedtimeContent
import com.bayaan.nativeapp.widget.ui.ContentMessage
import com.bayaan.nativeapp.widget.ui.Eyebrow
import com.bayaan.nativeapp.widget.ui.PrimaryButton
import com.bayaan.nativeapp.widget.ui.ReciterPhoto
import com.bayaan.nativeapp.widget.ui.SurahCard
import com.bayaan.nativeapp.widget.ui.SurahTint
import com.bayaan.nativeapp.widget.ui.WholeText
import com.bayaan.nativeapp.widget.ui.WidgetColors
import com.bayaan.nativeapp.widget.ui.WidgetSizes
import com.bayaan.nativeapp.widget.ui.appLink
import com.bayaan.nativeapp.widget.ui.commandAction
import com.bayaan.nativeapp.widget.ui.contentRoot
import com.bayaan.nativeapp.widget.ui.playTrackCommand
import com.bayaan.nativeapp.widget.ui.reciterNames
import com.bayaan.nativeapp.widget.ui.recordMissingArtwork
import com.bayaan.nativeapp.widget.ui.surahCardShowsName
import com.bayaan.nativeapp.widget.ui.surahNames
import org.json.JSONObject

class BayaanNowWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Responsive(
        setOf(WidgetSizes.SMALL, WidgetSizes.SMALL_TALL, WidgetSizes.MEDIUM, WidgetSizes.MEDIUM_TALL),
    )
    override val stateDefinition: GlanceStateDefinition<*> = PreferencesGlanceStateDefinition

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        WidgetEngineGateway.refreshSnapshotIfStale(context)
        val stored = GlanceState.stored(context, GlanceState.appWidgetId(context, id))
        val snapshot = WidgetWireModels.decodeSnapshot(stored.snapshotJson)
        val track = snapshot?.nowPlaying?.track ?: snapshot?.recent?.firstOrNull() ?: snapshot?.upNext?.firstOrNull()
        recordMissingArtwork(
            context = context,
            surahIds = listOfNotNull(track?.surahId?.takeIf { it in 1..114 }, WidgetConfigJson.DEFAULT_BEDTIME_SURAH),
            reciters = emptyList(),
        )
        runCatching {
            BayaanNowTrackEndWorker.schedule(
                context = context,
                endMs = PlaybackOverrideState.trackEndMs(snapshot),
                nowMs = System.currentTimeMillis(),
            )
        }
        provideContent {
            val inputs = GlanceState.current(currentState(), stored)
            key(inputs.pushedAt) { Content(context, inputs) }
        }
    }

    @Composable
    private fun Content(context: Context, inputs: WidgetInputs) {
        val now = System.currentTimeMillis()
        val snapshot = remember(inputs.snapshotJson) { WidgetWireModels.decodeSnapshot(inputs.snapshotJson) }
        val situational = remember(inputs.situationalJson) { WidgetWireModels.decodeSituational(inputs.situationalJson) }
        val playing = PlaybackOverrideState.playingAt(snapshot, now)
        val mode = if (playing) {
            FfiWidgetBayaanNowMode.LISTENING
        } else {
            situational?.bayaanNowMode ?: FfiWidgetBayaanNowMode.LISTENING
        }
        when (mode) {
            FfiWidgetBayaanNowMode.LISTENING -> NowPlayingCard(context, snapshot, now)
            FfiWidgetBayaanNowMode.MORNING_ADHKAR, FfiWidgetBayaanNowMode.EVENING_ADHKAR -> AdhkarContent(context, now)
            FfiWidgetBayaanNowMode.BEDTIME -> BedtimeContent(context, WidgetConfigJson.DEFAULT_BEDTIME, inputs)
        }
    }
}

@Composable
fun NowPlayingCard(context: Context, snapshot: WidgetSnapshot?, nowMs: Long) {
    val np = snapshot?.nowPlaying
    val track = np?.track ?: snapshot?.recent?.firstOrNull() ?: snapshot?.upNext?.firstOrNull()
    val root = contentRoot().clickable(appLink(context, "player"))
    if (track == null) {
        ContentMessage(context, root, "Open ${AppBrand.name(context)}", "Start listening")
        return
    }
    val playing = PlaybackOverrideState.playingAt(snapshot, nowMs)
    val action = when {
        np != null -> commandAction(
            context = context,
            command = JSONObject().put("type", "setPlayback").put("playing", !playing),
            key = "now/playback/${!playing}",
        )
        track.isUserUpload || track.surahId !in 1..114 -> appLink(context, "player")
        else -> commandAction(
            context = context,
            command = playTrackCommand(track.surahId, track.reciterId, track.rewayatId, null),
            key = "now/play/${track.surahId}/${track.reciterId}/${track.rewayatId ?: "any"}",
        )
    }
    val surah = if (track.isUserUpload) null else WidgetEngineGateway.surahInfo(context, track.surahId)
    val small = LocalSize.current.width < WidgetSizes.MEDIUM.width
    val short = WidgetSizes.isShort(LocalSize.current)
    val cardNamed = surah != null && surahCardShowsName(context, surah)
    val art = if (small) (if (cardNamed) 52 else 36) else if (short) 80 else 92
    val tinted = GlanceModifier.fillMaxSize()
        .background(ColorProvider(SurahTint.deep(surah?.id ?: 0)))
        .cornerRadius(20.dp)
        .clickable(appLink(context, "player"))

    @Composable
    fun Art() {
        if (surah != null) {
            SurahCard(context, surah, art)
        } else {
            ReciterPhoto(context, track.artworkFile, track.reciterName, art, art, art / 6)
        }
    }

    if (small) {
        val widthDp = LocalSize.current.width.value.toInt()
        val reciterLine = WidgetText.fitName(track.reciterName, maxOf(6, (widthDp - 60) / 7))
        if (!cardNamed) {
            // The picture does not name the surah: the name gets the whole width below, as on Quick Surah.
            Column(tinted.padding(12.dp)) {
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Art()
                    Spacer(GlanceModifier.defaultWeight())
                    PrimaryButton(context, playing, "Play", action, sizeDp = 32)
                }
                Spacer(GlanceModifier.defaultWeight())
                WholeText(
                    context = context,
                    names = surahNames(track.surahName),
                    widthDp = widthDp - 24f,
                    maxSp = 14,
                    color = WidgetColors.WHITE,
                )
                Text(
                    text = reciterLine,
                    maxLines = 1,
                    style = TextStyle(color = WidgetColors.SECONDARY, fontSize = 12.sp, fontWeight = FontWeight.Medium),
                )
            }
            return
        }
        Column(tinted.padding(12.dp)) {
            Art()
            Spacer(GlanceModifier.defaultWeight())
            Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = reciterLine,
                    maxLines = 1,
                    modifier = GlanceModifier.defaultWeight(),
                    style = TextStyle(color = WidgetColors.SECONDARY, fontSize = 12.sp, fontWeight = FontWeight.Medium),
                )
                Spacer(GlanceModifier.width(4.dp))
                PrimaryButton(context, playing, "Play", action, sizeDp = 32)
            }
        }
        return
    }
    val textWidth = LocalSize.current.width.value - 24f - art - 12f - 8f - 40f
    Row(tinted.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
        Art()
        Spacer(GlanceModifier.width(12.dp))
        Column(GlanceModifier.defaultWeight()) {
            WholeText(
                context = context,
                names = listOf((if (playing) "Now playing" else "Continue listening").uppercase()),
                widthDp = textWidth,
                maxSp = 10,
                color = WidgetColors.SECONDARY,
            )
            WholeText(
                context = context,
                names = surahNames(track.surahName),
                widthDp = textWidth,
                maxSp = 17,
                color = WidgetColors.WHITE,
            )
            WholeText(
                context = context,
                names = reciterNames(track.reciterName),
                widthDp = textWidth,
                maxSp = 12,
                color = WidgetColors.SECONDARY,
                fontWeight = FontWeight.Normal,
            )
        }
        Spacer(GlanceModifier.width(8.dp))
        PrimaryButton(context, playing, "Play", action, sizeDp = 40)
    }
}
