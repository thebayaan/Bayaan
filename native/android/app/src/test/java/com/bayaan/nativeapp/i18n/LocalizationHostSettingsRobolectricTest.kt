// @ai-generated
package com.bayaan.nativeapp.i18n

import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.LanguageCode
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The app settings follow the language that System resolves to, which the player and reader use. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = BayaanApplication::class, qualifiers = "ar-rEG-ldrtl-w411dp-h915dp-xxhdpi")
class LocalizationHostSettingsRobolectricTest {

    private val app: BayaanApplication get() = ApplicationProvider.getApplicationContext()

    @After
    fun tearDown() {
        runCatching { app.shutdown() }
    }

    private fun reconcile(): Pair<AppLanguageChoice, LanguageCode>? {
        val changed = reconcileLocalizationHost(
            controller = app.localizationController,
            app = app,
            configLocaleTags = listOf("ar-EG"),
            appCompatChoiceOverride = null,
            useAppCompatOverride = true,
        )
        runBlocking { app.settingsBridge.awaitPendingWrites() }
        return changed
    }

    private fun assertSettingsAreArabicOnSystem() {
        assertEquals(LanguageCode.AR, app.settingsBridge.state.value.language)
        assertEquals(AppLanguageChoice.SYSTEM, app.settingsBridge.state.value.languageChoice)
        assertEquals(LanguageCode.AR, app.repository.observePreferences().value.language)
        assertEquals(FfiLanguageCode.AR, app.nativeEngine.engine.getAppSettings().language)
        assertEquals(FfiLanguageCode.AR, app.nativeEngine.engine.currentLanguage())
    }

    @Test
    fun staleSavedLanguageIsReplacedEvenWhenTheUiLanguageDidNotChange() {
        assertEquals(LanguageCode.AR, app.localizationController.activeLanguage.value)
        runBlocking {
            app.repository.updateAppSettings(appSettingsPatch(language = FfiLanguageCode.EN))
            app.settingsBridge.refreshFromRust()
        }
        assertEquals(LanguageCode.EN, app.settingsBridge.state.value.language)

        assertNull(reconcile())
        assertSettingsAreArabicOnSystem()
    }

    @Test
    fun freshInstallOnAnArabicPhoneStartsWithArabicSettings() {
        reconcile()
        assertSettingsAreArabicOnSystem()
    }
}
