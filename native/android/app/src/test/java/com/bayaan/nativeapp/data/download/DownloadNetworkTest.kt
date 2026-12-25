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
    fun beforeAndroid9OnlyAnUnprovenNetworkLeavesTheTypeOut() {
        fun type(requireUnmetered: Boolean) = DownloadNetwork.constraints(context, requireUnmetered).also {
            assertNull(it.requiredNetworkRequest)
        }.requiredNetworkType

        connect(ConnectivityManager.TYPE_WIFI, isProven = true)
        assertEquals(NetworkType.CONNECTED, type(requireUnmetered = false))
        assertEquals(NetworkType.UNMETERED, type(requireUnmetered = true))
        connect(ConnectivityManager.TYPE_WIFI, isProven = false)
        assertEquals(NetworkType.NOT_REQUIRED, type(requireUnmetered = false))
        assertEquals(NetworkType.NOT_REQUIRED, type(requireUnmetered = true))
        disconnect()
        assertEquals(NetworkType.CONNECTED, type(requireUnmetered = false))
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
        assertFalse("Nothing waited for a network there", DownloadNetwork.mayStart(context, false, sdk = 27))
    }
}
