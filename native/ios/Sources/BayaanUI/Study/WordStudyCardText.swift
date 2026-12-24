import BayaanCoreModels
import Foundation

/// A word that an i'rab or morphology line quotes. Its link opens the word in Word Study.
struct StudyWordRef: Hashable, Sendable {
    private static let scheme = "bayaan-word"

    let verseKey: VerseKey
    let position: UInt16

    init(verseKey: VerseKey, position: UInt16) {
        self.verseKey = verseKey
        self.position = position
    }

    init?(url: URL) {
        let numbers = url.pathComponents.compactMap { UInt16($0) }
        guard url.scheme == Self.scheme, numbers.count == 3 else { return nil }
        self.init(verseKey: VerseKey(surah: numbers[0], ayah: numbers[1]), position: numbers[2])
    }

    var url: URL? {
        URL(string: "\(Self.scheme)://word/\(verseKey.surah)/\(verseKey.ayah)/\(position)")
    }

    /// Only a word of the selection can be opened: a listed word of the shown verse, or a word of
    /// another selected verse.
    func canOpen(shownVerse: VerseKey, positions: [UInt16], selection: [VerseKey]) -> Bool {
        verseKey == shownVerse ? positions.contains(position) : position > 0 && selection.contains(verseKey)
    }
}

/// The mushaf words that an Arabic meaning entry discusses (`spanQuote`). The book's own headword is not
/// Quran text and is never quoted.
enum GharibQuote {
    /// `nil` for an entry of one word, and when a word of the span is unknown.
    static func text(of entry: GharibEntryModel, in words: [WbwWord]) -> String? {
        guard let from = entry.wordFrom, let to = entry.wordTo, to > from else { return nil }
        var texts: [String] = []
        for position in from...to {
            guard let text = words.first(where: { $0.position == position })?.textUthmani, !text.isEmpty else {
                return nil
            }
            texts.append(text)
        }
        return texts.joined(separator: " ")
    }
}

/// The publishers that word study texts came through, which their citations name.
enum WordStudyCitation {
    /// The publisher in the app language (`pickBilingualText`); empty when the source names none.
    static func via(of source: WordStudySourceModel, isRTL: Bool) -> String {
        let via = isRTL || source.viaEn.isEmpty ? source.viaAr : source.viaEn
        return via.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The publishers of the shown Arabic meanings, each once.
    static func publishers(
        of entries: [GharibEntryModel],
        sources: [UInt32: WordStudySourceModel],
        isRTL: Bool
    ) -> [String] {
        var publishers: [String] = []
        for entry in entries {
            guard let source = sources[entry.sourceId] else { continue }
            let name = via(of: source, isRTL: isRTL)
            if !name.isEmpty, !publishers.contains(name) {
                publishers.append(name)
            }
        }
        return publishers
    }
}

/// The Word by Word options of a UI language, which the word sheets follow (`useWordGloss`).
enum WordReadingAids {
    static func of(_ language: LanguageCode, engine: (any BayaanEngineProtocol)?) -> ReadingAidsSettingsModel {
        guard let engine else {
            let shown = language != .ar
            return ReadingAidsSettingsModel(
                showTranslation: shown,
                showTransliteration: false,
                wbwShowTranslation: shown,
                wbwShowTransliteration: false
            )
        }
        return (try? engine.getReadingAidsForLanguage(language))
            ?? engine.defaultReadingAidsForLanguage(language)
    }
}
