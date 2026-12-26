package com.bayaan.nativeapp.widget.tasbeeh

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.actionParametersOf
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionRunCallback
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
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.state.GlanceStateDefinition
import androidx.glance.state.PreferencesGlanceStateDefinition
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextAlign
import androidx.glance.text.TextStyle
import com.bayaan.nativeapp.widget.AppBrand
import com.bayaan.nativeapp.widget.ArabicBitmap
import com.bayaan.nativeapp.widget.CatalogDhikr
import com.bayaan.nativeapp.widget.GlanceState
import com.bayaan.nativeapp.widget.RingBitmap
import com.bayaan.nativeapp.widget.WidgetClock
import com.bayaan.nativeapp.widget.WidgetConfigJson
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetGlyphBitmaps
import com.bayaan.nativeapp.widget.WidgetInputs
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.ui.ArabicText
import com.bayaan.nativeapp.widget.ui.Logo
import com.bayaan.nativeapp.widget.ui.RoundButton
import com.bayaan.nativeapp.widget.ui.WidgetColors
import com.bayaan.nativeapp.widget.ui.WidgetPalette
import com.bayaan.nativeapp.widget.ui.WidgetSizes
import com.bayaan.nativeapp.widget.ui.appLink
import com.bayaan.nativeapp.widget.ui.dpToPx
import com.bayaan.nativeapp.widget.ui.boxedSp
import com.bayaan.nativeapp.widget.ui.fontScaleOf
import com.bayaan.nativeapp.widget.ui.widgetSp
import kotlin.math.roundToInt

class TasbeehWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Responsive(setOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM))
    override val stateDefinition: GlanceStateDefinition<*> = PreferencesGlanceStateDefinition

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        WidgetEngineGateway.refreshSnapshotIfStale(context)
        val stored = GlanceState.stored(context, GlanceState.appWidgetId(context, id))
        provideContent {
            val inputs = GlanceState.current(currentState(), stored)
            key(fontScaleOf(context)) { Content(context, inputs) }
        }
    }

    @Composable
    private fun Content(context: Context, inputs: WidgetInputs) {
        val root = GlanceModifier.fillMaxSize().background(WidgetColors.BACKGROUND).cornerRadius(20.dp)
        val catalog = remember(inputs.catalogJson) { WidgetWireModels.decodeCatalog(inputs.catalogJson) }
        val config = WidgetConfigJson.decodeTasbeeh(inputs.configJson)
        val dhikr = catalog?.dhikr(config.dhikrId) ?: catalog?.dhikr(WidgetConfigJson.DEFAULT_DHIKR_ID)
        if (dhikr == null) {
            Column(
                modifier = root.padding(12.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Logo(context, 20)
                Spacer(GlanceModifier.height(6.dp))
                Text(
                    text = "Open ${AppBrand.name(context)} to set up Tasbeeh",
                    style = TextStyle(
                        color = WidgetColors.WHITE,
                        fontSize = 12.widgetSp,
                        fontWeight = FontWeight.Bold,
                        textAlign = TextAlign.Center,
                    ),
                )
            }
            return
        }
        val snapshot = remember(inputs.snapshotJson) { WidgetWireModels.decodeSnapshot(inputs.snapshotJson) }
        val today = WidgetClock.localDayKey()
        val count = WidgetEngineGateway.tasbeehDisplayCount(
            context = context,
            snapshotEntry = snapshot?.tasbeeh?.get(dhikr.id),
            pendingJson = inputs.pendingTasbeehJson ?: "[]",
            dhikrId = dhikr.id,
            todayYmd = today,
        )
        val increment = actionRunCallback<IncrementTasbeehAction>(
            actionParametersOf(TasbeehActions.DHIKR_ID to dhikr.id),
        )
        val size = LocalSize.current
        if (size.width >= WidgetSizes.MEDIUM.width) {
            val reset = actionRunCallback<ResetTasbeehAction>(
                actionParametersOf(TasbeehActions.DHIKR_ID to dhikr.id),
            )
            val ring = minOf(120, (size.height.value.toInt() - 28).coerceAtLeast(60))
            val resetBmp = remember { WidgetGlyphBitmaps.reset(context, 18, android.graphics.Color.WHITE) }
            Row(
                modifier = root.padding(14.dp).clickable(appLink(context, "adhkar")),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(GlanceModifier.clickable(increment)) {
                    Beads(context, count, dhikr.repeatCount, ring, arabic = null)
                }
                Spacer(GlanceModifier.width(14.dp))
                Column(GlanceModifier.defaultWeight().fillMaxHeight(), horizontalAlignment = Alignment.End) {
                    val short = WidgetSizes.isShort(size)
                    ArabicText(
                        context = context,
                        text = dhikr.arabic,
                        font = ArabicBitmap.DHIKR_FONT,
                        widthDp = (size.width.value - 42f - ring).coerceAtLeast(48f),
                        maxHeightDp = 44f,
                        maxSp = 24f,
                        minDp = 12f,
                        maxLines = 2,
                        center = false,
                    )
                    if (!short) Translation(dhikr)
                    Spacer(GlanceModifier.defaultWeight())
                    Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        if (!short) {
                            Text(
                                text = "Tap the beads to count",
                                maxLines = 2,
                                modifier = GlanceModifier.defaultWeight(),
                                style = TextStyle(
                                    color = WidgetColors.SECONDARY,
                                    fontSize = 11.widgetSp,
                                    fontWeight = FontWeight.Medium,
                                ),
                            )
                        } else {
                            Spacer(GlanceModifier.defaultWeight())
                        }
                        RoundButton(context, resetBmp, "Reset", reset)
                    }
                }
            }
            return
        }
        val ringSize = (minOf(size.width.value, size.height.value).toInt() - 20).coerceAtLeast(64)
        Box(root.padding(10.dp).clickable(increment), contentAlignment = Alignment.Center) {
            Beads(context, count, dhikr.repeatCount, ringSize, dhikr.arabic)
        }
    }

    @Composable
    private fun Translation(dhikr: CatalogDhikr) {
        val translation = dhikr.translation ?: return
        Text(
            text = translation,
            maxLines = 2,
            style = TextStyle(color = WidgetColors.SECONDARY, fontSize = 12.widgetSp, textAlign = TextAlign.End),
        )
    }

    @Composable
    private fun Beads(context: Context, count: Int, target: Int, sizeDp: Int, arabic: String?) {
        val px = dpToPx(context, sizeDp)
        val progress = if (target <= 0) 0f else minOf(1f, maxOf(0, count).toFloat() / target)
        val filled = (progress * BEADS).roundToInt()
        val bmp = remember(filled, px) {
            RingBitmap.beads(px, BEADS, filled, WidgetPalette.ACCENT.toArgb(), 0x33FFFFFF)
        }
        Box(GlanceModifier.size(sizeDp.dp), contentAlignment = Alignment.Center) {
            Image(
                provider = ImageProvider(bmp),
                contentDescription = "Count, $count of $target",
                modifier = GlanceModifier.fillMaxSize(),
            )
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                if (arabic != null) {
                    ArabicText(
                        context = context,
                        text = arabic,
                        font = ArabicBitmap.DHIKR_FONT,
                        widthDp = sizeDp * 0.62f,
                        maxHeightDp = 24f,
                        maxSp = 15f,
                        minDp = 6f,
                        maxLines = 2,
                        center = true,
                    )
                }
                Text(
                    text = "$count",
                    style = TextStyle(
                        color = WidgetColors.WHITE,
                        fontSize = (sizeDp * 0.24f).boxedSp,
                        fontWeight = FontWeight.Bold,
                    ),
                )
                Text(
                    text = "of $target",
                    style = TextStyle(
                        color = WidgetColors.SECONDARY,
                        fontSize = 11.widgetSp,
                        fontWeight = FontWeight.Medium,
                    ),
                )
            }
        }
    }

    private companion object {
        const val BEADS = 33
    }
}
