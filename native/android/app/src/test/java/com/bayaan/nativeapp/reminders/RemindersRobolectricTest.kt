// @ai-generated
package com.bayaan.nativeapp.reminders

import android.Manifest
import android.app.AlarmManager
import android.app.Application
import android.app.Notification
import android.app.NotificationManager
import android.content.Intent
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiReminderKind
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import java.io.File
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowAlarmManager

/** The alarms, the notifications and the permission of the reminders, over a live Rust engine. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class RemindersRobolectricTest {

    @Rule
    @JvmField
    val tempFolder = TemporaryFolder()

    private lateinit var app: Application
    private lateinit var engine: BayaanEngine
    private lateinit var alarmManager: AlarmManager
    private lateinit var notificationManager: NotificationManager

    private var zone: ZoneId = ZoneId.of("Asia/Karachi")

    /** Tuesday noon. */
    private var now = LocalDateTime.of(2026, 3, 10, 12, 0)
    private var isBlocked = false
    private val importEnded = CompletableDeferred<Unit>()

    @Before
    fun setUp() {
        app = ApplicationProvider.getApplicationContext()
        val dir = tempFolder.newFolder("engine")
        engine = BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = File(dir, "user.db").absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        alarmManager = app.getSystemService(AlarmManager::class.java)
        notificationManager = app.getSystemService(NotificationManager::class.java)
        shadowOf(app).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
    }

    @After
    fun tearDown() {
        engine.close()
    }

    /** A new one stands for a new process: it shares the files, not the memory. */
    private fun newReminders(
        nowMs: () -> Long = { now.atZone(zone).toInstant().toEpochMilli() },
    ) = Reminders(
        context = app,
        engine = { engine },
        scope = CoroutineScope(Dispatchers.Unconfined),
        isBlocked = { isBlocked },
        awaitImport = { importEnded.await() },
        nowMs = nowMs,
        zone = { zone },
    )

    private fun alarms(): List<ShadowAlarmManager.ScheduledAlarm> =
        shadowOf(alarmManager).scheduledAlarms.sortedBy { it.triggerAtMs }

    private fun identifierOf(alarm: ShadowAlarmManager.ScheduledAlarm): String =
        shadowOf(alarm.operation!!).savedIntent.data!!.schemeSpecificPart

    private fun identifiers() = alarms().map(::identifierOf)

    private fun at(date: LocalDate, hour: Int, minute: Int = 0, inZone: ZoneId = zone): Long =
        date.atTime(hour, minute).atZone(inZone).toInstant().toEpochMilli()

    private val today: LocalDate get() = now.toLocalDate()

    @Test
    fun nothingIsScheduledUntilAReminderIsTurnedOn() = runBlocking {
        newReminders().sync()

        assertTrue(alarms().isEmpty())
        assertNull(notificationManager.getNotificationChannel("reminders"))
    }

    @Test
    fun theDailyReminderHasAnInexactAlarmForEachOfTheNext30Days() {
        newReminders().setEnabled(FfiReminderKind.DAILY, true)

        val alarms = alarms()
        assertEquals(30, alarms.size)
        assertEquals(at(today, 20), alarms.first().triggerAtMs)
        assertEquals(at(today.plusDays(29), 20), alarms.last().triggerAtMs)
        assertEquals("bayaan-reminder:daily:2026-03-10", identifierOf(alarms.first()))
        assertTrue(alarms.all { it.type == AlarmManager.RTC_WAKEUP && it.isAllowWhileIdle })
        // The app does not ask for exact alarms.
        assertTrue(alarms.all { it.windowLengthMs == ShadowAlarmManager.WINDOW_HEURISTIC })

        val channel = notificationManager.getNotificationChannel("reminders")
        assertEquals("Reading reminders", channel.name.toString())
        assertEquals(NotificationManager.IMPORTANCE_DEFAULT, channel.importance)
        assertFalse(channel.canShowBadge())
    }

    @Test
    @Config(sdk = [30])
    fun beforeAndroid12TheAlarmsAreExact() {
        newReminders().setEnabled(FfiReminderKind.DAILY, true)

        val alarms = alarms()
        assertEquals(30, alarms.size)
        assertTrue(alarms.all { it.windowLengthMs == ShadowAlarmManager.WINDOW_EXACT && it.isAllowWhileIdle })
    }

    @Test
    fun alKahfHasTheNextFiveFridaysAndTurningItOffCancelsThem() {
        val reminders = newReminders()
        reminders.setEnabled(FfiReminderKind.KAHF, true)

        val friday = LocalDate.of(2026, 3, 13)
        assertEquals((0L..4L).map { at(friday.plusWeeks(it), 10) }, alarms().map { it.triggerAtMs })

        reminders.setEnabled(FfiReminderKind.KAHF, false)
        assertTrue(alarms().isEmpty())
    }

    @Test
    fun aNewTimeMovesTheAlarmsAndAPassedOneStartsTomorrow() {
        val reminders = newReminders()
        reminders.setEnabled(FfiReminderKind.DAILY, true)

        reminders.setMinutes(FfiReminderKind.DAILY, 7 * 60 + 15)

        assertEquals(29, alarms().size)
        assertEquals(at(today.plusDays(1), 7, 15), alarms().first().triggerAtMs)
    }

    @Test
    fun aTimePassedInTheRepeatedHourIsNotSetAgain() {
        zone = ZoneId.of("America/New_York")
        // 1:10 AM for the second time, on the night the clocks go back: 1:30 AM has passed once.
        val secondPass = LocalDateTime.of(2026, 11, 1, 1, 10).atZone(zone).withLaterOffsetAtOverlap()
        now = secondPass.toLocalDateTime()
        val reminders = newReminders(nowMs = { secondPass.toInstant().toEpochMilli() })

        reminders.setMinutes(FfiReminderKind.DAILY, 90)
        reminders.setEnabled(FfiReminderKind.DAILY, true)

        assertEquals("bayaan-reminder:daily:2026-11-02", identifiers().first())
        assertEquals(29, alarms().size)
    }

    @Test
    fun aLateAlarmOfTodayStaysUntilItGoesOff() = runBlocking {
        // Friday 13 March 2026, before the 10:00 reminder.
        now = LocalDateTime.of(2026, 3, 13, 9, 0)
        val reminders = newReminders()
        reminders.setEnabled(FfiReminderKind.KAHF, true)
        val friday = "bayaan-reminder:kahf:2026-03-13"

        // The alarm has not gone off yet when the day's first listen plans again.
        now = LocalDateTime.of(2026, 3, 13, 10, 5)
        reminders.recordActivity().join()
        assertTrue(friday in identifiers())

        reminders.setEnabled(FfiReminderKind.KAHF, false)
        assertTrue(alarms().isEmpty())
    }

    @Test
    fun aLateAlarmIsDroppedTheNextDay() = runBlocking {
        now = LocalDateTime.of(2026, 3, 13, 9, 0)
        val reminders = newReminders()
        reminders.setEnabled(FfiReminderKind.KAHF, true)

        now = LocalDateTime.of(2026, 3, 14, 10, 5)
        reminders.sync()

        assertFalse("bayaan-reminder:kahf:2026-03-13" in identifiers())
    }

    @Test
    fun choicesTheOldAppHadOnMeanThePermissionWasAsked() = runBlocking {
        shadowOf(app).denyPermissions(Manifest.permission.POST_NOTIFICATIONS)
        val reminders = newReminders()
        assertEquals(ReminderPermission.UNDETERMINED, reminders.permission())

        // As the import leaves it.
        engine.setReminderEnabled(FfiReminderKind.DAILY, true)
        reminders.noteImportEnded().join()

        assertEquals(ReminderPermission.BLOCKED, reminders.permission())
    }

    @Test
    fun withoutThePermissionNothingStands() = runBlocking {
        val reminders = newReminders()
        reminders.setEnabled(FfiReminderKind.DAILY, true)
        assertEquals(30, alarms().size)

        shadowOf(app).denyPermissions(Manifest.permission.POST_NOTIFICATIONS)
        reminders.sync()

        assertTrue(alarms().isEmpty())
        // The choice is kept.
        assertTrue(reminders.preferences().dailyEnabled)
    }

    @Test
    fun aDayOnWhichThePersonReadLosesItsDailyReminderOnly() = runBlocking {
        // A Friday, so that both reminders are due today.
        now = LocalDateTime.of(2026, 3, 13, 8, 0)
        val reminders = newReminders()
        reminders.setEnabled(FfiReminderKind.DAILY, true)
        reminders.setEnabled(FfiReminderKind.KAHF, true)

        reminders.recordActivity().join()

        assertFalse("bayaan-reminder:daily:2026-03-13" in identifiers())
        assertTrue("bayaan-reminder:daily:2026-03-14" in identifiers())
        assertTrue("bayaan-reminder:kahf:2026-03-13" in identifiers())
        assertEquals(29 + 5, alarms().size)
    }

    @Test
    fun aNewProcessSetsTheAlarmsThatTheSystemDropped() = runBlocking {
        newReminders().setEnabled(FfiReminderKind.DAILY, true)
        // A restart or a force stop: the record stays, the alarms do not.
        alarms().forEach { alarmManager.cancel(it.operation!!) }
        assertTrue(alarms().isEmpty())

        newReminders().sync()

        assertEquals(30, alarms().size)
    }

    @Test
    fun aNewTimeZoneKeepsTheClockTime() = runBlocking {
        val reminders = newReminders()
        reminders.setEnabled(FfiReminderKind.DAILY, true)

        zone = ZoneId.of("Europe/London")
        reminders.sync()

        assertEquals(30, alarms().size)
        assertEquals(at(today, 20), alarms().first().triggerAtMs)
    }

    @Test
    fun nothingChangesWhileTheOldChoicesAreBeingImported() = runBlocking {
        val reminders = newReminders()
        reminders.setEnabled(FfiReminderKind.DAILY, true)

        isBlocked = true
        engine.setReminderEnabled(FfiReminderKind.DAILY, false)
        reminders.sync()
        assertEquals(30, alarms().size)

        isBlocked = false
        reminders.sync()
        assertTrue(alarms().isEmpty())
    }

    @Test
    fun afterAnUpdateTheAlarmsAreSetOnceTheImportHasEnded() = runBlocking {
        engine.setReminderEnabled(FfiReminderKind.DAILY, true)
        isBlocked = true

        val sync = newReminders().syncAfterImport()

        assertTrue(sync.isActive)
        assertTrue(alarms().isEmpty())
        isBlocked = false
        importEnded.complete(Unit)
        sync.join()
        assertEquals(30, alarms().size)
    }

    @Test
    fun theNotificationCarriesTheWordsAndIsPostedOnce() {
        val reminders = newReminders()
        reminders.setEnabled(FfiReminderKind.DAILY, true)
        val identifier = identifiers().first()

        reminders.deliver(identifier, isAppInForeground = false)
        reminders.deliver(identifier, isAppInForeground = false)

        val posted = shadowOf(notificationManager).getNotification(identifier, ReminderNotifications.NOTIFICATION_ID)
        assertNotNull(posted)
        assertEquals("Time with the Quran", posted.extras.getString(Notification.EXTRA_TITLE))
        assertEquals(
            "A few verses today? Pick up where you left off.",
            posted.extras.getString(Notification.EXTRA_TEXT),
        )
        assertEquals("reminders", posted.channelId)
        assertEquals(1, shadowOf(notificationManager).size())
        val opens = shadowOf(posted.contentIntent!!).savedIntent
        assertEquals(ReminderNotifications.ACTION_OPEN, opens.action)
        assertEquals(identifier, opens.data!!.schemeSpecificPart)
    }

    @Test
    fun nothingIsShownOverTheOpenAppNorForACancelledReminder() {
        val reminders = newReminders()
        reminders.setEnabled(FfiReminderKind.DAILY, true)
        val (first, second) = identifiers()

        reminders.deliver(first, isAppInForeground = true)
        reminders.setEnabled(FfiReminderKind.DAILY, false)
        reminders.deliver(second, isAppInForeground = false)

        assertEquals(0, shadowOf(notificationManager).size())
    }

    @Test
    fun theWordsFollowTheAppsLanguage() = runBlocking {
        val reminders = newReminders()
        reminders.setEnabled(FfiReminderKind.KAHF, true)

        engine.setLanguage(FfiLanguageCode.AR)
        reminders.sync()
        reminders.deliver(identifiers().first(), isAppInForeground = false)

        assertEquals("تذكيرات القراءة", notificationManager.getNotificationChannel("reminders").name.toString())
        val posted = shadowOf(notificationManager).allNotifications.single()
        assertEquals("جمعة مباركة", posted.extras.getString(Notification.EXTRA_TITLE))
    }

    @Test
    fun aTapOpensTheSamePlacesAsTheReactNativeApp() {
        val reminders = newReminders()
        fun opened(identifier: String, flags: Int = 0): Intent =
            ReminderNotifications.openIntent(app, identifier).addFlags(flags).also(reminders::resolveTap)

        assertEquals("bayaan://mushaf?surah=18", opened("bayaan-reminder:kahf:2026-03-13").dataString)
        // Nothing was read yet, so the daily reminder opens Al-Fatihah.
        assertEquals("bayaan://mushaf?surah=1", opened("bayaan-reminder:daily:2026-03-10").dataString)
        assertEquals(Intent.ACTION_VIEW, opened("bayaan-reminder:daily:2026-03-10").action)
        // Reopened from Recents, the old tap is not followed again.
        assertNull(
            opened("bayaan-reminder:kahf:2026-03-13", Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY).data,
        )

        val other = Intent(Intent.ACTION_VIEW).also(reminders::resolveTap)
        assertEquals(Intent.ACTION_VIEW, other.action)
        assertNull(other.data)
    }

    @Test
    fun beforeTheFirstQuestionThePermissionCanBeAskedFor() {
        shadowOf(app).denyPermissions(Manifest.permission.POST_NOTIFICATIONS)
        val reminders = newReminders()
        assertEquals(ReminderPermission.UNDETERMINED, reminders.permission())

        reminders.prepareToAsk()

        // Asked, and no activity says that it may be asked again.
        assertEquals(ReminderPermission.BLOCKED, reminders.permission())
        assertNotNull(notificationManager.getNotificationChannel("reminders"))
        shadowOf(app).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
        assertEquals(ReminderPermission.GRANTED, reminders.permission())
    }

    @Test
    @Config(sdk = [31])
    fun beforeAndroid13OnlyThePhonesSettingsCanTurnThemBackOn() {
        val reminders = newReminders()
        assertEquals(ReminderPermission.GRANTED, reminders.permission())

        shadowOf(notificationManager).setNotificationsEnabled(false)

        assertEquals(ReminderPermission.BLOCKED, reminders.permission())
    }
}
