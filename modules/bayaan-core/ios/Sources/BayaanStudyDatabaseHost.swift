import AVFoundation
import Foundation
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

// MARK: - Rust-Backed Study Database Host (Zero Swift SQLite3)

final class BayaanStudyDatabaseHost {
    static let shared = BayaanStudyDatabaseHost()

    private let lock = NSRecursiveLock()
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

    // MARK: - Rust Type Mapping Helpers

    private func parseVerseKey(_ verseKey: String) -> VerseKey? {
        let parts = verseKey.split(separator: ":")
        guard parts.count == 2,
              let s = UInt16(parts[0]),
              let a = UInt16(parts[1]),
              s >= 1, s <= 114, a >= 1
        else { return nil }
        return VerseKey(surah: s, ayah: a)
    }

    private func mapRewayah(_ id: String) -> RewayahId {
        switch id.lowercased() {
        case "warsh": return .warsh
        case "qalun", "qaloon": return .qalun
        case "shubah", "shouba": return .shubah
        case "al-bazzi", "bazzi": return .bazzi
        case "qunbul", "qumbul": return .qunbul
        case "al-duri-abi-amr", "duri", "doori": return .duri
        case "al-susi", "susi", "soosi": return .susi
        default: return .hafs
        }
    }

    private func rewayahString(_ id: RewayahId) -> String {
        switch id {
        case .hafs: return "hafs"
        case .shubah: return "shubah"
        case .bazzi: return "al-bazzi"
        case .qunbul: return "qunbul"
        case .warsh: return "warsh"
        case .qalun: return "qalun"
        case .duri: return "al-duri-abi-amr"
        case .susi: return "al-susi"
        }
    }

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

        guard let vk = parseVerseKey(verseKey),
              let engine = BayaanCoreEngineHost.shared.ensureEngine(),
              let page = try? engine.pageForVerse(script: .madani1421, verseKey: vk)
        else { return 1 }

        let result = Int(page)
        lock.lock()
        if cachedVerseToPage == nil { cachedVerseToPage = [:] }
        cachedVerseToPage?[verseKey] = result
        lock.unlock()
        return result
    }

    func pageForVerse(verseKey: String) -> Int? {
        let p = pageForVerse(verseKey)
        return p >= 1 ? p : nil
    }

    func startPageForSurah(_ surah: Int) -> Int {
        pageForVerse("\(max(1, min(114, surah))):1")
    }

    func firstVerseOnPage(_ page: Int) -> String? {
        let clamped = UInt16(max(1, min(604, page)))
        guard let engine = BayaanCoreEngineHost.shared.ensureEngine(),
              let vk = try? engine.mushafFirstVerseOnPage(script: .madani1421, pageNumber: clamped)
        else { return nil }
        return "\(vk.surah):\(vk.ayah)"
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
        if let cached = cachedPageLineCounts?[page] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let clamped = UInt16(max(1, min(604, page)))
        let count: Int
        if let engine = BayaanCoreEngineHost.shared.ensureEngine(),
           let c = try? engine.mushafPageLineCount(script: .madani1421, pageNumber: clamped),
           c > 0 {
            count = Int(c)
        } else {
            count = page <= 2 ? 8 : 15
        }
        lock.lock()
        if cachedPageLineCounts == nil { cachedPageLineCounts = [:] }
        cachedPageLineCounts?[page] = count
        lock.unlock()
        return count
    }

    // MARK: - Digital Khatt Words (Rust `MushafEngine::verse_words`)

    func getDKWords(verseKey: String, rewayah: String = "hafs") -> [BayaanDKWord] {
        guard let vk = parseVerseKey(verseKey),
              let engine = BayaanCoreEngineHost.shared.ensureEngine(),
              let words = try? engine.mushafVerseWords(
                  script: .madani1421,
                  rewayah: mapRewayah(rewayah),
                  verseKey: vk
              )
        else { return [] }

        return words.map { w in
            BayaanDKWord(
                id: Int(w.id),
                verseKey: "\(w.verseKey.surah):\(w.verseKey.ayah)",
                surah: Int(w.verseKey.surah),
                ayah: Int(w.verseKey.ayah),
                position: Int(w.position),
                text: w.text
            )
        }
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

    // MARK: - Word by Word (Rust `WbwDb`)

    func getWBWWords(verseKey: String) -> [BayaanWBWWord] {
        guard let vk = parseVerseKey(verseKey),
              let engine = BayaanCoreEngineHost.shared.ensureEngine(),
              let words = try? engine.wbwForVerse(verseKey: vk, language: .en)
        else { return [] }

        return words.map { w in
            BayaanWBWWord(
                verseKey: verseKey,
                position: Int(w.position),
                textUthmani: w.textUthmani ?? "",
                textIndopak: w.textIndopak ?? "",
                translation: w.translation.trimmingCharacters(in: .whitespacesAndNewlines),
                transliteration: (w.transliteration ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                audioUrl: w.audioUrl ?? ""
            )
        }
    }

    // MARK: - I'rab & Morphology & Classical Books (Rust `IrabDb`)

    func getVerseIrab(verseKey: String) -> [Int: BayaanWordIrab] {
        guard let vk = parseVerseKey(verseKey),
              let engine = BayaanCoreEngineHost.shared.ensureEngine(),
              let words = try? engine.irabForVerse(verseKey: vk)
        else { return [:] }

        var map: [Int: BayaanWordIrab] = [:]
        for w in words {
            let entries: [BayaanIrabEntry] = w.entries.map { e in
                let kind: BayaanIrabKind = {
                    switch e.kind {
                    case .prefix: return .prefix
                    case .stem: return .stem
                    case .suffix: return .suffix
                    case .implied: return .implied
                    case .phrase: return .phrase
                    case .alt: return .alt
                    }
                }()
                return BayaanIrabEntry(
                    kind: kind,
                    label: e.label,
                    text: e.text,
                    spanFrom: e.spanFrom,
                    spanTo: e.spanTo
                )
            }
            let morph = w.morph.map { BayaanMorphFact(label: $0.label, value: $0.value) }
            let pos = Int(w.position)
            map[pos] = BayaanWordIrab(position: pos, entries: entries, agreed: w.agreed, morph: morph)
        }
        return map
    }

    func getIrabBooks(verseKeys: [String]) -> [BayaanIrabBookPassage] {
        guard !verseKeys.isEmpty,
              let engine = BayaanCoreEngineHost.shared.ensureEngine()
        else { return [] }

        var seenPassageIds = Set<UInt32>()
        var results: [BayaanIrabBookPassage] = []
        for vkStr in verseKeys {
            guard let vk = parseVerseKey(vkStr),
                  let passages = try? engine.irabPassagesForVerse(verseKey: vk)
            else { continue }
            for p in passages {
                if !seenPassageIds.insert(p.id).inserted { continue }
                results.append(BayaanIrabBookPassage(
                    id: "\(p.bookId):\(p.id)",
                    bookId: Int(p.bookId),
                    bookNameAr: p.bookNameAr,
                    authorAr: p.authorAr,
                    part: p.part ?? "",
                    page: p.page ?? "",
                    text: p.text,
                    verseKey: vkStr
                ))
            }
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

    // MARK: - Gharib (Rust `WordStudyDb::gharib_for_verse`)

    func getGharib(verseKey: String) -> [BayaanGharibEntry] {
        guard let vk = parseVerseKey(verseKey),
              let engine = BayaanCoreEngineHost.shared.ensureEngine(),
              let entries = try? engine.gharibForVerse(verseKey: vk)
        else { return [] }

        return entries.map { e in
            let meta: (String, String, String, String) = (e.sourceId == 327)
                ? (
                    "التبيان في تفسير غريب القرآن",
                    "al-Tibyan fi Tafsir Gharib al-Qur'an",
                    "ابن الهائم (ت ٨١٥هـ)",
                    "Ibn al-Ha'im (d. 815 AH)"
                )
                : ("غريب القرآن", "Gharib al-Qur'an", "", "")
            return BayaanGharibEntry(
                id: "\(verseKey):\(e.sourceId):\(e.ord)",
                verseKey: verseKey,
                ord: Int(e.ord),
                wordFrom: e.wordFrom.map { Int($0) },
                wordTo: e.wordTo.map { Int($0) },
                headword: e.headword,
                gloss: e.gloss,
                note: e.note,
                sourceNameAr: meta.0,
                sourceNameEn: meta.1,
                authorAr: meta.2,
                authorEn: meta.3,
                part: e.part,
                page: e.page
            )
        }
    }

    // MARK: - Rasm (Rust `WordStudyDb::rasm_for_verse`)

    func getRasm(verseKey: String) -> [BayaanWordRasm] {
        guard let vk = parseVerseKey(verseKey),
              let engine = BayaanCoreEngineHost.shared.ensureEngine(),
              let notes = try? engine.rasmForVerse(verseKey: vk)
        else { return [] }

        var order: [String] = []
        var grouped: [String: (wf: Int, wt: Int, imlaei: String, reviewed: Bool, items: [BayaanRasmNote])] = [:]

        for n in notes {
            let basis: String
            switch n.basis {
            case .sign: basis = "sign"
            case .rule: basis = "rule"
            case .reviewed: basis = "reviewed"
            case .unconfirmed: continue
            }
            let kind: String
            switch n.kind {
            case .hadhf: kind = "hadhf"
            case .ziyada: kind = "ziyada"
            case .badal: kind = "badal"
            case .hamz: kind = "hamz"
            case .wasl: kind = "wasl"
            case .fasl: kind = "fasl"
            }
            let mf = n.markFrom.map { Int($0) }
            let mt = n.markTo.map { Int($0) }
            let validMarks = (mf != nil && mt != nil && mt! > mf!)
            let item = BayaanRasmNote(
                kind: kind,
                standard: n.standard,
                mushaf: n.mushaf,
                markFrom: validMarks ? mf : nil,
                markTo: validMarks ? mt : nil,
                basis: basis
            )
            let key = "\(n.wordFrom)-\(n.wordTo)"
            if grouped[key] == nil {
                order.append(key)
                grouped[key] = (Int(n.wordFrom), Int(n.wordTo), n.imlaei, n.reviewed, [item])
            } else {
                grouped[key]?.items.append(item)
            }
        }

        return order.compactMap { key -> BayaanWordRasm? in
            guard let g = grouped[key], !g.items.isEmpty else { return nil }
            return BayaanWordRasm(
                verseKey: verseKey,
                wordFrom: g.wf,
                wordTo: g.wt,
                imlaei: g.imlaei,
                notes: g.items,
                reviewed: g.reviewed,
                sourceNameEn: "Tanzil Quran Text (Simple, version 1.1)",
                sourceNameAr: "نص القرآن الإملائي من مشروع التنزيل (الإصدار ١٫١)"
            )
        }
    }

    // MARK: - 8-Rewayat Word Readings (Rust `MushafEngine::read_word_readings`)

    func getWordReadings(verseKey: String, wbwPosition: Int) -> BayaanWordReadings? {
        guard let vk = parseVerseKey(verseKey),
              let engine = BayaanCoreEngineHost.shared.ensureEngine()
        else { return nil }

        let dkPositions = Self.dkPositions(forWbwPosition: wbwPosition, inVerse: verseKey)
        for pos in dkPositions {
            guard let slot = try? engine.mushafWordReadings(verseKey: vk, position: UInt16(max(1, pos))) else {
                continue
            }
            var overrideByRewayah: [RewayahId: FfiMemberReadingOverride] = [:]
            for ov in slot.memberOverrides {
                overrideByRewayah[ov.rewayah] = ov
            }
            var hasSpecialNote = false
            let groups: [BayaanReadingGroup] = slot.groups.map { g in
                let kindStr: String = {
                    switch g.kind {
                    case .asHafs: return "asHafs"
                    case .differs: return "differs"
                    case .omitted: return "notRead"
                    }
                }()
                let members: [BayaanReadingMember] = g.members.map { rid in
                    let ridStr = rewayahString(rid)
                    let ov = overrideByRewayah[rid]
                    let silah = ov?.silahIndices.map { Int($0) } ?? []
                    let vEnd = ov?.verseEndOverride.map { Int($0) }
                    let wCnt = ov?.wordCountOverride.map { Int($0) }
                    if ov?.ownText != nil || !silah.isEmpty || vEnd != nil || wCnt != nil {
                        hasSpecialNote = true
                    }
                    let cat = kindStr == "differs" ? BayaanRewayahLabels.wholeWordCategory[ridStr] : nil
                    return BayaanReadingMember(
                        rewayahId: ridStr,
                        ownText: ov?.ownText,
                        category: cat,
                        silahChars: silah,
                        verseEnd: vEnd,
                        wordCount: wCnt
                    )
                }
                return BayaanReadingGroup(kind: kindStr, text: g.text, members: members)
            }
            let unnumbered = slot.unnumberedBasmalaMembers.map { rewayahString($0) }
            let alike = groups.count <= 1 && !hasSpecialNote && unnumbered.isEmpty
            return BayaanWordReadings(
                verseKey: verseKey,
                positions: dkPositions,
                hafsText: slot.texts.first,
                groups: groups,
                alike: alike,
                basmalaUnnumberedIn: unnumbered
            )
        }
        return nil
    }

    // MARK: - Themes (Rust `WordStudyDb::themes_for_verse`)

    func getThemes(surah: Int, ayah: Int) -> [BayaanThemeInfo] {
        guard surah >= 1, surah <= 114, ayah >= 1,
              let engine = BayaanCoreEngineHost.shared.ensureEngine(),
              let list = try? engine.themesForVerse(verseKey: VerseKey(surah: UInt16(surah), ayah: UInt16(ayah)))
        else { return [] }

        return list.map { t in
            BayaanThemeInfo(
                theme: t.theme,
                surah: Int(t.surahNumber),
                ayahFrom: Int(t.ayahFrom),
                ayahTo: Int(t.ayahTo),
                keywords: t.keywords.joined(separator: ", "),
                totalAyahs: Int(t.totalAyahs)
            )
        }
    }

    // MARK: - Similar Verses & Shared Phrases (Rust `WordStudyDb`)

    func hasSimilarVerses(verseKey: String) -> Bool {
        guard let vk = parseVerseKey(verseKey),
              let engine = BayaanCoreEngineHost.shared.ensureEngine(),
              let matches = try? engine.studyMatchingAyahs(verseKey: vk, limit: 1)
        else { return false }
        return !matches.isEmpty
    }

    func getSimilarVerses(verseKey: String, rewayah: String = "hafs") -> [BayaanSimilarVerse] {
        guard let vk = parseVerseKey(verseKey),
              let engine = BayaanCoreEngineHost.shared.ensureEngine(),
              let matches = try? engine.studyMatchingAyahs(verseKey: vk, limit: 60)
        else { return [] }

        return matches.map { m in
            let mk = "\(m.matchedVerseKey.surah):\(m.matchedVerseKey.ayah)"
            return BayaanSimilarVerse(
                verseKey: verseKey,
                matchedVerseKey: mk,
                matchedWordsCount: Int(m.matchedWordsCount),
                coverage: Int(m.coverage),
                score: Int(m.score),
                arabicText: getVerseArabicText(verseKey: mk, rewayah: rewayah),
                pageNumber: pageForVerse(mk)
            )
        }
    }

    func hasSharedPhrases(verseKey: String) -> Bool {
        guard let vk = parseVerseKey(verseKey),
              let engine = BayaanCoreEngineHost.shared.ensureEngine(),
              let groups = try? engine.studyMutashabihat(verseKey: vk)
        else { return false }
        return !groups.isEmpty
    }

    func getSharedPhrases(verseKey: String, rewayah: String = "hafs") -> [BayaanSharedPhraseGroup] {
        guard let vk = parseVerseKey(verseKey),
              let engine = BayaanCoreEngineHost.shared.ensureEngine(),
              let groups = try? engine.studyMutashabihat(verseKey: vk)
        else { return [] }

        return groups.map { g in
            let pid = Int(g.phraseId ?? 0)
            let sv = "\(g.sourceVerseKey.surah):\(g.sourceVerseKey.ayah)"
            let sf = Int(g.sourceFrom ?? 1)
            let st = Int(g.sourceTo ?? 1)
            let srcWords = getDKWords(verseKey: sv, rewayah: "hafs")
            let phraseText = srcWords
                .filter { $0.position >= sf && $0.position <= st }
                .map(\.text)
                .joined(separator: " ")

            let matches: [BayaanSharedPhraseMatch] = g.matches.prefix(40).map { m in
                let mvk = "\(m.matchedVerseKey.surah):\(m.matchedVerseKey.ayah)"
                let wf = Int(m.wordRanges.first?.from ?? 1)
                let wt = Int(m.wordRanges.first?.to ?? 1)
                return BayaanSharedPhraseMatch(
                    phraseId: pid,
                    verseKey: mvk,
                    wordFrom: wf,
                    wordTo: wt,
                    arabicText: getVerseArabicText(verseKey: mvk, rewayah: rewayah),
                    pageNumber: pageForVerse(mvk)
                )
            }
            return BayaanSharedPhraseGroup(
                phraseId: pid,
                sourceVerse: sv,
                sourceFrom: sf,
                sourceTo: st,
                surahCount: Int(g.surahsCount),
                ayahCount: Int(g.ayahsCount),
                matchCount: matches.count,
                phraseText: phraseText,
                matches: matches
            )
        }
    }

    // MARK: - Translations (Rust `rnListDownloadedTranslations` / `rnGetDownloadedTranslation` + bundled fallbacks)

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
        if let engine = BayaanCoreEngineHost.shared.ensureEngine() {
            for meta in engine.rnListDownloadedTranslations() {
                if !meta.identifier.isEmpty && !list.contains(where: { $0.identifier == meta.identifier }) {
                    list.append(BayaanTranslationEdition(
                        identifier: meta.identifier,
                        name: !meta.englishName.isEmpty ? meta.englishName : meta.name,
                        language: meta.language,
                        isRTL: meta.direction.lowercased() == "rtl"
                    ))
                }
            }
        }
        return list
    }

    func getTranslation(verseKey: String, editionId: String) -> BayaanTranslationEntry {
        // 1. Check downloaded editions via Rust (`Documents/SQLite/translations.db`)
        if editionId != "saheeh" && editionId != "clear-quran",
           let engine = BayaanCoreEngineHost.shared.ensureEngine(),
           let hit = engine.rnGetDownloadedTranslation(editionId: editionId, verseKey: verseKey) {
            return BayaanTranslationEntry(
                verseKey: verseKey,
                editionName: hit.editionName,
                text: Self.stripHtmlTags(hit.text),
                footnotes: [:],
                isRTL: hit.isRtl
            )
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

    // MARK: - Tafaseer (Rust `rnListDownloadedTafaseer` / `rnGetDownloadedTafseer`)

    func availableTafaseer() -> [BayaanTafseerEdition] {
        guard let engine = BayaanCoreEngineHost.shared.ensureEngine() else { return [] }
        return engine.rnListDownloadedTafaseer().map { meta in
            BayaanTafseerEdition(
                identifier: meta.identifier,
                name: !meta.englishName.isEmpty ? meta.englishName : meta.name,
                language: meta.language,
                isRTL: meta.direction.lowercased() == "rtl" || meta.language.lowercased().contains("arab")
            )
        }
    }

    func getTafseer(verseKey: String, editionId: String?) -> BayaanTafseerEntry? {
        guard let engine = BayaanCoreEngineHost.shared.ensureEngine(),
              let hit = engine.rnGetDownloadedTafseer(editionId: editionId, verseKey: verseKey)
        else { return nil }
        return BayaanTafseerEntry(
            verseKey: verseKey,
            editionId: hit.editionId,
            editionName: hit.editionName,
            html: hit.html,
            groupVerseKey: hit.groupVerseKey,
            fromAyah: hit.fromAyah.map { Int($0) },
            toAyah: hit.toAyah.map { Int($0) },
            isRTL: hit.isRtl
        )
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
