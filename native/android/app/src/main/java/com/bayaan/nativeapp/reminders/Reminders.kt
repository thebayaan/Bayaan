package com.bayaan.nativeapp.reminders

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Log
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiLocalTimeContext
import com.bayaan.core.ffi.FfiReminderKind
import com.bayaan.core.ffi.FfiReminderNotification
import com.bayaan.core.ffi.FfiReminderPreferences
import com.bayaan.core.ffi.FfiScheduledReminder
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.migration.AndroidUpgradeState
import com.bayaan.nativeapp.ui.home.localTimeContextOf
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull

/**
 * The daily reading reminder and Surat Al-Kahf on Fridays (`store/remindersStore.ts`,
 * `services/notifications/`). Rust keeps the choices, plans the reminders and words them; this asks what
 * Android allows, sets the alarms and posts the notifications.
 */
class Reminders(
    context: Context,
    /** The engine, set to the language of the app: the notifications are worded in it. */
    private val engine: () -> BayaanEngine,
    private val scope: CoroutineScope,
    /** `true` while the React Native app's choices are still to be imported: the defaults would cancel all. */
    private val isBlocked: () -> Boolean = { false },
    /** Returns once an import of the React Native app's data that is running now has ended. */
    private val awaitImport: suspend () -> Unit = {},
    private val nowMs: () -> Long = System::currentTimeMillis,
    private val zone: () -> ZoneId = ZoneId::systemDefault,
) {
    private val appContext = context.applicationContext
    private val alarms = ReminderAlarms(appContext)
    private val requested = AtomicLong()
    private val running = Mutex()
    private var covered = 0L

    /** A new process cannot tell which alarms still stand: a restart or a force stop drops them. */
    private var hasSetAlarms = false

    fun preferences(): FfiReminderPreferences = engine().reminderPreferences()

    fun setEnabled(kind: FfiReminderKind, enabled: Boolean): FfiReminderPreferences =
        engine().setReminderEnabled(kind, enabled).also { requestSync() }

    fun setMinutes(kind: FfiReminderKind, minutes: Int): FfiReminderPreferences =
        engine().setReminderMinutes(kind, minutes.toUShort()).also { requestSync() }

    fun permission(activity: Activity? = null): ReminderPermission =
        ReminderPermissions.current(appContext, activity)

    /** Call before asking for the permission: the channel comes first. */
    fun prepareToAsk() {
        runCatching { ReminderNotifications.ensureChannel(appContext, channelName()) }
            .onFailure { err -> Log.w(TAG, "Could not create the reminders channel", err) }
        ReminderPermissions.noteAsked(appContext)
    }

    fun requestSync(): Job = scope.launch { sync() }

    /**
     * For a process that the system started to set the alarms, such as right after the update from the React
     * Native app: waits for the running import, as long as a broadcast may, and then syncs.
     */
    fun syncAfterImport(): Job = scope.launch {
        withTimeoutOrNull(IMPORT_WAIT_MS) { awaitImport() }
        sync()
    }

    /**
     * Makes the alarms match the choices. Never asks for the permission. One run at a time, and calls during
     * a run are answered by one more.
     */
    suspend fun sync() {
        val request = requested.incrementAndGet()
        running.withLock {
            if (covered >= request || isBlocked()) return
            val covering = requested.get()
            try {
                syncOnce()
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (err: Exception) {
                Log.w(TAG, "Scheduling the reminders failed", err)
            }
            covered = covering
        }
    }

    /**
     * A Mushaf page was read or a surah listened to, with or without analytics consent. The first time of a
     * day this drops today's daily reminder.
     */
    fun recordActivity(): Job = scope.launch {
        if (isBlocked()) return@launch
        val isFirstToday = runCatching {
            val time = localTime(zone())
            val engine = engine()
            val wasReadToday = engine.hasReadToday(time)
            engine.recordReminderActivity(time)
            !wasReadToday
        }.onFailure { err -> Log.w(TAG, "Could not note today's reading", err) }.getOrDefault(false)
        if (isFirstToday) sync()
    }

    /** The alarm of [identifier] went off. Nothing is shown to someone who is in the app. */
    fun deliver(identifier: String, isAppInForeground: Boolean) {
        val reminder = alarms.take(identifier) ?: return
        if (!isAppInForeground) ReminderNotifications.post(appContext, reminder)
    }

    /**
     * Turns the intent of a tapped reminder into the `bayaan://` link it stands for, found at the time of the
     * tap: the daily reminder goes to the page last read by then. Other intents stay as they are.
     */
    fun resolveTap(intent: Intent) {
        if (intent.action != ReminderNotifications.ACTION_OPEN) return
        // Reopening from Recents hands over the old intent again, and that tap was followed already.
        val isOld = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        val link = intent.data?.schemeSpecificPart?.takeUnless { isOld }?.let { identifier ->
            runCatching { engine().let { core -> core.reminderKindOf(identifier)?.let(core::reminderLink) } }
                .onFailure { err -> Log.w(TAG, "Could not find what a tapped reminder opens", err) }
                .getOrNull()
        }
        intent.action = Intent.ACTION_VIEW
        intent.data = link?.let(Uri::parse)
    }

    private fun syncOnce() {
        val core = engine()
        val zone = zone()
        val plan = core.reminderSyncPlan(
            now = localTime(zone),
            timeZoneId = zone.id,
            notificationsAllowed = permission() == ReminderPermission.GRANTED,
            // Without its fingerprint an alarm is cancelled and, if still wanted, set again.
            scheduled = alarms.pending().map {
                FfiScheduledReminder(it.identifier, it.fingerprint.takeIf { hasSetAlarms })
            },
        )
        if (plan.schedule.isNotEmpty()) ReminderNotifications.ensureChannel(appContext, channelName())
        // On the night the clocks go back an hour comes twice: a time that passed in the first is not set again.
        val instant = nowMs()
        alarms.replace(plan.cancel, plan.schedule.map { it.pendingIn(zone) }.filter { it.atMs > instant })
        hasSetAlarms = true
    }

    private fun channelName(): String = engine().translate(CHANNEL_NAME_KEY)

    private fun localTime(zone: ZoneId): FfiLocalTimeContext =
        localTimeContextOf(LocalDateTime.ofInstant(Instant.ofEpochMilli(nowMs()), zone), zone)

    /** The planned wall-clock time as an instant of [zone], so 8 PM stays 8 PM after a change of zone. */
    private fun FfiReminderNotification.pendingIn(zone: ZoneId) = PendingReminder(
        identifier = identifier,
        fingerprint = fingerprint,
        atMs = LocalDateTime.of(year, month.toInt(), day.toInt(), hour.toInt(), minute.toInt())
            .atZone(zone)
            .toInstant()
            .toEpochMilli(),
        title = title,
        body = body,
    )

    companion object {
        private const val TAG = "Reminders"
        private const val CHANNEL_NAME_KEY = "settings:reminders.channelName"

        /** Less than the ten seconds a broadcast may take. */
        private const val IMPORT_WAIT_MS = 8_000L

        /** The one instance of the app. */
        internal fun of(app: BayaanApplication, scope: CoroutineScope) = Reminders(
            context = app,
            // The localization controller sets the engine's language, which the notifications are worded in.
            engine = { app.localizationController.let { app.nativeEngine.engine } },
            scope = scope,
            isBlocked = app::isBlockingUpgradeStartup,
            awaitImport = { app.upgradeMigrator.state.first { it !is AndroidUpgradeState.Migrating } },
        )
    }
}
