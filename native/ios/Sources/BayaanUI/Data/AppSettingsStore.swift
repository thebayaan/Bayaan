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
public final class AppSettingsStore: Identifiable {
    public let engine: any BayaanEngineProtocol
    @ObservationIgnored var isHydrating = false
    @ObservationIgnored var isApplyingLanguagePreference = false
    @ObservationIgnored var isSyncingSystemAppearance = false
    @ObservationIgnored var injectedSystemIsDark: Bool?
    @ObservationIgnored private var appearanceObserverToken: UUID?
    @ObservationIgnored var pendingSelfEchoCount: Int = 0
    @ObservationIgnored var lastSelfWriteUptimeNs: UInt64 = 0
    /// Language this session keeps after its stored choice was handed to iOS Settings:
    /// `Locale.preferredLanguages` only reports the new `AppleLanguages` from the next launch.
    @ObservationIgnored var sessionLanguage: LanguageCode?

    /// Canonical 14 reading themes (7 light + 7 dark) loaded from Rust.
    public internal(set) var allReadingThemes: [ReadingThemeDefinition]

    /// All language configuration records loaded from Rust `bayaan-i18n`.
    public internal(set) var supportedLanguageConfigs: [LanguageConfigModel]

    /// Fail-closed pre-hydration gate for analytics & Sentry (`AnalyticsService.ts:49-61`).
    public internal(set) var hasHydratedAnalyticsConsent: Bool = false

    /// Tracks `@Bayaan:hasRated` persisted in Rust `UserDb` before opening App Store review.
    public internal(set) var hasRatedApp: Bool = false

    /// Per-UI-language reading-aid toggles isolated in Rust `UserDb` (`readingAidsByLanguage.{en,ar}`).
    public internal(set) var readingAids: ReadingAidsSettingsModel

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

    /// Steps 1 to 10 of the two text sizes. The reader's store saves them.
    var translationFontSizeLevel = 3
    var transliterationFontSizeLevel = 3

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
            #if os(iOS)
            TempTapWatch.note("consent is now \(analyticsConsent), hydrating=\(isHydrating)")
            #endif
            guard !isHydrating else { return }
            persist(AppSettingsPatchModel(analyticsConsent: analyticsConsent))
        }
    }

    /// True only once a persisted Mushaf reading session exists in Rust `UserDb`
    /// (`mushafSessionStore.getLastReadPage() != null` in `origin/develop` `ContinueReadingHero.tsx`).
    public internal(set) var hasSavedReadingSession: Bool

    public var lastReadPage: UInt16 {
        didSet {
            guard !isHydrating else { return }
            hasSavedReadingSession = true
            persistMushafSession()
        }
    }

    struct SavedLastReadSurah: Equatable {
        let surahId: UInt16
        let page: UInt16
    }

    var savedLastReadSurah: SavedLastReadSurah?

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
        self.translationFontSizeLevel = MushafReaderStore.savedTranslationLevel(
            engine: engine, scale: snapshot.translationFontScale
        ) ?? 3
        self.transliterationFontSizeLevel = MushafReaderStore.savedLevel(
            engine: engine, key: MushafReaderStore.transliterationFontSizePrefKey
        ) ?? 3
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

    enum PrefKeys {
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
