import BayaanCoreModels
import Foundation

/// One opened result of the mushaf search, with the JSON names of the React Native app
/// (`components/mushaf/MushafSearchView.tsx` `SearchHistoryItem`): its list is kept on upgrade.
struct MushafSearchHistoryItem: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case surah, verse, page, juz
    }

    /// An ayah found by its text: the Hafs verse and the words that matched.
    struct Flash: Codable, Hashable, Sendable {
        let verseKey: String
        let positions: [UInt32]
    }

    let type: Kind
    let label: String
    var surahId: Int?
    var page: Int?
    /// A Hafs verse number.
    var verse: Int?
    var juz: Int?
    let timestamp: Int64
    /// A verse of another rewayah: its Hafs location (`"S:A"` or `"S:A:W"`), never its own number.
    var anchor: String?
    var rewayah: String?
    var flash: Flash?

    init(
        type: Kind,
        label: String,
        surahId: Int? = nil,
        page: Int? = nil,
        juz: Int? = nil,
        timestamp: Int64
    ) {
        self.type = type
        self.label = label
        self.surahId = surahId
        self.page = page
        self.juz = juz
        self.timestamp = timestamp
    }

    /// - Parameter label: names the rewayah when it is not Hafs, because the entry outlives the
    ///   rewayah on screen.
    init(target: MushafVerseTarget, label: String, flash: Flash? = nil, timestamp: Int64) {
        self.init(type: .verse, label: label, surahId: Int(target.pageVerseKey.surah), timestamp: timestamp)
        if target.rewayah == .hafs {
            verse = Int(target.ayah)
        } else {
            anchor = target.anchor
            rewayah = target.rewayah.rawValue
        }
        self.flash = flash
    }

    /// An entry in Hafs numbers has to say so when another rewayah is on screen.
    func needsHafsLabel(shown: RewayahId) -> Bool {
        type == .verse && verse != nil && anchor == nil && shown != .hafs
    }

    private func isSameResult(as other: MushafSearchHistoryItem) -> Bool {
        type == other.type
            && surahId == other.surahId
            && page == other.page
            && juz == other.juz
            && verse == other.verse
            && anchor == other.anchor
            && rewayah == other.rewayah
    }

    // MARK: - Reopening

    /// The words of `verseKey` the search that saved this entry matched.
    func flashWords(of verseKey: VerseKey) -> [UInt16] {
        guard let flash, flash.verseKey == verseKey.keyString else { return [] }
        return flash.positions.compactMap { UInt16(exactly: $0) }
    }

    enum Destination: Equatable {
        /// The Hafs verse to open and flash.
        case verse(VerseKey)
        /// The verse of the rewayah on screen, which can be a part of a Hafs verse or hold several.
        case target(MushafVerseTarget)
        /// The page of a Hafs verse, when the rewayah on screen has no verse to name there.
        case pageOfVerse(VerseKey)
        case page(UInt16)
        case surah(UInt16)
    }

    /// - Parameter units: the verses of the entry's surah in `rewayah`; empty for Hafs and while they load.
    func destination(rewayah: RewayahId, units: [VerseUnitModel]) -> Destination? {
        if let flash, !flash.positions.isEmpty, let key = try? VerseKey.parse(flash.verseKey) {
            return .verse(key)
        }
        if let position = anchorPosition {
            let target = MushafSearchVerses.hitTarget(
                verseKey: position.verseKey,
                position: UInt32(position.word ?? 1),
                rewayah: rewayah,
                units: units
            )
            return target.map { .target($0) } ?? .pageOfVerse(position.verseKey)
        }
        if let surahId, let verse, let key = try? VerseKey.parse("\(surahId):\(verse)") {
            return .verse(key)
        }
        if let page = page.flatMap({ UInt16(exactly: $0) }), page >= 1 { return .page(page) }
        if let surah = surahId.flatMap({ UInt16(exactly: $0) }), (1...114).contains(surah) {
            return .surah(surah)
        }
        return nil
    }

    /// The surah whose verses of the rewayah on screen `destination` needs.
    var anchorSurah: UInt16? {
        anchorPosition?.verseKey.surah
    }

    private var anchorPosition: VerseAnnotationAnchors.Position? {
        guard let position = anchor.flatMap({ VerseAnnotationAnchors.Position($0) }),
              (try? VerseKey.parse(position.verseKey.keyString)) != nil
        else { return nil }
        return position
    }

    // MARK: - The list, newest first

    static let preferenceKey = "mushaf-search-history"
    static let limit = 10

    static func adding(
        _ item: MushafSearchHistoryItem,
        to items: [MushafSearchHistoryItem]
    ) -> [MushafSearchHistoryItem] {
        Array(([item] + items.filter { !$0.isSameResult(as: item) }).prefix(limit))
    }

    /// Entries that cannot be read are left out.
    static func decode(_ json: String?) -> [MushafSearchHistoryItem] {
        guard let json, let entries = try? JSONDecoder().decode([Entry].self, from: Data(json.utf8)) else {
            return []
        }
        return Array(entries.compactMap(\.item).prefix(limit))
    }

    static func encode(_ items: [MushafSearchHistoryItem]) -> String? {
        (try? JSONEncoder().encode(items)).map { String(decoding: $0, as: UTF8.self) }
    }

    private struct Entry: Decodable {
        let item: MushafSearchHistoryItem?

        init(from decoder: any Decoder) throws {
            item = try? MushafSearchHistoryItem(from: decoder)
        }
    }

    static func load(from engine: any BayaanEngineProtocol) -> [MushafSearchHistoryItem] {
        decode(try? engine.getPreference(key: preferenceKey))
    }

    static func save(_ items: [MushafSearchHistoryItem], to engine: any BayaanEngineProtocol, now: Int64) {
        guard let json = encode(items) else { return }
        try? engine.setPreference(key: preferenceKey, value: json, updatedAtMs: now)
    }
}
