package com.bayaan.nativeapp.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import androidx.glance.appwidget.GlanceAppWidget
import com.bayaan.nativeapp.widget.adhkar.AdhkarReceiver
import com.bayaan.nativeapp.widget.adhkar.AdhkarWidget
import com.bayaan.nativeapp.widget.bayaannow.BayaanNowReceiver
import com.bayaan.nativeapp.widget.bayaannow.BayaanNowWidget
import com.bayaan.nativeapp.widget.spotlight.ReciterSpotlightReceiver
import com.bayaan.nativeapp.widget.spotlight.ReciterSpotlightWidget
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.util.TimeZone

/** A situational Glance widget whose content updates at local context boundaries. */
data class ClockTarget(
    val receiver: Class<*>,
    val widget: () -> GlanceAppWidget,
)

/**
 * Re-renders situational widgets (`ReciterSpotlightWidget`, `AdhkarWidget`, `BayaanNowWidget`)
 * at the next Rust-defined daily context boundary (`00:00`, `04:00`, `11:00`, `12:00`, `15:00`,
 * `18:00`, `20:00`, `21:00`).
 *
 * Uses permission-free inexact [AlarmManager.setAndAllowWhileIdle] (no `SCHEDULE_EXACT_ALARM`)
 * and re-arms on `TIME_SET`, `TIMEZONE_CHANGED`, and `DATE_CHANGED`.
 */
class ContextClockReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        val app = context.applicationContext
        CoroutineScope(Dispatchers.IO).launch {
            var nextBoundaryMinutes: Int? = null
            try {
                val snapshot = runCatching { WidgetEngineGateway.refreshSnapshotFromEngine(app) }.getOrNull()
                nextBoundaryMinutes = snapshot?.bundle?.situational?.bayaanNow?.nextBoundaryMinutes?.toInt()
                for (target in TARGETS) {
                    runCatching { GlanceState.push(app, target.widget()) }
                }
            } finally {
                if (hasWidgets(app)) schedule(app, nextBoundaryMinutes = nextBoundaryMinutes)
                pending.finish()
            }
        }
    }

    companion object {
        const val REQUEST_CODE = 1002

        val TARGETS: List<ClockTarget> = listOf(
            ClockTarget(ReciterSpotlightReceiver::class.java) { ReciterSpotlightWidget() },
            ClockTarget(AdhkarReceiver::class.java) { AdhkarWidget() },
            ClockTarget(BayaanNowReceiver::class.java) { BayaanNowWidget() },
        )

        fun hasWidgets(context: Context): Boolean {
            val app = context.applicationContext
            val manager = AppWidgetManager.getInstance(app)
            return TARGETS.any { manager.getAppWidgetIds(ComponentName(app, it.receiver)).isNotEmpty() }
        }

        fun schedule(
            context: Context,
            nowMs: Long = System.currentTimeMillis(),
            tz: TimeZone = TimeZone.getDefault(),
            nextBoundaryMinutes: Int? = null,
        ) {
            val app = context.applicationContext
            val alarms = app.getSystemService(AlarmManager::class.java) ?: return
            val triggerAtMs = WidgetClock.nextContextBoundaryMs(nowMs, tz, nextBoundaryMinutes) + 1_000L
            alarms.setAndAllowWhileIdle(AlarmManager.RTC, triggerAtMs, pendingIntent(app))
        }

        fun cancelIfUnused(context: Context) {
            val app = context.applicationContext
            if (hasWidgets(app)) return
            app.getSystemService(AlarmManager::class.java)?.cancel(pendingIntent(app))
        }

        fun pendingIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
            context.applicationContext,
            REQUEST_CODE,
            Intent(context.applicationContext, ContextClockReceiver::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }
}
