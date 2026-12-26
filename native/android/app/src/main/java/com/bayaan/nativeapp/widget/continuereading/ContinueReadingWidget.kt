package com.bayaan.nativeapp.widget.continuereading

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
import androidx.glance.appwidget.LinearProgressIndicator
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
import androidx.glance.text.TextStyle
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.widget.ArabicBitmap
import com.bayaan.nativeapp.widget.GlanceState
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetLastRead
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.ui.ArabicText
import com.bayaan.nativeapp.widget.ui.Eyebrow
import com.bayaan.nativeapp.widget.ui.ReadingColors
import com.bayaan.nativeapp.widget.ui.WholeText
import com.bayaan.nativeapp.widget.ui.WidgetSizes
import com.bayaan.nativeapp.widget.ui.appLink
import com.bayaan.nativeapp.widget.ui.isNightMode
import com.bayaan.nativeapp.widget.ui.recordMissingArtwork
import com.bayaan.nativeapp.widget.ui.surahNames
import com.bayaan.nativeapp.widget.ui.widgetSp

class ContinueReadingWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Responsive(setOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM))
    override val stateDefinition: GlanceStateDefinition<*> = PreferencesGlanceStateDefinition

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        WidgetEngineGateway.refreshSnapshotIfStale(context)
        val stored = GlanceState.stored(context, GlanceState.appWidgetId(context, id))
        val shown = WidgetWireModels.decodeSnapshot(stored.snapshotJson)?.lastRead?.surahId ?: 1
        recordMissingArtwork(context, listOf(shown), emptyList())
        provideContent {
            val inputs = GlanceState.current(currentState(), stored)
            val lastRead = remember(inputs.snapshotJson) {
                WidgetWireModels.decodeSnapshot(inputs.snapshotJson)?.lastRead
            }
            key(inputs.pushedAt) { Content(context, lastRead) }
        }
    }

    @Composable
    private fun Content(context: Context, lastRead: WidgetLastRead?) {
        val size = LocalSize.current
        val page = (lastRead?.page ?: 1).coerceIn(1, TOTAL_MUSHAF_PAGES)
        val surah = WidgetEngineGateway.surahInfo(context, lastRead?.surahId ?: 1)
        val surahName = lastRead?.surahName?.takeIf { it.isNotBlank() } ?: surah?.name ?: "Al-Fatihah"
        val progress = (page.toFloat() / TOTAL_MUSHAF_PAGES).coerceIn(0f, 1f)
        val root = GlanceModifier.fillMaxSize()
            .background(ReadingColors.BACKGROUND)
            .cornerRadius(20.dp)
            .clickable(appLink(context, "mushaf/$page"))
        val eyebrow = if (lastRead == null) "Start reading" else "Continue reading"
        val short = WidgetSizes.isShort(size)
        if (size.width >= WidgetSizes.MEDIUM.width) {
            Row(root.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                PageGlimpse(
                    context = context,
                    lastRead = lastRead,
                    surahName = surahName,
                    modifier = GlanceModifier.width(if (short) 80.dp else 92.dp).fillMaxHeight(),
                )
                Spacer(GlanceModifier.width(14.dp))
                Column(GlanceModifier.defaultWeight().fillMaxHeight()) {
                    Eyebrow(eyebrow, ReadingColors.LABEL)
                    WholeText(
                        context = context,
                        names = surahNames(surahName),
                        widthDp = size.width.value - 24f - (if (short) 80f else 92f) - 14f,
                        maxSp = 18,
                        color = ReadingColors.PRIMARY,
                    )
                    Text(
                        text = lastRead?.let { "Page ${it.page} · Juz ${it.juz}" } ?: "Page 1",
                        maxLines = 1,
                        style = TextStyle(color = ReadingColors.SECONDARY, fontSize = 12.widgetSp),
                    )
                    Spacer(GlanceModifier.defaultWeight())
                    PageProgress(progress)
                    if (!short) {
                        Spacer(GlanceModifier.height(8.dp))
                        Box(
                            modifier = GlanceModifier.fillMaxWidth()
                                .height(30.dp)
                                .background(ReadingColors.BUTTON)
                                .cornerRadius(15.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                text = if (lastRead == null) "Start reading" else "Resume reading",
                                maxLines = 1,
                                style = TextStyle(
                                    color = ReadingColors.BUTTON_GLYPH,
                                    fontSize = 12.widgetSp,
                                    fontWeight = FontWeight.Bold,
                                ),
                            )
                        }
                    }
                }
            }
        } else {
            Column(root.padding(12.dp)) {
                Eyebrow(if (lastRead == null) "Start" else "Last read", ReadingColors.LABEL)
                Spacer(GlanceModifier.defaultWeight())
                Text(
                    text = "$page",
                    maxLines = 1,
                    style = TextStyle(color = ReadingColors.PRIMARY, fontSize = 28.widgetSp, fontWeight = FontWeight.Bold),
                )
                Text(
                    text = lastRead?.let { "page · Juz ${it.juz}" } ?: "page",
                    maxLines = 1,
                    style = TextStyle(color = ReadingColors.SECONDARY, fontSize = 11.widgetSp, fontWeight = FontWeight.Medium),
                )
                WholeText(
                    context = context,
                    names = surahNames(surahName),
                    widthDp = size.width.value - 24f,
                    maxSp = 12,
                    color = ReadingColors.PRIMARY,
                )
                Spacer(GlanceModifier.height(6.dp))
                PageProgress(progress)
            }
        }
    }

    @Composable
    private fun PageProgress(progress: Float) {
        LinearProgressIndicator(
            progress = progress,
            modifier = GlanceModifier.fillMaxWidth().height(4.dp),
            color = ReadingColors.LABEL,
            backgroundColor = ReadingColors.RULE,
        )
    }

    @Composable
    private fun PageGlimpse(
        context: Context,
        lastRead: WidgetLastRead?,
        surahName: String,
        modifier: GlanceModifier,
    ) {
        val ink = if (isNightMode(context)) 0xFFF4F3EC.toInt() else 0xFF06151C.toInt()
        Column(modifier.background(ReadingColors.RULE).cornerRadius(10.dp).padding(1.dp)) {
            Column(
                modifier = GlanceModifier.fillMaxSize()
                    .background(ReadingColors.BACKGROUND)
                    .cornerRadius(9.dp)
                    .padding(8.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                WholeText(
                    context = context,
                    names = surahNames(surahName),
                    widthDp = GLIMPSE_TEXT_DP,
                    maxSp = 9,
                    color = ReadingColors.LABEL,
                )
                Spacer(GlanceModifier.height(4.dp))
                val opening = lastRead?.openingText.orEmpty()
                if (opening.isNotEmpty()) {
                    ArabicText(
                        context = context,
                        text = opening,
                        font = ArabicBitmap.QURAN_FONT,
                        widthDp = 74f,
                        maxHeightDp = 64f,
                        maxSp = 14f,
                        minDp = 9f,
                        maxLines = 4,
                        center = true,
                        color = ink,
                    )
                }
            }
        }
    }

    private companion object {
        /** The narrower picture of a page, less its line and margins. */
        const val GLIMPSE_TEXT_DP = 62f
    }
}
