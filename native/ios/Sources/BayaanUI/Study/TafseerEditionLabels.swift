import BayaanCoreModels
import Foundation

/// How the tafsir picker orders and names the downloaded editions (`i18n/tafseer.ts`).
enum TafseerEditionLabels {
    private static let languageCodes = [
        "arabic": "ar", "bengali": "bn", "english": "en", "kurdish": "ku", "russian": "ru", "urdu": "ur",
    ]

    /// The code under `home:languages` of the catalogue's language name ("Bengali").
    static func languageCode(_ editionLanguage: String) -> String {
        let name = editionLanguage.trimmingCharacters(in: .whitespaces).lowercased()
        return languageCodes[name] ?? name
    }

    /// The editions in the reader's language first, then by name (`compareTafaseer`).
    static func ordered<Edition>(
        _ editions: [Edition],
        language: LanguageCode,
        editionLanguage: (Edition) -> String,
        name: (Edition) -> String
    ) -> [Edition] {
        let locale = Locale(identifier: language.rawValue)
        let keyed = editions.enumerated().map { index, edition in
            (
                edition: edition,
                other: languageCode(editionLanguage(edition)) != language.rawValue,
                name: name(edition),
                index: index
            )
        }
        return keyed.sorted { a, b in
            if a.other != b.other { return b.other }
            let order = a.name.compare(b.name, options: .caseInsensitive, range: nil, locale: locale)
            return order == .orderedSame ? a.index < b.index : order == .orderedAscending
        }
        .map(\.edition)
    }

    /// The chips' titles by edition id. A name that several editions share gets its language.
    static func chipTitles(_ editions: [(id: String, name: String, language: String)]) -> [String: String] {
        let uses = Dictionary(editions.map { ($0.name, 1) }, uniquingKeysWith: +)
        let titles = editions.map { edition in
            (edition.id, (uses[edition.name] ?? 0) > 1 ? "\(edition.name) · \(edition.language)" : edition.name)
        }
        return Dictionary(titles, uniquingKeysWith: { first, _ in first })
    }

    /// Whether there is another edition than the chosen one to pick.
    static func offersChoice(ids: [String], selected: String) -> Bool {
        ids.contains { $0 != selected }
    }
}
