import BayaanCoreModels
import Foundation

extension MushafReaderStore {
    /// Synchronously refreshes lightweight persisted settings (scroll direction, appearance,
    /// font sizes, keepScreenAwake) without re-fetching heavy catalogs.
    public func syncPersistedSettingsFromEngine() {
        hydrateSettingsSnapshotFromEngine(tajweedOverride: nil, readingModeOverride: nil)
    }

    func hydrateSettingsSnapshotFromEngine(
        tajweedOverride: Bool?,
        readingModeOverride: MushafReadingMode?
    ) {
        self.isHydratingSettings = true
        defer { self.isHydratingSettings = false }

        if let savedSettings = try? engine.getAppSettings() {
            let readingModePref = (try? engine.getPreference(key: "ui.mushafReadingMode"))
                .flatMap(MushafReadingMode.init(rawValue:))
            if savedSettings.viewMode == "list" {
                self.readingMode = .verseByVerse
            } else if let prefMode = readingModePref, prefMode != .verseByVerse {
                self.readingMode = prefMode
            } else {
                self.readingMode = .classicPage
            }
            self.pageDesign = savedSettings.pageDesign == "fullscreen" ? .fullscreen : .book
            let rawScroll = savedSettings.scrollDirection.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if rawScroll == "vertical" || rawScroll == "horizontal" {
                self.scrollDirection = rawScroll
            } else if let prefScroll = (try? engine.getPreference(key: Self.scrollDirectionPrefKey))?.lowercased(),
                      prefScroll == "vertical" || prefScroll == "horizontal" {
                self.scrollDirection = prefScroll
            } else {
                self.scrollDirection = "horizontal"
            }
            if let savedAppearance = BayaanAppearanceSegment(rawValue: savedSettings.appearanceMode) {
                self.appearanceMode = savedAppearance
            } else if let prefAppearance = (try? engine.getPreference(key: Self.appearanceModePrefKey))
                .flatMap(BayaanAppearanceSegment.init(rawValue:)) {
                self.appearanceMode = prefAppearance
            }
            switch savedSettings.arabicTextWeight.lowercased() {
            case "bold": self.arabicTextWeight = .bold
            case "medium": self.arabicTextWeight = .medium
            default: self.arabicTextWeight = .normal
            }
            self.showThemes = savedSettings.showThemes
            self.wbwInlineEnabled = savedSettings.showWbw
            self.fontScale = min(max(0.75, savedSettings.arabicFontScale), 1.8)
            if let level = Self.savedTranslationLevel(engine: engine, scale: savedSettings.translationFontScale) {
                self.translationFontSizeLevel = level
            }
            if let level = Self.savedLevel(engine: engine, key: Self.transliterationFontSizePrefKey) {
                self.transliterationFontSizeLevel = level
            }
            self.tajweedEnabled = savedSettings.tajweedEnabled
            self.showRewayahDiffs = savedSettings.rewayahHighlightsEnabled
            self.allahNameHighlightEnabled = savedSettings.allahNameHighlightColor != .none
            if let palette = AllahNameHighlightPalette(rawValue: savedSettings.chosenAllahNameHighlightColor.rawValue) {
                self.allahNamePalette = palette
            }
            if !savedSettings.activeTranslationIds.isEmpty {
                self.selectedTranslationIds = savedSettings.activeTranslationIds
            }
            self.keepScreenOn = savedSettings.keepScreenAwake
            self.recitationHideText = savedSettings.recitationHideText
            self.recitationCheckMistakes = savedSettings.recitationCheckMistakes
            self.recitationMistakeHaptics = savedSettings.recitationMistakeHaptics
        } else {
            if let prefScroll = (try? engine.getPreference(key: Self.scrollDirectionPrefKey))?.lowercased(),
               prefScroll == "vertical" || prefScroll == "horizontal" {
                self.scrollDirection = prefScroll
            }
            if let prefAppearance = (try? engine.getPreference(key: Self.appearanceModePrefKey))
                .flatMap(BayaanAppearanceSegment.init(rawValue:)) {
                self.appearanceMode = prefAppearance
            }
            if let level = Self.savedTranslationLevel(engine: engine, scale: 0) {
                self.translationFontSizeLevel = level
            }
            if let level = Self.savedLevel(engine: engine, key: Self.transliterationFontSizePrefKey) {
                self.transliterationFontSizeLevel = level
            }
        }
        self.savedPlaybackRate = MushafReaderPlaybackRules.savedRate(
            preference: (try? engine.getPreference(key: Self.playbackRatePrefKey)) ?? nil,
            migratedStore: (try? engine.getPreference(key: "mushaf-player-store")) ?? nil
        )
        if let tajweedOverride {
            self.tajweedEnabled = tajweedOverride
        }
        if let readingModeOverride {
            self.readingMode = readingModeOverride
        }
        let activeLang = engine.currentLanguage()
        let savedAids = (try? engine.getReadingAidsForLanguage(activeLang))
            ?? engine.defaultReadingAidsForLanguage(activeLang)
        self.showTranslationsInVerseMode = savedAids.showTranslation
        self.showTransliterationInVerseMode = savedAids.showTransliteration
        self.wbwShowTranslation = savedAids.wbwShowTranslation
        self.wbwShowTransliteration = savedAids.wbwShowTransliteration
    }

    /// The saved step of a text size, 1 to 10.
    static func savedLevel(engine: any BayaanEngineProtocol, key: String) -> Int? {
        (try? engine.getPreference(key: key)).flatMap { Int($0) }.map { max(1, min(10, $0)) }
    }

    /// Imported settings can hold the size of the translation as a scale only.
    static func savedTranslationLevel(engine: any BayaanEngineProtocol, scale: Float) -> Int? {
        savedLevel(engine: engine, key: translationFontSizePrefKey)
            ?? (scale > 0 ? displayLevel(forTranslationFontScale: scale) : nil)
    }

    /// Applies an initial settings snapshot without firing SQLite persistence side effects (`[R3-B1]`).
    public func applyInitialSettingsSnapshot(_ apply: (MushafReaderStore) -> Void) {
        isHydratingSettings = true
        defer { isHydratingSettings = false }
        apply(self)
    }

    // MARK: - Modes, Renderers, Rewayah Gating & Settings

    /// Reloads per-language reading-aid toggles (`readingAidsByLanguage.{en,ar}`) from Rust `UserDb`.
    public func reloadReadingAidsForCurrentLanguage() {
        let lang = language
        let aids = (try? engine.getReadingAidsForLanguage(lang))
            ?? engine.defaultReadingAidsForLanguage(lang)
        isHydratingSettings = true
        showTranslationsInVerseMode = aids.showTranslation
        showTransliterationInVerseMode = aids.showTransliteration
        wbwShowTranslation = aids.wbwShowTranslation
        wbwShowTransliteration = aids.wbwShowTransliteration
        isHydratingSettings = false
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        }
    }

    public func setReadingMode(_ mode: MushafReadingMode) {
        guard readingMode != mode else { return }
        readingMode = mode
        loadWindowAround(currentPage)
        if mode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        } else {
            readingListCanceller?.cancel()
            readingListTask?.cancel()
        }
    }

    public func cycleReadingMode() {
        switch readingMode {
        case .classicPage: setReadingMode(.dualSpread)
        case .dualSpread: setReadingMode(.verseByVerse)
        case .verseByVerse: setReadingMode(.classicPage)
        }
    }

    public func setReadingTheme(_ themeId: ReadingThemeId) {
        let darkChanged = readingThemeId.isDark != themeId.isDark
        readingThemeId = themeId
        var patch = AppSettingsPatchModel()
        if themeId.isDark {
            patch.darkReadingThemeId = themeId.rawValue
        } else {
            patch.readingThemeId = themeId.rawValue
        }
        _ = try? engine.updateAppSettings(patch)
        _ = try? engine.setPreference(
            key: "ui.activeReadingThemeId",
            value: themeId.rawValue,
            updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        if darkChanged {
            pageTajweedSpans.removeAll()
            pageAllahNameSpans.removeAll()
            loadWindowAround(currentPage)
            if readingMode == .verseByVerse {
                refreshVerseByVerseItems(for: currentPage)
            }
        }
    }

    public func setTajweedEnabled(_ enabled: Bool) {
        guard tajweedEnabled != enabled else { return }
        tajweedEnabled = enabled
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(tajweedEnabled: enabled))
        pageTajweedSpans.removeAll()
        loadWindowAround(currentPage)
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        }
    }

    public func setShowRewayahDiffs(_ enabled: Bool) {
        guard showRewayahDiffs != enabled else { return }
        showRewayahDiffs = enabled
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(rewayahHighlightsEnabled: enabled))
        pageRewayahDiffs.removeAll()
        loadWindowAround(currentPage)
    }

    public func setShowThemes(_ enabled: Bool) {
        guard showThemes != enabled else { return }
        showThemes = enabled
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(showThemes: enabled))
        pageThemeZebraVerseKeys.removeAll()
        if enabled {
            loadWindowAround(currentPage)
            if readingMode == .verseByVerse {
                refreshVerseByVerseItems(for: currentPage)
            }
        }
    }

    public func setAllahNameHighlight(enabled: Bool, palette: AllahNameHighlightPalette? = nil) {
        allahNameHighlightEnabled = enabled
        if let palette { allahNamePalette = palette }
        let highlightStyle: AllahHighlightStyle = enabled
            ? (AllahHighlightStyle(rawValue: allahNamePalette.rawValue) ?? .gold)
            : .none
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(setAllahNameHighlight: true, allahNameHighlightColor: highlightStyle)
        )
        pageAllahNameSpans.removeAll()
        pageAllahNameWordKeys.removeAll()
        loadWindowAround(currentPage)
    }

    public func toggleRecitationHideText() {
        recitationHideText.toggle()
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(recitationHideText: recitationHideText)
        )
    }

    public func openWhichAyah() {
        showWhichAyahSheet = true
    }

    public func openRecitationSummary(initialTab: RecitationSummarySheetView.SectionTab = .currentTake) {
        recitationSummaryInitialTab = initialTab
        showRecitationSummarySheet = true
    }

    public func openPracticeTarget(_ target: PracticeTargetModel) {
        activePracticeTarget = target
    }

    public func setWbwInlineEnabled(_ enabled: Bool) {
        wbwInlineEnabled = enabled
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(showWbw: enabled))
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        }
    }

    public func setFontScale(_ scale: Float) {
        let clamped = min(max(0.75, scale), 1.8)
        guard abs(fontScale - clamped) > 0.005 else { return }
        fontScale = clamped
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(arabicFontScale: clamped))
    }

    public func setScrollDirection(_ direction: String) {
        let normalized = direction.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "vertical"
            ? "vertical"
            : "horizontal"
        if scrollDirection != normalized {
            scrollDirection = normalized
            loadWindowAround(currentPage)
        }
        guard !isHydratingSettings else { return }
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(scrollDirection: normalized)
        )
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(
            key: Self.scrollDirectionPrefKey,
            value: normalized,
            updatedAtMs: nowMs
        )
    }

    public func setAppearanceMode(_ mode: BayaanAppearanceSegment) {
        if appearanceMode != mode {
            appearanceMode = mode
        }
        guard !isHydratingSettings else { return }
        BayaanAppearanceController.shared.appearanceMode = mode
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(appearanceMode: mode.rawValue)
        )
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(
            key: Self.appearanceModePrefKey,
            value: mode.rawValue,
            updatedAtMs: nowMs
        )
    }

    public func setTranslationFontSizeLevel(_ level: Int) {
        let clamped = max(1, min(10, level))
        if translationFontSizeLevel != clamped {
            translationFontSizeLevel = clamped
        }
        guard !isHydratingSettings else { return }
        let scale = Float(Self.actualFontSize(forDisplayLevel: clamped)) / 18.0
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(translationFontScale: scale)
        )
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(
            key: Self.translationFontSizePrefKey,
            value: String(clamped),
            updatedAtMs: nowMs
        )
    }

    public func setTransliterationFontSizeLevel(_ level: Int) {
        let clamped = max(1, min(10, level))
        if transliterationFontSizeLevel != clamped {
            transliterationFontSizeLevel = clamped
        }
        guard !isHydratingSettings else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(
            key: Self.transliterationFontSizePrefKey,
            value: String(clamped),
            updatedAtMs: nowMs
        )
        // Rust announces a change of the settings, but not of a preference like this one. Saving the settings as
        // they are lets an open settings page read it.
        _ = try? engine.updateAppSettings(AppSettingsPatchModel())
    }

    /// Queries Rust for Hafs Tajweed spans for a preview string (zero Swift rule parsing).
    public func rustSampleTajweedSpans(text: String, verseKey: VerseKey = VerseKey(surah: 1, ayah: 1), darkMode: Bool) -> [LineTajweedSpanModel] {
        guard effectiveTajweedEnabled else { return [] }
        return dataSource?.getVerseTajweedSpans(verseKey: verseKey, text: text, darkMode: darkMode) ?? []
    }

    /// Queries Rust for Allah/Rabb spans on page 1 line 2 (`1:1` Bismillah) for Settings live preview.
    public func rustSampleAllahSpans(darkMode: Bool) -> [AllahNameSpanModel] {
        guard allahNameHighlightEnabled else { return [] }
        let lines = pageAllahNameSpans[1]
            ?? dataSource?.getPageAllahNameSpans(
                script: script,
                rewayah: .hafs,
                page: 1,
                colorKey: allahNamePalette.rawValue,
                darkMode: darkMode
            )
            ?? []
        return lines.first(where: { $0.lineNumber == 2 })?.spans ?? lines.first?.spans ?? []
    }

    public func toggleTranslationEdition(_ editionId: String) {
        if let idx = selectedTranslationIds.firstIndex(of: editionId) {
            if selectedTranslationIds.count > 1 {
                selectedTranslationIds.remove(at: idx)
            }
        } else {
            selectedTranslationIds.append(editionId)
        }
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(activeTranslationIds: selectedTranslationIds)
        )
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        }
    }

    public func reorderTranslationEdition(fromIndex: Int, toIndex: Int) {
        guard selectedTranslationIds.indices.contains(fromIndex),
              selectedTranslationIds.indices.contains(toIndex),
              fromIndex != toIndex else { return }
        let moved = selectedTranslationIds.remove(at: fromIndex)
        selectedTranslationIds.insert(moved, at: toIndex)
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(activeTranslationIds: selectedTranslationIds)
        )
        if readingMode == .verseByVerse {
            refreshVerseByVerseItems(for: currentPage)
        }
    }
}
