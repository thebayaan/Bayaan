package com.bayaan.nativeapp.ui.settings

import android.content.Context
import android.util.Log
import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAppSettingsPatch
import com.bayaan.core.ffi.FfiAppSettingsSnapshot
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.models.AllahNameHighlightColor
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.ReadingThemeDef
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.ui.theme.PrimaryAccent
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import java.io.Closeable
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

enum class AppearanceMode(val label: String, val rustWireValue: String) {
    SYSTEM("System", "system"),
    LIGHT("Light", "light"),
    DARK("Dark", "dark");

    companion object {
        fun fromRaw(raw: String?): AppearanceMode? =
            when (raw?.trim()?.trim('"')?.trim()?.lowercase()) {
                "system" -> SYSTEM
                "light" -> LIGHT
                "dark" -> DARK
                else -> null
            }
    }
}

/** Canonical 4 `origin/develop` Allah-name highlight colors (`constants/mushafAllahHighlight.ts`). */
enum class AllahHighlight(
    val label: String,
    val hex: Long?,
    val ffiColor: AllahNameHighlightColor?,
) {
    OFF("Off", null, null),
    GOLD("Gold", 0xFFA86A00, AllahNameHighlightColor.GOLD),
    EMERALD("Emerald", 0xFF1E7E4E, AllahNameHighlightColor.EMERALD),
    BLUE("Blue", 0xFF2B6CB0, AllahNameHighlightColor.BLUE),
    ROSE("Rose", 0xFFC53060, AllahNameHighlightColor.ROSE);

    companion object {
        fun fromFfi(color: AllahNameHighlightColor?): AllahHighlight = when (color) {
            null -> OFF
            AllahNameHighlightColor.GOLD -> GOLD
            AllahNameHighlightColor.EMERALD -> EMERALD
            AllahNameHighlightColor.BLUE -> BLUE
            AllahNameHighlightColor.ROSE -> ROSE
        }
    }
}

enum class StreamingQuality(val label: String) {
    AUTO("Auto"),
    HIGH("High"),
    DATA_SAVER("Data saver"),
}

/**
 * Lightweight UI projection of a single Rust [ReadingThemeDef] returned by
 * `BayaanEngine.getReadingThemes()`. Never constructed from hardcoded Kotlin tables.
 */
@Immutable
data class ReadingThemeOption(
    val id: String,
    val label: String,
    val nameKey: String,
    val isDark: Boolean,
    val pairedThemeId: String,
    val background: Long,
    val backgroundSecondary: Long,
    val text: Long,
    val textSecondary: Long,
    val card: Long,
)

/**
 * Immutable Compose snapshot of persisted user settings backed strictly by Rust `UserDb`
 * (`FfiAppSettingsSnapshot` + `UserDb` preference keys).
 */
@Immutable
data class BayaanSettingsState(
    val language: LanguageCode = LanguageCode.EN,
    val languageChoice: AppLanguageChoice = AppLanguageChoice.SYSTEM,
    val appCompatLocaleSynced: Boolean = false,
    val readingThemeId: String = ReadingThemeSpec.DEFAULT_LIGHT_ID,
    val darkReadingThemeId: String = ReadingThemeSpec.DEFAULT_DARK_ID,
    val accent: String = PrimaryAccent.Default.id,
    val appearanceMode: AppearanceMode = AppearanceMode.SYSTEM,
    val fontScale: Float = 1.0f,
    val translationFontScale: Float = 1.0f,
    val transliterationFontScale: Float = 1.0f,
    val tajweed: Boolean = false,
    val rewayahHighlights: Boolean = true,
    val allahHighlight: AllahHighlight = AllahHighlight.OFF,
    /** Colour to use when the highlight is switched on again; never [AllahHighlight.OFF]. */
    val lastAllahHighlight: AllahHighlight = AllahHighlight.GOLD,
    val keepScreenOn: Boolean = false,
    val dualPage: Boolean = true,
    val mushafViewMode: String = VIEW_MODE_MUSHAF,
    val mushafScrollDirection: String = SCROLL_DIRECTION_HORIZONTAL,
    val mushafPageDesign: String = PAGE_DESIGN_BOOK,
    val mushafTextWeight: String = TEXT_WEIGHT_NORMAL,
    val showThemes: Boolean = false,
    val defaultSpeed: Float = 1.0f,
    val defaultReciterId: String? = null,
    val defaultRewayatId: String? = null,
    val askEveryTime: Boolean = true,
    /** `null` until the user picks a method, so playback asks for a reciter. */
    val defaultReciterSelection: String? = null,
    val gapless: Boolean = true,
    val autoAdvance: Boolean = true,
    val ambientEnabled: Boolean = false,
    val ambientVolume: Float = 0.35f,
    val streamingQuality: StreamingQuality = StreamingQuality.AUTO,
    val wifiOnlyDownloads: Boolean = false,
    val activeTranslations: List<String> = emptyList(),
    val activeTafaseer: List<String> = emptyList(),
    val wbwEnabled: Boolean = false,
    val hapticsEnabled: Boolean = true,
    val analyticsConsent: Boolean = true,
    val hasHydrated: Boolean = false,
    val tabletSidebarCollapsed: Boolean = false,
) {
    fun activeThemeId(isDark: Boolean): String = if (isDark) darkReadingThemeId else readingThemeId

    companion object {
        const val VIEW_MODE_MUSHAF = "mushaf"
        const val VIEW_MODE_LIST = "list"
        const val SCROLL_DIRECTION_HORIZONTAL = "horizontal"
        const val SCROLL_DIRECTION_VERTICAL = "vertical"
        const val PAGE_DESIGN_BOOK = "book"
        const val PAGE_DESIGN_FULLSCREEN = "fullscreen"
        const val TEXT_WEIGHT_NORMAL = "normal"
        const val TEXT_WEIGHT_MEDIUM = "medium"
        const val TEXT_WEIGHT_BOLD = "bold"
        const val RECITER_SELECTION_BROWSE_ALL = "browseAll"
        const val RECITER_SELECTION_USE_DEFAULT = "useDefault"
        const val RECITER_SELECTION_RANDOM = "randomReciter"
    }
}

/**
 * Thin Kotlin settings bridge over Rust `UserDb` (`BayaanEngine.getAppSettings` /
 * `updateAppSettings` / `getPreference` / `setPreference`) and [BayaanRepository].
 *
 * Concurrency & data-integrity guarantees:
 * - **Synchronous Phase 1 hydration** (when [eagerHydrate] is `true` and WAL `UserDb` is open)
 *   prevents frame-0 default flashes.
 * - **Pre-hydration transform replay**: if [update] is invoked before initial Rust hydration has
 *   completed, the transform is queued and applied on top of the persisted `UserDb` snapshot so
 *   persisted keys are never overwritten by defaults.
 * - **Single-consumer FIFO coalesced persistence**: rapid UI updates (e.g. Slider drags) advance
 *   a monotonic generation counter and coalesce in a single serialized consumer, guaranteeing
 *   latest-state-wins ordering and sparse diff-only writes.
 * - **Reactive `UserDataChanged(SETTINGS)` sync**: observes Rust `BayaanEngineObserver` push
 *   events so external [BayaanRepository.updateAppSettings] / Mushaf edits immediately reflect in
 *   [state] and `MainActivity`'s `BayaanTheme`.
 * - **Zero hardcoded theme tables**: all 14 reading themes hydrate strictly from Rust.
 */
class RustSettingsBridge(
    private val repository: BayaanRepository,
    private val engineProvider: () -> BayaanEngine?,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    parentScope: CoroutineScope? = null,
    eagerHydrate: Boolean = true,
) : Closeable {

    private sealed interface WriteRequest {
        data object HydrateAndFlush : WriteRequest
        data object PersistLatest : WriteRequest
        data object RefreshFromRust : WriteRequest
        data class SetLanguage(
            val language: LanguageCode,
            val choice: AppLanguageChoice?,
            val appCompatLocaleSynced: Boolean?,
            val requestGen: Long,
        ) : WriteRequest
        data class SetScriptAndRewayah(
            val script: MushafScript,
            val rewayah: RewayahId,
            val requestGen: Long,
            val onResult: ((Boolean) -> Unit)?,
        ) : WriteRequest
        data class SetDefaultReciter(val reciterId: String, val rewayatId: String?) : WriteRequest
        data class RefreshAndAwait(val deferred: CompletableDeferred<Unit>) : WriteRequest
        data class Barrier(val deferred: CompletableDeferred<Unit>) : WriteRequest
    }

    private data class PersistDiffResult(
        val persistedState: BayaanSettingsState?,
        val allSucceeded: Boolean,
    )

    private val bridgeJob = SupervisorJob(parentScope?.coroutineContext?.get(Job))
    private val bridgeScope = CoroutineScope(
        bridgeJob + ioDispatcher + kotlinx.coroutines.CoroutineExceptionHandler { _, _ -> },
    )
    private val writeChannel = Channel<WriteRequest>(Channel.UNLIMITED)

    private val stateLock = Any()
    private val pendingPreHydrationTransforms =
        mutableListOf<(BayaanSettingsState) -> BayaanSettingsState>()
    private var stateGeneration: Long = 0L
    private var lastPersistedGeneration: Long = 0L

    @Volatile
    private var hasHydratedFromRust: Boolean = false

    @Volatile
    private var lastKnownRustState: BayaanSettingsState? = null

    /** Owned exclusively by the single consumer coroutine processing [writeChannel]. */
    private var pendingExternalRefresh: Boolean = false

    private val _state: MutableStateFlow<BayaanSettingsState>
    val state: StateFlow<BayaanSettingsState>

    /** True once persisted settings (including analytics opt-out consent) have hydrated from Rust `UserDb`. */
    val isHydrated: Boolean get() = hasHydratedFromRust

    init {
        val initialFromRust = if (eagerHydrate) {
            runCatching { engineProvider()?.let { readSnapshot(it) } }
                .onFailure { err -> Log.w(TAG, "Eager Phase 1 settings hydration failed", err) }
                .getOrNull()
        } else {
            null
        }

        val initialState = if (initialFromRust != null) {
            hasHydratedFromRust = true
            lastKnownRustState = initialFromRust
            initialFromRust
        } else {
            initialStateFromPreferences(repository.observePreferences().value)
        }
        _state = MutableStateFlow(initialState)
        state = _state.asStateFlow()

        bridgeScope.launch(start = CoroutineStart.UNDISPATCHED) {
            for (request in writeChannel) {
                handleWriteRequest(request)
            }
        }

        bridgeScope.launch(start = CoroutineStart.UNDISPATCHED) {
            repository.engineEvents.collect { event ->
                if (event is FfiEngineEvent.UserDataChanged &&
                    FfiUserDataDomain.SETTINGS in event.domains
                ) {
                    writeChannel.trySend(WriteRequest.RefreshFromRust)
                }
            }
        }

        if (!hasHydratedFromRust) {
            writeChannel.trySend(WriteRequest.HydrateAndFlush)
        }
    }

    /** Returns the active live Rust [BayaanEngine], if available. */
    fun engineOrNull(): BayaanEngine? = runCatching { engineProvider() }.getOrNull()

    /** Hydrates the in-memory Compose state snapshot from Rust `UserDb` off the main thread. */
    suspend fun refreshFromRust() {
        val done = CompletableDeferred<Unit>()
        if (writeChannel.trySend(WriteRequest.RefreshAndAwait(done)).isSuccess) {
            done.await()
        }
    }

    /** Test/synchronization barrier waiting until all currently queued writes & refreshes complete. */
    internal suspend fun awaitPendingWrites() {
        val done = CompletableDeferred<Unit>()
        if (writeChannel.trySend(WriteRequest.Barrier(done)).isSuccess) {
            done.await()
        }
    }

    /**
     * Applies [transform] optimistically to Compose [state] and schedules serialized, latest-wins
     * sparse persistence to Rust `UserDb`. If invoked before initial hydration completes, the
     * transform is replayed onto the hydrated `UserDb` snapshot so persisted keys are never lost.
     */
    fun update(transform: (BayaanSettingsState) -> BayaanSettingsState) {
        val needsHydration = synchronized(stateLock) {
            stateGeneration += 1L
            val next = transform(_state.value)
            _state.value = next
            if (!hasHydratedFromRust) {
                pendingPreHydrationTransforms.add(transform)
                true
            } else {
                false
            }
        }
        writeChannel.trySend(
            if (needsHydration) WriteRequest.HydrateAndFlush else WriteRequest.PersistLatest,
        )
    }

    /** Persists a language choice to both Rust `UserDb` (`FfiAppSettingsPatch`) and [BayaanRepository]. */
    fun setLanguage(language: LanguageCode) {
        val requestGen = synchronized(stateLock) {
            stateGeneration += 1L
            _state.value = _state.value.copy(language = language)
            if (!hasHydratedFromRust) {
                pendingPreHydrationTransforms.add { it.copy(language = language) }
            }
            stateGeneration
        }
        writeChannel.trySend(
            WriteRequest.SetLanguage(
                language = language,
                choice = null,
                appCompatLocaleSynced = null,
                requestGen = requestGen,
            ),
        )
    }

    /**
     * Persists Android's 3-way language preference (`System` / `English` / `العربية`) to Rust
     * `UserDb` (`i18n.language_preference` + active `language` field).
     */
    fun setLanguageChoice(
        choice: AppLanguageChoice,
        resolvedLanguage: LanguageCode,
        appCompatLocaleSynced: Boolean? = null,
    ) {
        val requestGen = synchronized(stateLock) {
            stateGeneration += 1L
            _state.value = _state.value.copy(
                language = resolvedLanguage,
                languageChoice = choice,
                appCompatLocaleSynced = appCompatLocaleSynced ?: _state.value.appCompatLocaleSynced,
            )
            if (!hasHydratedFromRust) {
                pendingPreHydrationTransforms.add {
                    it.copy(
                        language = resolvedLanguage,
                        languageChoice = choice,
                        appCompatLocaleSynced = appCompatLocaleSynced ?: it.appCompatLocaleSynced,
                    )
                }
            }
            stateGeneration
        }
        writeChannel.trySend(
            WriteRequest.SetLanguage(
                language = resolvedLanguage,
                choice = choice,
                appCompatLocaleSynced = appCompatLocaleSynced,
                requestGen = requestGen,
            ),
        )
    }

    /**
     * Persists Mushaf script and Rewayah selection to Rust `UserDb` and [BayaanRepository].
     * The Tajweed setting is kept: Rust hides its colours outside Hafs. [onResult] receives whether
     * the write succeeded, on the bridge dispatcher.
     */
    fun setMushafScriptAndRewayah(
        script: MushafScript,
        rewayah: RewayahId,
        onResult: ((Boolean) -> Unit)? = null,
    ) {
        val normalized = normalizeScriptForRewayah(script, rewayah)
        val requestGen = synchronized(stateLock) {
            stateGeneration += 1L
            stateGeneration
        }
        writeChannel.trySend(
            WriteRequest.SetScriptAndRewayah(normalized, rewayah, requestGen, onResult),
        )
    }

    /** Persists default reciter choice to Rust `UserDb` and [BayaanRepository]. */
    fun setDefaultReciter(reciterId: String, rewayatId: String? = null) {
        synchronized(stateLock) {
            _state.value = _state.value.copy(
                defaultReciterId = reciterId,
                defaultRewayatId = rewayatId,
            )
        }
        writeChannel.trySend(WriteRequest.SetDefaultReciter(reciterId, rewayatId))
    }

    /** Persists analytics opt-out preference to Rust `UserDb` (`analyticsConsent` + `analyticsSetConsent`). */
    fun setAnalyticsConsent(enabled: Boolean) {
        update { it.copy(analyticsConsent = enabled) }
    }

    /** Persists `@Bayaan:hasRated = "true"` in Rust `UserDb` (zero SharedPreferences). */
    fun markHasRated() {
        bridgeScope.launch {
            runCatching {
                engineProvider()?.setPreference(KEY_HAS_RATED, "true", System.currentTimeMillis())
            }.onFailure { err ->
                Log.w(TAG, "Failed to persist $KEY_HAS_RATED", err)
            }
        }
    }

    /** Reads whether the user has already rated the app from Rust `UserDb`. */
    fun hasUserRated(): Boolean =
        runCatching { engineProvider()?.getPreference(KEY_HAS_RATED) == "true" }.getOrDefault(false)

    /**
     * Hydrates the canonical 14-theme [ReadingThemeCatalog] strictly from Rust
     * ([BayaanRepository.getReadingThemeCatalog] / `BayaanEngine.getReadingThemes()`).
     */
    fun readingThemeCatalog(): ReadingThemeCatalog {
        val fromRepo = repository.getReadingThemeCatalog()
        if (!fromRepo.isEmpty) return fromRepo
        val rustThemes = runCatching { engineProvider()?.getReadingThemes() }.getOrNull()
        return if (!rustThemes.isNullOrEmpty()) {
            ReadingThemeCatalog.fromFfi(rustThemes)
        } else {
            ReadingThemeCatalog.Empty
        }
    }

    /**
     * Hydrates the canonical 14 reading themes strictly from Rust
     * ([BayaanRepository.getReadingThemes] / `BayaanEngine.getReadingThemes()`).
     * Never falls back to hardcoded Kotlin theme tables.
     */
    fun readingThemes(): List<ReadingThemeOption> {
        val fromRepo = repository.getReadingThemes()
        if (fromRepo.isNotEmpty()) {
            return fromRepo.map { it.toOption() }
        }
        val rustThemes = runCatching { engineProvider()?.getReadingThemes() }.getOrNull().orEmpty()
        return rustThemes.map { it.toOption() }
    }

    /** Returns whether the `WhatsNew` modal should display for [currentVersion] (`origin/develop`). */
    fun shouldShowWhatsNew(currentVersion: String): Boolean =
        runCatching { engineProvider()?.whatsNewShouldShow(currentVersion) ?: false }.getOrDefault(false)

    /** Marks [version] seen in Rust `UserDb` so `WhatsNew` does not reappear. */
    fun markWhatsNewSeen(version: String) {
        bridgeScope.launch {
            runCatching { engineProvider()?.whatsNewMarkSeen(version) }
                .onFailure { err -> Log.w(TAG, "whatsNewMarkSeen failed for version=$version", err) }
        }
    }

    override fun close() {
        writeChannel.close()
        bridgeJob.cancel()
    }

    // ── Serialized Single-Consumer Pipeline ───────────────────────────────────

    private suspend fun handleWriteRequest(request: WriteRequest) {
        try {
            when (request) {
                WriteRequest.HydrateAndFlush -> hydrateAndFlushLocked()
                WriteRequest.PersistLatest -> persistLatestLocked()
                WriteRequest.RefreshFromRust -> refreshExternalLocked()
                is WriteRequest.SetLanguage -> applySetLanguageLocked(
                    request.language,
                    request.choice,
                    request.appCompatLocaleSynced,
                    request.requestGen,
                )
                is WriteRequest.SetScriptAndRewayah -> applySetScriptAndRewayahLocked(
                    request.script,
                    request.rewayah,
                    request.requestGen,
                    request.onResult,
                )
                is WriteRequest.SetDefaultReciter -> applySetDefaultReciterLocked(
                    request.reciterId,
                    request.rewayatId,
                )
                is WriteRequest.RefreshAndAwait -> {
                    try {
                        if (!hasHydratedFromRust) {
                            hydrateAndFlushLocked()
                        } else {
                            refreshFromRustForceLocked()
                        }
                    } finally {
                        request.deferred.complete(Unit)
                    }
                }
                is WriteRequest.Barrier -> request.deferred.complete(Unit)
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (err: Throwable) {
            Log.w(TAG, "Unhandled error processing settings request $request", err)
        }
    }

    private suspend fun hydrateAndFlushLocked() {
        if (hasHydratedFromRust) {
            persistLatestLocked()
            return
        }
        val engine = runCatching { engineProvider() }.getOrNull() ?: return
        val base = runCatching { readSnapshot(engine) }
            .onFailure { err -> Log.w(TAG, "Failed to read settings snapshot from Rust UserDb", err) }
            .getOrNull() ?: return

        val (merged, gen, hadPending) = synchronized(stateLock) {
            val drained = pendingPreHydrationTransforms.toList()
            pendingPreHydrationTransforms.clear()
            var current = base
            for (transform in drained) {
                current = transform(current)
            }
            hasHydratedFromRust = true
            lastKnownRustState = base
            _state.value = current
            Triple(current, stateGeneration, drained.isNotEmpty())
        }

        if (hadPending) {
            val result = persistDiffLocked(engine = engine, baseline = base, next = merged)
            synchronized(stateLock) {
                result.persistedState?.let { lastKnownRustState = it }
                if (result.allSucceeded) {
                    lastPersistedGeneration = maxOf(lastPersistedGeneration, gen)
                }
            }
        } else {
            synchronized(stateLock) {
                lastPersistedGeneration = maxOf(lastPersistedGeneration, gen)
            }
        }

        if (pendingExternalRefresh) {
            pendingExternalRefresh = false
            refreshExternalLocked()
        }
    }

    private suspend fun persistLatestLocked() {
        val engine = runCatching { engineProvider() }.getOrNull()
        if (!hasHydratedFromRust && engine != null) {
            hydrateAndFlushLocked()
            return
        }

        val (snapshot, gen, baseline) = synchronized(stateLock) {
            if (stateGeneration <= lastPersistedGeneration) {
                return
            }
            Triple(_state.value, stateGeneration, lastKnownRustState)
        }

        val result = persistDiffLocked(engine = engine, baseline = baseline, next = snapshot)

        synchronized(stateLock) {
            if (engine != null) {
                result.persistedState?.let { lastKnownRustState = it }
            }
            if (result.allSucceeded) {
                lastPersistedGeneration = maxOf(lastPersistedGeneration, gen)
            }
        }

        if (pendingExternalRefresh) {
            pendingExternalRefresh = false
            refreshExternalLocked()
        }
    }

    private suspend fun refreshExternalLocked() {
        val engine = runCatching { engineProvider() }.getOrNull() ?: return
        val hasPendingLocal = synchronized(stateLock) {
            !hasHydratedFromRust || stateGeneration > lastPersistedGeneration
        }
        if (hasPendingLocal) {
            pendingExternalRefresh = true
            return
        }
        val fresh = runCatching { readSnapshot(engine) }
            .onFailure { err -> Log.w(TAG, "Failed to refresh settings from Rust UserDb", err) }
            .getOrNull()
            ?.let { rememberAllahColourTurnedOffElsewhere(engine, it) }
            ?: return

        synchronized(stateLock) {
            if (stateGeneration == lastPersistedGeneration) {
                lastKnownRustState = fresh
                _state.value = fresh
            } else {
                pendingExternalRefresh = true
            }
        }
    }

    private suspend fun refreshFromRustForceLocked() {
        val engine = runCatching { engineProvider() }.getOrNull() ?: return
        if (synchronized(stateLock) { stateGeneration > lastPersistedGeneration }) {
            persistLatestLocked()
        }
        val fresh = runCatching { readSnapshot(engine) }
            .onFailure { err -> Log.w(TAG, "refreshFromRust failed", err) }
            .getOrNull()
            ?.let { rememberAllahColourTurnedOffElsewhere(engine, it) }
            ?: return
        synchronized(stateLock) {
            hasHydratedFromRust = true
            lastKnownRustState = fresh
            if (stateGeneration == lastPersistedGeneration) {
                _state.value = fresh
            }
        }
    }

    /** Rust drops the Allah highlight colour once it is off, so keep the one the reader just hid. */
    private fun rememberAllahColourTurnedOffElsewhere(
        engine: BayaanEngine,
        fresh: BayaanSettingsState,
    ): BayaanSettingsState {
        val hidden = lastKnownRustState?.allahHighlight ?: return fresh
        if (fresh.allahHighlight != AllahHighlight.OFF ||
            hidden == AllahHighlight.OFF ||
            hidden == fresh.lastAllahHighlight
        ) {
            return fresh
        }
        runCatching {
            engine.setPreference(KEY_ALLAH_HIGHLIGHT_COLOR, hidden.name.lowercase(), System.currentTimeMillis())
        }.onFailure { err -> Log.w(TAG, "Failed to persist preference '$KEY_ALLAH_HIGHLIGHT_COLOR'", err) }
        return fresh.copy(lastAllahHighlight = hidden)
    }

    private suspend fun applySetLanguageLocked(
        language: LanguageCode,
        choice: AppLanguageChoice?,
        appCompatLocaleSynced: Boolean?,
        requestGen: Long,
    ) {
        if (!hasHydratedFromRust) {
            hydrateAndFlushLocked()
        }
        val engine = runCatching { engineProvider() }.getOrNull()
        try {
            engine?.setLanguage(language.toFfi())
            val now = System.currentTimeMillis()
            if (choice != null && engine != null) {
                engine.setPreference(
                    KEY_LANGUAGE_PREFERENCE,
                    choice.storageValue,
                    now,
                )
            }
            if (appCompatLocaleSynced != null && engine != null) {
                engine.setPreference(
                    KEY_APPCOMPAT_LOCALE_SYNCED,
                    appCompatLocaleSynced.toString(),
                    now,
                )
            }
            repository.updateAppSettings(
                appSettingsPatch(language = language.toFfi()),
            )
            synchronized(stateLock) {
                lastKnownRustState = lastKnownRustState?.copy(
                    language = language,
                    languageChoice = choice ?: lastKnownRustState?.languageChoice ?: AppLanguageChoice.SYSTEM,
                    appCompatLocaleSynced = appCompatLocaleSynced
                        ?: lastKnownRustState?.appCompatLocaleSynced
                        ?: false,
                )
                if (hasHydratedFromRust && lastPersistedGeneration == requestGen - 1L) {
                    lastPersistedGeneration = requestGen
                }
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (err: Throwable) {
            Log.w(TAG, "Failed to persist language=$language choice=$choice", err)
        }

        if (pendingExternalRefresh) {
            pendingExternalRefresh = false
            refreshExternalLocked()
        }
    }

    private suspend fun applySetScriptAndRewayahLocked(
        script: MushafScript,
        rewayah: RewayahId,
        requestGen: Long,
        onResult: ((Boolean) -> Unit)?,
    ) {
        if (!hasHydratedFromRust) {
            hydrateAndFlushLocked()
        }
        val succeeded = try {
            repository.updateAppSettings(
                appSettingsPatch(
                    mushafScript = script.toFfi(),
                    rewayah = rewayah.toFfi(),
                ),
            )
            true
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (err: Throwable) {
            Log.w(TAG, "Failed to persist script=$script rewayah=$rewayah", err)
            false
        }
        // Also after a failure: this request changes no local state, so nothing is left to persist
        // and external changes must not stay held back.
        synchronized(stateLock) {
            if (hasHydratedFromRust && lastPersistedGeneration == requestGen - 1L) {
                lastPersistedGeneration = requestGen
            }
        }
        onResult?.invoke(succeeded)

        if (pendingExternalRefresh) {
            pendingExternalRefresh = false
            refreshExternalLocked()
        }
    }

    private suspend fun applySetDefaultReciterLocked(
        reciterId: String,
        rewayatId: String?,
    ) {
        try {
            repository.updateAppSettings(
                appSettingsPatch(
                    setDefaultReciter = true,
                    defaultReciterId = reciterId,
                    defaultRewayatId = rewayatId,
                ),
            )
            synchronized(stateLock) {
                lastKnownRustState = lastKnownRustState?.copy(
                    defaultReciterId = reciterId,
                    defaultRewayatId = rewayatId,
                )
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (err: Throwable) {
            Log.w(TAG, "Failed to persist default reciter=$reciterId", err)
        }
    }

    private fun readSnapshot(engine: BayaanEngine): BayaanSettingsState {
        val snap: FfiAppSettingsSnapshot = engine.getAppSettings()
        val storedAppearance = AppearanceMode.fromRaw(engine.getPreference(KEY_APPEARANCE_MODE))
            ?: AppearanceMode.fromRaw(snap.appearanceMode)
            ?: AppearanceMode.SYSTEM
        val storedLangChoice = AppLanguageChoice.fromStorage(engine.getPreference(KEY_LANGUAGE_PREFERENCE))
        val storedAppCompatSynced = parseMigratedBool(engine.getPreference(KEY_APPCOMPAT_LOCALE_SYNCED)) ?: false
        val activeAllahHighlight = AllahHighlight.fromFfi(snap.allahNameHighlightColor)
        val resolvedAccent = cleanPrefString(engine.getPreference(KEY_ACCENT))
            ?: cleanPrefString(engine.getPreference(KEY_LEGACY_ACCENT))
            ?: PrimaryAccent.Default.id
        return BayaanSettingsState(
            language = snap.language.toAppLanguage(),
            languageChoice = storedLangChoice,
            appCompatLocaleSynced = storedAppCompatSynced,
            readingThemeId = snap.readingThemeId.ifBlank { ReadingThemeSpec.DEFAULT_LIGHT_ID },
            darkReadingThemeId = snap.darkReadingThemeId.ifBlank { ReadingThemeSpec.DEFAULT_DARK_ID },
            accent = resolvedAccent,
            appearanceMode = storedAppearance,
            fontScale = snap.arabicFontScale.coerceIn(0.75f, 1.80f),
            translationFontScale = snap.translationFontScale.coerceIn(0.55f, 2.60f),
            transliterationFontScale = cleanPrefString(engine.getPreference(KEY_TRANSLITERATION_FONT_SCALE))
                ?.toFloatOrNull()
                ?.coerceIn(0.55f, 2.60f)
                ?: cleanPrefString(engine.getPreference(KEY_LEGACY_TRANSLITERATION_FONT_LEVEL))
                    ?.toIntOrNull()
                    ?.let { translationLevelToScale(it).coerceIn(0.55f, 2.60f) }
                ?: 1.0f,
            tajweed = snap.tajweedEnabled,
            rewayahHighlights = snap.rewayahHighlightsEnabled,
            allahHighlight = activeAllahHighlight,
            lastAllahHighlight = activeAllahHighlight.takeIf { it != AllahHighlight.OFF }
                ?: allahColorOrNull(engine.getPreference(KEY_ALLAH_HIGHLIGHT_COLOR))
                ?: allahColorOrNull(engine.getPreference(KEY_LEGACY_ALLAH_HIGHLIGHT_COLOR))
                ?: AllahHighlight.GOLD,
            keepScreenOn = snap.keepScreenAwake,
            dualPage = parseMigratedBool(engine.getPreference(KEY_DUAL_PAGE)) ?: true,
            mushafViewMode = snap.viewMode.ifBlank { BayaanSettingsState.VIEW_MODE_MUSHAF },
            mushafScrollDirection = snap.scrollDirection.ifBlank { BayaanSettingsState.SCROLL_DIRECTION_HORIZONTAL },
            mushafPageDesign = snap.pageDesign.ifBlank { BayaanSettingsState.PAGE_DESIGN_BOOK },
            mushafTextWeight = snap.arabicTextWeight.ifBlank { BayaanSettingsState.TEXT_WEIGHT_NORMAL },
            showThemes = snap.showThemes,
            defaultSpeed = snap.playbackSpeed.coerceIn(0.5f, 2.0f),
            defaultReciterId = snap.defaultReciterId?.takeIf { it.isNotBlank() },
            defaultRewayatId = snap.defaultRewayatId?.takeIf { it.isNotBlank() },
            askEveryTime = parseMigratedBool(engine.getPreference(KEY_ASK_EVERY_TIME)) ?: true,
            defaultReciterSelection = cleanPrefString(engine.getPreference(KEY_DEFAULT_RECITER_SELECTION)),
            gapless = parseMigratedBool(engine.getPreference(KEY_GAPLESS)) ?: true,
            autoAdvance = parseMigratedBool(engine.getPreference(KEY_AUTO_ADVANCE)) ?: true,
            ambientEnabled = parseMigratedBool(engine.getPreference(KEY_AMBIENT_ENABLED)) ?: false,
            ambientVolume = cleanPrefString(engine.getPreference(KEY_AMBIENT_VOLUME))
                ?.toFloatOrNull()
                ?.coerceIn(0f, 1f)
                ?: 0.35f,
            streamingQuality = enumOr(cleanPrefString(engine.getPreference(KEY_STREAMING_QUALITY)), StreamingQuality.AUTO),
            wifiOnlyDownloads = parseMigratedBool(engine.getPreference(KEY_WIFI_ONLY_DOWNLOADS)) ?: false,
            activeTranslations = snap.activeTranslationIds,
            activeTafaseer = listOfNotNull(snap.activeTafseerId?.takeIf { it.isNotBlank() }),
            wbwEnabled = snap.showWbw,
            hapticsEnabled = snap.hapticsEnabled,
            analyticsConsent = snap.analyticsConsent,
            hasHydrated = true,
            tabletSidebarCollapsed = parseMigratedBool(engine.getPreference(KEY_TABLET_SIDEBAR_COLLAPSED)) ?: false,
        )
    }

    /**
     * Writes strictly the fields that changed relative to [baseline] (sparse `FfiAppSettingsPatch`
     * via [BayaanRepository.updateAppSettings] plus changed Android preference keys via
     * `BayaanEngine.setPreference`).
     */
    private suspend fun persistDiffLocked(
        engine: BayaanEngine?,
        baseline: BayaanSettingsState?,
        next: BayaanSettingsState,
    ): PersistDiffResult {
        var persisted: BayaanSettingsState? = baseline
        var allSucceeded = true

        val languageChanged = baseline == null || next.language != baseline.language
        val lightThemeChanged = baseline == null || next.readingThemeId != baseline.readingThemeId
        val darkThemeChanged = baseline == null || next.darkReadingThemeId != baseline.darkReadingThemeId
        val appearanceChanged = baseline == null || next.appearanceMode != baseline.appearanceMode
        val tajweedChanged = baseline == null || next.tajweed != baseline.tajweed
        val rewayahHighlightsChanged = baseline == null || next.rewayahHighlights != baseline.rewayahHighlights
        val allahHighlightChanged = baseline == null || next.allahHighlight != baseline.allahHighlight
        val keepScreenChanged = baseline == null || next.keepScreenOn != baseline.keepScreenOn
        val fontScaleChanged = baseline == null || next.fontScale != baseline.fontScale
        val translationScaleChanged = baseline == null || next.translationFontScale != baseline.translationFontScale
        val viewModeChanged = baseline == null || next.mushafViewMode != baseline.mushafViewMode
        val scrollDirChanged = baseline == null || next.mushafScrollDirection != baseline.mushafScrollDirection
        val pageDesignChanged = baseline == null || next.mushafPageDesign != baseline.mushafPageDesign
        val textWeightChanged = baseline == null || next.mushafTextWeight != baseline.mushafTextWeight
        val showThemesChanged = baseline == null || next.showThemes != baseline.showThemes
        val showWbwChanged = baseline == null || next.wbwEnabled != baseline.wbwEnabled
        val translationsChanged = baseline == null || next.activeTranslations != baseline.activeTranslations
        val tafaseerChanged = baseline == null || next.activeTafaseer != baseline.activeTafaseer
        val speedChanged = baseline == null || next.defaultSpeed != baseline.defaultSpeed
        val hapticsChanged = baseline == null || next.hapticsEnabled != baseline.hapticsEnabled
        val analyticsChanged = baseline == null || next.analyticsConsent != baseline.analyticsConsent

        val hasRustSettingsPatch = languageChanged ||
            lightThemeChanged ||
            darkThemeChanged ||
            appearanceChanged ||
            tajweedChanged ||
            rewayahHighlightsChanged ||
            allahHighlightChanged ||
            keepScreenChanged ||
            fontScaleChanged ||
            translationScaleChanged ||
            viewModeChanged ||
            scrollDirChanged ||
            pageDesignChanged ||
            textWeightChanged ||
            showThemesChanged ||
            showWbwChanged ||
            translationsChanged ||
            tafaseerChanged ||
            speedChanged ||
            hapticsChanged ||
            analyticsChanged

        if (hasRustSettingsPatch) {
            val patch = FfiAppSettingsPatch(
                language = next.language.toFfi().takeIf { languageChanged },
                readingThemeId = next.readingThemeId.takeIf { lightThemeChanged },
                darkReadingThemeId = next.darkReadingThemeId.takeIf { darkThemeChanged },
                mushafScript = null,
                rewayah = null,
                tajweedEnabled = next.tajweed.takeIf { tajweedChanged },
                rewayahHighlightsEnabled = next.rewayahHighlights.takeIf { rewayahHighlightsChanged },
                setAllahNameHighlight = allahHighlightChanged,
                allahNameHighlightColor = if (allahHighlightChanged) next.allahHighlight.ffiColor else null,
                keepScreenAwake = next.keepScreenOn.takeIf { keepScreenChanged },
                arabicFontScale = next.fontScale.takeIf { fontScaleChanged },
                translationFontScale = next.translationFontScale.takeIf { translationScaleChanged },
                activeTranslationIds = next.activeTranslations.takeIf { translationsChanged },
                setActiveTafseer = tafaseerChanged,
                activeTafseerId = if (tafaseerChanged) next.activeTafaseer.firstOrNull() else null,
                setDefaultReciter = false,
                defaultReciterId = null,
                defaultRewayatId = null,
                playbackSpeed = next.defaultSpeed.takeIf { speedChanged },
                recitationHideText = null,
                hapticsEnabled = next.hapticsEnabled.takeIf { hapticsChanged },
                analyticsConsent = next.analyticsConsent.takeIf { analyticsChanged },
                recitationCheckMistakes = null,
                recitationMistakeHaptics = null,
                appearanceMode = next.appearanceMode.rustWireValue.takeIf { appearanceChanged },
                pageDesign = next.mushafPageDesign.takeIf { pageDesignChanged },
                arabicTextWeight = next.mushafTextWeight.takeIf { textWeightChanged },
                showThemes = next.showThemes.takeIf { showThemesChanged },
                showWbw = next.wbwEnabled.takeIf { showWbwChanged },
                viewMode = next.mushafViewMode.takeIf { viewModeChanged },
                scrollDirection = next.mushafScrollDirection.takeIf { scrollDirChanged },
                lastScreenWasMushaf = null,
            )
            try {
                repository.updateAppSettings(patch)
                if (analyticsChanged && engine != null) {
                    runCatching { engine.analyticsSetConsent(next.analyticsConsent) }
                }
                persisted = persisted?.copy(
                    language = next.language,
                    readingThemeId = next.readingThemeId,
                    darkReadingThemeId = next.darkReadingThemeId,
                    appearanceMode = next.appearanceMode,
                    tajweed = next.tajweed,
                    rewayahHighlights = next.rewayahHighlights,
                    allahHighlight = next.allahHighlight,
                    keepScreenOn = next.keepScreenOn,
                    fontScale = next.fontScale,
                    translationFontScale = next.translationFontScale,
                    mushafViewMode = next.mushafViewMode,
                    mushafScrollDirection = next.mushafScrollDirection,
                    mushafPageDesign = next.mushafPageDesign,
                    mushafTextWeight = next.mushafTextWeight,
                    showThemes = next.showThemes,
                    wbwEnabled = next.wbwEnabled,
                    activeTranslations = next.activeTranslations,
                    activeTafaseer = next.activeTafaseer,
                    defaultSpeed = next.defaultSpeed,
                    hapticsEnabled = next.hapticsEnabled,
                    analyticsConsent = next.analyticsConsent,
                )
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (err: Throwable) {
                allSucceeded = false
                Log.w(TAG, "Failed to persist sparse FfiAppSettingsPatch to Rust UserDb", err)
            }
        }

        if (engine != null) {
            val now = System.currentTimeMillis()
            fun writePrefIfChanged(
                changed: Boolean,
                key: String,
                value: String,
                applyPersisted: (BayaanSettingsState) -> BayaanSettingsState,
            ) {
                if (!changed) return
                try {
                    engine.setPreference(key, value, now)
                    persisted = persisted?.let(applyPersisted)
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (err: Throwable) {
                    allSucceeded = false
                    Log.w(TAG, "Failed to persist preference '$key'", err)
                }
            }
            writePrefIfChanged(baseline == null || next.accent != baseline.accent, KEY_ACCENT, next.accent) {
                it.copy(accent = next.accent)
            }
            writePrefIfChanged(baseline == null || next.appearanceMode != baseline.appearanceMode, KEY_APPEARANCE_MODE, next.appearanceMode.name) {
                it.copy(appearanceMode = next.appearanceMode)
            }
            writePrefIfChanged(baseline == null || next.languageChoice != baseline.languageChoice, KEY_LANGUAGE_PREFERENCE, next.languageChoice.storageValue) {
                it.copy(languageChoice = next.languageChoice)
            }
            writePrefIfChanged(baseline == null || next.dualPage != baseline.dualPage, KEY_DUAL_PAGE, next.dualPage.toString()) {
                it.copy(dualPage = next.dualPage)
            }
            writePrefIfChanged(baseline == null || next.askEveryTime != baseline.askEveryTime, KEY_ASK_EVERY_TIME, next.askEveryTime.toString()) {
                it.copy(askEveryTime = next.askEveryTime)
            }
            next.defaultReciterSelection?.let { selection ->
                writePrefIfChanged(baseline == null || selection != baseline.defaultReciterSelection, KEY_DEFAULT_RECITER_SELECTION, selection) {
                    it.copy(defaultReciterSelection = selection)
                }
            }
            writePrefIfChanged(baseline == null || next.gapless != baseline.gapless, KEY_GAPLESS, next.gapless.toString()) {
                it.copy(gapless = next.gapless)
            }
            writePrefIfChanged(baseline == null || next.autoAdvance != baseline.autoAdvance, KEY_AUTO_ADVANCE, next.autoAdvance.toString()) {
                it.copy(autoAdvance = next.autoAdvance)
            }
            writePrefIfChanged(baseline == null || next.ambientEnabled != baseline.ambientEnabled, KEY_AMBIENT_ENABLED, next.ambientEnabled.toString()) {
                it.copy(ambientEnabled = next.ambientEnabled)
            }
            writePrefIfChanged(baseline == null || next.ambientVolume != baseline.ambientVolume, KEY_AMBIENT_VOLUME, next.ambientVolume.toString()) {
                it.copy(ambientVolume = next.ambientVolume)
            }
            writePrefIfChanged(baseline == null || next.streamingQuality != baseline.streamingQuality, KEY_STREAMING_QUALITY, next.streamingQuality.name) {
                it.copy(streamingQuality = next.streamingQuality)
            }
            writePrefIfChanged(baseline == null || next.wifiOnlyDownloads != baseline.wifiOnlyDownloads, KEY_WIFI_ONLY_DOWNLOADS, next.wifiOnlyDownloads.toString()) {
                it.copy(wifiOnlyDownloads = next.wifiOnlyDownloads)
            }
            // Also written when the highlight itself changes: Rust drops the colour once it is off.
            writePrefIfChanged(allahHighlightChanged || next.lastAllahHighlight != baseline?.lastAllahHighlight, KEY_ALLAH_HIGHLIGHT_COLOR, next.lastAllahHighlight.name.lowercase()) {
                it.copy(lastAllahHighlight = next.lastAllahHighlight)
            }
            writePrefIfChanged(baseline == null || next.tabletSidebarCollapsed != baseline.tabletSidebarCollapsed, KEY_TABLET_SIDEBAR_COLLAPSED, next.tabletSidebarCollapsed.toString()) {
                it.copy(tabletSidebarCollapsed = next.tabletSidebarCollapsed)
            }
            writePrefIfChanged(baseline == null || next.transliterationFontScale != baseline.transliterationFontScale, KEY_TRANSLITERATION_FONT_SCALE, next.transliterationFontScale.toString()) {
                it.copy(transliterationFontScale = next.transliterationFontScale)
            }
        }

        return PersistDiffResult(
            persistedState = persisted ?: next.takeIf { allSucceeded && engine != null },
            allSucceeded = allSucceeded,
        )
    }

    companion object {
        private const val TAG = "RustSettingsBridge"

        internal const val KEY_ACCENT = "android.ui.accent"
        internal const val KEY_LEGACY_ACCENT = "ui.accentColor"
        internal const val KEY_APPEARANCE_MODE = "android.ui.appearance_mode"
        internal const val KEY_DUAL_PAGE = "android.mushaf.dual_page"
        internal const val KEY_TRANSLITERATION_FONT_SCALE = "android.mushaf.transliteration_font_scale"
        internal const val KEY_LEGACY_TRANSLITERATION_FONT_LEVEL = "ui.mushafTransliterationFontSize"
        internal const val KEY_GAPLESS = "android.audio.gapless"
        internal const val KEY_AUTO_ADVANCE = "android.audio.auto_advance"
        internal const val KEY_AMBIENT_ENABLED = "android.audio.ambient_enabled"
        internal const val KEY_AMBIENT_VOLUME = "android.audio.ambient_volume"
        internal const val KEY_STREAMING_QUALITY = "android.audio.streaming_quality"
        internal const val KEY_WIFI_ONLY_DOWNLOADS = "android.downloads.wifi_only"
        internal const val KEY_ALLAH_HIGHLIGHT_COLOR = "android.mushaf.allah_highlight_color"
        internal const val KEY_LEGACY_ALLAH_HIGHLIGHT_COLOR = "mushaf.allahNameHighlightColor"
        internal const val KEY_TABLET_SIDEBAR_COLLAPSED = "tablet-sidebar.collapsed"

        /** Canonical RN v2 / Rust M10 keys preserved verbatim across upgrades. */
        const val KEY_LANGUAGE_PREFERENCE = "i18n.language_preference"
        internal const val KEY_APPCOMPAT_LOCALE_SYNCED = "i18n.appcompat_locale_synced"
        const val KEY_ASK_EVERY_TIME = "settings.askEveryTime"
        const val KEY_DEFAULT_RECITER_SELECTION = "settings.defaultReciterSelection"
        const val KEY_HAS_RATED = "@Bayaan:hasRated"

        /**
         * `origin/develop` Hafs-only IndoPak rule (`ANDROID_SPEC.md` §4.1):
         * `dk_indopak` is strictly Hafs-only; non-Hafs Rewayat fall back to Madani 1421H.
         */
        fun normalizeScriptForRewayah(script: MushafScript, rewayah: RewayahId): MushafScript =
            if (rewayah != RewayahId.HAFS && script == MushafScript.INDO_PAK) {
                MushafScript.MADANI_1421
            } else {
                script
            }

        /**
         * Returns the process-wide [BayaanApplication.settingsBridge] when hosted inside
         * [BayaanApplication], or creates a caller-managed bridge for isolated Compose tests.
         */
        fun forContext(context: Context, repository: BayaanRepository): RustSettingsBridge {
            val app = context.applicationContext as? BayaanApplication
            if (app != null) {
                return app.settingsBridge
            }
            return RustSettingsBridge(
                repository = repository,
                engineProvider = { null },
            )
        }

        private fun cleanPrefString(raw: String?): String? =
            raw?.trim()?.trim('"')?.trim()?.takeIf { it.isNotBlank() }

        private fun allahColorOrNull(raw: String?): AllahHighlight? {
            val name = cleanPrefString(raw) ?: return null
            return AllahHighlight.entries.firstOrNull {
                it != AllahHighlight.OFF && it.name.equals(name, ignoreCase = true)
            }
        }

        internal fun parseMigratedBool(raw: String?): Boolean? =
            when (cleanPrefString(raw)?.lowercase()) {
                "true", "1" -> true
                "false", "0" -> false
                else -> null
            }

        private fun initialStateFromPreferences(prefs: UserPreferences): BayaanSettingsState =
            BayaanSettingsState(
                language = prefs.language,
                readingThemeId = prefs.readingThemeId.ifBlank { ReadingThemeSpec.DEFAULT_LIGHT_ID },
                darkReadingThemeId = prefs.darkReadingThemeId.ifBlank { ReadingThemeSpec.DEFAULT_DARK_ID },
                fontScale = prefs.arabicFontScale.coerceIn(0.75f, 1.80f),
                translationFontScale = prefs.translationFontScale.coerceIn(0.55f, 2.60f),
                tajweed = prefs.tajweedEnabled,
                rewayahHighlights = prefs.rewayahHighlightsEnabled,
                keepScreenOn = prefs.keepScreenAwake,
                defaultSpeed = prefs.playbackSpeed.coerceIn(0.5f, 2.0f),
                defaultReciterId = prefs.reciterId.takeIf { it.isNotBlank() },
                defaultRewayatId = prefs.defaultRewayatId,
                activeTranslations = prefs.activeTranslationIds,
                activeTafaseer = listOfNotNull(prefs.tafseerEditionId.takeIf { it.isNotBlank() }),
                hapticsEnabled = prefs.hapticsEnabled,
                analyticsConsent = prefs.analyticsConsent,
                hasHydrated = false,
            )

        private inline fun <reified E : Enum<E>> enumOr(name: String?, default: E): E =
            enumValues<E>().firstOrNull { it.name == name } ?: default

        private fun ReadingThemeDef.toOption(): ReadingThemeOption = ReadingThemeOption(
            id = id,
            label = name,
            nameKey = nameKey,
            isDark = isDark,
            pairedThemeId = pairedThemeId,
            background = backgroundArgb.toLong() and 0xFFFFFFFFL,
            backgroundSecondary = backgroundSecondaryArgb.toLong() and 0xFFFFFFFFL,
            text = textArgb.toLong() and 0xFFFFFFFFL,
            textSecondary = textSecondaryArgb.toLong() and 0xFFFFFFFFL,
            card = cardArgb.toLong() and 0xFFFFFFFFL,
        )

        private fun FfiLanguageCode.toAppLanguage(): LanguageCode = when (this) {
            FfiLanguageCode.AR -> LanguageCode.AR
            else -> LanguageCode.EN
        }

        private fun LanguageCode.toFfi(): FfiLanguageCode = when (this) {
            LanguageCode.AR -> FfiLanguageCode.AR
            else -> FfiLanguageCode.EN
        }

        private fun MushafScript.toFfi(): FfiMushafScript = when (this) {
            MushafScript.MADANI_1405 -> FfiMushafScript.MADANI1405
            MushafScript.MADANI_1421 -> FfiMushafScript.MADANI1421
            MushafScript.MADANI_1441 -> FfiMushafScript.MADANI1441
            MushafScript.INDO_PAK -> FfiMushafScript.INDO_PAK
            MushafScript.QCF_V1 -> FfiMushafScript.QCF_V1
            MushafScript.QCF_V2 -> FfiMushafScript.QCF_V2
        }

        private fun RewayahId.toFfi(): FfiRewayahId = when (this) {
            RewayahId.HAFS -> FfiRewayahId.HAFS
            RewayahId.WARSH -> FfiRewayahId.WARSH
            RewayahId.QALUN -> FfiRewayahId.QALUN
            RewayahId.DURI -> FfiRewayahId.DURI
            RewayahId.SUSI -> FfiRewayahId.SUSI
            RewayahId.SHUBAH -> FfiRewayahId.SHUBAH
            RewayahId.QUNBUL -> FfiRewayahId.QUNBUL
            RewayahId.BAZZI -> FfiRewayahId.BAZZI
        }
    }
}
