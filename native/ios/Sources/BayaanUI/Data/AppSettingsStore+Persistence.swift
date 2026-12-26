import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

extension AppSettingsStore {
    /// Targeted refresh for `EngineEvent.userDataChanged(domains)` that skips unrelated domains
    /// and suppresses immediate self-echo reloads triggered by writes originating in this store.
    public func refreshIfNeeded(
        domains: Set<UserDataDomain>,
        deviceLocaleTags: [String] = Locale.preferredLanguages,
        systemIsDark: Bool? = nil,
        force: Bool = false
    ) {
        guard force || domains.contains(.settings) || domains.contains(.analytics) else {
            return
        }
        if !force && consumeSelfEchoIfFresh() {
            return
        }
        refreshFromEngine(deviceLocaleTags: deviceLocaleTags, systemIsDark: systemIsDark)
    }

    /// Re-reads the two "Reciter choice" preferences. The Select Reciter sheet writes them straight to
    /// Rust, which emits no event for a plain preference.
    public func refreshReciterChoiceFromEngine() {
        let askEveryTimePref = try? engine.getPreference(key: PrefKeys.askEveryTime)
        let defaultSelectionPref = try? engine.getPreference(key: PrefKeys.defaultReciterSelection)
        isHydrating = true
        defer { isHydrating = false }
        let nextAskEveryTime = askEveryTimePref.map { $0 != "0" } ?? true
        if askEveryTime != nextAskEveryTime { askEveryTime = nextAskEveryTime }
        let nextDefaultSelection = defaultSelectionPref.flatMap(ReciterChoiceAction.init(rawValue:))
        if defaultReciterSelection != nextDefaultSelection { defaultReciterSelection = nextDefaultSelection }
    }

    /// Reloads observable properties from Rust `UserDb` (e.g., on `EngineEvent.userDataChanged([.settings])`).
    public func refreshFromEngine(
        deviceLocaleTags: [String] = Locale.preferredLanguages,
        systemIsDark: Bool? = nil
    ) {
        if allReadingThemes.isEmpty {
            let nextThemes = engine.readingThemeDefinitions()
            if allReadingThemes != nextThemes {
                allReadingThemes = nextThemes
            }
        }
        if supportedLanguageConfigs.isEmpty {
            let nextLangConfigs = engine.languageConfigs()
            if supportedLanguageConfigs != nextLangConfigs {
                supportedLanguageConfigs = nextLangConfigs
            }
        }
        guard let snapshot = try? engine.getAppSettings() else { return }
        let session = try? engine.getMushafSessionState()
        let appearancePref = try? engine.getPreference(key: PrefKeys.appearanceMode)
        let activeThemePref = try? engine.getPreference(key: PrefKeys.activeReadingThemeId)
        let accentPref = try? engine.getPreference(key: PrefKeys.accentColor)
        let readingModePref = try? engine.getPreference(key: PrefKeys.readingMode)
        let scrollDirectionPref = try? engine.getPreference(key: PrefKeys.scrollDirection)
        let hifzTabPref = try? engine.getPreference(key: PrefKeys.showHifzTab)
        let langPref = Self.unwrapJsonStringPreference(try? engine.getPreference(key: PrefKeys.languagePreference))
        let hasRatedPref = Self.unwrapJsonStringPreference(try? engine.getPreference(key: PrefKeys.hasRated))
        let tafseerClearedPref = try? engine.getPreference(key: PrefKeys.activeTafseerCleared)
        #if DEBUG
        let devMenuPref = try? engine.getPreference(key: PrefKeys.showFloatingDevMenu)
        #endif

        let storedLanguagePref = langPref ?? "system"
        let heldLanguage = storedLanguagePref == "system" ? sessionLanguage : nil
        let resolvedLang = heldLanguage ?? engine.resolveLanguagePreference(
            storedPreference: storedLanguagePref,
            deviceLocaleTags: deviceLocaleTags,
            shippedOnly: true
        ).resolvedLanguage
        let hydratedAids = (try? engine.getReadingAidsForLanguage(resolvedLang))
            ?? engine.defaultReadingAidsForLanguage(resolvedLang)
        let hydratedAppearance = BayaanAppearanceSegment(rawValue: snapshot.appearanceMode)
            ?? appearancePref.flatMap(BayaanAppearanceSegment.init(rawValue:))
            ?? .system
        if let systemIsDark, injectedSystemIsDark != nil {
            injectedSystemIsDark = systemIsDark
        }
        let osIsDark = systemIsDark
            ?? injectedSystemIsDark
            ?? BayaanAppearanceController.shared.currentSystemIsDark()
        let resolvedTheme = Self.resolveEffectiveReadingTheme(
            engine: engine,
            appearance: hydratedAppearance,
            activeThemePref: activeThemePref,
            lightThemeId: snapshot.readingThemeId,
            darkThemeId: snapshot.darkReadingThemeId,
            systemIsDark: osIsDark
        )
        let hydratedReadingMode: MushafReadingMode
        if snapshot.viewMode == "list" {
            hydratedReadingMode = .verseByVerse
        } else if let prefMode = readingModePref.flatMap(MushafReadingMode.init(rawValue:)),
                  prefMode != .verseByVerse
        {
            hydratedReadingMode = prefMode
        } else {
            hydratedReadingMode = .classicPage
        }

        isHydrating = true
        if readingAids != hydratedAids { readingAids = hydratedAids }
        if appearanceMode != hydratedAppearance { appearanceMode = hydratedAppearance }
        if readingTheme != resolvedTheme { readingTheme = resolvedTheme }
        let nextDarkTheme = BayaanReadingTheme(rawValue: snapshot.darkReadingThemeId) ?? .navy
        if darkReadingTheme != nextDarkTheme { darkReadingTheme = nextDarkTheme }
        let nextAccent = BayaanAccentColor(rawValue: accentPref ?? "") ?? .blue
        if accentColor != nextAccent { accentColor = nextAccent }
        let nextScript: MushafScript = (snapshot.updatedAtMs == 0 && snapshot.mushafScript == .madani1421)
            ? .madani1405
            : snapshot.mushafScript
        if mushafScript != nextScript { mushafScript = nextScript }
        if rewayah != snapshot.rewayah { rewayah = snapshot.rewayah }
        if language != resolvedLang { language = resolvedLang }
        if languagePreference != storedLanguagePref { languagePreference = storedLanguagePref }
        if tajweedEnabled != snapshot.tajweedEnabled { tajweedEnabled = snapshot.tajweedEnabled }
        if rewayahDiffsEnabled != snapshot.rewayahHighlightsEnabled { rewayahDiffsEnabled = snapshot.rewayahHighlightsEnabled }
        if allahHighlight != snapshot.allahNameHighlightColor { allahHighlight = snapshot.allahNameHighlightColor }
        if readingMode != hydratedReadingMode { readingMode = hydratedReadingMode }
        let nextPageDesign: MushafPageDesign = snapshot.pageDesign == "fullscreen" ? .fullscreen : .book
        if pageDesign != nextPageDesign { pageDesign = nextPageDesign }
        let nextScrollDir = Self.resolveScrollDirection(
            snapshot: snapshot,
            scrollDirectionPref: scrollDirectionPref
        )
        if scrollDirection != nextScrollDir { scrollDirection = nextScrollDir }
        if arabicFontScale != snapshot.arabicFontScale { arabicFontScale = snapshot.arabicFontScale }
        if translationFontScale != snapshot.translationFontScale { translationFontScale = snapshot.translationFontScale }
        let nextTranslationLevel = MushafReaderStore.savedTranslationLevel(
            engine: engine, scale: snapshot.translationFontScale
        ) ?? 3
        if translationFontSizeLevel != nextTranslationLevel { translationFontSizeLevel = nextTranslationLevel }
        let nextTransliterationLevel = MushafReaderStore.savedLevel(
            engine: engine, key: MushafReaderStore.transliterationFontSizePrefKey
        ) ?? 3
        if transliterationFontSizeLevel != nextTransliterationLevel { transliterationFontSizeLevel = nextTransliterationLevel }
        let nextWeight = Self.parseTextWeight(snapshot.arabicTextWeight)
        if arabicTextWeight != nextWeight { arabicTextWeight = nextWeight }
        if showThemes != snapshot.showThemes { showThemes = snapshot.showThemes }
        if lastScreenWasMushaf != snapshot.lastScreenWasMushaf { lastScreenWasMushaf = snapshot.lastScreenWasMushaf }
        if keepScreenAwake != snapshot.keepScreenAwake { keepScreenAwake = snapshot.keepScreenAwake }
        let nextShowHifz = hifzTabPref == "1"
        if showHifzTab != nextShowHifz { showHifzTab = nextShowHifz }
        let nextDefaultReciter = snapshot.defaultReciterId ?? BayaanAudioPlayer.defaultReciterId
        if defaultReciterId != nextDefaultReciter { defaultReciterId = nextDefaultReciter }
        if playbackSpeed != snapshot.playbackSpeed { playbackSpeed = snapshot.playbackSpeed }
        if activeTranslationIds != snapshot.activeTranslationIds { activeTranslationIds = snapshot.activeTranslationIds }
        if let taf = snapshot.activeTafseerId, let tafInt = Int(taf) {
            if activeTafseerIds != [tafInt] { activeTafseerIds = [tafInt] }
        } else if tafseerClearedPref == "1" {
            if !activeTafseerIds.isEmpty { activeTafseerIds = [] }
        }
        if wbwEnabled != snapshot.showWbw { wbwEnabled = snapshot.showWbw }
        if recitationHideText != snapshot.recitationHideText { recitationHideText = snapshot.recitationHideText }
        if recitationCheckMistakes != snapshot.recitationCheckMistakes { recitationCheckMistakes = snapshot.recitationCheckMistakes }
        if recitationMistakeHaptics != snapshot.recitationMistakeHaptics { recitationMistakeHaptics = snapshot.recitationMistakeHaptics }
        if hapticsEnabled != snapshot.hapticsEnabled { hapticsEnabled = snapshot.hapticsEnabled }
        if analyticsConsent != snapshot.analyticsConsent { analyticsConsent = snapshot.analyticsConsent }
        if !hasHydratedAnalyticsConsent { hasHydratedAnalyticsConsent = true }
        let nextHasRated = (hasRatedPref == "true")
        if hasRatedApp != nextHasRated { hasRatedApp = nextHasRated }
        if let page = session?.page {
            if !hasSavedReadingSession { hasSavedReadingSession = true }
            if lastReadPage != page { lastReadPage = page }
        } else if hasSavedReadingSession {
            hasSavedReadingSession = false
        }
        let nextLastReadSurah = Self.loadSavedLastReadSurah(engine: engine)
        if savedLastReadSurah != nextLastReadSurah { savedLastReadSurah = nextLastReadSurah }
        #if DEBUG
        let nextDevMenu = devMenuPref == "1"
        if showFloatingDevMenu != nextDevMenu { showFloatingDevMenu = nextDevMenu }
        #endif
        isHydrating = false
        refreshReciterChoiceFromEngine()

        if BayaanAppearanceController.shared.appearanceMode != hydratedAppearance {
            BayaanAppearanceController.shared.appearanceMode = hydratedAppearance
        }
        if engine.currentLanguage() != resolvedLang {
            engine.setLanguage(resolvedLang)
        }
    }

    // MARK: - Private Rust Write Helpers

    /// Prefers authoritative `snapshot.scrollDirection` from `app:settings:v1` once initialized,
    /// falling back to legacy `ui.mushafScrollDirection` only when `snapshot.updatedAtMs == 0`.
    static func resolveScrollDirection(
        snapshot: AppSettingsSnapshotModel,
        scrollDirectionPref: String?
    ) -> String {
        let raw: String
        if snapshot.updatedAtMs > 0 {
            raw = snapshot.scrollDirection
        } else if let pref = scrollDirectionPref, !pref.isEmpty {
            raw = pref
        } else {
            raw = snapshot.scrollDirection
        }
        return raw == "vertical" ? "vertical" : "horizontal"
    }

    /// Resolves the active `BayaanReadingTheme` consistently across both `init` and `refreshFromEngine()`:
    /// the active theme when it fits the effective Light/Dark target (including `.system` mode against
    /// `osIsDark`; `M8-R2-B1`), otherwise the theme saved for that target.
    static func resolveEffectiveReadingTheme(
        engine: any BayaanEngineProtocol,
        appearance: BayaanAppearanceSegment,
        activeThemePref: String?,
        lightThemeId: String,
        darkThemeId: String,
        systemIsDark: Bool
    ) -> BayaanReadingTheme {
        let wantDark: Bool
        switch appearance {
        case .light:
            wantDark = false
        case .dark:
            wantDark = true
        case .system:
            wantDark = systemIsDark
        }

        let activeTheme = activeThemePref.flatMap(BayaanReadingTheme.init(rawValue:))
        if let activeTheme, activeTheme.isDark == wantDark {
            return activeTheme
        }
        return savedReadingTheme(
            engine: engine,
            savedId: wantDark ? darkThemeId : lightThemeId,
            dark: wantDark,
            pairingWith: activeTheme?.rawValue ?? (wantDark ? lightThemeId : darkThemeId)
        )
    }

    /// The saved theme when it is a known theme of the wanted polarity, else the positional counterpart
    /// of `currentId`.
    static func savedReadingTheme(
        engine: any BayaanEngineProtocol,
        savedId: String?,
        dark: Bool,
        pairingWith currentId: String
    ) -> BayaanReadingTheme {
        if let saved = savedId.flatMap(BayaanReadingTheme.init(rawValue:)), saved.isDark == dark {
            return saved
        }
        let switched = engine.switchReadingThemeMode(currentId: currentId, targetMode: dark ? .dark : .light)
        return BayaanReadingTheme(rawValue: switched.id) ?? (dark ? .navy : .cream)
    }

    static func loadSavedLastReadSurah(engine: any BayaanEngineProtocol) -> SavedLastReadSurah? {
        let surahPref = unwrapJsonStringPreference(try? engine.getPreference(key: PrefKeys.lastReadSurahId))
        // The RN import copies `lastReadSurahId` to its native key but leaves the page under the RN one,
        // as a JSON number that may be written `293.0`.
        let pagePref = (try? engine.getPreference(key: PrefKeys.lastReadSurahPage))
            ?? (try? engine.getPreference(key: PrefKeys.migratedLastReadSurahPage))
        guard let surahId = surahPref.flatMap({ UInt16($0) }),
              (1...114).contains(surahId),
              let pageNumber = pagePref.flatMap({ Double($0) }),
              let page = UInt16(exactly: pageNumber)
        else { return nil }
        return SavedLastReadSurah(surahId: surahId, page: page)
    }

    /// Unwraps JSON-encoded scalar string preferences written by Rust migration (e.g. `"\"ar\""` -> `"ar"`),
    /// passing plain unquoted preference values through untouched.
    static func unwrapJsonStringPreference(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed.hasPrefix("\""), trimmed.hasSuffix("\""),
           let data = trimmed.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(String.self, from: data)
        {
            return decoded
        }
        return trimmed
    }

    static func parseTextWeight(_ wire: String) -> MushafTextWeight {
        switch wire.lowercased() {
        case "medium": return .medium
        case "bold": return .bold
        default: return .normal
        }
    }

    static func wireTextWeight(_ weight: MushafTextWeight) -> String {
        switch weight {
        case .normal: return "normal"
        case .medium: return "medium"
        case .bold: return "bold"
        }
    }

    func recordSelfWrite() {
        let now = DispatchTime.now().uptimeNanoseconds
        if now &- lastSelfWriteUptimeNs > 300_000_000 {
            pendingSelfEchoCount = 0
        }
        pendingSelfEchoCount &+= 1
        lastSelfWriteUptimeNs = now
    }

    private func consumeSelfEchoIfFresh() -> Bool {
        guard pendingSelfEchoCount > 0 else { return false }
        let elapsed = DispatchTime.now().uptimeNanoseconds &- lastSelfWriteUptimeNs
        if elapsed <= 300_000_000 {
            pendingSelfEchoCount -= 1
            return true
        }
        pendingSelfEchoCount = 0
        return false
    }

    func persist(_ patch: AppSettingsPatchModel) {
        recordSelfWrite()
        _ = try? engine.updateAppSettings(patch)
    }

    func persistPreference(key: String, value: String) {
        recordSelfWrite()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: key, value: value, updatedAtMs: nowMs)
    }

    /// The Allah-name colour to show when the highlight is turned on. The saved setting holds only
    /// `none` while it is off (`showAllahNameHighlight` and its colour are separate in RN).
    public var lastAllahNamePalette: AllahNameHighlightPalette? {
        AllahNameHighlightPalette(rawValue: allahHighlight.rawValue)
            ?? (try? engine.getPreference(key: PrefKeys.allahNamePalette))
                .flatMap(AllahNameHighlightPalette.init(rawValue:))
    }

    func rememberAllahNamePalette(_ style: AllahHighlightStyle) {
        guard style != .none else { return }
        let saved = try? engine.getPreference(key: PrefKeys.allahNamePalette)
        guard saved != style.rawValue else { return }
        // Not `persistPreference`: this also runs during a refresh, and a preference has no echo event to skip.
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: PrefKeys.allahNamePalette, value: style.rawValue, updatedAtMs: nowMs)
    }

    func persistMushafSession() {
        recordSelfWrite()
        let clampedPage = max(1, min(mushafScript.totalPages, lastReadPage))
        let state = MushafSessionStateModel(
            script: mushafScript,
            rewayah: rewayah,
            page: clampedPage,
            viewMode: readingMode == .verseByVerse ? "list" : "mushaf",
            // The first ayah of the saved surah: the widget snapshot reads the surah from here.
            lastVerseKey: lastReadSurahId.map { VerseKey(surah: $0, ayah: 1) },
            updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        try? engine.saveMushafSessionState(state)
    }
}
