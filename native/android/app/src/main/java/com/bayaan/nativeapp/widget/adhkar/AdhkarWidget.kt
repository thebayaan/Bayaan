package com.bayaan.nativeapp.widget.adhkar

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.padding
import androidx.glance.layout.width
import androidx.glance.state.GlanceStateDefinition
import androidx.glance.state.PreferencesGlanceStateDefinition
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import com.bayaan.core.ffi.FfiWidgetAdhkarPeriodKind
import com.bayaan.core.ffi.FfiWidgetAdhkarSessionState
import com.bayaan.nativeapp.widget.AppBrand
import com.bayaan.nativeapp.widget.ArabicBitmap
import com.bayaan.nativeapp.widget.GlanceState
import com.bayaan.nativeapp.widget.WidgetAdhkarPeriodView
import com.bayaan.nativeapp.widget.WidgetClock
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetSessionDhikrItem
import com.bayaan.nativeapp.widget.WidgetStorage
import com.bayaan.nativeapp.widget.WidgetText
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.ui.ArabicText
import com.bayaan.nativeapp.widget.ui.ContentMessage
import com.bayaan.nativeapp.widget.ui.PrimaryButton
import com.bayaan.nativeapp.widget.ui.WidgetSizes
import com.bayaan.nativeapp.widget.ui.adhkarListenAction
import com.bayaan.nativeapp.widget.ui.adhkarPlaying
import com.bayaan.nativeapp.widget.ui.appLink
import com.bayaan.nativeapp.widget.ui.contentRoot
import com.bayaan.nativeapp.widget.ui.widgetSp
import java.util.TimeZone

class AdhkarWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact
    override val stateDefinition: GlanceStateDefinition<*> = PreferencesGlanceStateDefinition

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        WidgetEngineGateway.refreshSnapshotIfStale(context)
        val stored = GlanceState.stored(context, GlanceState.appWidgetId(context, id))
        provideContent {
            val inputs = GlanceState.current(currentState(), stored)
            key(inputs.pushedAt) { AdhkarContent(context, System.currentTimeMillis()) }
        }
    }
}

/** The short dhikr of the day for the 2x2 size, changing at local midnight. */
internal fun featuredDhikr(
    data: WidgetAdhkarPeriodView,
    nowMs: Long,
    tz: TimeZone = TimeZone.getDefault(),
): WidgetSessionDhikrItem {
    val pool = data.featuredIds
        .mapNotNull { id -> data.items.firstOrNull { it.id == id } }
        .ifEmpty { data.items }
    return pool[Math.floorMod(WidgetClock.localDayNumber(nowMs, tz), pool.size.toLong()).toInt()]
}

/** Opens the list at the dhikr on the card, or at its start on the first card and once all are done. */
internal fun adhkarLinkPath(data: WidgetAdhkarPeriodView, session: FfiWidgetAdhkarSessionState): String {
    val index = session.index.toInt()
    return if (session.completed || index == 0 || index !in data.items.indices) {
        "adhkar/${data.superId}"
    } else {
        "adhkar/${data.superId}?dhikr=${data.items[index].id}"
    }
}

/** Shared Adhkar widget body used by both `AdhkarWidget` and `BayaanNowWidget` adhkar modes. */
@Composable
fun AdhkarContent(context: Context, nowMs: Long) {
    val situational = WidgetStorage.readSituational(context)
    val period = situational?.adhkarPeriod ?: if (WidgetClock.localHour(nowMs) in 4..11) {
        FfiWidgetAdhkarPeriodKind.MORNING
    } else {
        FfiWidgetAdhkarPeriodKind.EVENING
    }
    val sessionDay = situational?.adhkarSessionDay ?: WidgetClock.localDayKey(nowMs - 4L * 3_600_000L)
    val data = WidgetEngineGateway.storedAdhkarPeriodData(context, period)
    if (data == null || data.items.isEmpty()) {
        ContentMessage(context, contentRoot().clickable(appLink(context, "")), "Open ${AppBrand.name(context)}", null)
        return
    }
    val featured = featuredDhikr(data, nowMs)
    val size = LocalSize.current
    val root = contentRoot().clickable(appLink(context, "adhkar/${data.superId}"))
    val listening = adhkarPlaying(WidgetStorage.readSnapshot(context), data.superId)

    if (size.width < WidgetSizes.MEDIUM.width) {
        val bucket = if (size.height >= WidgetSizes.SMALL_TALL.height) WidgetSizes.SMALL_TALL else WidgetSizes.SMALL
        val style = AdhkarStyle.forPeriod(data.period)
        Column(
            modifier = root.background(style.color(style.background)).padding(12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                PeriodIcon(context, style, 15)
                Spacer(GlanceModifier.width(6.dp))
                Text(
                    text = WidgetText.fitTitle(data.title, maxOf(7, (size.width.value.toInt() - 45) / 8)),
                    maxLines = 1,
                    modifier = GlanceModifier.defaultWeight(),
                    style = TextStyle(color = style.color(style.primary), fontSize = 13.widgetSp, fontWeight = FontWeight.Bold),
                )
            }
            Spacer(GlanceModifier.defaultWeight())
            ArabicText(
                context = context,
                text = featured.arabic,
                font = ArabicBitmap.DHIKR_FONT,
                widthDp = bucket.width.value - 24f,
                maxHeightDp = (bucket.height.value - 74f).coerceAtLeast(24f),
                maxSp = 20f,
                minDp = 11f,
                maxLines = 2,
                center = true,
                wholeLines = true,
                color = style.primary,
            )
            Spacer(GlanceModifier.defaultWeight())
            Row(GlanceModifier.fillMaxWidth()) {
                Spacer(GlanceModifier.defaultWeight())
                PrimaryButton(
                    context = context,
                    playing = listening,
                    description = "Listen",
                    action = adhkarListenAction(context, listening, data.superId, featured.id),
                    sizeDp = 28,
                    fill = style.color(style.accent),
                    glyphArgb = style.onAccent,
                )
            }
        }
        return
    }

    val storedSession = WidgetWireModels.decodeAdhkarSession(WidgetStorage.readAdhkarSessionJson(context))
    val session = if (
        storedSession != null &&
        storedSession.period == period &&
        storedSession.day == sessionDay &&
        storedSession.index.toInt() in data.items.indices
    ) {
        storedSession
    } else {
        FfiWidgetAdhkarSessionState(
            period = period,
            day = sessionDay,
            index = 0u,
            remaining = data.items.first().repeatCount.coerceAtLeast(1).toUInt(),
            completed = false,
            startedAtMs = null,
        )
    }
    Box(contentRoot().clickable(appLink(context, adhkarLinkPath(data, session)))) {
        AdhkarSessionContent(
            context = context,
            data = data,
            session = session,
            large = size.height >= WidgetSizes.LARGE.height,
            listening = listening,
        )
    }
}
