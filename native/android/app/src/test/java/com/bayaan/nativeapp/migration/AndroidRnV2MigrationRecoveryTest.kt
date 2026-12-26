// @ai-generated
package com.bayaan.nativeapp.migration

import android.app.Application
import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.BayaanEngineObserver
import com.bayaan.core.ffi.FfiAndroidMigrationPaths
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiMigrationVerificationReport
import com.bayaan.core.ffi.FfiRnV2FullMigrationReport
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Migrations that are interrupted, cancelled or fail their verification. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class AndroidRnV2MigrationRecoveryTest : AndroidRnV2MigrationTestBase() {

    // ── 3. Crash-Interrupted Mid-Stage Cancellation & Seamless Resume ────────

    @Test
    fun crashInterruptedMidStageCancellationAndSeamlessResumeProducesIdenticalChecksum() = runBlocking {
        val sandbox = seedFullAndroidSandbox(context)
        val hashesBefore = computeSha256Map(sandbox.allImmutableLegacyFiles)
        val assetsDir = tempFolder.newFolder("bayaan_data_crash")

        val discovery = AndroidLegacyMigrationDiscovery(
            AndroidSandboxRoots.fromContext(context, systemLocalesProvider = { listOf("en-US") }),
        )
        val preDrainInventory = discovery.discover()

        // Baseline uninterrupted run (with drainLiveWidgetQueues = false so live prefs stay intact for crash run)
        val baselineDb = File(tempFolder.newFolder("v4_db_baseline"), "bayaan_user.db")
        val baselineChecksum = withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = baselineDb.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { baselineEngine ->
            val baselineMigrator = AndroidUpgradeMigrator(
                engine = UniFfiAndroidMigrationBridge(baselineEngine),
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                drainLiveWidgetQueues = false,
                localeApplier = {},
            )
            val res = baselineMigrator.migrateIfNeeded()
            assertTrue(res is AndroidUpgradeResult.Completed)
            (res as AndroidUpgradeResult.Completed).outcome.verification.verificationChecksum
        }

        val resumedDb = File(tempFolder.newFolder("v4_db_resumed"), "bayaan_user.db")

        // Pass 1: Cancel mid-flight right after stage 5 commits via BayaanEngineObserver + FfiCancellationToken
        val widgetRefreshOnCancel = AtomicInteger(0)
        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = resumedDb.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine1 ->
            val cancelToken = FfiCancellationToken()
            engine1.setObserver(
                object : BayaanEngineObserver {
                    override fun onEngineEvent(event: FfiEngineEvent) {
                        if (event is FfiEngineEvent.MigrationProgress && event.completedStages == 5u) {
                            cancelToken.cancel()
                        }
                    }
                },
            )
            try {
                val migrator1 = AndroidUpgradeMigrator(
                    engine = UniFfiAndroidMigrationBridge(engine1),
                    discovery = discovery,
                    ioDispatcher = Dispatchers.Unconfined,
                    mainDispatcher = Dispatchers.Unconfined,
                    localeApplier = {},
                    onWidgetsRefreshRequested = { widgetRefreshOnCancel.incrementAndGet() },
                )

                val cancelledResult = migrator1.migrateIfNeeded(cancelToken = cancelToken)
                assertTrue("Expected Failed(Cancelled), got $cancelledResult", cancelledResult is AndroidUpgradeResult.Failed)
                val failure = (cancelledResult as AndroidUpgradeResult.Failed).failure
                assertTrue("Expected Cancelled failure, got $failure", failure is AndroidUpgradeFailure.Cancelled)
                assertEquals(5, (failure as AndroidUpgradeFailure.Cancelled).completedStages)

                assertFalse(engine1.isRnV2MigrationCompleted())
                assertEquals(5, engine1.listMigrationJournal().size)
                assertFalse(engine1.verifyAndroidRnV2Migration(preDrainInventory.paths).passed)

                // CRITICAL: Pending widget queue MUST NOT be cleared on failed/cancelled migration!
                val livePrefs = context.getSharedPreferences(
                    AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
                    Context.MODE_PRIVATE,
                )
                assertTrue("pendingTasbeeh must survive crash/cancel", livePrefs.contains("pendingTasbeeh"))
                assertEquals(CONFIG_42_JSON, livePrefs.getString("config.42", null))
                assertEquals(0, widgetRefreshOnCancel.get())
            } finally {
                engine1.clearObserver()
            }
        }

        // Pass 2: Simulate cold process relaunch on the SAME WAL UserDb and resume seamlessly!
        val widgetRefreshOnResume = AtomicInteger(0)
        val localeSyncedOnResume = CopyOnWriteArrayList<AndroidMigrationLocaleSync>()
        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = resumedDb.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine2 ->
            val migrator2 = AndroidUpgradeMigrator(
                engine = UniFfiAndroidMigrationBridge(engine2),
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                localeApplier = {},
                onLocaleSynced = { localeSyncedOnResume += it },
                onWidgetsRefreshRequested = { widgetRefreshOnResume.incrementAndGet() },
            )

            val resumedResult = migrator2.migrateIfNeeded()
            assertTrue("Expected Completed on resume, got $resumedResult", resumedResult is AndroidUpgradeResult.Completed)
            val resumedOutcome = (resumedResult as AndroidUpgradeResult.Completed).outcome

            // Already-committed stages 1..=5 report 0 duplicate imports!
            assertEquals(0u, resumedOutcome.report.bookmarksImported)
            assertEquals(0u, resumedOutcome.report.playlistsImported)
            assertEquals(0u, resumedOutcome.report.favoriteAdhkarImported)
            assertEquals(0u, resumedOutcome.report.userUploadsImported)
            assertEquals(0u, resumedOutcome.report.recitationTakesImported)

            // Remaining stages 6..=10 imported cleanly!
            assertEquals(1u, resumedOutcome.report.timestampsCachedSurahsImported)
            assertEquals(1u, resumedOutcome.report.tafaseerEditionsImported)
            assertEquals(2u, resumedOutcome.report.downloadsImported)
            assertEquals(1u, resumedOutcome.report.widgetPendingTasbeehDrained)

            // Verified state & checksum are 100% IDENTICAL to uninterrupted baseline!
            assertTrue(resumedOutcome.verification.passed)
            assertEquals(10u, resumedOutcome.verification.journalStagesCompleted)
            assertEquals(baselineChecksum, resumedOutcome.verification.verificationChecksum)

            // Post-verification widget drain, config preservation, locale sync & widget refresh all ran!
            val livePrefs = context.getSharedPreferences(
                AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
                Context.MODE_PRIVATE,
            )
            assertFalse(livePrefs.contains("pendingTasbeeh"))
            assertEquals(CONFIG_42_JSON, livePrefs.getString("config.42", null))
            assertEquals(1, widgetRefreshOnResume.get())
            assertEquals(AppLanguageChoice.AR, localeSyncedOnResume.single().choice)

            // 100% of original legacy RN files remain byte-identical!
            assertEquals(hashesBefore, computeSha256Map(sandbox.allImmutableLegacyFiles))
        }
    }

    // ── 7. Verification-Failure Retry, Cold-Relaunch Recovery & Side-Effect-Free Probe ─

    @Test
    fun verificationFailureRetryAndColdRelaunchNeverBypassIntoNotNeeded() = runBlocking {
        seedFullAndroidSandbox(context)
        val assetsDir = tempFolder.newFolder("bayaan_data_verfail")
        val userDbFile = File(tempFolder.newFolder("v4_db_verfail"), "bayaan_user.db")

        val discovery = AndroidLegacyMigrationDiscovery(
            AndroidSandboxRoots.fromContext(context, systemLocalesProvider = { listOf("en-US") }),
        )

        // Sub-case A: Stage 10 commits `migration_v2_full_completed = '1'`, then verification returns passed=false.
        // Tapping Retry (`migrateIfNeeded()`) MUST re-verify, drain widgets, sync locale, and fire hooks!
        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine ->
            val failNextVerify = AtomicBoolean(true)
            val realBridge = UniFfiAndroidMigrationBridge(engine)
            val faultInjectingBridge = object : AndroidMigrationEngineBridge by realBridge {
                override fun verifyAndroidRnV2Migration(
                    paths: FfiAndroidMigrationPaths,
                ): FfiMigrationVerificationReport {
                    val actual = realBridge.verifyAndroidRnV2Migration(paths)
                    return if (failNextVerify.compareAndSet(true, false)) {
                        actual.copy(
                            passed = false,
                            mismatches = listOf("injected verification mismatch after stage 10 commit"),
                        )
                    } else {
                        actual
                    }
                }
            }

            val completedCallbacks = AtomicInteger(0)
            val widgetRefreshCalls = AtomicInteger(0)
            val syncedLocales = CopyOnWriteArrayList<AndroidMigrationLocaleSync>()

            val migrator = AndroidUpgradeMigrator(
                engine = faultInjectingBridge,
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                localeApplier = {},
                onLocaleSynced = { syncedLocales += it },
                onMigrationCompleted = { completedCallbacks.incrementAndGet() },
                onWidgetsRefreshRequested = { widgetRefreshCalls.incrementAndGet() },
            )

            // Pass 1: Stage 10 commits in Rust, then verification fails!
            val first = migrator.migrateIfNeeded()
            assertTrue("Expected Failed(VerificationFailed), got $first", first is AndroidUpgradeResult.Failed)
            assertTrue((first as AndroidUpgradeResult.Failed).failure is AndroidUpgradeFailure.VerificationFailed)
            assertTrue(migrator.state.value is AndroidUpgradeState.Failed)
            assertTrue("Stage 10 already committed in Rust", engine.isRnV2MigrationCompleted())
            assertEquals(
                AndroidUpgradeMigrator.VERIFICATION_STATE_PENDING,
                engine.getPreference(AndroidUpgradeMigrator.PREF_ANDROID_VERIFICATION_STATE),
            )
            assertEquals(0, completedCallbacks.get())
            assertEquals(0, widgetRefreshCalls.get())
            assertTrue(syncedLocales.isEmpty())

            // Pending widget queues MUST remain intact after verification failure!
            val livePrefs = context.getSharedPreferences(
                AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
                Context.MODE_PRIVATE,
            )
            assertTrue("pendingTasbeeh must survive verification failure", livePrefs.contains("pendingTasbeeh"))
            assertTrue("pendingEvents must survive verification failure", livePrefs.contains("pendingEvents"))

            // Side-effect-free probe check: calling evaluateRequirement() while Failed/Migrating
            // must NEVER mutate `_state` into NotNeeded!
            val reqAfterFail = migrator.evaluateRequirement()
            assertTrue(
                "Pending verification must report Required, got $reqAfterFail",
                reqAfterFail is AndroidMigrationRequirement.Required,
            )
            assertTrue("evaluateRequirement must not clobber Failed state", migrator.state.value is AndroidUpgradeState.Failed)

            // Simulate MainActivity's Retry (`migrateIfNeeded()`): MUST NOT short-circuit to NotNeeded!
            val retryResult = migrator.migrateIfNeeded()
            assertTrue("Retry must complete cleanly, got $retryResult", retryResult is AndroidUpgradeResult.Completed)
            val retryOutcome = (retryResult as AndroidUpgradeResult.Completed).outcome
            assertTrue(retryOutcome.verification.passed)
            assertEquals(
                AndroidUpgradeMigrator.VERIFICATION_STATE_VERIFIED,
                engine.getPreference(AndroidUpgradeMigrator.PREF_ANDROID_VERIFICATION_STATE),
            )
            // Even though Stage 9 already committed in Pass 1, Retry drains pending widget queues!
            assertFalse("pendingTasbeeh must be drained after verified Retry", livePrefs.contains("pendingTasbeeh"))
            assertTrue("pendingEvents stay queued for the widget sync", livePrefs.contains("pendingEvents"))
            assertEquals(CONFIG_42_JSON, livePrefs.getString("config.42", null))
            assertEquals(1, completedCallbacks.get())
            assertEquals(1, widgetRefreshCalls.get())
            assertEquals(AppLanguageChoice.AR, syncedLocales.single().choice)

            // Now that verification passed & marker is "verified", cold-launch probe is fast-path NotNeeded!
            assertEquals(AndroidMigrationRequirement.NotNeeded, migrator.probeRequirement())
            assertEquals(AndroidUpgradeResult.NotNeeded, migrator.migrateIfNeeded())

            // @ai-start
            // An explicit rerun leaves the verified import alone: verifying it again would fail as
            // soon as the user had deleted an imported item.
            assertEquals(AndroidUpgradeResult.NotNeeded, migrator.rerunMigration())
            assertEquals(1, completedCallbacks.get())
            // @ai-end
        }

        // Sub-case B: Cold process kill & relaunch after Stage-10-committed VerificationFailed.
        val relaunchDb = File(tempFolder.newFolder("v4_db_verfail_relaunch"), "bayaan_user.db")
        context.getSharedPreferences(AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString("pendingTasbeeh", PENDING_TASBEEH_JSON)
            .putString("config.42", CONFIG_42_JSON)
            .commit()

        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = relaunchDb.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine1 ->
            val real1 = UniFfiAndroidMigrationBridge(engine1)
            val alwaysFailVerify = object : AndroidMigrationEngineBridge by real1 {
                override fun verifyAndroidRnV2Migration(
                    paths: FfiAndroidMigrationPaths,
                ): FfiMigrationVerificationReport = real1.verifyAndroidRnV2Migration(paths).copy(
                    passed = false,
                    mismatches = listOf("forced verify failure before kill"),
                )
            }
            val migrator1 = AndroidUpgradeMigrator(
                engine = alwaysFailVerify,
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                localeApplier = {},
            )
            assertTrue(migrator1.migrateIfNeeded() is AndroidUpgradeResult.Failed)
            assertTrue(engine1.isRnV2MigrationCompleted())
        }

        // Fresh process / fresh AndroidUpgradeMigrator instance on the SAME WAL UserDb:
        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = relaunchDb.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine2 ->
            val migrator2 = AndroidUpgradeMigrator(
                engine = UniFfiAndroidMigrationBridge(engine2),
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                localeApplier = {},
            )

            // Cold-launch synchronous probe MUST detect pending verification and block Frame 0!
            val coldReq = migrator2.probeAndPrepareOnColdLaunch()
            assertTrue(
                "Cold relaunch after verification failure MUST require recovery, got $coldReq",
                coldReq is AndroidMigrationRequirement.Required,
            )
            assertTrue(
                "probeAndPrepareOnColdLaunch must synchronously set Migrating before Frame 0",
                migrator2.state.value is AndroidUpgradeState.Migrating,
            )

            // Verify concurrent read-only evaluateRequirement() during Migrating does not clobber state
            migrator2.evaluateRequirement()
            assertTrue(migrator2.state.value is AndroidUpgradeState.Migrating)

            val recovered = migrator2.runMigration((coldReq as AndroidMigrationRequirement.Required).inventory)
            assertTrue("Cold relaunch recovery must pass, got $recovered", recovered is AndroidUpgradeResult.Completed)
            assertTrue((recovered as AndroidUpgradeResult.Completed).outcome.verification.passed)
            assertEquals(
                AndroidUpgradeMigrator.VERIFICATION_STATE_VERIFIED,
                engine2.getPreference(AndroidUpgradeMigrator.PREF_ANDROID_VERIFICATION_STATE),
            )
            assertFalse(
                context.getSharedPreferences(AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME, Context.MODE_PRIVATE)
                    .contains("pendingTasbeeh"),
            )
        }
    }

    // ── 11. Coroutine Cancellation Exits Migrating Cleanly & Recovers on Retry (`R3-MAJOR-2`) ─

    @Test
    fun coroutineCancellationCancelsTokenExitsMigratingStateAndRecoversOnRetry() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        seedFullAndroidSandbox(context)
        val assetsDir = tempFolder.newFolder("bayaan_data_cancel_coroutine")
        val userDbFile = File(tempFolder.newFolder("v4_db_cancel_coroutine"), "bayaan_user.db")

        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine ->
            runBlocking {
                val enteredMigration = java.util.concurrent.CountDownLatch(1)
                val allowMigrationReturn = java.util.concurrent.CountDownLatch(1)
                val tokenCancelled = AtomicBoolean(false)
                val shouldBlockOnce = AtomicBoolean(true)
                val delegate = UniFfiAndroidMigrationBridge(engine)
                val blockingBridge = object : AndroidMigrationEngineBridge by delegate {
                    override fun migrateAndroidRnV2(
                        paths: FfiAndroidMigrationPaths,
                        cancel: FfiCancellationToken?,
                    ): FfiRnV2FullMigrationReport {
                        if (shouldBlockOnce.compareAndSet(true, false)) {
                            enteredMigration.countDown()
                            allowMigrationReturn.await(5, java.util.concurrent.TimeUnit.SECONDS)
                            tokenCancelled.set(cancel?.isCancelled() == true)
                            throw kotlinx.coroutines.CancellationException("Simulated caller scope cancellation")
                        }
                        return delegate.migrateAndroidRnV2(paths, cancel)
                    }
                }

                val discovery = AndroidLegacyMigrationDiscovery(context)
                val migrator = AndroidUpgradeMigrator(
                    engine = blockingBridge,
                    discovery = discovery,
                    ioDispatcher = Dispatchers.IO,
                    mainDispatcher = Dispatchers.Unconfined,
                    drainLiveWidgetQueues = false,
                    localeApplier = {},
                )

                val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
                val job = scope.launch {
                    migrator.runMigration(discovery.discover())
                }
                assertTrue("Expected migration to enter Rust FFI call", enteredMigration.await(5, java.util.concurrent.TimeUnit.SECONDS))
                job.cancel()
                allowMigrationReturn.countDown()
                job.join()
                scope.cancel()

                assertTrue("Coroutine cancellation must cooperatively cancel FfiCancellationToken", tokenCancelled.get())
                val stateAfterCancel = migrator.state.value
                assertTrue(
                    "Cancelled migration must NEVER deadlock in Migrating; expected Failed(Cancelled), got $stateAfterCancel",
                    stateAfterCancel is AndroidUpgradeState.Failed &&
                        stateAfterCancel.failure is AndroidUpgradeFailure.Cancelled,
                )

                // Retry recovers cleanly into Completed.
                val retryResult = migrator.retryMigration()
                assertTrue("Expected retryMigration() to complete cleanly, got $retryResult", retryResult is AndroidUpgradeResult.Completed)
                assertTrue(migrator.state.value is AndroidUpgradeState.Completed)
            }
        }
    }
}
