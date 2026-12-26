import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func surahs() -> [SurahMeta] { allSurahs }

    public func surah(number: UInt16) throws -> SurahMeta {
        guard (1...114).contains(number) else {
            throw BayaanError.invalidSurah(surah: number)
        }
        return allSurahs[Int(number - 1)]
    }

    public func supportedRewayat() -> [RewayahId] { RewayahId.allCases }

    public func pageForVerse(script: MushafScript, verseKey: VerseKey) throws -> UInt16 {
        guard (1...114).contains(verseKey.surah) else {
            throw BayaanError.invalidSurah(surah: verseKey.surah)
        }
        let maxAyah = QuranCatalog.verseCount(forSurah: verseKey.surah)
        guard (1...maxAyah).contains(verseKey.ayah) else {
            throw BayaanError.invalidAyah(surah: verseKey.surah, ayah: verseKey.ayah, maxAyah: maxAyah)
        }
        if verseKey == VerseKey(surah: 2, ayah: 255) {
            return 42
        }
        let meta = allSurahs[Int(verseKey.surah - 1)]
        return meta.startPage
    }

    public func pageForJuz(juz: UInt8, script: MushafScript) throws -> UInt16 {
        _ = script
        guard (1...30).contains(juz) else {
            throw BayaanError.invalidArgument(message: "juz must be 1..=30")
        }
        let madaniStarts: [UInt16] = [
            1, 22, 42, 62, 82, 102, 121, 142, 162, 182,
            201, 222, 242, 262, 282, 302, 322, 342, 362, 382,
            402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
        ]
        return madaniStarts[Int(juz - 1)]
    }

    public func pageForHizb(hizb: UInt8, script: MushafScript) throws -> UInt16 {
        guard (1...60).contains(hizb) else {
            throw BayaanError.invalidArgument(message: "hizb must be 1..=60")
        }
        return try pageForJuz(juz: (hizb + 1) / 2, script: script)
    }

    public func parseNavigationCommandForRewayah(
        input: String,
        script: MushafScript?,
        rewayah: RewayahId
    ) -> RewayahNavigationCommand? {
        guard rewayah == .hafs, let command = parseNavigationCommand(input: input, script: script) else {
            return nil
        }
        var verse: RewayahVerseNumber?
        if case let .verse(key) = command { verse = RewayahVerseNumber(surah: key.surah, ayah: key.ayah) }
        return RewayahNavigationCommand(command: .navigate(command), rewayahVerse: verse)
    }

    public func parseNavigationCommand(input: String, script: MushafScript?) -> NavigationCommand? {
        let trimmed = foldArabicDigits(input).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if let key = try? VerseKey.parse(trimmed) { return .verse(key) }
        for prefix in ["page ", "p ", "p.", "صفحة "] where lower.hasPrefix(prefix) {
            let rest = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            if let page = UInt16(rest), page >= 1, page <= (script?.totalPages ?? 604) {
                return .page(page)
            }
        }
        for prefix in ["juz ", "جزء "] where lower.hasPrefix(prefix) {
            let rest = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            if let juz = UInt8(rest), (1...30).contains(juz) { return .juz(juz) }
        }
        for prefix in ["hizb ", "حزب "] where lower.hasPrefix(prefix) {
            let rest = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            if let hizb = UInt8(rest), (1...60).contains(hizb) { return .hizb(hizb) }
        }
        if let match = allSurahs.first(where: { $0.name.lowercased() == lower || $0.nameArabic == trimmed }) {
            return .surah(match.id)
        }
        return nil
    }

    public func readingThemeDefinitions() -> [ReadingThemeDefinition] {
        BayaanReadingTheme.allCases.map { theme in
            ReadingThemeDefinition(
                id: theme.rawValue,
                name: theme.displayName,
                nameKey: "content:readingThemes.\(theme.rawValue)",
                mode: theme.mode,
                isDark: theme.isDark,
                pairedThemeId: theme.pairedCounterpart.rawValue,
                backgroundHex: theme.isDark ? "#050b10" : "#f4f3ec",
                backgroundSecondaryHex: theme.isDark ? "#06151C" : "#edebe3",
                textHex: theme.isDark ? "#ffffff" : "#06151C",
                textSecondaryHex: theme.isDark ? "#B0B0B0" : "#052c39",
                cardHex: theme.isDark ? "#050b10" : "#dcdeda",
                accentHex: theme.isDark ? "#38bdf8" : "#0a7ea4",
                highlightTintHex: "#FFF3B0",
                bookmarkTintHex: "#40BEBE",
                backgroundArgb: theme.isDark ? 0xFF05_0B10 : 0xFFF4_F3EC,
                backgroundSecondaryArgb: theme.isDark ? 0xFF06_151C : 0xFFED_EBE3,
                textArgb: theme.isDark ? 0xFFFF_FFFF : 0xFF06_151C,
                textSecondaryArgb: theme.isDark ? 0xFFB0_B0B0 : 0xFF05_2C39,
                cardArgb: theme.isDark ? 0xFF05_0B10 : 0xFFDC_DEDA,
                accentArgb: theme.isDark ? 0xFF38_BDF8 : 0xFF0A_7EA4,
                highlightTintArgb: 0x4DFF_F3B0
            )
        }
    }

    public func tajweedRuleDefinitions() -> [TajweedRuleMeta] { [] }
}
#endif
