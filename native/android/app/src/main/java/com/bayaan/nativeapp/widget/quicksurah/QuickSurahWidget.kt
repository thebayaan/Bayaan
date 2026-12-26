package com.bayaan.nativeapp.widget.quicksurah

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
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.RowScope
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.width
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.state.GlanceStateDefinition
import androidx.glance.state.PreferencesGlanceStateDefinition
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.bayaan.nativeapp.widget.AppBrand
import com.bayaan.nativeapp.widget.GlanceState
import com.bayaan.nativeapp.widget.PlaybackOverrideState
import com.bayaan.nativeapp.widget.WidgetConfigJson
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetInputs
import com.bayaan.nativeapp.widget.WidgetSurahInfo
import com.bayaan.nativeapp.widget.WidgetText
import com.bayaan.nativeapp.widget.WidgetTrack
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.ui.PrimaryButton
import com.bayaan.nativeapp.widget.ui.ReciterPhoto
import com.bayaan.nativeapp.widget.ui.SurahCard
import com.bayaan.nativeapp.widget.ui.SurahTile
import com.bayaan.nativeapp.widget.ui.SurahTint
import com.bayaan.nativeapp.widget.ui.WholeText
import com.bayaan.nativeapp.widget.ui.WidgetColors
import com.bayaan.nativeapp.widget.ui.WidgetPalette
import com.bayaan.nativeapp.widget.ui.WidgetSizes
import com.bayaan.nativeapp.widget.ui.commandAction
import com.bayaan.nativeapp.widget.ui.playOrPause
import com.bayaan.nativeapp.widget.ui.playTrackCommand
import com.bayaan.nativeapp.widget.ui.playingTrack
import com.bayaan.nativeapp.widget.ui.recordMissingArtwork
import com.bayaan.nativeapp.widget.ui.surahCardShowsName
import com.bayaan.nativeapp.widget.ui.reciterNames
import com.bayaan.nativeapp.widget.ui.surahNames
import com.bayaan.nativeapp.widget.ui.widgetSp

class QuickSurahWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Responsive(setOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM))
    override val stateDefinition: GlanceStateDefinition<*> = PreferencesGlanceStateDefinition

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        WidgetEngineGateway.refreshSnapshotIfStale(context)
        val stored = GlanceState.stored(context, GlanceState.appWidgetId(context, id))
        recordArtwork(context, stored)
        provideContent {
            val inputs = GlanceState.current(currentState(), stored)
            val config = remember(inputs.configJson) { WidgetConfigJson.decodeQuickSurah(inputs.configJson) }
            val catalog = remember(inputs.catalogJson) { WidgetWireModels.decodeCatalog(inputs.catalogJson) }
            val snapshot = remember(inputs.snapshotJson) { WidgetWireModels.decodeSnapshot(inputs.snapshotJson) }
            val reciter = catalog?.reciter(config.reciterId)
            key(inputs.pushedAt) {
                Content(
                    context = context,
                    surahs = config.surahIds.mapNotNull { WidgetEngineGateway.surahInfo(context, it) },
                    reciterId = reciter?.id,
                    reciterName = reciter?.name ?: snapshot?.defaultReciter?.name ?: "Default reciter",
                    photoId = reciter?.id ?: snapshot?.defaultReciter?.id,
                    photoFile = reciter?.artworkFile ?: snapshot?.defaultReciter?.artworkFile,
                    playing = playingTrack(context, snapshot),
                )
            }
        }
    }

    private fun recordArtwork(context: Context, stored: WidgetInputs) {
        val config = WidgetConfigJson.decodeQuickSurah(stored.configJson)
        val catalog = WidgetWireModels.decodeCatalog(stored.catalogJson)
        val snapshot = WidgetWireModels.decodeSnapshot(stored.snapshotJson)
        val reciter = catalog?.reciter(config.reciterId)
        val shown = reciter?.let { it.id to it.artworkFile }
            ?: snapshot?.defaultReciter?.let { it.id to it.artworkFile }
        recordMissingArtwork(context, config.surahIds, listOfNotNull(shown))
    }

    @Composable
    private fun Content(
        context: Context,
        surahs: List<WidgetSurahInfo>,
        reciterId: String?,
        reciterName: String,
        photoId: String?,
        photoFile: String?,
        playing: WidgetTrack?,
    ) {
        val first = surahs.firstOrNull()
        val small = LocalSize.current.width < WidgetSizes.MEDIUM.width
        val tint = if (small && first != null) SurahTint.deep(first.id) else WidgetPalette.INK
        val root = GlanceModifier.fillMaxSize().background(ColorProvider(tint)).cornerRadius(20.dp)
        if (first == null) {
            Box(root.padding(14.dp), contentAlignment = Alignment.Center) {
                Text(
                    text = "Open ${AppBrand.name(context)} to set up",
                    style = TextStyle(color = WidgetColors.WHITE, fontWeight = FontWeight.Medium),
                )
            }
            return
        }
        val playingId = surahs.firstOrNull { PlaybackOverrideState.matches(playing, it.id, reciterId) }?.id
        if (!small) {
            Column(root.padding(horizontal = 14.dp, vertical = 10.dp)) {
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    if (photoId != null) {
                        ReciterPhoto(context, photoFile, reciterName, 20, 20, 10)
                        Spacer(GlanceModifier.width(8.dp))
                    }
                    WholeText(
                        context = context,
                        names = reciterNames(reciterName).map { "with $it" },
                        widthDp = LocalSize.current.width.value - 28f - (if (photoId != null) 28f else 0f),
                        maxSp = 12,
                        color = WidgetColors.SECONDARY,
                        fontWeight = FontWeight.Medium,
                    )
                }
                val short = WidgetSizes.isShort(LocalSize.current)
                Spacer(GlanceModifier.height(if (short) 7.dp else 10.dp))
                Row(GlanceModifier.fillMaxWidth()) {
                    for (i in 0 until 4) {
                        Tile(context, surahs.getOrNull(i), reciterId, surahs.getOrNull(i)?.id == playingId, if (short) 42 else 48)
                    }
                }
            }
            return
        }
        val isPlaying = playingId == first.id
        val play = commandAction(
            context = context,
            command = playTrackCommand(first.id, reciterId, null, null),
            key = "quick/${first.id}/${reciterId ?: "default"}",
        )
        val cardNamed = surahCardShowsName(context, first)
        val widthDp = LocalSize.current.width.value.toInt()
        val reciterLine = WidgetText.fitName(reciterName, maxOf(6, (widthDp - 60) / 7))
        if (!cardNamed) {
            Column(root.padding(12.dp).clickable(playOrPause(context, isPlaying, play))) {
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    SurahCard(context, first, 36)
                    Spacer(GlanceModifier.defaultWeight())
                    PrimaryButton(context, isPlaying, "Play ${first.name}", action = null, sizeDp = 32)
                }
                Spacer(GlanceModifier.defaultWeight())
                WholeText(
                    context = context,
                    names = surahNames(first.name),
                    widthDp = widthDp - 24f,
                    maxSp = 14,
                    color = WidgetColors.WHITE,
                )
                Text(
                    text = reciterLine,
                    maxLines = 1,
                    style = TextStyle(color = WidgetColors.SECONDARY, fontSize = 12.widgetSp, fontWeight = FontWeight.Medium),
                )
            }
            return
        }
        Column(root.padding(12.dp).clickable(playOrPause(context, isPlaying, play))) {
            SurahCard(context, first, 52)
            Spacer(GlanceModifier.defaultWeight())
            Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = reciterLine,
                    maxLines = 1,
                    modifier = GlanceModifier.defaultWeight(),
                    style = TextStyle(color = WidgetColors.SECONDARY, fontSize = 12.widgetSp, fontWeight = FontWeight.Medium),
                )
                Spacer(GlanceModifier.width(4.dp))
                PrimaryButton(context, isPlaying, "Play ${first.name}", action = null, sizeDp = 32)
            }
        }
    }

    @Composable
    private fun RowScope.Tile(
        context: Context,
        surah: WidgetSurahInfo?,
        reciterId: String?,
        playing: Boolean,
        sizeDp: Int,
    ) {
        if (surah == null) {
            Spacer(GlanceModifier.defaultWeight())
            return
        }
        val play = commandAction(
            context = context,
            command = playTrackCommand(surah.id, reciterId, null, null),
            key = "quick/${surah.id}/${reciterId ?: "default"}",
        )
        Column(
            modifier = GlanceModifier.defaultWeight()
                .semantics { contentDescription = if (playing) "Pause" else "Play ${surah.name}" },
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            SurahTile(context, surah.id, sizeDp, play, caption = surah.name, playing = playing)
        }
    }
}
