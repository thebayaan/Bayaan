package com.bayaan.nativeapp.widget.adhkar

import android.content.Context
import androidx.glance.GlanceId
import androidx.glance.action.ActionParameters
import androidx.glance.appwidget.action.ActionCallback
import com.bayaan.core.ffi.FfiWidgetAdhkarPeriodKind
import com.bayaan.core.ffi.FfiWidgetAdhkarSessionAction
import com.bayaan.core.ffi.FfiWidgetAdhkarSessionState
import com.bayaan.nativeapp.widget.GlanceState
import com.bayaan.nativeapp.widget.WidgetClock
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetStorage
import com.bayaan.nativeapp.widget.WidgetWireModels
import com.bayaan.nativeapp.widget.bayaannow.BayaanNowWidget
import org.json.JSONObject

/**
 * Interactive session action driver for `AdhkarWidget` and `BayaanNowWidget`.
 * Every state transition (`NEXT`, `PREV`, `COUNT`, `RESTART`) and one-shot completion
 * analytics event (`adhkar_session_completed`) is computed strictly by Rust
 * `BayaanEngine.widgetAdhkarSessionReduce`.
 */
object AdhkarSessionActions {
    @Synchronized
    fun apply(
        context: Context,
        action: FfiWidgetAdhkarSessionAction,
        nowMs: Long = System.currentTimeMillis(),
    ): FfiWidgetAdhkarSessionState? {
        val snap = WidgetEngineGateway.refreshSnapshotFromEngine(context, nowMs = nowMs)
        val situational = snap?.bundle?.situational
            ?.let { sit ->
                Triple(sit.adhkar.period, sit.adhkar.sessionDay, sit.adhkar.superId)
            }
            ?: WidgetStorage.readSituational(context)?.let { sit ->
                Triple(sit.adhkarPeriod, sit.adhkarSessionDay, sit.adhkarSuperId)
            }
            ?: run {
                val hour = WidgetClock.localHour(nowMs)
                val period = if (hour in 4..11) FfiWidgetAdhkarPeriodKind.MORNING else FfiWidgetAdhkarPeriodKind.EVENING
                val superId = if (period == FfiWidgetAdhkarPeriodKind.MORNING) "morning-adhkar" else "evening-adhkar"
                val shiftedDay = WidgetClock.localDayKey(nowMs - 4L * 3_600_000L)
                Triple(period, shiftedDay, superId)
            }

        val (period, sessionDay, _) = situational
        val data = WidgetEngineGateway.adhkarPeriodData(context, period) ?: return null
        val targets = data.items.map { it.repeatCount }
        if (targets.isEmpty()) return null

        val current = WidgetWireModels.decodeAdhkarSession(WidgetStorage.readAdhkarSessionJson(context))
        val step = WidgetEngineGateway.reduceAdhkarSession(
            context = context,
            current = current,
            action = action,
            period = period,
            sessionDay = sessionDay,
            itemTargets = targets,
            nowMs = nowMs,
        ) ?: return null

        WidgetStorage.writeAdhkarSessionJson(context, WidgetWireModels.encodeAdhkarSession(step.state))
        step.completion?.let { c ->
            val props = JSONObject()
                .put("category", c.category)
                .put("duration_ms", c.durationMs)
                .put("dhikr_count", c.dhikrCount.toInt())
            WidgetStorage.addPendingEvent(
                context,
                JSONObject()
                    .put("name", "adhkar_session_completed")
                    .put("props", props)
                    .put("completedAtMs", c.completedAtMs),
            )
        }
        return step.state
    }

    suspend fun run(context: Context, action: FfiWidgetAdhkarSessionAction) {
        if (apply(context, action) == null) return
        GlanceState.push(context, AdhkarWidget())
        GlanceState.push(context, BayaanNowWidget())
    }
}

class AdhkarNextAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) =
        AdhkarSessionActions.run(context, FfiWidgetAdhkarSessionAction.NEXT)
}

class AdhkarPrevAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) =
        AdhkarSessionActions.run(context, FfiWidgetAdhkarSessionAction.PREV)
}

class AdhkarCountAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) =
        AdhkarSessionActions.run(context, FfiWidgetAdhkarSessionAction.COUNT)
}

class AdhkarRestartAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) =
        AdhkarSessionActions.run(context, FfiWidgetAdhkarSessionAction.RESTART)
}
