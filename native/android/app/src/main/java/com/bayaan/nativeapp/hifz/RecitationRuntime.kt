package com.bayaan.nativeapp.hifz

import android.app.Activity
import android.app.Application
import android.content.ComponentCallbacks2
import android.content.Context
import android.content.res.Configuration
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Bundle
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/** The app's recitation controller and the models it needs. */
internal class AppRecitation(
    val controller: HifzRecitationController,
    val models: RecitationModelStore,
)

/**
 * Makes the one [HifzRecitationController] of the process, on first use and in the opt-in build only
 * (`-PbayaanEnableAndroidRecitation=true`), and tells it when the app goes to the background or runs
 * short of memory.
 */
internal object RecitationRuntime {
    private val lock = Any()
    private var owner: Application? = null
    private var recitation: AppRecitation? = null

    /** Null in the default build, which has no microphone entry point. */
    fun of(context: Context): AppRecitation? {
        if (!RecitationAvailability.isRecitationAvailable) return null
        val app = context.applicationContext as? BayaanApplication ?: return null
        return synchronized(lock) {
            if (owner !== app) {
                recitation?.controller?.close()
                recitation = create(app)
                owner = app
            }
            recitation
        }
    }

    private fun create(app: BayaanApplication): AppRecitation {
        val engineProvider = { app.nativeEngine.engine }
        val models = RecitationModelStore(
            executor = app.downloadExecutor,
            engineProvider = engineProvider,
            isOnline = { isOnline(app) },
        )
        val controller = HifzRecitationController(
            audioCapture = PlatformAudioCaptureFactory.create(app),
            engine = UniFfiHifzEngineAdapter(),
            assetPathsProvider = {
                TilawaAssetPaths.fromManifest(
                    manifest = engineProvider().tilawaAssetManifest(app.downloadExecutor.documentsDir.absolutePath),
                    bundledAssetsDir = app.assetBootstrapManager.paths.rootDir,
                )
            },
            audioFocusCoordinator = app.audioFocusCoordinator,
            setMicActive = { active -> engineProvider().setMicActive(active) },
            recitationLog = RecitationLogEngineSink(engineProvider),
            modelDownload = models::download,
            playbackToResume = { playbackToResume(app.playerBridge) },
            isAudioPlaying = { app.playerBridge.uiState.value.let { it.isActivelyPlaying || it.isLoadingTrack } },
            analytics = { app.analyticsCoordinator.events }, // @ai
        )
        app.registerActivityLifecycleCallbacks(BackgroundWatcher(controller::handleAppBackgrounded))
        app.registerComponentCallbacks(MemoryWatcher(controller::handleMemoryPressure))
        CoroutineScope(SupervisorJob() + Dispatchers.Default).launch {
            app.repository.observeAppSettings().collect { settings ->
                controller.setHideText(settings.recitationHideText)
                controller.setCheckMistakesEnabled(settings.recitationCheckMistakes)
                controller.setMistakeHapticsEnabled(settings.recitationMistakeHaptics)
            }
        }
        return AppRecitation(controller, models)
    }

    private fun isOnline(context: Context): Boolean {
        val connectivity = context.getSystemService(ConnectivityManager::class.java) ?: return true
        val network = connectivity.activeNetwork ?: return false
        return connectivity.getNetworkCapabilities(network)
            ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
    }
}

/**
 * What plays the surah or adhkar again that the microphone pauses, or null when neither was playing.
 * Verse audio is stopped rather than paused and stays stopped (`sessionRunner.ts`).
 */
internal fun playbackToResume(player: PlayerBridge): (() -> Unit)? {
    val before = player.uiState.value
    val isResumable = before.activeChannel == FfiAudioChannel.MAIN || before.activeChannel == FfiAudioChannel.ADHKAR
    if (!isResumable || !(before.isActivelyPlaying || before.isLoadingTrack)) return null
    val trackId = before.currentTrack?.id
    return {
        val now = player.uiState.value
        if (now.status == PlaybackStatus.PAUSED && now.currentTrack?.id == trackId) {
            player.dispatch(AudioCommand.Play)
        }
    }
}

/** Calls [onBackgrounded] when the last screen of the app stops, but not when one is only made anew. */
internal class BackgroundWatcher(private val onBackgrounded: () -> Unit) : Application.ActivityLifecycleCallbacks {
    private val started = HashSet<Activity>()

    override fun onActivityStarted(activity: Activity) {
        started.add(activity)
    }

    override fun onActivityStopped(activity: Activity) {
        // This watcher may be made after the activity started, so it cannot rely on having seen it.
        started.remove(activity)
        if (started.isEmpty() && !activity.isChangingConfigurations) onBackgrounded()
    }

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit
    override fun onActivityResumed(activity: Activity) = Unit
    override fun onActivityPaused(activity: Activity) = Unit
    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
    override fun onActivityDestroyed(activity: Activity) = Unit
}

private class MemoryWatcher(private val onPressure: () -> Unit) : ComponentCallbacks2 {
    override fun onTrimMemory(level: Int) {
        // Merely leaving the screen (UI_HIDDEN) is not a shortage: the model goes by its own timer.
        @Suppress("DEPRECATION")
        val isShortage = level == ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL ||
            level >= ComponentCallbacks2.TRIM_MEMORY_BACKGROUND
        if (isShortage) onPressure()
    }

    @Deprecated("Deprecated in Java")
    override fun onLowMemory() = onPressure()

    override fun onConfigurationChanged(newConfig: Configuration) = Unit
}
