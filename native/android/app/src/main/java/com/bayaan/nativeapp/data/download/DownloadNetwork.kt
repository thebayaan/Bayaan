package com.bayaan.nativeapp.data.download

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import androidx.work.Constraints
import androidx.work.NetworkType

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
        // Before Android 9 only a type can be asked for. It is left out only while it would wait in vain,
        // so that without a network the download still starts by itself once there is one.
        val type = when {
            isUnproven(context) -> NetworkType.NOT_REQUIRED
            requireUnmetered -> NetworkType.UNMETERED
            else -> NetworkType.CONNECTED
        }
        return Constraints.Builder().setRequiredNetworkRequest(request, type).build()
    }

    /**
     * Whether a download may start now. The network that met the constraints need not be the one that is
     * used: Android prefers mobile data to a Wi-Fi that failed the internet check.
     */
    fun mayStart(context: Context, requireUnmetered: Boolean, sdk: Int = Build.VERSION.SDK_INT): Boolean {
        val connectivity = connectivity(context) ?: return true
        if (requireUnmetered) return connectivity.activeNetwork != null && !connectivity.isActiveNetworkMetered
        return sdk >= Build.VERSION_CODES.P || connectivity.activeNetwork != null
    }

    private fun isUnproven(context: Context): Boolean {
        val connectivity = connectivity(context) ?: return false
        val capabilities = connectivity.activeNetwork?.let(connectivity::getNetworkCapabilities) ?: return false
        return capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            !capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    }

    private fun connectivity(context: Context): ConnectivityManager? =
        context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
}
