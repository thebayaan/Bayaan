package com.bayaan.nativeapp

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.ui.navigation.TopLevelTab
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * Robolectric 4.16.1 smoke tests verifying Android application identity (`com.bayaan.app`),
 * production manifest permission hygiene, live Rust `BayaanEngine.openFast` cold boot inside
 * [BayaanApplication], and the strict 5-tab `origin/develop` [MainActivity] shell.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = BayaanApplication::class)
class RobolectricAppSmokeTest {

    @Test
    fun manifestUsesCanonicalApplicationIdAndProductionPermissionHygiene() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        assertEquals("com.bayaan.app", context.packageName)

        val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.packageManager.getPackageInfo(
                context.packageName,
                PackageManager.PackageInfoFlags.of(PackageManager.GET_PERMISSIONS.toLong()),
            )
        } else {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(
                context.packageName,
                PackageManager.GET_PERMISSIONS,
            )
        }

        val perms = pkgInfo.requestedPermissions?.toSet().orEmpty()
        assertTrue("INTERNET must be declared", "android.permission.INTERNET" in perms)
        assertTrue("ACCESS_NETWORK_STATE must be declared", "android.permission.ACCESS_NETWORK_STATE" in perms)
        assertTrue("WAKE_LOCK must be declared", "android.permission.WAKE_LOCK" in perms)
        assertTrue("VIBRATE must be declared", "android.permission.VIBRATE" in perms)
        assertTrue("MODIFY_AUDIO_SETTINGS must be declared", "android.permission.MODIFY_AUDIO_SETTINGS" in perms)

        // Production parity: zero forbidden permissions on default builds.
        assertFalse("RECORD_AUDIO must be excluded by default", "android.permission.RECORD_AUDIO" in perms)
        assertFalse("SCHEDULE_EXACT_ALARM must be excluded", "android.permission.SCHEDULE_EXACT_ALARM" in perms)
        assertFalse("USE_EXACT_ALARM must be excluded", "android.permission.USE_EXACT_ALARM" in perms)
        assertFalse("SYSTEM_ALERT_WINDOW must be excluded", "android.permission.SYSTEM_ALERT_WINDOW" in perms)
    }

    @Test
    fun bayaanApplicationColdBootsLiveRustEngineAndHydratesThemesSurahsAndLocales() {
        val app = ApplicationProvider.getApplicationContext<BayaanApplication>()
        assertNotNull(app.nativeEngine)
        assertNotNull(app.repository)

        // Phase 1 Rust hydration populated 14 canonical reading themes (7 light + 7 dark).
        val catalog = app.readingThemeCatalog.value
        assertEquals(14, catalog.all.size)
        assertEquals(7, catalog.lightThemes.size)
        assertEquals(7, catalog.darkThemes.size)

        // Phase 1 Rust metadata hydrated all 114 surahs without hardcoded Kotlin tables.
        assertEquals(TOTAL_SURAHS, RustQuranMetadata.surahs.size)
        assertEquals("Al-Fatihah", RustQuranMetadata.surahById(1)?.name)

        // Shipped locales strictly match origin/develop (en, ar).
        assertEquals(
            listOf(LanguageCode.EN, LanguageCode.AR),
            app.localizationController.shippedLanguages().map { it.code },
        )
    }

    @Test
    fun mainActivityBootsCleanlyWithStrictFiveTabOriginDevelopShell() {
        assertEquals(
            listOf("home", "surahs", "search", "collection", "settings"),
            TopLevelTab.all.map { it.route },
        )

        // Robolectric's default ShadowInstrumentation invokes bindService callbacks with a null
        // ComponentName for Media3 MediaLibraryService; attach the in-memory PlayerBridge seam so
        // MainActivity renders the full real Compose + Rust UserDb shell cleanly on JVM.
        val app = ApplicationProvider.getApplicationContext<BayaanApplication>()
        app.attachPlayerBridge(InMemoryPlayerBridge())

        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        val activity = controller.get()
        assertNotNull(activity)
        assertEquals("com.bayaan.app", activity.packageName)

        // Exercise onNewIntent deep-link handling cleanly without crashing.
        controller.newIntent(Intent(Intent.ACTION_VIEW, Uri.parse("bayaan://surahs")))
        controller.pause().stop().destroy()
    }
}
