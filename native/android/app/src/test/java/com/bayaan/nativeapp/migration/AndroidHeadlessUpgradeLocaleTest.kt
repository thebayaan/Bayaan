// @ai-generated
package com.bayaan.nativeapp.migration

import android.app.LocaleManager
import android.content.Context
import android.os.LocaleList
import android.os.Looper
import androidx.appcompat.app.AppCompatDelegate
import androidx.core.os.LocaleListCompat
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.MainActivity
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.createMainThreadEmptyComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.i18n.reconcileLocalizationHost
import java.time.Duration
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/**
 * The system can start the process right after the update, so the import runs with no activity. AppCompat
 * stores a per-app language only through one, and the imported Arabic must survive that on an English phone.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30], application = ColdBootBackgroundSeededApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
class AndroidHeadlessUpgradeLocaleTest {

    @Rule
    @JvmField
    val composeRule = createMainThreadEmptyComposeRule()

    private val app: ColdBootBackgroundSeededApplication get() = ApplicationProvider.getApplicationContext()
    private var nextProcess: NextProcessApplication? = null

    @After
    fun tearDown() {
        runCatching { nextProcess?.shutdown() }
        runCatching {
            app.getSystemService(LocaleManager::class.java)?.applicationLocales = LocaleList.getEmptyLocaleList()
        }
        runCatching { app.shutdown() }
        runCatching { AppCompatDelegate.setApplicationLocales(LocaleListCompat.getEmptyLocaleList()) }
        runCatching { forgetAppCompatMemory() }
    }

    @Test
    fun beforeAndroid13ANewProcessKeepsTheImportedArabic() {
        awaitImport()
        val syncedByImport = syncedMark(app)

        // The process dies before the app is opened: AppCompat's memory goes, the files stay.
        app.shutdown()
        forgetAppCompatMemory()
        val next = NextProcessApplication()
        nextProcess = next
        next.attach(app.baseContext)
        next.onCreate()
        assertTrue(AppCompatDelegate.getApplicationLocales().isEmpty)

        // A widget's setup screen may open first. It is not an AppCompat activity, so it stores nothing.
        runBlocking { next.settingsBridge.refreshFromRust() }
        reconcileLocalizationHost(next.localizationController, next, configLocaleTags = listOf("en-US"))
        runBlocking { next.settingsBridge.awaitPendingWrites() }
        assertEquals("false", syncedMark(next))
        assertEquals(AppLanguageChoice.AR, next.localizationController.languageChoice.value)

        // What the app's first screen does.
        reconcileLocalizationHost(
            next.localizationController,
            next,
            configLocaleTags = listOf("en-US"),
            canPersistLocale = true,
        )
        runBlocking { next.settingsBridge.awaitPendingWrites() }

        assertEquals(AppLanguageChoice.AR, next.localizationController.languageChoice.value)
        assertEquals(LanguageCode.AR, next.localizationController.activeLanguage.value)
        assertEquals(AppLanguageChoice.AR, next.settingsBridge.state.value.languageChoice)
        assertEquals("Nothing was stored, so nothing may count as stored", "false", syncedByImport)
        assertEquals("ar", AppCompatDelegate.getApplicationLocales().toLanguageTags())
        assertEquals("true", syncedMark(next))
    }

    @Test
    @Config(sdk = [34], application = ColdBootBackgroundSeededApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
    fun theFirstScreenStoresTheImportedArabic() {
        composeRule.mainClock.autoAdvance = false
        app.attachPlayerBridge(InMemoryPlayerBridge())
        awaitImport()
        val systemLocales = app.getSystemService(LocaleManager::class.java)
        assertEquals("", systemLocales.applicationLocales.toLanguageTags())
        assertEquals("false", syncedMark(app))

        openTheFirstScreenUntil("the system to store Arabic") {
            systemLocales.applicationLocales.toLanguageTags() == "ar" && syncedMark(app) == "true"
        }
    }

    @Test
    fun beforeAndroid13TheFirstScreenHasAppCompatSaveTheImportedArabic() {
        forgetAppCompatMemory()
        composeRule.mainClock.autoAdvance = false
        app.attachPlayerBridge(InMemoryPlayerBridge())
        awaitImport()
        // As in a new process: AppCompat has forgotten the language and has no record of it.
        forgetAppCompatMemory()
        val record = app.getFileStreamPath(APPCOMPAT_LOCALE_RECORD)
        assertFalse(record.exists())

        openTheFirstScreenUntil("AppCompat to save Arabic") {
            record.exists() && record.readText().contains("\"ar\"") && syncedMark(app) == "true"
        }
    }

    private fun openTheFirstScreenUntil(what: String, predicate: () -> Boolean) {
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()

        waitUntil(what) {
            runCatching { composeRule.mainClock.advanceTimeBy(16L) }
            predicate()
        }
        assertEquals(AppLanguageChoice.AR, app.localizationController.languageChoice.value)
        // Lets the cold restore of the reader settle before the activity goes.
        repeat(6) {
            runCatching { composeRule.mainClock.advanceTimeBy(200L) }
            shadowOf(Looper.getMainLooper()).idle()
            runCatching { composeRule.waitForIdle() }
        }
        controller.pause().stop().destroy()
    }

    private fun awaitImport() = waitUntil("the import without an activity") {
        app.upgradeMigrator.state.value is AndroidUpgradeState.Completed
    }

    private fun syncedMark(of: BayaanApplication): String? =
        of.nativeEngine.engine.getPreference(AndroidUpgradeMigrator.PREF_I18N_APPCOMPAT_LOCALE_SYNCED)

    private fun waitUntil(what: String, predicate: () -> Boolean) {
        val deadline = System.currentTimeMillis() + 15_000L
        while (!predicate()) {
            assertTrue("Timed out waiting for $what", System.currentTimeMillis() < deadline)
            shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(16L))
            Thread.sleep(15L)
        }
    }

    /** AppCompat keeps the languages in statics, which only its own package can clear. */
    private fun forgetAppCompatMemory() {
        AppCompatDelegate::class.java.getDeclaredMethod("resetStaticRequestedAndStoredLocales")
            .apply { isAccessible = true }
            .invoke(null)
    }
}

/** Where AppCompat keeps the app language below Android 13. */
private const val APPCOMPAT_LOCALE_RECORD = "androidx.appcompat.app.AppCompatDelegate.application_locales_record_file"

/** The app's next process: the same files, none of the memory. */
private class NextProcessApplication : BayaanApplication() {
    fun attach(base: Context) = attachBaseContext(base)
}
