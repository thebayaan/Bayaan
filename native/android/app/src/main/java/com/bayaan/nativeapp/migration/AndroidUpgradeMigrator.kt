package com.bayaan.nativeapp.migration

import android.content.Context
import android.util.Log
import androidx.appcompat.app.AppCompatDelegate
import androidx.core.os.LocaleListCompat
import com.bayaan.core.ffi.BayaanEngineInterface
import com.bayaan.core.ffi.FfiAndroidMigrationPaths
import com.bayaan.core.ffi.FfiAppSettingsSnapshot
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiMigrationJournalEntry
import com.bayaan.core.ffi.FfiMigrationVerificationReport
import com.bayaan.core.ffi.FfiReadingAidsSettings
import com.bayaan.core.ffi.FfiRnV2FullMigrationReport
import com.bayaan.core.ffi.FfiWidgetPrefsKeyClassification
import com.bayaan.core.models.BayaanException
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * Strictly thin FFI bridge exposing Rust's `IR-AND-001` Android RN v2 migration & verification
 * entry points directly from [BayaanEngineInterface] without duplicating any business logic.
 */
interface AndroidMigrationEngineBridge {
    fun isRnV2MigrationCompleted(): Boolean
    fun hasAndroidRnV2LegacyData(paths: FfiAndroidMigrationPaths): Boolean
    fun migrateAndroidRnV2(
        paths: FfiAndroidMigrationPaths,
        cancel: FfiCancellationToken? = null,
    ): FfiRnV2FullMigrationReport
    fun verifyAndroidRnV2Migration(
        paths: FfiAndroidMigrationPaths,
    ): FfiMigrationVerificationReport
    fun listMigrationJournal(): List<FfiMigrationJournalEntry>
    fun classifyWidgetPrefsKeys(rawJson: String): FfiWidgetPrefsKeyClassification
    fun getPreference(key: String): String?
    fun setPreference(key: String, value: String, updatedAtMs: Long) {}
    fun getAppSettings(): FfiAppSettingsSnapshot
    fun getReadingAidsForLanguage(language: FfiLanguageCode): FfiReadingAidsSettings
    fun shouldRunUploadOrphanCheck(nowMs: Long): Boolean
    fun markUploadOrphanCheckRan(nowMs: Long)
    fun createCancellationToken(): FfiCancellationToken = FfiCancellationToken()
}

/** Production [AndroidMigrationEngineBridge] delegating 1:1 to the live Rust UniFFI [BayaanEngineInterface]. */
class UniFfiAndroidMigrationBridge(
    private val engineProvider: () -> BayaanEngineInterface,
) : AndroidMigrationEngineBridge {

    constructor(engine: BayaanEngineInterface) : this({ engine })

    override fun isRnV2MigrationCompleted(): Boolean = engineProvider().isRnV2MigrationCompleted()

    override fun hasAndroidRnV2LegacyData(paths: FfiAndroidMigrationPaths): Boolean =
        engineProvider().hasAndroidRnV2LegacyData(paths)

    override fun migrateAndroidRnV2(
        paths: FfiAndroidMigrationPaths,
        cancel: FfiCancellationToken?,
    ): FfiRnV2FullMigrationReport = engineProvider().migrateAndroidRnV2(paths, cancel)

    override fun verifyAndroidRnV2Migration(
        paths: FfiAndroidMigrationPaths,
    ): FfiMigrationVerificationReport = engineProvider().verifyAndroidRnV2Migration(paths)

    override fun listMigrationJournal(): List<FfiMigrationJournalEntry> =
        engineProvider().listMigrationJournal()

    override fun classifyWidgetPrefsKeys(rawJson: String): FfiWidgetPrefsKeyClassification =
        engineProvider().classifyWidgetPrefsKeys(rawJson)

    override fun getPreference(key: String): String? = engineProvider().getPreference(key)

    override fun setPreference(key: String, value: String, updatedAtMs: Long) {
        engineProvider().setPreference(key, value, updatedAtMs)
    }

    override fun getAppSettings(): FfiAppSettingsSnapshot = engineProvider().getAppSettings()

    override fun getReadingAidsForLanguage(language: FfiLanguageCode): FfiReadingAidsSettings =
        engineProvider().getReadingAidsForLanguage(language)

    override fun shouldRunUploadOrphanCheck(nowMs: Long): Boolean =
        engineProvider().shouldRunUploadOrphanCheck(nowMs)

    override fun markUploadOrphanCheckRan(nowMs: Long) {
        engineProvider().markUploadOrphanCheckRan(nowMs)
    }
}

/** Result of the sub-millisecond cold-launch migration requirement probe. */
sealed interface AndroidMigrationRequirement {
    data object NotNeeded : AndroidMigrationRequirement
    data class Required(val inventory: AndroidLegacySandboxInventory) : AndroidMigrationRequirement
}

/** Post-migration Android locale synchronization payload resolved strictly from Rust `UserDb`. */
data class AndroidMigrationLocaleSync(
    val choice: AppLanguageChoice,
    val resolvedLanguage: LanguageCode,
    val appCompatLocales: LocaleListCompat,
)

/** Verified completion payload returned after Rust migration + verification both pass. */
data class AndroidUpgradeOutcome(
    val report: FfiRnV2FullMigrationReport,
    val verification: FfiMigrationVerificationReport,
    val journal: List<FfiMigrationJournalEntry>,
    val paths: FfiAndroidMigrationPaths,
    val localeSync: AndroidMigrationLocaleSync,
    val widgetDrain: AndroidWidgetDrainResult,
)

/** Non-fatal upgrade errors surfaced cleanly to UI/diagnostics (never crashes, never deletes legacy files). */
sealed interface AndroidUpgradeFailure {
    val message: String

    data class Cancelled(
        val completedStages: Int,
        val totalStages: Int = AndroidUpgradeMigrator.TOTAL_STAGES,
    ) : AndroidUpgradeFailure {
        override val message: String =
            "Migration cancelled after $completedStages/$totalStages stages (safe to resume)."
    }

    data class VerificationFailed(
        val verification: FfiMigrationVerificationReport,
    ) : AndroidUpgradeFailure {
        override val message: String = verification.mismatches
            .take(3)
            .joinToString("; ")
            .ifBlank { "Migration verification failed." }
    }

    data class VerificationError(
        val detail: String? = null,
        val cause: Throwable? = null,
    ) : AndroidUpgradeFailure {
        override val message: String = detail?.takeIf { it.isNotBlank() }
            ?: cause?.message?.takeIf { it.isNotBlank() }
            ?: "Migration verification error."
    }

    data class MigrationFailed(
        override val message: String,
        val cause: Throwable? = null,
    ) : AndroidUpgradeFailure
}

/** Result returned by [AndroidUpgradeMigrator.migrateIfNeeded] and [AndroidUpgradeMigrator.runMigration]. */
sealed interface AndroidUpgradeResult {
    data object NotNeeded : AndroidUpgradeResult
    data class Completed(val outcome: AndroidUpgradeOutcome) : AndroidUpgradeResult
    data class Failed(val failure: AndroidUpgradeFailure) : AndroidUpgradeResult
}

/** Observable upgrade lifecycle state driven strictly by Rust events and reports. */
sealed interface AndroidUpgradeState {
    data object Idle : AndroidUpgradeState
    data object NotNeeded : AndroidUpgradeState
    data class Migrating(
        val stage: String,
        val completedStages: Int,
        val totalStages: Int = AndroidUpgradeMigrator.TOTAL_STAGES,
    ) : AndroidUpgradeState {
        val progressFraction: Float
            get() = if (totalStages <= 0) {
                0f
            } else {
                (completedStages.toFloat() / totalStages.toFloat()).coerceIn(0f, 1f)
            }
    }

    data class Completed(val outcome: AndroidUpgradeOutcome) : AndroidUpgradeState
    data class Failed(val failure: AndroidUpgradeFailure) : AndroidUpgradeState
}

/**
 * Thin off-main-thread Android RN v2.1.2–v2.4.0 upgrade coordinator (`ANDROID_SPEC.md` §4.6, `A10`).
 *
 * Architectural contract:
 * - **Zero duplicated business logic:** All 10 atomic `BEGIN IMMEDIATE` migration stages,
 *   SQLite schema evolution, `RKStorage` 31-key parsing, MMKVCore 2.4.0 Meta v4 binary decoding,
 *   `RECITER_MERGES`, media continuity audit, and verification execute in Rust (`libbayaan_ffi.so`).
 * - **Sub-millisecond fast-path:** Fresh installs and already-migrated launches return
 *   [AndroidUpgradeResult.NotNeeded] immediately via Rust `isRnV2MigrationCompleted()` and
 *   `hasAndroidRnV2LegacyData(paths)`.
 * - **Crash-safe & idempotent:** Cooperative [FfiCancellationToken] interruption preserves durable
 *   committed stages in `migration_journal`; relaunching resumes cleanly with identical verified state.
 * - **Non-destructive:** Legacy RN SQLite DBs, `RKStorage`, MMKV files, `I18nUtil.xml`, MP3s,
 *   QCF fonts, and `user-recitations/` are NEVER mutated or deleted. Live `bayaan_widgets` transient
 *   queues (`pendingTasbeeh`, `pendingEvents`) are cleared ONLY after Rust verification passes, while
 *   every `config.<appWidgetId>` key is preserved verbatim.
 * - **Post-migration hooks:** Applies migrated locale via `AppCompatDelegate.setApplicationLocales`
 *   (and notifies [onLocaleSynced]) plus invokes [onWidgetsRefreshRequested] so Glance widgets
 *   immediately reflect migrated `UserDb` state.
 */
class AndroidUpgradeMigrator(
    private val engine: AndroidMigrationEngineBridge,
    private val discovery: AndroidLegacyMigrationDiscovery,
    private val engineEvents: Flow<FfiEngineEvent>? = null,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val mainDispatcher: CoroutineDispatcher = Dispatchers.Main.immediate,
    private val drainLiveWidgetQueues: Boolean = true,
    private val localeApplier: (AndroidMigrationLocaleSync) -> Unit = ::applyAppCompatLocalesSafely,
    private val onLocaleSynced: (AndroidMigrationLocaleSync) -> Unit = {},
    private val onMigrationCompleted: suspend (AndroidUpgradeOutcome) -> Unit = {},
    private val onWidgetsRefreshRequested: () -> Unit = {},
    private val onProgressChanged: ((stage: String, completedStages: Int, totalStages: Int) -> Unit)? = null,
    /** Runs deferred startup hydration when the app opens after a failure without a completed import. */
    private val onStartupUnblocked: suspend () -> Unit = {},
) {
    private val executionMutex = Mutex()
    private val activeCancelToken = AtomicReference<FfiCancellationToken?>(null)

    private val _state = MutableStateFlow<AndroidUpgradeState>(AndroidUpgradeState.Idle)
    val state: StateFlow<AndroidUpgradeState> = _state.asStateFlow()

    @Volatile
    var lastOutcome: AndroidUpgradeOutcome? = null
        private set

    /** Snapshot whose widget queues Rust already imported in this process, if any. */
    @Volatile
    private var importedWidgetInventory: AndroidLegacySandboxInventory? = null

    /** Returns `true` while cold-boot migration is actively running or blocked on a failure overlay. */
    fun isBlockingAppStartup(): Boolean {
        val current = _state.value
        return current is AndroidUpgradeState.Migrating || current is AndroidUpgradeState.Failed
    }

    /**
     * Synchronous sub-millisecond cold-launch probe intended strictly for `BayaanApplication.onCreate()`
     * before the first `MainActivity` frame mounts (mirroring iOS `BayaanAppMain.swift`).
     *
     * - If already completed AND verified (no pending verification marker): transitions `Idle -> NotNeeded`
     *   in `< 1 ms` without scanning disk. The same applies after [continueWithoutImport].
     * - If fresh install (no legacy RN v2 data): transitions `Idle -> NotNeeded`.
     * - If legacy RN v2 data exists OR a prior run left verification pending: synchronously calls
     *   [prepareForMigration] (`_state = Migrating`) BEFORE returning so Frame 0 immediately shows
     *   [AndroidUpgradeProgressOverlay] without flashing empty Home or mounting `BayaanNavHost`.
     */
    fun probeAndPrepareOnColdLaunch(): AndroidMigrationRequirement {
        if (isImportSkippedInDb()) {
            _state.compareAndSet(AndroidUpgradeState.Idle, AndroidUpgradeState.NotNeeded)
            return AndroidMigrationRequirement.NotNeeded
        }
        val verificationPending = isVerificationPendingInDb()
        if (!verificationPending && engine.isRnV2MigrationCompleted()) {
            _state.compareAndSet(AndroidUpgradeState.Idle, AndroidUpgradeState.NotNeeded)
            return AndroidMigrationRequirement.NotNeeded
        }
        val inventory = discovery.discover()
        if (!verificationPending && !hasMigratableLegacyData(inventory)) {
            _state.compareAndSet(AndroidUpgradeState.Idle, AndroidUpgradeState.NotNeeded)
            return AndroidMigrationRequirement.NotNeeded
        }
        prepareForMigration()
        return AndroidMigrationRequirement.Required(inventory)
    }

    /**
     * `true` when [inventory] holds real RN v2 stores. Rust also counts `bayaan_widgets` queues as
     * legacy data, but native widgets write the same keys, so those alone never mean an upgrade.
     */
    private fun hasMigratableLegacyData(inventory: AndroidLegacySandboxInventory): Boolean =
        engine.hasAndroidRnV2LegacyData(inventory.paths.copy(widgetsPrefsJson = null))

    /**
     * Marks a synchronous cold-launch probe error as [AndroidUpgradeState.Failed] so the app blocks
     * fail-closed on the retry overlay without crashing `Application.onCreate()` or running Phase 2.
     */
    fun markColdLaunchProbeFailed(err: Throwable) {
        _state.value = AndroidUpgradeState.Failed(
            AndroidUpgradeFailure.MigrationFailed(
                message = err.message ?: err.javaClass.simpleName,
                cause = err,
            ),
        )
    }

    /**
     * Side-effect-free read-only probe determining whether Android RN v2 migration or verification
     * recovery is required. Never mutates [state] or touches legacy files / live widget preferences.
     */
    suspend fun probeRequirement(): AndroidMigrationRequirement = withContext(ioDispatcher) {
        val verificationPending = isVerificationPendingInDb()
        if (!verificationPending && engine.isRnV2MigrationCompleted()) {
            return@withContext AndroidMigrationRequirement.NotNeeded
        }
        val inventory = discovery.discover()
        if (!verificationPending && !hasMigratableLegacyData(inventory)) {
            return@withContext AndroidMigrationRequirement.NotNeeded
        }
        AndroidMigrationRequirement.Required(inventory)
    }

    /**
     * Side-effect-free read-only cold-launch probe determining whether Android RN v2 migration is
     * required. Safe to call concurrently from diagnostics UI without mutating live [state].
     */
    suspend fun evaluateRequirement(): AndroidMigrationRequirement = probeRequirement()

    /**
     * Synchronously transitions [state] to [AndroidUpgradeState.Migrating] prior to launching
     * background migration so frame 0 renders the progress overlay cleanly without flashing.
     */
    fun prepareForMigration() {
        if (_state.value !is AndroidUpgradeState.Migrating) {
            _state.value = AndroidUpgradeState.Migrating(
                stage = STAGE_PREPARE,
                completedStages = 0,
                totalStages = TOTAL_STAGES,
            )
        }
    }

    /** Forwards Rust `FfiEngineEvent.MigrationProgress` updates into [state] cleanly. */
    fun handleMigrationProgress(event: FfiEngineEvent.MigrationProgress) {
        handleMigrationProgress(
            stage = event.stage,
            completedStages = event.completedStages,
            totalStages = event.totalStages,
        )
    }

    /** Updates live migration stage progress when migration is active. */
    fun handleMigrationProgress(
        stage: String,
        completedStages: UInt,
        totalStages: UInt,
    ) {
        if (_state.value !is AndroidUpgradeState.Migrating) return
        val completed = completedStages.toInt().coerceAtLeast(0)
        val total = totalStages.toInt().coerceAtLeast(1)
        _state.value = AndroidUpgradeState.Migrating(
            stage = stage,
            completedStages = completed.coerceAtMost(total),
            totalStages = total,
        )
        onProgressChanged?.invoke(stage, completed.coerceAtMost(total), total)
    }

    /**
     * Evaluates whether legacy RN v2 data needs migration (or verification recovery) and, if so,
     * executes transactional off-main-thread migration, full Rust verification, preference
     * canonicalization, post-verification widget queue drain, locale sync (`AppCompatDelegate`),
     * and post-migration hydration / widget refresh callbacks.
     *
     * Idempotent and serialized:
     * - Once completed AND verified, repeat cold-launch invocations return
     *   [AndroidUpgradeResult.NotNeeded] via the sub-millisecond fast-path.
     * - When recovering from [AndroidUpgradeState.Failed] (including [AndroidUpgradeFailure.VerificationFailed]
     *   after Rust Stage 10 already committed `migration_v2_full_completed = '1'`), bypasses the
     *   completion short-circuit so Retry always re-runs idempotent migration + verification.
     */
    suspend fun migrateIfNeeded(
        cancelToken: FfiCancellationToken? = null,
    ): AndroidUpgradeResult = executionMutex.withLock {
        val forceRecovery = _state.value is AndroidUpgradeState.Failed ||
            withContext(ioDispatcher) { isVerificationPendingInDb() }

        if (!forceRecovery && withContext(ioDispatcher) { isImportSkippedInDb() }) {
            _state.value = AndroidUpgradeState.NotNeeded
            return@withLock AndroidUpgradeResult.NotNeeded
        }

        if (forceRecovery) {
            val inventory = try {
                withContext(ioDispatcher) { discovery.discover() }
            } catch (cancelled: CancellationException) {
                markCancelledIfMigrating()
                throw cancelled
            } catch (err: Throwable) {
                val failure = AndroidUpgradeFailure.MigrationFailed(
                    message = err.message ?: err.javaClass.simpleName,
                    cause = err,
                )
                _state.value = AndroidUpgradeState.Failed(failure)
                return@withLock AndroidUpgradeResult.Failed(failure)
            }
            return@withLock runMigrationLocked(
                inventory = inventory,
                externalCancelToken = cancelToken,
            )
        }

        val requirement = try {
            probeRequirement()
        } catch (cancelled: CancellationException) {
            markCancelledIfMigrating()
            throw cancelled
        } catch (err: Throwable) {
            val failure = AndroidUpgradeFailure.MigrationFailed(
                message = err.message ?: err.javaClass.simpleName,
                cause = err,
            )
            _state.value = AndroidUpgradeState.Failed(failure)
            return@withLock AndroidUpgradeResult.Failed(failure)
        }

        when (requirement) {
            AndroidMigrationRequirement.NotNeeded -> {
                _state.value = AndroidUpgradeState.NotNeeded
                AndroidUpgradeResult.NotNeeded
            }
            is AndroidMigrationRequirement.Required -> runMigrationLocked(
                inventory = requirement.inventory,
                externalCancelToken = cancelToken,
            )
        }
    }

    /**
     * Explicitly retries a failed or verification-pending migration, bypassing the
     * `isRnV2MigrationCompleted()` fast-path so Stage-10-committed verification failures recover
     * cleanly through full idempotent migration, verification, widget drain, and locale sync.
     */
    suspend fun retryMigration(
        cancelToken: FfiCancellationToken? = null,
    ): AndroidUpgradeResult = rerunMigration(cancelToken = cancelToken)

    /**
     * Re-runs the idempotent 10-stage Rust Android RN v2 importer + verifier from a fresh sandbox
     * discovery (recovery retry). Never duplicates rows and never overwrites post-upgrade user edits.
     * A verified import is final and returns [AndroidUpgradeResult.NotNeeded]; see [settleWithoutImport].
     */
    suspend fun rerunMigration(
        cancelToken: FfiCancellationToken? = null,
    ): AndroidUpgradeResult = executionMutex.withLock {
        val inventory = try {
            settleWithoutImport()?.let { return@withLock it }
            withContext(ioDispatcher) {
                // Rust recognises an imported queue only while it is unchanged, so a tap since the
                // failed run would make it add all the counts again.
                runCatching { drainImportedTasbeehQueue() }
                    .onFailure { err -> Log.w(TAG, "Imported widget queue drain failed", err) }
                discovery.discover()
            }
        } catch (cancelled: CancellationException) {
            markCancelledIfMigrating()
            throw cancelled
        } catch (err: Throwable) {
            val failure = AndroidUpgradeFailure.MigrationFailed(
                message = err.message ?: err.javaClass.simpleName,
                cause = err,
            )
            if (!withContext(ioDispatcher) { isImportSkippedInDb() }) {
                _state.value = AndroidUpgradeState.Failed(failure)
            }
            return@withLock AndroidUpgradeResult.Failed(failure)
        }
        runMigrationLocked(
            inventory = inventory,
            externalCancelToken = cancelToken,
        )
    }

    /**
     * Executes migration directly for a previously discovered [inventory] (e.g., from startup hook
     * after [evaluateRequirement] returned [AndroidMigrationRequirement.Required] or from manual
     * retry).
     */
    suspend fun runMigration(
        inventory: AndroidLegacySandboxInventory,
        cancelToken: FfiCancellationToken? = null,
    ): AndroidUpgradeResult = executionMutex.withLock {
        runMigrationLocked(
            inventory = inventory,
            externalCancelToken = cancelToken,
        )
    }

    /**
     * Opens the app after a failed upgrade without the missing RN data. Everything the importer
     * already committed stays, no legacy file is touched, and [runMigration] can still import the
     * rest later from Settings without blocking the app. No-op unless [state] is
     * [AndroidUpgradeState.Failed]. The app stays blocked if the cleanup of untracked uploads
     * cannot be put on hold, because that cleanup would delete the RN recordings.
     */
    suspend fun continueWithoutImport() = executionMutex.withLock {
        if (_state.value !is AndroidUpgradeState.Failed) return@withLock
        val holdError = withContext(ioDispatcher) {
            if (isVerifiedInDb()) null else runCatching { holdUploadOrphanCheck() }.exceptionOrNull()
        }
        if (holdError != null) {
            Log.w(TAG, "Failed to hold the upload orphan check; the app stays blocked", holdError)
            _state.value = AndroidUpgradeState.Failed(
                AndroidUpgradeFailure.MigrationFailed(
                    message = holdError.message ?: holdError.javaClass.simpleName,
                    cause = holdError,
                ),
            )
            return@withLock
        }
        val localeSync = withContext(ioDispatcher) {
            if (!isVerifiedInDb()) persistVerificationState(VERIFICATION_STATE_SKIPPED)
            runCatching { drainImportedTasbeehQueue() }
                .onFailure { err -> Log.w(TAG, "Imported widget queue drain failed", err) }
            normalizeMigratedAndroidPreferences()
            val hasMigratedLanguage = runCatching {
                !engine.getPreference(PREF_I18N_LANGUAGE_PREFERENCE).isNullOrBlank()
            }.getOrDefault(false)
            if (hasMigratedLanguage) resolvePostMigrationLocaleSync() else null
        }
        unblockStartup(localeSync)
    }

    /** Cooperatively cancels any in-flight migration via Rust's [FfiCancellationToken]. */
    fun cancel() {
        activeCancelToken.get()?.cancel()
    }

    /** Read-only verification snapshot of the current Android sandbox against `UserDb`. */
    suspend fun verifyCurrentMigration(
        paths: FfiAndroidMigrationPaths? = null,
    ): FfiMigrationVerificationReport = withContext(ioDispatcher) {
        val effectivePaths = paths ?: discovery.buildMigrationPaths()
        engine.verifyAndroidRnV2Migration(effectivePaths)
    }

    /** Read-only query returning all committed rows from Rust `UserDb`'s `migration_journal`. */
    suspend fun loadJournal(): List<FfiMigrationJournalEntry> = withContext(ioDispatcher) {
        engine.listMigrationJournal()
    }

    /**
     * Returns a result when the import must not run, else `null`.
     *
     * Verification compares the untouched legacy files with the live library, so once an import is
     * verified any later deletion by the user would make it fail. A verified import is therefore
     * never run or verified as a gate again. If a failure overlay is up anyway (e.g. the cold-launch
     * probe threw), the app is opened.
     */
    private suspend fun settleWithoutImport(): AndroidUpgradeResult? {
        val verified = withContext(ioDispatcher) { isVerifiedInDb() }
        val skippedButBlocked = !verified && isBlockingAppStartup() &&
            withContext(ioDispatcher) { isImportSkippedInDb() }
        if (!verified && !skippedButBlocked) return null
        if (isBlockingAppStartup()) unblockStartup(localeSync = null)
        return AndroidUpgradeResult.NotNeeded
    }

    private suspend fun unblockStartup(localeSync: AndroidMigrationLocaleSync?) {
        runCatching { onStartupUnblocked() }
            .onFailure { err -> Log.w(TAG, "onStartupUnblocked callback failed", err) }
        if (localeSync != null) applyLocaleSync(localeSync)
        _state.value = AndroidUpgradeState.NotNeeded
        runCatching { onWidgetsRefreshRequested() }
            .onFailure { err -> Log.w(TAG, "Widget refresh callback failed", err) }
    }

    private suspend fun runMigrationLocked(
        inventory: AndroidLegacySandboxInventory,
        externalCancelToken: FfiCancellationToken?,
    ): AndroidUpgradeResult {
        val token = externalCancelToken ?: engine.createCancellationToken()
        activeCancelToken.set(token)
        val migrationFinished = AtomicBoolean(false)

        return try {
            settleWithoutImport()?.let { return it }
            // Started from Settings the app is in use: run without the blocking overlay, which would
            // also remove the screen whose scope runs this import, and leave the live widget queues
            // to the regular widget sync that owns them by then.
            val stateBefore = _state.value
            val appInUse = stateBefore is AndroidUpgradeState.NotNeeded ||
                stateBefore is AndroidUpgradeState.Completed ||
                withContext(ioDispatcher) { isImportSkippedInDb() }
            val effectiveInventory = if (appInUse) {
                inventory.copy(
                    paths = inventory.paths.copy(widgetsPrefsJson = null),
                    widgetsPrefsSnapshot = emptyMap(),
                )
            } else {
                _state.value = AndroidUpgradeState.Migrating(
                    stage = STAGE_PREPARE,
                    completedStages = 0,
                    totalStages = TOTAL_STAGES,
                )
                inventory
            }
            coroutineScope {
                // Propagate coroutine cancellation synchronously into Rust's cooperative
                // FfiCancellationToken even while blocking JNI `migrateAndroidRnV2` runs on IO.
                val cancellationWatcher = launch(
                    context = Dispatchers.Unconfined,
                    start = CoroutineStart.UNDISPATCHED,
                ) {
                    try {
                        awaitCancellation()
                    } finally {
                        if (!migrationFinished.get()) {
                            runCatching { token.cancel() }
                        }
                    }
                }
                val progressCollector = engineEvents?.let { events ->
                    launch(
                        context = Dispatchers.Unconfined,
                        start = CoroutineStart.UNDISPATCHED,
                    ) {
                        events.collect { event ->
                            if (event is FfiEngineEvent.MigrationProgress) {
                                handleMigrationProgress(event)
                            }
                        }
                    }
                }

                try {
                    val outcomeResult = withContext(ioDispatcher) {
                        executeRustMigrationAndVerification(
                            inventory = effectiveInventory,
                            token = token,
                            appInUse = appInUse,
                        )
                    }
                    migrationFinished.set(true)

                    when (outcomeResult) {
                        is InternalRunOutcome.Failure -> {
                            if (!appInUse) {
                                _state.value = AndroidUpgradeState.Failed(outcomeResult.failure)
                            }
                            AndroidUpgradeResult.Failed(outcomeResult.failure)
                        }
                        is InternalRunOutcome.Success -> {
                            // 1. Hydrate Repository (_appSettings + _preferences), SettingsBridge,
                            //    and AnalyticsCoordinator FIRST while the blocking overlay is still
                            //    active so every reactive store agrees with Rust UserDb BEFORE
                            //    locale sync triggers lifecycle/configuration observers and BEFORE
                            //    Frame 0 of BayaanNavHost renders.
                            runCatching { onMigrationCompleted(outcomeResult.outcome) }
                                .onFailure { err ->
                                    Log.w(TAG, "Post-migration onMigrationCompleted callback failed", err)
                                }
                            // 2-3. Sync the migrated language into the live app.
                            applyLocaleSync(outcomeResult.outcome.localeSync)

                            // 4. Dismiss blocking overlay only after all stores and locales are
                            //    deterministically hydrated.
                            lastOutcome = outcomeResult.outcome
                            _state.value = AndroidUpgradeState.Completed(outcomeResult.outcome)

                            // 5. Start Phase 2 off-main bootstrap & refresh Glance widgets.
                            runCatching { onWidgetsRefreshRequested() }
                                .onFailure { err ->
                                    Log.w(TAG, "Post-migration widget refresh callback failed", err)
                                }
                            AndroidUpgradeResult.Completed(outcomeResult.outcome)
                        }
                    }
                } finally {
                    migrationFinished.set(true)
                    cancellationWatcher.cancel()
                    progressCollector?.cancel()
                }
            }
        } catch (cancelled: CancellationException) {
            runCatching { token.cancel() }
            markCancelledIfMigrating()
            throw cancelled
        } finally {
            activeCancelToken.compareAndSet(token, null)
        }
    }

    private suspend fun applyLocaleSync(sync: AndroidMigrationLocaleSync) {
        // 1. Sync live in-memory BayaanLocalizationController BEFORE
        //    AppCompatDelegate emits configuration/lifecycle callbacks.
        runCatching { onLocaleSynced(sync) }
            .onFailure { err ->
                Log.w(TAG, "Post-migration onLocaleSynced callback failed", err)
            }
        // 2. Apply AppCompatDelegate per-app locale on Main dispatcher cleanly
        //    and persist `i18n.appcompat_locale_synced` so Android 13+
        //    dead-process OS resets back to System Default are detected on
        //    the next cold launch (`R3-MINOR-3`).
        var appCompatSynced = false
        withContext(mainDispatcher) {
            val applied = runCatching { localeApplier(sync) }
                .onFailure { err ->
                    Log.w(TAG, "Post-migration AppCompatDelegate locale sync failed", err)
                }
                .isSuccess
            if (applied) {
                val syncChoice = sync.choice
                appCompatSynced = syncChoice != AppLanguageChoice.SYSTEM &&
                    BayaanLocalizationController.readAppCompatLanguageChoice() == syncChoice
            }
        }
        withContext(ioDispatcher) {
            runCatching {
                engine.setPreference(
                    key = PREF_I18N_APPCOMPAT_LOCALE_SYNCED,
                    value = appCompatSynced.toString(),
                    updatedAtMs = System.currentTimeMillis(),
                )
            }.onFailure { err ->
                Log.w(TAG, "Failed to persist $PREF_I18N_APPCOMPAT_LOCALE_SYNCED=$appCompatSynced", err)
            }
        }
    }

    private fun markCancelledIfMigrating() {
        val current = _state.value
        if (current is AndroidUpgradeState.Migrating) {
            val journalCompleted = runCatching {
                engine.listMigrationJournal().count { it.status == JOURNAL_STATUS_COMPLETED }
            }.getOrDefault(current.completedStages)
            val completed = maxOf(current.completedStages, journalCompleted)
                .coerceIn(0, current.totalStages.coerceAtLeast(1))
            _state.value = AndroidUpgradeState.Failed(
                AndroidUpgradeFailure.Cancelled(
                    completedStages = completed,
                    totalStages = current.totalStages,
                ),
            )
        }
    }

    private fun executeRustMigrationAndVerification(
        inventory: AndroidLegacySandboxInventory,
        token: FfiCancellationToken,
        appInUse: Boolean,
    ): InternalRunOutcome {
        val paths = inventory.paths
        val priorWidgetStage = committedWidgetStage()
        val hadPriorCommittedStage9 = priorWidgetStage != null && priorWidgetStage.rowsImported > 0u

        // Persist a pending-verification watermark before Rust Stage 10 can commit
        // `migration_v2_full_completed = '1'`. Cleared strictly AFTER verification passes so a
        // verification failure or mid-verification crash never deadlocks into silent `NotNeeded`.
        // An import started while the app is in use never blocks a later launch.
        if (!appInUse) persistVerificationState(VERIFICATION_STATE_PENDING)

        val report = try {
            engine.migrateAndroidRnV2(paths = paths, cancel = token)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: BayaanException.Cancelled) {
            val committed = runCatching {
                engine.listMigrationJournal().count { it.status == JOURNAL_STATUS_COMPLETED }
            }.getOrDefault(0)
            return InternalRunOutcome.Failure(
                AndroidUpgradeFailure.Cancelled(
                    completedStages = committed,
                    totalStages = TOTAL_STAGES,
                ),
            )
        } catch (err: Throwable) {
            return InternalRunOutcome.Failure(
                AndroidUpgradeFailure.MigrationFailed(
                    message = err.message ?: err.javaClass.simpleName,
                    cause = err,
                ),
            )
        } finally {
            // An unchanged entry is from an earlier run, which may have imported an older queue.
            val widgetStage = committedWidgetStage()
            if (!appInUse && widgetStage != null && widgetStage != priorWidgetStage) {
                importedWidgetInventory = inventory
            }
        }
        // The importer skips an unchanged queue it has already applied without a new entry.
        if (!appInUse) importedWidgetInventory = inventory

        val verification = try {
            engine.verifyAndroidRnV2Migration(paths)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (err: Throwable) {
            return InternalRunOutcome.Failure(
                AndroidUpgradeFailure.VerificationError(
                    detail = err.message ?: err.javaClass.simpleName,
                    cause = err,
                ),
            )
        }

        if (!verification.passed) {
            return InternalRunOutcome.Failure(
                AndroidUpgradeFailure.VerificationFailed(verification),
            )
        }

        val journal = runCatching { engine.listMigrationJournal() }.getOrDefault(emptyList())

        // Strictly AFTER Rust verification passes: canonicalize migrated Android preference
        // encodings so RustSettingsBridge, AppLanguageChoice, and BayaanAnalyticsCoordinator
        // hydrate migrated language, askEveryTime, primary accent, and device_id losslessly.
        normalizeMigratedAndroidPreferences(inventory.systemLocales)

        // Strictly AFTER verification passes: clear verified transient widget queues
        // (`pendingTasbeeh`, `pendingEvents`) while preserving every `config.<appWidgetId>` verbatim
        // and guarding against concurrent widget taps and zero-drained counts.
        val widgetDrain = drainWidgetsAfterVerification(
            inventory = inventory,
            report = report,
            allowPriorCommittedStage9 = hadPriorCommittedStage9,
        )

        releaseUploadOrphanCheck()

        // Mark Android verification durably complete only after verification & widget drain succeed.
        persistVerificationState(VERIFICATION_STATE_VERIFIED)

        // Resolve migrated locale choice & effective language strictly from Rust `UserDb`.
        val localeSync = resolvePostMigrationLocaleSync()

        return InternalRunOutcome.Success(
            AndroidUpgradeOutcome(
                report = report,
                verification = verification,
                journal = journal,
                paths = paths,
                localeSync = localeSync,
                widgetDrain = widgetDrain,
            ),
        )
    }

    /**
     * RN recordings live in `user-recitations/`, where the uploads screen deletes every file without
     * a `user_uploads` row. Until an import is verified those rows can be missing, so the check must
     * not become due.
     */
    private fun holdUploadOrphanCheck() = engine.markUploadOrphanCheckRan(UPLOAD_ORPHAN_CHECK_HELD_MS)

    /** Restarts the regular check interval from now if [holdUploadOrphanCheck] stopped it. */
    private fun releaseUploadOrphanCheck() {
        runCatching {
            // At this time the check is due after any real last run, so only a hold makes it `false`.
            if (!engine.shouldRunUploadOrphanCheck(UPLOAD_ORPHAN_CHECK_HELD_MS)) {
                engine.markUploadOrphanCheckRan(System.currentTimeMillis())
            }
        }.onFailure { err -> Log.w(TAG, "Failed to release the upload orphan check", err) }
    }

    private fun committedWidgetStage(): FfiMigrationJournalEntry? = runCatching {
        engine.listMigrationJournal().firstOrNull {
            it.stage == JOURNAL_STAGE_WIDGETS && it.status == JOURNAL_STATUS_COMPLETED
        }
    }.getOrNull()

    private fun isVerificationPendingInDb(): Boolean =
        readVerificationState() == VERIFICATION_STATE_PENDING

    private fun isImportSkippedInDb(): Boolean =
        readVerificationState() == VERIFICATION_STATE_SKIPPED

    private fun isVerifiedInDb(): Boolean = runCatching {
        readVerificationState() == VERIFICATION_STATE_VERIFIED && engine.isRnV2MigrationCompleted()
    }.getOrDefault(false)

    private fun readVerificationState(): String? = runCatching {
        engine.getPreference(PREF_ANDROID_VERIFICATION_STATE)?.trim()
    }.getOrNull()

    private fun persistVerificationState(value: String) {
        runCatching {
            engine.setPreference(
                key = PREF_ANDROID_VERIFICATION_STATE,
                value = value,
                updatedAtMs = System.currentTimeMillis(),
            )
        }.onFailure { err ->
            Log.w(TAG, "Failed to persist $PREF_ANDROID_VERIFICATION_STATE=$value", err)
        }
    }

    /**
     * Bridges Rust Stage 8 migrated preference encodings to Android's native preference format
     * strictly AFTER verification succeeds (100% idempotent and post-upgrade-edit-safe):
     * - `"i18n.language_preference"`: unquotes JSON-encoded `"\"ar\""` -> `"ar"` so
     *   `AppLanguageChoice.fromStorage` preserves migrated Arabic UI.
     * - `"settings.askEveryTime"`: normalizes `"1"`/`"0"` -> `"true"`/`"false"` for Kotlin's
     *   `toBooleanStrictOrNull()`.
     * - `"ui.accentColor"` -> `"android.ui.accent"`: projects migrated primary accent if absent.
     * - `"analytics.device_id"`: unquotes JSON-encoded `"\"<uuid>\""` -> `"<uuid>"` for PostHog.
     * - Mushaf view settings and per-reciter rewayahs: projected into the keys the reader and the
     *   reciter screens use, if absent.
     */
    private fun normalizeMigratedAndroidPreferences(systemLocales: List<String> = emptyList()) {
        val nowMs = System.currentTimeMillis()
        runCatching {
            val rawLang = engine.getPreference(PREF_I18N_LANGUAGE_PREFERENCE)
            if (rawLang != null && (rawLang.startsWith("\"") || rawLang.endsWith("\""))) {
                val cleanLang = rawLang.trim().trim('"').trim().lowercase()
                if (cleanLang.isNotEmpty()) {
                    engine.setPreference(PREF_I18N_LANGUAGE_PREFERENCE, cleanLang, nowMs)
                }
            }
        }
        runCatching {
            val rawAsk = engine.getPreference(PREF_SETTINGS_ASK_EVERY_TIME)?.trim()?.trim('"')
            when (rawAsk) {
                "1" -> engine.setPreference(PREF_SETTINGS_ASK_EVERY_TIME, "true", nowMs)
                "0" -> engine.setPreference(PREF_SETTINGS_ASK_EVERY_TIME, "false", nowMs)
            }
        }
        runCatching {
            val existingAndroidAccent = engine.getPreference(PREF_ANDROID_UI_ACCENT)
            if (existingAndroidAccent.isNullOrBlank()) {
                val migratedAccent = engine.getPreference(PREF_UI_ACCENT_COLOR)
                    ?.trim()
                    ?.trim('"')
                    ?.trim()
                if (!migratedAccent.isNullOrEmpty()) {
                    engine.setPreference(PREF_ANDROID_UI_ACCENT, migratedAccent, nowMs)
                }
            }
        }
        runCatching {
            val rawDeviceId = engine.getPreference(PREF_ANALYTICS_DEVICE_ID)
            if (rawDeviceId != null && (rawDeviceId.startsWith("\"") || rawDeviceId.endsWith("\""))) {
                val cleanId = rawDeviceId.trim().trim('"').trim()
                if (cleanId.isNotEmpty()) {
                    engine.setPreference(PREF_ANALYTICS_DEVICE_ID, cleanId, nowMs)
                }
            }
        }
        runCatching { projectMushafViewPreferences(systemLocales, nowMs) }
            .onFailure { err -> Log.w(TAG, "Mushaf view preference projection failed", err) }
        runCatching { projectReciterRewayahPreferences(nowMs) }
            .onFailure { err -> Log.w(TAG, "Reciter rewayah projection failed", err) }
    }

    private fun setPreferenceIfAbsent(key: String, value: String, nowMs: Long) {
        if (engine.getPreference(key) == null) engine.setPreference(key, value, nowMs)
    }

    private fun projectMushafViewPreferences(systemLocales: List<String>, nowMs: Long) {
        fun imported(field: String): Boolean = engine.getPreference("mushaf.$field") != null

        // Absent when the import stopped before settings hydration: getAppSettings() has defaults.
        if (engine.getPreference(PREF_APP_SETTINGS) == null) return
        val settings = engine.getAppSettings()
        listOf(
            Triple("viewMode", PREF_ANDROID_MUSHAF_READING_MODE, settings.viewMode),
            Triple("scrollDirection", PREF_ANDROID_MUSHAF_SCROLL_MODE, settings.scrollDirection),
            Triple("pageLayout", PREF_ANDROID_MUSHAF_PAGE_DESIGN, settings.pageDesign),
            Triple("arabicTextWeight", PREF_ANDROID_MUSHAF_TEXT_WEIGHT, settings.arabicTextWeight),
            Triple("showThemes", PREF_ANDROID_MUSHAF_SHOW_THEMES, settings.showThemes.toString()),
            Triple("showWBW", PREF_ANDROID_MUSHAF_WBW_INLINE, settings.showWbw.toString()),
        ).forEach { (source, target, value) ->
            if (imported(source)) setPreferenceIfAbsent(target, value, nowMs)
        }

        if (!imported("readingAidsByLanguage") && !imported("viewMode")) return
        val language = when (engine.getPreference(PREF_I18N_LANGUAGE_PREFERENCE)?.trim()?.trim('"')?.lowercase()) {
            "ar" -> LanguageCode.AR
            "en" -> LanguageCode.EN
            else -> BayaanLocalizationController.resolveSystemShippedLanguage(systemLocaleTags = systemLocales)
        }
        val aids = engine.getReadingAidsForLanguage(
            if (language == LanguageCode.AR) FfiLanguageCode.AR else FfiLanguageCode.EN,
        )
        setPreferenceIfAbsent(PREF_ANDROID_MUSHAF_SHOW_TRANSLATIONS, aids.showTranslation.toString(), nowMs)
        setPreferenceIfAbsent(PREF_ANDROID_MUSHAF_WBW_TRANSLATION, aids.wbwShowTranslation.toString(), nowMs)
        setPreferenceIfAbsent(PREF_ANDROID_MUSHAF_WBW_TRANSLITERATION, aids.wbwShowTransliteration.toString(), nowMs)
    }

    private fun projectReciterRewayahPreferences(nowMs: Long) {
        val raw = engine.getPreference(PREF_LEGACY_SETTINGS_STORAGE) ?: return
        val root = Json.parseToJsonElement(raw) as? JsonObject ?: return
        val state = root["state"] as? JsonObject ?: root
        val rewayahByReciter = state["reciterPreferences"] as? JsonObject ?: return
        for ((reciterId, value) in rewayahByReciter) {
            val rewayahId = (value as? JsonPrimitive)?.takeIf { it.isString }?.content?.trim()
            if (reciterId.isBlank() || rewayahId.isNullOrEmpty()) continue
            setPreferenceIfAbsent("$PREF_RECITER_REWAYAH_PREFIX${reciterId.trim()}", rewayahId, nowMs)
        }
    }

    /**
     * Removes the Tasbeeh counts Rust already imported from the live widget queue when the user
     * retries or leaves a failed upgrade, so neither the next import nor the regular widget sync
     * adds them a second time.
     */
    private fun drainImportedTasbeehQueue() {
        val inventory = importedWidgetInventory?.takeIf { drainLiveWidgetQueues } ?: return
        val widgetsPrefsJson = inventory.paths.widgetsPrefsJson ?: return
        val classification = engine.classifyWidgetPrefsKeys(widgetsPrefsJson)
        discovery.drainVerifiedLiveWidgetQueues(
            classification = classification.copy(
                drainableKeys = classification.drainableKeys
                    .filter { it in AndroidLegacyMigrationDiscovery.TASBEEH_QUEUE_KEYS },
            ),
            snapshottedWidgetValues = inventory.widgetsPrefsSnapshot,
        )
        importedWidgetInventory = null
    }

    private fun drainWidgetsAfterVerification(
        inventory: AndroidLegacySandboxInventory,
        report: FfiRnV2FullMigrationReport,
        allowPriorCommittedStage9: Boolean,
    ): AndroidWidgetDrainResult {
        val widgetsPrefsJson = inventory.paths.widgetsPrefsJson
        if (widgetsPrefsJson.isNullOrBlank()) {
            return AndroidWidgetDrainResult()
        }
        val classification = engine.classifyWidgetPrefsKeys(widgetsPrefsJson)
        if (!drainLiveWidgetQueues) {
            return AndroidWidgetDrainResult(
                drainedKeys = emptyList(),
                preservedConfigKeys = classification.preservedConfigKeys.sorted(),
            )
        }
        val hasPersistedDrainedEvents = allowPriorCommittedStage9 && runCatching {
            !engine.getPreference(PREF_WIDGETS_DRAINED_PENDING_EVENTS).isNullOrBlank()
        }.getOrDefault(false)
        val hasPersistedShareHandoff = allowPriorCommittedStage9 && runCatching {
            !engine.getPreference(PREF_APP_GROUP_SHARE_KEY).isNullOrBlank()
        }.getOrDefault(false)
        return discovery.drainVerifiedLiveWidgetQueues(
            classification = classification,
            report = report,
            snapshottedWidgetValues = inventory.widgetsPrefsSnapshot.takeIf { it.isNotEmpty() },
            allowPriorCommittedStage9 = allowPriorCommittedStage9,
            hasPersistedDrainedEvents = hasPersistedDrainedEvents,
            hasPersistedShareHandoff = hasPersistedShareHandoff,
        )
    }

    private fun resolvePostMigrationLocaleSync(): AndroidMigrationLocaleSync {
        val rawStoredPref = runCatching {
            engine.getPreference(PREF_I18N_LANGUAGE_PREFERENCE)
        }.getOrNull()
            ?.trim()
            ?.trim('"')
            ?.lowercase()

        val resolvedFfiLanguage = runCatching {
            engine.getAppSettings().language
        }.getOrDefault(FfiLanguageCode.EN)

        val resolvedLanguage = if (resolvedFfiLanguage == FfiLanguageCode.AR) {
            LanguageCode.AR
        } else {
            LanguageCode.EN
        }

        val choice = when (rawStoredPref) {
            "ar" -> AppLanguageChoice.AR
            "en" -> AppLanguageChoice.EN
            "system", null, "" -> AppLanguageChoice.SYSTEM
            else -> AppLanguageChoice.SYSTEM
        }

        val appCompatLocales = when (choice) {
            AppLanguageChoice.SYSTEM -> LocaleListCompat.getEmptyLocaleList()
            AppLanguageChoice.EN -> LocaleListCompat.forLanguageTags(LanguageCode.EN.bcp47)
            AppLanguageChoice.AR -> LocaleListCompat.forLanguageTags(LanguageCode.AR.bcp47)
        }

        return AndroidMigrationLocaleSync(
            choice = choice,
            resolvedLanguage = resolvedLanguage,
            appCompatLocales = appCompatLocales,
        )
    }

    private sealed interface InternalRunOutcome {
        data class Success(val outcome: AndroidUpgradeOutcome) : InternalRunOutcome
        data class Failure(val failure: AndroidUpgradeFailure) : InternalRunOutcome
    }

    companion object {
        private const val TAG = "AndroidUpgradeMigrator"
        const val TOTAL_STAGES: Int = 10
        const val STAGE_PREPARE: String = "prepare"
        const val JOURNAL_STATUS_COMPLETED: String = "completed"
        const val JOURNAL_STAGE_WIDGETS: String = "widgets_and_app_group"
        const val PREF_I18N_LANGUAGE_PREFERENCE: String = "i18n.language_preference"
        const val PREF_I18N_APPCOMPAT_LOCALE_SYNCED: String = "i18n.appcompat_locale_synced"
        const val PREF_SETTINGS_ASK_EVERY_TIME: String = "settings.askEveryTime"
        const val PREF_UI_ACCENT_COLOR: String = "ui.accentColor"
        const val PREF_ANDROID_UI_ACCENT: String = "android.ui.accent"
        const val PREF_ANALYTICS_DEVICE_ID: String = "analytics.device_id"
        const val PREF_ANDROID_VERIFICATION_STATE: String = "migration.android_v2_verification_state"
        const val VERIFICATION_STATE_PENDING: String = "pending"
        const val VERIFICATION_STATE_VERIFIED: String = "verified"
        const val VERIFICATION_STATE_SKIPPED: String = "skipped"
        private const val UPLOAD_ORPHAN_CHECK_HELD_MS: Long = Long.MAX_VALUE
        private const val PREF_ANDROID_MUSHAF_READING_MODE: String = "android.mushaf.reading_mode"
        private const val PREF_ANDROID_MUSHAF_SCROLL_MODE: String = "android.mushaf.scroll_mode"
        private const val PREF_ANDROID_MUSHAF_PAGE_DESIGN: String = "android.mushaf.page_design"
        private const val PREF_ANDROID_MUSHAF_TEXT_WEIGHT: String = "android.mushaf.arabic_text_weight"
        private const val PREF_ANDROID_MUSHAF_SHOW_THEMES: String = "android.mushaf.show_themes"
        private const val PREF_ANDROID_MUSHAF_WBW_INLINE: String = "android.mushaf.wbw_inline_enabled"
        private const val PREF_ANDROID_MUSHAF_WBW_TRANSLATION: String = "android.mushaf.wbw_show_translation"
        private const val PREF_ANDROID_MUSHAF_WBW_TRANSLITERATION: String = "android.mushaf.wbw_show_transliteration"
        private const val PREF_ANDROID_MUSHAF_SHOW_TRANSLATIONS: String =
            "android.mushaf.show_translations_in_verse_mode"
        private const val PREF_APP_SETTINGS: String = "app:settings:v1"
        private const val PREF_LEGACY_SETTINGS_STORAGE: String = "settings-storage"
        private const val PREF_RECITER_REWAYAH_PREFIX: String = "reciter_pref:"
        private const val PREF_WIDGETS_DRAINED_PENDING_EVENTS: String = "widgets.drained_pending_events"
        private const val PREF_APP_GROUP_SHARE_KEY: String = "app_group:bayaanShareKey"

        /** Creates a production [AndroidUpgradeMigrator] wired to a live [Context] and [BayaanEngineInterface]. */
        fun create(
            context: Context,
            engineProvider: () -> BayaanEngineInterface,
            engineEvents: Flow<FfiEngineEvent>? = null,
            ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
            mainDispatcher: CoroutineDispatcher = Dispatchers.Main.immediate,
            onLocaleSynced: (AndroidMigrationLocaleSync) -> Unit = {},
            onMigrationCompleted: suspend (AndroidUpgradeOutcome) -> Unit = {},
            onWidgetsRefreshRequested: () -> Unit = {},
            onProgressChanged: ((stage: String, completedStages: Int, totalStages: Int) -> Unit)? = null,
            onStartupUnblocked: suspend () -> Unit = {},
        ): AndroidUpgradeMigrator = AndroidUpgradeMigrator(
            engine = UniFfiAndroidMigrationBridge(engineProvider),
            discovery = AndroidLegacyMigrationDiscovery(context),
            engineEvents = engineEvents,
            ioDispatcher = ioDispatcher,
            mainDispatcher = mainDispatcher,
            onLocaleSynced = onLocaleSynced,
            onMigrationCompleted = onMigrationCompleted,
            onWidgetsRefreshRequested = onWidgetsRefreshRequested,
            onProgressChanged = onProgressChanged,
            onStartupUnblocked = onStartupUnblocked,
        )

        /** Default Android per-app locale synchronization via `AppCompatDelegate.setApplicationLocales`. */
        fun applyAppCompatLocalesSafely(sync: AndroidMigrationLocaleSync) {
            runCatching {
                AppCompatDelegate.setApplicationLocales(sync.appCompatLocales)
            }
        }
    }
}
