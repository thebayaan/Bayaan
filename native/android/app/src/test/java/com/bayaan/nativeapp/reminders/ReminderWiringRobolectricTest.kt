// @ai-generated
package com.bayaan.nativeapp.reminders

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationManager
import android.content.Intent
import android.os.Looper
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiReminderKind
import com.bayaan.nativeapp.MainActivity
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.createMainThreadEmptyComposeRule
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.ui.home.localTimeContextOf
import com.bayaan.nativeapp.ui.mushaf.MushafReadingSession
import com.bayaan.nativeapp.ui.navigation.BayaanRoutes
import com.bayaan.nativeapp.ui.navigation.DeepLinkTarget
import java.time.Duration
import java.time.LocalDateTime
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowAlarmManager

/** How the application, its activity and the receiver use [Reminders]. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = BayaanApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
class ReminderWiringRobolectricTest {

    @Rule
    @JvmField
    val composeRule = createMainThreadEmptyComposeRule()

    private lateinit var app: BayaanApplication

    @Before
    fun setUp() {
        composeRule.mainClock.autoAdvance = false
        app = ApplicationProvider.getApplicationContext()
        app.attachPlayerBridge(InMemoryPlayerBridge())
        shadowOf(app).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
    }

    @After
    fun tearDown() {
        runCatching { app.shutdown() }
    }

    private fun waitUntil(timeoutMs: Long = 10_000L, predicate: () -> Boolean): Boolean {
        val deadline = System.currentTimeMillis() + timeoutMs
        val mainLooper = shadowOf(Looper.getMainLooper())
        while (System.currentTimeMillis() < deadline) {
            mainLooper.idle()
            runCatching { composeRule.mainClock.advanceTimeBy(16L) }
            runCatching { composeRule.waitForIdle() }
            if (predicate()) return true
            mainLooper.idleFor(Duration.ofMillis(16L))
            Thread.sleep(15L)
        }
        return predicate()
    }

    private fun alarms(): List<ShadowAlarmManager.ScheduledAlarm> =
        shadowOf(app.getSystemService(AlarmManager::class.java)).scheduledAlarms
            .filter { shadowOf(it.operation!!).savedIntent.action == ReminderAlarms.ACTION_SHOW }

    private fun notifications() = shadowOf(app.getSystemService(NotificationManager::class.java)).size()

    /** Al-Kahf has five alarms whatever the time of the run. Saved without going through [Reminders]. */
    private fun chooseAlKahf() {
        app.nativeEngine.engine.setReminderEnabled(FfiReminderKind.KAHF, true)
    }

    private fun send(intent: Intent) {
        app.sendBroadcast(intent)
        shadowOf(Looper.getMainLooper()).idle()
    }

    @Test
    fun aRestartSetsTheAlarmsAgain() {
        chooseAlKahf()

        send(Intent(app, ReminderReceiver::class.java).setAction(Intent.ACTION_BOOT_COMPLETED))

        assertTrue("got ${alarms().size} alarms", waitUntil { alarms().size == 5 })
    }

    @Test
    fun openingTheAppSetsTheAlarms() {
        chooseAlKahf()

        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()

        assertTrue("got ${alarms().size} alarms", waitUntil { alarms().size == 5 })
        controller.pause().stop().destroy()
    }

    @Test
    fun anAlarmPostsItsNotificationOnlyWhenTheAppIsNotOnScreen() {
        chooseAlKahf()
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        assertTrue(waitUntil { alarms().size == 5 })
        val (first, second) = alarms().sortedBy { it.triggerAtMs }
            .map { Intent(shadowOf(it.operation!!).savedIntent) }

        send(first)
        assertEquals(0, notifications())

        controller.pause().stop()
        send(second)
        assertEquals(1, notifications())
        controller.destroy()
    }

    @Test
    fun aTapThatStartsTheAppOpensAlKahf() {
        val tap = ReminderNotifications.openIntent(app, "bayaan-reminder:kahf:2026-03-13")

        val controller = Robolectric.buildActivity(MainActivity::class.java, tap).create()

        assertTrue(waitUntil { controller.get().peekPendingDeepLink() != null })
        assertEquals(DeepLinkTarget.MushafPage(page = 293, surah = 18), controller.get().peekPendingDeepLink())
        controller.destroy()
    }

    @Test
    fun aDailyTapWithNothingReadYetOpensAlFatihah() {
        val tap = ReminderNotifications.openIntent(app, "bayaan-reminder:daily:2026-03-10")

        val controller = Robolectric.buildActivity(MainActivity::class.java, tap).create()

        assertTrue(waitUntil { controller.get().peekPendingDeepLink() != null })
        assertEquals(DeepLinkTarget.MushafPage(page = 1, surah = 1), controller.get().peekPendingDeepLink())
        controller.destroy()
    }

    @Test
    fun aTapWhileTheAppRunsOpensTheReader() {
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()

        controller.newIntent(ReminderNotifications.openIntent(app, "bayaan-reminder:kahf:2026-03-13"))

        assertTrue(
            "Expected the reader to open, got ${controller.get().lastObservedRoute}",
            waitUntil {
                BayaanRoutes.routeBase(controller.get().lastObservedRoute) == "mushaf" &&
                    controller.get().peekPendingDeepLink() == null
            },
        )
        controller.pause().stop().destroy()
    }

    private fun hasReadToday(): Boolean =
        app.nativeEngine.engine.hasReadToday(localTimeContextOf(LocalDateTime.now()))

    @Test
    fun aMeaningfulListenCountsAsReadTodayWithoutAnalytics() {
        app.nativeEngine.engine.analyticsSetConsent(false)
        val track = AudioTrack(
            id = "reciter:1",
            source = AudioSourceKind.MAIN,
            title = "Al-Fatihah",
            subtitle = "",
            artist = "Reciter",
            url = "https://example.invalid/001.mp3",
            surah = 1,
        )
        val playing = PlayerUiState(
            activeSource = AudioSourceKind.MAIN,
            status = PlaybackStatus.PLAYING,
            currentTrack = track,
            durationMs = 200_000L,
        )
        assertEquals(false, hasReadToday())

        app.analyticsCoordinator.listenTracker.onState(playing)
        app.analyticsCoordinator.listenTracker.onState(playing.copy(positionMs = 25_000L))

        assertTrue(waitUntil { hasReadToday() })
    }

    @Test
    fun aPageReadIsReportedWithoutAnalytics() {
        var read = 0
        val session = MushafReadingSession(analytics = { null }, onRead = { read++ })

        session.onPageOpened(page = 2, surah = 2)
        session.onPageRead(page = 2, surah = 2)

        assertEquals(1, read)
    }
}
