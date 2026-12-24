import BayaanCoreModels

/// A Hafs verse whose words a rewayah divides between several of its own verses.
public struct SharedHafsVerse: Hashable, Sendable {
    public let hafsKey: VerseKey
    /// Every verse of the rewayah holding words of `hafsKey`, in reading order.
    public let unitKeys: [String]

    public init(hafsKey: VerseKey, unitKeys: [String]) {
        self.hafsKey = hafsKey
        self.unitKeys = unitKeys
    }

    /// "1:6 and 1:7", or "22:19, 22:20 and 22:21".
    static func list(_ keys: [String], language: LanguageCode) -> String {
        guard let last = keys.last, keys.count > 1 else { return keys.first ?? "" }
        let head = keys.dropLast().joined(separator: language == .ar ? "، " : ", ")
        return language == .ar ? "\(head) و\(last)" : "\(head) and \(last)"
    }
}

/// The translations a reading-list row of a rewayah shows (Rust `translation_parts`, RN
/// `UnitRowTranslations`): a Hafs verse's translation once, under the first row holding it, and a note
/// under every row of a Hafs verse that is divided.
struct RowTranslationParts: Equatable, Sendable {
    /// The Hafs verses whose translations the row shows.
    let ownedKeys: [VerseKey]
    /// The row's Hafs verses that other rows hold words of too; each takes a note.
    let sharedVerses: [SharedHafsVerse]

    /// `unitKey` is `nil` for the unnumbered basmala row. `units` is the row's surah in the rewayah on
    /// screen; without it (Hafs, or not read) the row shows all of `hafsKeys`.
    init(unitKey: String?, hafsKeys: [VerseKey], units: [VerseUnitModel]) {
        var owned: [VerseKey] = []
        var shared: [SharedHafsVerse] = []
        for key in hafsKeys {
            let holders = units.filter { $0.hafsKeys.contains(key.keyString) }.map(\.key)
            if holders.isEmpty || holders.first == unitKey { owned.append(key) }
            if holders.count > 1, let unitKey, holders.contains(unitKey) {
                shared.append(SharedHafsVerse(hafsKey: key, unitKeys: holders))
            }
        }
        ownedKeys = owned
        sharedVerses = shared
    }
}
