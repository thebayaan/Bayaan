// @ai-generated
package com.bayaan.nativeapp.data.download

import android.app.Application
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.NetworkInfo
import androidx.test.core.app.ApplicationProvider
import androidx.work.NetworkType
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
                DownloadNetwork.constraints(requireUnmetered).requiredNetworkRequest,
            )
            assertTrue(request.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET))
            assertFalse(request.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED))
            assertFalse(request.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN))
            assertEquals(requireUnmetered, request.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED))
        }
    }

    @Test
    @Config(sdk = [27])
    fun beforeAndroid9TheWorkerLooksForANetworkItself() {
        for (requireUnmetered in listOf(false, true)) {
            val constraints = DownloadNetwork.constraints(requireUnmetered)
            assertNull(constraints.requiredNetworkRequest)
            assertEquals(NetworkType.NOT_REQUIRED, constraints.requiredNetworkType)
        }
        disconnect()
        assertFalse(DownloadNetwork.mayStart(context, requireUnmetered = false))
        connect(ConnectivityManager.TYPE_WIFI, isProven = false)
        assertTrue(DownloadNetwork.mayStart(context, requireUnmetered = false))
        assertTrue(DownloadNetwork.mayStart(context, requireUnmetered = true))
        connect(ConnectivityManager.TYPE_MOBILE, isProven = true)
        assertFalse(DownloadNetwork.mayStart(context, requireUnmetered = true))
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
