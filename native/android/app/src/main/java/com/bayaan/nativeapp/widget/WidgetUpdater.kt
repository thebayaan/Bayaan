package com.bayaan.nativeapp.widget

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.util.Log
import androidx.glance.appwidget.GlanceAppWidget
import androidx.lifecycle.ProcessLifecycleOwner
import androidx.lifecycle.lifecycleScope
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiTasbeehReconciliationReport
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.ffi.FfiWidgetCommandDrainPlan
import com.bayaan.core.ffi.FfiWidgetKind
import com.bayaan.core.ffi.FfiWidgetPendingEvent
import com.bayaan.core.ffi.FfiWidgetSnapshot
import com.bayaan.core.models.PlaybackStatus
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.media.BayaanAudioRuntime
import com.bayaan.nativeapp.widget.adhkar.AdhkarReceiver
import com.bayaan.nativeapp.widget.adhkar.AdhkarWidget
import com.bayaan.nativeapp.widget.ayahoftheday.AyahOfTheDayReceiver
import com.bayaan.nativeapp.widget.ayahoftheday.AyahOfTheDayWidget
import com.bayaan.nativeapp.widget.bayaannow.BayaanNowReceiver
import com.bayaan.nativeapp.widget.bayaannow.BayaanNowWidget
import com.bayaan.nativeapp.widget.bedtime.BedtimeConfigActivity
import com.bayaan.nativeapp.widget.bedtime.BedtimeReceiver
import com.bayaan.nativeapp.widget.bedtime.BedtimeWidget
import com.bayaan.nativeapp.widget.continuelistening.ContinueListeningReceiver
import com.bayaan.nativeapp.widget.continuelistening.ContinueListeningWidget
import com.bayaan.nativeapp.widget.continuereading.ContinueReadingReceiver
import com.bayaan.nativeapp.widget.continuereading.ContinueReadingWidget
import com.bayaan.nativeapp.widget.libraryshelf.LibraryShelfConfigActivity
import com.bayaan.nativeapp.widget.libraryshelf.LibraryShelfReceiver
import com.bayaan.nativeapp.widget.libraryshelf.LibraryShelfWidget
import com.bayaan.nativeapp.widget.pinnedreciter.PinnedReciterConfigActivity
import com.bayaan.nativeapp.widget.pinnedreciter.PinnedReciterReceiver
import com.bayaan.nativeapp.widget.pinnedreciter.PinnedReciterWidget
import com.bayaan.nativeapp.widget.quicksurah.QuickSurahConfigActivity
import com.bayaan.nativeapp.widget.quicksurah.QuickSurahReceiver
import com.bayaan.nativeapp.widget.quicksurah.QuickSurahWidget
import com.bayaan.nativeapp.widget.recentlyplayed.RecentlyPlayedReceiver
import com.bayaan.nativeapp.widget.recentlyplayed.RecentlyPlayedWidget
import com.bayaan.nativeapp.widget.spotlight.ReciterSpotlightReceiver
import com.bayaan.nativeapp.widget.spotlight.ReciterSpotlightWidget
import com.bayaan.nativeapp.widget.tasbeeh.TasbeehConfigActivity
import com.bayaan.nativeapp.widget.tasbeeh.TasbeehReceiver
import com.bayaan.nativeapp.widget.tasbeeh.TasbeehWidget
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.TimeZone
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Process-wide synchronization facade bridging Rust [BayaanEngine] with all 12 Android
 * Jetpack Glance AppWidgets, 5 configuration activities, Tasbeeh reconciliation, queued command
 * drains, and local wall-clock refresh alarms.
 */
object BayaanWidgetSyncManager {
    private const val OBSERVER_DEBOUNCE_MS = 1_500L
    private const val ARTWORK_RETRY_BACKOFF_MS = 10L * 60L * 1_000L

    private val backgroundScope = CoroutineScope(
        SupervisorJob() + Dispatchers.IO + CoroutineExceptionHandler { _, throwable ->
            Log.w("BayaanWidgetSync", "Unhandled background widget sync error", throwable)
        },
    )
    private val runtimeObserverRegistered = AtomicBoolean(false)
    private val pendingObserverKindsLock = Any()
    private val pendingObserverKinds = LinkedHashSet<FfiWidgetKind>()
    private var observerFlushJob: Job? = null
    private var lastAudioFingerprint: WidgetAudioFingerprint? = null

    private val artworkFailuresMs = ConcurrentHashMap<String, Long>()
    private val artworkInFlight = ConcurrentHashMap.newKeySet<String>()

    private data class WidgetAudioFingerprint(
        val trackId: String?,
        val status: PlaybackStatus,
        val rate: Float,
        val adhkarCategoryId: String?,
        val adhkarIndex: UInt?,
        val sleepActive: Boolean,
    )

    private val ARTWORK_WIDGET_KINDS: List<FfiWidgetKind> = listOf(
        FfiWidgetKind.CONTINUE_LISTENING,
        FfiWidgetKind.CONTINUE_READING,
        FfiWidgetKind.QUICK_SURAH,
        FfiWidgetKind.PINNED_RECITER,
        FfiWidgetKind.RECENTLY_PLAYED,
        FfiWidgetKind.BEDTIME,
        FfiWidgetKind.RECITER_SPOTLIGHT,
        FfiWidgetKind.BAYAAN_NOW,
    )

    /** All 12 canonical Android Jetpack Glance widget kinds (strict `origin/develop` parity; zero Khatmah). */
    val ALL_ANDROID_WIDGET_KINDS: List<FfiWidgetKind> = listOf(
        FfiWidgetKind.CONTINUE_LISTENING,
        FfiWidgetKind.CONTINUE_READING,
        FfiWidgetKind.QUICK_SURAH,
        FfiWidgetKind.PINNED_RECITER,
        FfiWidgetKind.AYAH_OF_THE_DAY,
        FfiWidgetKind.TASBEEH,
        FfiWidgetKind.RECENTLY_PLAYED,
        FfiWidgetKind.LIBRARY_SHELF,
        FfiWidgetKind.BEDTIME,
        FfiWidgetKind.RECITER_SPOTLIGHT,
        FfiWidgetKind.ADHKAR,
        FfiWidgetKind.BAYAAN_NOW,
    )

    /** All 12 Android Glance AppWidget receivers registered in `AndroidManifest.xml`. */
    val ALL_WIDGET_RECEIVERS: List<Class<*>> = listOf(
        ContinueListeningReceiver::class.java,
        ContinueReadingReceiver::class.java,
        QuickSurahReceiver::class.java,
        PinnedReciterReceiver::class.java,
        AyahOfTheDayReceiver::class.java,
        TasbeehReceiver::class.java,
        RecentlyPlayedReceiver::class.java,
        LibraryShelfReceiver::class.java,
        BedtimeReceiver::class.java,
        ReciterSpotlightReceiver::class.java,
        AdhkarReceiver::class.java,
        BayaanNowReceiver::class.java,
    )

    /** All 5 `APPWIDGET_CONFIGURE` activities matching `origin/develop`. */
    val ALL_CONFIG_ACTIVITIES: List<Class<*>> = listOf(
        QuickSurahConfigActivity::class.java,
        PinnedReciterConfigActivity::class.java,
        TasbeehConfigActivity::class.java,
        LibraryShelfConfigActivity::class.java,
        BedtimeConfigActivity::class.java,
    )

    /** Resolves the Jetpack Glance widget implementation for an Android [FfiWidgetKind]. */
    fun widgetForKind(kind: FfiWidgetKind): GlanceAppWidget? = when (kind) {
        FfiWidgetKind.CONTINUE_LISTENING -> ContinueListeningWidget()
        FfiWidgetKind.CONTINUE_READING -> ContinueReadingWidget()
        FfiWidgetKind.QUICK_SURAH -> QuickSurahWidget()
        FfiWidgetKind.PINNED_RECITER -> PinnedReciterWidget()
        FfiWidgetKind.AYAH_OF_THE_DAY -> AyahOfTheDayWidget()
        FfiWidgetKind.TASBEEH -> TasbeehWidget()
        FfiWidgetKind.RECENTLY_PLAYED -> RecentlyPlayedWidget()
        FfiWidgetKind.LIBRARY_SHELF -> LibraryShelfWidget()
        FfiWidgetKind.BEDTIME -> BedtimeWidget()
        FfiWidgetKind.RECITER_SPOTLIGHT -> ReciterSpotlightWidget()
        FfiWidgetKind.ADHKAR -> AdhkarWidget()
        FfiWidgetKind.BAYAAN_NOW -> BayaanNowWidget()
        // iOS-only Lock Screen accessory widgets have no Android Glance surface.
        FfiWidgetKind.LISTENING_ACCESSORY,
        FfiWidgetKind.VERSE_OF_THE_DAY_ACCESSORY,
        -> null
    }

    private fun isBlockingUpgradeStartup(context: Context): Boolean =
        (context.applicationContext as? BayaanApplication)?.isBlockingUpgradeStartup() == true

    /** Returns true when at least one of the 12 Bayaan Glance widgets is placed on the home screen. */
    fun hasAnyWidgets(context: Context): Boolean {
        val app = context.applicationContext
        val manager = AppWidgetManager.getInstance(app)
        return ALL_WIDGET_RECEIVERS.any { receiver ->
            manager.getAppWidgetIds(ComponentName(app, receiver)).isNotEmpty()
        }
    }

    /**
     * Rebuilds the complete widget snapshot bundle strictly via Rust `buildWidgetSnapshotWithOptions`,
     * expands reload cascades via Rust `widgetExpandReloadCascades`, pushes updated Glance states,
     * and re-arms midnight/context wall-clock alarms if corresponding widgets are placed.
     */
    suspend fun syncFromEngine(
        context: Context,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
        changedKinds: List<FfiWidgetKind> = emptyList(),
        reloadAll: Boolean = changedKinds.isEmpty(),
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
    ): FfiWidgetSnapshot? {
        val app = context.applicationContext
        if (isBlockingUpgradeStartup(app)) return null
        val snapshot = WidgetEngineGateway.refreshSnapshotFromEngine(
            context = app,
            engine = engine,
            nowMs = nowMs,
            tz = tz,
        )

        val targetKinds: List<FfiWidgetKind> = if (reloadAll || changedKinds.isEmpty()) {
            ALL_ANDROID_WIDGET_KINDS
        } else {
            val cascade = WidgetEngineGateway.expandReloadCascades(app, changedKinds, engine)
            cascade?.widgets?.filter { it in ALL_ANDROID_WIDGET_KINDS }?.distinct()
                ?: changedKinds.filter { it in ALL_ANDROID_WIDGET_KINDS }.distinct()
        }

        reloadWidgets(app, targetKinds)
        scheduleClocksIfNeeded(
            context = app,
            nowMs = nowMs,
            tz = tz,
            nextBoundaryMinutes = snapshot?.bundle?.situational?.bayaanNow?.nextBoundaryMinutes?.toInt(),
        )
        return snapshot
    }

    /** Pushes stored Glance inputs into every placed instance of the requested [kinds]. */
    suspend fun reloadWidgets(context: Context, kinds: List<FfiWidgetKind>) {
        val app = context.applicationContext
        for (kind in kinds) {
            if (kind == FfiWidgetKind.CONTINUE_LISTENING) {
                runCatching { ContinueListeningWidget.pushState(app) }
            } else {
                widgetForKind(kind)?.let { widget ->
                    runCatching { GlanceState.push(app, widget) }
                }
            }
        }
    }

    /**
     * Drains optimistic Tasbeeh widget taps/resets atomically into Rust `UserDb` via
     * `drainPendingWidgetTasbeehDetailed`, then refreshes `TASBEEH` and `BAYAAN_NOW`.
     */
    suspend fun drainPendingTasbeehIntoEngine(
        context: Context,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
    ): FfiTasbeehReconciliationReport? {
        val app = context.applicationContext
        if (isBlockingUpgradeStartup(app)) return null
        val report = WidgetEngineGateway.drainPendingTasbeehDetailed(
            context = app,
            engine = engine,
            nowMs = nowMs,
            tz = tz,
        ) ?: return null
        syncFromEngine(
            context = app,
            engine = engine,
            changedKinds = listOf(FfiWidgetKind.TASBEEH),
            reloadAll = false,
            nowMs = nowMs,
            tz = tz,
        )
        return report
    }

    /**
     * Drains any deferred widget playback commands via Rust `planWidgetCommandDrain` and executes
     * surviving fresh commands on the live native playback controller.
     */
    suspend fun drainPendingCommands(
        context: Context,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
        nowMs: Long = System.currentTimeMillis(),
    ): FfiWidgetCommandDrainPlan? {
        val app = context.applicationContext
        if (isBlockingUpgradeStartup(app)) return null
        val eng = engine ?: return null
        val rawQueue = WidgetStorage.takeQueue(app)
        if (rawQueue.isBlank() || rawQueue.trim() == "[]") return null

        val plan = WidgetEngineGateway.planCommandDrain(
            context = app,
            commandsJson = rawQueue,
            nowMs = nowMs,
            engine = eng,
        ) ?: return null

        val controller = BayaanAudioRuntime.controller
        val repository = BayaanAudioRuntime.repository
        if (controller != null) {
            for (cmd in plan.commands) {
                runCatching {
                    NativeBayaanWidgetCommandDispatcher.executeCommand(
                        context = app,
                        command = cmd,
                        controller = controller,
                        repository = repository,
                        engine = eng,
                    )
                }
            }
        }
        if (plan.handledThroughMs > 0L) {
            WidgetStorage.markCommandsHandled(app, plan.handledThroughMs)
        }
        if (plan.forceContinueListeningReload) {
            runCatching { ContinueListeningWidget.pushState(app) }
        }
        return plan
    }

    /** Drains widget analytics/completion events (e.g. Adhkar period completion) via Rust parser. */
    fun drainPendingEvents(
        context: Context,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ): List<FfiWidgetPendingEvent> {
        val app = context.applicationContext
        if (isBlockingUpgradeStartup(app)) return emptyList()
        val raw = WidgetStorage.takePendingEvents(app)
        if (raw.isBlank() || raw.trim() == "[]") return emptyList()
        return WidgetEngineGateway.parsePendingEvents(app, raw, engine)
    }

    /** Re-arms midnight & context boundary alarms whenever corresponding widgets are placed (zero SQLite/JNI). */
    fun scheduleClocksIfNeeded(
        context: Context,
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
        nextBoundaryMinutes: Int? = null,
    ) {
        val app = context.applicationContext
        if (isBlockingUpgradeStartup(app)) return
        ensureRuntimeObserverRegistered(app)
        if (MidnightReceiver.hasWidgets(app)) {
            runCatching { MidnightReceiver.schedule(app, nowMs, tz) }
        }
        if (ContextClockReceiver.hasWidgets(app)) {
            runCatching { ContextClockReceiver.schedule(app, nowMs, tz, nextBoundaryMinutes) }
        }
    }

    /** Non-blocking cold-boot clock scheduler keeping AppWidgetManager/AlarmManager IPC off the Main thread. */
    fun scheduleClocksIfNeededAsync(
        context: Context,
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
    ) {
        val app = context.applicationContext
        if (isBlockingUpgradeStartup(app)) return
        ensureRuntimeObserverRegistered(app)
        backgroundScope.launch {
            if (isBlockingUpgradeStartup(app)) return@launch
            scheduleClocksIfNeeded(app, nowMs, tz)
        }
    }

    /**
     * Subscribes once per process to Rust [FfiEngineEvent] push notifications (`AudioTransition`
     * and `UserDataChanged`) so playback transitions, sleep timer changes, favorites/playlists/
     * downloads/uploads, Tasbeeh counts, and reading progress refresh affected Glance widgets
     * automatically with a 1.5s debounce.
     */
    fun ensureRuntimeObserverRegistered(context: Context) {
        val app = context.applicationContext as? BayaanApplication ?: return
        if (app.isBlockingUpgradeStartup()) return
        if (!runtimeObserverRegistered.compareAndSet(false, true)) return
        backgroundScope.launch {
            runCatching {
                app.nativeEngine.engineEvents.collect { event ->
                    if (app.isBlockingUpgradeStartup()) return@collect
                    when (event) {
                        is FfiEngineEvent.AudioTransition -> {
                            val t = event.transition
                            val fp = WidgetAudioFingerprint(
                                trackId = t.playbackState.currentTrack?.id,
                                status = t.playbackState.status,
                                rate = t.playbackState.playbackRate,
                                adhkarCategoryId = t.adhkarSession?.categoryId,
                                adhkarIndex = t.adhkarSession?.currentIndex,
                                sleepActive = t.sleepTimer != null,
                            )
                            val prev = lastAudioFingerprint
                            if (fp != prev) {
                                lastAudioFingerprint = fp
                                val kinds = buildList {
                                    add(FfiWidgetKind.CONTINUE_LISTENING)
                                    if (prev == null || fp.sleepActive != prev.sleepActive) {
                                        add(FfiWidgetKind.BEDTIME)
                                    }
                                    if (fp.adhkarCategoryId != prev?.adhkarCategoryId || fp.adhkarIndex != prev?.adhkarIndex) {
                                        add(FfiWidgetKind.ADHKAR)
                                    }
                                }
                                scheduleDebouncedObserverSync(app, kinds)
                            }
                        }

                        is FfiEngineEvent.UserDataChanged -> {
                            val kinds = mapDomainsToWidgetKinds(event.domains)
                            if (kinds.isNotEmpty()) {
                                scheduleDebouncedObserverSync(app, kinds)
                            }
                        }

                        else -> Unit
                    }
                }
            }.onFailure {
                runtimeObserverRegistered.set(false)
            }
        }
    }

    internal fun mapDomainsToWidgetKinds(domains: List<FfiUserDataDomain>): List<FfiWidgetKind> {
        if (domains.isEmpty()) return emptyList()
        if (FfiUserDataDomain.SETTINGS in domains) return ALL_ANDROID_WIDGET_KINDS
        val kinds = LinkedHashSet<FfiWidgetKind>()
        for (domain in domains) {
            when (domain) {
                FfiUserDataDomain.RECENTLY_PLAYED -> {
                    kinds.add(FfiWidgetKind.CONTINUE_LISTENING)
                    kinds.add(FfiWidgetKind.RECENTLY_PLAYED)
                    kinds.add(FfiWidgetKind.PINNED_RECITER)
                    kinds.add(FfiWidgetKind.BAYAAN_NOW)
                }
                FfiUserDataDomain.PLAYLISTS,
                FfiUserDataDomain.LOVED_TRACKS,
                FfiUserDataDomain.DOWNLOADS,
                FfiUserDataDomain.UPLOADS,
                -> kinds.add(FfiWidgetKind.LIBRARY_SHELF)
                FfiUserDataDomain.ADHKAR -> {
                    kinds.add(FfiWidgetKind.TASBEEH)
                    kinds.add(FfiWidgetKind.ADHKAR)
                    kinds.add(FfiWidgetKind.BAYAAN_NOW)
                }
                FfiUserDataDomain.BOOKMARKS,
                FfiUserDataDomain.RECITATION_LOG,
                -> {
                    kinds.add(FfiWidgetKind.CONTINUE_READING)
                    kinds.add(FfiWidgetKind.BAYAAN_NOW)
                }
                FfiUserDataDomain.FAVORITE_RECITERS -> {
                    kinds.add(FfiWidgetKind.PINNED_RECITER)
                    kinds.add(FfiWidgetKind.RECITER_SPOTLIGHT)
                    kinds.add(FfiWidgetKind.QUICK_SURAH)
                }
                FfiUserDataDomain.SETTINGS -> kinds.addAll(ALL_ANDROID_WIDGET_KINDS)
                FfiUserDataDomain.HIGHLIGHTS,
                FfiUserDataDomain.NOTES,
                FfiUserDataDomain.SEARCH_HISTORY,
                FfiUserDataDomain.ANALYTICS,
                -> Unit
            }
        }
        return kinds.toList()
    }

    private fun scheduleDebouncedObserverSync(app: Context, kinds: List<FfiWidgetKind>) {
        if (isBlockingUpgradeStartup(app)) return
        synchronized(pendingObserverKindsLock) {
            pendingObserverKinds.addAll(kinds)
            observerFlushJob?.cancel()
            observerFlushJob = backgroundScope.launch {
                delay(OBSERVER_DEBOUNCE_MS)
                if (isBlockingUpgradeStartup(app)) {
                    synchronized(pendingObserverKindsLock) { pendingObserverKinds.clear() }
                    return@launch
                }
                val snapshotKinds = synchronized(pendingObserverKindsLock) {
                    pendingObserverKinds.toList().also { pendingObserverKinds.clear() }
                }
                if (snapshotKinds.isEmpty()) return@launch
                val engine = WidgetEngineLocator.engineOrNull(app)
                val reloadAll = snapshotKinds.size >= ALL_ANDROID_WIDGET_KINDS.size
                runCatching {
                    syncFromEngine(
                        context = app,
                        engine = engine,
                        changedKinds = if (reloadAll) emptyList() else snapshotKinds,
                        reloadAll = reloadAll,
                    )
                }
            }
        }
    }

    /**
     * Drains recorded `artworkRequests` off the main thread, downloading and caching any missing
     * surah cards and reciter portraits into `<filesDir>/widgets/artwork/`, pruning satisfied IDs,
     * and returning the number of newly cached files.
     */
    fun drainArtworkRequests(
        context: Context,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
        nowMs: Long = System.currentTimeMillis(),
        surahUrlProvider: ((Int) -> String?)? = null,
        reciterUrlProvider: ((String) -> String?)? = null,
    ): Int {
        val app = context.applicationContext
        if (isBlockingUpgradeStartup(app)) return 0
        val eng = engine ?: return 0
        val requests = WidgetEngineGateway.parseArtworkRequests(app, engine = eng) ?: return 0
        if (requests.surahIds.isEmpty() && requests.reciterIds.isEmpty()) return 0

        val (existingSurahs, existingReciters) = WidgetStorage.scanCachedArtwork(app)
        val cachedSurahSet = existingSurahs.map { it.toInt() }.toMutableSet()
        val cachedReciterSet = existingReciters.toMutableSet()
        var newlyCached = 0

        for (surahUShort in requests.surahIds) {
            val surahId = surahUShort.toInt()
            if (surahId in cachedSurahSet) continue
            val url = surahUrlProvider?.invoke(surahId)
                ?: runCatching { eng.carBuildSurahArtworkUrl(null, surahUShort) }.getOrNull()
                ?: continue
            val fileName = runCatching { eng.widgetSurahArtworkFilename(surahUShort) }
                .getOrDefault("surah-$surahId.jpg")
            if (cacheSingleArtwork(app, url, fileName, nowMs)) {
                cachedSurahSet.add(surahId)
                newlyCached++
            }
        }

        for (reciterId in requests.reciterIds) {
            if (reciterId in cachedReciterSet) continue
            val url = reciterUrlProvider?.invoke(reciterId)
                ?: runCatching { eng.getReciter(reciterId)?.imageUrl }.getOrNull()
                ?: continue
            val fileName = runCatching { eng.widgetReciterArtworkFilename(reciterId) }
                .getOrDefault("reciter-$reciterId.jpg")
            if (cacheSingleArtwork(app, url, fileName, nowMs)) {
                cachedReciterSet.add(reciterId)
                newlyCached++
            }
        }

        WidgetStorage.pruneSatisfiedArtworkRequests(
            context = app,
            cachedSurahs = cachedSurahSet,
            cachedReciters = cachedReciterSet,
        )
        return newlyCached
    }

    private fun cacheSingleArtwork(
        context: Context,
        url: String,
        fileName: String,
        nowMs: Long,
    ): Boolean {
        val failedAt = artworkFailuresMs[url]
        if (failedAt != null && nowMs - failedAt < ARTWORK_RETRY_BACKOFF_MS) return false
        if (!artworkInFlight.add(url)) return false
        return try {
            val ok = ArtworkStore.cache(context, url, fileName)
            if (ok) {
                artworkFailuresMs.remove(url)
            } else {
                artworkFailuresMs[url] = nowMs
            }
            ok
        } finally {
            artworkInFlight.remove(url)
        }
    }

    /**
     * Pushes Glance state for a single configured [widget] using structured process lifecycle
     * scoping (survives configuration Activity finish cleanly without creating leaked ad-hoc scopes).
     */
    fun pushWidgetAsync(context: Context, widget: GlanceAppWidget) {
        val app = context.applicationContext
        val scope = runCatching { ProcessLifecycleOwner.get().lifecycleScope }.getOrDefault(backgroundScope)
        scope.launch(Dispatchers.IO) {
            runCatching { GlanceState.push(app, widget) }
        }
    }

    /** Non-blocking foreground/startup sync: drains Tasbeeh + queued commands, refreshes all 12 widgets, and drains artwork requests. */
    fun syncAsync(
        context: Context,
        changedKinds: List<FfiWidgetKind> = emptyList(),
        drainPending: Boolean = true,
    ) {
        val app = context.applicationContext
        if (isBlockingUpgradeStartup(app)) return
        ensureRuntimeObserverRegistered(app)
        backgroundScope.launch {
            if (isBlockingUpgradeStartup(app)) return@launch
            val engine = WidgetEngineLocator.engineOrNull(app)
            if (drainPending && engine != null) {
                runCatching { drainPendingTasbeehIntoEngine(app, engine) }
                runCatching { drainPendingCommands(app, engine) }
            }
            runCatching {
                syncFromEngine(
                    context = app,
                    engine = engine,
                    changedKinds = changedKinds,
                    reloadAll = changedKinds.isEmpty(),
                )
            }
            if (engine != null) {
                val cachedCount = runCatching { drainArtworkRequests(app, engine) }.getOrDefault(0)
                if (cachedCount > 0) {
                    runCatching {
                        syncFromEngine(
                            context = app,
                            engine = engine,
                            changedKinds = ARTWORK_WIDGET_KINDS,
                            reloadAll = false,
                        )
                    }
                }
            }
        }
    }

    internal fun clearArtworkBackoffForTest() {
        artworkFailuresMs.clear()
        artworkInFlight.clear()
    }
}

/**
 * Concise app-wide entry point for refreshing placed Bayaan Glance widgets.
 */
object WidgetUpdater {
    fun updateAll(context: Context) {
        BayaanWidgetSyncManager.syncAsync(context.applicationContext)
    }

    fun updateKinds(context: Context, kinds: List<FfiWidgetKind>) {
        BayaanWidgetSyncManager.syncAsync(
            context = context.applicationContext,
            changedKinds = kinds,
            drainPending = false,
        )
    }

    suspend fun syncFromEngine(
        context: Context,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
        changedKinds: List<FfiWidgetKind> = emptyList(),
        reloadAll: Boolean = changedKinds.isEmpty(),
        nowMs: Long = System.currentTimeMillis(),
        tz: TimeZone = TimeZone.getDefault(),
    ): FfiWidgetSnapshot? = BayaanWidgetSyncManager.syncFromEngine(
        context = context,
        engine = engine,
        changedKinds = changedKinds,
        reloadAll = reloadAll,
        nowMs = nowMs,
        tz = tz,
    )

    fun hasWidgets(context: Context): Boolean = BayaanWidgetSyncManager.hasAnyWidgets(context)

    fun scheduleClocksIfNeeded(context: Context) {
        BayaanWidgetSyncManager.scheduleClocksIfNeededAsync(context)
    }
}
