// @ai-generated
package com.bayaan.nativeapp.ui.resilience

import android.app.Application
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.NetworkInfo
import android.os.Looper
import androidx.activity.ComponentActivity
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import java.io.File
import java.time.Duration
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowNetworkCapabilities
import org.robolectric.shadows.ShadowNetworkInfo

/** What [NetworkStatusObserver] reports when the app starts. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class NetworkStatusObserverTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    private val connectivity: ConnectivityManager
        get() = ApplicationProvider.getApplicationContext<Application>()
            .getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

    private val reported = mutableListOf<NetworkToastKind>()
    private var reconnects = 0

    private fun goOffline() {
        shadowOf(connectivity).setDefaultNetworkActive(false)
        shadowOf(connectivity).setActiveNetworkInfo(null)
        assertNull(connectivity.activeNetwork)
    }

    private fun giveTheActiveNetworkInternet(isProven: Boolean = true) {
        val network = connectivity.activeNetwork
        assertNotNull(network)
        val capabilities = ShadowNetworkCapabilities.newInstance()
        shadowOf(capabilities).addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        if (isProven) shadowOf(capabilities).addCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
        shadowOf(capabilities).addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
        shadowOf(connectivity).setNetworkCapabilities(network, capabilities)
    }

    private fun show(isBackendDisrupted: Boolean = false, block: () -> Unit = {}) {
        val dir = tempFolder.newFolder()
        val raw = BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = File(dir, "user.db").absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        UniFfiBayaanNativeEngine(initialEngine = raw, assetsRootDir = dir).use { engine ->
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine.engine }, LanguageCode.EN)
            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    NetworkStatusObserver(
                        isBackendDisrupted = isBackendDisrupted,
                        onReconnect = { reconnects += 1 },
                        onToastMessage = { _, kind -> reported += kind },
                    )
                }
            }
            composeRule.waitForIdle()
            block()
        }
    }

    @Test
    fun wifiWithoutInternetIsOfflineOnceAndroidHadTimeToProveIt() {
        giveTheActiveNetworkInternet(isProven = false)
        show {
            assertEquals(emptyList<NetworkToastKind>(), reported)
            shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(1_600))
            composeRule.waitForIdle()
            assertEquals(listOf(NetworkToastKind.OFFLINE), reported)
        }
    }

    @Test
    fun anOfflineLaunchIsSaidOnceAndTheReturnAfterwards() {
        goOffline()
        val before = shadowOf(connectivity).networkCallbacks.toSet()
        show {
            assertEquals(listOf(NetworkToastKind.OFFLINE), reported)

            val callback = (shadowOf(connectivity).networkCallbacks - before).single()
            composeRule.runOnUiThread {
                shadowOf(connectivity).setDefaultNetworkActive(true)
                shadowOf(connectivity).setActiveNetworkInfo(
                    ShadowNetworkInfo.newInstance(
                        NetworkInfo.DetailedState.CONNECTED,
                        ConnectivityManager.TYPE_WIFI,
                        0,
                        true,
                        NetworkInfo.State.CONNECTED,
                    ),
                )
                giveTheActiveNetworkInternet()
                callback.onAvailable(connectivity.activeNetwork!!)
            }
            composeRule.waitForIdle()
            assertEquals(listOf(NetworkToastKind.OFFLINE, NetworkToastKind.RESTORED), reported)
            assertEquals(1, reconnects)
        }
    }

    @Test
    fun anOnlineLaunchSaysNothing() {
        giveTheActiveNetworkInternet()
        show { assertEquals(emptyList<NetworkToastKind>(), reported) }
    }

    @Test
    fun aBackendKnownToBeDownAtLaunchIsSaid() {
        giveTheActiveNetworkInternet()
        show(isBackendDisrupted = true) { assertEquals(listOf(NetworkToastKind.DISRUPTED), reported) }
    }

    @Test
    fun aNetworkThatOnlyFailsAndroidsInternetCheckStillDownloads() {
        val context = ApplicationProvider.getApplicationContext<Application>()
        giveTheActiveNetworkInternet(isProven = false)
        NetworkStatusMonitor(context).use { monitor ->
            monitor.start()
            assertFalse(monitor.status.value.isConnected)
            assertTrue(monitor.status.value.hasNetwork)
        }
        goOffline()
        NetworkStatusMonitor(context).use { monitor ->
            monitor.start()
            assertFalse(monitor.status.value.hasNetwork)
        }
    }
}
