// @ai-generated
package com.bayaan.nativeapp.ui.settings

import android.Manifest
import android.app.Activity
import android.app.Application
import android.content.pm.PackageManager
import android.provider.Settings
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.reminders.Reminders
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.util.ReflectionHelpers

/** Settings -> Reminders, over a live Rust engine. */
class RemindersPageRobolectricTest : SettingsRobolectricTestBase() {

    private val app: Application get() = ApplicationProvider.getApplicationContext()

    private fun SettingsHarness.showSettings() {
        val reminders = Reminders(app, { engine }, CoroutineScope(Dispatchers.Unconfined))
        show {
            SettingsScreen(
                repository = repo,
                onLanguageChanged = {},
                settingsBridge = bridge,
                engine = engine,
                localizationController = i18n,
                reminders = reminders,
            )
        }
    }

    private fun toggle(kind: String) = composeRule.onNodeWithTag("reminders-$kind-switch")

    private fun tap(tag: String) {
        composeRule.onNodeWithTag(tag).performClick()
        composeRule.waitForIdle()
    }

    private fun countOf(tag: String) = composeRule.onAllNodesWithTag(tag).fetchSemanticsNodes().size

    /** Answers the system's permission prompt. */
    private fun answerPrompt(granted: Boolean) {
        val request = shadowOf(composeRule.activity).lastRequestedPermission
        // Only the system's own dispatch clears this; without it the next prompt is cancelled at once.
        ReflectionHelpers.setField(Activity::class.java, composeRule.activity, "mHasCurrentPermissionsRequest", false)
        if (granted) shadowOf(app).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
        val result = if (granted) PackageManager.PERMISSION_GRANTED else PackageManager.PERMISSION_DENIED
        composeRule.runOnUiThread {
            composeRule.activity.onRequestPermissionsResult(
                request.requestCode,
                request.requestedPermissions,
                IntArray(request.requestedPermissions.size) { result },
            )
        }
        composeRule.waitForIdle()
    }

    @Test
    fun theRowOpensThePageAndAsksNothingUntilAReminderIsTurnedOn() = withSettingsHarness("reminders_page") {
        showSettings()
        composeRule.onNodeWithText(text("settings:index.items.reminders.description")).assertExists()

        click("hub_row_reminders")

        composeRule.onNodeWithTag("settings_subpage_title").assertTextEquals("Reminders")
        composeRule.onNodeWithText(text("settings:reminders.subtitle")).assertIsDisplayed()
        toggle("daily").assertIsOff()
        toggle("kahf").assertIsOff()
        assertEquals(0, countOf("reminders-daily-time"))
        assertEquals(0, countOf("reminders-permission"))
        assertEquals(null, shadowOf(composeRule.activity).lastRequestedPermission)
        // The footnote speaks of a Quran ID, which this app does not have.
        composeRule.onAllNodesWithText(text("settings:reminders.footnote")).assertCountEquals(0)
    }

    @Test
    fun turningOneOnAsksAndARefusalKeepsTheChoice() = withSettingsHarness("reminders_refused") {
        showSettings()
        click("hub_row_reminders")

        tap("reminders-daily-switch")

        assertEquals(
            listOf(Manifest.permission.POST_NOTIFICATIONS),
            shadowOf(composeRule.activity).lastRequestedPermission.requestedPermissions.toList(),
        )
        answerPrompt(granted = false)
        toggle("daily").assertIsOn()
        assertTrue(engine.reminderPreferences().dailyEnabled)
        composeRule.onNodeWithText("Notifications are off for Bayaan").assertIsDisplayed()
        composeRule.onNodeWithTag("reminders-permission-button").assertTextEquals("Open Settings")

        tap("reminders-permission-button")

        assertEquals(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            shadowOf(composeRule.activity).nextStartedActivity.action,
        )
    }

    @Test
    fun aRefusalThatMayBeAskedAgainOffersToAllowNotifications() = withSettingsHarness("reminders_again") {
        shadowOf(app.packageManager)
            .setShouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS, true)
        showSettings()
        click("hub_row_reminders")
        tap("reminders-kahf-switch")
        answerPrompt(granted = false)
        composeRule.onNodeWithTag("reminders-permission-button").assertTextEquals("Allow notifications")

        tap("reminders-permission-button")
        answerPrompt(granted = true)

        assertEquals(0, countOf("reminders-permission"))
        composeRule.onNodeWithTag("reminders-kahf-time").assertExists()
    }

    @Test
    fun anAllowedReminderShowsItsTimeAndTakesANewOne() = withSettingsHarness("reminders_time") {
        shadowOf(app).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
        showSettings()
        click("hub_row_reminders")

        tap("reminders-daily-switch")

        assertEquals(null, shadowOf(composeRule.activity).lastRequestedPermission)
        assertEquals(0, countOf("reminders-permission"))
        composeRule.onNodeWithText("8:00", substring = true).assertExists()

        tap("reminders-daily-time")
        composeRule.onNodeWithContentDescription("9 o'clock").performClick()
        composeRule.waitForIdle()
        tap("reminders-time-ok")

        assertEquals(21 * 60, engine.reminderPreferences().dailyMinutes.toInt())
        assertEquals(0, countOf("reminders-time-dialog"))
        composeRule.onNodeWithText("9:00", substring = true).assertExists()

        tap("reminders-daily-switch")
        assertEquals(0, countOf("reminders-daily-time"))
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun theTabletListHasTheRowBesideThePage() = withSettingsHarness("reminders_tablet") {
        showSettings()

        click("split_row_reminders")

        composeRule.onNodeWithTag("settings_split_detail_pane").assertIsDisplayed()
        composeRule.onNodeWithText(text("settings:reminders.daily.title")).assertIsDisplayed()
        composeRule.onNodeWithText(text("settings:reminders.kahf.title")).assertIsDisplayed()
    }

    @Test
    fun timesAreWrittenInTheAppsLanguageWithThePhonesClock() = withSettingsHarness("reminders_format") {
        fun written(is24Hour: Boolean, language: LanguageCode): String {
            val time = formatReminderTime(20 * 60, is24Hour, language)
            return time.replace(' ', ' ').replace(' ', ' ')
        }

        assertEquals("8:00 PM", written(is24Hour = false, LanguageCode.EN))
        assertEquals("20:00", written(is24Hour = true, LanguageCode.EN))
        i18n.setLanguage(LanguageCode.AR)
        val arabic = i18n.strings.value.localizeDigits(written(is24Hour = false, LanguageCode.AR))
        assertTrue(arabic, arabic.contains("٨:٠٠") && arabic.contains("م"))
    }
}
