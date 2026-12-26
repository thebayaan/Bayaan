package com.bayaan.nativeapp.widget.adhkar

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.appwidget.LinearProgressIndicator
import androidx.glance.appwidget.action.actionRunCallback
import androidx.glance.appwidget.cornerRadius
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.ColumnScope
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
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.bayaan.core.ffi.FfiWidgetAdhkarPeriodKind
import com.bayaan.core.ffi.FfiWidgetAdhkarSessionState
import com.bayaan.nativeapp.widget.AppBrand
import com.bayaan.nativeapp.widget.ArabicBitmap
import com.bayaan.nativeapp.widget.RingBitmap
import com.bayaan.nativeapp.widget.WidgetAdhkarPeriodView
import com.bayaan.nativeapp.widget.WidgetGlyphBitmaps
import com.bayaan.nativeapp.widget.WidgetSessionDhikrItem
import com.bayaan.nativeapp.widget.ui.ArabicText
import com.bayaan.nativeapp.widget.ui.WidgetSizes
import com.bayaan.nativeapp.widget.ui.adhkarListenAction
import com.bayaan.nativeapp.widget.ui.dpToPx
import com.bayaan.nativeapp.widget.ui.widgetSp
import kotlin.math.ceil

private const val HEADER_DP = 20f
private const val PROGRESS_DP = 3f
private const val CONTROLS_DP = 34f
private const val CAPTION_DP = 15f
private const val TRANSLATION_LINE_DP = 16f
private const val TRANSLATION_CHAR_DP = 6f
private const val READ_MORE = "Read more →"

/** Morning dawn paper (`#F6EBD6`) vs evening dusk ink (`#141A36`) tokens from `VISUAL_SPEC_M8_M9_ANDROID.json`. */
data class AdhkarStyle(
    val isMorning: Boolean,
    val background: Int,
    val primary: Int,
    val secondary: Int,
    val accent: Int,
    val onAccent: Int,
    val track: Int,
) {
    fun color(argb: Int): ColorProvider = ColorProvider(Color(argb))

    companion object {
        fun forPeriod(period: FfiWidgetAdhkarPeriodKind): AdhkarStyle =
            if (period == FfiWidgetAdhkarPeriodKind.MORNING) {
                AdhkarStyle(
                    isMorning = true,
                    background = 0xFFF6EBD6.toInt(),
                    primary = 0xFF2A1D0C.toInt(),
                    secondary = 0xFF5C4630.toInt(),
                    accent = 0xFFB4532A.toInt(),
                    onAccent = 0xFFFFFFFF.toInt(),
                    track = 0xFFD9C6A2.toInt(),
                )
            } else {
                AdhkarStyle(
                    isMorning = false,
                    background = 0xFF141A36.toInt(),
                    primary = 0xFFEEF0FF.toInt(),
                    secondary = 0xCCEEF0FF.toInt(),
                    accent = 0xFFC4B5FF.toInt(),
                    onAccent = 0xFF141A36.toInt(),
                    track = 0x38EEF0FF,
                )
            }
    }
}

@Composable
fun PeriodIcon(context: Context, style: AdhkarStyle, sizeDp: Int) {
    val bmp = remember(style.isMorning, sizeDp, style.accent) {
        if (style.isMorning) WidgetGlyphBitmaps.sun(context, sizeDp, style.accent)
        else WidgetGlyphBitmaps.moon(context, sizeDp, style.accent)
    }
    Image(
        provider = ImageProvider(bmp),
        contentDescription = null,
        modifier = GlanceModifier.size(sizeDp.dp),
    )
}

@Composable
fun AdhkarSessionContent(
    context: Context,
    data: WidgetAdhkarPeriodView,
    session: FfiWidgetAdhkarSessionState,
    large: Boolean,
    listening: Boolean = false,
) {
    val size = LocalSize.current
    val compact = !large && size.height < WidgetSizes.MEDIUM_TALL.height
    val pad = if (large) 16 else if (compact) 10 else 12
    val gap = if (large) 10 else if (compact) 4 else 6
    val indexInt = session.index.toInt()
    val item: WidgetSessionDhikrItem? = data.items.getOrNull(indexInt)
    val style = AdhkarStyle.forPeriod(data.period)

    Column(GlanceModifier.fillMaxSize().background(style.color(style.background)).padding(pad.dp)) {
        Row(
            modifier = GlanceModifier.fillMaxWidth().padding(bottom = (if (compact) 4 else 6).dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            PeriodIcon(context, style, 16)
            Spacer(GlanceModifier.width(6.dp))
            Text(
                text = data.title,
                maxLines = 1,
                modifier = GlanceModifier.defaultWeight(),
                style = TextStyle(color = style.color(style.primary), fontSize = 14.widgetSp, fontWeight = FontWeight.Bold),
            )
            if (!session.completed) {
                Text(
                    text = "${indexInt + 1} of ${data.items.size}",
                    style = TextStyle(color = style.color(style.secondary), fontSize = 12.widgetSp, fontWeight = FontWeight.Bold),
                )
            }
        }
        if (large) {
            LinearProgressIndicator(
                progress = if (session.completed) 1f else indexInt.toFloat() / maxOf(1, data.items.size),
                modifier = GlanceModifier.fillMaxWidth().height(PROGRESS_DP.dp),
                color = style.color(style.accent),
                backgroundColor = style.color(style.track),
            )
        }
        Spacer(GlanceModifier.height(gap.dp))
        if (session.completed || item == null) {
            Completed(context, data, large, style)
            return@Column
        }
        val textWidth = (size.width.value - pad * 2).coerceAtLeast(60f)
        val cut = large && item.largeCut
        val hint = !large && item.mediumCut
        val translation = if (large) item.translation else null
        val translationLines = translation?.let {
            minOf(3, ceil(it.length * TRANSLATION_CHAR_DP / textWidth).toInt())
        } ?: 0
        val fixed = HEADER_DP + (if (compact) 4 else 6) + (if (large) PROGRESS_DP else 0f) +
            gap + gap + CONTROLS_DP +
            (if (cut) gap + CAPTION_DP else 0f) +
            (if (translationLines > 0) gap + translationLines * TRANSLATION_LINE_DP else 0f)
        val textHeight = (size.height.value - pad * 2 - fixed).coerceAtLeast(22f)
        Spacer(GlanceModifier.defaultWeight())
        ArabicText(
            context = context,
            text = if (large) item.largeText else item.mediumText,
            font = ArabicBitmap.DHIKR_FONT,
            widthDp = textWidth,
            maxHeightDp = textHeight,
            maxSp = if (large) 22f else 18f,
            minDp = 11f,
            maxLines = if (large) 9 else if (compact) 1 else 2,
            center = true,
            wholeLines = true,
            color = style.primary,
        )
        if (translation != null) {
            Text(
                text = translation,
                maxLines = 3,
                modifier = GlanceModifier.padding(top = gap.dp),
                style = TextStyle(color = style.color(style.secondary), fontSize = 12.widgetSp),
            )
        }
        if (cut) {
            Text(
                text = "Read the rest in ${AppBrand.name(context)} →",
                maxLines = 1,
                modifier = GlanceModifier.padding(top = gap.dp),
                style = TextStyle(color = style.color(style.secondary), fontSize = 11.widgetSp, fontWeight = FontWeight.Medium),
            )
        }
        Spacer(GlanceModifier.defaultWeight())
        val prevBmp = remember(style.primary) { WidgetGlyphBitmaps.prev(context, 18, style.primary) }
        val nextBmp = remember(style.primary) { WidgetGlyphBitmaps.next(context, 18, style.primary) }
        val listenBmp = remember(listening, style.primary) {
            if (listening) WidgetGlyphBitmaps.pause(context, 18, style.primary)
            else WidgetGlyphBitmaps.play(context, 18, style.primary)
        }
        Row(GlanceModifier.fillMaxWidth().padding(top = gap.dp), verticalAlignment = Alignment.CenterVertically) {
            if (indexInt > 0) {
                StyledRound(style, prevBmp, "Previous", actionRunCallback<AdhkarPrevAction>())
                Spacer(GlanceModifier.width(6.dp))
            }
            StyledRound(
                style = style,
                iconBmp = listenBmp,
                description = if (listening) "Pause" else "Listen",
                action = adhkarListenAction(context, listening, data.superId, item.id),
            )
            if (hint) {
                Text(
                    text = READ_MORE,
                    maxLines = 1,
                    modifier = GlanceModifier.defaultWeight().padding(horizontal = 8.dp),
                    style = TextStyle(color = style.color(style.secondary), fontSize = 10.widgetSp, fontWeight = FontWeight.Medium),
                )
            } else {
                Spacer(GlanceModifier.defaultWeight())
            }
            CountPill(context, style, session.remaining.toInt(), item.repeatCount)
            Spacer(GlanceModifier.width(8.dp))
            StyledRound(style, nextBmp, "Next", actionRunCallback<AdhkarNextAction>())
        }
    }
}

@Composable
private fun CountPill(context: Context, style: AdhkarStyle, remaining: Int, total: Int) {
    val ringDp = 20
    val px = dpToPx(context, ringDp)
    val progress = if (total > 1) (total - remaining).toFloat() / total else 1f
    val trackArgb = (style.onAccent and 0x00FFFFFF) or 0x4D000000
    val bmp = remember(remaining, total, px, style.onAccent) {
        RingBitmap.render(px, px * 0.12f, progress, style.onAccent, trackArgb)
    }
    Row(
        modifier = GlanceModifier.height(CONTROLS_DP.dp)
            .background(style.color(style.accent))
            .cornerRadius((CONTROLS_DP / 2).dp)
            .padding(start = 6.dp, end = 12.dp)
            .clickable(actionRunCallback<AdhkarCountAction>()),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Image(provider = ImageProvider(bmp), contentDescription = null, modifier = GlanceModifier.size(ringDp.dp))
        Spacer(GlanceModifier.width(6.dp))
        Text(
            text = if (total > 1) "Count · $remaining" else "Done",
            maxLines = 1,
            style = TextStyle(color = style.color(style.onAccent), fontSize = 12.widgetSp, fontWeight = FontWeight.Bold),
        )
    }
}

@Composable
private fun StyledRound(
    style: AdhkarStyle,
    iconBmp: android.graphics.Bitmap,
    description: String,
    action: Action,
) {
    Box(
        modifier = GlanceModifier.size(30.dp)
            .background(style.color(style.track))
            .cornerRadius(15.dp)
            .clickable(action),
        contentAlignment = Alignment.Center,
    ) {
        Image(
            provider = ImageProvider(iconBmp),
            contentDescription = description,
            modifier = GlanceModifier.size(18.dp),
        )
    }
}

@Composable
private fun ColumnScope.Completed(
    context: Context,
    data: WidgetAdhkarPeriodView,
    large: Boolean,
    style: AdhkarStyle,
) {
    val checkDp = if (large) 40 else 28
    val checkBmp = remember(checkDp, style.accent) { WidgetGlyphBitmaps.checkCircle(context, checkDp, style.accent) }
    Column(
        modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Spacer(GlanceModifier.defaultWeight())
        Image(provider = ImageProvider(checkBmp), contentDescription = null, modifier = GlanceModifier.size(checkDp.dp))
        Spacer(GlanceModifier.height(8.dp))
        Text(
            text = "${data.title} completed",
            maxLines = 1,
            style = TextStyle(color = style.color(style.primary), fontSize = 14.widgetSp, fontWeight = FontWeight.Medium),
        )
        Spacer(GlanceModifier.height(8.dp))
        Box(
            modifier = GlanceModifier.background(style.color(style.accent))
                .cornerRadius(14.dp)
                .padding(horizontal = 12.dp, vertical = 6.dp)
                .clickable(actionRunCallback<AdhkarRestartAction>()),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = "Start again",
                style = TextStyle(color = style.color(style.onAccent), fontSize = 12.widgetSp, fontWeight = FontWeight.Bold),
            )
        }
        Spacer(GlanceModifier.defaultWeight())
    }
}
