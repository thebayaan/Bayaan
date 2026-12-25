package com.bayaan.nativeapp.ui.resilience

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.widget.Toast
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.platform.LocalContext
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import java.io.Closeable
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.onSubscription

enum class NetworkToastKind {
    OFFLINE,
    RESTORED,
    DISRUPTED,
}

/**
 * Transient connectivity toast event carrying canonical `origin/develop` i18n keys
 * (`home:network.offline`, `home:network.restored`, `home:network.showingCached`,
 * `home:network.backendUnreachable`).
 */
data class NetworkToastEvent(
    val kind: NetworkToastKind,
    val titleKey: String,
    val messageKey: String? = null,
) {
    /**
     * Resolves and formats the Android toast string matching `develop-ref/utils/toastUtils.ts:22-25`:
     * merges title + message as `"$title: $message"` when both are present.
     */
    fun formatMessage(strings: BayaanStrings): String {
        val title = strings.get(titleKey)
        val message = messageKey?.let { strings.get(it) }?.takeIf { it.isNotBlank() }
        return if (message != null) "$title: $message" else title
    }
}

data class NetworkStatusSnapshot(
    val isConnected: Boolean = true,
    /** Also true when only Android's internet check failed: audio can still be loaded and downloaded then. */
    val hasNetwork: Boolean = true,
    val isBackendDisrupted: Boolean = false,
)

/**
 * Pure transition-only connectivity state machine matching `develop-ref/components/NetworkStatusMonitor.tsx`.
 *
 * Rules:
 * - Suppresses toast on initial online cold start (no false "Connection restored" flash).
 * - Emits `home:network.offline` on cold offline start OR online->offline edge.
 * - Emits `home:network.restored` + triggers [onReconnect] strictly on offline->online transition.
 * - Emits `home:network.backendUnreachable` + `home:network.showingCached` strictly on `isDisrupted` false->true edge.
 */
class NetworkStatusTracker(
    private val onReconnect: () -> Unit = {},
) {
    private var previousConnected: Boolean? = null
    private var previousDisrupted: Boolean = false

    private val _status = MutableStateFlow(NetworkStatusSnapshot())
    val status: StateFlow<NetworkStatusSnapshot> = _status.asStateFlow()

    private val _toasts = MutableSharedFlow<NetworkToastEvent>(extraBufferCapacity = 8)
    val toasts: SharedFlow<NetworkToastEvent> = _toasts.asSharedFlow()

    @Synchronized
    fun onConnectivityChanged(isConnected: Boolean) {
        val prev = previousConnected
        previousConnected = isConnected
        _status.value = _status.value.copy(isConnected = isConnected)

        when {
            prev == null -> {
                // Initial cold-start sample: silent if online; notify if launching offline.
                if (!isConnected) {
                    _toasts.tryEmit(
                        NetworkToastEvent(
                            kind = NetworkToastKind.OFFLINE,
                            titleKey = KEY_OFFLINE,
                        ),
                    )
                }
            }
            prev && !isConnected -> {
                _toasts.tryEmit(
                    NetworkToastEvent(
                        kind = NetworkToastKind.OFFLINE,
                        titleKey = KEY_OFFLINE,
                    ),
                )
            }
            !prev && isConnected -> {
                _toasts.tryEmit(
                    NetworkToastEvent(
                        kind = NetworkToastKind.RESTORED,
                        titleKey = KEY_RESTORED,
                        messageKey = null,
                    ),
                )
                runCatching { onReconnect() }
            }
        }
    }

    /** There is no internet yet, but a network that may turn out to have it: nothing is said. */
    @Synchronized
    fun onConnectivityUnproven() {
        _status.value = _status.value.copy(isConnected = false)
    }

    @Synchronized
    fun onNetworkChanged(hasNetwork: Boolean) {
        _status.value = _status.value.copy(hasNetwork = hasNetwork)
    }

    @Synchronized
    fun onBackendDisruptedChanged(isDisrupted: Boolean) {
        val prev = previousDisrupted
        previousDisrupted = isDisrupted
        _status.value = _status.value.copy(isBackendDisrupted = isDisrupted)
        if (!prev && isDisrupted) {
            _toasts.tryEmit(
                NetworkToastEvent(
                    kind = NetworkToastKind.DISRUPTED,
                    titleKey = KEY_BACKEND_UNREACHABLE,
                    messageKey = KEY_SHOWING_CACHED,
                ),
            )
        }
    }

    companion object {
        const val KEY_OFFLINE = "home:network.offline"
        const val KEY_RESTORED = "home:network.restored"
        const val KEY_SHOWING_CACHED = "home:network.showingCached"
        const val KEY_BACKEND_UNREACHABLE = "home:network.backendUnreachable"
    }
}

/**
 * Android `ConnectivityManager.NetworkCallback` monitor binding system connectivity transitions
 * into [NetworkStatusTracker]. Safe across minSdk 24+ and Robolectric tests.
 */
class NetworkStatusMonitor(
    context: Context,
    private val onReconnect: () -> Unit = {},
) : Closeable {

    private val appContext = context.applicationContext
    private val connectivityManager =
        appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager

    val tracker: NetworkStatusTracker = NetworkStatusTracker(onReconnect = onReconnect)
    val status: StateFlow<NetworkStatusSnapshot> get() = tracker.status
    val toasts: SharedFlow<NetworkToastEvent> get() = tracker.toasts

    @Volatile
    private var registered = false

    private val handler = Handler(Looper.getMainLooper())
    private val reportUnproven = Runnable { tracker.onConnectivityChanged(isCurrentlyOnline()) }

    /**
     * Wi-Fi or mobile data without working internet is offline. Android needs a moment to prove a network that
     * was just joined, so that is only said when the network is still unproven after it.
     */
    private fun report(caps: NetworkCapabilities?) {
        handler.removeCallbacks(reportUnproven)
        tracker.onNetworkChanged(caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true)
        when {
            caps == null -> tracker.onConnectivityChanged(false)
            hasUsableInternet(caps) -> tracker.onConnectivityChanged(true)
            else -> {
                tracker.onConnectivityUnproven()
                handler.postDelayed(reportUnproven, UNPROVEN_NETWORK_MS)
            }
        }
    }

    private fun activeCapabilities(): NetworkCapabilities? =
        connectivityManager?.let { cm -> cm.activeNetwork?.let(cm::getNetworkCapabilities) }

    private val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) = report(activeCapabilities())

        override fun onLost(network: Network) = report(activeCapabilities())

        override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) =
            report(networkCapabilities)

        override fun onUnavailable() = report(null)
    }

    /** Starts listening to Android connectivity updates and seeds the initial state cleanly. */
    fun start() {
        if (registered) return
        val cm = connectivityManager
        if (cm == null) {
            tracker.onConnectivityChanged(true)
            return
        }
        report(activeCapabilities())
        runCatching {
            cm.registerDefaultNetworkCallback(callback)
            registered = true
        }.onFailure { err ->
            Log.w(TAG, "Failed to register ConnectivityManager.NetworkCallback", err)
        }
    }

    /** Reports backend reachability disruption (`isDisrupted` false->true emits toast once). */
    fun setBackendDisrupted(isDisrupted: Boolean) {
        tracker.onBackendDisruptedChanged(isDisrupted)
    }

    override fun close() {
        handler.removeCallbacks(reportUnproven)
        if (!registered) return
        registered = false
        runCatching { connectivityManager?.unregisterNetworkCallback(callback) }
    }

    private fun isCurrentlyOnline(): Boolean {
        if (connectivityManager == null) return true
        return activeCapabilities()?.let(::hasUsableInternet) == true
    }

    private fun hasUsableInternet(caps: NetworkCapabilities): Boolean =
        caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)

    private companion object {
        const val TAG = "NetworkStatusMonitor"
        const val UNPROVEN_NETWORK_MS = 1_500L
    }
}

/**
 * Headless Compose observer mounting [NetworkStatusMonitor] and showing transient Android toasts
 * on connectivity transitions (never rendering a permanent offline banner).
 */
@Composable
fun NetworkStatusObserver(
    isBackendDisrupted: Boolean = false,
    onReconnect: () -> Unit = {},
    onToastMessage: ((String, NetworkToastKind) -> Unit)? = null,
) {
    val context = LocalContext.current
    val currentStrings by rememberUpdatedState(LocalBayaanStrings.current)
    val currentOnToastMessage by rememberUpdatedState(onToastMessage)
    val currentOnReconnect by rememberUpdatedState(onReconnect)
    val monitor = remember(context) {
        NetworkStatusMonitor(context = context, onReconnect = { currentOnReconnect() })
    }

    DisposableEffect(monitor) {
        onDispose { monitor.close() }
    }

    LaunchedEffect(monitor) {
        // Started only once this collector listens: the toasts are not replayed, and an app
        // launched offline reports it from start() itself.
        monitor.toasts.onSubscription { monitor.start() }.collect { event ->
            val text = event.formatMessage(currentStrings)
            val report = currentOnToastMessage
            if (report != null) {
                report(text, event.kind)
            } else {
                runCatching {
                    Toast.makeText(context, text, Toast.LENGTH_SHORT).show()
                }
            }
        }
    }

    // After the collector above, so a disruption known at first composition is heard too.
    LaunchedEffect(monitor, isBackendDisrupted) {
        monitor.setBackendDisrupted(isBackendDisrupted)
    }
}
