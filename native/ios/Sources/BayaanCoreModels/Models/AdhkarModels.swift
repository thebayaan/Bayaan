import Foundation

public struct AdhkarCategory: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let dhikrCount: UInt32

    public init(id: String, title: String, subtitle: String, dhikrCount: UInt32) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.dhikrCount = dhikrCount
    }
}

public struct DhikrItem: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let categoryId: String
    public let categoryName: String
    public let arabic: String
    public let translation: String
    public let transliteration: String
    public let instruction: String
    public let repeatCount: UInt16
    public let audioUrl: String?
    public let audioFile: String?

    public init(
        id: String,
        categoryId: String,
        categoryName: String = "",
        arabic: String,
        translation: String,
        transliteration: String,
        instruction: String = "",
        repeatCount: UInt16,
        audioUrl: String? = nil,
        audioFile: String? = nil
    ) {
        self.id = id
        self.categoryId = categoryId
        self.categoryName = categoryName
        self.arabic = arabic
        self.translation = translation
        self.transliteration = transliteration
        self.instruction = instruction
        self.repeatCount = repeatCount
        self.audioUrl = audioUrl
        self.audioFile = audioFile
    }
}

public enum AdhkarTimeWindowKind: String, Hashable, Codable, Sendable {
    case morning
    case evening
}

public struct AdhkarDailyEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(dateYmd):\(dhikrKey)" }
    public let dhikrKey: String
    public let dateYmd: String
    public let count: UInt32
    public let targetCount: UInt32
    public let completed: Bool
    public let updatedAtMs: Int64

    public init(
        dhikrKey: String,
        dateYmd: String,
        count: UInt32,
        targetCount: UInt32,
        completed: Bool,
        updatedAtMs: Int64
    ) {
        self.dhikrKey = dhikrKey
        self.dateYmd = dateYmd
        self.count = count
        self.targetCount = targetCount
        self.completed = completed
        self.updatedAtMs = updatedAtMs
    }
}

public struct AdhkarDailySummaryModel: Hashable, Codable, Sendable {
    public let dateYmd: String
    public let todayTotalTaps: UInt32
    public let todayCompletedItems: UInt32
    public let currentStreakDays: UInt32
    public let longestStreakDays: UInt32
    public let lifetimeTotalTaps: UInt64
    public let activeDaysCount: UInt32
    public let entries: [AdhkarDailyEntryModel]

    public init(
        dateYmd: String,
        todayTotalTaps: UInt32,
        todayCompletedItems: UInt32,
        currentStreakDays: UInt32,
        longestStreakDays: UInt32,
        lifetimeTotalTaps: UInt64,
        activeDaysCount: UInt32,
        entries: [AdhkarDailyEntryModel]
    ) {
        self.dateYmd = dateYmd
        self.todayTotalTaps = todayTotalTaps
        self.todayCompletedItems = todayCompletedItems
        self.currentStreakDays = currentStreakDays
        self.longestStreakDays = longestStreakDays
        self.lifetimeTotalTaps = lifetimeTotalTaps
        self.activeDaysCount = activeDaysCount
        self.entries = entries
    }
}

public enum SuperCategorySectionModel: String, Hashable, Codable, Sendable {
    case main
    case other
}

public struct AdhkarSuperCategoryModel: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let arabicTitle: String
    public let color: String
    public let heightMultiplier: UInt8
    public let column: BentoColumnKind
    public let sortOrder: UInt16
    public let section: SuperCategorySectionModel
    public let categoryIds: [String]
    public let dhikrIds: [String]?
    public let audioOverrides: [String: String]
    public let itemCount: UInt32

    public init(
        id: String,
        title: String,
        arabicTitle: String,
        color: String,
        heightMultiplier: UInt8,
        column: BentoColumnKind,
        sortOrder: UInt16,
        section: SuperCategorySectionModel,
        categoryIds: [String],
        dhikrIds: [String]?,
        audioOverrides: [String: String],
        itemCount: UInt32
    ) {
        self.id = id
        self.title = title
        self.arabicTitle = arabicTitle
        self.color = color
        self.heightMultiplier = heightMultiplier
        self.column = column
        self.sortOrder = sortOrder
        self.section = section
        self.categoryIds = categoryIds
        self.dhikrIds = dhikrIds
        self.audioOverrides = audioOverrides
        self.itemCount = itemCount
    }
}

public struct AdhkarIllustrationSetModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { superCategoryId }
    public let superCategoryId: String
    public let darkKey: String
    public let lightKey: String
    public let darkAssetPath: String
    public let lightAssetPath: String

    public init(
        superCategoryId: String,
        darkKey: String,
        lightKey: String,
        darkAssetPath: String,
        lightAssetPath: String
    ) {
        self.superCategoryId = superCategoryId
        self.darkKey = darkKey
        self.lightKey = lightKey
        self.darkAssetPath = darkAssetPath
        self.lightAssetPath = lightAssetPath
    }
}

public struct AdhkarPeriodSpecModel: Hashable, Codable, Sendable {
    public let period: AdhkarTimeWindowKind
    public let superCategoryId: String
    public let title: String
    public let arabicTitle: String
    public let featuredDhikrIds: [String]

    public init(
        period: AdhkarTimeWindowKind,
        superCategoryId: String,
        title: String,
        arabicTitle: String,
        featuredDhikrIds: [String]
    ) {
        self.period = period
        self.superCategoryId = superCategoryId
        self.title = title
        self.arabicTitle = arabicTitle
        self.featuredDhikrIds = featuredDhikrIds
    }
}

public enum AdhkarSegmentKindModel: String, Hashable, Codable, Sendable {
    case dhikr
    case narration
    case addition
}

public struct AdhkarArabicSegmentModel: Hashable, Codable, Sendable {
    public let kind: AdhkarSegmentKindModel
    public let text: String
    public let quranIndex: UInt32?

    public init(kind: AdhkarSegmentKindModel, text: String, quranIndex: UInt32?) {
        self.kind = kind
        self.text = text
        self.quranIndex = quranIndex
    }
}

public struct AdhkarTextRangeModel: Hashable, Codable, Sendable {
    public let start: UInt32
    public let end: UInt32

    public init(start: UInt32, end: UInt32) {
        self.start = start
        self.end = end
    }
}

public struct AdhkarQuranSpanModel: Hashable, Codable, Sendable {
    public let surah: UInt16
    public let ayahFrom: UInt16
    public let ayahTo: UInt16
    public let wordFrom: UInt16?
    public let wordTo: UInt16?

    public init(
        surah: UInt16,
        ayahFrom: UInt16,
        ayahTo: UInt16,
        wordFrom: UInt16?,
        wordTo: UInt16?
    ) {
        self.surah = surah
        self.ayahFrom = ayahFrom
        self.ayahTo = ayahTo
        self.wordFrom = wordFrom
        self.wordTo = wordTo
    }
}

public struct AdhkarQuranPassagesModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { dhikrId }
    public let dhikrId: String
    public let ranges: [AdhkarTextRangeModel]
    public let spans: [AdhkarQuranSpanModel]

    public init(dhikrId: String, ranges: [AdhkarTextRangeModel], spans: [AdhkarQuranSpanModel]) {
        self.dhikrId = dhikrId
        self.ranges = ranges
        self.spans = spans
    }
}

public struct AdhkarCategoryGroupModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { categoryId }
    public let categoryId: String
    public let categoryTitle: String
    public let shortTitle: String
    public let adhkar: [DhikrItem]

    public init(
        categoryId: String,
        categoryTitle: String,
        shortTitle: String,
        adhkar: [DhikrItem]
    ) {
        self.categoryId = categoryId
        self.categoryTitle = categoryTitle
        self.shortTitle = shortTitle
        self.adhkar = adhkar
    }
}

public struct SuperCategoryAdhkarModel: Hashable, Codable, Sendable {
    public let superCategory: AdhkarSuperCategoryModel
    public let categoryGroups: [AdhkarCategoryGroupModel]
    public let totalItems: UInt32
    public let skipSubcategoryScreen: Bool

    public init(
        superCategory: AdhkarSuperCategoryModel,
        categoryGroups: [AdhkarCategoryGroupModel],
        totalItems: UInt32,
        skipSubcategoryScreen: Bool
    ) {
        self.superCategory = superCategory
        self.categoryGroups = categoryGroups
        self.totalItems = totalItems
        self.skipSubcategoryScreen = skipSubcategoryScreen
    }
}

public struct ResolvedAdhkarQuranPassagesModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { dhikrId }
    public let dhikrId: String
    public let ranges: [AdhkarTextRangeModel]
    public let spans: [AdhkarQuranSpanModel]
    public let resolvedTexts: [String]

    public init(
        dhikrId: String,
        ranges: [AdhkarTextRangeModel],
        spans: [AdhkarQuranSpanModel],
        resolvedTexts: [String]
    ) {
        self.dhikrId = dhikrId
        self.ranges = ranges
        self.spans = spans
        self.resolvedTexts = resolvedTexts
    }
}

public enum AdhkarTranslationSegmentKindModel: String, Hashable, Codable, Sendable {
    case dhikr
    case narration
    case reference
}

public struct AdhkarTranslationSegmentModel: Hashable, Codable, Sendable {
    public let kind: AdhkarTranslationSegmentKindModel
    public let text: String

    public init(kind: AdhkarTranslationSegmentKindModel, text: String) {
        self.kind = kind
        self.text = text
    }
}
