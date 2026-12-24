package com.bayaan.nativeapp.ui.settings

import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMigrationJournalEntry
import com.bayaan.core.ffi.FfiMigrationVerificationReport
import com.bayaan.core.ffi.FfiRnV2FullMigrationReport
import com.bayaan.nativeapp.analytics.BayaanAnalyticsCoordinator
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.migration.AndroidLegacyMigrationDiscovery
import com.bayaan.nativeapp.migration.AndroidLegacySandboxInventory
import com.bayaan.nativeapp.migration.AndroidMigrationDiagnosticsCard
import com.bayaan.nativeapp.migration.AndroidMigrationRequirement
import com.bayaan.nativeapp.migration.AndroidUpgradeFailure
import com.bayaan.nativeapp.migration.AndroidUpgradeMigrator
import com.bayaan.nativeapp.migration.AndroidUpgradeOutcome
import com.bayaan.nativeapp.migration.AndroidUpgradeResult
import com.bayaan.nativeapp.migration.AndroidUpgradeState
import com.bayaan.nativeapp.migration.formatMigrationCountTransition
import com.bayaan.nativeapp.migration.localizedMigrationFailureMessage
import com.bayaan.nativeapp.migration.localizedMigrationJournalStatus
import com.bayaan.nativeapp.migration.localizedMigrationStageLabel
import com.bayaan.nativeapp.migration.localizedVerificationCategoryLabel
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Outlives [MigrationPage]: the upgrade overlay replaces the page as soon as an import starts, and
 * an import owned by the page would then be cancelled.
 */
private val manualMigrationScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

/** Exactly one of [upgrade] (migrator) and [runnerReport] (legacy runner) is set. */
private class ManualMigrationOutcome(
    val inventory: AndroidLegacySandboxInventory,
    val upgrade: AndroidUpgradeResult? = null,
    val runnerReport: FfiRnV2FullMigrationReport? = null,
)

/**
 * Runs discovery, the idempotent import (also for Re-run Import) and the refresh of the settings
 * that depend on it. Cancelling the caller's `await()` does not stop the import.
 */
private fun startManualMigration(
    context: Context,
    migrator: AndroidUpgradeMigrator?,
    runner: LegacyMigrationRunner?,
    settingsBridge: RustSettingsBridge?,
    analytics: BayaanAnalyticsCoordinator?,
    ioDispatcher: CoroutineDispatcher,
): Deferred<Result<ManualMigrationOutcome>> = manualMigrationScope.async(ioDispatcher) {
    try {
        val inventory = AndroidLegacyMigrationDiscovery(context).discover()
        val outcome = if (migrator != null) {
            ManualMigrationOutcome(inventory, upgrade = migrator.runMigration(inventory))
        } else {
            ManualMigrationOutcome(
                inventory,
                runnerReport = runner?.migrateFullAndroid(inventory.paths)?.getOrThrow(),
            )
        }
        if (outcome.upgrade is AndroidUpgradeResult.Completed || outcome.runnerReport != null) {
            runCatching { settingsBridge?.refreshFromRust() }
            runCatching { analytics?.hydrateConsentFromRust() }
        }
        Result.success(outcome)
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (err: Throwable) {
        Result.failure(err)
    }
}

/**
 * Non-destructive RN v2 -> Rust `UserDb` migration diagnostics screen powered by
 * [AndroidUpgradeMigrator] and [AndroidMigrationDiagnosticsCard] over
 * [FfiRnV2FullMigrationReport], [FfiMigrationVerificationReport], and [FfiMigrationJournalEntry].
 */
@Composable
fun MigrationPage(
    runner: LegacyMigrationRunner?,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    hideBackButton: Boolean = false,
    upgradeMigrator: AndroidUpgradeMigrator? = null,
    settingsBridge: RustSettingsBridge? = null,
    analyticsCoordinator: BayaanAnalyticsCoordinator? = null,
    engine: BayaanEngine? = null,
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) {
    val context = LocalContext.current
    val app = context.applicationContext as? BayaanApplication
    val resolvedMigrator = upgradeMigrator ?: app?.upgradeMigrator
    val resolvedRunner = runner ?: app?.legacyMigrationRunner
    val resolvedSettingsBridge = settingsBridge ?: app?.settingsBridge
    val resolvedAnalytics = analyticsCoordinator ?: app?.analyticsCoordinator
    val resolvedEngine = engine ?: resolvedSettingsBridge?.engineOrNull() ?: app?.nativeEngine?.engine
    val strings = LocalBayaanStrings.current
    val isArabic = strings.isRtl
    val colors = Bayaan.colors
    val scope = rememberCoroutineScope()

    val migratorState by (resolvedMigrator?.state)?.collectAsStateWithLifecycle()
        ?: remember { mutableStateOf<AndroidUpgradeState>(AndroidUpgradeState.Idle) }

    var detectedStores by remember { mutableStateOf<List<LegacyStore>>(emptyList()) }
    var hasLegacyData by remember { mutableStateOf(false) }
    var isCompleted by remember { mutableStateOf(false) }
    var isVerified by remember { mutableStateOf(false) }
    var journal by remember { mutableStateOf<List<FfiMigrationJournalEntry>>(emptyList()) }
    var upgradeOutcome by remember(resolvedMigrator) {
        mutableStateOf<AndroidUpgradeOutcome?>(resolvedMigrator?.lastOutcome)
    }
    var fullReport by remember(resolvedMigrator) {
        mutableStateOf<FfiRnV2FullMigrationReport?>(resolvedMigrator?.lastOutcome?.report)
    }
    var verification by remember(resolvedMigrator) {
        mutableStateOf<FfiMigrationVerificationReport?>(resolvedMigrator?.lastOutcome?.verification)
    }
    var errorMessage by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }

    fun loc(en: String, ar: String): String = if (isArabic) ar else en

    suspend fun readVerified(): Boolean = withContext(ioDispatcher) {
        runCatching {
            resolvedEngine?.getPreference(AndroidUpgradeMigrator.PREF_ANDROID_VERIFICATION_STATE)?.trim()
        }.getOrNull() == AndroidUpgradeMigrator.VERIFICATION_STATE_VERIFIED
    }

    LaunchedEffect(migratorState, strings) {
        val current = migratorState
        if (current is AndroidUpgradeState.Completed) {
            upgradeOutcome = current.outcome
            fullReport = current.outcome.report
            verification = current.outcome.verification
            journal = current.outcome.journal
            isCompleted = true
            isVerified = true
            errorMessage = null
        } else if (current is AndroidUpgradeState.Failed) {
            errorMessage = localizedMigrationFailureMessage(current.failure, strings)
        }
    }

    fun refreshDiagnostics() {
        scope.launch {
            val inventory = withContext(ioDispatcher) {
                AndroidLegacyMigrationDiscovery(context).discover()
            }
            detectedStores = LegacyInventory.fromInventory(inventory)
            isVerified = readVerified() || resolvedMigrator?.lastOutcome != null
            if (resolvedMigrator != null) {
                val req = runCatching { resolvedMigrator.evaluateRequirement() }.getOrNull()
                hasLegacyData = req is AndroidMigrationRequirement.Required
                journal = runCatching { resolvedMigrator.loadJournal() }.getOrDefault(emptyList())
                resolvedMigrator.lastOutcome?.let { outcome ->
                    upgradeOutcome = outcome
                    fullReport = outcome.report
                    verification = outcome.verification
                }
                isCompleted = resolvedRunner?.isCompleted()
                    ?: (upgradeOutcome != null ||
                        journal.any { it.status == AndroidUpgradeMigrator.JOURNAL_STATUS_COMPLETED })
            } else {
                val r = resolvedRunner ?: return@launch
                hasLegacyData = r.hasLegacyData(inventory.paths)
                isCompleted = r.isCompleted()
                journal = r.journal()
            }
        }
    }

    LaunchedEffect(resolvedMigrator, resolvedRunner, context) {
        refreshDiagnostics()
    }

    val isActionBusy = busy || migratorState is AndroidUpgradeState.Migrating
    val canRunActions = resolvedMigrator != null || resolvedRunner != null

    SettingsSubPage(
        title = loc("Data Migration", "نقل البيانات"),
        onBack = onBack,
        hideBackButton = hideBackButton,
        modifier = modifier.testTag("settings_migration_page"),
    ) {
        // Overview status card
        SettingsSection(
            title = loc("Migration Status", "حالة النقل"),
            useTertiaryHeader = true,
        ) {
            SettingsRow(
                title = when {
                    isCompleted -> loc("Migration completed", "اكتمل نقل البيانات")
                    hasLegacyData -> loc("Legacy data detected", "تم العثور على بيانات سابقة")
                    else -> loc("No legacy data found", "لم يتم العثور على بيانات سابقة")
                },
                subtitle = when {
                    isCompleted -> loc(
                        "Your previous Bayaan v2 data has been imported safely into Rust UserDb.",
                        "تم استيراد بياناتك السابقة من بيان الإصدار ٢ بأمان إلى قاعدة البيانات الجديدة.",
                    )
                    hasLegacyData -> loc(
                        "Bookmarks, notes, highlights, playlists, listening history, and settings can be imported non-destructively.",
                        "يمكن استيراد العلامات المرجعية والملاحظات والتظليلات وقوائم التشغيل وسجل الاستماع والإعدادات دون حذف البيانات الأصلية.",
                    )
                    else -> loc(
                        "Original v2 stores are checked automatically without modifying or deleting them.",
                        "يتم فحص مخازن الإصدار ٢ تلقائياً دون تعديلها أو حذفها.",
                    )
                },
                icon = if (isCompleted) SettingsVectors.CheckCircle else SettingsVectors.RefreshCw,
                iconSize = 20.dp,
                iconTint = if (isCompleted) colors.readablePrimaryIcon else colors.text,
            )
            if (canRunActions) {
                GroupedDivider()
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    // A verified import is final: running it again only returns "not needed".
                    if (!(isCompleted && isVerified)) {
                        Button(
                            enabled = !isActionBusy,
                            onClick = {
                                busy = true
                                errorMessage = null
                                val run = startManualMigration(
                                    context = context.applicationContext,
                                    migrator = resolvedMigrator,
                                    runner = resolvedRunner,
                                    settingsBridge = resolvedSettingsBridge,
                                    analytics = resolvedAnalytics,
                                    ioDispatcher = ioDispatcher,
                                )
                                scope.launch {
                                    try {
                                        run.await().onSuccess { outcome ->
                                            detectedStores = LegacyInventory.fromInventory(outcome.inventory)
                                            when (val result = outcome.upgrade) {
                                                is AndroidUpgradeResult.Completed -> {
                                                    upgradeOutcome = result.outcome
                                                    fullReport = result.outcome.report
                                                    verification = result.outcome.verification
                                                    journal = result.outcome.journal
                                                    isCompleted = true
                                                    isVerified = true
                                                    errorMessage = null
                                                }
                                                is AndroidUpgradeResult.Failed -> {
                                                    errorMessage = localizedMigrationFailureMessage(result.failure, strings)
                                                }
                                                AndroidUpgradeResult.NotNeeded -> if (resolvedMigrator != null) {
                                                    isVerified = readVerified()
                                                    val ver = runCatching {
                                                        resolvedMigrator.verifyCurrentMigration(outcome.inventory.paths)
                                                    }.getOrNull()
                                                    if (ver != null) verification = ver
                                                    journal = runCatching {
                                                        resolvedMigrator.loadJournal()
                                                    }.getOrDefault(journal)
                                                    isCompleted = resolvedRunner?.isCompleted() ?: isCompleted
                                                }
                                                null -> if (resolvedRunner != null && outcome.runnerReport != null) {
                                                    fullReport = outcome.runnerReport
                                                    isCompleted = resolvedRunner.isCompleted()
                                                    journal = resolvedRunner.journal()
                                                    errorMessage = null
                                                }
                                            }
                                        }.onFailure { err ->
                                            errorMessage = localizedMigrationFailureMessage(
                                                failure = AndroidUpgradeFailure.MigrationFailed(
                                                    message = err.message ?: err.javaClass.simpleName,
                                                    cause = err,
                                                ),
                                                strings = strings,
                                            )
                                        }
                                    } finally {
                                        busy = false
                                    }
                                }
                            },
                            colors = ButtonDefaults.buttonColors(
                                containerColor = colors.text,
                                contentColor = colors.background,
                            ),
                            shape = RoundedCornerShape(10.dp),
                            modifier = Modifier
                                .weight(1f)
                                .testTag("migration_run_button"),
                        ) {
                            if (isActionBusy) {
                                CircularProgressIndicator(
                                    modifier = Modifier.size(16.dp),
                                    strokeWidth = 2.dp,
                                    color = colors.background,
                                )
                                Spacer(Modifier.width(8.dp))
                            }
                            Text(
                                text = if (isCompleted) {
                                    loc("Re-run Import", "إعادة الاستيراد")
                                } else {
                                    loc("Run Import", "بدء الاستيراد")
                                },
                                style = Bayaan.type.style(13.5f, FontWeight.SemiBold),
                            )
                        }
                    }

                    OutlinedButton(
                        enabled = !isActionBusy,
                        onClick = {
                            busy = true
                            errorMessage = null
                            scope.launch {
                                val paths = withContext(ioDispatcher) {
                                    LegacyInventory.buildAndroidMigrationPaths(context)
                                }
                                if (resolvedMigrator != null) {
                                    runCatching { resolvedMigrator.verifyCurrentMigration(paths) }
                                        .onSuccess { report ->
                                            verification = report
                                            journal = runCatching {
                                                resolvedMigrator.loadJournal()
                                            }.getOrDefault(journal)
                                        }
                                        .onFailure { err ->
                                            errorMessage = localizedMigrationFailureMessage(
                                                failure = AndroidUpgradeFailure.VerificationError(
                                                    detail = err.message ?: err.javaClass.simpleName,
                                                    cause = err,
                                                ),
                                                strings = strings,
                                            )
                                        }
                                } else if (resolvedRunner != null) {
                                    val res = resolvedRunner.verifyAndroidMigration(paths)
                                    res.onSuccess { report ->
                                        verification = report
                                        journal = resolvedRunner.journal()
                                    }.onFailure { err ->
                                        errorMessage = localizedMigrationFailureMessage(
                                            failure = AndroidUpgradeFailure.VerificationError(
                                                detail = err.message ?: err.javaClass.simpleName,
                                                cause = err,
                                            ),
                                            strings = strings,
                                        )
                                    }
                                }
                                busy = false
                            }
                        },
                        shape = RoundedCornerShape(10.dp),
                        modifier = Modifier
                            .weight(1f)
                            .testTag("migration_verify_button"),
                    ) {
                        Icon(
                            imageVector = SettingsVectors.DocCheck,
                            contentDescription = null,
                            tint = colors.text,
                            modifier = Modifier.size(16.dp),
                        )
                        Spacer(Modifier.width(6.dp))
                        Text(
                            text = loc("Verify", "تحقق"),
                            style = Bayaan.type.style(13.5f, FontWeight.SemiBold),
                            color = colors.text,
                        )
                    }
                }
            }
        }

        if (!errorMessage.isNullOrBlank()) {
            Spacer(Modifier.height(10.dp))
            Surface(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp)
                    .testTag("migration_error_banner"),
                shape = RoundedCornerShape(12.dp),
                color = SettingsTokens.DestructiveRed.copy(alpha = 0.12f),
            ) {
                Row(
                    modifier = Modifier.padding(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Icon(
                        imageVector = SettingsVectors.AlertCircle,
                        contentDescription = null,
                        tint = SettingsTokens.DestructiveRed,
                        modifier = Modifier.size(18.dp),
                    )
                    Text(
                        text = errorMessage.orEmpty(),
                        style = Bayaan.type.style(13f, FontWeight.Medium),
                        color = SettingsTokens.DestructiveRed,
                    )
                }
            }
        }

        // Verified 10-stage diagnostics card powered directly by AndroidUpgradeOutcome
        upgradeOutcome?.let { outcome ->
            Spacer(Modifier.height(12.dp))
            AndroidMigrationDiagnosticsCard(
                outcome = outcome,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
        }

        // Full Rust FfiRnV2FullMigrationReport breakdown
        fullReport?.let { report ->
            val totalFormatted = strings.formatNumber(report.totalRecordsImported())
            SettingsSection(
                title = loc("Import Report ($totalFormatted records)", "تقرير الاستيراد ($totalFormatted سجل)"),
                useTertiaryHeader = true,
                modifier = Modifier.testTag("migration_full_report_section"),
            ) {
                val rows = listOf(
                    strings.get("common:terms.bookmarks") to report.bookmarksImported.toInt(),
                    strings.get("collection:collectionScreen.notes") to report.notesImported.toInt(),
                    loc("Highlights", "التظليلات") to report.highlightsImported.toInt(),
                    strings.get("common:terms.playlists") to report.playlistsImported.toInt(),
                    loc("Playlist items", "عناصر قوائم التشغيل") to report.playlistItemsImported.toInt(),
                    loc("Reading progress", "تقدّم القراءة") to report.readingProgressImported.toInt(),
                    loc("Listening history", "سجل الاستماع") to report.listeningHistoryImported.toInt(),
                    strings.get("collection:favoriteRecitersScreen.title") to report.favoriteRecitersImported.toInt(),
                    strings.get("collection:collectionScreen.loved") to report.favoriteSurahsImported.toInt(),
                    loc("Favorite adhkar", "الأذكار المفضلة") to report.favoriteAdhkarImported.toInt(),
                    loc("Tasbih counts", "عدادات التسبيح") to report.tasbihCountsImported.toInt(),
                    strings.get("common:terms.uploads") to report.userUploadsImported.toInt(),
                    strings.get("common:terms.downloads") to report.downloadsImported.toInt(),
                    loc("Preferences", "التفضيلات") to report.preferencesImported.toInt(),
                    loc("Cached timestamps", "التوقيتات المخزّنة") to report.timestampsCachedSurahsImported.toInt(),
                    strings.get("common:terms.translations") to report.translationEditionsImported.toInt(),
                    strings.get("common:terms.tafaseer") to report.tafaseerEditionsImported.toInt(),
                    loc("Search history", "سجل البحث") to report.searchHistoryImported.toInt(),
                    loc("Reciter merges applied", "عمليات دمج القرّاء") to report.reciterMergesApplied.toInt(),
                    loc("Widget tasbeeh drained", "تسبيحات الأدوات المستوردة") to report.widgetPendingTasbeehDrained.toInt(),
                    loc("Skipped invalid", "العناصر غير الصالحة المتخطاة") to report.skippedInvalid.toInt(),
                )
                rows.forEachIndexed { idx, (label, count) ->
                    SettingsRow(
                        title = label,
                        value = strings.formatNumber(count),
                    )
                    if (idx < rows.lastIndex) GroupedDivider()
                }
            }
        }

        // Verification Report
        verification?.let { ver ->
            // Verification compares the untouched old files with the live library, so deleting
            // something after a verified import lowers a count without anything being wrong.
            val removedSinceImport = isVerified && onlyItemsRemovedSinceImport(ver)
            SettingsSection(
                title = when {
                    ver.passed -> loc("Verification Passed", "نجح التحقق")
                    removedSinceImport -> loc("Changed Since Import", "تغييرات بعد الاستيراد")
                    else -> loc("Verification Mismatches", "فروقات في التحقق")
                },
                useTertiaryHeader = true,
                modifier = Modifier.testTag("migration_verification_section"),
            ) {
                if (removedSinceImport) {
                    SettingsRow(
                        title = loc("Items removed since the import", "أُزيلت عناصر منذ الاستيراد"),
                        subtitle = loc(
                            "Some counts are now lower than in your old files. Nothing went wrong.",
                            "أصبحت بعض الأعداد أقل مما في ملفاتك السابقة، ولم يحدث أي خطأ.",
                        ),
                    )
                    GroupedDivider()
                }
                SettingsRow(
                    title = loc("Journal stages", "مراحل السجل"),
                    value = "${strings.formatNumber(ver.journalStagesCompleted.toLong())}/${strings.formatNumber(ver.journalStagesTotal.toLong())}",
                )
                GroupedDivider()
                SettingsRow(
                    title = loc("Verification checksum", "بصمة التحقق"),
                    subtitle = ver.verificationChecksum,
                )
                GroupedDivider()
                val mp3Count = strings.formatNumber(ver.mediaContinuity.downloadedMp3FilesFound.toLong())
                val qcfCount = strings.formatNumber(ver.mediaContinuity.qcfV4FontsPreserved.toLong())
                val uploadCount = strings.formatNumber(ver.mediaContinuity.userRecitationFilesFound.toLong())
                val partCount = strings.formatNumber(ver.mediaContinuity.stalePartFilesDetected.toLong())
                val uploadsLabel = strings.get("common:terms.uploads")
                SettingsRow(
                    title = loc("Media continuity", "استمرارية الوسائط"),
                    subtitle = loc(
                        "Audio MP3s: $mp3Count · QCF v4 fonts: $qcfCount · $uploadsLabel: $uploadCount · Stale .part: $partCount",
                        "ملفات الصوت: $mp3Count · خطوط المصحف: $qcfCount · $uploadsLabel: $uploadCount · ملفات غير مكتملة: $partCount",
                    ),
                )
                ver.categories.forEach { cat ->
                    GroupedDivider()
                    val removed = removedSinceImport && !cat.passed
                    SettingsRow(
                        title = localizedVerificationCategoryLabel(cat.category, strings),
                        subtitle = localizeMigrationNote(
                            if (removed) NOTE_ROWS_REMOVED else cat.note,
                            cat.passed || removed,
                            isArabic,
                        ),
                        value = formatMigrationCountTransition(
                            sourceCount = cat.sourceCount.toLong(),
                            migratedCount = cat.migratedCount.toLong(),
                            strings = strings,
                        ),
                        destructive = !cat.passed && !removed,
                    )
                }
            }
        }

        // Detected legacy stores on disk
        if (detectedStores.isNotEmpty()) {
            SettingsSection(
                title = loc("Detected Legacy Stores", "المخازن السابقة المكتشفة"),
                useTertiaryHeader = true,
            ) {
                detectedStores.forEachIndexed { idx, store ->
                    SettingsRow(
                        title = store.label,
                        subtitle = store.localizedDescription(isArabic),
                        icon = SettingsVectors.Database,
                        iconSize = 20.dp,
                        value = StorageCalculator.formatBytesLocalized(
                            bytes = store.sizeBytes.coerceAtLeast(0L).toULong(),
                            engine = resolvedEngine,
                            strings = strings,
                        ),
                    )
                    if (idx < detectedStores.lastIndex) GroupedDivider()
                }
            }
        }

        // Journal entries
        if (journal.isNotEmpty()) {
            SettingsSection(
                title = loc("Migration Journal", "سجل النقل"),
                useTertiaryHeader = true,
            ) {
                journal.forEachIndexed { idx, entry ->
                    val rowsCount = strings.formatNumber(entry.rowsImported.toLong())
                    val schemaVer = strings.formatNumber(entry.schemaVersion.toLong())
                    SettingsRow(
                        title = localizedMigrationStageLabel(entry.stage, strings),
                        subtitle = loc(
                            "v$schemaVer · $rowsCount rows · ${entry.checksum.take(12)}",
                            "إصدار $schemaVer · $rowsCount صف · ${entry.checksum.take(12)}",
                        ),
                        value = localizedMigrationJournalStatus(entry.status, isArabic),
                    )
                    if (idx < journal.lastIndex) GroupedDivider()
                }
            }
        }
    }
}

/** Rust's note on a category that verified although rows are gone. */
private const val NOTE_ROWS_REMOVED = "rows removed after the import"

/** Whether every failure in [report] is a category that now holds fewer rows than the old files. */
internal fun onlyItemsRemovedSinceImport(report: FfiMigrationVerificationReport): Boolean {
    val failed = report.categories.filterNot { it.passed }
    return !report.passed &&
        failed.isNotEmpty() &&
        failed.all { it.migratedCount < it.sourceCount } &&
        // Anything else Rust reports (journal, unmerged reciters) stays a failure.
        report.mismatches.size <= failed.size
}

/** Localizes technical Rust category verification notes so English diagnostics never leak in Arabic RTL. */
internal fun localizeMigrationNote(rawNote: String?, passed: Boolean, isArabic: Boolean): String? {
    val trimmed = rawNote?.trim()?.takeIf { it.isNotBlank() } ?: return null
    if (trimmed == NOTE_ROWS_REMOVED) {
        return if (isArabic) "أُزيلت عناصر منذ الاستيراد" else "Items removed since the import"
    }
    if (!isArabic) return trimmed
    return if (passed) null else "عدم تطابق في عدد السجلات"
}
