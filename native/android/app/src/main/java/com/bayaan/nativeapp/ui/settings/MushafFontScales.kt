package com.bayaan.nativeapp.ui.settings

import kotlin.math.roundToInt

/**
 * Exact `origin/develop` (`store/mushafSettingsStore.ts:23-38`) display level (`1..10`) to actual
 * preview point size (`10 + (level - 1) * 4`: default Arabic level `5` = `26sp`, default
 * Translation/Transliteration level `3` = `18sp`).
 */
internal fun mushafActualFontSizeSp(level: Int): Float =
    10f + (level.coerceIn(1, 10) - 1) * 4f

/**
 * Exact inverse of Rust `mushaf_display_level_to_arabic_scale`
 * (`crates/bayaan-ffi/src/engine_helpers.rs:1169-1177`): default `1.0f` -> level `5`.
 */
internal fun arabicScaleToLevel(scale: Float): Int {
    val clamped = scale.coerceIn(0.75f, 1.80f)
    return if (clamped <= 1.0f) {
        ((((clamped - 0.75f) / 0.25f) * 4f).roundToInt() + 1).coerceIn(1, 5)
    } else {
        ((((clamped - 1.0f) / 0.80f) * 5f).roundToInt() + 5).coerceIn(5, 10)
    }
}

/**
 * Exact forward parity with Rust `mushaf_display_level_to_arabic_scale`:
 * `1..5 -> 0.75..1.00`, `5..10 -> 1.00..1.80` (level `5` -> `1.00f`).
 */
internal fun arabicLevelToScale(level: Int): Float {
    val clamped = level.coerceIn(1, 10)
    return if (clamped <= 5) {
        0.75f + ((clamped - 1) / 4f) * 0.25f
    } else {
        1.0f + ((clamped - 5) / 5f) * 0.80f
    }
}

/**
 * Exact inverse of Rust `translation_font_scale = pt / 18.0` (`engine_helpers.rs:1339`),
 * where `pt = 10 + (level - 1) * 4`: default `1.0f` (`18pt`) -> level `3`.
 */
internal fun translationScaleToLevel(scale: Float): Int {
    val clamped = scale.coerceIn(0.55f, 2.60f)
    return ((((clamped * 18f) - 10f) / 4f).roundToInt() + 1).coerceIn(1, 10)
}

/**
 * Exact forward converter for Translation & Transliteration display levels (`1..10`) to
 * Rust `translation_font_scale` (`(10 + (level - 1) * 4) / 18.0`; level `3` -> `1.0f`).
 */
internal fun translationLevelToScale(level: Int): Float =
    mushafActualFontSizeSp(level) / 18f
