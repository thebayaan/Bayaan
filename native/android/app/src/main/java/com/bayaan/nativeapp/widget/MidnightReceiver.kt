package com.bayaan.nativeapp.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import com.bayaan.nativeapp.widget.ayahoftheday.AyahOfTheDayReceiver
import com.bayaan.nativeapp.widget.ayahoftheday.AyahOfTheDayWidget
import com.bayaan.nativeapp.widget.tasbeeh.TasbeehReceiver
import com.bayaan.nativeapp.widget.tasbeeh.TasbeehWidget
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.util.TimeZone

/**
 * Re-renders date-driven widgets (`AyahOfTheDayWidget`, `TasbeehWidget`) just after local
 * Gregorian midnight using permission-free [AlarmManager.setAndAllowWhileIdle].
 *
 * Also receives `TIME_SET`, `TIMEZONE_CHANGED`, and `DATE_CHANGED` so an absolute wall-clock
 * alarm never becomes stale after clock or timezone shifts.
 */
class MidnightReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        val app = context.applicationContext
        CoroutineScope(Dispatchers.IO).launch {
            try {
                runCatching { WidgetEngineGateway.refreshSnapshotFromEngine(app) }
                runCatching { GlanceState.push(app, AyahOfTheDayWidget()) }
                runCatching { GlanceState.push(app, TasbeehWidget()) }
            } finally {
                if (hasWidgets(app)) schedule(app)
                pending.finish()
            }
        }
    }

    companion object {
        const val REQUEST_CODE = 1001

        /** Widget providers whose rendered content rolls over at local midnight. */
        val PROVIDERS: List<Class<*>> = listOf(
            AyahOfTheDayReceiver::class.java,
            TasbeehReceiver::class.java,
        )

        fun hasWidgets(context: Context): Boolean {
            val app = context.applicationContext
            val manager = AppWidgetManager.getInstance(app)
            return PROVIDERS.any { manager.getAppWidgetIds(ComponentName(app, it)).isNotEmpty() }
        }

        fun schedule(
            context: Context,
            nowMs: Long = System.currentTimeMillis(),
            tz: TimeZone = TimeZone.getDefault(),
        ) {
            val app = context.applicationContext
            val alarms = app.getSystemService(AlarmManager::class.java) ?: return
            val triggerAtMs = WidgetClock.nextLocalMidnightMs(nowMs, tz) + 1_000L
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
            Intent(context.applicationContext, MidnightReceiver::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }
}
