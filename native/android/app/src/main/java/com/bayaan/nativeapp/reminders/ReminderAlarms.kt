package com.bayaan.nativeapp.reminders

import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.util.AtomicFile
import android.util.Log
import java.io.File
import org.json.JSONArray
import org.json.JSONObject

/** A reminder that has an alarm: what Rust planned, at the instant it goes off. */
internal data class PendingReminder(
    val identifier: String,
    val fingerprint: String,
    val atMs: Long,
    val title: String,
    val body: String,
)

/**
 * The alarms of the reminders. As the React Native app's, they are exact where that takes no permission
 * (before Android 12) and inexact from then on, because the app does not ask for exact alarms. AlarmManager
 * cannot list them, so a file does; it is not backed up, because a restored phone has no alarms.
 */
internal class ReminderAlarms(private val context: Context) {

    private val file = AtomicFile(File(context.noBackupFilesDir, "reminder_alarms.json"))
    private val alarmManager get() = context.getSystemService(AlarmManager::class.java)

    fun pending(): List<PendingReminder> = synchronized(LOCK) { read() }

    /** Cancels first, then sets: a changed reminder is in both. */
    fun replace(cancel: List<String>, schedule: List<PendingReminder>) = synchronized(LOCK) {
        if (cancel.isEmpty() && schedule.isEmpty()) return@synchronized
        cancel.forEach(::cancelAlarm)
        val replaced = cancel.toSet() + schedule.map { it.identifier }
        // Written before the alarms are set, so that no alarm is ever one the file does not know.
        write(read().filterNot { it.identifier in replaced } + schedule)
        schedule.forEach(::setAlarm)
    }

    /** The reminder whose alarm went off, which is pending no longer. `null` when it was cancelled. */
    fun take(identifier: String): PendingReminder? = synchronized(LOCK) {
        val pending = read()
        val taken = pending.firstOrNull { it.identifier == identifier } ?: return@synchronized null
        write(pending - taken)
        taken
    }

    // Lint does not see that the exact alarm is only set where it takes no permission or is granted.
    @SuppressLint("MissingPermission")
    private fun setAlarm(reminder: PendingReminder) {
        val operation = PendingIntent.getBroadcast(
            context,
            0,
            alarmIntent(reminder.identifier),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        // Before Android 12 an inexact alarm that is set days ahead may wait for days, and go off in one
        // batch with the later ones.
        runCatching {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarmManager.canScheduleExactAlarms()) {
                alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, reminder.atMs, operation)
            } else {
                alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, reminder.atMs, operation)
            }
        }.onFailure { err -> Log.w(TAG, "Could not set the alarm of ${reminder.identifier}", err) }
    }

    private fun cancelAlarm(identifier: String) {
        val operation = PendingIntent.getBroadcast(
            context,
            0,
            alarmIntent(identifier),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE,
        ) ?: return
        alarmManager.cancel(operation)
        operation.cancel()
    }

    /** The data tells one reminder's alarm from another's; extras would not. */
    private fun alarmIntent(identifier: String): Intent = Intent(context, ReminderReceiver::class.java)
        .setAction(ACTION_SHOW)
        .setData(Uri.fromParts("bayaan-reminder-alarm", identifier, null))

    private fun read(): List<PendingReminder> = runCatching {
        if (!file.baseFile.exists()) return emptyList()
        val array = JSONArray(String(file.readFully(), Charsets.UTF_8))
        List(array.length()) { index ->
            val entry = array.getJSONObject(index)
            PendingReminder(
                identifier = entry.getString("identifier"),
                fingerprint = entry.getString("fingerprint"),
                atMs = entry.getLong("atMs"),
                title = entry.getString("title"),
                body = entry.getString("body"),
            )
        }
    }.getOrElse { err ->
        Log.w(TAG, "Could not read the pending reminders", err)
        emptyList()
    }

    private fun write(reminders: List<PendingReminder>) {
        val array = JSONArray()
        reminders.forEach { reminder ->
            array.put(
                JSONObject()
                    .put("identifier", reminder.identifier)
                    .put("fingerprint", reminder.fingerprint)
                    .put("atMs", reminder.atMs)
                    .put("title", reminder.title)
                    .put("body", reminder.body),
            )
        }
        runCatching {
            val out = file.startWrite()
            try {
                out.write(array.toString().toByteArray(Charsets.UTF_8))
                file.finishWrite(out)
            } catch (err: Throwable) {
                file.failWrite(out)
                throw err
            }
        }.onFailure { err -> Log.w(TAG, "Could not save the pending reminders", err) }
    }

    companion object {
        const val ACTION_SHOW = "com.bayaan.nativeapp.action.SHOW_REMINDER"
        private const val TAG = "ReminderAlarms"

        /** The receiver and a sync can change the file at the same time. */
        private val LOCK = Any()
    }
}
