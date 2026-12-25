package com.bayaan.nativeapp.widget.bedtime

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.toArgb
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
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.state.GlanceStateDefinition
import androidx.glance.state.PreferencesGlanceStateDefinition
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.bayaan.nativeapp.widget.BedtimeConfig
import com.bayaan.nativeapp.widget.GlanceState
import com.bayaan.nativeapp.widget.PlaybackOverrideState
import com.bayaan.nativeapp.widget.WidgetConfigJson
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetGlyphBitmaps
import com.bayaan.nativeapp.widget.WidgetInputs
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.ui.Eyebrow
import com.bayaan.nativeapp.widget.ui.PrimaryButton
import com.bayaan.nativeapp.widget.ui.SurahCard
import com.bayaan.nativeapp.widget.ui.WholeText
import com.bayaan.nativeapp.widget.ui.WidgetColors
import com.bayaan.nativeapp.widget.ui.WidgetPalette
import com.bayaan.nativeapp.widget.ui.WidgetSizes
import com.bayaan.nativeapp.widget.ui.clockTime
import com.bayaan.nativeapp.widget.ui.commandAction
import com.bayaan.nativeapp.widget.ui.playOrPause
import com.bayaan.nativeapp.widget.ui.playingTrack
import com.bayaan.nativeapp.widget.ui.recordMissingArtwork
import com.bayaan.nativeapp.widget.ui.startBedtimeCommand
import com.bayaan.nativeapp.widget.ui.surahNames

class BedtimeWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Responsive(setOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM))
    override val stateDefinition: GlanceStateDefinition<*> = PreferencesGlanceStateDefinition

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        WidgetEngineGateway.refreshSnapshotIfStale(context)
        val stored = GlanceState.stored(context, GlanceState.appWidgetId(context, id))
        recordMissingArtwork(context, listOf(WidgetConfigJson.decodeBedtime(stored.configJson).surahId), emptyList())
        provideContent {
            val inputs = GlanceState.current(currentState(), stored)
            key(inputs.pushedAt) {
                BedtimeContent(context, WidgetConfigJson.decodeBedtime(inputs.configJson), inputs)
            }
        }
    }
}

/** Shared Bedtime widget body used by both `BedtimeWidget` and `BayaanNowWidget` bedtime mode. */
@Composable
fun BedtimeContent(context: Context, config: BedtimeConfig, inputs: WidgetInputs) {
    val content = remember(inputs.contentJson) { WidgetWireModels.decodeContent(inputs.contentJson) }
    val catalog = remember(inputs.catalogJson) { WidgetWireModels.decodeCatalog(inputs.catalogJson) }
    val snapshot = remember(inputs.snapshotJson) { WidgetWireModels.decodeSnapshot(inputs.snapshotJson) }
    val surah = WidgetEngineGateway.surahInfo(context, config.surahId)
    val reciterName = catalog?.reciter(config.reciterId)?.name ?: snapshot?.defaultReciter?.name
    val nowMs = System.currentTimeMillis()
    val sleepAt = content?.sleepTimerEndsAt?.takeIf { it > nowMs }
    val detail = listOfNotNull(
        "${config.minutes} min",
        config.ambient?.let { WidgetConfigJson.ambientLabel(it) },
    ).joinToString(" · ")
    val playing = PlaybackOverrideState.matches(playingTrack(context, snapshot), config.surahId, config.reciterId)
    val action = playOrPause(
        context = context,
        playing = playing,
        play = commandAction(
            context = context,
            command = startBedtimeCommand(config),
            key = "bedtime/${config.surahId}/${config.reciterId ?: "default"}/${config.minutes}/${config.ambient ?: "off"}",
        ),
    )
    val small = LocalSize.current.width < WidgetSizes.MEDIUM.width
    val short = WidgetSizes.isShort(LocalSize.current)
    val subtitle = sleepAt?.let { "Sleep at ${clockTime(context, it)}" } ?: detail
    val moon = ColorProvider(WidgetPalette.MOON)
    val moonArgb = WidgetPalette.MOON.toArgb()
    val bedtimeArgb = WidgetPalette.BEDTIME.toArgb()
    val root = GlanceModifier.fillMaxSize()
        .background(ColorProvider(WidgetPalette.BEDTIME))
        .cornerRadius(20.dp)
        .clickable(action)

    if (small) {
        val moonBmp = remember { WidgetGlyphBitmaps.moon(context, 16, moonArgb) }
        Column(root.padding(12.dp)) {
            Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Image(
                    provider = ImageProvider(moonBmp),
                    contentDescription = null,
                    modifier = GlanceModifier.size(16.dp),
                )
                Spacer(GlanceModifier.width(6.dp))
                Eyebrow("Bedtime", moon)
                Spacer(GlanceModifier.defaultWeight())
                if (!short) SurahCard(context, surah, 36)
            }
            Spacer(GlanceModifier.defaultWeight())
            WholeText(
                context = context,
                names = surahNames(surah?.name.orEmpty()),
                widthDp = LocalSize.current.width.value - 24f,
                maxSp = 16,
                color = WidgetColors.WHITE,
            )
            Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = subtitle,
                    maxLines = 2,
                    modifier = GlanceModifier.defaultWeight(),
                    style = TextStyle(color = WidgetColors.SECONDARY, fontSize = 11.sp),
                )
                Spacer(GlanceModifier.width(4.dp))
                PrimaryButton(
                    context = context,
                    playing = playing,
                    description = "Start bedtime",
                    action = null,
                    sizeDp = 32,
                    fill = moon,
                    glyphArgb = bedtimeArgb,
                )
            }
        }
        return
    }
    val moonBmp = remember { WidgetGlyphBitmaps.moon(context, 13, moonArgb) }
    Row(root.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
        SurahCard(context, surah, if (short) 80 else 92)
        Spacer(GlanceModifier.width(12.dp))
        Column(GlanceModifier.defaultWeight()) {
            Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Image(
                    provider = ImageProvider(moonBmp),
                    contentDescription = null,
                    modifier = GlanceModifier.size(13.dp),
                )
                Spacer(GlanceModifier.width(6.dp))
                Eyebrow("Bedtime", moon)
            }
            WholeText(
                context = context,
                names = surahNames(surah?.name.orEmpty()),
                widthDp = LocalSize.current.width.value - 24f - (if (short) 80f else 92f) - 12f,
                maxSp = 17,
                color = WidgetColors.WHITE,
            )
            if (reciterName != null && !short) {
                Text(
                    text = reciterName,
                    maxLines = 1,
                    style = TextStyle(color = WidgetColors.SECONDARY, fontSize = 12.sp),
                )
            }
            Spacer(GlanceModifier.height(4.dp))
            Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = subtitle,
                    maxLines = 1,
                    modifier = GlanceModifier.defaultWeight(),
                    style = TextStyle(color = WidgetColors.SECONDARY, fontSize = 12.sp),
                )
                PrimaryButton(
                    context = context,
                    playing = playing,
                    description = "Start bedtime",
                    action = null,
                    sizeDp = if (short) 32 else 38,
                    fill = moon,
                    glyphArgb = bedtimeArgb,
                )
            }
        }
    }
}
