import BayaanCoreModels
import Foundation
import SwiftUI

// MARK: - Reader Mode, Page Design, Text Weight & Toasts Models

public enum MushafReadingMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case classicPage = "Mushaf"
    case dualSpread = "Spread"
    case verseByVerse = "Verse by Verse"

    public var id: String { rawValue }
    public var displayName: String { rawValue }
}

public enum MushafPageDesign: String, CaseIterable, Codable, Sendable, Identifiable {
    case book = "Book"
    case fullscreen = "Fullscreen"

    public var id: String { rawValue }
    public var displayName: String { rawValue }
}

public enum MushafTextWeight: String, CaseIterable, Codable, Sendable, Identifiable {
    case normal = "Normal"
    case medium = "Medium"
    case bold = "Bold"

    public var id: String { rawValue }
    public var displayName: String { rawValue }

    public var subtitle: String {
        switch self {
        case .normal: return "Original mushaf weight"
        case .medium: return "Slightly more prominent"
        case .bold: return "Maximum prominence"
        }
    }

    public var swiftUIWeight: Font.Weight {
        switch self {
        case .normal: return .regular
        case .medium: return .medium
        case .bold: return .semibold
        }
    }
}

public enum MushafOrientationLock: String, CaseIterable, Codable, Sendable, Identifiable {
    case auto = "Auto"
    case portrait = "Portrait"
    case landscape = "Landscape"

    public var id: String { rawValue }
    public var displayName: String { rawValue }
}

public enum MushafToastPreset: String, Equatable, Sendable {
    case none
    case info
    case error
}

public struct MushafToastNotice: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let message: String?
    public let preset: MushafToastPreset

    public init(id: UUID = UUID(), title: String, message: String? = nil, preset: MushafToastPreset = .none) {
        self.id = id
        self.title = title
        self.message = message
        self.preset = preset
    }
}

public enum MushafPlaybackNumberingMode: String, Equatable, Sendable {
    case tracked
    case disabled
}

public struct VerseByVerseRowItem: Identifiable, Hashable, Sendable {
    public var id: String { rowKey }
    public let rowKey: String
    public let verseKey: VerseKey
    public let unitKey: String?
    public let displayVerseLabel: String?
    public let rewayahAyah: UInt16?
    public let hafsKeys: [VerseKey]
    public let arabicText: String
    public let tajweedSpans: [LineTajweedSpanModel]
    public let allahNameSpans: [AllahNameSpanModel]
    public let readingWords: [ReadingWordProjectionModel]
    public let basmalaText: String?
    public let translations: [VerseTranslationModel]
    public let wbwWords: [WbwWord]
    public let transliteration: String
    public let isSurahStart: Bool
    public let showBismillah: Bool
    /// True for unnumbered Fatiha Basmala (`1:0`) in Medinan/Basran counts (Warsh/Qalun/Duri/Susi).
    public let isUnnumberedBasmala: Bool
    /// Hafs verses of the row that the rewayah divides; each takes a note under the translations.
    public let sharedTranslations: [SharedHafsVerse]

    public init(
        rowKey: String? = nil,
        verseKey: VerseKey,
        unitKey: String? = nil,
        displayVerseLabel: String? = nil,
        rewayahAyah: UInt16? = nil,
        hafsKeys: [VerseKey] = [],
        arabicText: String,
        tajweedSpans: [LineTajweedSpanModel] = [],
        allahNameSpans: [AllahNameSpanModel] = [],
        readingWords: [ReadingWordProjectionModel] = [],
        basmalaText: String? = nil,
        translations: [VerseTranslationModel],
        wbwWords: [WbwWord],
        transliteration: String = "",
        isSurahStart: Bool,
        showBismillah: Bool,
        isUnnumberedBasmala: Bool = false,
        sharedTranslations: [SharedHafsVerse] = []
    ) {
        self.rowKey = rowKey ?? (isUnnumberedBasmala ? "basmala-\(verseKey.surah)" : verseKey.keyString)
        self.verseKey = verseKey
        self.unitKey = unitKey ?? (isUnnumberedBasmala ? nil : verseKey.keyString)
        self.displayVerseLabel = displayVerseLabel ?? (isUnnumberedBasmala ? nil : verseKey.keyString)
        self.rewayahAyah = rewayahAyah ?? (isUnnumberedBasmala ? nil : verseKey.ayah)
        self.hafsKeys = hafsKeys.isEmpty ? [verseKey] : hafsKeys
        self.arabicText = arabicText
        self.tajweedSpans = tajweedSpans
        self.allahNameSpans = allahNameSpans
        self.readingWords = readingWords
        self.basmalaText = basmalaText
        self.translations = translations
        self.wbwWords = wbwWords
        self.transliteration = transliteration
        self.isSurahStart = isSurahStart
        self.showBismillah = showBismillah
        self.isUnnumberedBasmala = isUnnumberedBasmala
        self.sharedTranslations = sharedTranslations
    }
}

public struct SelectedVerseHit: Identifiable, Hashable, Sendable {
    public var id: String { "\(verseKey.keyString):\(wordPosition ?? 0):\(initialScreen.rawValue):\(wordStudyOnly)" }
    public let verseKey: VerseKey
    public let wordPosition: UInt16?
    public let initialScreen: VerseActionsInitialScreen
    public let wordStudyOnly: Bool
    public let unitKeys: [String]
    public let hafsKeys: [VerseKey]
    public let rangeLabel: String

    public init(
        verseKey: VerseKey,
        wordPosition: UInt16? = nil,
        initialScreen: VerseActionsInitialScreen = .hub,
        wordStudyOnly: Bool = false,
        unitKeys: [String] = [],
        hafsKeys: [VerseKey] = [],
        rangeLabel: String? = nil
    ) {
        self.verseKey = verseKey
        self.wordPosition = wordPosition
        self.initialScreen = initialScreen
        self.wordStudyOnly = wordStudyOnly
        // Kept empty when not given: only Hafs counts verses by the Hafs key (`VerseSelectionPayload`).
        self.unitKeys = unitKeys
        self.hafsKeys = hafsKeys.isEmpty ? [verseKey] : hafsKeys
        self.rangeLabel = rangeLabel ?? verseKey.keyString
    }

    public var payload: VerseSelectionPayload {
        VerseSelectionPayload(
            verseKey: verseKey,
            wordPosition: wordPosition,
            unitKeys: unitKeys,
            hafsKeys: hafsKeys,
            rangeLabel: rangeLabel,
            initialScreen: initialScreen,
            wordStudyOnly: wordStudyOnly
        )
    }
}
