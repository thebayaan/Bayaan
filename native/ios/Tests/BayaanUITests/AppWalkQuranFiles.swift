// @ai-generated
import Foundation
import SQLite3
import XCTest

/// The Quran files of the repository, read by the walks themselves, so that what the screen shows is
/// compared with the bundled text and not with what the app made of it. A simulator can read them.
struct QuranFiles {
    struct Verse {
        let text: String
        /// The Hafs verses whose words this verse holds.
        let hafsAyahs: [Int]
    }

    static let wordFiles = [
        "hafs": "digital-khatt-v2", "warsh": "dk_words_warsh", "qalun": "dk_words_qaloon", "shubah": "dk_words_shouba",
        "duri": "dk_words_doori", "susi": "dk_words_soosi", "bazzi": "dk_words_bazzi", "qunbul": "dk_words_qumbul",
    ]

    private static let data = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("data")

    /// The verses of a surah in a rewayah's own numbering: the words up to each printed number.
    static func verses(ofSurah surah: Int, in rewayah: String) throws -> [Int: Verse] {
        let name = try XCTUnwrap(wordFiles[rewayah], "no words of \(rewayah)")
        let path = data.appendingPathComponent("mushaf/digitalkhatt/\(name).db").path
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2("file:\(path)?immutable=1", &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, "select ayah, text from words where surah = \(surah) order by id", -1, &statement, nil) == SQLITE_OK else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var verses: [Int: Verse] = [:]
        var words: [String] = []
        var ayahs: [Int] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let text = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? ""
            if !letters(text).isEmpty {
                words.append(text)
                let ayah = Int(sqlite3_column_int(statement, 0))
                if ayahs.last != ayah { ayahs.append(ayah) }
            }
            let digits = text.unicodeScalars.filter { arabicDigits.contains($0) }.compactMap { Int($0.value) - 0x0660 }
            guard !digits.isEmpty else { continue }
            verses[digits.reduce(0) { $0 * 10 + $1 }] = Verse(text: words.joined(separator: " "), hafsAyahs: ayahs)
            words = []
            ayahs = []
        }
        return verses
    }

    private static let arabicDigits = Unicode.Scalar(0x0660 as UInt32)! ... Unicode.Scalar(0x0669 as UInt32)!

    /// Letters and marks only: no spaces, numbers, rub and sajdah signs, nor Latin text around them.
    static func letters(_ text: String) -> String {
        var kept = String.UnicodeScalarView()
        for scalar in text.unicodeScalars
            where (0x0600...0x08FF).contains(scalar.value) && !arabicDigits.contains(scalar)
            && ![0x060C, 0x06DD, 0x06DE, 0x06E9].contains(scalar.value)
        {
            kept.append(scalar)
        }
        return String(kept)
    }

    /// Both bundled translations of a Hafs verse, as plain words: first The Clear Quran, which a new install reads.
    static func translations(of key: String) throws -> [String] {
        let saheeh = try json("SaheehInternational.translation-with-footnote-tags.json") as? [String: [String: Any]]
        return [try clearQuran(of: key), saheeh?[key]?["t"] as? String].compactMap { $0 }.map(plain)
    }

    /// The bundled Clear Quran lists the verses of the whole Quran in order.
    private static func clearQuran(of key: String) throws -> String? {
        let parts = key.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        let surahs = try json("surahData.json") as? [[String: Any]] ?? []
        let bundled = try json("clear-quran-translation.json") as? [String: Any]
        let all = bundled?["translations"] as? [[String: Any]] ?? []
        let index = surahs.prefix(parts[0] - 1).compactMap { $0["verses_count"] as? Int }.reduce(0, +) + parts[1] - 1
        return all.indices.contains(index) ? all[index]["text"] as? String : nil
    }

    static func footnotes(of key: String) throws -> [String] {
        let saheeh = try json("SaheehInternational.translation-with-footnote-tags.json") as? [String: [String: Any]]
        return ((saheeh?[key]?["f"] as? [String: String]) ?? [:]).values.map(plain)
    }

    static func transliteration(of key: String) throws -> String {
        let all = try json("transliteration.json") as? [String: [String: String]]
        return plain(all?[key]?["t"] ?? "")
    }

    /// Latin letters only, so that markup, footnote numbers and spacing do not count.
    static func latin(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.letters.contains($0) && $0.value < 0x0600 }.map(Character.init))
    }

    private static func plain(_ html: String) -> String {
        html.replacingOccurrences(of: "<sup[^>]*>.*?</sup>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }

    /// A file of the React Native app's data folder, or the native copy of one it no longer carries (vendor-data/).
    private static func json(_ name: String) throws -> Any {
        var url = data.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: url.path) {
            url = data.deletingLastPathComponent().appendingPathComponent("native/vendor-data/data/\(name)")
        }
        return try JSONSerialization.jsonObject(with: Data(contentsOf: url))
    }
}
