package com.bayaan.nativeapp.ui.resilience

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.RootColors

/**
 * Resolves a localized string without ever letting a broken i18n context throw a secondary
 * crash inside [AppErrorScreen] (`develop-ref/components/AppErrorScreen.tsx:safeText`).
 */
fun safeErrorText(
    strings: BayaanStrings?,
    key: String,
    params: Map<String, String> = emptyMap(),
    fallback: String,
): String = runCatching {
    val s = strings ?: return@runCatching fallback
    val resolved = if (params.isEmpty()) s.get(key) else s.format(key, params)
    if (resolved.isBlank() || resolved == key) fallback else resolved
}.getOrDefault(fallback)

/** Retries used since the app was started: a retry creates the screen anew, which must not count from zero. */
@Stable
class ErrorBoundarySession {
    var retryCount by mutableIntStateOf(0)
        internal set

    companion object {
        /** The one of this process. */
        val current = ErrorBoundarySession()
    }
}

/**
 * Session-scoped error boundary state machine mirroring `develop-ref/components/ErrorBoundary.tsx`.
 *
 * Hydrates `maxRetries` from Rust `BayaanEngine.settingsTelemetryConfig().errorBoundaryMaxSessionRetries`
 * (`2` retries per app session). Once exhausted, [canRetry] becomes `false` and the boundary renders
 * `home:errorBoundary.repeat` with no retry button so crash loops cannot spin forever.
 */
@Stable
class AppErrorBoundaryState(
    val maxRetries: Int = DEFAULT_MAX_RETRIES,
    private val appName: String = DEFAULT_APP_NAME,
    private val onCrashCaptured: ((Throwable) -> Unit)? = null,
    private val session: ErrorBoundarySession = ErrorBoundarySession.current,
) {
    var activeError by mutableStateOf<Throwable?>(null)
        private set

    val retryCount: Int get() = session.retryCount

    val hasError: Boolean get() = activeError != null
    val canRetry: Boolean get() = retryCount < maxRetries

    fun recordError(error: Throwable) {
        activeError = error
        runCatching { onCrashCaptured?.invoke(error) }
    }

    /** Consumes one session retry if available and clears [activeError]. Returns true if retried. */
    fun retry(): Boolean {
        if (!canRetry) return false
        session.retryCount += 1
        activeError = null
        return true
    }

    /** Resolves title, message, and retry label for the current boundary state. */
    fun resolveCopy(strings: BayaanStrings?): ErrorBoundaryCopy {
        val title = safeErrorText(
            strings = strings,
            key = "common:status.error",
            fallback = "Something went wrong",
        )
        val messageKey = if (canRetry) "home:errorBoundary.message" else "home:errorBoundary.repeat"
        val messageFallback = if (canRetry) {
            "$appName hit an unexpected error on this screen. Your downloads and saved progress are safe."
        } else {
            "$appName keeps hitting errors. Please close the app fully and open it again."
        }
        val message = safeErrorText(
            strings = strings,
            key = messageKey,
            params = mapOf("appName" to appName),
            fallback = messageFallback,
        )
        val retryLabel = safeErrorText(
            strings = strings,
            key = "common:actions.tryAgain",
            fallback = "Try again",
        )
        return ErrorBoundaryCopy(
            title = title,
            message = message,
            retryLabel = retryLabel,
            showRetry = canRetry,
        )
    }

    companion object {
        const val DEFAULT_MAX_RETRIES: Int = 2
        const val DEFAULT_APP_NAME: String = "Bayaan"

        fun fromEngine(
            engine: BayaanEngine?,
            onCrashCaptured: ((Throwable) -> Unit)? = null,
            session: ErrorBoundarySession = ErrorBoundarySession.current,
        ): AppErrorBoundaryState {
            val maxRetries = runCatching {
                engine?.settingsTelemetryConfig()?.errorBoundaryMaxSessionRetries?.toInt()
            }.getOrNull() ?: DEFAULT_MAX_RETRIES
            val appName = runCatching {
                engine?.settingsAboutMetadata()?.appName
            }.getOrNull()?.takeIf { it.isNotBlank() } ?: DEFAULT_APP_NAME
            return AppErrorBoundaryState(
                maxRetries = maxRetries,
                appName = appName,
                onCrashCaptured = onCrashCaptured,
                session = session,
            )
        }
    }
}

@Immutable
data class ErrorBoundaryCopy(
    val title: String,
    val message: String,
    val retryLabel: String,
    val showRetry: Boolean,
)

/**
 * 100% provider-free fatal/fallback error screen matching `develop-ref/components/AppErrorScreen.tsx`.
 *
 * Uses strictly [RootColors] + system dark theme so it renders safely even if `BayaanTheme`,
 * Rust hydration, or `BayaanLocalizationProvider` failed to initialize.
 */
@Composable
fun AppErrorScreen(
    title: String? = null,
    message: String? = null,
    retryLabel: String? = null,
    onRetry: (() -> Unit)? = null,
    darkTheme: Boolean = isSystemInDarkTheme(),
    modifier: Modifier = Modifier,
) {
    val strings = runCatching { LocalBayaanStrings.current }.getOrNull()
    val bg = if (darkTheme) RootColors.DarkBackground else RootColors.LightBackground
    val fg = if (darkTheme) RootColors.DarkText else RootColors.LightText
    val secondary = if (darkTheme) RootColors.DarkSecondary else RootColors.LightSecondary

    val resolvedTitle = title?.takeIf { it.isNotBlank() }
        ?: safeErrorText(strings, "common:status.error", fallback = "Something went wrong")
    val resolvedMessage = message?.takeIf { it.isNotBlank() }
        ?: safeErrorText(
            strings,
            "home:errorBoundary.message",
            params = mapOf("appName" to AppErrorBoundaryState.DEFAULT_APP_NAME),
            fallback = "Bayaan hit an unexpected error on this screen. Your downloads and saved progress are safe.",
        )
    val resolvedRetry = retryLabel?.takeIf { it.isNotBlank() }
        ?: safeErrorText(strings, "common:actions.tryAgain", fallback = "Try again")

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(bg)
            .padding(horizontal = 32.dp)
            .testTag("app_error_screen"),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            modifier = Modifier.widthIn(max = 360.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            Text(
                text = resolvedTitle,
                color = fg,
                fontSize = 22.sp,
                lineHeight = 28.sp,
                fontWeight = FontWeight.Bold,
                textAlign = TextAlign.Center,
                modifier = Modifier.testTag("app_error_title"),
            )
            Spacer(Modifier.height(12.dp))
            Text(
                text = resolvedMessage,
                color = secondary,
                fontSize = 15.sp,
                lineHeight = 22.sp,
                fontWeight = FontWeight.Normal,
                textAlign = TextAlign.Center,
                modifier = Modifier.testTag("app_error_message"),
            )
            if (onRetry != null) {
                Spacer(Modifier.height(28.dp))
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(999.dp))
                        .background(fg)
                        .clickable(role = Role.Button, onClick = onRetry)
                        .padding(horizontal = 28.dp, vertical = 14.dp)
                        .testTag("app_error_retry_button"),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = resolvedRetry,
                        color = bg,
                        fontSize = 15.sp,
                        fontWeight = FontWeight.SemiBold,
                    )
                }
            }
        }
    }
}

/** Convenience overload wired directly to [AppErrorBoundaryState]. */
@Composable
fun AppErrorBoundaryScreen(
    boundaryState: AppErrorBoundaryState,
    onRetryInvoked: () -> Unit = {},
    darkTheme: Boolean = isSystemInDarkTheme(),
    modifier: Modifier = Modifier,
) {
    val strings = runCatching { LocalBayaanStrings.current }.getOrNull()
    val copy = boundaryState.resolveCopy(strings)
    AppErrorScreen(
        title = copy.title,
        message = copy.message,
        retryLabel = copy.retryLabel,
        onRetry = if (copy.showRetry) {
            {
                if (boundaryState.retry()) {
                    onRetryInvoked()
                }
            }
        } else {
            null
        },
        darkTheme = darkTheme,
        modifier = modifier,
    )
}
