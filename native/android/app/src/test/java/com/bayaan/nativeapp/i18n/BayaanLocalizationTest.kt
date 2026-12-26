package com.bayaan.nativeapp.i18n

import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiLanguageConfig
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.theme.UiFontStrategy
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class BayaanLocalizationTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Test
    fun rustLanguageConfigsCoverAll20LanguagesWithExactFontAndScriptGuardrails() {
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val controller = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val allConfigs = controller.allLanguageConfigs()
            assertEquals(20, allConfigs.size)
            assertEquals(LanguageCode.entries.toSet(), allConfigs.map { it.code }.toSet())

            // Shipped Android locales strictly match origin/develop (en, ar).
            assertEquals(listOf(LanguageCode.EN, LanguageCode.AR), controller.shippedLanguages().map { it.code })

            // Exact RTL set: ar, ur, fa
            val rtlLanguages = allConfigs.filter { it.isRtl }.map { it.code }.toSet()
            assertEquals(setOf(LanguageCode.AR, LanguageCode.UR, LanguageCode.FA), rtlLanguages)

            // Exact IBM Plex Sans Arabic set: ar, ur, fa
            val plexLanguages = allConfigs
                .filter { it.uiFontStrategy == UiFontStrategy.PLEX_SANS_ARABIC }
                .map { it.code }
                .toSet()
            assertEquals(setOf(LanguageCode.AR, LanguageCode.UR, LanguageCode.FA), plexLanguages)

            // Exact OS system fallback set: bn, hi, ml, ta, ha, uz
            val systemFallback = allConfigs
                .filter { it.uiFontStrategy == UiFontStrategy.SYSTEM }
                .map { it.code }
                .toSet()
            assertEquals(
                setOf(
                    LanguageCode.BN,
                    LanguageCode.HI,
                    LanguageCode.ML,
                    LanguageCode.TA,
                    LanguageCode.HA,
                    LanguageCode.UZ,
                ),
                systemFallback,
            )

            // Cursive & Indic scripts strictly forbid letter spacing.
            val noLetterSpacing = allConfigs
                .filterNot { it.allowsLetterSpacing }
                .map { it.code }
                .toSet()
            assertEquals(
                setOf(
                    LanguageCode.AR,
                    LanguageCode.UR,
                    LanguageCode.FA,
                    LanguageCode.BN,
                    LanguageCode.HI,
                    LanguageCode.ML,
                    LanguageCode.TA,
                ),
                noLetterSpacing,
            )

            // South Asian lakh/crore grouping width == 2.
            val southAsian = allConfigs
                .filter { it.secondaryGroupSize == 2 }
                .map { it.code }
                .toSet()
            assertEquals(
                setOf(LanguageCode.BN, LanguageCode.HI, LanguageCode.ML, LanguageCode.TA),
                southAsian,
            )
        }
    }

    @Test
    fun liveRustI18nTranslatesInterpolatesFormatsNumbersAndSwitchesRtlWithoutRestart() {
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val controller = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine.engine },
                initialLanguage = LanguageCode.EN,
            )

            assertEquals(LanguageCode.EN, controller.activeLanguage.value)
            assertEquals(LayoutDirection.Ltr, controller.strings.value.layoutDirection)
            assertFalse(controller.strings.value.isRtl)
            assertTrue(controller.strings.value.allowsLetterSpacing)
            assertEquals("6,236", controller.strings.value.formatNumber(6236))

            // Switch live to Arabic (RTL + Arabic-Indic digits + zero letter spacing)
            controller.setLanguage(LanguageCode.AR, syncSystemLocale = false)
            assertEquals(LanguageCode.AR, controller.activeLanguage.value)
            assertEquals(LayoutDirection.Rtl, controller.strings.value.layoutDirection)
            assertTrue(controller.strings.value.isRtl)
            assertFalse(controller.strings.value.allowsLetterSpacing)
            assertEquals("٦٬٢٣٦", controller.strings.value.formatNumber(6236))

            // 3-way picker: SYSTEM resolves into shipped en/ar strictly
            controller.setLanguageChoice(
                choice = AppLanguageChoice.SYSTEM,
                systemLocaleTag = "ar-EG",
                syncSystemLocale = false,
            )
            assertEquals(AppLanguageChoice.SYSTEM, controller.languageChoice.value)
            assertEquals(LanguageCode.AR, controller.activeLanguage.value)

            controller.setLanguageChoice(
                choice = AppLanguageChoice.SYSTEM,
                systemLocaleTag = "fr-FR",
                syncSystemLocale = false,
            )
            assertEquals(LanguageCode.EN, controller.activeLanguage.value)
        }
    }

    // @ai-start
    @Test
    fun translatedTextUsesTheDigitsOfTheLanguage() {
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val controller = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val fontKey = "settings:mushafSettings.fonts.dkV1.label"
            val rawCount = mapOf("count" to "12")
            val rawPage = mapOf("number" to "12")

            val en = controller.strings.value
            assertEquals(engine.engine.translate(fontKey), en.get(fontKey))
            assertEquals("Page 12", en.format("common:labels.pageNumber", rawPage))
            assertEquals("2:255", en.verseRef(VerseKey(2, 255)))

            controller.setLanguage(LanguageCode.AR, syncSystemLocale = false)
            val ar = controller.strings.value
            assertEquals("المدني ١٤٠٥", ar.get(fontKey))
            assertEquals("صفحة ١٢", ar.format("common:labels.pageNumber", rawPage))
            assertEquals("١٢ سورة", ar.plural("common:counts.surahs", 12, rawCount))
            assertEquals("٢:٢٥٥", ar.verseRef(VerseKey(2, 255)))
            assertEquals("fallback 1", ar.get("common:missing.key1", "fallback 1"))
            assertEquals("fallback 1", ar.format("common:missing.key1", rawPage, "fallback 1"))
            assertEquals("fallback 1", ar.plural("common:missing.key1", 12, fallback = "fallback 1"))
        }
    }

    @Test
    fun systemLanguageSkipsDeviceLanguagesBayaanDoesNotKnow() {
        fun resolve(vararg tags: String) =
            BayaanLocalizationController.resolveSystemShippedLanguage(systemLocaleTags = tags.toList())

        assertEquals(LanguageCode.AR, resolve("so-SO", "ar-EG"))
        assertEquals(LanguageCode.AR, resolve("zh-Hans-CN", "pt-BR", "ar", "en-US"))
        assertEquals(LanguageCode.EN, resolve("ps-AF", "en-GB", "ar-SA"))
        assertEquals(LanguageCode.EN, resolve("so-SO"))
    }
    // @ai-end

    @Test
    fun controllerDelegatesCustomRustBridgeCleanly() {
        var rustLang = LanguageCode.EN
        val fakeRust = object : RustI18nBridge {
            override fun currentLanguage(): LanguageCode = rustLang
            override fun setLanguage(language: LanguageCode) {
                rustLang = language
            }

            override fun translate(key: String): String =
                if (key == "common:tabs.home") {
                    if (rustLang == LanguageCode.AR) "الرئيسية" else "Home"
                } else {
                    key
                }

            override fun translateWith(key: String, params: Map<String, String>): String =
                "$key:${params.entries.joinToString(",") { "${it.key}=${it.value}" }}"

            override fun translatePlural(
                key: String,
                count: Long,
                params: Map<String, String>,
            ): String = "$key#$count"

            override fun formatNumber(value: Long): String = "RUST-$value"
            override fun localizeDigits(text: String): String = text
            override fun languageConfigs(): List<FfiLanguageConfig> = emptyList()
            override fun supportedLanguages(): List<LanguageCode> = LanguageCode.SHIPPED
        }

        val controller = BayaanLocalizationController(
            rustBridge = fakeRust,
            initialLanguage = LanguageCode.EN,
        )
        assertEquals("Home", controller.strings.value.tabHome)
        assertEquals("RUST-604", controller.strings.value.formatNumber(604))

        controller.setLanguage(LanguageCode.AR, syncSystemLocale = false)
        assertEquals(LanguageCode.AR, rustLang)
        assertEquals(LayoutDirection.Rtl, controller.strings.value.layoutDirection)
        assertEquals("الرئيسية", controller.strings.value.tabHome)
        assertEquals("common:counts.surahs#5", controller.strings.value.surahCount(5))
    }

    @Test
    fun localeFontProviderMatchesBayaanTypeScaleAndScriptSafety() {
        val fontsDir = File(tempFolder.root, "fonts").apply { mkdirs() }
        val provider = LocaleFontProvider(fontsDir = fontsDir)

        // System-fallback scripts always return SansSerif and expect 0 bundled font files.
        assertEquals(FontFamily.SansSerif, provider.uiFontFamilyFor(LanguageCode.BN))
        assertTrue(provider.expectedUiFontFiles(LanguageCode.HA).isEmpty())
        assertTrue(provider.expectedUiFontFiles(LanguageCode.UZ).isEmpty())
        assertEquals(7, provider.expectedUiFontFiles(LanguageCode.EN).size)
        assertEquals(6, provider.expectedUiFontFiles(LanguageCode.AR).size)

        // Script-safe letter-spacing guardrail.
        assertEquals(0.sp, provider.uiLetterSpacing(0.4.sp, LanguageCode.AR))
        assertEquals(0.sp, provider.uiLetterSpacing(0.4.sp, LanguageCode.BN))
        assertEquals(0.sp, provider.uiLetterSpacing(0.4.sp, LanguageCode.TA))
        assertEquals(0.4.sp, provider.uiLetterSpacing(0.4.sp, LanguageCode.EN))

        // Exact UI_DESIGN_SPEC.md §2.1 base scale.
        val enTypo = provider.buildTypographyFor(LanguageCode.EN)
        assertEquals(30.sp, enTypo.displaySmall.fontSize)
        assertEquals(18.sp, enTypo.titleLarge.fontSize)
        assertEquals(16.sp, enTypo.bodyLarge.fontSize)
        assertEquals(14.sp, enTypo.bodyMedium.fontSize)
        assertEquals(12.sp, enTypo.bodySmall.fontSize)
        assertEquals(10.sp, enTypo.labelSmall.fontSize)

        val arTypo = provider.buildTypographyFor(LanguageCode.AR)
        assertEquals(0.sp, arTypo.titleLarge.letterSpacing)
        assertEquals(0.sp, arTypo.bodyLarge.letterSpacing)
        assertEquals(0.sp, arTypo.labelSmall.letterSpacing)
    }

    @Test
    fun appLanguageChoiceParsesJsonQuotedMigratedValuesAndReconcilesLiveOverrides() {
        assertEquals(AppLanguageChoice.AR, AppLanguageChoice.fromStorage("ar"))
        assertEquals(AppLanguageChoice.AR, AppLanguageChoice.fromStorage("\"ar\""))
        assertEquals(AppLanguageChoice.EN, AppLanguageChoice.fromStorage(" \"EN\" "))
        assertEquals(AppLanguageChoice.SYSTEM, AppLanguageChoice.fromStorage("\"system\""))
        assertEquals(AppLanguageChoice.SYSTEM, AppLanguageChoice.fromStorage(null))

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val controller = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine.engine },
                initialLanguage = LanguageCode.EN,
                initialChoice = AppLanguageChoice.SYSTEM,
            )

            // 1. Live OS locale change in SYSTEM mode: en-US -> ar-EG -> fr-FR
            val toAr = controller.reconcileWithSystemAndAppLocales(
                systemLocaleTags = listOf("ar-EG", "en-US"),
                appCompatChoiceOverride = null,
                useAppCompatOverride = true,
            )
            assertEquals(AppLanguageChoice.SYSTEM to LanguageCode.AR, toAr)
            assertEquals(LanguageCode.AR, controller.activeLanguage.value)
            assertEquals(LayoutDirection.Rtl, controller.strings.value.layoutDirection)

            val toFr = controller.reconcileWithSystemAndAppLocales(
                systemLocaleTags = listOf("fr-FR", "de-DE"),
                appCompatChoiceOverride = null,
                useAppCompatOverride = true,
            )
            assertEquals(AppLanguageChoice.SYSTEM to LanguageCode.EN, toFr)
            assertEquals(LanguageCode.EN, controller.activeLanguage.value)

            // 2. External Android 13+ Per-App Locale override to AR
            val osOverride = controller.reconcileWithSystemAndAppLocales(
                systemLocaleTags = listOf("en-US"),
                appCompatChoiceOverride = AppLanguageChoice.AR,
                useAppCompatOverride = true,
            )
            assertEquals(AppLanguageChoice.AR to LanguageCode.AR, osOverride)
            assertEquals(AppLanguageChoice.AR, controller.languageChoice.value)
            assertEquals(LayoutDirection.Rtl, controller.strings.value.layoutDirection)

            // 3. External OS Per-App Locale cleared back to System default -> reconciles back to SYSTEM + EN
            val cleared = controller.reconcileWithSystemAndAppLocales(
                systemLocaleTags = listOf("en-US"),
                appCompatChoiceOverride = null,
                useAppCompatOverride = true,
            )
            assertEquals(AppLanguageChoice.SYSTEM to LanguageCode.EN, cleared)
            assertEquals(AppLanguageChoice.SYSTEM, controller.languageChoice.value)
            assertEquals(LanguageCode.EN, controller.activeLanguage.value)

            // 4. Explicit AR without prior AppCompat override must NOT be clobbered by empty AppCompat list
            val explicitAr = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine.engine },
                initialLanguage = LanguageCode.AR,
            )
            val unchanged = explicitAr.reconcileWithSystemAndAppLocales(
                systemLocaleTags = listOf("en-US"),
                appCompatChoiceOverride = null,
                useAppCompatOverride = true,
            )
            assertEquals(null, unchanged)
            assertEquals(LanguageCode.AR, explicitAr.activeLanguage.value)
            assertEquals(AppLanguageChoice.AR, explicitAr.languageChoice.value)
        }
    }

    @Test
    fun multiLocaleSystemResolutionColdStartHydrationAndDeadProcessOsResetWorkCorrectly() {
        // 1. Ordered multi-locale resolution must scan all tags (never short-circuit on tag[0]).
        assertEquals(
            LanguageCode.AR,
            BayaanLocalizationController.resolveSystemShippedLanguage(
                systemLocaleTag = "fr-FR",
                systemLocaleTags = listOf("fr-FR", "ar-EG"),
            ),
        )
        assertEquals(
            LanguageCode.EN,
            BayaanLocalizationController.resolveSystemShippedLanguage(
                systemLocaleTag = null,
                systemLocaleTags = listOf("de-DE", "en-GB", "ar-EG"),
            ),
        )
        assertEquals(
            LanguageCode.EN,
            BayaanLocalizationController.resolveSystemShippedLanguage(
                systemLocaleTag = null,
                systemLocaleTags = listOf("fr-FR", "de-DE"),
            ),
        )

        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            // 2. Cold-start with explicit SYSTEM + Arabic OS locale starts directly in AR/RTL without losing SYSTEM.
            val coldSystemAr = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine.engine },
                initialLanguage = LanguageCode.EN,
                initialChoice = AppLanguageChoice.SYSTEM,
                systemLocaleTags = listOf("fr-FR", "ar-EG"),
            )
            assertEquals(AppLanguageChoice.SYSTEM, coldSystemAr.languageChoice.value)
            assertEquals(LanguageCode.AR, coldSystemAr.activeLanguage.value)
            assertEquals(LayoutDirection.Rtl, coldSystemAr.strings.value.layoutDirection)
            assertFalse(coldSystemAr.strings.value.allowsLetterSpacing)

            // 3. Cold-start controller initialized without explicit choice hydrates persisted SYSTEM from UserDb
            //    without clobbering it to EN.
            val implicitController = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine.engine },
                initialLanguage = LanguageCode.EN,
            )
            assertFalse(implicitController.hadExplicitInitialChoice)
            implicitController.hydrateFromPersistedPreferenceIfUnset(
                choice = AppLanguageChoice.SYSTEM,
                persistedLanguage = LanguageCode.EN,
                systemLocaleTags = listOf("ar-SA"),
            )
            assertEquals(AppLanguageChoice.SYSTEM, implicitController.languageChoice.value)
            assertEquals(LanguageCode.AR, implicitController.activeLanguage.value)
            assertEquals(LayoutDirection.Rtl, implicitController.strings.value.layoutDirection)

            // 4. Cold-start Android 13+ OS per-app reset (AR -> System default while process was dead)
            //    detected when expectAppCompatLocaleSync = true and AppCompat list is now empty.
            val deadProcessReset = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine.engine },
                initialLanguage = LanguageCode.AR,
                initialChoice = AppLanguageChoice.AR,
                expectAppCompatLocaleSync = true,
            )
            val resetOutcome = deadProcessReset.reconcileWithSystemAndAppLocales(
                systemLocaleTags = listOf("en-US"),
                appCompatChoiceOverride = null,
                useAppCompatOverride = true,
            )
            assertEquals(AppLanguageChoice.SYSTEM to LanguageCode.EN, resetOutcome)
            assertEquals(AppLanguageChoice.SYSTEM, deadProcessReset.languageChoice.value)
            assertEquals(LanguageCode.EN, deadProcessReset.activeLanguage.value)
            assertEquals(LayoutDirection.Ltr, deadProcessReset.strings.value.layoutDirection)
        }
    }

    @Test
    fun reconcileLocalizationHostNoOpsWhileBlockingUpgradeStartupEvenWithAppCompatOverride() {
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val controller = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine.engine },
                initialLanguage = LanguageCode.EN,
                initialChoice = AppLanguageChoice.SYSTEM,
            )
            var callbackInvoked = false

            // While cold-boot RN v2 upgrade migration is blocking startup, reconciliation MUST no-op
            // even when an Android 13+ Per-App Language override or OS locale shift is present.
            val blocked = reconcileLocalizationHost(
                controller = controller,
                app = null,
                configLocaleTags = listOf("ar-EG"),
                onLanguageReconciled = { _, _ -> callbackInvoked = true },
                isBlockingUpgradeStartup = true,
                appCompatChoiceOverride = AppLanguageChoice.AR,
                useAppCompatOverride = true,
            )
            assertEquals(null, blocked)
            assertFalse("Callback must NOT fire while blocking upgrade startup", callbackInvoked)
            assertEquals(AppLanguageChoice.SYSTEM, controller.languageChoice.value)
            assertEquals(LanguageCode.EN, controller.activeLanguage.value)

            // Once upgrade migration unblocks, normal reconciliation resumes cleanly.
            val unblocked = reconcileLocalizationHost(
                controller = controller,
                app = null,
                configLocaleTags = listOf("en-US"),
                onLanguageReconciled = { _, _ -> callbackInvoked = true },
                isBlockingUpgradeStartup = false,
                appCompatChoiceOverride = AppLanguageChoice.AR,
                useAppCompatOverride = true,
            )
            assertEquals(AppLanguageChoice.AR to LanguageCode.AR, unblocked)
            assertTrue("Callback must fire once unblocked", callbackInvoked)
            assertEquals(AppLanguageChoice.AR, controller.languageChoice.value)
            assertEquals(LanguageCode.AR, controller.activeLanguage.value)
        }
    }
}
