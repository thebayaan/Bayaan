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

    fun constraints(requireUnmetered: Boolean): Constraints {
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .apply { if (requireUnmetered) addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) }
            .build()
        // Before Android 9 only a type can be asked for, and each would wait for the check. The worker looks
        // for a network itself then ([mayStart]).
        return Constraints.Builder().setRequiredNetworkRequest(request, NetworkType.NOT_REQUIRED).build()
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

    private fun connectivity(context: Context): ConnectivityManager? =
        context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
}
