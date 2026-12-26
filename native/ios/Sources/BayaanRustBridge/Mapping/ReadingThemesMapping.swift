import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.ReadingThemeDef {
    func toCoreModel() -> BayaanCoreModels.ReadingThemeDefinition {
        BayaanCoreModels.ReadingThemeDefinition(
            id: id,
            name: name,
            nameKey: nameKey,
            mode: mode == .dark ? .dark : .light,
            isDark: isDark,
            pairedThemeId: pairedThemeId,
            backgroundHex: backgroundHex,
            backgroundSecondaryHex: backgroundSecondaryHex,
            textHex: textHex,
            textSecondaryHex: textSecondaryHex,
            cardHex: cardHex,
            accentHex: accentHex,
            highlightTintHex: highlightTintHex,
            bookmarkTintHex: bookmarkTintHex,
            backgroundArgb: backgroundArgb,
            backgroundSecondaryArgb: backgroundSecondaryArgb,
            textArgb: textArgb,
            textSecondaryArgb: textSecondaryArgb,
            cardArgb: cardArgb,
            accentArgb: accentArgb,
            highlightTintArgb: highlightTintArgb
        )
    }
}

extension BayaanCoreModels.AllahHighlightStyle {
    func toFfi() -> BayaanFFI.AllahNameHighlightColor? {
        switch self {
        case .none: return nil
        case .gold: return .gold
        case .emerald: return .emerald
        case .blue: return .blue
        case .rose: return .rose
        }
    }
}

extension BayaanFFI.AllahNameHighlightColor {
    func toCoreModel() -> BayaanCoreModels.AllahHighlightStyle {
        switch self {
        case .gold: return .gold
        case .emerald: return .emerald
        case .blue: return .blue
        case .rose: return .rose
        }
    }
}

extension BayaanFFI.FfiAppSettingsSnapshot {
    func toCoreModel(
        chosenAllahHighlight: BayaanCoreModels.AllahHighlightStyle
    ) -> BayaanCoreModels.AppSettingsSnapshotModel {
        BayaanCoreModels.AppSettingsSnapshotModel(
            language: language.toCoreModel(),
            readingThemeId: readingThemeId,
            darkReadingThemeId: darkReadingThemeId,
            mushafScript: mushafScript.toCoreModel(),
            rewayah: rewayah.toCoreModel(),
            tajweedEnabled: tajweedEnabled,
            rewayahHighlightsEnabled: rewayahHighlightsEnabled,
            allahNameHighlightColor: allahNameHighlightColor?.toCoreModel() ?? .none,
            chosenAllahNameHighlightColor: chosenAllahHighlight,
            keepScreenAwake: keepScreenAwake,
            arabicFontScale: arabicFontScale,
            translationFontScale: translationFontScale,
            activeTranslationIds: activeTranslationIds,
            activeTafseerId: activeTafseerId,
            defaultReciterId: defaultReciterId,
            defaultRewayatId: defaultRewayatId,
            playbackSpeed: playbackSpeed,
            recitationHideText: recitationHideText,
            recitationCheckMistakes: recitationCheckMistakes,
            recitationMistakeHaptics: recitationMistakeHaptics,
            hapticsEnabled: hapticsEnabled,
            analyticsConsent: analyticsConsent,
            updatedAtMs: updatedAtMs,
            appearanceMode: appearanceMode,
            pageDesign: pageDesign,
            arabicTextWeight: arabicTextWeight,
            showThemes: showThemes,
            showWbw: showWbw,
            viewMode: viewMode,
            scrollDirection: scrollDirection,
            lastScreenWasMushaf: lastScreenWasMushaf
        )
    }
}
