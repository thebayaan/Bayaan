package com.bayaan.nativeapp.widget.ayahoftheday

import android.content.Context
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
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.state.GlanceStateDefinition
import androidx.glance.state.PreferencesGlanceStateDefinition
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextAlign
import androidx.glance.text.TextStyle
import com.bayaan.nativeapp.widget.AppBrand
import com.bayaan.nativeapp.widget.ArabicBitmap
import com.bayaan.nativeapp.widget.GlanceState
import com.bayaan.nativeapp.widget.PlaybackOverrideState
import com.bayaan.nativeapp.widget.WidgetAyahView
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetText
import com.bayaan.nativeapp.widget.WidgetTrack
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.ui.ArabicText
import com.bayaan.nativeapp.widget.ui.Eyebrow
import com.bayaan.nativeapp.widget.ui.PrimaryButton
import com.bayaan.nativeapp.widget.ui.ReadingColors
import com.bayaan.nativeapp.widget.ui.WidgetSizes
import com.bayaan.nativeapp.widget.ui.appLink
import com.bayaan.nativeapp.widget.ui.commandAction
import com.bayaan.nativeapp.widget.ui.fontScaleOf
import com.bayaan.nativeapp.widget.ui.isNightMode
import com.bayaan.nativeapp.widget.ui.playOrPause
import com.bayaan.nativeapp.widget.ui.playTrackCommand
import com.bayaan.nativeapp.widget.ui.playingTrack
import com.bayaan.nativeapp.widget.ui.readingButtonGlyphArgb
import com.bayaan.nativeapp.widget.ui.widgetSp

class AyahOfTheDayWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Responsive(
        setOf(
            WidgetSizes.SMALL,
            WidgetSizes.SMALL_TALL,
            WidgetSizes.MEDIUM,
            WidgetSizes.MEDIUM_TALL,
            WidgetSizes.LARGE,
        ),
    )
    override val stateDefinition: GlanceStateDefinition<*> = PreferencesGlanceStateDefinition

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        WidgetEngineGateway.refreshSnapshotIfStale(context)
        val stored = GlanceState.stored(context, GlanceState.appWidgetId(context, id))
        provideContent {
            val inputs = GlanceState.current(currentState(), stored)
            val playing = playingTrack(context, WidgetWireModels.decodeSnapshot(inputs.snapshotJson))
            val ayah = remember(inputs.situationalJson, inputs.pushedAt) {
                WidgetWireModels.decodeSituational(inputs.situationalJson)?.ayahOfTheDay
            }
            key(fontScaleOf(context)) { Content(context, ayah, playing) }
        }
    }

    @Composable
    private fun Content(context: Context, ayah: WidgetAyahView?, playing: WidgetTrack?) {
        val size = LocalSize.current
        val root = GlanceModifier.fillMaxSize().background(ReadingColors.BACKGROUND).cornerRadius(20.dp)
        if (ayah == null) {
            Box(root, contentAlignment = Alignment.Center) {
                Text(
                    text = "Open ${AppBrand.name(context)}",
                    style = TextStyle(color = ReadingColors.PRIMARY, fontWeight = FontWeight.Medium),
                )
            }
            return
        }
        val open = appLink(context, "quran/${ayah.surahId}?ayah=${ayah.ayah}")
        val isPlaying = PlaybackOverrideState.matches(playing, ayah.surahId, null)
        val listen = playOrPause(
            context = context,
            playing = isPlaying,
            play = commandAction(
                context = context,
                command = playTrackCommand(ayah.surahId, null, null, ayah.ayah),
                key = "ayah/${ayah.key}",
            ),
        )
        val ink = if (isNightMode(context)) 0xFFF4F3EC.toInt() else 0xFF06151C.toInt()
        val width = size.width.value
        val glyphArgb = readingButtonGlyphArgb(context)
        when {
            size.height >= WidgetSizes.LARGE.height -> Column(
                modifier = root.padding(20.dp).clickable(open),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Eyebrow("Ayah of the Day", ReadingColors.LABEL)
                Spacer(GlanceModifier.defaultWeight())
                ArabicText(
                    context = context,
                    text = ayah.arabic,
                    font = ArabicBitmap.QURAN_FONT,
                    widthDp = width - 40f,
                    maxHeightDp = 110f,
                    maxSp = 28f,
                    minDp = 9f,
                    maxLines = 8,
                    center = true,
                    wholeLines = true,
                    color = ink,
                )
                Spacer(GlanceModifier.height(10.dp))
                Text(
                    text = ayah.translation,
                    maxLines = 3,
                    style = TextStyle(color = ReadingColors.SECONDARY, fontSize = 13.widgetSp, textAlign = TextAlign.Center),
                )
                Spacer(GlanceModifier.defaultWeight())
                Footer(context, ayah, isPlaying, listen, 38, glyphArgb)
            }

            size.width >= WidgetSizes.MEDIUM.width -> Column(root.padding(14.dp).clickable(open)) {
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    // Beside the button, never pushing it out of the cell when the font is large.
                    Box(GlanceModifier.defaultWeight()) {
                        Eyebrow("Ayah of the Day · ${WidgetText.reference(ayah.surahName, ayah.key)}", ReadingColors.LABEL)
                    }
                    PrimaryButton(
                        context = context,
                        playing = isPlaying,
                        description = "Listen",
                        action = listen,
                        sizeDp = 30,
                        fill = ReadingColors.BUTTON,
                        glyphArgb = glyphArgb,
                    )
                }
                Spacer(GlanceModifier.height(4.dp))
                val short = WidgetSizes.isShort(size)
                val arabicHeight = (size.height.value - (if (short) SHORT_CHROME_DP else MEDIUM_CHROME_DP)).coerceAtLeast(24f)
                ArabicText(
                    context = context,
                    text = ayah.arabic,
                    font = ArabicBitmap.QURAN_FONT,
                    widthDp = width - 28f,
                    maxHeightDp = arabicHeight,
                    maxSp = 24f,
                    minDp = 6f,
                    maxLines = 8,
                    center = true,
                    wholeLines = true,
                    color = ink,
                )
                if (!short) {
                    Spacer(GlanceModifier.height(4.dp))
                    Text(
                        text = ayah.translation,
                        maxLines = 2,
                        style = TextStyle(color = ReadingColors.SECONDARY, fontSize = 12.widgetSp, textAlign = TextAlign.Center),
                        modifier = GlanceModifier.fillMaxWidth(),
                    )
                }
            }

            else -> Column(
                modifier = root.padding(12.dp).clickable(open),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                // The verse is never cut. In the lowest cell a longer one takes the footer's place as well: a tap
                // on it opens the verse, where it can be heard.
                val besideFooterDp = size.height.value - 24f - SMALL_FOOTER_DP
                val metrics = context.resources.displayMetrics
                val hasFooter = remember(ayah.arabic, size) {
                    ArabicBitmap.fitsWhole(
                        context = context,
                        text = ayah.arabic,
                        fontAsset = ArabicBitmap.QURAN_FONT,
                        widthPx = ((width - 24f) * metrics.density).toInt(),
                        heightPx = (besideFooterDp * metrics.density).toInt(),
                        textPx = SMALL_MIN_DP * metrics.density,
                    )
                }
                Spacer(GlanceModifier.defaultWeight())
                ArabicText(
                    context = context,
                    text = ayah.arabic,
                    font = ArabicBitmap.QURAN_FONT,
                    widthDp = width - 24f,
                    maxHeightDp = if (hasFooter) besideFooterDp else size.height.value - 24f,
                    maxSp = 26f,
                    minDp = if (hasFooter) SMALL_MIN_DP else 5f,
                    maxLines = 12,
                    center = true,
                    wholeLines = true,
                    color = ink,
                )
                Spacer(GlanceModifier.defaultWeight())
                if (hasFooter) SmallFooter(context, ayah, isPlaying, listen, glyphArgb)
            }
        }
    }

    @Composable
    private fun Footer(
        context: Context,
        ayah: WidgetAyahView,
        isPlaying: Boolean,
        listen: Action,
        buttonDp: Int,
        glyphArgb: Int,
    ) {
        Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(
                text = WidgetText.reference(ayah.surahName, ayah.key),
                maxLines = 1,
                modifier = GlanceModifier.defaultWeight(),
                style = TextStyle(color = ReadingColors.LABEL, fontSize = 11.widgetSp, fontWeight = FontWeight.Bold),
            )
            PrimaryButton(
                context = context,
                playing = isPlaying,
                description = "Listen",
                action = listen,
                sizeDp = buttonDp,
                fill = ReadingColors.BUTTON,
                glyphArgb = glyphArgb,
            )
        }
    }

    @Composable
    private fun SmallFooter(
        context: Context,
        ayah: WidgetAyahView,
        isPlaying: Boolean,
        listen: Action,
        glyphArgb: Int,
    ) {
        Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Column(GlanceModifier.defaultWeight()) {
                Text(
                    text = WidgetText.shortSurahName(ayah.surahName, 9),
                    maxLines = 1,
                    style = TextStyle(color = ReadingColors.LABEL, fontSize = 10.widgetSp, fontWeight = FontWeight.Medium),
                )
                Text(
                    text = ayah.key,
                    maxLines = 1,
                    style = TextStyle(color = ReadingColors.LABEL, fontSize = 11.widgetSp, fontWeight = FontWeight.Bold),
                )
            }
            PrimaryButton(
                context = context,
                playing = isPlaying,
                description = "Listen",
                action = listen,
                sizeDp = 28,
                fill = ReadingColors.BUTTON,
                glyphArgb = glyphArgb,
            )
        }
    }

    private companion object {
        const val SMALL_FOOTER_DP = 40f

        /** The longest verse still fits beside the footer of a 2x2 cell at this size. */
        const val SMALL_MIN_DP = 8f

        const val MEDIUM_CHROME_DP = 104f
        const val SHORT_CHROME_DP = 64f
    }
}
