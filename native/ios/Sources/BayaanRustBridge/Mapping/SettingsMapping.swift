import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanCoreModels.AppSettingsPatchModel {
    func toFfi() -> BayaanFFI.FfiAppSettingsPatch {
        BayaanFFI.FfiAppSettingsPatch(
            language: language?.toFfi(),
            readingThemeId: readingThemeId,
            darkReadingThemeId: darkReadingThemeId,
            mushafScript: mushafScript?.toFfi(),
            rewayah: rewayah?.toFfi(),
            tajweedEnabled: tajweedEnabled,
            rewayahHighlightsEnabled: rewayahHighlightsEnabled,
            setAllahNameHighlight: setAllahNameHighlight,
            allahNameHighlightColor: allahNameHighlightColor?.toFfi(),
            keepScreenAwake: keepScreenAwake,
            arabicFontScale: arabicFontScale,
            translationFontScale: translationFontScale,
            activeTranslationIds: activeTranslationIds,
            setActiveTafseer: setActiveTafseer,
            activeTafseerId: activeTafseerId,
            setDefaultReciter: setDefaultReciter,
            defaultReciterId: defaultReciterId,
            defaultRewayatId: defaultRewayatId,
            playbackSpeed: playbackSpeed,
            recitationHideText: recitationHideText,
            hapticsEnabled: hapticsEnabled,
            analyticsConsent: analyticsConsent,
            recitationCheckMistakes: recitationCheckMistakes,
            recitationMistakeHaptics: recitationMistakeHaptics,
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

extension BayaanFFI.FfiReadingAidsSettings {
    func toCoreModel() -> BayaanCoreModels.ReadingAidsSettingsModel {
        BayaanCoreModels.ReadingAidsSettingsModel(
            showTranslation: showTranslation,
            showTransliteration: showTransliteration,
            wbwShowTranslation: wbwShowTranslation,
            wbwShowTransliteration: wbwShowTransliteration
        )
    }
}

extension BayaanCoreModels.ReadingAidsPatchModel {
    func toFfi() -> BayaanFFI.FfiReadingAidsPatch {
        BayaanFFI.FfiReadingAidsPatch(
            showTranslation: showTranslation,
            showTransliteration: showTransliteration,
            wbwShowTranslation: wbwShowTranslation,
            wbwShowTransliteration: wbwShowTransliteration
        )
    }
}

extension BayaanFFI.FfiExternalLinkKind {
    func toCoreModel() -> BayaanCoreModels.ExternalLinkKindModel {
        switch self {
        case .rateApp: return .rateApp
        case .featureRequest: return .featureRequest
        case .support: return .support
        case .github: return .github
        case .terms: return .terms
        case .privacy: return .privacy
        }
    }
}

extension BayaanCoreModels.ExternalLinkKindModel {
    func toFfi() -> BayaanFFI.FfiExternalLinkKind {
        switch self {
        case .rateApp: return .rateApp
        case .featureRequest: return .featureRequest
        case .support: return .support
        case .github: return .github
        case .terms: return .terms
        case .privacy: return .privacy
        }
    }
}

extension BayaanFFI.FfiExternalLinkSpec {
    func toCoreModel() -> BayaanCoreModels.ExternalLinkSpecModel {
        BayaanCoreModels.ExternalLinkSpecModel(
            id: id,
            kind: kind.toCoreModel(),
            titleI18nKey: titleI18nKey,
            descriptionI18nKey: descriptionI18nKey,
            iosPrimaryUrl: iosPrimaryUrl,
            iosFallbackUrl: iosFallbackUrl,
            androidPrimaryUrl: androidPrimaryUrl,
            androidFallbackUrl: androidFallbackUrl,
            marksAsRatedBeforeOpen: marksAsRatedBeforeOpen,
            conditionalGate: conditionalGate
        )
    }
}

extension BayaanFFI.FfiResolvedExternalLinkUrls {
    func toCoreModel() -> BayaanCoreModels.ResolvedExternalLinkUrlsModel {
        BayaanCoreModels.ResolvedExternalLinkUrlsModel(
            primaryUrl: primaryUrl,
            fallbackUrl: fallbackUrl,
            marksAsRatedBeforeOpen: marksAsRatedBeforeOpen
        )
    }
}

extension BayaanFFI.FfiCreditItemSpec {
    func toCoreModel() -> BayaanCoreModels.CreditItemSpecModel {
        BayaanCoreModels.CreditItemSpecModel(
            titleLiteral: titleLiteral,
            titleI18nKey: titleI18nKey,
            descriptionI18nKey: descriptionI18nKey,
            link: link,
            preserveLatinDigits: preserveLatinDigits,
            interpolatesAppName: interpolatesAppName,
            interpolatesSupportUrl: interpolatesSupportUrl
        )
    }
}

extension BayaanFFI.FfiCreditSectionSpec {
    func toCoreModel() -> BayaanCoreModels.CreditSectionSpecModel {
        BayaanCoreModels.CreditSectionSpecModel(
            id: id,
            sectionI18nKey: sectionI18nKey,
            items: items.map { $0.toCoreModel() }
        )
    }
}

extension BayaanFFI.FfiAboutSettingsMetadata {
    func toCoreModel() -> BayaanCoreModels.AboutSettingsMetadataModel {
        BayaanCoreModels.AboutSettingsMetadataModel(
            appName: appName,
            urlScheme: urlScheme,
            iosBundleId: iosBundleId,
            androidBundleId: androidBundleId,
            appStoreId: appStoreId,
            supportUrl: supportUrl,
            termsUrl: termsUrl,
            privacyUrl: privacyUrl,
            githubUrl: githubUrl,
            shareBaseUrl: shareBaseUrl,
            featureKeys: featureKeys,
            comingSoonKeys: comingSoonKeys,
            subpageRoutes: subpageRoutes,
            splitMinWidth: splitMinWidth,
            listWidth: listWidth,
            pageMaxWidth: pageMaxWidth,
            defaultRoute: defaultRoute
        )
    }
}

extension BayaanFFI.FfiSettingsSplitNavAction {
    func toCoreModel() -> BayaanCoreModels.SettingsSplitNavActionModel {
        switch self {
        case .none: return .none
        case .home: return .home
        case let .push(routeName): return .push(routeName: routeName)
        case let .replace(routeName): return .replace(routeName: routeName)
        case let .reset(routeName): return .reset(routeName: routeName)
        }
    }
}

extension BayaanFFI.FfiReadingThemePreviewContent {
    func toCoreModel() -> BayaanCoreModels.ReadingThemePreviewContentModel {
        BayaanCoreModels.ReadingThemePreviewContentModel(
            rewayah: rewayah.toCoreModel(),
            surahNumber: surahNumber,
            basmala: basmala,
            verses: verses,
            joinedVersesText: joinedVersesText,
            isRewayahAuthentic: isRewayahAuthentic
        )
    }
}
