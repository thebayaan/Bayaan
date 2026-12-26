// @ai-generated
package com.bayaan.nativeapp.data.download

import android.annotation.SuppressLint
import android.app.Application
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.NetworkInfo
import android.os.Looper
import androidx.test.core.app.ApplicationProvider
import androidx.work.NetworkType
import androidx.work.impl.constraints.ConstraintsState
import androidx.work.impl.constraints.NetworkRequestConstraintController
import java.time.Duration
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowNetworkCapabilities
import org.robolectric.shadows.ShadowNetworkInfo

/** Downloads on a network that works but fails Android's internet check. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class DownloadNetworkTest {
    private val context: Context get() = ApplicationProvider.getApplicationContext()
    private val connectivity: ConnectivityManager
        get() = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

    private fun connect(type: Int, isProven: Boolean) {
        shadowOf(connectivity).setDefaultNetworkActive(true)
        shadowOf(connectivity).setActiveNetworkInfo(
            ShadowNetworkInfo.newInstance(
                NetworkInfo.DetailedState.CONNECTED,
                type,
                0,
                true,
                NetworkInfo.State.CONNECTED,
            ),
        )
        val capabilities = ShadowNetworkCapabilities.newInstance()
        shadowOf(capabilities).addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        if (isProven) shadowOf(capabilities).addCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
        shadowOf(connectivity).setNetworkCapabilities(connectivity.activeNetwork, capabilities)
    }

    private fun disconnect() {
        shadowOf(connectivity).setDefaultNetworkActive(false)
        shadowOf(connectivity).setActiveNetworkInfo(null)
    }

    @Test
    fun downloadsAskForInternetButNotForAndroidsProofOfIt() {
        for (requireUnmetered in listOf(false, true)) {
            val request = requireNotNull(
                DownloadNetwork.constraints(context, requireUnmetered).requiredNetworkRequest,
            )
            assertTrue(request.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET))
            assertFalse(request.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED))
            assertFalse(request.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN))
            assertEquals(requireUnmetered, request.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED))
        }
    }

    @Test
    @Config(sdk = [27])
    fun beforeAndroid9OnlyANetworkThatFailsTheCheckLeavesTheTypeOut() {
        fun type(requireUnmetered: Boolean) = DownloadNetwork.constraints(context, requireUnmetered).also {
            assertNull(it.requiredNetworkRequest)
        }.requiredNetworkType

        connect(ConnectivityManager.TYPE_WIFI, isProven = true)
        assertEquals(NetworkType.CONNECTED, type(requireUnmetered = false))
        assertEquals(NetworkType.UNMETERED, type(requireUnmetered = true))
        connect(ConnectivityManager.TYPE_WIFI, isProven = false)
        assertEquals(NetworkType.NOT_REQUIRED, type(requireUnmetered = false))
        assertEquals(NetworkType.NOT_REQUIRED, type(requireUnmetered = true))
        connect(ConnectivityManager.TYPE_MOBILE, isProven = false)
        assertEquals("Its worker would end at once", NetworkType.UNMETERED, type(requireUnmetered = true))
        disconnect()
        assertEquals(NetworkType.CONNECTED, type(requireUnmetered = false))
        assertFalse(DownloadNetwork.mayStart(context, requireUnmetered = false))
    }

    /**
     * WorkManager stops a download in the foreground when it hears of no network within a second. A
     * download must not depend on being the first to ask.
     */
    @SuppressLint("RestrictedApi")
    @Test
    fun everyDownloadHearsOfTheNetworkAndNotOnlyTheFirst() = runBlocking {
        connect(ConnectivityManager.TYPE_WIFI, isProven = true)
        val capabilities = shadowOf(connectivity.getNetworkCapabilities(connectivity.activeNetwork))
        // Every ordinary network has these, and every request asks for them.
        capabilities.addCapability(NetworkCapabilities.NET_CAPABILITY_TRUSTED)
        capabilities.addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_RESTRICTED)
        capabilities.addCapability(28) // NOT_VCN_MANAGED, hidden from apps
        val controller = NetworkRequestConstraintController(context)
        val constraints = DownloadNetwork.constraints(context, requireUnmetered = false)
        val first = launch { controller.track(constraints).collect {} }
        yield()
        assertEquals(ConstraintsState.ConstraintsMet, controller.track(constraints).first())
        first.cancel()
    }

    private fun reportsOf(isProven: Boolean): List<Boolean> {
        connect(ConnectivityManager.TYPE_WIFI, isProven)
        val reports = mutableListOf<Boolean>()
        val before = shadowOf(connectivity).networkCallbacks.toSet()
        DownloadNetwork.watch(context) { reports += it }.use {
            val callback = (shadowOf(connectivity).networkCallbacks - before).single()
            val network = connectivity.activeNetwork!!
            // The second time only the signal has changed.
            repeat(2) { callback.onCapabilitiesChanged(network, connectivity.getNetworkCapabilities(network)!!) }
            shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(4))
            callback.onCapabilitiesChanged(network, connectivity.getNetworkCapabilities(network)!!)
            shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(4))
        }
        assertEquals(before, shadowOf(connectivity).networkCallbacks.toSet())
        return reports
    }

    @Test
    fun aNewNetworkIsReportedOnce() = assertEquals(listOf(false), reportsOf(isProven = false))

    @Test
    @Config(sdk = [27])
    fun beforeAndroid9ANetworkThatFailsTheCheckIsReportedAsSuch() {
        assertEquals(listOf(true), reportsOf(isProven = false))
        assertEquals(listOf(false), reportsOf(isProven = true))
    }

    @Test
    fun aDownloadForWifiOnlyNeverStartsOnMobileData() {
        connect(ConnectivityManager.TYPE_MOBILE, isProven = true)
        assertFalse(DownloadNetwork.mayStart(context, requireUnmetered = true))
        assertTrue(DownloadNetwork.mayStart(context, requireUnmetered = false))
        connect(ConnectivityManager.TYPE_WIFI, isProven = false)
        assertTrue(DownloadNetwork.mayStart(context, requireUnmetered = true))
        disconnect()
        assertFalse(DownloadNetwork.mayStart(context, requireUnmetered = true))
    }
}
