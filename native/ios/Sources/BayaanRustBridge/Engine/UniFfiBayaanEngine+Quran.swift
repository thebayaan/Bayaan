import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func surahs() -> [BayaanCoreModels.SurahMeta] {
        engine.surahs().map { $0.toCoreModel() }
    }

    public func surah(number: UInt16) throws -> BayaanCoreModels.SurahMeta {
        try mapError {
            try engine.surah(number: number).toCoreModel()
        }
    }

    public func supportedRewayat() -> [BayaanCoreModels.RewayahId] {
        engine.rewayat().map { $0.id.toCoreModel() }
    }

    public func pageForVerse(
        script: BayaanCoreModels.MushafScript,
        verseKey: BayaanCoreModels.VerseKey
    ) throws -> UInt16 {
        try mapError {
            try engine.pageForVerse(script: script.toFfi(), verseKey: verseKey.toFfi())
        }
    }

    public func pageForJuz(juz: UInt8, script: BayaanCoreModels.MushafScript) throws -> UInt16 {
        try mapError {
            try engine.pageForJuz(juz: juz, script: script.toFfi())
        }
    }

    public func parseNavigationCommand(
        input: String,
        script: BayaanCoreModels.MushafScript?
    ) -> BayaanCoreModels.NavigationCommand? {
        guard let cmd = engine.parseNavigationCommand(input: input, script: script?.toFfi()) else {
            return nil
        }
        switch cmd {
        case let .verse(verseKey): return .verse(verseKey.toCoreModel())
        case let .page(page): return .page(page)
        case let .surah(surah): return .surah(surah)
        case let .juz(juz): return .juz(juz)
        case let .hizb(hizb): return .hizb(hizb)
        case .ayahInCurrentSurah: return nil
        }
    }

    public func readingThemeDefinitions() -> [BayaanCoreModels.ReadingThemeDefinition] {
        engine.readingThemeDefinitions().map { $0.toCoreModel() }
    }

    public func tajweedRuleDefinitions() -> [BayaanCoreModels.TajweedRuleMeta] {
        engine.tajweedRuleDefinitions().map { $0.toCoreModel() }
    }
}
