package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalContext
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.ui.settings.AppearanceMode

/** What the full player needs from the navigation shell around it. */
@Immutable
data class PlayerShell(
    /** Closes the player and shows the reciter's profile; null hides every way there. */
    val openReciter: ((reciterId: String) -> Unit)? = null,
    /** Applies the light or dark mode that a reading theme chosen in the player needs. */
    val onSelectAppearanceMode: ((AppearanceMode) -> Unit)? = null,
    /**
     * Hands a transliteration size chosen in the player to the settings pages, which can be open under it. It is
     * saved without an event, so they would keep the old one and could write it back.
     */
    val onSetTransliterationFontScale: ((Float) -> Unit)? = null,
    /** Shows the translations and tafaseer to choose from; null hides the links to it in the verse sheet. */
    val openContentSettings: (() -> Unit)? = null,
    /** Closes the player and opens the Mushaf where the surah starts, lighting no verse. */
    val openSurahInMushaf: ((surah: Int) -> Unit)? = null,
)

val LocalPlayerShell = staticCompositionLocalOf { PlayerShell() }

/** Engine of the player's catalogue lookups when the process has none (tests). */
internal val LocalPlayerEngine = staticCompositionLocalOf<BayaanEngine?> { null }

@Composable
internal fun currentPlayerEngine(): BayaanEngine? =
    LocalPlayerEngine.current ?: resolveBayaanEngine(LocalContext.current)
