package com.bayaan.nativeapp.ui.settings

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.bayaan.core.ffi.FfiReminderKind
import com.bayaan.core.ffi.FfiReminderPreferences
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.reminders.ReminderPermission
import com.bayaan.nativeapp.reminders.Reminders
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.withRnHeight

/**
 * Settings -> Reminders (`app/(tabs)/(d.settings)/reminders.tsx`, `ReminderSettingsList.tsx`).
 *
 * Turning a reminder on is the only thing that asks for the notification permission. A refusal keeps the
 * choice and shows how to turn notifications on. The React Native page's footnote says that the choices
 * follow a Quran ID to other devices; this app has no sign-in, so it is left out.
 */
@Composable
internal fun RemindersPage(
    reminders: Reminders?,
    appName: String,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    hideBackButton: Boolean = false,
) {
    val strings = LocalBayaanStrings.current
    SettingsSubPage(
        title = strings.get("settings:layout.reminders"),
        onBack = onBack,
        hideBackButton = hideBackButton,
        modifier = modifier,
    ) {
        Column(modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
            Text(
                text = strings.get("settings:reminders.subtitle"),
                style = Bayaan.type.style(11.5f, FontWeight.Normal, lineHeight = 18f).withRnHeight(),
                color = Bayaan.colors.textTertiary,
                modifier = Modifier.padding(bottom = 24.dp),
            )
            if (reminders != null) ReminderChoices(reminders, appName)
        }
    }
}

@Composable
private fun ReminderChoices(reminders: Reminders, appName: String) {
    val strings = LocalBayaanStrings.current
    val context = LocalContext.current
    val activity = remember(context) { context.findActivity() }
    var choices by remember(reminders) { mutableStateOf(readChoices(reminders)) }
    var permission by remember(reminders) { mutableStateOf(reminders.permission(activity)) }

    // Both can have changed while the app was away: in the phone's Settings, or through an import.
    LifecycleResumeEffect(reminders) {
        permission = reminders.permission(activity)
        readChoices(reminders)?.let { choices = it }
        onPauseOrDispose {}
    }

    val prompt = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
        permission = reminders.permission(activity)
        reminders.requestSync()
    }

    fun askIfNeeded() {
        val current = reminders.permission(activity)
        if (current == ReminderPermission.UNDETERMINED && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            reminders.prepareToAsk()
            prompt.launch(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            permission = current
            reminders.requestSync()
        }
    }

    fun save(change: () -> FfiReminderPreferences): Boolean = runCatching { change() }
        .onSuccess { choices = it }
        .onFailure { err -> Log.w(TAG, "Could not save the reminder choice", err) }
        .isSuccess

    fun toggle(kind: FfiReminderKind, enabled: Boolean) {
        val isSaved = save { reminders.setEnabled(kind, enabled) }
        if (isSaved && enabled && permission != ReminderPermission.GRANTED) askIfNeeded()
    }

    val current = choices ?: return
    if ((current.dailyEnabled || current.kahfEnabled) && permission != ReminderPermission.GRANTED) {
        val isBlocked = permission == ReminderPermission.BLOCKED
        PermissionNotice(
            appName = appName,
            buttonLabel = strings.get(
                if (isBlocked) "settings:reminders.permission.openSettings" else "settings:reminders.permission.allow",
            ),
            onClick = { if (isBlocked) openAppSettings(context) else askIfNeeded() },
        )
    }
    ReminderCard(
        title = strings.get("settings:reminders.daily.title"),
        description = strings.get("settings:reminders.daily.description"),
        enabled = current.dailyEnabled,
        minutes = current.dailyMinutes.toInt(),
        timeLabel = strings.get("settings:reminders.time"),
        onToggle = { toggle(FfiReminderKind.DAILY, it) },
        onChangeTime = { minutes -> save { reminders.setMinutes(FfiReminderKind.DAILY, minutes) } },
        testTag = "reminders-daily",
    )
    ReminderCard(
        title = strings.get("settings:reminders.kahf.title"),
        description = strings.get("settings:reminders.kahf.description"),
        enabled = current.kahfEnabled,
        minutes = current.kahfMinutes.toInt(),
        timeLabel = strings.get("settings:reminders.fridayTime"),
        onToggle = { toggle(FfiReminderKind.KAHF, it) },
        onChangeTime = { minutes -> save { reminders.setMinutes(FfiReminderKind.KAHF, minutes) } },
        testTag = "reminders-kahf",
    )
}

@Composable
private fun ReminderCard(
    title: String,
    description: String,
    enabled: Boolean,
    minutes: Int,
    timeLabel: String,
    onToggle: (Boolean) -> Unit,
    onChangeTime: (Int) -> Unit,
    testTag: String,
) {
    Card {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(modifier = Modifier.weight(1f).padding(end = 12.dp)) {
                CardTitle(title)
                CardDescription(description)
            }
            BayaanSwitch(
                checked = enabled,
                onCheckedChange = onToggle,
                scale = 0.8f,
                modifier = Modifier
                    .minimumInteractiveComponentSize()
                    .testTag("$testTag-switch")
                    .semantics { contentDescription = title },
            )
        }
        if (enabled) {
            HorizontalDivider(
                modifier = Modifier.padding(top = 12.dp),
                thickness = 1.dp,
                color = SettingsTokens.dividerColor(),
            )
            Row(
                modifier = Modifier.fillMaxWidth().padding(top = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = timeLabel,
                    style = Bayaan.type.style(12.5f, FontWeight.Normal).withRnHeight(),
                    color = Bayaan.colors.textSecondary,
                    modifier = Modifier.weight(1f).padding(end = 12.dp),
                )
                ReminderTimeChip(
                    minutes = minutes,
                    accessibilityLabel = "$title, $timeLabel",
                    onPick = onChangeTime,
                    modifier = Modifier.testTag("$testTag-time"),
                )
            }
        }
    }
}

@Composable
private fun PermissionNotice(appName: String, buttonLabel: String, onClick: () -> Unit) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    Card(modifier = Modifier.testTag("reminders-permission")) {
        Row(verticalAlignment = Alignment.Top) {
            Icon(
                imageVector = SettingsVectors.BellOff,
                contentDescription = null,
                tint = colors.text,
                modifier = Modifier.padding(top = 2.dp).size(18.dp),
            )
            Spacer(Modifier.width(12.dp))
            Column(modifier = Modifier.weight(1f)) {
                CardTitle(strings.format("settings:reminders.permission.offTitle", mapOf("appName" to appName)))
                CardDescription(strings.get("settings:reminders.permission.offDescription"))
                Text(
                    text = buttonLabel,
                    style = Bayaan.type.style(12.5f, FontWeight.SemiBold).withRnHeight(),
                    color = colors.text,
                    modifier = Modifier
                        .padding(top = 10.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(colors.text(0.08f))
                        .clickable(role = Role.Button, onClick = onClick)
                        .testTag("reminders-permission-button")
                        .padding(horizontal = 12.dp, vertical = 7.dp),
                )
            }
        }
    }
}

@Composable
private fun Card(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(SettingsTokens.CardRadiusPhone),
        color = SettingsTokens.cardFill(),
        border = SettingsTokens.cardBorder(),
    ) {
        Column(modifier = Modifier.padding(14.dp), content = content)
    }
    Spacer(Modifier.height(8.dp))
}

@Composable
private fun CardTitle(text: String) {
    Text(
        text = text,
        style = Bayaan.type.style(13.5f, FontWeight.Medium).withRnHeight(),
        color = Bayaan.colors.text(0.85f),
        modifier = Modifier.padding(bottom = 2.dp),
    )
}

@Composable
private fun CardDescription(text: String) {
    Text(
        text = text,
        style = Bayaan.type.style(11.5f, FontWeight.Normal, lineHeight = 17f).withRnHeight(),
        color = Bayaan.colors.textTertiary,
    )
}

private fun readChoices(reminders: Reminders): FfiReminderPreferences? =
    runCatching { reminders.preferences() }
        .onFailure { err -> Log.w(TAG, "Could not read the reminder choices", err) }
        .getOrNull()

/** `Linking.openSettings`: the app's page in the phone's Settings, where notifications are switched on. */
private fun openAppSettings(context: Context) {
    val intent = Intent(
        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
        Uri.fromParts("package", context.packageName, null),
    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    runCatching { context.startActivity(intent) }
        .onFailure { err -> Log.w(TAG, "Could not open the phone's Settings", err) }
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

private const val TAG = "RemindersPage"
