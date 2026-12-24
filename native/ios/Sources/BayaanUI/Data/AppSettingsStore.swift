import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

// MARK: - SwiftUI Color Helpers over Canonical Rust Reading Themes & Accents

public extension Color {
    init(hexRGB: UInt32, opacity: Double = 1.0) {
        let r = Double((hexRGB >> 16) & 0xFF) / 255.0
        let g = Double((hexRGB >> 8) & 0xFF) / 255.0
        let b = Double(hexRGB & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

public extension ReadingThemeDefinition {
    var backgroundColor: Color { Color(argb: backgroundArgb) }
    var backgroundSecondaryColor: Color { Color(argb: backgroundSecondaryArgb) }
    var textColor: Color { Color(argb: textArgb) }
    var textSecondaryColor: Color { Color(argb: textSecondaryArgb) }
    var cardColor: Color { Color(argb: cardArgb) }
    var accentColor: Color { Color(argb: accentArgb) }
    var highlightTintColor: Color { Color(argb: highlightTintArgb) }
}

public extension BayaanReadingTheme {
    var themeMode: BayaanThemeMode {
        switch self {
        case .cream, .white, .sage, .rose, .cool: return .light
        case .parchment, .sand: return .parchment
        case .navy, .darkSepia, .oled, .darkSage, .charcoal, .indigo, .darkAmber: return .dark
        }
    }
}

public extension BayaanAccentColor {
    var color: Color { Color(hexRGB: hex) }
}

public extension LanguageConfigModel {
    var layoutDirection: LayoutDirection {
        isRTL ? .rightToLeft : .leftToRight
    }
}

// MARK: - Reciter Choice Selection Method (`app/(tabs)/(d.settings)/reciter-choice.tsx`)

public enum ReciterChoiceAction: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case browseAll
    case useDefault
    case randomReciter

    public var id: String { rawValue }
}

// MARK: - Rust UserDb-Backed AppSettingsStore (Zero UserDefaults)

/// Thin SwiftUI observable projection over Rust `UserDb` app settings, Mushaf session,
/// 14 canonical reading themes, and Rust `bayaan-i18n` localization helpers.
///
/// Zero `UserDefaults` domain persistence (ADR-002): every mutation writes directly to Rust
/// `BayaanEngineProtocol` (`updateAppSettings`, `saveMushafSessionState`, `setPreference`).
@MainActor
@Observable
public final class AppSettingsStore {
    public let engine: any BayaanEngineProtocol
    @ObservationIgnored private var isHydrating = false
    @ObservationIgnored private var isApplyingLanguagePreference = false
    @ObservationIgnored private var isSyncingSystemAppearance = false
    @ObservationIgnored private var injectedSystemIsDark: Bool?
    @ObservationIgnored private var appearanceObserverToken: UUID?
    @ObservationIgnored private var pendingSelfEchoCount: Int = 0
    @ObservationIgnored private var lastSelfWriteUptimeNs: UInt64 = 0
    /// Language this session keeps after its stored choice was handed to iOS Settings:
    /// `Locale.preferredLanguages` only reports the new `AppleLanguages` from the next launch.
    @ObservationIgnored private var sessionLanguage: LanguageCode?

    /// Canonical 14 reading themes (7 light + 7 dark) loaded from Rust.
    public private(set) var allReadingThemes: [ReadingThemeDefinition]

    /// All language configuration records loaded from Rust `bayaan-i18n`.
    public private(set) var supportedLanguageConfigs: [LanguageConfigModel]

    /// Fail-closed pre-hydration gate for analytics & Sentry (`AnalyticsService.ts:49-61`).
    public private(set) var hasHydratedAnalyticsConsent: Bool = false

    /// Tracks `@Bayaan:hasRated` persisted in Rust `UserDb` before opening App Store review.
    public private(set) var hasRatedApp: Bool = false

    /// Per-UI-language reading-aid toggles isolated in Rust `UserDb` (`readingAidsByLanguage.{en,ar}`).
    public private(set) var readingAids: ReadingAidsSettingsModel

    public var appearanceMode: BayaanAppearanceSegment {
        didSet {
            guard !isHydrating else { return }
            BayaanAppearanceController.shared.appearanceMode = appearanceMode
            persist(AppSettingsPatchModel(appearanceMode: appearanceMode.rawValue))
        }
    }

    public var readingTheme: BayaanReadingTheme {
        didSet {
            guard !isHydrating else { return }
            var patch = AppSettingsPatchModel()
            if readingTheme.isDark {
                patch.darkReadingThemeId = readingTheme.rawValue
            } else {
                patch.readingThemeId = readingTheme.rawValue
            }
            // If a caller directly assigns a theme whose polarity opposes the current OS
            // appearance while in `.system` mode (e.g., `-BayaanTheme dark-default` or programmatic
            // `store.readingTheme = .oled`), lock `appearanceMode` to that explicit polarity so
            // subsequent `refreshFromEngine()` / `.system` syncs preserve the requested theme.
            if !isSyncingSystemAppearance && appearanceMode == .system {
                let osIsDark = injectedSystemIsDark ?? BayaanAppearanceController.shared.currentSystemIsDark()
                if readingTheme.isDark != osIsDark {
                    let lockedMode: BayaanAppearanceSegment = readingTheme.isDark ? .dark : .light
                    isHydrating = true
                    appearanceMode = lockedMode
                    isHydrating = false
                    BayaanAppearanceController.shared.appearanceMode = lockedMode
                    patch.appearanceMode = lockedMode.rawValue
                }
            }
            persist(patch)
            persistPreference(key: PrefKeys.activeReadingThemeId, value: readingTheme.rawValue)
        }
    }

    public var darkReadingTheme: BayaanReadingTheme {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(darkReadingThemeId: darkReadingTheme.rawValue))
        }
    }

    public var accentColor: BayaanAccentColor {
        didSet {
            guard !isHydrating else { return }
            persistPreference(key: PrefKeys.accentColor, value: accentColor.rawValue)
        }
    }

    public var mushafScript: MushafScript {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(mushafScript: mushafScript))
            if hasSavedReadingSession {
                persistMushafSession()
            }
        }
    }

    public var rewayah: RewayahId {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(rewayah: rewayah))
            if hasSavedReadingSession {
                persistMushafSession()
            }
        }
    }

    public var language: LanguageCode {
        didSet {
            guard !isHydrating else { return }
            engine.setLanguage(language)
            persist(AppSettingsPatchModel(language: language))
            if !isApplyingLanguagePreference {
                languagePreference = language.rawValue
            }
            reloadReadingAidsForCurrentLanguage()
        }
    }

    /// Raw persisted language preference (`"system"` | `"en"` | `"ar"`) in Rust `UserDb`.
    public var languagePreference: String {
        didSet {
            guard !isHydrating else { return }
            sessionLanguage = nil
            persistPreference(key: PrefKeys.languagePreference, value: languagePreference)
        }
    }

    public var tajweedEnabled: Bool {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(tajweedEnabled: tajweedEnabled))
        }
    }

    public var rewayahDiffsEnabled: Bool {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(rewayahHighlightsEnabled: rewayahDiffsEnabled))
        }
    }

    public var allahHighlight: AllahHighlightStyle {
        didSet {
            rememberAllahNamePalette(allahHighlight == .none ? oldValue : allahHighlight)
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(setAllahNameHighlight: true, allahNameHighlightColor: allahHighlight))
        }
    }

    public var readingMode: MushafReadingMode {
        didSet {
            guard !isHydrating else { return }
            persistPreference(key: PrefKeys.readingMode, value: readingMode.rawValue)
            persist(AppSettingsPatchModel(viewMode: readingMode == .verseByVerse ? "list" : "mushaf"))
            if hasSavedReadingSession {
                persistMushafSession()
            }
        }
    }

    public var pageDesign: MushafPageDesign {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(pageDesign: pageDesign == .fullscreen ? "fullscreen" : "book"))
        }
    }

    public var scrollDirection: String {
        didSet {
            guard !isHydrating else { return }
            let normalized = scrollDirection == "vertical" ? "vertical" : "horizontal"
            persist(AppSettingsPatchModel(scrollDirection: normalized))
            persistPreference(key: PrefKeys.scrollDirection, value: normalized)
        }
    }

    public var arabicFontScale: Float {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(arabicFontScale: arabicFontScale))
        }
    }

    public var translationFontScale: Float {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(translationFontScale: translationFontScale))
        }
    }

    public var arabicTextWeight: MushafTextWeight {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(arabicTextWeight: Self.wireTextWeight(arabicTextWeight)))
        }
    }

    public var showThemes: Bool {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(showThemes: showThemes))
        }
    }

    public var lastScreenWasMushaf: Bool {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(lastScreenWasMushaf: lastScreenWasMushaf))
        }
    }

    public var keepScreenAwake: Bool {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(keepScreenAwake: keepScreenAwake))
        }
    }

    /// Fixed to `false` by default for 5-tab `origin/develop` parity (ADR-001).
    public var showHifzTab: Bool {
        didSet {
            guard !isHydrating, showHifzTab != oldValue else { return }
            persistPreference(key: PrefKeys.showHifzTab, value: showHifzTab ? "1" : "0")
        }
    }

    public var defaultReciterId: String {
        didSet {
            guard !isHydrating else { return }
            let resolved = defaultReciterId.isEmpty ? nil : defaultReciterId
            persist(AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: resolved))
            if let resolved {
                persistPreference(key: MushafReaderStore.reciterPrefKey, value: resolved)
            } else {
                _ = try? engine.deletePreference(key: MushafReaderStore.reciterPrefKey)
            }
        }
    }

    /// Matches `hooks/useSettings.ts` `askEveryTime` (default `true`).
    public var askEveryTime: Bool {
        didSet {
            guard !isHydrating else { return }
            persistPreference(key: PrefKeys.askEveryTime, value: askEveryTime ? "1" : "0")
        }
    }

    /// Matches `hooks/useSettings.ts` `defaultReciterSelection` (default `nil`).
    public var defaultReciterSelection: ReciterChoiceAction? {
        didSet {
            guard !isHydrating else { return }
            if let selection = defaultReciterSelection {
                persistPreference(key: PrefKeys.defaultReciterSelection, value: selection.rawValue)
            } else {
                _ = try? engine.deletePreference(key: PrefKeys.defaultReciterSelection)
            }
        }
    }

    public var playbackSpeed: Float {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(playbackSpeed: playbackSpeed))
        }
    }

    public var activeTranslationIds: [String] {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(activeTranslationIds: activeTranslationIds))
        }
    }

    public var activeTafseerIds: [Int] {
        didSet {
            guard !isHydrating else { return }
            let primary = activeTafseerIds.first.map(String.init)
            persist(AppSettingsPatchModel(setActiveTafseer: true, activeTafseerId: primary))
            if primary == nil {
                persistPreference(key: PrefKeys.activeTafseerCleared, value: "1")
            } else {
                _ = try? engine.deletePreference(key: PrefKeys.activeTafseerCleared)
            }
        }
    }

    public var wbwEnabled: Bool {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(showWbw: wbwEnabled))
            persistPreference(key: PrefKeys.wbwEnabled, value: wbwEnabled ? "1" : "0")
        }
    }

    public var recitationHideText: Bool {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(recitationHideText: recitationHideText))
        }
    }

    public var recitationCheckMistakes: Bool {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(recitationCheckMistakes: recitationCheckMistakes))
        }
    }

    public var recitationMistakeHaptics: Bool {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(recitationMistakeHaptics: recitationMistakeHaptics))
        }
    }

    public var hapticsEnabled: Bool {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(hapticsEnabled: hapticsEnabled))
        }
    }

    public var analyticsConsent: Bool {
        didSet {
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(analyticsConsent: analyticsConsent))
        }
    }

    /// True only once a persisted Mushaf reading session exists in Rust `UserDb`
    /// (`mushafSessionStore.getLastReadPage() != null` in `origin/develop` `ContinueReadingHero.tsx`).
    public private(set) var hasSavedReadingSession: Bool

    public var lastReadPage: UInt16 {
        didSet {
            guard !isHydrating else { return }
            hasSavedReadingSession = true
            persistMushafSession()
        }
    }

    private struct SavedLastReadSurah: Equatable {
        let surahId: UInt16
        let page: UInt16
    }

    private var savedLastReadSurah: SavedLastReadSurah?

    /// The surah the reader was on at `lastReadPage`, or `nil` when that page was saved without one
    /// (`mushafSessionStore.getLastReadSurahId`). Several surahs can start on one page, so the page
    /// alone cannot name it.
    public var lastReadSurahId: UInt16? {
        guard let saved = savedLastReadSurah, saved.page == lastReadPage else { return nil }
        return saved.surahId
    }

    /// Saves the last-read page with the surah the reader shows for it (`mushafSessionStore.setLastRead`).
    public func setLastRead(page: UInt16, surahId: UInt16) {
        let clampedPage = max(1, min(mushafScript.totalPages, page))
        if (1...114).contains(surahId) {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            try? engine.setPreference(key: PrefKeys.lastReadSurahId, value: String(surahId), updatedAtMs: nowMs)
            try? engine.setPreference(key: PrefKeys.lastReadSurahPage, value: String(clampedPage), updatedAtMs: nowMs)
            savedLastReadSurah = SavedLastReadSurah(surahId: surahId, page: clampedPage)
        }
        lastReadPage = clampedPage
    }

    #if DEBUG
    /// Strictly `__DEV__` / `DEBUG`-only toggle (`app/(tabs)/(d.settings)/index.tsx:223`).
    public var showFloatingDevMenu: Bool {
        didSet {
            guard !isHydrating else { return }
            persistPreference(key: PrefKeys.showFloatingDevMenu, value: showFloatingDevMenu ? "1" : "0")
        }
    }
    #endif

    /// Where iOS keeps the per-app language that its Settings screen edits; `nil` where the app owns it.
    public static var systemLanguageDefaults: UserDefaults? {
        #if os(iOS)
        return UserDefaults.standard
        #else
        return nil
        #endif
    }

    public init(
        engine: any BayaanEngineProtocol,
        deviceLocaleTags: [String] = Locale.preferredLanguages,
        initialSystemIsDark: Bool? = nil,
        languageDefaults: UserDefaults? = AppSettingsStore.systemLanguageDefaults
    ) {
        self.engine = engine
        let themes = engine.readingThemeDefinitions()
        self.allReadingThemes = themes
        self.supportedLanguageConfigs = engine.languageConfigs()

        let loadedSnapshot = try? engine.getAppSettings()
        let snapshot = loadedSnapshot ?? AppSettingsSnapshotModel()
        let session = try? engine.getMushafSessionState()
        let appearancePref = try? engine.getPreference(key: PrefKeys.appearanceMode)
        let activeThemePref = try? engine.getPreference(key: PrefKeys.activeReadingThemeId)
        let accentPref = try? engine.getPreference(key: PrefKeys.accentColor)
        let readingModePref = try? engine.getPreference(key: PrefKeys.readingMode)
        let scrollDirectionPref = try? engine.getPreference(key: PrefKeys.scrollDirection)
        let hifzTabPref = try? engine.getPreference(key: PrefKeys.showHifzTab)
        let askEveryTimePref = try? engine.getPreference(key: PrefKeys.askEveryTime)
        let defaultSelectionPref = try? engine.getPreference(key: PrefKeys.defaultReciterSelection)
        let langPref = Self.unwrapJsonStringPreference(try? engine.getPreference(key: PrefKeys.languagePreference))
        let hasRatedPref = Self.unwrapJsonStringPreference(try? engine.getPreference(key: PrefKeys.hasRated))
        let tafseerClearedPref = try? engine.getPreference(key: PrefKeys.activeTafseerCleared)
        #if DEBUG
        let devMenuPref = try? engine.getPreference(key: PrefKeys.showFloatingDevMenu)
        #endif

        // M8-B5: Always resolve `"system"` preference against `deviceLocaleTags` via Rust `bayaan-i18n`,
        // never clobbering Arabic on fresh install or mutating `"system"` into `"en"` after script seeding.
        let storedLanguagePref = langPref ?? "system"
        let resolvedLangPref = engine.resolveLanguagePreference(
            storedPreference: storedLanguagePref,
            deviceLocaleTags: deviceLocaleTags,
            shippedOnly: true
        )
        let effectiveLanguage = resolvedLangPref.resolvedLanguage
        let initialReadingAids = (try? engine.getReadingAidsForLanguage(effectiveLanguage))
            ?? engine.defaultReadingAidsForLanguage(effectiveLanguage)

        let shouldSeedOriginDevelopDefaultScript =
            snapshot.updatedAtMs == 0 && snapshot.mushafScript == .madani1421
        let resolvedInitialScript: MushafScript =
            shouldSeedOriginDevelopDefaultScript ? .madani1405 : snapshot.mushafScript

        let hydratedAppearance = BayaanAppearanceSegment(rawValue: snapshot.appearanceMode)
            ?? appearancePref.flatMap(BayaanAppearanceSegment.init(rawValue:))
            ?? .system
        self.injectedSystemIsDark = initialSystemIsDark
        let osIsDark = initialSystemIsDark ?? BayaanAppearanceController.shared.currentSystemIsDark()
        let resolvedInitialTheme = Self.resolveEffectiveReadingTheme(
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

        self.isHydrating = true
        self.readingAids = initialReadingAids
        self.appearanceMode = hydratedAppearance
        self.readingTheme = resolvedInitialTheme
        self.darkReadingTheme = BayaanReadingTheme(rawValue: snapshot.darkReadingThemeId) ?? .navy
        self.accentColor = BayaanAccentColor(rawValue: accentPref ?? "") ?? .blue
        self.mushafScript = resolvedInitialScript
        self.rewayah = snapshot.rewayah
        self.language = effectiveLanguage
        self.languagePreference = storedLanguagePref
        self.tajweedEnabled = snapshot.tajweedEnabled
        self.rewayahDiffsEnabled = snapshot.rewayahHighlightsEnabled
        self.allahHighlight = snapshot.allahNameHighlightColor
        self.readingMode = hydratedReadingMode
        self.pageDesign = snapshot.pageDesign == "fullscreen" ? .fullscreen : .book
        self.scrollDirection = Self.resolveScrollDirection(
            snapshot: snapshot,
            scrollDirectionPref: scrollDirectionPref
        )
        self.arabicFontScale = snapshot.arabicFontScale
        self.translationFontScale = snapshot.translationFontScale
        self.arabicTextWeight = Self.parseTextWeight(snapshot.arabicTextWeight)
        self.showThemes = snapshot.showThemes
        self.lastScreenWasMushaf = snapshot.lastScreenWasMushaf
        self.keepScreenAwake = snapshot.keepScreenAwake
        self.showHifzTab = hifzTabPref == "1"
        self.defaultReciterId = snapshot.defaultReciterId ?? BayaanAudioPlayer.defaultReciterId
        self.askEveryTime = askEveryTimePref.map { $0 != "0" } ?? true
        self.defaultReciterSelection = defaultSelectionPref.flatMap(ReciterChoiceAction.init(rawValue:))
        self.playbackSpeed = snapshot.playbackSpeed
        self.activeTranslationIds = snapshot.activeTranslationIds
        if let taf = snapshot.activeTafseerId, let tafInt = Int(taf) {
            self.activeTafseerIds = [tafInt]
        } else if tafseerClearedPref == "1" {
            self.activeTafseerIds = []
        } else {
            self.activeTafseerIds = [169]
        }
        self.wbwEnabled = snapshot.showWbw
        self.recitationHideText = snapshot.recitationHideText
        self.recitationCheckMistakes = snapshot.recitationCheckMistakes
        self.recitationMistakeHaptics = snapshot.recitationMistakeHaptics
        self.hapticsEnabled = snapshot.hapticsEnabled
        self.analyticsConsent = snapshot.analyticsConsent
        self.hasHydratedAnalyticsConsent = (loadedSnapshot != nil)
        self.hasRatedApp = (hasRatedPref == "true")
        self.hasSavedReadingSession = (session != nil)
        self.lastReadPage = session?.page ?? 1
        self.savedLastReadSurah = Self.loadSavedLastReadSurah(engine: engine)
        #if DEBUG
        self.showFloatingDevMenu = devMenuPref == "1"
        #endif
        self.isHydrating = false

        BayaanAppearanceController.shared.appearanceMode = hydratedAppearance
        self.appearanceObserverToken = BayaanAppearanceController.shared.registerSystemAppearanceObserver { [weak self] isDark in
            self?.syncReadingThemeForSystemAppearance(systemIsDark: isDark)
        }

        engine.setLanguage(effectiveLanguage)
        if let languageDefaults,
           resolvedLangPref.preferenceKind == .explicit,
           resolvedLangPref.explicitLanguage == effectiveLanguage
        {
            handLanguageToSystemSettings(effectiveLanguage, defaults: languageDefaults)
        }
        if shouldSeedOriginDevelopDefaultScript {
            persist(AppSettingsPatchModel(mushafScript: .madani1405))
        }
    }

    deinit {
        if let token = appearanceObserverToken {
            Task { @MainActor in
                BayaanAppearanceController.shared.unregisterSystemAppearanceObserver(token)
            }
        }
    }

    // MARK: - Rust-Backed Lookup Helpers (Replacing Deleted `BayaanLocalization`)

    public var currentThemeDefinition: ReadingThemeDefinition? {
        readingTheme.definition(in: allReadingThemes) ?? allReadingThemes.first
    }

    public var currentLanguageConfig: LanguageConfigModel {
        engine.languageConfig(for: language)
    }

    public var layoutDirection: LayoutDirection {
        currentLanguageConfig.layoutDirection
    }

    public var shippedLanguages: [LanguageCode] {
        engine.shippedIosLanguages()
    }

    public var activeTranslationId: String {
        activeTranslationIds.first ?? "saheeh"
    }

    public var activeTafseerId: String? {
        activeTafseerIds.first.map(String.init)
    }

    public func setActiveTranslation(id: String) {
        activeTranslationIds = [id]
    }

    public func setActiveTafseer(id: String?) {
        if let id, let numeric = Int(id) {
            activeTafseerIds = [numeric]
        } else {
            activeTafseerIds = []
        }
    }

    /// Updates the reading-aid toggles isolated to the currently active UI language (`en` vs `ar`).
    @discardableResult
    public func updateReadingAids(_ patch: ReadingAidsPatchModel) -> ReadingAidsSettingsModel {
        recordSelfWrite()
        if let updated = try? engine.updateReadingAidsForLanguage(language, patch: patch) {
            readingAids = updated
            return updated
        }
        let fallback = ReadingAidsSettingsModel(
            showTranslation: patch.showTranslation ?? readingAids.showTranslation,
            showTransliteration: patch.showTransliteration ?? readingAids.showTransliteration,
            wbwShowTranslation: patch.wbwShowTranslation ?? readingAids.wbwShowTranslation,
            wbwShowTransliteration: patch.wbwShowTransliteration ?? readingAids.wbwShowTransliteration
        )
        readingAids = fallback
        return fallback
    }

    public func reloadReadingAidsForCurrentLanguage() {
        readingAids = (try? engine.getReadingAidsForLanguage(language))
            ?? engine.defaultReadingAidsForLanguage(language)
    }

    /// Synchronizes `readingTheme` with live OS Light/Dark transitions whenever `appearanceMode == .system`.
    @discardableResult
    public func syncReadingThemeForSystemAppearance(systemIsDark: Bool) -> BayaanReadingTheme {
        if injectedSystemIsDark != nil {
            injectedSystemIsDark = systemIsDark
        }
        guard appearanceMode == .system else { return readingTheme }
        guard readingTheme.isDark != systemIsDark else { return readingTheme }
        isSyncingSystemAppearance = true
        defer { isSyncingSystemAppearance = false }
        readingTheme = rememberedReadingTheme(dark: systemIsDark)
        return readingTheme
    }

    /// Applies Light / Dark / System mode and shows the Reading Theme saved for it. Light and dark
    /// themes are separate choices (`components/settings/ThemePicker.tsx` only calls `setThemeMode`).
    @discardableResult
    public func setAppearanceMode(
        _ mode: BayaanAppearanceSegment,
        systemIsDark: Bool
    ) -> BayaanReadingTheme {
        if mode == .system && injectedSystemIsDark != nil {
            injectedSystemIsDark = systemIsDark
        }
        appearanceMode = mode
        let wantDark: Bool
        switch mode {
        case .light:
            wantDark = false
        case .dark:
            wantDark = true
        case .system:
            wantDark = systemIsDark
        }
        if readingTheme.isDark != wantDark {
            isSyncingSystemAppearance = true
            defer { isSyncingSystemAppearance = false }
            readingTheme = rememberedReadingTheme(dark: wantDark)
        }
        return readingTheme
    }

    /// Reads the saved ids from Rust because the Mushaf reader also writes them directly.
    private func rememberedReadingTheme(dark: Bool) -> BayaanReadingTheme {
        let snapshot = try? engine.getAppSettings()
        return Self.savedReadingTheme(
            engine: engine,
            savedId: dark ? snapshot?.darkReadingThemeId : snapshot?.readingThemeId,
            dark: dark,
            pairingWith: readingTheme.rawValue
        )
    }

    /// Resolves and applies `"system"`, `"en"`, or `"ar"` immediately through Rust `bayaan-i18n`.
    @discardableResult
    public func applyLanguagePreference(
        _ preference: String,
        deviceLocaleTags: [String] = Locale.preferredLanguages
    ) -> ResolvedLanguagePreferenceModel {
        let resolved = engine.resolveLanguagePreference(
            storedPreference: preference,
            deviceLocaleTags: deviceLocaleTags,
            shippedOnly: true
        )
        isApplyingLanguagePreference = true
        defer { isApplyingLanguagePreference = false }
        languagePreference = preference
        if language != resolved.resolvedLanguage {
            language = resolved.resolvedLanguage
        } else {
            engine.setLanguage(resolved.resolvedLanguage)
            reloadReadingAidsForCurrentLanguage()
        }
        return resolved
    }

    /// Port of `i18n/language.ts` `migratePreferenceToSystemSettings`: iOS owns the app language, so a
    /// language picked inside an older app version moves to the per-app setting once. Otherwise the
    /// stored choice would override iOS Settings forever.
    private func handLanguageToSystemSettings(_ picked: LanguageCode, defaults: UserDefaults) {
        defaults.set([picked.rawValue], forKey: "AppleLanguages")
        languagePreference = "system"
        sessionLanguage = picked
    }

    /// Marks `@Bayaan:hasRated = "true"` in Rust `UserDb` BEFORE opening the App Store review URL.
    public func markAsRated() {
        hasRatedApp = true
        persistPreference(key: PrefKeys.hasRated, value: "true")
    }

    /// Evaluates PostHog + Sentry consent status via Rust fail-closed policy engine.
    public func analyticsPolicyStatus(
        buildAnalyticsEnabled: Bool = true,
        posthogAttached: Bool = false
    ) -> AnalyticsPolicyStatusModel {
        engine.settingsEvaluateAnalyticsPolicy(
            buildAnalyticsEnabled: buildAnalyticsEnabled,
            hasHydrated: hasHydratedAnalyticsConsent,
            userAnalyticsEnabled: analyticsConsent,
            posthogAttached: posthogAttached
        )
    }

    /// Evaluates analytics app lifecycle transitions (`active` / `inactive` / `background`) via Rust.
    public func analyticsLifecycleStep(
        wasBackgrounded: Bool,
        nextState: AppLifecycleStateKind
    ) -> AnalyticsLifecycleStepModel {
        engine.settingsAnalyticsLifecycleTransition(
            wasBackgrounded: wasBackgrounded,
            nextState: nextState
        )
    }

    public func themeDefinition(for theme: BayaanReadingTheme) -> ReadingThemeDefinition? {
        theme.definition(in: allReadingThemes)
    }

    public func translate(_ key: String) -> String {
        engine.translate(key)
    }

    public func translateWith(_ key: String, params: [TranslationParam]) -> String {
        engine.translateWith(key: key, params: params)
    }

    public func translateLocalized(
        _ key: String,
        localizeDigits: Bool = true,
        fallback: String? = nil
    ) -> String {
        let value = engine.translateLocalized(key, localizeDigits: localizeDigits)
        if let fallback, value.isEmpty || value == key {
            return fallback
        }
        return value
    }

    public func translateWithLocalized(
        _ key: String,
        params: [TranslationParam],
        localizeDigits: Bool = true,
        fallback: String? = nil
    ) -> String {
        let value = engine.translateWithLocalized(
            key: key,
            params: params,
            localizeDigits: localizeDigits
        )
        if let fallback, value.isEmpty || value == key {
            return fallback
        }
        return value
    }

    public func latinTracking(_ value: CGFloat) -> CGFloat {
        CGFloat(engine.latinLetterSpacing(language: language, value: Float(value)))
    }

    public func localizeDigits(_ text: String) -> String {
        engine.localizeDigits(language: language, text: text)
    }

    public func formatNumber(_ value: Int64) -> String {
        engine.formatNumber(value)
    }

    public func formatStorageBytes(_ bytes: UInt64) -> String {
        let formatted = engine.formatStorageBytes(bytes: bytes, language: language)
        let translated = engine.translateWithLocalized(
            key: formatted.unitI18nKey,
            params: [TranslationParam(key: "value", value: formatted.value)],
            localizeDigits: true
        )
        if translated.isEmpty || translated == formatted.unitI18nKey {
            let suffix: String
            switch formatted.unit {
            case .bytes: suffix = "Bytes"
            case .kb: suffix = "KB"
            case .mb: suffix = "MB"
            case .gb: suffix = "GB"
            }
            return localizeDigits("\(formatted.value) \(suffix)")
        }
        return translated
    }

    public func applyRecommendedContent(for language: LanguageCode) {
        guard let rec = try? engine.recommendedContent(for: language) else { return }
        if !rec.defaultActiveTranslations.isEmpty {
            activeTranslationIds = rec.defaultActiveTranslations
        } else if let tr = rec.translationId {
            activeTranslationIds = [tr]
        } else if !rec.needsTranslation {
            activeTranslationIds = []
        }
        if let tafStr = rec.defaultActiveTafseer ?? rec.tafseerId, let tafInt = Int(tafStr) {
            activeTafseerIds = [tafInt]
        }
    }

    public func whatsNewShouldShow(currentVersion: String) -> Bool {
        (try? engine.whatsNewShouldShow(currentVersion: currentVersion)) ?? false
    }

    public func evaluateWhatsNewLaunch(currentVersion: String) -> WhatsNewLaunchDecisionModel {
        (try? engine.settingsEvaluateWhatsNewForCurrentUser(currentVersion: currentVersion)) ?? .doNotShow
    }

    public func whatsNewMarkSeen(version: String) {
        try? engine.whatsNewMarkSeen(version: version)
    }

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
    private static func resolveScrollDirection(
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
    private static func resolveEffectiveReadingTheme(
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
    private static func savedReadingTheme(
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

    private static func loadSavedLastReadSurah(engine: any BayaanEngineProtocol) -> SavedLastReadSurah? {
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
    private static func unwrapJsonStringPreference(_ raw: String?) -> String? {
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

    private static func parseTextWeight(_ wire: String) -> MushafTextWeight {
        switch wire.lowercased() {
        case "medium": return .medium
        case "bold": return .bold
        default: return .normal
        }
    }

    private static func wireTextWeight(_ weight: MushafTextWeight) -> String {
        switch weight {
        case .normal: return "normal"
        case .medium: return "medium"
        case .bold: return "bold"
        }
    }

    private func recordSelfWrite() {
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

    private func persist(_ patch: AppSettingsPatchModel) {
        recordSelfWrite()
        _ = try? engine.updateAppSettings(patch)
    }

    private func persistPreference(key: String, value: String) {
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

    private func rememberAllahNamePalette(_ style: AllahHighlightStyle) {
        guard style != .none else { return }
        let saved = try? engine.getPreference(key: PrefKeys.allahNamePalette)
        guard saved != style.rawValue else { return }
        // Not `persistPreference`: this also runs during a refresh, and a preference has no echo event to skip.
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: PrefKeys.allahNamePalette, value: style.rawValue, updatedAtMs: nowMs)
    }

    private func persistMushafSession() {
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

    private enum PrefKeys {
        static let appearanceMode = "ui.themeAppearanceMode"
        static let activeReadingThemeId = "ui.activeReadingThemeId"
        static let accentColor = "ui.accentColor"
        static let allahNamePalette = "ui.allahNamePalette"
        static let readingMode = "ui.mushafReadingMode"
        static let scrollDirection = "ui.mushafScrollDirection"
        static let wbwEnabled = "ui.wbwEnabled"
        static let showHifzTab = "ui.showHifzTab"
        static let askEveryTime = "settings.askEveryTime"
        static let defaultReciterSelection = "settings.defaultReciterSelection"
        static let languagePreference = "i18n.language_preference"
        static let hasRated = "@Bayaan:hasRated"
        static let lastReadSurahId = "lastReadSurahId"
        static let lastReadSurahPage = "lastReadSurahPage"
        static let migratedLastReadSurahPage = "mushaf_session.lastReadSurahPage"
        static let activeTafseerCleared = "settings.activeTafseerCleared"
        #if DEBUG
        static let showFloatingDevMenu = "dev.showFloatingDevMenu"
        #endif
    }
}
