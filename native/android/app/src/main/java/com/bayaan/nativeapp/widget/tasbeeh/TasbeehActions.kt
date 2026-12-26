package com.bayaan.nativeapp.widget.tasbeeh

import android.content.Context
import androidx.glance.GlanceId
import androidx.glance.action.ActionParameters
import androidx.glance.appwidget.action.ActionCallback
import com.bayaan.nativeapp.widget.GlanceState
import com.bayaan.nativeapp.widget.WidgetClock
import com.bayaan.nativeapp.widget.WidgetEngineGateway

object TasbeehActions {
    val DHIKR_ID = ActionParameters.Key<String>("dhikrId")

    suspend fun record(context: Context, dhikrId: String, reset: Boolean, nowMs: Long = System.currentTimeMillis()) {
        val todayYmd = WidgetClock.localDayKey(nowMs)
        WidgetEngineGateway.appendPendingTasbeeh(
            context = context,
            dhikrId = dhikrId,
            todayYmd = todayYmd,
            reset = reset,
        )
        GlanceState.push(context, TasbeehWidget())
    }
}

/** Interactive +1 tap callback executing directly in-process via Rust `widgetAppendPendingTasbeeh`. */
class IncrementTasbeehAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        val dhikrId = parameters[TasbeehActions.DHIKR_ID] ?: return
        TasbeehActions.record(context, dhikrId, reset = false)
    }
}

/** Interactive reset tap callback executing directly in-process via Rust `widgetAppendPendingTasbeeh`. */
class ResetTasbeehAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        val dhikrId = parameters[TasbeehActions.DHIKR_ID] ?: return
        TasbeehActions.record(context, dhikrId, reset = true)
    }
}
