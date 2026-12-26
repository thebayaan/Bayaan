package com.bayaan.nativeapp.ui.adhkar

import androidx.compose.runtime.Immutable
import com.bayaan.nativeapp.core.model.LanguageCode
import java.util.Locale
import kotlin.math.roundToInt
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/**
 * Per-language reading-aid visibility toggles matching `develop-ref/store/adhkarSettingsStore.ts`,
 * Rust A10 migration (`crates/bayaan-ffi/src/engine_helpers.rs:1556-1643`), and iOS
 * `AdhkarLayoutSettingsStore.ReadingAidsPrefs`.
 */
@Immutable
data class AdhkarReadingAidsPrefs(
    val showTranslation: Boolean,
    val showTransliteration: Boolean,
)

/**
 * Adhkar reader typography & per-language reading-aid visibility settings matching
 * `origin/develop/store/adhkarSettingsStore.ts` and `components/sheets/AdhkarLayoutSheet.tsx`.
 *
 * Stepper range is strictly `1..10` with linear font size formula `10 + (step - 1) * 4`:
 * - Arabic default: step `5` (`26sp`)
 * - Translation default: step `3` (`18sp`)
 * - Transliteration default: step `2` (`14sp`)
 * - Per-language reading aids (`readingAidsByLanguage`):
 *   - `ar`: translation OFF, transliteration OFF
 *   - `ur` / `fa`: translation ON, transliteration OFF
 *   - all others (`en`, etc.): translation ON, transliteration ON
 *
 * Persisted strictly in Rust `UserDb` under [PREF_KEY] using the canonical Rust/iOS JSON schema
 * (`arabicFontSize`, `translationFontSize`, `transliterationFontSize`, `readingAidsByLanguage`)
 * with backwards-compatible fallback decoding for legacy `*FontStep` payloads (ZERO `SharedPreferences`).
 */
@Immutable
data class AdhkarLayoutSettings(
    val arabicFontStep: Int = DEFAULT_ARABIC_STEP,
    val translationFontStep: Int = DEFAULT_TRANSLATION_STEP,
    val transliterationFontStep: Int = DEFAULT_TRANSLITERATION_STEP,
    val showTranslation: Boolean = true,
    val showTransliteration: Boolean = true,
    val readingAidsByLanguage: Map<String, AdhkarReadingAidsPrefs> = emptyMap(),
) {
    val arabicFontSizeSp: Float get() = stepToFontSize(arabicFontStep).toFloat()
    val translationFontSizeSp: Float get() = stepToFontSize(translationFontStep).toFloat()
    val transliterationFontSizeSp: Float get() = stepToFontSize(transliterationFontStep).toFloat()

    /** Effective settings for [language], respecting per-language overrides & canonical defaults. */
    fun resolvedFor(language: LanguageCode): AdhkarLayoutSettings {
        val scoped = readingAidsByLanguage[language.bcp47] ?: defaultReadingAidsFor(language)
        return copy(
            arabicFontStep = arabicFontStep.coerceIn(MIN_STEP, MAX_STEP),
            translationFontStep = translationFontStep.coerceIn(MIN_STEP, MAX_STEP),
            transliterationFontStep = transliterationFontStep.coerceIn(MIN_STEP, MAX_STEP),
            showTranslation = scoped.showTranslation,
            showTransliteration = scoped.showTransliteration,
        )
    }

    /** Updates translation visibility strictly for [language] without leaking into other locales. */
    fun withShowTranslation(language: LanguageCode, checked: Boolean): AdhkarLayoutSettings {
        val current = readingAidsByLanguage[language.bcp47] ?: defaultReadingAidsFor(language)
        val updatedEntry = current.copy(showTranslation = checked)
        return copy(
            showTranslation = checked,
            showTransliteration = updatedEntry.showTransliteration,
            readingAidsByLanguage = readingAidsByLanguage + (language.bcp47 to updatedEntry),
        )
    }

    /** Updates transliteration visibility strictly for [language] without leaking into other locales. */
    fun withShowTransliteration(language: LanguageCode, checked: Boolean): AdhkarLayoutSettings {
        val current = readingAidsByLanguage[language.bcp47] ?: defaultReadingAidsFor(language)
        val updatedEntry = current.copy(showTransliteration = checked)
        return copy(
            showTranslation = updatedEntry.showTranslation,
            showTransliteration = checked,
            readingAidsByLanguage = readingAidsByLanguage + (language.bcp47 to updatedEntry),
        )
    }

    /** Emits the canonical Rust A10 migration / iOS `adhkar-settings-v1` JSON schema. */
    fun toJson(): String = buildJsonObject {
        if (readingAidsByLanguage.isNotEmpty()) {
            put(
                "readingAidsByLanguage",
                buildJsonObject {
                    for ((langKey, prefs) in readingAidsByLanguage) {
                        put(
                            langKey,
                            buildJsonObject {
                                put("showTranslation", prefs.showTranslation)
                                put("showTransliteration", prefs.showTransliteration)
                            },
                        )
                    }
                },
            )
        }
        put("arabicFontSize", stepToFontSize(arabicFontStep).toDouble())
        put("translationFontSize", stepToFontSize(translationFontStep).toDouble())
        put("transliterationFontSize", stepToFontSize(transliterationFontStep).toDouble())
    }.toString()

    companion object {
        const val PREF_KEY = "adhkar-settings-v1"
        const val MIN_STEP = 1
        const val MAX_STEP = 10
        const val DEFAULT_ARABIC_STEP = 5
        const val DEFAULT_TRANSLATION_STEP = 3
        const val DEFAULT_TRANSLITERATION_STEP = 2

        /** Matches `AdhkarLayoutSheet.tsx`: `1 -> 10sp`, `2 -> 14sp`, `3 -> 18sp`, `5 -> 26sp`, `10 -> 46sp`. */
        fun stepToFontSize(step: Int): Int = 10 + (step.coerceIn(MIN_STEP, MAX_STEP) - 1) * 4

        /** Inverse of [stepToFontSize]: maps actual point/sp font size back to display step `1..10`. */
        fun fontSizeToStep(size: Double): Int {
            if (!size.isFinite()) return DEFAULT_ARABIC_STEP
            return (((size - 10.0) / 4.0).roundToInt() + 1).coerceIn(MIN_STEP, MAX_STEP)
        }

        /** Canonical per-language reading-aid defaults (`i18n/language.ts:80-85`). */
        fun defaultReadingAidsFor(language: LanguageCode): AdhkarReadingAidsPrefs =
            defaultReadingAidsForCode(language.bcp47)

        fun defaultReadingAidsForCode(langCode: String): AdhkarReadingAidsPrefs {
            val normalized = langCode.trim().lowercase(Locale.ROOT).substringBefore('-')
            val understandsArabic = normalized == "ar"
            val isArabicScript = normalized == "ar" || normalized == "ur" || normalized == "fa"
            val showTranslation = !understandsArabic
            val showTransliteration = showTranslation && !isArabicScript
            return AdhkarReadingAidsPrefs(
                showTranslation = showTranslation,
                showTransliteration = showTransliteration,
            )
        }

        fun defaultsFor(language: LanguageCode): AdhkarLayoutSettings =
            AdhkarLayoutSettings().resolvedFor(language)

        /**
         * Decodes canonical Rust A10 migrated `"adhkar-settings-v1"` JSON (plus backwards-compatible
         * fallback for Zustand envelopes, legacy `arabicReadingAids`/`otherReadingAids`, and legacy
         * `*FontStep` fields).
         */
        fun fromJson(raw: String?, language: LanguageCode): AdhkarLayoutSettings {
            if (raw.isNullOrBlank()) return defaultsFor(language)
            return runCatching {
                val root = Json.parseToJsonElement(raw).jsonObject
                val obj = (root["state"] as? JsonObject) ?: root

                val arabicStep = parseFontStep(
                    obj = obj,
                    sizeKey = "arabicFontSize",
                    legacyStepKey = "arabicFontStep",
                    defaultStep = DEFAULT_ARABIC_STEP,
                )
                val translationStep = parseFontStep(
                    obj = obj,
                    sizeKey = "translationFontSize",
                    legacyStepKey = "translationFontStep",
                    defaultStep = DEFAULT_TRANSLATION_STEP,
                )
                val transliterationStep = parseFontStep(
                    obj = obj,
                    sizeKey = "transliterationFontSize",
                    legacyStepKey = "transliterationFontStep",
                    defaultStep = DEFAULT_TRANSLITERATION_STEP,
                )

                val byLang = LinkedHashMap<String, AdhkarReadingAidsPrefs>()
                val rawByLang = obj["readingAidsByLanguage"] as? JsonObject
                if (rawByLang != null) {
                    for ((langKey, elem) in rawByLang) {
                        val entryObj = elem as? JsonObject ?: continue
                        val defaults = defaultReadingAidsForCode(langKey)
                        byLang[langKey] = AdhkarReadingAidsPrefs(
                            showTranslation = entryObj["showTranslation"]?.jsonPrimitive?.booleanOrNull
                                ?: defaults.showTranslation,
                            showTransliteration = entryObj["showTransliteration"]?.jsonPrimitive?.booleanOrNull
                                ?: defaults.showTransliteration,
                        )
                    }
                } else {
                    val arLegacy = obj["arabicReadingAids"] as? JsonObject
                    if (arLegacy != null) {
                        val arDef = defaultReadingAidsForCode("ar")
                        byLang["ar"] = AdhkarReadingAidsPrefs(
                            showTranslation = arLegacy["showTranslation"]?.jsonPrimitive?.booleanOrNull
                                ?: arDef.showTranslation,
                            showTransliteration = arLegacy["showTransliteration"]?.jsonPrimitive?.booleanOrNull
                                ?: arDef.showTransliteration,
                        )
                    }
                    val otherLegacy = obj["otherReadingAids"] as? JsonObject
                    if (otherLegacy != null) {
                        val enDef = defaultReadingAidsForCode("en")
                        byLang["en"] = AdhkarReadingAidsPrefs(
                            showTranslation = otherLegacy["showTranslation"]?.jsonPrimitive?.booleanOrNull
                                ?: enDef.showTranslation,
                            showTransliteration = otherLegacy["showTransliteration"]?.jsonPrimitive?.booleanOrNull
                                ?: enDef.showTransliteration,
                        )
                    } else if (obj.containsKey("showTranslation") || obj.containsKey("showTransliteration")) {
                        val hasCustomFlags = obj.containsKey("showTranslationCustomized") ||
                            obj.containsKey("showTransliterationCustomized")
                        if (hasCustomFlags) {
                            val trCustom = obj["showTranslationCustomized"]?.jsonPrimitive?.booleanOrNull ?: false
                            val tlCustom = obj["showTransliterationCustomized"]?.jsonPrimitive?.booleanOrNull ?: false
                            if (trCustom || tlCustom) {
                                val def = defaultReadingAidsFor(language)
                                byLang[language.bcp47] = AdhkarReadingAidsPrefs(
                                    showTranslation = if (trCustom) {
                                        obj["showTranslation"]?.jsonPrimitive?.booleanOrNull ?: def.showTranslation
                                    } else {
                                        def.showTranslation
                                    },
                                    showTransliteration = if (tlCustom) {
                                        obj["showTransliteration"]?.jsonPrimitive?.booleanOrNull ?: def.showTransliteration
                                    } else {
                                        def.showTransliteration
                                    },
                                )
                            }
                        } else {
                            val enDef = defaultReadingAidsForCode("en")
                            byLang["en"] = AdhkarReadingAidsPrefs(
                                showTranslation = obj["showTranslation"]?.jsonPrimitive?.booleanOrNull
                                    ?: enDef.showTranslation,
                                showTransliteration = obj["showTransliteration"]?.jsonPrimitive?.booleanOrNull
                                    ?: enDef.showTransliteration,
                            )
                        }
                    }
                }

                AdhkarLayoutSettings(
                    arabicFontStep = arabicStep,
                    translationFontStep = translationStep,
                    transliterationFontStep = transliterationStep,
                    readingAidsByLanguage = byLang,
                ).resolvedFor(language)
            }.getOrElse { defaultsFor(language) }
        }

        private fun parseFontStep(
            obj: JsonObject,
            sizeKey: String,
            legacyStepKey: String,
            defaultStep: Int,
        ): Int {
            val actualSize = obj[sizeKey]?.jsonPrimitive?.doubleOrNull
                ?.takeIf { it.isFinite() && it >= 10.0 }
            if (actualSize != null) {
                return fontSizeToStep(actualSize)
            }
            val legacyStep = obj[legacyStepKey]?.jsonPrimitive?.intOrNull
            if (legacyStep != null) {
                return legacyStep.coerceIn(MIN_STEP, MAX_STEP)
            }
            return defaultStep
        }
    }
}

/** Loads & persists [AdhkarLayoutSettings] strictly through Rust `UserDb` preferences. */
internal object AdhkarLayoutSettingsPersistence {
    fun load(backend: AdhkarBackend, language: LanguageCode): AdhkarLayoutSettings {
        val raw = runCatching { backend.getPreference(AdhkarLayoutSettings.PREF_KEY) }.getOrNull()
        return AdhkarLayoutSettings.fromJson(raw, language)
    }

    fun save(
        backend: AdhkarBackend,
        settings: AdhkarLayoutSettings,
        nowMs: Long = System.currentTimeMillis(),
    ) {
        runCatching {
            backend.setPreference(AdhkarLayoutSettings.PREF_KEY, settings.toJson(), nowMs)
        }
    }
}
