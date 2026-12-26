import Foundation

/// All 8 Digital Khatt Rewayat supported natively by Rust core.
public enum RewayahId: String, CaseIterable, Codable, Sendable, Identifiable {
    case hafs
    case warsh
    case qalun
    case shubah
    case duri
    case susi
    case bazzi
    case qunbul

    public var id: String { rawValue }

    public var displayNameEn: String {
        switch self {
        case .hafs: return "Hafs 'an 'Asim"
        case .warsh: return "Warsh 'an Nafi'"
        case .qalun: return "Qalun 'an Nafi'"
        case .shubah: return "Shu'bah 'an 'Asim"
        case .duri: return "Ad-Duri 'an Abi 'Amr"
        case .susi: return "As-Susi 'an Abi 'Amr"
        case .bazzi: return "Al-Bazzi 'an Ibn Kathir"
        case .qunbul: return "Qunbul 'an Ibn Kathir"
        }
    }

    public var displayNameArabic: String {
        switch self {
        case .hafs: return "حفص عن عاصم"
        case .warsh: return "ورش عن نافع"
        case .qalun: return "قالون عن نافع"
        case .shubah: return "شعبة عن عاصم"
        case .duri: return "الدوري عن أبي عمرو"
        case .susi: return "السوسي عن أبي عمرو"
        case .bazzi: return "البزي عن ابن كثير"
        case .qunbul: return "قنبل عن ابن كثير"
        }
    }
}

/// Complete 20-rewayah taxonomy entry (8 bundled + 12 taxonomy-only, `FfiRewayahTaxonomyEntry` mirror).
public struct RewayahTaxonomyEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { slug }
    public let slug: String
    public let bundledId: RewayahId?
    public let qariId: String
    public let hasTextData: Bool
    public let hasDiffData: Bool
    public let shortNameEn: String
    public let longNameEn: String
    public let shortNameArabic: String
    public let longNameArabic: String

    public init(
        slug: String,
        bundledId: RewayahId?,
        qariId: String,
        hasTextData: Bool,
        hasDiffData: Bool,
        shortNameEn: String,
        longNameEn: String,
        shortNameArabic: String,
        longNameArabic: String
    ) {
        self.slug = slug
        self.bundledId = bundledId
        self.qariId = qariId
        self.hasTextData = hasTextData
        self.hasDiffData = hasDiffData
        self.shortNameEn = shortNameEn
        self.longNameEn = longNameEn
        self.shortNameArabic = shortNameArabic
        self.longNameArabic = longNameArabic
    }
}

public struct RewayahWordDiffSpanModel: Hashable, Codable, Sendable {
    public let lineNumber: UInt8
    public let wordId: UInt32
    public let verseKey: VerseKey
    public let position: UInt16
    public let startChar: UInt32
    public let endChar: UInt32
    public let colorArgb: UInt32

    public init(
        lineNumber: UInt8,
        wordId: UInt32,
        verseKey: VerseKey,
        position: UInt16,
        startChar: UInt32,
        endChar: UInt32,
        colorArgb: UInt32
    ) {
        self.lineNumber = lineNumber
        self.wordId = wordId
        self.verseKey = verseKey
        self.position = position
        self.startChar = startChar
        self.endChar = endChar
        self.colorArgb = colorArgb
    }
}

public struct RewayahSilahSpanModel: Hashable, Codable, Sendable {
    public let lineNumber: UInt8
    public let wordId: UInt32
    public let verseKey: VerseKey
    public let position: UInt16
    public let startChar: UInt32
    public let endChar: UInt32
    public let colorArgb: UInt32

    public init(
        lineNumber: UInt8,
        wordId: UInt32,
        verseKey: VerseKey,
        position: UInt16,
        startChar: UInt32,
        endChar: UInt32,
        colorArgb: UInt32
    ) {
        self.lineNumber = lineNumber
        self.wordId = wordId
        self.verseKey = verseKey
        self.position = position
        self.startChar = startChar
        self.endChar = endChar
        self.colorArgb = colorArgb
    }
}

public struct PageRewayahDiffsModel: Hashable, Codable, Sendable {
    public let pageNumber: UInt16
    public let script: MushafScript
    public let rewayah: RewayahId
    public let diffBackgroundArgb: UInt32
    public let silahColorArgb: UInt32
    public let wordDiffs: [RewayahWordDiffSpanModel]
    public let silahSpans: [RewayahSilahSpanModel]

    public init(
        pageNumber: UInt16,
        script: MushafScript,
        rewayah: RewayahId,
        diffBackgroundArgb: UInt32 = 0x4DFF_6B35,
        silahColorArgb: UInt32 = 0xFF8A_4FFF,
        wordDiffs: [RewayahWordDiffSpanModel] = [],
        silahSpans: [RewayahSilahSpanModel] = []
    ) {
        self.pageNumber = pageNumber
        self.script = script
        self.rewayah = rewayah
        self.diffBackgroundArgb = diffBackgroundArgb
        self.silahColorArgb = silahColorArgb
        self.wordDiffs = wordDiffs
        self.silahSpans = silahSpans
    }
}

public struct VerseUnitModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(rewayah.rawValue):\(key)" }
    public let rewayah: RewayahId
    public let surah: UInt16
    public let ayah: UInt16
    public let key: String
    public let index: UInt32
    public let firstWordId: UInt32
    public let lastWordId: UInt32
    public let hafsKeys: [String]
    public let anchorKey: String

    public init(
        rewayah: RewayahId,
        surah: UInt16,
        ayah: UInt16,
        key: String,
        index: UInt32,
        firstWordId: UInt32,
        lastWordId: UInt32,
        hafsKeys: [String],
        anchorKey: String
    ) {
        self.rewayah = rewayah
        self.surah = surah
        self.ayah = ayah
        self.key = key
        self.index = index
        self.firstWordId = firstWordId
        self.lastWordId = lastWordId
        self.hafsKeys = hafsKeys
        self.anchorKey = anchorKey
    }
}

public extension Array where Element == VerseUnitModel {
    /// The verses that a stored bookmark, highlight or note marks, where `self` is its surah in the
    /// rewayah on screen (Rust `units_for_stored_verse`, RN `unitsForStoredVerse`). `"S:A"` marks every
    /// verse holding words of Hafs `S:A`; `"S:A:W"` marks the one verse it was saved on.
    func marked(byAnchor anchor: String, savedIn savedRewayah: RewayahId) -> [VerseUnitModel] {
        let parts = anchor.split(separator: ":")
        let hafsKey = parts.prefix(2).joined(separator: ":")
        let holding = filter { $0.hafsKeys.contains(hafsKey) }
        guard parts.count == 3, let word = UInt16(parts[2]), let shownRewayah = holding.first?.rewayah else {
            return holding
        }
        // Hafs has no verse for a part of `S:A`, so its page does not paint the mark (`HAFS_SHOWN_UNITS`).
        guard shownRewayah != .hafs else { return [] }
        guard savedRewayah != .hafs else { return holding }
        // Every verse after the first starts inside `S:A`, at the word of its own anchor.
        let saved = holding.lastIndex { unit in
            let start = unit.anchorKey.split(separator: ":")
            return start.count == 3 && start.prefix(2).joined(separator: ":") == hafsKey
                && (UInt16(start[2]) ?? 0) <= word
        } ?? 0
        // Where another rewayah's verse ends is not known here, so its mark runs on from `W`.
        return savedRewayah == shownRewayah ? [holding[saved]] : Array(holding[saved...])
    }
}

public struct VerseUnitSelectionModel: Hashable, Codable, Sendable {
    public let rewayah: RewayahId
    public let pageNumber: UInt16
    public let units: [VerseUnitModel]
    public let hafsKeys: [String]
    public let rangeLabel: String
    public let isUnnumberedFatihaBasmala: Bool
    public let orderedPageUnitKeys: [String]

    public var isEmpty: Bool { units.isEmpty }

    public var parsedHafsVerseKeys: [VerseKey] {
        hafsKeys.compactMap { try? VerseKey.parse($0) }
    }

    public init(
        rewayah: RewayahId,
        pageNumber: UInt16,
        units: [VerseUnitModel],
        hafsKeys: [String],
        rangeLabel: String,
        isUnnumberedFatihaBasmala: Bool,
        orderedPageUnitKeys: [String]
    ) {
        self.rewayah = rewayah
        self.pageNumber = pageNumber
        self.units = units
        self.hafsKeys = hafsKeys
        self.rangeLabel = rangeLabel
        self.isUnnumberedFatihaBasmala = isUnnumberedFatihaBasmala
        self.orderedPageUnitKeys = orderedPageUnitKeys
    }
}

public enum WordReadingGroupKindModel: String, Hashable, Codable, Sendable {
    case asHafs
    case differs
    case omitted
}

public struct WordReadingGroupModel: Hashable, Codable, Sendable {
    public let kind: WordReadingGroupKindModel
    public let text: String
    public let members: [RewayahId]

    public init(kind: WordReadingGroupKindModel, text: String, members: [RewayahId]) {
        self.kind = kind
        self.text = text
        self.members = members
    }
}

public struct MemberReadingOverrideModel: Hashable, Codable, Sendable {
    public let rewayah: RewayahId
    public let ownText: String?
    public let silahIndices: [UInt16]
    public let verseEndOverride: Int32?
    public let wordCountOverride: UInt16?

    public init(
        rewayah: RewayahId,
        ownText: String?,
        silahIndices: [UInt16],
        verseEndOverride: Int32?,
        wordCountOverride: UInt16?
    ) {
        self.rewayah = rewayah
        self.ownText = ownText
        self.silahIndices = silahIndices
        self.verseEndOverride = verseEndOverride
        self.wordCountOverride = wordCountOverride
    }
}

/// The two Hafs word slots of a reading that covers both.
public struct WordIdSpanModel: Hashable, Codable, Sendable {
    public let firstWordId: UInt32
    public let lastWordId: UInt32

    public init(firstWordId: UInt32, lastWordId: UInt32) {
        self.firstWordId = firstWordId
        self.lastWordId = lastWordId
    }
}

public struct WordReadingSlotModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { "\(verseKey.keyString):\(position)" }
    public let verseKey: VerseKey
    public let position: UInt16
    public let wordId: UInt32
    public let texts: [String]
    public let groups: [WordReadingGroupModel]
    public let memberOverrides: [MemberReadingOverrideModel]
    public let unnumberedBasmalaMembers: [RewayahId]
    /// Set when the readings cover the next word too (`wordId` is its first slot) or the previous
    /// one (`wordId` is its last).
    public let mergedSpan: WordIdSpanModel?

    public init(
        verseKey: VerseKey,
        position: UInt16,
        wordId: UInt32,
        texts: [String],
        groups: [WordReadingGroupModel],
        memberOverrides: [MemberReadingOverrideModel],
        unnumberedBasmalaMembers: [RewayahId],
        mergedSpan: WordIdSpanModel? = nil
    ) {
        self.verseKey = verseKey
        self.position = position
        self.wordId = wordId
        self.texts = texts
        self.groups = groups
        self.memberOverrides = memberOverrides
        self.unnumberedBasmalaMembers = unnumberedBasmalaMembers
        self.mergedSpan = mergedSpan
    }
}

public struct QiraatTeacherInfoModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let i18nPersonKey: String
    public let nameEn: String
    public let nameAr: String

    public init(key: String, i18nPersonKey: String, nameEn: String, nameAr: String) {
        self.key = key
        self.i18nPersonKey = i18nPersonKey
        self.nameEn = nameEn
        self.nameAr = nameAr
    }
}

public struct CanonicalRewayahEntryModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { rewayatId }
    public let slug: String
    public let rewayatId: String
    public let canonicalRewayahId: String?
    public let canonicalApiName: String
    public let displayName: String
    public let displayNameAr: String
    public let description: String
    public let teacher: String
    public let student: String
    public let aliases: [String]
    public let mushafRewayah: RewayahId?

    public init(
        slug: String,
        rewayatId: String,
        canonicalRewayahId: String?,
        canonicalApiName: String,
        displayName: String,
        displayNameAr: String,
        description: String,
        teacher: String,
        student: String,
        aliases: [String],
        mushafRewayah: RewayahId?
    ) {
        self.slug = slug
        self.rewayatId = rewayatId
        self.canonicalRewayahId = canonicalRewayahId
        self.canonicalApiName = canonicalApiName
        self.displayName = displayName
        self.displayNameAr = displayNameAr
        self.description = description
        self.teacher = teacher
        self.student = student
        self.aliases = aliases
        self.mushafRewayah = mushafRewayah
    }
}

public struct ResolvedRewayatTeacherStudentModel: Hashable, Codable, Sendable {
    public let teacher: String
    public let student: String
    public let canonicalSlug: String?
    public let canonicalRewayahId: String?
    public let displayName: String

    public init(
        teacher: String,
        student: String,
        canonicalSlug: String?,
        canonicalRewayahId: String?,
        displayName: String
    ) {
        self.teacher = teacher
        self.student = student
        self.canonicalSlug = canonicalSlug
        self.canonicalRewayahId = canonicalRewayahId
        self.displayName = displayName
    }
}

public struct AvailableRewayatChipModel: Hashable, Codable, Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let labelEn: String
    public let labelAr: String
    public let reciterCount: UInt32

    public init(key: String, labelEn: String, labelAr: String, reciterCount: UInt32) {
        self.key = key
        self.labelEn = labelEn
        self.labelAr = labelAr
        self.reciterCount = reciterCount
    }
}
