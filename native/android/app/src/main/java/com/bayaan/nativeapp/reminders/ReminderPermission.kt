package com.bayaan.nativeapp.reminders

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import java.io.File

/**
 * Whether this device lets the app show notifications, as `notificationPermission.ts` tells it apart:
 * [UNDETERMINED] means that asking shows the system prompt, [BLOCKED] that only the phone's Settings can
 * turn them on.
 */
enum class ReminderPermission { GRANTED, UNDETERMINED, BLOCKED }

internal object ReminderPermissions {

    /** [activity] tells a refusal that may be asked again from a final one; only the screens need that. */
    fun current(context: Context, activity: Activity? = null): ReminderPermission {
        val enabled = NotificationManagerCompat.from(context).areNotificationsEnabled()
        // Before Android 13 there is nothing to ask for.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return if (enabled) ReminderPermission.GRANTED else ReminderPermission.BLOCKED
        }
        val permission = Manifest.permission.POST_NOTIFICATIONS
        val granted = ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED
        return when {
            granted && enabled -> ReminderPermission.GRANTED
            granted -> ReminderPermission.BLOCKED
            !wasAsked(context) -> ReminderPermission.UNDETERMINED
            activity != null && ActivityCompat.shouldShowRequestPermissionRationale(activity, permission) ->
                ReminderPermission.UNDETERMINED
            else -> ReminderPermission.BLOCKED
        }
    }

    /** Android does not say whether it has been asked before, so this is noted when the prompt is shown. */
    fun noteAsked(context: Context) {
        // Without a marker the next look says "not asked yet", and asking again does no harm.
        runCatching { marker(context).createNewFile() }
    }

    private fun wasAsked(context: Context): Boolean = marker(context).exists()

    /** Not backed up: a new phone has not been asked. */
    private fun marker(context: Context) = File(context.noBackupFilesDir, "reminder_permission_asked")
}
