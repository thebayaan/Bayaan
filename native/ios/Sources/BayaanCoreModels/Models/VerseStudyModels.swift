import Foundation

public struct WbwWord: Hashable, Codable, Sendable, Identifiable {
    public let id: UInt32
    public let verseKey: VerseKey
    public let position: UInt16
    public let textUthmani: String
    public let translation: String
    public let transliteration: String

    public init(
        id: UInt32,
        verseKey: VerseKey,
        position: UInt16,
        textUthmani: String,
        translation: String,
        transliteration: String
    ) {
        self.id = id
        self.verseKey = verseKey
        self.position = position
        self.textUthmani = textUthmani
        self.translation = translation
        self.transliteration = transliteration
    }
}

public struct IrabBookInfoModel: Hashable, Codable, Sendable, Identifiable {
    public let id: UInt32
    public let nameAr: String
    public let authorAr: String

    public init(id: UInt32, nameAr: String, authorAr: String) {
        self.id = id
        self.nameAr = nameAr
        self.authorAr = authorAr
    }
}

public struct QuranRootModel: Hashable, Codable, Sendable, Identifiable {
    public let id: UInt32
    public let root: String
    public let words: UInt32
    public let ayahs: UInt32

    public init(id: UInt32, root: String, words: UInt32, ayahs: UInt32) {
        self.id = id
        self.root = root
        self.words = words
        self.ayahs = ayahs
    }
}

public struct QuranRootLemmaModel: Hashable, Codable, Sendable, Identifiable {
    public let id: UInt32
    public let rootId: UInt32
    public let lemma: String?
    public let words: UInt32
    public let ayahs: UInt32
    public let postings: String

    public init(id: UInt32, rootId: UInt32, lemma: String?, words: UInt32, ayahs: UInt32, postings: String) {
        self.id = id
        self.rootId = rootId
        self.lemma = lemma
        self.words = words
        self.ayahs = ayahs
        self.postings = postings
    }
}

/// Target initial screen when opening `VerseActionsSheetView` (`origin/develop` `VerseActionsSheet.tsx`).
public enum VerseActionsInitialScreen: String, Hashable, Codable, Sendable {
    case hub
    case words
    case books
    case wbw
    case translation
    case tafseer
    case theme
    case similar
    case phrases
    case highlight
    case note
    case share
    case root
}

/// Complete payload opening `VerseActionsSheetView` from Mushaf long-press+drag (`.hub`)
/// or Reading List word tap/long-press (`.words`, with `wordStudyOnly: true` on unnumbered Fatiha `1:0`).
public struct VerseSelectionPayload: Identifiable, Hashable, Codable, Sendable {
    public var id: String {
        let units = unitKeys.isEmpty ? verseKey.keyString : unitKeys.joined(separator: ",")
        return "\(rewayah.rawValue):\(units):\(wordPosition ?? 0):\(initialScreen.rawValue):\(wordStudyOnly)"
    }

    public let verseKey: VerseKey
    public let wordPosition: UInt16?
    public let rewayah: RewayahId
    public let unitKeys: [String]
    public let hafsKeys: [VerseKey]
    public let rangeLabel: String
    public let initialScreen: VerseActionsInitialScreen
    public let wordStudyOnly: Bool

    public init(
        verseKey: VerseKey,
        wordPosition: UInt16? = nil,
        rewayah: RewayahId = .hafs,
        unitKeys: [String] = [],
        hafsKeys: [VerseKey] = [],
        rangeLabel: String? = nil,
        initialScreen: VerseActionsInitialScreen = .hub,
        wordStudyOnly: Bool = false
    ) {
        self.verseKey = verseKey
        self.wordPosition = wordPosition
        self.rewayah = rewayah
        // A Hafs key is not a verse of another rewayah, so only Hafs falls back to it.
        let usesHafsKey = unitKeys.isEmpty && !wordStudyOnly && rewayah == .hafs
        self.unitKeys = usesHafsKey ? [verseKey.keyString] : unitKeys
        self.hafsKeys = hafsKeys.isEmpty ? [verseKey] : hafsKeys
        self.rangeLabel = rangeLabel ?? verseKey.keyString
        self.initialScreen = initialScreen
        self.wordStudyOnly = wordStudyOnly
    }
}

/// Canonical kind for a live recitation canvas mistake mark (`recitationTap.ts` / `useRecitationMarkAnnouncements.ts`).
public enum RecitationMarkKind: String, Hashable, Codable, Sendable {
    case missed
    case wrong
    case added
}

/// Selection payload when tapping a marked recitation mistake on a Mushaf page (`markAtChar`).
public struct RecitationMistakeSelection: Identifiable, Hashable, Codable, Sendable {
    public var id: String { "\(surah):\(ayah):\(wordPosition):\(kind.rawValue)" }
    public let surah: UInt16
    public let ayah: UInt16
    /// 1-based Hafs word position within `(surah, ayah)`.
    public let wordPosition: UInt16
    public let arabicText: String
    public let kind: RecitationMarkKind
    public let status: RecitationWordMarkStatusKind
    public let confidence: Float
    /// Optional 0-based passage word index for live follow-along dismissal.
    public let wordIndex: Int?
    /// Optional total words in the ayah (for Tilawa/Hafs position parity).
    public let totalWords: UInt16?
    /// Optional persisted `RecitationLog` v4 `take_id` for post-take dismissal.
    public let takeId: String?

    public var verseKey: VerseKey { VerseKey(surah: surah, ayah: ayah) }
    public var isAddedMark: Bool { kind == .added }

    public init(
        surah: UInt16,
        ayah: UInt16,
        wordPosition: UInt16,
        arabicText: String,
        kind: RecitationMarkKind,
        confidence: Float = 1.0,
        status: RecitationWordMarkStatusKind = .mistake,
        wordIndex: Int? = nil,
        totalWords: UInt16? = nil,
        takeId: String? = nil
    ) {
        self.surah = surah
        self.ayah = ayah
        self.wordPosition = wordPosition
        self.arabicText = arabicText
        self.kind = kind
        self.confidence = confidence
        self.status = status
        self.wordIndex = wordIndex
        self.totalWords = totalWords
        self.takeId = takeId
    }
}
