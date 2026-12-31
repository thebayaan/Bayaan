package com.bayaan.nativeapp.i18n

import android.content.res.Configuration
import android.content.res.Resources
import androidx.appcompat.app.AppCompatDelegate
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontFamily
import androidx.core.os.LocaleListCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiLanguageConfig
import com.bayaan.core.ffi.FfiTranslationParam
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.NumberingSystem as FfiNumberingSystem
import com.bayaan.core.models.TextDirection as FfiTextDirection
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.ui.theme.UiFontStrategy
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first

/**
 * Android in-app language picker options matching `origin/develop`
 * (`app/(tabs)/(d.settings)/language.tsx`: System / English / العربية).
 */
enum class AppLanguageChoice(val storageValue: String) {
    SYSTEM("system"),
    EN("en"),
    AR("ar");

    companion object {
        fun fromStorage(raw: String?): AppLanguageChoice =
            when (raw?.trim()?.trim('"')?.trim()?.lowercase()) {
                "en" -> EN
                "ar" -> AR
                else -> SYSTEM
            }
    }
}

/**
 * Immutable UI projection of Rust's canonical `FfiLanguageConfig` (`crates/bayaan-i18n`).
 * Zero hardcoded language/CLDR/digit tables exist in Kotlin.
 */
@Immutable
data class LanguageDescriptor(
    val code: LanguageCode,
    val bcp47: String,
    val endonym: String,
    val englishName: String,
    val direction: TextDirection,
    val uiFontStrategy: UiFontStrategy,
    val allowsLetterSpacing: Boolean,
    val numberingSystem: NumberingSystem,
    val groupSeparator: String,
    val decimalSeparator: String,
    val secondaryGroupSize: Int,
    val scriptNameIsArabic: Boolean,
    val understandsArabic: Boolean,
    val recommendedTranslationId: String? = null,
    val recommendedTafseerId: String? = null,
) {
    val isRtl: Boolean get() = direction == TextDirection.RTL
    val usesSystemFallbackFont: Boolean get() = uiFontStrategy == UiFontStrategy.SYSTEM

    companion object {
        fun fromFfi(cfg: FfiLanguageConfig): LanguageDescriptor = LanguageDescriptor(
            code = cfg.code.toAppLanguage(),
            bcp47 = cfg.bcp47,
            endonym = cfg.endonym,
            englishName = cfg.englishName,
            direction = when (cfg.direction) {
                FfiTextDirection.LTR -> TextDirection.LTR
                FfiTextDirection.RTL -> TextDirection.RTL
            },
            uiFontStrategy = UiFontStrategy.fromFfi(cfg.uiFont),
            allowsLetterSpacing = cfg.allowsLetterSpacing,
            numberingSystem = when (cfg.numberingSystem) {
                FfiNumberingSystem.LATN -> NumberingSystem.LATN
                FfiNumberingSystem.ARAB -> NumberingSystem.ARAB
                FfiNumberingSystem.ARAB_EXT -> NumberingSystem.ARAB_EXT
                FfiNumberingSystem.DEVA -> NumberingSystem.DEVA
                FfiNumberingSystem.BENG -> NumberingSystem.BENG
            },
            groupSeparator = cfg.groupSeparator,
            decimalSeparator = cfg.decimalSeparator,
            secondaryGroupSize = cfg.secondaryGroupSize.toInt(),
            scriptNameIsArabic = cfg.scriptNameIsArabic,
            understandsArabic = cfg.understandsArabic,
            recommendedTranslationId = cfg.recommendedTranslationId,
            recommendedTafseerId = cfg.recommendedTafseerId,
        )

        /** Minimal projection built from [LanguageCode] when querying a descriptor outside Rust. */
        internal fun fallbackFor(language: LanguageCode): LanguageDescriptor = LanguageDescriptor(
            code = language,
            bcp47 = language.bcp47,
            endonym = language.nativeName,
            englishName = language.englishName,
            direction = language.textDirection,
            uiFontStrategy = when (language) {
                LanguageCode.AR, LanguageCode.UR, LanguageCode.FA -> UiFontStrategy.PLEX_SANS_ARABIC
                LanguageCode.BN, LanguageCode.HI, LanguageCode.HA, LanguageCode.UZ, LanguageCode.ML, LanguageCode.TA ->
                    UiFontStrategy.SYSTEM
                else -> UiFontStrategy.MANROPE
            },
            allowsLetterSpacing = language.allowsLetterSpacing,
            numberingSystem = language.numberingSystem,
            groupSeparator = if (language == LanguageCode.AR) "\u066C" else ",",
            decimalSeparator = if (language == LanguageCode.AR) "\u066B" else ".",
            secondaryGroupSize = 3,
            scriptNameIsArabic = language.usesArabicScript,
            understandsArabic = language == LanguageCode.AR,
        )
    }
}

/**
 * Strictly thin bridge to Rust's `bayaan-i18n` engine via UniFFI (`libbayaan_ffi.so`).
 *
 * 100% of string resolution, `{{var}}` interpolation, CLDR pluralization, localized number
 * formatting, and language config metadata is delegated to Rust — zero Kotlin JSON locale
 * stores or duplicated CLDR tables exist.
 */
interface RustI18nBridge {
    fun currentLanguage(): LanguageCode
    fun setLanguage(language: LanguageCode)
    fun translate(key: String): String
    fun translateWith(key: String, params: Map<String, String>): String
    fun translatePlural(key: String, count: Long, params: Map<String, String>): String
    fun formatNumber(value: Long): String

    /** Replaces the ASCII digits in [text] with the active language's digits. */
    fun localizeDigits(text: String): String = text.replace(Regex("[0-9]")) { formatNumber(it.value.toLong()) }
    fun languageConfigs(): List<FfiLanguageConfig>
    fun supportedLanguages(): List<LanguageCode>
}

/**
 * Production [RustI18nBridge] delegating directly to the live Rust UniFFI [BayaanEngine].
 * Uses an [engineProvider] lambda so hot-reloads or lifecycle rebindings always hit the active engine.
 *
 * Translated text gets the active language's digits, like RN's global `localizedDigits`
 * post-processor (`i18n/index.ts`). Texts that keep Latin digits (licence versions) are read with
 * `BayaanEngine.translateWithLocalized(..., localizeDigits = false)` instead.
 */
class UniFfiRustI18nBridge(
    private val engineProvider: () -> BayaanEngine,
) : RustI18nBridge {

    constructor(engine: BayaanEngine) : this({ engine })

    override fun currentLanguage(): LanguageCode = engineProvider().currentLanguage().toAppLanguage()

    override fun setLanguage(language: LanguageCode) {
        engineProvider().setLanguage(language.toFfiLanguage())
    }

    override fun translate(key: String): String =
        withLocalizedDigits(key, engineProvider().translate(key))

    override fun translateWith(key: String, params: Map<String, String>): String = withLocalizedDigits(
        key,
        engineProvider().translateWith(
            key = key,
            params = params.entries.map { FfiTranslationParam(key = it.key, value = it.value) },
        ),
    )

    override fun translatePlural(
        key: String,
        count: Long,
        params: Map<String, String>,
    ): String = withLocalizedDigits(
        key,
        engineProvider().translatePlural(
            key = key,
            count = count,
            params = params.entries.map { FfiTranslationParam(key = it.key, value = it.value) },
        ),
    )

    override fun formatNumber(value: Long): String = engineProvider().formatNumber(value)

    override fun localizeDigits(text: String): String {
        if (text.none { it in '0'..'9' }) return text
        val engine = engineProvider()
        return engine.localizeDigits(engine.currentLanguage(), text)
    }

    /** Rust returns the key itself when it is missing; callers compare against it to use a fallback. */
    private fun withLocalizedDigits(key: String, text: String): String =
        if (text == key) text else localizeDigits(text)

    override fun languageConfigs(): List<FfiLanguageConfig> = engineProvider().languageConfigs()

    override fun supportedLanguages(): List<LanguageCode> =
        engineProvider().supportedLanguages().map { it.toAppLanguage() }
}

/**
 * Process-wide live localization controller backed 100% by Rust `bayaan-i18n` (`en`/`ar` parity).
 *
 * - Delegates all lookups, `{{var}}` interpolation, CLDR plurals, and digit formatting directly
 *   to [rustBridge] (zero Kotlin JSON string tables).
 * - Publishes immutable [BayaanStrings] snapshots on [strings] so Compose trees switch
 *   language & RTL/LTR direction immediately via `CompositionLocalProvider`.
 * - Integrates cleanly with Android `AppCompatDelegate.setApplicationLocales` (`System`, `en`, `ar`)
 *   persisted across API 24–32 via `AppLocalesMetadataHolderService` and natively on API 33+.
 */
class BayaanLocalizationController(
    private val rustBridge: RustI18nBridge,
    initialLanguage: LanguageCode? = null,
    initialChoice: AppLanguageChoice? = null,
    systemLocaleTags: List<String> = emptyList(),
    expectAppCompatLocaleSync: Boolean = false,
) {
    private val revisionCounter = AtomicLong(1L)
    private val hydratedFromBridge = AtomicBoolean(false)

    internal val hadExplicitInitialChoice: Boolean = initialChoice != null

    @Volatile
    private var cachedConfigs: Map<LanguageCode, LanguageDescriptor> = loadDescriptorsFromRust()

    @Volatile
    private var lastObservedAppCompatChoice: AppLanguageChoice? = readAppCompatLanguageChoice()
        ?: if (expectAppCompatLocaleSync && initialChoice != null && initialChoice != AppLanguageChoice.SYSTEM) {
            initialChoice
        } else {
            null
        }

    private val startingChoice: AppLanguageChoice = initialChoice ?: when (initialLanguage) {
        LanguageCode.EN -> AppLanguageChoice.EN
        LanguageCode.AR -> AppLanguageChoice.AR
        else -> AppLanguageChoice.SYSTEM
    }

    private val startingLanguage: LanguageCode = when {
        startingChoice == AppLanguageChoice.AR -> LanguageCode.AR
        startingChoice == AppLanguageChoice.EN -> LanguageCode.EN
        systemLocaleTags.isNotEmpty() -> resolveSystemShippedLanguage(systemLocaleTags = systemLocaleTags)
        initialLanguage != null -> initialLanguage.coerceToShipped()
        else -> runCatching { rustBridge.currentLanguage() }.getOrDefault(resolveSystemShippedLanguage())
            .coerceToShipped()
    }

    private val _languageChoice = MutableStateFlow(startingChoice)
    val languageChoice: StateFlow<AppLanguageChoice> = _languageChoice.asStateFlow()

    private val _activeLanguage = MutableStateFlow(startingLanguage)
    val activeLanguage: StateFlow<LanguageCode> = _activeLanguage.asStateFlow()

    private val _strings = MutableStateFlow(buildStringsSnapshot(startingLanguage))
    val strings: StateFlow<BayaanStrings> = _strings.asStateFlow()

    init {
        rustBridge.setLanguage(startingLanguage)
    }

    /**
     * Switches the active UI language immediately in Rust and publishes a new [BayaanStrings]
     * snapshot (zero Activity restart flicker).
     */
    fun setLanguage(
        language: LanguageCode,
        syncSystemLocale: Boolean = false,
    ) {
        val effective = language.coerceToShipped()
        rustBridge.setLanguage(effective)
        _activeLanguage.value = effective
        _languageChoice.value = if (effective == LanguageCode.AR) AppLanguageChoice.AR else AppLanguageChoice.EN
        _strings.value = buildStringsSnapshot(effective)
        if (syncSystemLocale) {
            runCatching {
                AppCompatDelegate.setApplicationLocales(
                    LocaleListCompat.forLanguageTags(effective.bcp47),
                )
            }
        }
        lastObservedAppCompatChoice = readAppCompatLanguageChoice()
    }

    /**
     * Applies Android's 3-way language setting (`System` / `English` / `العربية`) matching
     * `develop-ref/app/(tabs)/(d.settings)/language.tsx` and syncs `AppCompatDelegate`.
     */
    fun setLanguageChoice(
        choice: AppLanguageChoice,
        systemLocaleTag: String? = null,
        syncSystemLocale: Boolean = true,
        systemLocaleTags: List<String> = emptyList(),
    ) {
        _languageChoice.value = choice
        val resolved = when (choice) {
            AppLanguageChoice.EN -> LanguageCode.EN
            AppLanguageChoice.AR -> LanguageCode.AR
            AppLanguageChoice.SYSTEM -> resolveSystemShippedLanguage(
                systemLocaleTag = systemLocaleTag,
                systemLocaleTags = systemLocaleTags,
            )
        }
        rustBridge.setLanguage(resolved)
        _activeLanguage.value = resolved
        _strings.value = buildStringsSnapshot(resolved)
        if (syncSystemLocale) {
            val locales = when (choice) {
                AppLanguageChoice.SYSTEM -> LocaleListCompat.getEmptyLocaleList()
                AppLanguageChoice.EN -> LocaleListCompat.forLanguageTags(LanguageCode.EN.bcp47)
                AppLanguageChoice.AR -> LocaleListCompat.forLanguageTags(LanguageCode.AR.bcp47)
            }
            runCatching { AppCompatDelegate.setApplicationLocales(locales) }
        }
        lastObservedAppCompatChoice = readAppCompatLanguageChoice()
    }

    /**
     * One-shot cold-start hydration from persisted Rust `UserDb` settings when this controller
     * was instantiated without an explicit [initialChoice] (prevents default `EN` from clobbering
     * a persisted `SYSTEM` preference on cold launch).
     */
    internal fun hydrateFromPersistedPreferenceIfUnset(
        choice: AppLanguageChoice,
        persistedLanguage: LanguageCode,
        expectAppCompatLocaleSync: Boolean = false,
        systemLocaleTags: List<String> = emptyList(),
    ) {
        if (hadExplicitInitialChoice || !hydratedFromBridge.compareAndSet(false, true)) {
            return
        }
        val appCompatNow = readAppCompatLanguageChoice()
        if (appCompatNow == null && expectAppCompatLocaleSync && choice != AppLanguageChoice.SYSTEM) {
            lastObservedAppCompatChoice = choice
        }
        _languageChoice.value = choice
        val targetLang = when (choice) {
            AppLanguageChoice.EN -> LanguageCode.EN
            AppLanguageChoice.AR -> LanguageCode.AR
            AppLanguageChoice.SYSTEM -> {
                val tags = systemLocaleTags.ifEmpty { readOsSystemLocaleTags() }
                if (tags.isNotEmpty()) {
                    resolveSystemShippedLanguage(systemLocaleTags = tags)
                } else {
                    persistedLanguage.coerceToShipped()
                }
            }
        }
        if (_activeLanguage.value != targetLang) {
            rustBridge.setLanguage(targetLang)
            _activeLanguage.value = targetLang
            _strings.value = buildStringsSnapshot(targetLang)
        }
    }

    /**
     * Reconciles live Compose and Rust localization state with:
     * 1. Android 13+ Per-App Language settings (`AppCompatDelegate.getApplicationLocales()`),
     *    including external overrides to `en`/`ar` and OS resets back to System Default.
     * 2. Live OS locale configuration changes (`onConfigurationChanged`) while in [AppLanguageChoice.SYSTEM].
     *
     * Returns the new `(choice, resolvedLanguage)` pair iff the active choice or language changed.
     */
    fun reconcileWithSystemAndAppLocales(
        systemLocaleTags: List<String> = emptyList(),
        appCompatChoiceOverride: AppLanguageChoice? = null,
        useAppCompatOverride: Boolean = false,
        preferOsSystemLocales: Boolean = false,
    ): Pair<AppLanguageChoice, LanguageCode>? {
        val appCompatChoice = if (useAppCompatOverride) {
            appCompatChoiceOverride
        } else {
            readAppCompatLanguageChoice()
        }
        val currentChoice = _languageChoice.value
        val currentLang = _activeLanguage.value

        if (appCompatChoice != null) {
            lastObservedAppCompatChoice = appCompatChoice
            val targetLang = if (appCompatChoice == AppLanguageChoice.AR) LanguageCode.AR else LanguageCode.EN
            if (currentChoice != appCompatChoice || currentLang != targetLang) {
                _languageChoice.value = appCompatChoice
                rustBridge.setLanguage(targetLang)
                _activeLanguage.value = targetLang
                _strings.value = buildStringsSnapshot(targetLang)
                return appCompatChoice to targetLang
            }
            return null
        }

        val clearedFromOsOverride = lastObservedAppCompatChoice != null
        if (clearedFromOsOverride) {
            lastObservedAppCompatChoice = null
        }
        if (clearedFromOsOverride || currentChoice == AppLanguageChoice.SYSTEM) {
            val osTags = if (clearedFromOsOverride || preferOsSystemLocales) {
                readOsSystemLocaleTags().ifEmpty { systemLocaleTags }
            } else {
                systemLocaleTags.ifEmpty { readOsSystemLocaleTags() }
            }
            val resolvedSystem = resolveSystemShippedLanguage(systemLocaleTags = osTags)
            if (currentChoice != AppLanguageChoice.SYSTEM || currentLang != resolvedSystem) {
                _languageChoice.value = AppLanguageChoice.SYSTEM
                rustBridge.setLanguage(resolvedSystem)
                _activeLanguage.value = resolvedSystem
                _strings.value = buildStringsSnapshot(resolvedSystem)
                return AppLanguageChoice.SYSTEM to resolvedSystem
            }
        }
        return null
    }

    /**
     * Refreshes the emitted [BayaanStrings] snapshot (e.g. after Rust Phase 2 `hydrateBackground`
     * loads full disk locale bundles and emits `FfiEngineEvent.AssetsHydrated`).
     */
    fun reloadCurrentLanguage() {
        cachedConfigs = loadDescriptorsFromRust()
        val current = _activeLanguage.value
        rustBridge.setLanguage(current)
        _strings.value = buildStringsSnapshot(current)
    }

    /** Returns descriptors strictly for Android's shipped `en` and `ar` languages from Rust. */
    fun shippedLanguages(): List<LanguageDescriptor> =
        LanguageCode.SHIPPED.map { descriptorFor(it) }

    /** Returns all language configurations exposed by Rust `bayaan-i18n`. */
    fun allLanguageConfigs(): List<LanguageDescriptor> = cachedConfigs.values.toList()

    /** Returns the Rust-hydrated [LanguageDescriptor] for [language]. */
    fun descriptorFor(language: LanguageCode): LanguageDescriptor =
        cachedConfigs[language] ?: LanguageDescriptor.fallbackFor(language)

    private fun loadDescriptorsFromRust(): Map<LanguageCode, LanguageDescriptor> =
        runCatching {
            rustBridge.languageConfigs()
                .map(LanguageDescriptor::fromFfi)
                .associateBy { it.code }
        }.getOrDefault(emptyMap())

    private fun buildStringsSnapshot(language: LanguageCode): BayaanStrings {
        val resolver = object : StringResolver {
            override fun translate(key: String): String = rustBridge.translate(key)

            override fun translateWith(key: String, params: Map<String, String>): String =
                rustBridge.translateWith(key, params)

            override fun translatePlural(
                key: String,
                count: Long,
                params: Map<String, String>,
            ): String = rustBridge.translatePlural(key, count, params)

            override fun formatNumber(value: Long): String = rustBridge.formatNumber(value)

            override fun localizeDigits(text: String): String = rustBridge.localizeDigits(text)
        }

        return BayaanStrings(
            language = language,
            descriptor = descriptorFor(language),
            resolver = resolver,
            revision = revisionCounter.incrementAndGet(),
        )
    }

    companion object {
        /** Reads Android's active Per-App Locale override (`AppCompatDelegate.getApplicationLocales`), if any. */
        fun readAppCompatLanguageChoice(): AppLanguageChoice? {
            val locales = runCatching { AppCompatDelegate.getApplicationLocales() }.getOrNull()
                ?: return null
            if (locales.isEmpty) return null
            val primary = locales[0]?.toLanguageTag() ?: locales.toLanguageTags()
            if (primary.isNullOrBlank()) return null
            return if (LanguageCode.fromBcp47(primary) == LanguageCode.AR) {
                AppLanguageChoice.AR
            } else {
                AppLanguageChoice.EN
            }
        }

        /** Reads the OS-level system locale list unaffected by per-app `AppCompatDelegate` overrides. */
        internal fun readOsSystemLocaleTags(): List<String> {
            val sysLocales = runCatching { Resources.getSystem()?.configuration?.locales }.getOrNull()
            if (sysLocales != null && !sysLocales.isEmpty) {
                return List(sysLocales.size()) { idx -> sysLocales[idx].toLanguageTag() }
                    .filter { it.isNotBlank() }
            }
            return emptyList()
        }

        /** Resolves a BCP-47 device locale tag or ordered locale list strictly into Bayaan's shipped `en`/`ar` set. */
        fun resolveSystemShippedLanguage(
            systemLocaleTag: String? = null,
            systemLocaleTags: List<String> = emptyList(),
        ): LanguageCode {
            val multiCandidates = systemLocaleTags.filter { it.isNotBlank() }
            val candidates = when {
                multiCandidates.isNotEmpty() -> multiCandidates
                !systemLocaleTag.isNullOrBlank() -> listOf(systemLocaleTag)
                else -> readOsSystemLocaleTags()
            }
            for (tag in candidates) {
                // Not LanguageCode.fromBcp47: it turns a language Bayaan does not know into EN.
                when (tag.trim().split('-', '_').first().lowercase()) {
                    LanguageCode.AR.bcp47 -> return LanguageCode.AR
                    LanguageCode.EN.bcp47 -> return LanguageCode.EN
                    else -> continue
                }
            }
            if (candidates.isNotEmpty()) {
                return LanguageCode.EN
            }
            return if (LanguageCode.fromBcp47(Locale.getDefault().toLanguageTag()) == LanguageCode.AR) {
                LanguageCode.AR
            } else {
                LanguageCode.EN
            }
        }

        private fun LanguageCode.coerceToShipped(): LanguageCode =
            if (this == LanguageCode.AR) LanguageCode.AR else LanguageCode.EN
    }
}

private fun extractConfigurationLocaleTags(configuration: Configuration): List<String> {
    val locales = configuration.locales
    if (locales.isEmpty) return emptyList()
    return List(locales.size()) { idx -> locales[idx].toLanguageTag() }
        .filter { it.isNotBlank() }
}

/**
 * Reconciles live Compose and Rust localization state against persisted `UserDb` settings,
 * Android 13+ Per-App Language (`AppCompatDelegate`), and OS locales — strictly no-op while
 * [isBlockingUpgradeStartup] is `true` so cold-boot RN v2 upgrade migration is never clobbered
 * by pre-migration `i18n.language_preference` or default `app:settings:v1` writes (`R3-BLOCKER-1`).
 *
 * The resolved language is also written to the app settings when they hold another one, even if
 * [controller] did not change: it resolves System by itself at startup, while the player and the
 * reader read the language from the settings.
 */
internal fun reconcileLocalizationHost(
    controller: BayaanLocalizationController,
    app: BayaanApplication?,
    configLocaleTags: List<String>,
    onLanguageReconciled: ((AppLanguageChoice, LanguageCode) -> Unit)? = null,
    isBlockingUpgradeStartup: Boolean = app?.isBlockingUpgradeStartup() == true,
    appCompatChoiceOverride: AppLanguageChoice? = null,
    useAppCompatOverride: Boolean = false,
    canPersistLocale: Boolean = app?.canPersistAppLocale == true,
): Pair<AppLanguageChoice, LanguageCode>? {
    if (isBlockingUpgradeStartup) return null
    val osOrConfigTags = BayaanLocalizationController.readOsSystemLocaleTags()
        .ifEmpty { configLocaleTags }
    if (app != null && app.localizationController === controller) {
        val bridgeState = app.settingsBridge.state.value
        if (bridgeState.hasHydrated) {
            controller.hydrateFromPersistedPreferenceIfUnset(
                choice = bridgeState.languageChoice,
                persistedLanguage = bridgeState.language,
                expectAppCompatLocaleSync = bridgeState.appCompatLocaleSynced,
                systemLocaleTags = osOrConfigTags,
            )
        }
    }
    val changed = controller.reconcileWithSystemAndAppLocales(
        systemLocaleTags = osOrConfigTags,
        appCompatChoiceOverride = appCompatChoiceOverride,
        useAppCompatOverride = useAppCompatOverride,
        preferOsSystemLocales = true,
    )
    if (changed != null) {
        onLanguageReconciled?.invoke(changed.first, changed.second)
    }
    if (app != null && app.localizationController === controller) {
        val choice = controller.languageChoice.value
        val resolved = controller.activeLanguage.value
        val bridgeState = app.settingsBridge.state.value
        val isOutdated = if (bridgeState.languageChoice != choice) {
            // Without a change here, the stored choice is the newer one (e.g. an imported setting).
            changed != null
        } else {
            // The repository can still hold the engine's initial language from before [controller]
            // set the resolved one, which the bridge already read.
            bridgeState.language != resolved ||
                app.repository.observePreferences().value.language != resolved
        }
        // AppCompat stores a language only through its own activity, so an import that ran without one
        // leaves that to the app's first screen.
        val isUnstored = canPersistLocale &&
            choice != AppLanguageChoice.SYSTEM &&
            bridgeState.languageChoice == choice &&
            !bridgeState.appCompatLocaleSynced
        if (bridgeState.hasHydrated && isUnstored &&
            BayaanLocalizationController.readAppCompatLanguageChoice() == null
        ) {
            controller.setLanguageChoice(choice)
        }
        val synced = canPersistLocale &&
            choice != AppLanguageChoice.SYSTEM &&
            BayaanLocalizationController.readAppCompatLanguageChoice() == choice
        if (bridgeState.hasHydrated && (isOutdated || (isUnstored && synced))) {
            app.settingsBridge.setLanguageChoice(
                choice = choice,
                resolvedLanguage = resolved,
                appCompatLocaleSynced = synced,
            )
        }
    }
    return changed
}

/**
 * Live Compose localization host providing [LocalLayoutDirection], [LocalBayaanStrings],
 * [LocalBayaanFontFamily], and [LocalLanguageDescriptor] reactively with zero Activity flicker.
 *
 * Also reconciles external Android 13+ Per-App Language overrides (`AppCompatDelegate`) and
 * live OS locale changes (`LocalConfiguration`) whenever the host starts, resumes, or reconfigures.
 */
@Composable
fun BayaanLocalizationProvider(
    controller: BayaanLocalizationController,
    fontProvider: LocaleFontProvider? = null,
    onLanguageReconciled: ((AppLanguageChoice, LanguageCode) -> Unit)? = null,
    content: @Composable () -> Unit,
) {
    val configuration = LocalConfiguration.current
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val configLocaleTags = remember(configuration) {
        extractConfigurationLocaleTags(configuration)
    }

    fun reconcileNow() {
        val app = context.applicationContext as? BayaanApplication
        if (app?.isBlockingUpgradeStartup() == true) return
        reconcileLocalizationHost(
            controller = controller,
            app = app,
            configLocaleTags = configLocaleTags,
            onLanguageReconciled = onLanguageReconciled,
            isBlockingUpgradeStartup = false,
        )
    }

    LaunchedEffect(controller, configLocaleTags) {
        val app = context.applicationContext as? BayaanApplication
        if (app != null && app.startupError == null && app.isBlockingUpgradeStartup()) {
            app.upgradeMigrator.state.first { !app.isBlockingUpgradeStartup() }
        }
        reconcileNow()
    }

    DisposableEffect(controller, lifecycleOwner, configLocaleTags) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_START || event == Lifecycle.Event.ON_RESUME) {
                reconcileNow()
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    val strings by controller.strings.collectAsStateWithLifecycle()
    val fontFamily = remember(strings.language, strings.descriptor, fontProvider) {
        fontProvider?.uiFontFamilyFor(strings.descriptor) ?: FontFamily.SansSerif
    }

    CompositionLocalProvider(
        LocalLayoutDirection provides strings.layoutDirection,
        LocalBayaanStrings provides strings,
        LocalBayaanFontFamily provides fontFamily,
        LocalLanguageDescriptor provides strings.descriptor,
        content = content,
    )
}

// ── Bidirectional LanguageCode Mappers (App Model <-> Rust UniFFI Model) ──────

internal fun LanguageCode.toFfiLanguage(): FfiLanguageCode = when (this) {
    LanguageCode.EN -> FfiLanguageCode.EN
    LanguageCode.AR -> FfiLanguageCode.AR
    LanguageCode.ID -> FfiLanguageCode.ID
    LanguageCode.UR -> FfiLanguageCode.UR
    LanguageCode.TR -> FfiLanguageCode.TR
    LanguageCode.FR -> FfiLanguageCode.FR
    LanguageCode.BN -> FfiLanguageCode.BN
    LanguageCode.MS -> FfiLanguageCode.MS
    LanguageCode.FA -> FfiLanguageCode.FA
    LanguageCode.ES -> FfiLanguageCode.ES
    LanguageCode.DE -> FfiLanguageCode.DE
    LanguageCode.RU -> FfiLanguageCode.RU
    LanguageCode.HI -> FfiLanguageCode.HI
    LanguageCode.SW -> FfiLanguageCode.SW
    LanguageCode.HA -> FfiLanguageCode.HA
    LanguageCode.UZ -> FfiLanguageCode.UZ
    LanguageCode.BS -> FfiLanguageCode.BS
    LanguageCode.NL -> FfiLanguageCode.NL
    LanguageCode.ML -> FfiLanguageCode.ML
    LanguageCode.TA -> FfiLanguageCode.TA
}

internal fun FfiLanguageCode.toAppLanguage(): LanguageCode = when (this) {
    FfiLanguageCode.EN -> LanguageCode.EN
    FfiLanguageCode.AR -> LanguageCode.AR
    FfiLanguageCode.ID -> LanguageCode.ID
    FfiLanguageCode.UR -> LanguageCode.UR
    FfiLanguageCode.TR -> LanguageCode.TR
    FfiLanguageCode.FR -> LanguageCode.FR
    FfiLanguageCode.BN -> LanguageCode.BN
    FfiLanguageCode.MS -> LanguageCode.MS
    FfiLanguageCode.FA -> LanguageCode.FA
    FfiLanguageCode.ES -> LanguageCode.ES
    FfiLanguageCode.DE -> LanguageCode.DE
    FfiLanguageCode.RU -> LanguageCode.RU
    FfiLanguageCode.HI -> LanguageCode.HI
    FfiLanguageCode.SW -> LanguageCode.SW
    FfiLanguageCode.HA -> LanguageCode.HA
    FfiLanguageCode.UZ -> LanguageCode.UZ
    FfiLanguageCode.BS -> LanguageCode.BS
    FfiLanguageCode.NL -> LanguageCode.NL
    FfiLanguageCode.ML -> LanguageCode.ML
    FfiLanguageCode.TA -> LanguageCode.TA
}
