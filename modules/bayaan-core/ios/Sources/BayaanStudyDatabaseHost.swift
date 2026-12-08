import AVFoundation
import Foundation
import SQLite3
import SwiftUI

// MARK: - Study Models

struct BayaanDKWord: Identifiable, Hashable {
    let id: Int
    let verseKey: String
    let surah: Int
    let ayah: Int
    let position: Int
    let text: String
}

struct BayaanWBWWord: Identifiable, Hashable {
    var id: String { "\(verseKey):\(position)" }
    let verseKey: String
    let position: Int
    let textUthmani: String
    let textIndopak: String
    let translation: String
    let transliteration: String
    let audioUrl: String
}

enum BayaanIrabKind: String, Hashable {
    case prefix = "p"
    case stem = "s"
    case suffix = "x"
    case implied = "i"
    case phrase = "h"
    case alt = "a"

    var badgeLabel: String {
        switch self {
        case .prefix: return "Prefix"
        case .stem: return "Stem"
        case .suffix: return "Suffix"
        case .implied: return "Implied"
        case .phrase: return "Phrase"
        case .alt: return "Alternative"
        }
    }
}

struct BayaanIrabEntry: Identifiable, Hashable {
    let id = UUID()
    let kind: BayaanIrabKind
    let label: String
    let text: String
    let spanFrom: String?
    let spanTo: String?
}

struct BayaanMorphFact: Identifiable, Hashable {
    var id: String { "\(label)|\(value)" }
    let label: String
    let value: String
}

struct BayaanWordIrab: Hashable {
    let position: Int
    let entries: [BayaanIrabEntry]
    let agreed: Bool
    let morph: [BayaanMorphFact]
}

struct BayaanIrabBookPassage: Identifiable, Hashable {
    let id: String
    let bookId: Int
    let bookNameAr: String
    let authorAr: String
    let part: String
    let page: String
    let text: String
    let verseKey: String
}

struct BayaanGharibEntry: Identifiable, Hashable {
    let id: String
    let verseKey: String
    let ord: Int
    let wordFrom: Int?
    let wordTo: Int?
    let headword: String
    let gloss: String
    let note: String
    let sourceNameAr: String
    let sourceNameEn: String
    let authorAr: String
    let authorEn: String
    let part: String
    let page: String
}

struct BayaanRasmNote: Identifiable, Hashable {
    let id = UUID()
    let kind: String // hadhf, ziyada, badal, hamz, wasl, fasl
    let standard: String
    let mushaf: String
    let markFrom: Int?
    let markTo: Int?
    let basis: String
}

struct BayaanWordRasm: Identifiable, Hashable {
    var id: String { "\(verseKey):\(wordFrom)-\(wordTo)" }
    let verseKey: String
    let wordFrom: Int
    let wordTo: Int
    let imlaei: String
    let notes: [BayaanRasmNote]
    let reviewed: Bool
    let sourceNameEn: String
    let sourceNameAr: String
}

struct BayaanReadingMember: Identifiable, Hashable {
    var id: String { rewayahId }
    let rewayahId: String
    let ownText: String?
    let category: String? // "major" | "mukhtalif"
    let silahChars: [Int]
    let verseEnd: Int?
    let wordCount: Int?
}

struct BayaanReadingGroup: Identifiable, Hashable {
    let id = UUID()
    let kind: String // "asHafs" | "differs" | "notRead"
    let text: String
    let members: [BayaanReadingMember]
}

struct BayaanWordReadings: Hashable {
    let verseKey: String
    let positions: [Int]
    let hafsText: String?
    let groups: [BayaanReadingGroup]
    let alike: Bool
    let basmalaUnnumberedIn: [String]
}

struct BayaanStudyWordItem: Identifiable, Hashable {
    var id: String { "\(verseKey):\(position)" }
    let verseKey: String
    let surah: Int
    let ayah: Int
    let position: Int // 1-based WBW/I'rab numbering
    let dkPositions: [Int]
    let text: String // Mushaf DK text (waqf stripped for quotes; raw for display)
    let displayText: String
    let wbw: BayaanWBWWord?
    let irab: BayaanWordIrab?
}

struct BayaanThemeInfo: Identifiable, Hashable {
    var id: String { "\(surah):\(ayahFrom)-\(ayahTo):\(theme)" }
    let theme: String
    let surah: Int
    let ayahFrom: Int
    let ayahTo: Int
    let keywords: String
    let totalAyahs: Int
}

struct BayaanSimilarVerse: Identifiable, Hashable {
    var id: String { "\(verseKey)->\(matchedVerseKey)" }
    let verseKey: String
    let matchedVerseKey: String
    let matchedWordsCount: Int
    let coverage: Int
    let score: Int
    let arabicText: String
    let pageNumber: Int
}

struct BayaanSharedPhraseMatch: Identifiable, Hashable {
    var id: String { "\(phraseId):\(verseKey):\(wordFrom)" }
    let phraseId: Int
    let verseKey: String
    let wordFrom: Int
    let wordTo: Int
    let arabicText: String
    let pageNumber: Int
}

struct BayaanSharedPhraseGroup: Identifiable, Hashable {
    var id: Int { phraseId }
    let phraseId: Int
    let sourceVerse: String
    let sourceFrom: Int
    let sourceTo: Int
    let surahCount: Int
    let ayahCount: Int
    let matchCount: Int
    let phraseText: String
    let matches: [BayaanSharedPhraseMatch]
}

struct BayaanTranslationEdition: Identifiable, Hashable {
    var id: String { identifier }
    let identifier: String
    let name: String
    let language: String
    let isRTL: Bool
}

struct BayaanTranslationEntry: Hashable {
    let verseKey: String
    let editionName: String
    let text: String
    let footnotes: [String: String]
    let isRTL: Bool
}

struct BayaanTafseerEdition: Identifiable, Hashable {
    var id: String { identifier }
    let identifier: String
    let name: String
    let language: String
    let isRTL: Bool
}

struct BayaanTafseerEntry: Hashable {
    let verseKey: String
    let editionId: String
    let editionName: String
    let html: String
    let groupVerseKey: String?
    let fromAyah: Int?
    let toAyah: Int?
    let isRTL: Bool
}

enum BayaanIrabTextToken: Identifiable, Hashable {
    case text(id: Int, content: String)
    case ref(id: Int, verseKey: String, position: Int)

    var id: Int {
        switch self {
        case .text(let i, _), .ref(let i, _, _): return i
        }
    }
}

// MARK: - Static Reference Helpers

enum BayaanRewayahLabels {
    static let readingsOrder: [String] = [
        "hafs",
        "shubah",
        "al-bazzi",
        "qunbul",
        "warsh",
        "qalun",
        "al-duri-abi-amr",
        "al-susi",
    ]

    static let wholeWordCategory: [String: String] = [
        "shubah": "major",
        "al-bazzi": "major",
        "qunbul": "major",
        "warsh": "mukhtalif",
        "qalun": "mukhtalif",
        "al-duri-abi-amr": "mukhtalif",
        "al-susi": "mukhtalif",
    ]

    static func shortLabel(_ id: String) -> String {
        switch id {
        case "hafs": return "Hafs"
        case "shubah": return "Shu'bah"
        case "al-bazzi": return "Al-Bazzi"
        case "qunbul": return "Qunbul"
        case "warsh": return "Warsh"
        case "qalun": return "Qalun"
        case "al-duri-abi-amr": return "Al-Duri"
        case "al-susi": return "Al-Susi"
        default: return id.capitalized
        }
    }

    static func dbFilename(for rewayah: String) -> String {
        switch rewayah {
        case "warsh": return "dk_words_warsh.db"
        case "qalun": return "dk_words_qaloon.db"
        case "shubah": return "dk_words_shouba.db"
        case "al-bazzi": return "dk_words_bazzi.db"
        case "qunbul": return "dk_words_qumbul.db"
        case "al-duri-abi-amr": return "dk_words_doori.db"
        case "al-susi": return "dk_words_soosi.db"
        default: return "digital-khatt-v2.db"
        }
    }

    static func dkFontPostScriptName(for script: String?) -> String {
        switch script {
        case "indopak", "dk_indopak": return "DigitalKhattIndoPakRegular"
        case "madani_1405", "dk_v1": return "DigitalKhattOldMadinaRegular"
        default: return "DigitalKhattNewMadinaRegular"
        }
    }
}

// MARK: - Native Word Audio Player

@MainActor
final class BayaanWordAudioPlayer: ObservableObject {
    static let shared = BayaanWordAudioPlayer()

    @Published var playingKey: String?
    @Published var loadingKey: String?

    private var player: AVPlayer?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?

    private init() {}

    func togglePlay(verseKey: String, position: Int) {
        let key = "\(verseKey):\(position)"
        if playingKey == key || loadingKey == key {
            stop()
            return
        }
        guard let url = Self.audioURL(verseKey: verseKey, position: position) else { return }
        stop()

        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {}

        loadingKey = key
        let item = AVPlayerItem(url: url)
        let avPlayer = AVPlayer(playerItem: item)
        self.player = avPlayer

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor [weak self] in
                guard let self, self.loadingKey == key else { return }
                switch observed.status {
                case .readyToPlay:
                    self.loadingKey = nil
                    self.playingKey = key
                case .failed:
                    self.stop()
                default:
                    break
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.playingKey == key else { return }
                self.stop()
            }
        }

        avPlayer.play()
    }

    func stop() {
        statusObservation?.invalidate()
        statusObservation = nil
        if let obs = endObserver {
            NotificationCenter.default.removeObserver(obs)
            endObserver = nil
        }
        player?.pause()
        player = nil
        playingKey = nil
        loadingKey = nil
    }

    static func audioURL(verseKey: String, position: Int) -> URL? {
        let parts = verseKey.split(separator: ":")
        guard parts.count == 2,
              let s = Int(parts[0]),
              let a = Int(parts[1]),
              s >= 1, s <= 114, a >= 1, position >= 1
        else { return nil }
        let file = String(format: "%03d_%03d_%03d.mp3", s, a, position)
        return URL(string: "https://audio.qurancdn.com/wbw/\(file)")
    }
}

// MARK: - Native Read-Only C SQLite Study Database Host

final class BayaanStudyDatabaseHost {
    static let shared = BayaanStudyDatabaseHost()

    private let lock = NSRecursiveLock()
    private var openDbs: [String: OpaquePointer] = [:]

    private var cachedIrabTexts: [String]?
    private var cachedIrabBooks: [Int: (nameAr: String, authorAr: String)]?
    private var cachedGharibSources: [Int: (nameAr: String, nameEn: String, authorAr: String, authorEn: String)]?
    private var cachedRasmSource: (nameAr: String, nameEn: String)?
    private var cachedSaheeh: [String: (text: String, footnotes: [String: String])]?
    private var cachedClearQuran: [String]?
    private var cachedSurahOffsets: [Int]? // cumulative verse count before surah (1-based)
    private var cachedSurahMetas: [SurahMeta]?
    private var cachedVerseToPage: [String: Int]?
    private var cachedPageLineCounts: [Int: Int]?

    private static let wbwJoinedWords: [String: Int] = [
        "2:181": 3,
        "8:6": 4,
        "13:37": 8,
    ]

    private init() {}

    deinit {
        for (_, db) in openDbs {
            sqlite3_close(db)
        }
    }

    // MARK: - Path Resolution & Lazy Open

    private func resolveBundledFile(candidates: [String]) -> String? {
        let fm = FileManager.default
        if let coreDir = BayaanCoreEngineHost.shared.assetsDirectoryURL() {
            for rel in candidates {
                let p = coreDir.appendingPathComponent(rel).path
                if fm.fileExists(atPath: p) { return p }
            }
        }
        if let mainRes = Bundle.main.resourceURL {
            for rel in candidates {
                let p = mainRes.appendingPathComponent(rel).path
                if fm.fileExists(atPath: p) { return p }
            }
        }
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            for rel in candidates {
                let p = docs.appendingPathComponent(rel).path
                if fm.fileExists(atPath: p) { return p }
            }
        }
        return nil
    }

    private func openReadOnly(key: String, candidates: [String]) -> OpaquePointer? {
        lock.lock()
        defer { lock.unlock() }
        if let existing = openDbs[key] { return existing }
        guard let path = resolveBundledFile(candidates: candidates) else { return nil }
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK, let opened = db {
            openDbs[key] = opened
            return opened
        }
        if let db { sqlite3_close(db) }
        return nil
    }

    private func openDynamicDocDb(name: String) -> OpaquePointer? {
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let path = docs.appendingPathComponent("SQLite/\(name)").path
        guard fm.fileExists(atPath: path) else { return nil }
        var db: OpaquePointer?
        if sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK {
            return db
        }
        if let db { sqlite3_close(db) }
        return nil
    }

    // MARK: - Text Helpers

    static func dkPositions(forWbwPosition position: Int, inVerse verseKey: String) -> [Int] {
        guard let joined = wbwJoinedWords[verseKey] else { return [position] }
        if position < joined { return [position] }
        if position == joined { return [joined, joined + 1] }
        return [position + 1]
    }

    static func quotableWord(_ raw: String) -> String {
        // Strip waqf marks U+06D6..U+06DB, rub el hizb U+06DE, sajdah U+06E9, end of ayah U+06DD + digits
        var scalars = String.UnicodeScalarView()
        for sc in raw.unicodeScalars {
            let v = sc.value
            if (v >= 0x06D6 && v <= 0x06DB) || v == 0x06DD || v == 0x06DE || v == 0x06E9 {
                continue
            }
            if v >= 0x0660 && v <= 0x0669 { continue }
            scalars.append(sc)
        }
        return String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func splitIrabRefs(_ text: String, verseKey: String) -> [BayaanIrabTextToken] {
        guard let regex = try? NSRegularExpression(pattern: "\\{\\{(?:(\\d+):(\\d+):)?(\\d+)\\}\\}") else {
            return [.text(id: 0, content: text)]
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        if matches.isEmpty {
            return [.text(id: 0, content: text)]
        }
        var out: [BayaanIrabTextToken] = []
        var cursor = 0
        var nextId = 0
        for m in matches {
            if m.range.location > cursor {
                let chunk = ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
                out.append(.text(id: nextId, content: chunk))
                nextId += 1
            }
            let targetVK: String
            if m.range(at: 1).location != NSNotFound && m.range(at: 2).location != NSNotFound {
                targetVK = "\(ns.substring(with: m.range(at: 1))):\(ns.substring(with: m.range(at: 2)))"
            } else {
                targetVK = verseKey
            }
            let pos = Int(ns.substring(with: m.range(at: 3))) ?? 1
            out.append(.ref(id: nextId, verseKey: targetVK, position: pos))
            nextId += 1
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length {
            out.append(.text(id: nextId, content: ns.substring(from: cursor)))
        }
        return out
    }

    // MARK: - Surahs & Verse-to-Page Lookup

    func allSurahs() -> [SurahMeta] {
        lock.lock()
        if let cached = cachedSurahMetas {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let list = (try? BayaanCoreEngineHost.shared.ensureEngine()?.surahs()) ?? []
        lock.lock()
        if !list.isEmpty { cachedSurahMetas = list }
        lock.unlock()
        return list
    }

    func surahNameEnglish(_ surahNumber: Int) -> String {
        let list = allSurahs()
        if let found = list.first(where: { Int($0.id) == surahNumber }) {
            return found.name
        }
        return "Surah \(surahNumber)"
    }

    func surahAyahCount(_ surahNumber: Int) -> Int {
        let list = allSurahs()
        if let found = list.first(where: { Int($0.id) == surahNumber }) {
            return Int(found.versesCount)
        }
        return 7
    }

    func verseIndex(for verseKey: String) -> Int? {
        let parts = verseKey.split(separator: ":")
        guard parts.count == 2, let s = Int(parts[0]), let a = Int(parts[1]), s >= 1, s <= 114 else {
            return nil
        }
        let offsets = surahStartOffsets()
        guard s < offsets.count else { return nil }
        return offsets[s] + (a - 1)
    }

    func verseKey(forVerseIndex index: Int) -> String? {
        guard index >= 0, index < 6236 else { return nil }
        let offsets = surahStartOffsets()
        guard offsets.count >= 115 else { return nil }
        var lo = 1
        var hi = 114
        while lo <= hi {
            let mid = (lo + hi) / 2
            let start = offsets[mid]
            let nextStart = mid < 114 ? offsets[mid + 1] : 6236
            if index < start {
                hi = mid - 1
            } else if index >= nextStart {
                lo = mid + 1
            } else {
                return "\(mid):\(index - start + 1)"
            }
        }
        return nil
    }

    private func surahStartOffsets() -> [Int] {
        lock.lock()
        if let cached = cachedSurahOffsets {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let surahs = allSurahs()
        var offsets: [Int] = [0]
        var acc = 0
        for meta in surahs {
            offsets.append(acc)
            acc += Int(meta.versesCount)
        }
        lock.lock()
        if offsets.count >= 115 {
            cachedSurahOffsets = offsets
        }
        lock.unlock()
        return offsets
    }

    /// Decodes `quran-search-v1.db` base-36 delta postings into `(verseIndex, wordPosition)` pairs.
    static func decodePostings(_ text: String) -> [(verseIndex: Int, position: Int)] {
        guard !text.isEmpty else { return [] }
        var out: [(Int, Int)] = []
        var code = 0
        for part in text.split(separator: ",") {
            guard let delta = Int(part, radix: 36) else { continue }
            code += delta
            let slot = code / 32
            let verseIndex = slot / 256
            let position = slot % 256
            out.append((verseIndex, position))
        }
        return out
    }

    func pageForVerse(_ verseKey: String) -> Int {
        lock.lock()
        if let cached = cachedVerseToPage?[verseKey] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        // Fast SQLite lookup via digital-khatt-15-lines.db + digital-khatt-v2.db word id
        let parts = verseKey.split(separator: ":")
        guard parts.count == 2, let s = Int(parts[0]), let a = Int(parts[1]) else { return 1 }

        if let wordsDb = openReadOnly(
            key: "dk_hafs",
            candidates: [
                "databases/mushaf/digitalkhatt/digital-khatt-v2.db",
                "assets/data/mushaf/digitalkhatt/digital-khatt-v2.db",
            ]
        ),
        let linesDb = openReadOnly(
            key: "dk_15lines",
            candidates: [
                "databases/mushaf/digitalkhatt/digital-khatt-15-lines.db",
                "assets/data/mushaf/digitalkhatt/digital-khatt-15-lines.db",
            ]
        ) {
            var wordId: Int32 = -1
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(wordsDb, "SELECT id FROM words WHERE surah = ? AND ayah = ? ORDER BY word ASC LIMIT 1", -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int(stmt, 1, Int32(s))
                sqlite3_bind_int(stmt, 2, Int32(a))
                if sqlite3_step(stmt) == SQLITE_ROW {
                    wordId = sqlite3_column_int(stmt, 0)
                }
                sqlite3_finalize(stmt)
            }
            if wordId > 0 {
                var lStmt: OpaquePointer?
                if sqlite3_prepare_v2(linesDb, "SELECT page_number FROM pages WHERE first_word_id <= ? AND last_word_id >= ? LIMIT 1", -1, &lStmt, nil) == SQLITE_OK {
                    sqlite3_bind_int(lStmt, 1, wordId)
                    sqlite3_bind_int(lStmt, 2, wordId)
                    if sqlite3_step(lStmt) == SQLITE_ROW {
                        let page = Int(sqlite3_column_int(lStmt, 0))
                        sqlite3_finalize(lStmt)
                        lock.lock()
                        if cachedVerseToPage == nil { cachedVerseToPage = [:] }
                        cachedVerseToPage?[verseKey] = page
                        lock.unlock()
                        return page
                    }
                    sqlite3_finalize(lStmt)
                }
            }
        }
        return 1
    }

    func pageForVerse(verseKey: String) -> Int? {
        let p = pageForVerse(verseKey)
        return p >= 1 ? p : nil
    }

    func startPageForSurah(_ surah: Int) -> Int {
        pageForVerse("\(max(1, min(114, surah))):1")
    }

    func firstVerseOnPage(_ page: Int) -> String? {
        let clamped = max(1, min(604, page))
        guard let linesDb = openReadOnly(
            key: "dk_15lines",
            candidates: [
                "databases/mushaf/digitalkhatt/digital-khatt-15-lines.db",
                "assets/data/mushaf/digitalkhatt/digital-khatt-15-lines.db",
            ]
        ),
        let wordsDb = openReadOnly(
            key: "dk_hafs",
            candidates: [
                "databases/mushaf/digitalkhatt/digital-khatt-v2.db",
                "assets/data/mushaf/digitalkhatt/digital-khatt-v2.db",
            ]
        ) else { return nil }

        var firstWordId: Int32 = -1
        var lStmt: OpaquePointer?
        if sqlite3_prepare_v2(linesDb, "SELECT first_word_id FROM pages WHERE page_number = ? AND first_word_id IS NOT NULL ORDER BY line_number ASC LIMIT 1", -1, &lStmt, nil) == SQLITE_OK {
            sqlite3_bind_int(lStmt, 1, Int32(clamped))
            if sqlite3_step(lStmt) == SQLITE_ROW {
                firstWordId = sqlite3_column_int(lStmt, 0)
            }
            sqlite3_finalize(lStmt)
        }
        guard firstWordId > 0 else { return nil }

        var wStmt: OpaquePointer?
        if sqlite3_prepare_v2(wordsDb, "SELECT surah, ayah FROM words WHERE id = ? LIMIT 1", -1, &wStmt, nil) == SQLITE_OK {
            sqlite3_bind_int(wStmt, 1, firstWordId)
            if sqlite3_step(wStmt) == SQLITE_ROW {
                let s = Int(sqlite3_column_int(wStmt, 0))
                let a = Int(sqlite3_column_int(wStmt, 1))
                sqlite3_finalize(wStmt)
                return "\(s):\(a)"
            }
            sqlite3_finalize(wStmt)
        }
        return nil
    }

    func firstSurahOnPage(_ page: Int) -> Int {
        if let vk = firstVerseOnPage(page),
           let sStr = vk.split(separator: ":").first,
           let s = Int(sStr) {
            return max(1, min(114, s))
        }
        return 1
    }

    func lineCountForPage(_ page: Int) -> Int {
        lock.lock()
        if let cached = cachedPageLineCounts {
            lock.unlock()
            return cached[page] ?? (page <= 2 ? 8 : 15)
        }
        lock.unlock()

        var counts: [Int: Int] = [:]
        counts.reserveCapacity(610)
        if let linesDb = openReadOnly(
            key: "dk_15lines",
            candidates: [
                "databases/mushaf/digitalkhatt/digital-khatt-15-lines.db",
                "assets/data/mushaf/digitalkhatt/digital-khatt-15-lines.db",
            ]
        ) {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(linesDb, "SELECT page_number, COUNT(*) FROM pages GROUP BY page_number", -1, &stmt, nil) == SQLITE_OK {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let p = Int(sqlite3_column_int(stmt, 0))
                    let c = Int(sqlite3_column_int(stmt, 1))
                    if p >= 1 && c > 0 {
                        counts[p] = c
                    }
                }
                sqlite3_finalize(stmt)
            }
        }
        lock.lock()
        cachedPageLineCounts = counts
        lock.unlock()
        return counts[page] ?? (page <= 2 ? 8 : 15)
    }

    // MARK: - Digital Khatt Words

    func getDKWords(verseKey: String, rewayah: String = "hafs") -> [BayaanDKWord] {
        let parts = verseKey.split(separator: ":")
        guard parts.count == 2, let s = Int(parts[0]), let a = Int(parts[1]) else { return [] }
        let file = BayaanRewayahLabels.dbFilename(for: rewayah)
        guard let db = openReadOnly(
            key: "dk_\(rewayah)",
            candidates: [
                "databases/mushaf/digitalkhatt/\(file)",
                "assets/data/mushaf/digitalkhatt/\(file)",
            ]
        ) else { return [] }

        var stmt: OpaquePointer?
        let sql = "SELECT id, word, text FROM words WHERE surah = ? AND ayah = ? ORDER BY word ASC"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(s))
        sqlite3_bind_int(stmt, 2, Int32(a))

        var out: [BayaanDKWord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = Int(sqlite3_column_int(stmt, 0))
            let pos = Int(sqlite3_column_int(stmt, 1))
            let text = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            out.append(BayaanDKWord(id: id, verseKey: verseKey, surah: s, ayah: a, position: pos, text: text))
        }
        return out
    }

    func getVerseArabicText(verseKey: String, rewayah: String = "hafs") -> String {
        let words = getDKWords(verseKey: verseKey, rewayah: rewayah)
        return words.map(\.text).joined(separator: " ")
    }

    func getQuotableHafsWord(verseKey: String, wbwPosition: Int) -> String? {
        let dkWords = getDKWords(verseKey: verseKey, rewayah: "hafs")
        guard !dkWords.isEmpty else { return nil }
        let slots = Self.dkPositions(forWbwPosition: wbwPosition, inVerse: verseKey)
        let texts = slots.compactMap { slot in
            dkWords.first(where: { $0.position == slot })?.text
        }.filter { !$0.hasPrefix("\u{06DD}") }
        guard !texts.isEmpty else { return nil }
        let joined = Self.quotableWord(texts.joined(separator: " "))
        return joined.isEmpty ? nil : joined
    }

    // MARK: - Word by Word (wbw-en.db)

    func getWBWWords(verseKey: String) -> [BayaanWBWWord] {
        guard let db = openReadOnly(
            key: "wbw_en",
            candidates: [
                "assets/data/wbw/wbw-en.db",
                "databases/wbw-en.db",
                "SQLite/wbw-en.db",
            ]
        ) else { return [] }

        var stmt: OpaquePointer?
        let sql = "SELECT position, text_uthmani, text_indopak, translation, transliteration, audio_url FROM words WHERE verse_key = ? ORDER BY position ASC"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (verseKey as NSString).utf8String, -1, nil)

        var out: [BayaanWBWWord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let pos = Int(sqlite3_column_int(stmt, 0))
            let uth = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            let indo = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            let tr = sqlite3_column_text(stmt, 3).map { String(cString: $0) } ?? ""
            let tl = sqlite3_column_text(stmt, 4).map { String(cString: $0) } ?? ""
            let au = sqlite3_column_text(stmt, 5).map { String(cString: $0) } ?? ""
            out.append(BayaanWBWWord(
                verseKey: verseKey,
                position: pos,
                textUthmani: uth,
                textIndopak: indo,
                translation: tr.trimmingCharacters(in: .whitespacesAndNewlines),
                transliteration: tl.trimmingCharacters(in: .whitespacesAndNewlines),
                audioUrl: au
            ))
        }
        return out
    }

    // MARK: - I'rab & Morphology & Classical Books (irab-v2.db)

    private func irabDb() -> OpaquePointer? {
        openReadOnly(
            key: "irab_v2",
            candidates: [
                "assets/assets/data/irab-v2.db",
                "databases/irab-v2.db",
            ]
        )
    }

    private func loadIrabTextsIfNeeded(db: OpaquePointer) -> [String] {
        lock.lock()
        if let cached = cachedIrabTexts {
            lock.unlock()
            return cached
        }
        lock.unlock()

        var maxId = 0
        var pairs: [(Int, String)] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT id, text FROM texts", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = Int(sqlite3_column_int(stmt, 0))
                let text = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
                if id > maxId { maxId = id }
                pairs.append((id, text))
            }
            sqlite3_finalize(stmt)
        }
        var table = Array(repeating: "", count: maxId + 1)
        for (id, text) in pairs where id >= 0 && id < table.count {
            table[id] = text
        }

        lock.lock()
        cachedIrabTexts = table
        lock.unlock()
        return table
    }

    func getVerseIrab(verseKey: String) -> [Int: BayaanWordIrab] {
        guard let db = irabDb() else { return [:] }
        let texts = loadIrabTextsIfNeeded(db: db)

        var stmt: OpaquePointer?
        let sql = "SELECT position, entries, agreed, morph FROM word_irab WHERE verse_key = ? ORDER BY position ASC"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (verseKey as NSString).utf8String, -1, nil)

        var map: [Int: BayaanWordIrab] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let pos = Int(sqlite3_column_int(stmt, 0))
            let entriesJson = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? "[]"
            let agreed = sqlite3_column_int(stmt, 2) != 0
            let morphJson = sqlite3_column_text(stmt, 3).map { String(cString: $0) } ?? "[]"

            var entries: [BayaanIrabEntry] = []
            if let data = entriesJson.data(using: .utf8),
               let arr = try? JSONSerialization.jsonObject(with: data) as? [[Any]] {
                for row in arr {
                    guard row.count >= 3,
                          let code = row[0] as? String,
                          let kind = BayaanIrabKind(rawValue: code),
                          let labelId = row[1] as? Int,
                          let textId = row[2] as? Int,
                          labelId >= 0, labelId < texts.count,
                          textId >= 0, textId < texts.count
                    else { continue }
                    let sFrom = row.count >= 5 ? (row[3] as? String) : nil
                    let sTo = row.count >= 5 ? (row[4] as? String) : nil
                    entries.append(BayaanIrabEntry(
                        kind: kind,
                        label: texts[labelId],
                        text: texts[textId],
                        spanFrom: sFrom,
                        spanTo: sTo
                    ))
                }
            }

            var morph: [BayaanMorphFact] = []
            if let data = morphJson.data(using: .utf8),
               let arr = try? JSONSerialization.jsonObject(with: data) as? [[Int]] {
                for row in arr {
                    guard row.count >= 2,
                          row[0] >= 0, row[0] < texts.count,
                          row[1] >= 0, row[1] < texts.count
                    else { continue }
                    morph.append(BayaanMorphFact(label: texts[row[0]], value: texts[row[1]]))
                }
            }

            map[pos] = BayaanWordIrab(position: pos, entries: entries, agreed: agreed, morph: morph)
        }
        return map
    }

    func getIrabBooks(verseKeys: [String]) -> [BayaanIrabBookPassage] {
        guard let db = irabDb(), !verseKeys.isEmpty else { return [] }

        lock.lock()
        var books = cachedIrabBooks
        lock.unlock()
        if books == nil {
            var loaded: [Int: (String, String)] = [:]
            var bStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT id, name_ar, author_ar FROM books", -1, &bStmt, nil) == SQLITE_OK {
                while sqlite3_step(bStmt) == SQLITE_ROW {
                    let id = Int(sqlite3_column_int(bStmt, 0))
                    let n = sqlite3_column_text(bStmt, 1).map { String(cString: $0) } ?? ""
                    let a = sqlite3_column_text(bStmt, 2).map { String(cString: $0) } ?? ""
                    loaded[id] = (n, a)
                }
                sqlite3_finalize(bStmt)
            }
            lock.lock()
            cachedIrabBooks = loaded
            lock.unlock()
            books = loaded
        }

        let bookMap = books ?? [:]
        var seenPassageIds = Set<Int>()
        var results: [BayaanIrabBookPassage] = []

        for vk in verseKeys {
            var stmt: OpaquePointer?
            let sql = """
            SELECT vp.book_id, p.id, p.part, p.page, p.text
            FROM verse_passages vp
            JOIN passages p ON p.id = vp.passage_id
            WHERE vp.verse_key = ?
            ORDER BY vp.book_id ASC, vp.ord ASC
            """
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { continue }
            sqlite3_bind_text(stmt, 1, (vk as NSString).utf8String, -1, nil)
            while sqlite3_step(stmt) == SQLITE_ROW {
                let bookId = Int(sqlite3_column_int(stmt, 0))
                let pid = Int(sqlite3_column_int(stmt, 1))
                if seenPassageIds.contains(pid) { continue }
                seenPassageIds.insert(pid)
                let part = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
                let page = sqlite3_column_text(stmt, 3).map { String(cString: $0) } ?? ""
                let text = sqlite3_column_text(stmt, 4).map { String(cString: $0) } ?? ""
                let meta = bookMap[bookId] ?? ("", "")
                results.append(BayaanIrabBookPassage(
                    id: "\(bookId):\(pid)",
                    bookId: bookId,
                    bookNameAr: meta.0,
                    authorAr: meta.1,
                    part: part,
                    page: page,
                    text: text,
                    verseKey: vk
                ))
            }
            sqlite3_finalize(stmt)
        }
        return results
    }

    // MARK: - Word Study Sequence Builder

    func buildStudyWords(verseKeys: [String]) -> [BayaanStudyWordItem] {
        var out: [BayaanStudyWordItem] = []
        for vk in verseKeys {
            let parts = vk.split(separator: ":")
            guard parts.count == 2, let s = Int(parts[0]), let a = Int(parts[1]) else { continue }
            let dkWords = getDKWords(verseKey: vk, rewayah: "hafs")
            let wbwWords = getWBWWords(verseKey: vk)
            let irabMap = getVerseIrab(verseKey: vk)

            let count = max(wbwWords.count, irabMap.keys.max() ?? 0)
            guard count > 0 else { continue }

            for pos in 1...count {
                let dkPos = Self.dkPositions(forWbwPosition: pos, inVerse: vk)
                let dkRaw = dkPos.compactMap { slot in
                    dkWords.first(where: { $0.position == slot })?.text
                }.filter { !$0.hasPrefix("\u{06DD}") }.joined(separator: " ")
                let wbw = wbwWords.first(where: { $0.position == pos })
                let display = !dkRaw.isEmpty ? dkRaw : (wbw?.textUthmani ?? "")
                let clean = Self.quotableWord(display)
                out.append(BayaanStudyWordItem(
                    verseKey: vk,
                    surah: s,
                    ayah: a,
                    position: pos,
                    dkPositions: dkPos,
                    text: clean.isEmpty ? display : clean,
                    displayText: display,
                    wbw: wbw,
                    irab: irabMap[pos]
                ))
            }
        }
        return out
    }

    // MARK: - Gharib (gharib-v1.db)

    func getGharib(verseKey: String) -> [BayaanGharibEntry] {
        guard let db = openReadOnly(
            key: "gharib_v1",
            candidates: [
                "assets/assets/data/gharib-v1.db",
                "databases/gharib-v1.db",
            ]
        ) else { return [] }

        lock.lock()
        var sources = cachedGharibSources
        lock.unlock()
        if sources == nil {
            var loaded: [Int: (String, String, String, String)] = [:]
            var sStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT id, name_ar, name_en, author_ar, author_en FROM sources", -1, &sStmt, nil) == SQLITE_OK {
                while sqlite3_step(sStmt) == SQLITE_ROW {
                    let id = Int(sqlite3_column_int(sStmt, 0))
                    let nAr = sqlite3_column_text(sStmt, 1).map { String(cString: $0) } ?? ""
                    let nEn = sqlite3_column_text(sStmt, 2).map { String(cString: $0) } ?? ""
                    let aAr = sqlite3_column_text(sStmt, 3).map { String(cString: $0) } ?? ""
                    let aEn = sqlite3_column_text(sStmt, 4).map { String(cString: $0) } ?? ""
                    loaded[id] = (nAr, nEn, aAr, aEn)
                }
                sqlite3_finalize(sStmt)
            }
            lock.lock()
            cachedGharibSources = loaded
            lock.unlock()
            sources = loaded
        }
        let sourceMap = sources ?? [:]

        var stmt: OpaquePointer?
        let sql = """
        SELECT g.source_id, g.ord, g.word_from, g.word_to, t1.text, t2.text, COALESCE(t3.text, ''), g.part, g.page
        FROM gharib g
        JOIN texts t1 ON t1.id = g.headword_id
        JOIN texts t2 ON t2.id = g.gloss_id
        LEFT JOIN texts t3 ON t3.id = g.note_id
        WHERE g.verse_key = ?
        ORDER BY g.source_id ASC, g.ord ASC
        """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (verseKey as NSString).utf8String, -1, nil)

        var out: [BayaanGharibEntry] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let sid = Int(sqlite3_column_int(stmt, 0))
            let ord = Int(sqlite3_column_int(stmt, 1))
            let wFrom: Int? = sqlite3_column_type(stmt, 2) == SQLITE_NULL ? nil : Int(sqlite3_column_int(stmt, 2))
            let wTo: Int? = sqlite3_column_type(stmt, 3) == SQLITE_NULL ? nil : Int(sqlite3_column_int(stmt, 3))
            let hw = sqlite3_column_text(stmt, 4).map { String(cString: $0) } ?? ""
            let gl = sqlite3_column_text(stmt, 5).map { String(cString: $0) } ?? ""
            let nt = sqlite3_column_text(stmt, 6).map { String(cString: $0) } ?? ""
            let part = sqlite3_column_text(stmt, 7).map { String(cString: $0) } ?? ""
            let page = sqlite3_column_text(stmt, 8).map { String(cString: $0) } ?? ""
            let meta = sourceMap[sid] ?? ("", "", "", "")
            out.append(BayaanGharibEntry(
                id: "\(verseKey):\(sid):\(ord)",
                verseKey: verseKey,
                ord: ord,
                wordFrom: wFrom,
                wordTo: wTo,
                headword: hw,
                gloss: gl,
                note: nt,
                sourceNameAr: meta.0,
                sourceNameEn: meta.1,
                authorAr: meta.2,
                authorEn: meta.3,
                part: part,
                page: page
            ))
        }
        return out
    }

    // MARK: - Rasm (rasm-v1.db)

    func getRasm(verseKey: String) -> [BayaanWordRasm] {
        guard let db = openReadOnly(
            key: "rasm_v1",
            candidates: [
                "assets/assets/data/rasm-v1.db",
                "databases/rasm-v1.db",
            ]
        ) else { return [] }

        lock.lock()
        var src = cachedRasmSource
        lock.unlock()
        if src == nil {
            var sStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT name_ar, name_en FROM sources LIMIT 1", -1, &sStmt, nil) == SQLITE_OK {
                if sqlite3_step(sStmt) == SQLITE_ROW {
                    let nAr = sqlite3_column_text(sStmt, 0).map { String(cString: $0) } ?? ""
                    let nEn = sqlite3_column_text(sStmt, 1).map { String(cString: $0) } ?? ""
                    src = (nAr, nEn)
                }
                sqlite3_finalize(sStmt)
            }
            lock.lock()
            cachedRasmSource = src
            lock.unlock()
        }
        let sMeta = src ?? ("", "Tanzil Quran Text")

        let kindMap: [String: String] = [
            "h": "hadhf", "z": "ziyada", "b": "badal",
            "m": "hamz", "w": "wasl", "f": "fasl",
        ]
        let basisMap: [String: String] = [
            "s": "sign", "r": "rule", "v": "reviewed", "u": "unconfirmed",
        ]

        var stmt: OpaquePointer?
        let sql = "SELECT word_from, word_to, imlaei, notes, reviewed FROM rasm WHERE verse_key = ? ORDER BY word_from ASC"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (verseKey as NSString).utf8String, -1, nil)

        var out: [BayaanWordRasm] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let wf = Int(sqlite3_column_int(stmt, 0))
            let wt = Int(sqlite3_column_int(stmt, 1))
            let imlaei = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            let notesJson = sqlite3_column_text(stmt, 3).map { String(cString: $0) } ?? "[]"
            let reviewed = sqlite3_column_int(stmt, 4) != 0

            var notes: [BayaanRasmNote] = []
            if let data = notesJson.data(using: .utf8),
               let arr = try? JSONSerialization.jsonObject(with: data) as? [[Any]] {
                for row in arr {
                    guard row.count >= 6,
                          let code = row[0] as? String,
                          let kind = kindMap[code],
                          let standard = row[1] as? String,
                          let mushaf = row[2] as? String,
                          let basisCode = row[5] as? String
                    else { continue }
                    let basis = basisMap[basisCode] ?? "unconfirmed"
                    // Only show confirmed notes (matches wordStudyFormat.ts)
                    guard basis != "unconfirmed" else { continue }
                    let mf = (row[3] as? Int).flatMap { $0 >= 0 ? $0 : nil }
                    let mt = (row[4] as? Int).flatMap { $0 >= 0 ? $0 : nil }
                    notes.append(BayaanRasmNote(
                        kind: kind,
                        standard: standard,
                        mushaf: mushaf,
                        markFrom: (mf != nil && mt != nil && mt! > mf!) ? mf : nil,
                        markTo: (mf != nil && mt != nil && mt! > mf!) ? mt : nil,
                        basis: basis
                    ))
                }
            }
            if !notes.isEmpty {
                out.append(BayaanWordRasm(
                    verseKey: verseKey,
                    wordFrom: wf,
                    wordTo: wt,
                    imlaei: imlaei,
                    notes: notes,
                    reviewed: reviewed,
                    sourceNameEn: sMeta.1,
                    sourceNameAr: sMeta.0
                ))
            }
        }
        return out
    }

    // MARK: - 8-Rewayat Word Readings (dk_readings.db)

    func getWordReadings(verseKey: String, wbwPosition: Int) -> BayaanWordReadings? {
        guard let db = openReadOnly(
            key: "dk_readings",
            candidates: [
                "databases/mushaf/digitalkhatt/dk_readings.db",
                "assets/data/mushaf/digitalkhatt/dk_readings.db",
            ]
        ) else { return nil }

        let dkPositions = Self.dkPositions(forWbwPosition: wbwPosition, inVerse: verseKey)
        for pos in dkPositions {
            var stmt: OpaquePointer?
            let sql = "SELECT data FROM slots WHERE verse_key = ? AND position = ? LIMIT 1"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { continue }
            sqlite3_bind_text(stmt, 1, (verseKey as NSString).utf8String, -1, nil)
            sqlite3_bind_int(stmt, 2, Int32(pos))
            defer { sqlite3_finalize(stmt) }
            if sqlite3_step(stmt) == SQLITE_ROW,
               let jsonStr = sqlite3_column_text(stmt, 0).map({ String(cString: $0) }),
               let parsed = decodeReadingsJson(verseKey: verseKey, positions: dkPositions, json: jsonStr) {
                return parsed
            }
        }
        return nil
    }

    private func decodeReadingsJson(verseKey: String, positions: [Int], json: String) -> BayaanWordReadings? {
        guard let data = json.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let texts = dict["t"] as? [String],
              let rawGroups = dict["g"] as? [[Any]]
        else { return nil }

        let detailsMap = (dict["m"] as? [String: [String: Any]]) ?? [:]
        let unnumberedIndices = (dict["u"] as? [Int]) ?? []
        let unnumberedRewayat = unnumberedIndices.compactMap { idx -> String? in
            idx >= 0 && idx < BayaanRewayahLabels.readingsOrder.count ? BayaanRewayahLabels.readingsOrder[idx] : nil
        }

        let kindMap: [String: String] = ["h": "asHafs", "d": "differs", "o": "notRead"]
        var groups: [BayaanReadingGroup] = []
        var hasSpecialNote = false

        for g in rawGroups {
            guard g.count >= 3,
                  let kCode = g[0] as? String,
                  let kind = kindMap[kCode],
                  let textIdx = g[1] as? Int,
                  textIdx >= 0, textIdx < texts.count,
                  let memberIndices = g[2] as? [Int]
            else { continue }

            let groupText = texts[textIdx]
            var members: [BayaanReadingMember] = []
            for mIdx in memberIndices {
                guard mIdx >= 0, mIdx < BayaanRewayahLabels.readingsOrder.count else { continue }
                let rid = BayaanRewayahLabels.readingsOrder[mIdx]
                let det = detailsMap[String(mIdx)]
                let ownText: String?
                if let xIdx = det?["x"] as? Int, xIdx >= 0, xIdx < texts.count {
                    ownText = texts[xIdx]
                } else {
                    ownText = nil
                }
                let silah = (det?["s"] as? [Int]) ?? []
                let vEnd = det?["v"] as? Int
                let wCnt = det?["w"] as? Int
                if ownText != nil || !silah.isEmpty || vEnd != nil || wCnt != nil {
                    hasSpecialNote = true
                }
                let cat = kind == "differs" ? BayaanRewayahLabels.wholeWordCategory[rid] : nil
                members.append(BayaanReadingMember(
                    rewayahId: rid,
                    ownText: ownText,
                    category: cat,
                    silahChars: silah,
                    verseEnd: vEnd,
                    wordCount: wCnt
                ))
            }
            groups.append(BayaanReadingGroup(kind: kind, text: groupText, members: members))
        }

        let alike = groups.count <= 1 && !hasSpecialNote && unnumberedRewayat.isEmpty
        return BayaanWordReadings(
            verseKey: verseKey,
            positions: positions,
            hafsText: texts.first,
            groups: groups,
            alike: alike,
            basmalaUnnumberedIn: unnumberedRewayat
        )
    }

    // MARK: - Themes (ayah-themes.db)

    func getThemes(surah: Int, ayah: Int) -> [BayaanThemeInfo] {
        guard let db = openReadOnly(
            key: "ayah_themes",
            candidates: [
                "assets/assets/data/ayah-themes.db",
                "databases/ayah-themes.db",
            ]
        ) else { return [] }

        var stmt: OpaquePointer?
        let sql = "SELECT theme, surah_number, ayah_from, ayah_to, keywords, total_ayahs FROM themes WHERE surah_number = ? AND ayah_from <= ? AND ayah_to >= ?"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(surah))
        sqlite3_bind_int(stmt, 2, Int32(ayah))
        sqlite3_bind_int(stmt, 3, Int32(ayah))

        var out: [BayaanThemeInfo] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let th = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
            let s = Int(sqlite3_column_int(stmt, 1))
            let f = Int(sqlite3_column_int(stmt, 2))
            let t = Int(sqlite3_column_int(stmt, 3))
            let kw = sqlite3_column_text(stmt, 4).map { String(cString: $0) } ?? ""
            let tot = Int(sqlite3_column_int(stmt, 5))
            out.append(BayaanThemeInfo(theme: th, surah: s, ayahFrom: f, ayahTo: t, keywords: kw, totalAyahs: tot))
        }
        return out
    }

    // MARK: - Similar Verses (matching-ayah.db) & Shared Phrases (mutashabihat.db)

    func hasSimilarVerses(verseKey: String) -> Bool {
        guard let db = openReadOnly(
            key: "matching_ayah",
            candidates: [
                "assets/assets/data/matching-ayah.db",
                "databases/matching-ayah.db",
            ]
        ) else { return false }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT 1 FROM similar_ayahs WHERE verse_key = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK else {
            return false
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (verseKey as NSString).utf8String, -1, nil)
        return sqlite3_step(stmt) == SQLITE_ROW
    }

    func getSimilarVerses(verseKey: String, rewayah: String = "hafs") -> [BayaanSimilarVerse] {
        guard let db = openReadOnly(
            key: "matching_ayah",
            candidates: [
                "assets/assets/data/matching-ayah.db",
                "databases/matching-ayah.db",
            ]
        ) else { return [] }

        var stmt: OpaquePointer?
        let sql = "SELECT matched_ayah_key, matched_words_count, coverage, score FROM similar_ayahs WHERE verse_key = ? ORDER BY score DESC"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (verseKey as NSString).utf8String, -1, nil)

        var out: [BayaanSimilarVerse] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let mk = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
            let mwc = Int(sqlite3_column_int(stmt, 1))
            let cov = Int(sqlite3_column_int(stmt, 2))
            let sc = Int(sqlite3_column_int(stmt, 3))
            let arabic = getVerseArabicText(verseKey: mk, rewayah: rewayah)
            let page = pageForVerse(mk)
            out.append(BayaanSimilarVerse(
                verseKey: verseKey,
                matchedVerseKey: mk,
                matchedWordsCount: mwc,
                coverage: cov,
                score: sc,
                arabicText: arabic,
                pageNumber: page
            ))
        }
        return out
    }

    func hasSharedPhrases(verseKey: String) -> Bool {
        guard let db = openReadOnly(
            key: "mutashabihat",
            candidates: [
                "assets/assets/data/mutashabihat.db",
                "databases/mutashabihat.db",
            ]
        ) else { return false }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT 1 FROM phrase_verses WHERE verse_key = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK else {
            return false
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (verseKey as NSString).utf8String, -1, nil)
        return sqlite3_step(stmt) == SQLITE_ROW
    }

    func getSharedPhrases(verseKey: String, rewayah: String = "hafs") -> [BayaanSharedPhraseGroup] {
        guard let db = openReadOnly(
            key: "mutashabihat",
            candidates: [
                "assets/assets/data/mutashabihat.db",
                "databases/mutashabihat.db",
            ]
        ) else { return [] }

        var phraseStmt: OpaquePointer?
        let pSql = """
        SELECT p.id, p.source_verse, p.source_from, p.source_to, p.surahs, p.ayahs, p.count
        FROM phrase_verses pv
        JOIN phrases p ON p.id = pv.phrase_id
        WHERE pv.verse_key = ?
        ORDER BY p.count DESC
        """
        guard sqlite3_prepare_v2(db, pSql, -1, &phraseStmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(phraseStmt) }
        sqlite3_bind_text(phraseStmt, 1, (verseKey as NSString).utf8String, -1, nil)

        var groups: [BayaanSharedPhraseGroup] = []
        while sqlite3_step(phraseStmt) == SQLITE_ROW {
            let pid = Int(sqlite3_column_int(phraseStmt, 0))
            let sv = sqlite3_column_text(phraseStmt, 1).map { String(cString: $0) } ?? ""
            let sf = Int(sqlite3_column_int(phraseStmt, 2))
            let st = Int(sqlite3_column_int(phraseStmt, 3))
            let surahs = Int(sqlite3_column_int(phraseStmt, 4))
            let ayahs = Int(sqlite3_column_int(phraseStmt, 5))
            let cnt = Int(sqlite3_column_int(phraseStmt, 6))

            let srcWords = getDKWords(verseKey: sv, rewayah: "hafs")
            let phraseText = srcWords
                .filter { $0.position >= sf && $0.position <= st }
                .map(\.text)
                .joined(separator: " ")

            var matches: [BayaanSharedPhraseMatch] = []
            var mStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT verse_key, word_from, word_to FROM phrase_matches WHERE phrase_id = ? LIMIT 40", -1, &mStmt, nil) == SQLITE_OK {
                sqlite3_bind_int(mStmt, 1, Int32(pid))
                while sqlite3_step(mStmt) == SQLITE_ROW {
                    let mvk = sqlite3_column_text(mStmt, 0).map { String(cString: $0) } ?? ""
                    let wf = Int(sqlite3_column_int(mStmt, 1))
                    let wt = Int(sqlite3_column_int(mStmt, 2))
                    let arabic = getVerseArabicText(verseKey: mvk, rewayah: rewayah)
                    let page = pageForVerse(mvk)
                    matches.append(BayaanSharedPhraseMatch(
                        phraseId: pid,
                        verseKey: mvk,
                        wordFrom: wf,
                        wordTo: wt,
                        arabicText: arabic,
                        pageNumber: page
                    ))
                }
                sqlite3_finalize(mStmt)
            }

            groups.append(BayaanSharedPhraseGroup(
                phraseId: pid,
                sourceVerse: sv,
                sourceFrom: sf,
                sourceTo: st,
                surahCount: surahs,
                ayahCount: ayahs,
                matchCount: cnt,
                phraseText: phraseText,
                matches: matches
            ))
        }
        return groups
    }

    // MARK: - Translations (translations.db + bundled Saheeh International & Clear Quran)

    private func loadSaheehIfNeeded() -> [String: (text: String, footnotes: [String: String])] {
        lock.lock()
        if let cached = cachedSaheeh {
            lock.unlock()
            return cached
        }
        lock.unlock()

        var out: [String: (String, [String: String])] = [:]
        if let path = resolveBundledFile(candidates: [
            "translations/saheeh.json",
            "data/saheeh.json",
        ]),
        let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
        let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for (vk, val) in raw {
                if let obj = val as? [String: Any], let t = obj["t"] as? String {
                    let f = (obj["f"] as? [String: String]) ?? [:]
                    out[vk] = (t, f)
                } else if let str = val as? String {
                    out[vk] = (str, [:])
                }
            }
        }
        lock.lock()
        cachedSaheeh = out
        lock.unlock()
        return out
    }

    private func loadClearQuranIfNeeded() -> [String] {
        lock.lock()
        if let cached = cachedClearQuran {
            lock.unlock()
            return cached
        }
        lock.unlock()

        var out: [String] = []
        if let path = resolveBundledFile(candidates: ["translations/clear-quran.json"]),
           let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let arr = root["translations"] as? [[String: Any]] {
            out = arr.compactMap { $0["text"] as? String }
        }
        lock.lock()
        cachedClearQuran = out
        lock.unlock()
        return out
    }

    func availableTranslations() -> [BayaanTranslationEdition] {
        var list: [BayaanTranslationEdition] = [
            BayaanTranslationEdition(identifier: "saheeh", name: "Saheeh International", language: "English", isRTL: false),
            BayaanTranslationEdition(identifier: "clear-quran", name: "The Clear Quran", language: "English", isRTL: false),
        ]
        if let db = openDynamicDocDb(name: "translations.db") {
            defer { sqlite3_close(db) }
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT identifier, english_name, name, language, direction FROM translation_metadata", -1, &stmt, nil) == SQLITE_OK {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let id = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
                    let en = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
                    let nm = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
                    let lang = sqlite3_column_text(stmt, 3).map { String(cString: $0) } ?? ""
                    let dir = sqlite3_column_text(stmt, 4).map { String(cString: $0) } ?? "ltr"
                    if !id.isEmpty && !list.contains(where: { $0.identifier == id }) {
                        list.append(BayaanTranslationEdition(
                            identifier: id,
                            name: !en.isEmpty ? en : nm,
                            language: lang,
                            isRTL: dir.lowercased() == "rtl"
                        ))
                    }
                }
                sqlite3_finalize(stmt)
            }
        }
        return list
    }

    func getTranslation(verseKey: String, editionId: String) -> BayaanTranslationEntry {
        // 1. Check dynamic SQLite translations.db for downloaded editions
        if editionId != "saheeh" && editionId != "clear-quran",
           let db = openDynamicDocDb(name: "translations.db") {
            defer { sqlite3_close(db) }
            var stmt: OpaquePointer?
            let sql = """
            SELECT t.text, COALESCE(m.english_name, m.name, t.identifier), COALESCE(m.direction, 'ltr')
            FROM translations t
            LEFT JOIN translation_metadata m ON m.identifier = t.identifier
            WHERE t.identifier = ? AND t.verse_key = ?
            LIMIT 1
            """
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, (editionId as NSString).utf8String, -1, nil)
                sqlite3_bind_text(stmt, 2, (verseKey as NSString).utf8String, -1, nil)
                if sqlite3_step(stmt) == SQLITE_ROW {
                    let raw = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
                    let name = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? editionId
                    let dir = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? "ltr"
                    sqlite3_finalize(stmt)
                    return BayaanTranslationEntry(
                        verseKey: verseKey,
                        editionName: name,
                        text: Self.stripHtmlTags(raw),
                        footnotes: [:],
                        isRTL: dir.lowercased() == "rtl"
                    )
                }
                sqlite3_finalize(stmt)
            }
        }

        // 2. Clear Quran bundled fallback
        if editionId == "clear-quran" || editionId == "131" {
            let list = loadClearQuranIfNeeded()
            if let idx = verseIndex(for: verseKey), idx >= 0, idx < list.count {
                return BayaanTranslationEntry(
                    verseKey: verseKey,
                    editionName: "The Clear Quran",
                    text: Self.stripHtmlTags(list[idx]),
                    footnotes: [:],
                    isRTL: false
                )
            }
        }

        // 3. Default Saheeh International bundled (with footnotes!)
        let saheeh = loadSaheehIfNeeded()
        if let item = saheeh[verseKey] {
            return BayaanTranslationEntry(
                verseKey: verseKey,
                editionName: "Saheeh International",
                text: Self.stripFootnoteSupTags(item.text),
                footnotes: item.footnotes,
                isRTL: false
            )
        }

        return BayaanTranslationEntry(
            verseKey: verseKey,
            editionName: "Saheeh International",
            text: "",
            footnotes: [:],
            isRTL: false
        )
    }

    // MARK: - Tafaseer (Documents/SQLite/tafaseer.db)

    func availableTafaseer() -> [BayaanTafseerEdition] {
        guard let db = openDynamicDocDb(name: "tafaseer.db") else { return [] }
        defer { sqlite3_close(db) }
        var out: [BayaanTafseerEdition] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT identifier, name, english_name, language, direction FROM tafseer_metadata ORDER BY identifier ASC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
                let nm = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
                let en = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
                let lang = sqlite3_column_text(stmt, 3).map { String(cString: $0) } ?? ""
                let dir = sqlite3_column_text(stmt, 4).map { String(cString: $0) } ?? "ltr"
                out.append(BayaanTafseerEdition(
                    identifier: id,
                    name: !en.isEmpty ? en : nm,
                    language: lang,
                    isRTL: dir.lowercased() == "rtl" || lang.lowercased().contains("arab")
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func getTafseer(verseKey: String, editionId: String?) -> BayaanTafseerEntry? {
        guard let db = openDynamicDocDb(name: "tafaseer.db") else { return nil }
        defer { sqlite3_close(db) }

        let editions = availableTafaseer()
        let chosen = editions.first(where: { $0.identifier == editionId }) ?? editions.first
        guard let edition = chosen else { return nil }

        var stmt: OpaquePointer?
        let sql = "SELECT text, group_verse_key, from_ayah, to_ayah FROM tafaseer WHERE identifier = ? AND verse_key = ? LIMIT 1"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (edition.identifier as NSString).utf8String, -1, nil)
        sqlite3_bind_text(stmt, 2, (verseKey as NSString).utf8String, -1, nil)

        if sqlite3_step(stmt) == SQLITE_ROW {
            let html = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
            let grp = sqlite3_column_text(stmt, 1).map { String(cString: $0) }
            let fa: Int? = sqlite3_column_type(stmt, 2) == SQLITE_NULL ? nil : Int(sqlite3_column_int(stmt, 2))
            let ta: Int? = sqlite3_column_type(stmt, 3) == SQLITE_NULL ? nil : Int(sqlite3_column_int(stmt, 3))
            return BayaanTafseerEntry(
                verseKey: verseKey,
                editionId: edition.identifier,
                editionName: edition.name,
                html: html,
                groupVerseKey: grp,
                fromAyah: fa,
                toAyah: ta,
                isRTL: edition.isRTL
            )
        }
        return nil
    }

    // MARK: - Lightweight HTML / Footnote Formatting

    static func stripFootnoteSupTags(_ html: String) -> String {
        // Convert <sup foot_note="...">1</sup> into clean superscript [1]
        var s = html
        if let regex = try? NSRegularExpression(pattern: "<sup[^>]*>([^<]*)</sup>", options: [.caseInsensitive]) {
            s = regex.stringByReplacingMatches(
                in: s,
                range: NSRange(location: 0, length: (s as NSString).length),
                withTemplate: " [$1]"
            )
        }
        return stripHtmlTags(s)
    }

    static func stripHtmlTags(_ html: String) -> String {
        var s = html
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
        if let regex = try? NSRegularExpression(pattern: "<[^>]+>") {
            s = regex.stringByReplacingMatches(
                in: s,
                range: NSRange(location: 0, length: (s as NSString).length),
                withTemplate: ""
            )
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    struct HtmlBlock: Identifiable {
        let id: Int
        let isHeading: Bool
        let text: String
        let isArabic: Bool
    }

    static func parseTafseerHtmlBlocks(_ html: String) -> [HtmlBlock] {
        // Split cleanly on block boundaries (<h1..h3>, <p>, <br>, <div>)
        var work = html
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "</p>", with: "\n\n", options: .caseInsensitive)
            .replacingOccurrences(of: "</div>", with: "\n\n", options: .caseInsensitive)

        // Tag headings with a sentinel so we preserve bold subheadings
        if let hRe = try? NSRegularExpression(pattern: "<h[1-6][^>]*>(.*?)</h[1-6]>", options: [.caseInsensitive, .dotMatchesLineSeparators]) {
            work = hRe.stringByReplacingMatches(
                in: work,
                range: NSRange(location: 0, length: (work as NSString).length),
                withTemplate: "\n\n@@HEADING@@$1\n\n"
            )
        }

        let plain = stripHtmlTags(work)
        let chunks = plain
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return chunks.enumerated().map { idx, chunk in
            let isH = chunk.hasPrefix("@@HEADING@@")
            let clean = isH ? String(chunk.dropFirst("@@HEADING@@".count)).trimmingCharacters(in: .whitespacesAndNewlines) : chunk
            let arabicCount = clean.unicodeScalars.filter { $0.value >= 0x0600 && $0.value <= 0x06FF }.count
            let isArabic = arabicCount > max(3, clean.count / 3)
            return HtmlBlock(id: idx, isHeading: isH, text: clean, isArabic: isArabic)
        }
    }
}
