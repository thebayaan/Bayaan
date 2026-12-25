package com.bayaan.nativeapp.widget.ui

import android.content.Context
import android.text.format.DateFormat
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.appwidget.cornerRadius
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextAlign
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.bayaan.nativeapp.widget.BedtimeConfig
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetGlyphBitmaps
import com.bayaan.nativeapp.widget.WidgetSnapshot
import com.bayaan.nativeapp.widget.WidgetSurahInfo
import org.json.JSONObject
import java.util.Date

fun contentRoot(): GlanceModifier =
    GlanceModifier.fillMaxSize().background(WidgetColors.BACKGROUND).cornerRadius(20.dp)

@Composable
fun ShelfHeader(
    title: String,
    detail: String?,
    compact: Boolean = false,
    leading: (@Composable () -> Unit)? = null,
) {
    Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        if (leading != null) {
            leading()
            Spacer(GlanceModifier.width(8.dp))
        }
        if (compact) {
            Row(GlanceModifier.defaultWeight(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = title,
                    maxLines = 1,
                    style = TextStyle(color = WidgetColors.WHITE, fontSize = 14.widgetSp, fontWeight = FontWeight.Bold),
                )
                if (detail != null) {
                    Text(
                        text = "  ·  $detail",
                        maxLines = 1,
                        style = TextStyle(color = WidgetColors.SECONDARY, fontSize = 11.widgetSp),
                    )
                }
            }
        } else {
            Column(GlanceModifier.defaultWeight()) {
                Text(
                    text = title,
                    maxLines = 1,
                    style = TextStyle(color = WidgetColors.WHITE, fontSize = 15.widgetSp, fontWeight = FontWeight.Bold),
                )
                if (detail != null) {
                    Text(
                        text = detail,
                        maxLines = 1,
                        style = TextStyle(color = WidgetColors.SECONDARY, fontSize = 11.widgetSp),
                    )
                }
            }
        }
    }
}

@Composable
fun SurahTile(
    context: Context,
    surahId: Int,
    sizeDp: Int,
    action: Action,
    caption: String? = null,
    playing: Boolean = false,
) {
    val surah = WidgetEngineGateway.surahInfo(context, surahId)
    Column(
        modifier = GlanceModifier.clickable(playOrPause(context, playing, action)),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(GlanceModifier.size(sizeDp.dp)) {
            SurahCard(context, surah, sizeDp)
            if (playing) PlayingTileOverlay(context, sizeDp)
        }
        if (caption != null && !(caption == surah?.name && surahCardShowsName(context, surah))) {
            Spacer(GlanceModifier.height(3.dp))
            WholeText(
                context = context,
                names = surahNames(caption),
                widthDp = sizeDp.toFloat(),
                maxSp = 10,
                color = WidgetColors.SECONDARY,
                fontWeight = FontWeight.Normal,
                textAlign = TextAlign.Center,
                modifier = GlanceModifier.width(sizeDp.dp),
            )
        }
    }
}

@Composable
fun ReciterSurahRow(
    context: Context,
    surah: WidgetSurahInfo,
    playing: Boolean,
    action: Action,
) {
    val color = if (playing) ColorProvider(WidgetPalette.ACCENT) else WidgetColors.WHITE
    Row(
        modifier = GlanceModifier.fillMaxWidth().padding(top = 6.dp).clickable(action),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        SurahCard(context, surah, 24)
        Spacer(GlanceModifier.width(8.dp))
        Text(
            text = surah.name,
            maxLines = 1,
            style = TextStyle(color = color, fontSize = 13.widgetSp, fontWeight = FontWeight.Bold),
        )
        if (playing) {
            Spacer(GlanceModifier.width(5.dp))
            val pauseBmp = remember { WidgetGlyphBitmaps.pause(context, 10, WidgetPalette.ACCENT.toArgb()) }
            Image(
                provider = ImageProvider(pauseBmp),
                contentDescription = "Pause",
                modifier = GlanceModifier.size(10.dp),
            )
        }
    }
}

@Composable
fun ContentMessage(
    context: Context,
    modifier: GlanceModifier,
    title: String,
    detail: String?,
) {
    Column(
        modifier = modifier.padding(12.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Logo(context, 18)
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
        if (detail != null) {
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

fun clockTime(context: Context, epochMs: Long): String =
    DateFormat.getTimeFormat(context).format(Date(epochMs))

fun playPlaylistCommand(playlistId: String, itemId: String?): JSONObject =
    JSONObject()
        .put("type", "playPlaylist")
        .put("playlistId", playlistId)
        .put("itemId", itemId ?: JSONObject.NULL)

fun startBedtimeCommand(config: BedtimeConfig): JSONObject =
    JSONObject()
        .put("type", "startBedtime")
        .put("surahId", config.surahId)
        .put("reciterId", config.reciterId ?: JSONObject.NULL)
        .put("sleepMinutes", config.minutes)
        .put("ambient", config.ambient ?: JSONObject.NULL)

fun playAdhkarCommand(superId: String, dhikrId: String?): JSONObject =
    JSONObject()
        .put("type", "playAdhkar")
        .put("superId", superId)
        .put("dhikrId", dhikrId ?: JSONObject.NULL)

fun setAdhkarPlaybackCommand(playing: Boolean): JSONObject =
    JSONObject().put("type", "setAdhkarPlayback").put("playing", playing)

fun adhkarPlaying(snapshot: WidgetSnapshot?, superId: String): Boolean =
    snapshot?.adhkar?.let { it.superId == superId && it.isPlaying } == true

fun adhkarListenAction(context: Context, playing: Boolean, superId: String, dhikrId: String?): Action =
    if (playing) {
        commandAction(context, setAdhkarPlaybackCommand(false), "adhkar/pause")
    } else {
        commandAction(context, playAdhkarCommand(superId, dhikrId), "adhkar/play/$superId/${dhikrId ?: "start"}")
    }
