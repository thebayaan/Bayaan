package com.bayaan.nativeapp.ui.components

import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.BayaanRepository

/**
 * Process repository exposed to deep UI such as the Full Player's `QuranView` without
 * threading it through every slot. Provided by `BayaanNavHost`; `null` in previews/tests.
 */
val LocalBayaanRepository = staticCompositionLocalOf<BayaanRepository?> { null }

/**
 * Bottom scroll-content clearance reserved for the floating capsule bottom tab bar and/or
 * floating mini-player (plus navigation-bar inset). Screens apply this as `contentPadding.bottom`
 * so lists scroll smoothly underneath the floating chrome without hard clipping.
 */
val LocalFloatingChromeBottomPadding = staticCompositionLocalOf<Dp> { 0.dp }

