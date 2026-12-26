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

    public func pageForHizb(hizb: UInt8, script: BayaanCoreModels.MushafScript) throws -> UInt16 {
        try mapError {
            try engine.pageForHizb(hizb: hizb, script: script.toFfi())
        }
    }

    public func parseNavigationCommand(
        input: String,
        script: BayaanCoreModels.MushafScript?
    ) -> BayaanCoreModels.NavigationCommand? {
        guard let cmd = engine.parseNavigationCommand(input: input, script: script?.toFfi()),
              case let .navigate(command) = Self.navigationCommand(cmd)
        else {
            return nil
        }
        return command
    }

    public func parseNavigationCommandForRewayah(
        input: String,
        script: BayaanCoreModels.MushafScript?,
        rewayah: BayaanCoreModels.RewayahId
    ) -> BayaanCoreModels.RewayahNavigationCommand? {
        guard let parsed = engine.parseNavigationCommandForRewayah(
            input: input,
            script: script?.toFfi(),
            rewayah: rewayah.toFfi()
        ) else {
            return nil
        }
        return BayaanCoreModels.RewayahNavigationCommand(
            command: Self.navigationCommand(parsed.command),
            rewayahVerse: parsed.rewayahVerse.map {
                BayaanCoreModels.RewayahVerseNumber(surah: $0.surah, ayah: $0.ayah)
            }
        )
    }

    private static func navigationCommand(
        _ command: BayaanFFI.FfiNavigationCommand
    ) -> BayaanCoreModels.RewayahNavigationCommand.Command {
        switch command {
        case let .verse(verseKey): return .navigate(.verse(verseKey.toCoreModel()))
        case let .page(page): return .navigate(.page(page))
        case let .surah(surah): return .navigate(.surah(surah))
        case let .juz(juz): return .navigate(.juz(juz))
        case let .hizb(hizb): return .navigate(.hizb(hizb))
        case let .ayahInCurrentSurah(ayah): return .ayahInCurrentSurah(ayah)
        }
    }

    public func readingThemeDefinitions() -> [BayaanCoreModels.ReadingThemeDefinition] {
        engine.readingThemeDefinitions().map { $0.toCoreModel() }
    }

    public func tajweedRuleDefinitions() -> [BayaanCoreModels.TajweedRuleMeta] {
        engine.tajweedRuleDefinitions().map { $0.toCoreModel() }
    }
}
