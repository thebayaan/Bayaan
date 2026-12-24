import Foundation

#if DEBUG
extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

extension PreviewBayaanEngine {
    func convertAsciiDigits(_ text: String, zeroScalar: UInt32) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            if scalar.value >= 0x30 && scalar.value <= 0x39,
               let mapped = UnicodeScalar(zeroScalar + (scalar.value - 0x30)) {
                result.unicodeScalars.append(mapped)
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    func foldArabicDigits(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            if scalar.value >= 0x0660 && scalar.value <= 0x0669,
               let mapped = UnicodeScalar(0x30 + (scalar.value - 0x0660)) {
                result.unicodeScalars.append(mapped)
            } else if scalar.value >= 0x06F0 && scalar.value <= 0x06F9,
                      let mapped = UnicodeScalar(0x30 + (scalar.value - 0x06F0)) {
                result.unicodeScalars.append(mapped)
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    static func buildSamplePage(script: MushafScript, rewayah: RewayahId, pageNumber: UInt16) -> PageLayout {
        if pageNumber == 1 {
            let fatihaVerses: [(UInt16, [String])] = [
                (1, ["بِسْمِ", "ٱللَّهِ", "ٱلرَّحْمَـٰنِ", "ٱلرَّحِيمِ", "۝١"]),
                (2, ["ٱلْحَمْدُ", "لِلَّهِ", "رَبِّ", "ٱلْعَـٰلَمِينَ", "۝٢"]),
                (3, ["ٱلرَّحْمَـٰنِ", "ٱلرَّحِيمِ", "۝٣"]),
                (4, ["مَـٰلِكِ", "يَوْمِ", "ٱلدِّينِ", "۝٤"]),
                (5, ["إِيَّاكَ", "نَعْبُدُ", "وَإِيَّاكَ", "نَسْتَعِينُ", "۝٥"]),
                (6, ["ٱهْدِنَا", "ٱلصِّرَٰطَ", "ٱلْمُسْتَقِيمَ", "۝٦"]),
                (7, ["صِرَٰطَ", "ٱلَّذِينَ", "أَنْعَمْتَ", "عَلَيْهِمْ", "غَيْرِ", "ٱلْمَغْضُوبِ", "عَلَيْهِمْ", "وَلَا", "ٱلضَّآلِّينَ", "۝٧"]),
            ]
            var wordId: UInt32 = 1
            var lines: [MushafLine] = [MushafLine(lineNumber: 1, lineType: .surahName, isCentered: true, surahNumber: 1)]
            for (idx, entry) in fatihaVerses.enumerated() {
                let vk = VerseKey(surah: 1, ayah: entry.0)
                let words = entry.1.enumerated().map { pos, token -> MushafWord in
                    defer { wordId += 1 }
                    return MushafWord(id: wordId, verseKey: vk, position: UInt16(pos + 1), text: token, isAyahEnd: pos == entry.1.count - 1)
                }
                lines.append(MushafLine(lineNumber: UInt8(idx + 2), lineType: .ayah, isCentered: true, words: words))
            }
            return PageLayout(pageNumber: 1, script: script, rewayah: rewayah, juzNumber: 1, hizbNumber: 1, lines: lines)
        }
        let surahId: UInt16 = pageNumber == 42 ? 2 : (pageNumber == 604 ? 112 : min(114, max(2, pageNumber / 5)))
        let ayahBase: UInt16 = pageNumber == 42 ? 255 : 1
        let sampleTokens = ["ٱللَّهُ", "لَآ", "إِلَـٰهَ", "إِلَّا", "هُوَ", "ٱلْحَىُّ", "ٱلْقَيُّومُ", "۝"]
        var lines: [MushafLine] = []
        var wordId: UInt32 = UInt32(pageNumber) * 200
        for lineNo in UInt8(1)...UInt8(15) {
            let ayah = min(QuranCatalog.verseCount(forSurah: surahId), ayahBase + UInt16(lineNo - 1) / 3)
            let vk = VerseKey(surah: surahId, ayah: max(1, ayah))
            let words = sampleTokens.enumerated().map { idx, token -> MushafWord in
                defer { wordId += 1 }
                return MushafWord(id: wordId, verseKey: vk, position: UInt16(idx + 1), text: token, isAyahEnd: idx == sampleTokens.count - 1)
            }
            lines.append(MushafLine(lineNumber: lineNo, lineType: .ayah, isCentered: false, words: words))
        }
        let juz = UInt8(min(30, max(1, Int(pageNumber - 1) / 20 + 1)))
        let hizb = UInt8(min(60, max(1, Int(juz) * 2 - 1)))
        return PageLayout(pageNumber: pageNumber, script: script, rewayah: rewayah, juzNumber: juz, hizbNumber: hizb, lines: lines)
    }

    static func buildCanonicalSurahs() -> [SurahMeta] {
        let names: [(String, String, String, RevelationPlace, UInt16)] = [
            ("Al-Fatihah", "الفاتحة", "The Opener", .makkah, 1),
            ("Al-Baqarah", "البقرة", "The Cow", .madinah, 2),
            ("Ali 'Imran", "آل عمران", "Family of Imran", .madinah, 50),
            ("An-Nisa", "النساء", "The Women", .madinah, 77),
            ("Al-Ma'idah", "المائدة", "The Table Spread", .madinah, 106),
            ("Al-An'am", "الأنعام", "The Cattle", .makkah, 128),
            ("Al-A'raf", "الأعراف", "The Heights", .makkah, 151),
            ("Al-Anfal", "الأنفال", "The Spoils of War", .madinah, 177),
            ("At-Tawbah", "التوبة", "The Repentance", .madinah, 187),
            ("Yunus", "يونس", "Jonah", .makkah, 208),
            ("Hud", "هود", "Hud", .makkah, 221),
            ("Yusuf", "يوسف", "Joseph", .makkah, 235),
            ("Ar-Ra'd", "الرعد", "The Thunder", .madinah, 249),
            ("Ibrahim", "إبراهيم", "Abraham", .makkah, 255),
            ("Al-Hijr", "الحجر", "The Rocky Tract", .makkah, 262),
            ("An-Nahl", "النحل", "The Bee", .makkah, 267),
            ("Al-Isra", "الإسراء", "The Night Journey", .makkah, 282),
            ("Al-Kahf", "الكهف", "The Cave", .makkah, 293),
            ("Maryam", "مريم", "Mary", .makkah, 305),
            ("Taha", "طه", "Ta-Ha", .makkah, 312),
        ]
        return (1...114).map { idx in
            let id = UInt16(idx)
            let count = QuranCatalog.verseCount(forSurah: id)
            if idx <= names.count {
                let info = names[idx - 1]
                let endPage: UInt16 = idx < names.count ? max(info.4, names[idx].4 - 1) : 321
                let juz = UInt8(min(30, max(1, Int(info.4 - 1) / 20 + 1)))
                return SurahMeta(id: id, name: info.0, nameArabic: info.1, translatedNameEnglish: info.2, revelationPlace: info.3, versesCount: count, startPage: info.4, endPage: endPage, juzStart: juz)
            }
            let specialNames: [Int: (String, String, String, UInt16)] = [
                36: ("Ya-Sin", "يس", "Ya Sin", 440),
                55: ("Ar-Rahman", "الرحمن", "The Beneficent", 531),
                56: ("Al-Waqi'ah", "الواقعة", "The Inevitable", 534),
                67: ("Al-Mulk", "الملك", "The Sovereignty", 562),
                112: ("Al-Ikhlas", "الإخلاص", "The Sincerity", 604),
                113: ("Al-Falaq", "الفلق", "The Daybreak", 604),
                114: ("An-Nas", "الناس", "Mankind", 604),
            ]
            if let sp = specialNames[idx] {
                let juz = UInt8(min(30, max(1, Int(sp.3 - 1) / 20 + 1)))
                return SurahMeta(id: id, name: sp.0, nameArabic: sp.1, translatedNameEnglish: sp.2, revelationPlace: .makkah, versesCount: count, startPage: sp.3, endPage: sp.3, juzStart: juz)
            }
            let estPage = UInt16(min(604, 322 + (idx - 21) * 3))
            let juz = UInt8(min(30, max(1, Int(estPage - 1) / 20 + 1)))
            return SurahMeta(id: id, name: "Surah \(idx)", nameArabic: "سورة \(idx)", translatedNameEnglish: "Chapter \(idx)", revelationPlace: .makkah, versesCount: count, startPage: estPage, endPage: estPage, juzStart: juz)
        }
    }

    static func buildAdhkarCategories() -> [AdhkarCategory] {
        [
            AdhkarCategory(id: "morning-adhkar", title: "Morning Adhkar", subtitle: "أذكار الصباح", dhikrCount: 1),
            AdhkarCategory(id: "evening-adhkar", title: "Evening Adhkar", subtitle: "أذكار المساء", dhikrCount: 1),
        ]
    }

    static func buildAdhkarItems() -> [String: [DhikrItem]] {
        [
            "morning-adhkar": [
                DhikrItem(id: "m1", categoryId: "morning-adhkar", arabic: "سُبْحَانَ اللَّهِ وَبِحَمْدِهِ", translation: "Glory is to Allah and praise is to Him.", transliteration: "SubhanAllahi wa bihamdihi.", repeatCount: 3, audioUrl: nil),
            ],
            "evening-adhkar": [
                DhikrItem(id: "e1", categoryId: "evening-adhkar", arabic: "أَمْسَيْنَا وَأَمْسَى الْمُلْكُ لِلَّهِ", translation: "We have reached the evening and unto Allah belongs all sovereignty.", transliteration: "Amsayna wa amsal-mulku lillah.", repeatCount: 1, audioUrl: nil),
            ],
        ]
    }
}
#endif
