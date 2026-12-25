package com.bayaan.nativeapp.data.download

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.work.Constraints
import androidx.work.NetworkType
import java.io.Closeable

/**
 * The network a download needs. It need not have passed Android's internet check, which asks a Google
 * address: some countries and networks block that while the audio server works. The network types of
 * WorkManager would wait for the check for ever.
 */
internal object DownloadNetwork {

    fun constraints(context: Context, requireUnmetered: Boolean): Constraints {
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .apply { if (requireUnmetered) addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) }
            .build()
        // Before Android 9 only a type can be asked for, and each waits for the check. It is left out only
        // while the network fails that; otherwise Android starts the download once there is a network.
        val type = when {
            isUnproven(context) && mayStart(context, requireUnmetered) -> NetworkType.NOT_REQUIRED
            requireUnmetered -> NetworkType.UNMETERED
            else -> NetworkType.CONNECTED
        }
        return Constraints.Builder().setRequiredNetworkRequest(request, type).build()
    }

    /**
     * Whether a download may start now. The network that met the constraints need not be the one that is
     * used: Android prefers mobile data to a Wi-Fi that failed the internet check.
     */
    fun mayStart(context: Context, requireUnmetered: Boolean): Boolean {
        val connectivity = connectivity(context) ?: return true
        if (requireUnmetered) return connectivity.activeNetwork != null && !connectivity.isActiveNetworkMetered
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.P || connectivity.activeNetwork != null
    }

    /**
     * Calls [onNetwork] some time after the network in use has changed, as long as the process lives. It
     * gets whether downloads wait for a check that this network fails, which no constraint ends.
     */
    fun watch(context: Context, onNetwork: (waitsInVain: Boolean) -> Unit): Closeable {
        val connectivity = connectivity(context) ?: return Closeable {}
        val handler = Handler(Looper.getMainLooper())
        val report = Runnable { onNetwork(Build.VERSION.SDK_INT < Build.VERSION_CODES.P && isUnproven(context)) }
        val callback = object : ConnectivityManager.NetworkCallback() {
            private var last: List<Any>? = null

            override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
                // Also called for each change of the signal.
                val now = listOf(network) + WATCHED.map(networkCapabilities::hasCapability)
                if (now == last) return
                last = now
                handler.removeCallbacks(report)
                handler.postDelayed(report, CHECK_MS)
            }

            override fun onLost(network: Network) {
                last = null
                handler.removeCallbacks(report)
            }
        }
        val isWatching = runCatching { connectivity.registerDefaultNetworkCallback(callback) }.isSuccess
        return Closeable {
            handler.removeCallbacks(report)
            if (isWatching) runCatching { connectivity.unregisterNetworkCallback(callback) }
        }
    }

    private fun isUnproven(context: Context): Boolean {
        val connectivity = connectivity(context) ?: return false
        val capabilities = connectivity.activeNetwork?.let(connectivity::getNetworkCapabilities) ?: return false
        return capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            !capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    }

    private val WATCHED = listOf(
        NetworkCapabilities.NET_CAPABILITY_INTERNET,
        NetworkCapabilities.NET_CAPABILITY_VALIDATED,
        NetworkCapabilities.NET_CAPABILITY_NOT_METERED,
    )

    /** Android needs a moment to check a network that was just joined. */
    private const val CHECK_MS = 3_000L

    private fun connectivity(context: Context): ConnectivityManager? =
        context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
}
