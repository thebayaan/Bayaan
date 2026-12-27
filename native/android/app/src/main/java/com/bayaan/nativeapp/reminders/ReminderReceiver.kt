package com.bayaan.nativeapp.reminders

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.bayaan.nativeapp.core.BayaanApplication

/**
 * Posts a reminder when its alarm goes off, and sets the alarms again when the system dropped them (a
 * restart, an app update) or they stand for the wrong instant (a change of clock or time zone).
 */
class ReminderReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext as? BayaanApplication ?: return
        if (app.startupError != null) return
        when (intent.action) {
            ReminderAlarms.ACTION_SHOW -> intent.data?.schemeSpecificPart?.let { identifier ->
                app.reminders.deliver(identifier, isAppInForeground = app.isInForeground)
            }
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            -> {
                val pending = goAsync()
                app.reminders.syncAfterImport().invokeOnCompletion { pending?.finish() }
            }
        }
    }
}
