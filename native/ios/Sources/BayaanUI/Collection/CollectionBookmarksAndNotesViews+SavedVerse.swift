import BayaanCoreModels
import Foundation
import Observation

// How a bookmark or note row is named, previewed and opened in the rewayah it was saved in
// (`services/verse-annotations/unitAnnotations.ts`). Rows store Hafs anchors: `S:A` names every
// verse holding words of that Hafs verse, `S:A:W` only the verse holding that word.

/// What a bookmark or note row stores about its verse(s).
internal struct SavedVerseRef: Hashable, Sendable {
    let surahNumber: UInt16
    let ayahNumber: UInt16
    let verseKey: String
    let verseKeys: [String]
    let rewayahId: RewayahId

    init(surahNumber: UInt16, ayahNumber: UInt16, verseKey: String, verseKeys: [String] = [], rewayahId: RewayahId) {
        self.surahNumber = surahNumber
        self.ayahNumber = ayahNumber
        self.verseKey = verseKey
        self.verseKeys = verseKeys
        self.rewayahId = rewayahId
    }

    init(bookmark: FlatBookmarkModel) {
        self.init(
            surahNumber: bookmark.surahNumber,
            ayahNumber: bookmark.ayahNumber,
            verseKey: bookmark.verseKey,
            rewayahId: bookmark.rewayahId
        )
    }

    init(note: MultiVerseNoteModel) {
        self.init(
            surahNumber: note.surahNumber,
            ayahNumber: note.ayahNumber,
            verseKey: note.verseKey,
            verseKeys: note.verseKeys,
            rewayahId: note.rewayahId
        )
    }

    var anchors: [SavedVerseAnchor] {
        (verseKeys.isEmpty ? [verseKey] : verseKeys).compactMap(SavedVerseAnchor.init(key:))
    }

    /// The Hafs verses a Hafs row names, without repeats.
    var hafsVerseKeys: [VerseKey] {
        let named = verseKeys.count > 1 ? SavedVerseAnchor.hafsVerseKeys(of: anchors) : []
        return named.isEmpty ? [VerseKey(surah: surahNumber, ayah: ayahNumber)] : named
    }
}

/// A stored `S:A` or `S:A:W` key (`parseAnchorKey`).
internal struct SavedVerseAnchor: Hashable, Sendable {
    let surah: UInt16
    let ayah: UInt16
    /// `nil` for a bare `S:A` key.
    let word: UInt16?

    init?(key: String) {
        let parts = key.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              let surah = UInt16(parts[0]), (1 ... 114).contains(surah),
              let ayah = UInt16(parts[1]), ayah >= 1
        else { return nil }
        if parts.count == 3 {
            guard let word = UInt16(parts[2]), word >= 1 else { return nil }
            self.word = word
        } else {
            self.word = nil
        }
        self.surah = surah
        self.ayah = ayah
    }

    static func hafsVerseKeys(of anchors: [SavedVerseAnchor]) -> [VerseKey] {
        var seen = Set<VerseKey>()
        return anchors
            .map { VerseKey(surah: $0.surah, ayah: $0.ayah) }
            .filter { seen.insert($0).inserted }
    }
}

/// One verse of a rewayah in its own numbering, reduced to what a saved row needs.
internal struct SavedVerseUnit: Hashable, Sendable {
    let surah: UInt16
    let ayah: UInt16
    let hafsKeys: [String]
    let hafsAnchor: SavedVerseAnchor
    let text: String

    init(surah: UInt16, ayah: UInt16, hafsKeys: [String], hafsAnchor: SavedVerseAnchor, text: String) {
        self.surah = surah
        self.ayah = ayah
        self.hafsKeys = hafsKeys
        self.hafsAnchor = hafsAnchor
        self.text = text
    }

    /// `nil` for the unnumbered Fatiha basmala, which no saved row can name as a verse.
    init?(_ row: PlayerRewayahVerseModel) {
        guard !row.isUnnumberedBasmala,
              let ayah = row.rewayahAyah,
              let anchor = row.hafsAnchor.flatMap(SavedVerseAnchor.init(key:))
        else { return nil }
        self.init(
            surah: row.verseKey.surah,
            ayah: ayah,
            hafsKeys: row.hafsKeys,
            hafsAnchor: anchor,
            text: row.arabicText
        )
    }

    /// The verse text followed by its own end marker (`arabicText` carries none).
    var textWithMarker: String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\u{06DD}") else { return trimmed }
        return "\(trimmed) \u{06DD}\(MushafMetadata.toEasternArabicDigits(Int(ayah)))"
    }
}

/// How a saved row reads in its rewayah (`SavedVerseRowDescription`).
internal enum SavedVerseRowDescription: Equatable, Sendable {
    case hafs
    /// The rewayah's verses are not loaded yet: show no number rather than a Hafs one.
    case loading
    case units(label: String, firstAyah: UInt16, text: String)
    /// No verse of the rewayah matches: named by its Hafs reference, marked as such.
    case unnumbered(hafsReference: String, hafsKeys: [VerseKey])

    /// `units` returns a surah's verses in reading order, `nil` while they are loading and `[]`
    /// when they could not be read.
    static func describe(_ ref: SavedVerseRef, units: (UInt16) -> [SavedVerseUnit]?) -> SavedVerseRowDescription {
        guard ref.rewayahId != .hafs else { return .hafs }
        let anchors = ref.anchors
        var picked: [SavedVerseUnit] = []
        for surah in Set(anchors.map(\.surah)).sorted() {
            guard let rows = units(surah) else { return .loading }
            guard !rows.isEmpty else { return unnumbered(ref, anchors: anchors) }
            var indices = Set<Int>()
            for anchor in anchors where anchor.surah == surah {
                indices.formUnion(matchingIndices(of: anchor, in: rows))
            }
            picked += indices.sorted().map { rows[$0] }
        }
        guard let first = picked.first, let last = picked.last else {
            return unnumbered(ref, anchors: anchors)
        }
        return .units(
            label: rangeLabel(from: (first.surah, first.ayah), to: (last.surah, last.ayah)),
            firstAyah: first.ayah,
            text: picked.map(\.textWithMarker).filter { !$0.isEmpty }.joined(separator: " ")
        )
    }

    static func rangeLabel(from first: (surah: UInt16, ayah: UInt16), to last: (surah: UInt16, ayah: UInt16)) -> String {
        guard first.surah == last.surah else {
            return "\(first.surah):\(first.ayah) - \(last.surah):\(last.ayah)"
        }
        guard first.ayah != last.ayah else { return "\(first.surah):\(first.ayah)" }
        return "\(first.surah):\(first.ayah)-\(last.ayah)"
    }

    private static func matchingIndices(of anchor: SavedVerseAnchor, in rows: [SavedVerseUnit]) -> [Int] {
        let hafsKey = "\(anchor.surah):\(anchor.ayah)"
        let holding = rows.indices.filter { rows[$0].hafsKeys.contains(hafsKey) }
        guard let word = anchor.word else { return holding }
        // The verse holding the word is the last one that starts at or before it.
        let match = holding.last(where: { index in
            let start = rows[index].hafsAnchor
            return (start.ayah, start.word ?? 1) <= (anchor.ayah, word)
        })
        return match.map { [$0] } ?? []
    }

    private static func unnumbered(_ ref: SavedVerseRef, anchors: [SavedVerseAnchor]) -> SavedVerseRowDescription {
        guard let first = anchors.first, let last = anchors.last else {
            return .unnumbered(
                hafsReference: "\(ref.surahNumber):\(ref.ayahNumber)",
                hafsKeys: [VerseKey(surah: ref.surahNumber, ayah: ref.ayahNumber)]
            )
        }
        return .unnumbered(
            hafsReference: rangeLabel(from: (first.surah, first.ayah), to: (last.surah, last.ayah)),
            hafsKeys: SavedVerseAnchor.hafsVerseKeys(of: anchors)
        )
    }

    // MARK: Labels

    /// Verse label with localized digits (`savedVerseLabel`); `nil` while loading.
    func label(hafsLabel: String, engine: any BayaanEngineProtocol, language: LanguageCode) -> String? {
        switch self {
        case .hafs:
            return engine.localizeDigits(language: language, text: hafsLabel)
        case .loading:
            return nil
        case let .units(label, _, _):
            return engine.localizeDigits(language: language, text: label)
        case let .unnumbered(hafsReference, _):
            return CollectionCategoryKind.tWith(
                engine,
                "sheets:irab.hafsVerse",
                params: [TranslationParam(key: "verse", value: hafsReference)],
                fallback: "Hafs {{verse}}",
                arFallback: "حفص {{verse}}",
                language: language
            )
        }
    }

    /// Options-sheet subtitle, "Ayah N" of the first verse (`savedVerseSubtitle`); `nil` while loading.
    func subtitle(hafsAyah: UInt16, engine: any BayaanEngineProtocol, language: LanguageCode) -> String? {
        let ayah: UInt16
        switch self {
        case .hafs:
            ayah = hafsAyah
        case let .units(_, firstAyah, _):
            ayah = firstAyah
        case .loading, .unnumbered:
            return label(hafsLabel: "", engine: engine, language: language)
        }
        return CollectionCategoryKind.tWith(
            engine,
            "common:labels.ayahNumber",
            params: [TranslationParam(key: "number", value: "\(ayah)")],
            fallback: "Ayah {{number}}",
            arFallback: "آية {{number}}",
            language: language
        )
    }
}

/// Old name, still used by `QuickJumpBookmarkChips`.
internal typealias SavedVerseDescription = SavedVerseRowDescription

/// What opening a saved row asks of the Mushaf (`savedVerseRouteParams`).
public struct SavedVerseOpenRequest: Hashable, Sendable {
    /// Hafs verse of the row's anchor.
    public let verseKey: VerseKey
    /// The stored `S:A` / `S:A:W` anchor of a non-Hafs row, `nil` for a Hafs one. Its word part only
    /// tells the parts of a split verse apart: do not pass it as `MushafDeepLinkTarget.anchor`,
    /// which would open Word Study on that word.
    public let anchor: String?
    /// The rewayah the row was saved in, which the reader restores.
    public let rewayahId: RewayahId

    internal init(_ ref: SavedVerseRef) {
        self.verseKey = VerseKey(surah: ref.surahNumber, ayah: ref.ayahNumber)
        self.anchor = ref.rewayahId == .hafs ? nil : ref.verseKey
        self.rewayahId = ref.rewayahId
    }
}

/// Loads the rewayah verses a list of saved rows needs, off the main thread and once per surah.
@MainActor
@Observable
internal final class SavedVerseStore {
    internal struct SurahKey: Hashable, Sendable {
        let rewayah: RewayahId
        let surah: UInt16
    }

    private struct TextKey: Hashable {
        let rewayah: RewayahId
        let verseKeys: [VerseKey]
    }

    private var unitsBySurah: [SurahKey: [SavedVerseUnit]] = [:]
    @ObservationIgnored private var hafsKeyedTexts: [TextKey: String] = [:]

    init() {}

    nonisolated static func neededSurahs(for refs: [SavedVerseRef]) -> Set<SurahKey> {
        var needed = Set<SurahKey>()
        for ref in refs where ref.rewayahId != .hafs {
            for anchor in ref.anchors {
                needed.insert(SurahKey(rewayah: ref.rewayahId, surah: anchor.surah))
            }
        }
        return needed
    }

    func load(_ needed: Set<SurahKey>, engine: any BayaanEngineProtocol) async {
        // An empty entry is a failed read: try it again when the screen comes back.
        for key in needed where unitsBySurah[key]?.isEmpty ?? true {
            let units = await Task.detached(priority: .userInitiated) {
                let rows = (try? engine.playerRewayahSurahVerses(rewayah: key.rewayah, surah: key.surah)) ?? []
                return rows.compactMap { SavedVerseUnit($0) }
            }.value
            guard !Task.isCancelled else { return }
            unitsBySurah[key] = units
        }
    }

    func description(of ref: SavedVerseRef) -> SavedVerseRowDescription {
        .describe(ref) { unitsBySurah[SurahKey(rewayah: ref.rewayahId, surah: $0)] }
    }

    /// Preview text of a row, each verse with its end marker; `nil` while loading, empty when the
    /// row's rewayah has no text for it.
    func previewText(
        for ref: SavedVerseRef,
        description: SavedVerseRowDescription,
        engine: any BayaanEngineProtocol
    ) -> String? {
        switch description {
        case .loading:
            return nil
        case let .units(_, _, text):
            return text
        case .hafs:
            return hafsKeyedText(TextKey(rewayah: .hafs, verseKeys: ref.hafsVerseKeys), engine: engine)
        case let .unnumbered(_, hafsKeys):
            return hafsKeyedText(TextKey(rewayah: ref.rewayahId, verseKeys: hafsKeys), engine: engine)
        }
    }

    private func hafsKeyedText(_ key: TextKey, engine: any BayaanEngineProtocol) -> String {
        if let cached = hafsKeyedTexts[key] { return cached }
        let text = Self.verseTexts(engine: engine, rewayah: key.rewayah, verseKeys: key.verseKeys)
        if !text.isEmpty { hafsKeyedTexts[key] = text }
        return text
    }

    /// Text of Hafs-keyed verses in `rewayah`, end markers included, never in another rewayah.
    nonisolated static func verseTexts(
        engine: any BayaanEngineProtocol,
        rewayah: RewayahId,
        verseKeys: [VerseKey]
    ) -> String {
        verseKeys.compactMap { verseKey -> String? in
            let candidates: [() -> String?] = [
                { try? engine.verseShareText(rewayah: rewayah, verseKey: verseKey) },
                { try? engine.verseArabicText(rewayah: rewayah, verseKey: verseKey) },
                {
                    // The word-by-word text is Hafs.
                    guard rewayah == .hafs else { return nil }
                    return engine.wbwForVerse(verseKey: verseKey, language: nil)
                        .map(\.textUthmani)
                        .joined(separator: " ")
                },
            ]
            for candidate in candidates {
                let text = (candidate() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { return text }
            }
            return nil
        }
        .joined(separator: " ")
    }
}
