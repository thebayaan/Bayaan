import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanCoreModels.LanguageCode {
    func toFfi() -> BayaanFFI.LanguageCode {
        switch self {
        case .en: return .en; case .ar: return .ar; case .id: return .id; case .ur: return .ur
        case .tr: return .tr; case .fr: return .fr; case .bn: return .bn; case .ms: return .ms
        case .fa: return .fa; case .es: return .es; case .de: return .de; case .ru: return .ru
        case .hi: return .hi; case .sw: return .sw; case .ha: return .ha; case .uz: return .uz
        case .bs: return .bs; case .nl: return .nl; case .ml: return .ml; case .ta: return .ta
        }
    }
}

extension BayaanFFI.LanguageCode {
    func toCoreModel() -> BayaanCoreModels.LanguageCode {
        switch self {
        case .en: return .en; case .ar: return .ar; case .id: return .id; case .ur: return .ur
        case .tr: return .tr; case .fr: return .fr; case .bn: return .bn; case .ms: return .ms
        case .fa: return .fa; case .es: return .es; case .de: return .de; case .ru: return .ru
        case .hi: return .hi; case .sw: return .sw; case .ha: return .ha; case .uz: return .uz
        case .bs: return .bs; case .nl: return .nl; case .ml: return .ml; case .ta: return .ta
        }
    }
}

extension BayaanFFI.FfiLanguageConfig {
    func toCoreModel() -> BayaanCoreModels.LanguageConfigModel {
        let mappedScript: BayaanCoreModels.LanguageScriptCode = switch script {
        case .latn: .latn
        case .arab: .arab
        case .beng: .beng
        case .deva: .deva
        case .mlym: .mlym
        case .taml: .taml
        case .cyrl: .cyrl
        }
        let mappedFont: BayaanCoreModels.UiFontStrategy = switch uiFont {
        case .manrope: .manrope
        case .plexSansArabic: .plexSansArabic
        case .system: .system
        }
        return BayaanCoreModels.LanguageConfigModel(
            code: code.toCoreModel(),
            bcp47: bcp47,
            endonym: endonym,
            englishName: englishName,
            direction: direction == .rtl ? .rtl : .ltr,
            script: mappedScript,
            uiFont: mappedFont,
            allowsLetterSpacing: allowsLetterSpacing,
            scriptNameIsArabic: scriptNameIsArabic,
            understandsArabic: understandsArabic,
            recommendedTranslationId: recommendedTranslationId,
            recommendedTafseerId: recommendedTafseerId
        )
    }
}

extension BayaanCoreModels.TargetPlatformKind {
    func toFfi() -> BayaanFFI.FfiTargetPlatform {
        switch self {
        case .ios: return .ios
        case .android: return .android
        }
    }
}

extension BayaanFFI.FfiResolvedLanguagePreference {
    func toCoreModel() -> BayaanCoreModels.ResolvedLanguagePreferenceModel {
        BayaanCoreModels.ResolvedLanguagePreferenceModel(
            preferenceKind: preferenceKind == .system ? .system : .explicit,
            explicitLanguage: explicitLanguage?.toCoreModel(),
            resolvedLanguage: resolvedLanguage.toCoreModel(),
            isRTL: isRtl,
            defaultShowEnglishReadingAids: defaultShowEnglishReadingAids,
            defaultShowTransliteration: defaultShowTransliteration
        )
    }
}

extension BayaanFFI.FfiLocaleParityReport {
    func toCoreModel() -> BayaanCoreModels.LocaleParityReportModel {
        BayaanCoreModels.LocaleParityReportModel(
            namespace: namespace,
            baseKeyCount: baseKeyCount,
            enKeyCount: enKeyCount,
            arKeyCount: arKeyCount,
            missingInAr: missingInAr,
            unexpectedInAr: unexpectedInAr,
            incompleteArPlurals: incompleteArPlurals,
            placeholderMismatches: placeholderMismatches,
            isClean: isClean
        )
    }
}
