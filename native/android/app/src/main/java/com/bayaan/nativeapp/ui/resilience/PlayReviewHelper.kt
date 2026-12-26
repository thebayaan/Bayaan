package com.bayaan.nativeapp.ui.resilience

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Log
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiExternalLinkKind
import com.bayaan.core.ffi.FfiResolvedExternalLinkUrls
import com.bayaan.core.ffi.FfiTargetPlatform
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge

/** Outcome of launching an external settings or Play Store review URL. */
sealed interface ExternalLinkLaunchResult {
    data class OpenedPrimary(val url: String) : ExternalLinkLaunchResult
    data class OpenedFallback(val url: String) : ExternalLinkLaunchResult
    data class Unavailable(val reason: String) : ExternalLinkLaunchResult
}

/**
 * Android Play Store review & external link helper matching `origin/develop` (`utils/reviewUtils.ts`
 * & `components/settings/settingsItems.ts`), hydrated strictly from Rust
 * `BayaanEngine.settingsResolveExternalLinkUrls` & `settingsCanOpenAppStoreForReview`.
 *
 * - Persists `@Bayaan:hasRated = "true"` in Rust `UserDb` (zero SharedPreferences) BEFORE opening
 *   Google Play so returning users are never prompted repeatedly.
 * - Tries `market://details?id=com.bayaan.app&showAllReviews=true` first and gracefully falls back
 *   to `https://play.google.com/store/apps/details?id=com.bayaan.app` on `ActivityNotFoundException`.
 */
object PlayReviewHelper {
    private const val TAG = "PlayReviewHelper"

    /** Returns whether the Play Store review link should be shown, delegated strictly to Rust. */
    fun canOpenStoreForReview(engine: BayaanEngine?): Boolean {
        if (engine == null) return true
        return runCatching {
            engine.settingsCanOpenAppStoreForReview(
                platform = FfiTargetPlatform.ANDROID,
                appStoreId = null,
            )
        }.getOrDefault(true)
    }

    /** Resolves Android primary & fallback URLs for [kind] strictly from Rust. */
    fun resolveLinkUrls(
        engine: BayaanEngine,
        kind: FfiExternalLinkKind,
    ): FfiResolvedExternalLinkUrls = engine.settingsResolveExternalLinkUrls(
        kind = kind,
        platform = FfiTargetPlatform.ANDROID,
    )

    /** Returns whether the user has already tapped Write a Review (persisted in Rust `UserDb`). */
    fun hasUserRated(engine: BayaanEngine?): Boolean =
        runCatching { engine?.getPreference(RustSettingsBridge.KEY_HAS_RATED) == "true" }
            .getOrDefault(false)

    /** Opens Google Play review sheet (`market://` with HTTPS fallback) & marks `@Bayaan:hasRated`. */
    fun openPlayStoreReview(
        context: Context,
        engine: BayaanEngine,
        nowMs: Long = System.currentTimeMillis(),
        intentLauncher: (Intent) -> Unit = defaultIntentLauncher(context),
    ): ExternalLinkLaunchResult = openExternalSettingsLink(
        context = context,
        engine = engine,
        kind = FfiExternalLinkKind.RATE_APP,
        nowMs = nowMs,
        intentLauncher = intentLauncher,
    )

    /**
     * Resolves and opens any canonical Settings external link (`RATE_APP`, `FEATURE_REQUEST`,
     * `SUPPORT`, `GITHUB`, `TERMS`, `PRIVACY`) via Rust `settingsResolveExternalLinkUrls`.
     */
    fun openExternalSettingsLink(
        context: Context,
        engine: BayaanEngine,
        kind: FfiExternalLinkKind,
        nowMs: Long = System.currentTimeMillis(),
        intentLauncher: (Intent) -> Unit = defaultIntentLauncher(context),
    ): ExternalLinkLaunchResult {
        val resolved = runCatching { resolveLinkUrls(engine, kind) }
            .onFailure { err -> Log.w(TAG, "Failed to resolve external link $kind from Rust", err) }
            .getOrNull()
            ?: return ExternalLinkLaunchResult.Unavailable("Could not resolve URL for $kind")

        if (resolved.marksAsRatedBeforeOpen) {
            runCatching {
                engine.setPreference(RustSettingsBridge.KEY_HAS_RATED, "true", nowMs)
            }.onFailure { err ->
                Log.w(TAG, "Failed to persist ${RustSettingsBridge.KEY_HAS_RATED}", err)
            }
        }

        return launchWithFallback(
            context = context,
            primaryUrl = resolved.primaryUrl,
            fallbackUrl = resolved.fallbackUrl,
            intentLauncher = intentLauncher,
        )
    }

    /** Opens an arbitrary external credit/documentation HTTPS URL cleanly. */
    fun openUrl(
        context: Context,
        url: String,
        intentLauncher: (Intent) -> Unit = defaultIntentLauncher(context),
    ): ExternalLinkLaunchResult = launchWithFallback(
        context = context,
        primaryUrl = url,
        fallbackUrl = null,
        intentLauncher = intentLauncher,
    )

    private fun launchWithFallback(
        context: Context,
        primaryUrl: String,
        fallbackUrl: String?,
        intentLauncher: (Intent) -> Unit,
    ): ExternalLinkLaunchResult {
        val primaryIntent = buildViewIntent(context, primaryUrl)
        try {
            intentLauncher(primaryIntent)
            return ExternalLinkLaunchResult.OpenedPrimary(primaryUrl)
        } catch (err: ActivityNotFoundException) {
            Log.i(TAG, "No activity handled primary URL '$primaryUrl'; trying fallback", err)
        } catch (err: Throwable) {
            Log.w(TAG, "Failed launching primary URL '$primaryUrl'; trying fallback", err)
        }

        val fallback = fallbackUrl?.takeIf { it.isNotBlank() }
            ?: return ExternalLinkLaunchResult.Unavailable("No handler for $primaryUrl")

        return try {
            intentLauncher(buildViewIntent(context, fallback))
            ExternalLinkLaunchResult.OpenedFallback(fallback)
        } catch (err: Throwable) {
            Log.w(TAG, "Failed launching fallback URL '$fallback'", err)
            ExternalLinkLaunchResult.Unavailable("Failed to open $fallback: ${err.message}")
        }
    }

    private fun buildViewIntent(context: Context, url: String): Intent =
        Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
            if (context !is Activity) {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
        }

    private fun defaultIntentLauncher(context: Context): (Intent) -> Unit = { intent ->
        context.startActivity(intent)
    }
}
