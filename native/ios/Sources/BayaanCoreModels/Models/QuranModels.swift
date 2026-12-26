import Foundation

/// Canonical 1-based Quran verse coordinate (`1:1`..`114:6`).
public struct VerseKey: Hashable, Codable, Sendable, Identifiable {
    public let surah: UInt16
    public let ayah: UInt16

    public var id: String { "\(surah):\(ayah)" }
    public var keyString: String { "\(surah):\(ayah)" }

    public init(surah: UInt16, ayah: UInt16) {
        self.surah = surah
        self.ayah = ayah
    }

    public static func parse(_ input: String) throws -> VerseKey {
        let parts = input.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
        guard parts.count == 2,
              let surah = UInt16(parts[0]),
              let ayah = UInt16(parts[1]),
              (1...114).contains(surah),
              ayah >= 1,
              ayah <= QuranCatalog.verseCount(forSurah: surah)
        else {
            throw BayaanError.invalidVerseKey(input: input)
        }
        return VerseKey(surah: surah, ayah: ayah)
    }
}

public enum RevelationPlace: String, CaseIterable, Codable, Sendable {
    case makkah
    case madinah
}

public struct SurahMeta: Hashable, Codable, Sendable, Identifiable {
    public let id: UInt16
    public let name: String
    public let nameArabic: String
    public let translatedNameEnglish: String
    public let revelationPlace: RevelationPlace
    public let revelationOrder: UInt16
    public let versesCount: UInt16
    public let startPage: UInt16
    public let endPage: UInt16
    public let juzStart: UInt8

    public init(
        id: UInt16,
        name: String,
        nameArabic: String,
        translatedNameEnglish: String,
        revelationPlace: RevelationPlace,
        revelationOrder: UInt16 = 0,
        versesCount: UInt16,
        startPage: UInt16,
        endPage: UInt16,
        juzStart: UInt8
    ) {
        self.id = id
        self.name = name
        self.nameArabic = nameArabic
        self.translatedNameEnglish = translatedNameEnglish
        self.revelationPlace = revelationPlace
        self.revelationOrder = revelationOrder
        self.versesCount = versesCount
        self.startPage = startPage
        self.endPage = endPage
        self.juzStart = juzStart
    }
}

public enum NavigationCommand: Hashable, Sendable {
    case verse(VerseKey)
    case page(UInt16)
    case surah(UInt16)
    case juz(UInt8)
    case hizb(UInt8)
}

/// A verse number in the numbering of one rewayah, which `VerseKey` (Hafs) cannot stand for.
public struct RewayahVerseNumber: Hashable, Sendable {
    public let surah: UInt16
    public let ayah: UInt16

    public init(surah: UInt16, ayah: UInt16) {
        self.surah = surah
        self.ayah = ayah
    }
}

/// A navigation command typed while a rewayah is on screen (`FfiRewayahNavigationCommand` mirror).
public struct RewayahNavigationCommand: Hashable, Sendable {
    public enum Command: Hashable, Sendable {
        /// A verse carries the Hafs key that the page and the highlight take.
        case navigate(NavigationCommand)
        /// The number as typed. Outside Hafs, parse `"surah:ayah"` to resolve it.
        case ayahInCurrentSurah(UInt16)
    }

    public let command: Command
    /// The verse number to show. `nil` means show no number.
    public let rewayahVerse: RewayahVerseNumber?

    public init(command: Command, rewayahVerse: RewayahVerseNumber? = nil) {
        self.command = command
        self.rewayahVerse = rewayahVerse
    }
}

public enum QuranCatalog {
    public static let surahVerseCounts: [UInt16] = [
        7, 286, 200, 176, 120, 165, 206, 75, 129, 109,
        123, 111, 43, 52, 99, 128, 111, 110, 98, 135,
        112, 78, 118, 64, 77, 227, 93, 88, 69, 60,
        34, 30, 73, 54, 45, 83, 182, 88, 75, 85,
        54, 53, 89, 59, 37, 35, 38, 29, 18, 45,
        60, 49, 62, 55, 78, 96, 29, 22, 24, 13,
        14, 11, 11, 18, 12, 12, 30, 52, 52, 44,
        28, 28, 20, 56, 40, 31, 50, 40, 46, 42,
        29, 19, 36, 25, 22, 17, 19, 26, 30, 20,
        15, 21, 11, 8, 8, 19, 5, 8, 8, 11,
        11, 8, 3, 9, 5, 4, 7, 3, 6, 3,
        5, 4, 5, 6,
    ]

    public static func verseCount(forSurah surah: UInt16) -> UInt16 {
        guard (1...114).contains(surah) else { return 0 }
        return surahVerseCounts[Int(surah - 1)]
    }
}

public enum TajweedRuleGroup: String, Hashable, Codable, Sendable {
    case necessaryProlongation
    case obligatoryProlongation
    case permissibleProlongation
    case normalProlongation
    case ghunnah
    case qalqalah
    case tafkhim
    case silent
    case silah
}

public struct TajweedRuleMeta: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt8 { ruleId }
    public let ruleId: UInt8
    public let key: String
    public let colorHex: String
    public let colorArgb: UInt32
    public let group: TajweedRuleGroup
    public let hafsOnly: Bool
    public let nameEn: String
    public let nameArabic: String

    public init(
        ruleId: UInt8,
        key: String,
        colorHex: String,
        colorArgb: UInt32,
        group: TajweedRuleGroup,
        hafsOnly: Bool,
        nameEn: String,
        nameArabic: String
    ) {
        self.ruleId = ruleId
        self.key = key
        self.colorHex = colorHex
        self.colorArgb = colorArgb
        self.group = group
        self.hafsOnly = hafsOnly
        self.nameEn = nameEn
        self.nameArabic = nameArabic
    }
}

public enum SurahSortModeKind: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case asc
    case desc
    case revelation

    public var id: String { rawValue }

    public var showsJuzHeaders: Bool {
        self != .revelation
    }
}

public struct JuzHeaderSectionModel: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt8 { juz }
    public let juz: UInt8
    public let startPage: UInt16
    public let labelEn: String
    public let labelAr: String
    public let surahIds: [UInt16]

    public init(
        juz: UInt8,
        startPage: UInt16,
        labelEn: String,
        labelAr: String,
        surahIds: [UInt16]
    ) {
        self.juz = juz
        self.startPage = startPage
        self.labelEn = labelEn
        self.labelAr = labelAr
        self.surahIds = surahIds
    }
}

public struct SurahRowCellModel: Hashable, Codable, Sendable, Identifiable {
    public var id: UInt16 { surahId }
    public let surahId: UInt16
    public let juzStart: UInt8?

    public init(surahId: UInt16, juzStart: UInt8?) {
        self.surahId = surahId
        self.juzStart = juzStart
    }
}

public enum SurahListRowModel: Hashable, Codable, Sendable, Identifiable {
    case juzHeader(juz: UInt8, startPage: UInt16, labelEn: String, labelAr: String, key: String)
    case surahRow(surahIds: [UInt16], cells: [SurahRowCellModel], hasJuzStarts: Bool, key: String)

    public var id: String {
        switch self {
        case let .juzHeader(_, _, _, _, key): return key
        case let .surahRow(_, _, _, key): return key
        }
    }
}

public struct BuiltSurahListModel: Hashable, Codable, Sendable {
    public let items: [SurahListRowModel]
    public let stickyIndices: [UInt32]

    public init(items: [SurahListRowModel], stickyIndices: [UInt32]) {
        self.items = items
        self.stickyIndices = stickyIndices
    }
}
