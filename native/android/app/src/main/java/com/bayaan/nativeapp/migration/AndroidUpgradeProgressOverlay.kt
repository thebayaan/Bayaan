package com.bayaan.nativeapp.migration

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.RootColors

/**
 * Lightweight Material 3 full-screen upgrade overlay shown only during the brief off-main-thread
 * Android RN v2 -> native Rust `UserDb` migration window before UI stores hydrate.
 *
 * Visual & behavioral parity contract (`origin/develop@e7495f2e` Android + `VISUAL_SPEC_M8_M9_ANDROID.json`):
 * - Early-returns without rendering an opaque overlay when [state] is `Idle` or `NotNeeded`.
 * - Exact `origin/develop` `RootColors` (`#F4F3EC` light / `#07121A` dark) & monochrome ink.
 * - Continuous symmetric rounded pill progress bar (zero Material 3 cutout gap, zero stop dot,
 *   identical LTR/RTL fill symmetry via `Alignment.CenterStart`).
 * - Genuine locale-aware `Manrope` / `IBMPlexSansArabic` typography via [Bayaan.type], tabular
 *   numerals (`tnum`), and Rust `bayaan-i18n` localized strings & Arabic-Indic digits (`٠..٩`).
 *
 * [onContinue] opens the app without the import when retrying does not help.
 */
@Composable
fun AndroidUpgradeProgressOverlay(
    state: AndroidUpgradeState,
    onRetry: () -> Unit = {},
    modifier: Modifier = Modifier,
    onContinue: (() -> Unit)? = null,
) {
    // Offered only after a retry failed too, so a passing error does not cost the user the import.
    var hasRetried by rememberSaveable { mutableStateOf(false) }
    if (state is AndroidUpgradeState.Idle || state is AndroidUpgradeState.NotNeeded) {
        return
    }

    val colors = Bayaan.colors
    val type = Bayaan.type
    val isArabic = LocalBayaanStrings.current.language == LanguageCode.AR
    val bgColor = if (colors.isDark) RootColors.DarkBackground else RootColors.LightBackground
    val primaryInk = if (colors.isDark) RootColors.DarkText else RootColors.LightText
    val secondaryInk = if (colors.isDark) RootColors.DarkSecondary else RootColors.LightSecondary

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(bgColor)
            .padding(horizontal = 32.dp)
            .semantics { testTag = "android-upgrade-progress-overlay" },
        contentAlignment = Alignment.Center,
    ) {
        Column(
            // Large text on a short screen must not push the way out of a failed upgrade off it.
            modifier = Modifier
                .widthIn(max = 320.dp)
                .verticalScroll(rememberScrollState()),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            when (state) {
                is AndroidUpgradeState.Migrating -> {
                    val clampedCompleted = state.completedStages.coerceIn(0, state.totalStages.coerceAtLeast(1))
                    val progress = state.progressFraction.coerceIn(0f, 1f)

                    // Continuous rounded pill track + fill matching `origin/develop` Android
                    // progress bars (zero cutout gap, zero stop dot, symmetric LTR/RTL mirroring).
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(6.dp)
                            .clip(RoundedCornerShape(3.dp))
                            .background(primaryInk.copy(alpha = 0.14f))
                            .semantics {
                                testTag = "android-upgrade-progress-bar"
                                progressBarRangeInfo = ProgressBarRangeInfo(
                                    current = progress,
                                    range = 0f..1f,
                                )
                            },
                        contentAlignment = Alignment.CenterStart,
                    ) {
                        if (progress > 0f) {
                            Box(
                                modifier = Modifier
                                    .fillMaxHeight()
                                    .fillMaxWidth(progress)
                                    .clip(RoundedCornerShape(3.dp))
                                    .background(primaryInk),
                            )
                        }
                    }
                    Spacer(modifier = Modifier.height(18.dp))
                    Text(
                        text = if (isArabic) "جارٍ تحديث مكتبتك…" else "Updating your library…",
                        style = type.style(size = 16f, weight = FontWeight.SemiBold),
                        color = primaryInk,
                        textAlign = TextAlign.Center,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (state.totalStages > 0) {
                        Spacer(modifier = Modifier.height(6.dp))
                        Text(
                            text = "${bayaanNumber(clampedCompleted)} / ${bayaanNumber(state.totalStages)}",
                            style = type.style(size = 13f, weight = FontWeight.Normal)
                                .copy(fontFeatureSettings = "tnum"),
                            color = secondaryInk,
                            textAlign = TextAlign.Center,
                            maxLines = 1,
                        )
                    }
                }

                is AndroidUpgradeState.Failed -> {
                    Text(
                        text = bayaanString("common:status.error"),
                        style = type.style(size = 17f, weight = FontWeight.SemiBold),
                        color = primaryInk,
                        textAlign = TextAlign.Center,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Spacer(modifier = Modifier.height(8.dp))
                    Text(
                        text = localizedFailureMessage(state.failure, isArabic = isArabic),
                        style = type.style(size = 13f, weight = FontWeight.Normal, lineHeight = 18f)
                            .copy(fontFeatureSettings = "tnum"),
                        color = secondaryInk,
                        textAlign = TextAlign.Center,
                    )
                    Spacer(modifier = Modifier.height(20.dp))
                    Button(
                        onClick = {
                            hasRetried = true
                            onRetry()
                        },
                        modifier = Modifier.semantics { testTag = "android-upgrade-retry-button" },
                        shape = RoundedCornerShape(12.dp),
                        colors = ButtonDefaults.buttonColors(
                            containerColor = primaryInk,
                            contentColor = bgColor,
                        ),
                    ) {
                        Text(
                            text = bayaanString("common:actions.retry"),
                            style = type.style(size = 14f, weight = FontWeight.SemiBold),
                            maxLines = 1,
                        )
                    }
                    if (onContinue != null && hasRetried) {
                        Spacer(modifier = Modifier.height(8.dp))
                        TextButton(
                            onClick = onContinue,
                            modifier = Modifier.semantics { testTag = "android-upgrade-continue-button" },
                            colors = ButtonDefaults.textButtonColors(contentColor = secondaryInk),
                        ) {
                            Text(
                                text = bayaanString("native:upgrade.continueWithoutOldData"),
                                style = type.style(size = 14f, weight = FontWeight.SemiBold),
                                textAlign = TextAlign.Center,
                            )
                        }
                        Spacer(modifier = Modifier.height(4.dp))
                        Text(
                            text = bayaanString("native:upgrade.continueHint"),
                            style = type.style(size = 12f, weight = FontWeight.Normal, lineHeight = 17f),
                            color = secondaryInk,
                            textAlign = TextAlign.Center,
                        )
                    }
                }

                is AndroidUpgradeState.Completed -> {
                    Text(
                        text = bayaanString("common:actions.done"),
                        style = type.style(size = 16f, weight = FontWeight.SemiBold),
                        color = primaryInk,
                        textAlign = TextAlign.Center,
                        maxLines = 1,
                    )
                }

                AndroidUpgradeState.Idle,
                AndroidUpgradeState.NotNeeded,
                -> Unit
            }
        }
    }
}

@Composable
internal fun localizedFailureMessage(
    failure: AndroidUpgradeFailure,
    isArabic: Boolean,
): String {
    val strings = LocalBayaanStrings.current
    return localizedMigrationFailureMessage(
        failure = failure,
        isArabic = isArabic,
        formatNumber = { value -> strings.formatNumber(value) },
        translate = { key -> strings.get(key) },
    )
}

/**
 * Shared EN/AR localized failure message formatter over [AndroidUpgradeFailure] using Rust
 * `bayaan-i18n` localized digits (`٠..٩` in Arabic). Suitable for both Compose trees and
 * coroutine/event handlers in Settings diagnostics.
 */
internal fun localizedMigrationFailureMessage(
    failure: AndroidUpgradeFailure,
    strings: BayaanStrings,
): String = localizedMigrationFailureMessage(
    failure = failure,
    isArabic = strings.language == LanguageCode.AR || strings.isRtl,
    formatNumber = { value -> strings.formatNumber(value) },
    translate = { key -> strings.get(key) },
)

private inline fun localizedMigrationFailureMessage(
    failure: AndroidUpgradeFailure,
    isArabic: Boolean,
    formatNumber: (Long) -> String,
    translate: (String) -> String,
): String = when (failure) {
    is AndroidUpgradeFailure.Cancelled -> {
        val completed = formatNumber(failure.completedStages.toLong())
        val total = formatNumber(failure.totalStages.toLong())
        if (isArabic) {
            "توقّف نقل البيانات بعد $completed من $total مراحل. اضغط «إعادة المحاولة» للمتابعة بأمان."
        } else {
            "Migration paused after $completed of $total stages. Tap Retry to resume safely."
        }
    }
    is AndroidUpgradeFailure.VerificationFailed -> {
        val mismatchCount = failure.verification.mismatches.size
        if (isArabic) {
            if (mismatchCount > 0) {
                "تعذّر التحقق من اكتمال نقل البيانات (${formatNumber(mismatchCount.toLong())}). بياناتك السابقة محفوظة بأمان، اضغط «إعادة المحاولة»."
            } else {
                "تعذّر التحقق من اكتمال نقل البيانات. بياناتك السابقة محفوظة بأمان، اضغط «إعادة المحاولة»."
            }
        } else {
            if (mismatchCount > 0) {
                "Could not verify migrated library (${formatNumber(mismatchCount.toLong())}). Your previous data is safe — tap Retry to verify again."
            } else {
                "Could not verify migrated library. Your previous data is safe — tap Retry to verify again."
            }
        }
    }
    is AndroidUpgradeFailure.VerificationError -> {
        if (isDiskFull(failure.message, failure.cause)) {
            translate("native:upgrade.diskFull")
        } else if (isArabic) {
            "تعذّر التحقق من نقل البيانات. بياناتك السابقة محفوظة بأمان، يرجى إعادة المحاولة."
        } else {
            "Could not verify migrated data. Your previous data is safe — please try again."
        }
    }
    is AndroidUpgradeFailure.MigrationFailed ->
        // The raw exception text only picks the message; it is never shown.
        translate(if (isDiskFull(failure.message, failure.cause)) "native:upgrade.diskFull" else "native:upgrade.failed")
}

/** How SQLite (`SQLITE_FULL`) and the OS (`ENOSPC`) word a full disk. */
private val DISK_FULL_MARKERS = listOf("disk is full", "disk full", "no space left", "enospc")

private fun isDiskFull(message: String, cause: Throwable?): Boolean =
    listOfNotNull(message, cause?.message).any { text ->
        DISK_FULL_MARKERS.any { marker -> text.contains(marker, ignoreCase = true) }
    }

/**
 * Exhaustive EN/AR localized label mapper for all 25 Rust `FfiCategoryVerification.category`
 * slugs emitted by `verify_android_rn_v2_migration`, delegating canonical collection terms
 * directly to Rust `bayaan-i18n` via [strings].
 */
internal fun localizedVerificationCategoryLabel(
    category: String,
    strings: BayaanStrings,
): String {
    val isArabic = strings.language == LanguageCode.AR || strings.isRtl
    return when (category.trim().lowercase()) {
        "bookmarks" -> strings.get("common:terms.bookmarks")
        "notes" -> strings.get("collection:collectionScreen.notes")
        "highlights" -> if (isArabic) "التظليلات" else "Highlights"
        "playlists" -> strings.get("common:terms.playlists")
        "playlist_items" -> if (isArabic) "عناصر قوائم التشغيل" else "Playlist items"
        "favorite_adhkar" -> if (isArabic) "الأذكار المفضلة" else "Favorite adhkar"
        "tasbih_daily_counts" -> if (isArabic) "عدادات التسبيح اليومية" else "Tasbih daily counts"
        "custom_reciters" -> if (isArabic) "القرّاء المخصصون" else "Custom reciters"
        "user_uploads" -> strings.get("common:terms.uploads")
        "recitation_takes" -> if (isArabic) "تسجيلات التلاوة" else "Recitation recordings"
        "recitation_take_ayat" -> if (isArabic) "الآيات المتلوّة" else "Recited verses"
        "recitation_word_results" -> if (isArabic) "نتائج تلاوة الكلمات" else "Word recitation results"
        "recitation_dismissed_flags" -> if (isArabic) "الملاحظات المتجاهَلة" else "Dismissed review notes"
        "timestamps_cached_surahs" -> if (isArabic) "سور التوقيتات المخزّنة" else "Cached timing surahs"
        "timestamps_ayahs" -> if (isArabic) "توقيتات الآيات المخزّنة" else "Cached verse timings"
        "tafaseer_editions" -> strings.get("common:terms.tafaseer")
        "tafaseer_verses" -> if (isArabic) "آيات التفاسير" else "Tafaseer verses"
        "translation_editions" -> strings.get("common:terms.translations")
        "translation_verses" -> if (isArabic) "آيات الترجمات" else "Translation verses"
        "translation_footnotes" -> if (isArabic) "حواشي الترجمات" else "Translation footnotes"
        "favorite_reciters" -> strings.get("collection:favoriteRecitersScreen.title")
        "favorite_surahs" -> strings.get("collection:collectionScreen.loved")
        "listening_history" -> if (isArabic) "سجل الاستماع" else "Listening history"
        "downloaded_surahs" -> strings.get("common:terms.downloads")
        "khatmah_plans" -> if (isArabic) "خطط الختمة" else "Reading plans"
        else -> if (isArabic) "بيانات إضافية" else category.replace('_', ' ').replaceFirstChar { it.uppercase() }
    }
}

/**
 * Exhaustive EN/AR localized label mapper for all 10 Rust `MigrationStage` slugs committed into
 * `migration_journal` (plus the pre-stage `"prepare"` label).
 */
internal fun localizedMigrationStageLabel(
    stage: String,
    strings: BayaanStrings,
): String {
    val isArabic = strings.language == LanguageCode.AR || strings.isRtl
    return when (stage.trim().lowercase()) {
        "verse_annotations" -> if (isArabic) "العلامات والملاحظات والتظليلات" else "Bookmarks, Notes & Highlights"
        "playlists" -> strings.get("common:terms.playlists")
        "adhkar" -> strings.get("common:terms.adhkar")
        "uploads" -> strings.get("common:terms.uploads")
        "recitation_log" -> if (isArabic) "سجل التلاوة" else "Recitation log"
        "timestamps_cache" -> if (isArabic) "توقيتات الآيات المخزّنة" else "Cached verse timings"
        "offline_editions" -> if (isArabic) "الترجمات والتفاسير المحفوظة" else "Offline translations & tafaseer"
        "key_value_and_mmkv" -> if (isArabic) "الإعدادات والتفضيلات" else "Settings & preferences"
        "widgets_and_app_group" -> if (isArabic) "الأدوات والعمليات المعلّقة" else "Widgets & queued taps"
        "finalize" -> if (isArabic) "إنهاء النقل" else "Finalize migration"
        "prepare" -> if (isArabic) "تجهيز النقل" else "Preparing migration"
        else -> if (isArabic) "مرحلة نقل" else stage.replace('_', ' ').replaceFirstChar { it.uppercase() }
    }
}

/** Localized EN/AR status label for `FfiMigrationJournalEntry.status`. */
internal fun localizedMigrationJournalStatus(
    status: String,
    isArabic: Boolean,
): String = when (status.trim().lowercase()) {
    "completed" -> if (isArabic) "مكتمل" else "Completed"
    "pending" -> if (isArabic) "قيد الانتظار" else "Pending"
    "running", "in_progress" -> if (isArabic) "قيد التنفيذ" else "In progress"
    "skipped" -> if (isArabic) "متخطّى" else "Skipped"
    "failed" -> if (isArabic) "فشل" else "Failed"
    "cancelled", "canceled" -> if (isArabic) "أُلغي" else "Cancelled"
    else -> if (isArabic) "غير معروف" else status.replaceFirstChar { it.uppercase() }
}

/** BiDi-safe localized source -> migrated count formatter (`←` in RTL, `→` in LTR). */
internal fun formatMigrationCountTransition(
    sourceCount: Long,
    migratedCount: Long,
    strings: BayaanStrings,
): String {
    val arrow = if (strings.isRtl) "←" else "→"
    return "${strings.formatNumber(sourceCount)} $arrow ${strings.formatNumber(migratedCount)}"
}

/**
 * Material 3 Android grouped diagnostics card projecting a verified [AndroidUpgradeOutcome]
 * (live Rust `FfiRnV2FullMigrationReport`, `FfiMigrationVerificationReport`, and `migration_journal`)
 * with zero duplicated Kotlin migration calculations and exact `origin/develop` Android Settings
 * monochrome grouped card styling (`VISUAL_SPEC_M8_M9_ANDROID.json`: `text@4%` fill, `1dp text@6%`
 * border, `14dp` radius, uniform `16dp`-inset `text@8%` dividers, tabular numerals, monochrome
 * stage badge decoupled from `colors.primary`).
 */
@Composable
fun AndroidMigrationDiagnosticsCard(
    outcome: AndroidUpgradeOutcome,
    modifier: Modifier = Modifier,
    title: String? = null,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val isArabic = LocalBayaanStrings.current.language == LanguageCode.AR
    val report = outcome.report
    val verification = outcome.verification

    val resolvedTitle = title?.takeIf { it.isNotBlank() }
        ?: if (isArabic) "نقل المكتبة" else "Library Migration"

    val rows: List<Pair<String, String>> = listOf(
        bayaanString("common:terms.bookmarks") to bayaanNumber(report.bookmarksImported.toLong()),
        bayaanString("collection:collectionScreen.notes") to bayaanNumber(report.notesImported.toLong()),
        bayaanString("common:terms.playlists") to bayaanNumber(report.playlistsImported.toLong()),
        bayaanString("collection:favoriteRecitersScreen.title") to bayaanNumber(report.favoriteRecitersImported.toLong()),
        bayaanString("collection:collectionScreen.loved") to bayaanNumber(report.favoriteSurahsImported.toLong()),
        bayaanString("common:terms.adhkar") to bayaanNumber(
            (report.favoriteAdhkarImported + report.tasbihCountsImported + report.widgetPendingTasbeehDrained).toLong(),
        ),
        bayaanString("common:terms.downloads") to bayaanNumber(report.downloadsImported.toLong()),
        bayaanString("common:terms.uploads") to bayaanNumber(report.userUploadsImported.toLong()),
        bayaanString("common:terms.translations") to bayaanNumber(report.translationEditionsImported.toLong()),
        bayaanString("common:terms.tafaseer") to bayaanNumber(report.tafaseerEditionsImported.toLong()),
    )

    val dividerColor = colors.text(0.08f)
    val badgeBackground = if (verification.passed) {
        colors.text(0.06f)
    } else {
        colors.error.copy(alpha = 0.12f)
    }
    val badgeInk = if (verification.passed) {
        colors.text(0.75f)
    } else {
        colors.error
    }

    Surface(
        modifier = modifier
            .fillMaxWidth()
            .semantics { testTag = "android-migration-diagnostics-card" },
        shape = RoundedCornerShape(14.dp),
        color = colors.text(0.04f),
        border = BorderStroke(1.dp, colors.text(0.06f)),
        tonalElevation = 0.dp,
        shadowElevation = 0.dp,
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            // Header row: Migration summary title + monochrome verified journal stage badge (10 / 10)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 14.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = resolvedTitle,
                    style = type.style(size = 16f, weight = FontWeight.SemiBold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                Spacer(modifier = Modifier.width(12.dp))
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(8.dp))
                        .background(badgeBackground)
                        .padding(horizontal = 8.dp, vertical = 3.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = "${bayaanNumber(verification.journalStagesCompleted.toLong())} / ${bayaanNumber(verification.journalStagesTotal.toLong())}",
                        style = type.style(size = 13f, weight = FontWeight.SemiBold)
                            .copy(fontFeatureSettings = "tnum"),
                        color = badgeInk,
                        maxLines = 1,
                        softWrap = false,
                    )
                }
            }
            HorizontalDivider(
                modifier = Modifier.padding(horizontal = 16.dp),
                thickness = 0.5.dp,
                color = dividerColor,
            )

            rows.forEachIndexed { index, (label, value) ->
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 11.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = label,
                        style = type.style(size = 14f, weight = FontWeight.Normal),
                        color = colors.text,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    Spacer(modifier = Modifier.width(12.dp))
                    Text(
                        text = value,
                        style = type.style(size = 14f, weight = FontWeight.Medium)
                            .copy(fontFeatureSettings = "tnum"),
                        color = colors.text(0.68f),
                        maxLines = 1,
                        softWrap = false,
                    )
                }
                if (index < rows.lastIndex) {
                    HorizontalDivider(
                        modifier = Modifier.padding(horizontal = 16.dp),
                        thickness = 0.5.dp,
                        color = dividerColor,
                    )
                }
            }
        }
    }
}
