package com.bayaan.nativeapp.reminders

import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.bayaan.nativeapp.MainActivity
import com.bayaan.nativeapp.R

/** The notifications of the reminders, on their own channel so that they can be silenced alone. */
internal object ReminderNotifications {

    /** The React Native app's channel id, so that what the user set for it stays. */
    const val CHANNEL_ID = "reminders"
    const val ACTION_OPEN = "com.bayaan.nativeapp.action.OPEN_REMINDER"

    /** The tag tells the reminders apart, so one id serves them all. */
    const val NOTIFICATION_ID = 1

    /** Creating the channel again only changes its name, to the app's language. */
    fun ensureChannel(context: Context, name: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(CHANNEL_ID, name, NotificationManager.IMPORTANCE_DEFAULT)
            .apply { setShowBadge(false) }
        context.getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    /** What a tap on the reminder [identifier] starts. [MainActivity] turns it into the page to open. */
    fun openIntent(context: Context, identifier: String): Intent = Intent(context, MainActivity::class.java)
        .setAction(ACTION_OPEN)
        .setData(Uri.fromParts("bayaan-reminder-tap", identifier, null))
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)

    // Checked by `areNotificationsEnabled`, which is false without the permission.
    @SuppressLint("MissingPermission")
    fun post(context: Context, reminder: PendingReminder) {
        val manager = NotificationManagerCompat.from(context)
        if (!manager.areNotificationsEnabled()) return
        val open = PendingIntent.getActivity(
            context,
            0,
            openIntent(context, reminder.identifier),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_reminder)
            .setColor(Color.WHITE)
            .setContentTitle(reminder.title)
            .setContentText(reminder.body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(reminder.body))
            // Before Android 8, which has no channel to say it.
            .setDefaults(NotificationCompat.DEFAULT_SOUND)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        manager.notify(reminder.identifier, NOTIFICATION_ID, notification)
    }
}
