import BayaanCoreModels
import Foundation

/// Dual-page tablet/landscape spread pairing:
/// In RTL Mushaf convention, the odd page sits on the physical RIGHT and the even page
/// sits on the physical LEFT (`[ leftPage (even) | spine | rightPage (odd) ]`).
public struct MushafSpreadPair: Hashable, Sendable, Identifiable {
    public var id: Int { spreadIndex }
    public let spreadIndex: Int
    public let rightPage: UInt16
    public let leftPage: UInt16?

    public init(spreadIndex: Int, rightPage: UInt16, leftPage: UInt16?) {
        self.spreadIndex = spreadIndex
        self.rightPage = rightPage
        self.leftPage = leftPage
    }
}

/// Mushaf script/renderer selector synchronized with the 4 canonical `origin/develop`
/// 604-page renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`).
public enum MushafScriptOption: String, CaseIterable, Codable, Sendable, Identifiable {
    case madani1405
    case madani1421
    case madani1441
    case indoPak
    case qcfV1
    case qcfV2
    case qcfV4

    public var id: String { rawValue }

    /// The 4 canonical `origin/develop` renderers in settings picker order.
    public static let canonicalOriginDevelopOptions: [MushafScriptOption] = [
        .madani1405, .madani1421, .indoPak, .qcfV2,
    ]

    /// Maps this script option to its canonical `origin/develop` [`MushafRenderer`].
    public var renderer: MushafRenderer {
        switch self {
        case .madani1405: return .dkV1
        case .madani1421, .madani1441: return .dkV2
        case .indoPak: return .dkIndopak
        case .qcfV1, .qcfV2, .qcfV4: return .qcfV2
        }
    }

    public var coreScript: MushafScript {
        switch self {
        case .madani1405: return .madani1405
        case .madani1421, .madani1441, .indoPak: return .madani1421
        case .qcfV1: return .qcfV1
        case .qcfV2, .qcfV4: return .qcfV2
        }
    }

    /// Canonical persisted `MushafScript` preserving `.indoPak` for settings and Share Studio.
    public var settingsScript: MushafScript {
        renderer.settingsScript
    }

    /// All 4 `origin/develop` renderers strictly use **604 pages** (`mushafLayout.ts:11`).
    public var totalPages: UInt16 {
        MushafRenderer.totalPagesAllRenderers
    }

    public var isHafsOnly: Bool {
        renderer.isHafsOnly
    }

    public var linesPerPage: Int { 15 }

    public var displayName: String {
        switch self {
        case .madani1405: return "Madani 1405"
        case .madani1421: return "Madani 1421"
        case .madani1441: return "Madani 1441"
        case .indoPak: return "IndoPak"
        case .qcfV1: return "QCF V1"
        case .qcfV2, .qcfV4: return "Mushaf 1440"
        }
    }

    public static func from(_ script: MushafScript) -> MushafScriptOption {
        switch script {
        case .madani1405: return .madani1405
        case .madani1421: return .madani1421
        case .madani1441: return .madani1441
        case .indoPak: return .indoPak
        case .qcfV1: return .qcfV1
        case .qcfV2: return .qcfV2
        }
    }

    public static func from(renderer: MushafRenderer) -> MushafScriptOption {
        switch renderer {
        case .dkV1: return .madani1405
        case .dkV2: return .madani1421
        case .dkIndopak: return .indoPak
        case .qcfV2: return .qcfV2
        }
    }
}

/// A surah the reader was sent to, and the page it was shown on.
public struct MushafAskedSurah: Equatable, Sendable {
    public let surahId: UInt16
    public let page: UInt16

    public init(surahId: UInt16, page: UInt16) {
        self.surahId = surahId
        self.page = page
    }
}

/// Canonical Mushaf metadata matching `Bayaan/components/mushaf/constants.ts`:
/// 30 Juz start pages, the 240 Rub' quarter (and so 60 Hizb) start pages and their labels,
/// Eastern Arabic numeral formatting, Rewayah short labels, and Dual-Page spread pairing.
public enum MushafMetadata {
    public static let madaniJuzStartPages: [UInt16] = [
        1, 22, 42, 62, 82, 102, 121, 142, 162, 182,
        201, 222, 242, 262, 282, 302, 322, 342, 362, 382,
        402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
    ]

    /// Page of each of the 240 quarters of a hizb (rub'): the third column of `RUB_RAW` in
    /// `bayaan-quran/src/rewayah.rs`, one juz to a line.
    public static let madaniRubStartPages: [UInt16] = [
        1, 5, 7, 9, 11, 14, 17, 19,  // Juz 1
        22, 24, 27, 29, 32, 34, 37, 39,  // Juz 2
        42, 44, 46, 49, 51, 54, 56, 59,  // Juz 3
        62, 64, 67, 69, 72, 74, 77, 79,  // Juz 4
        82, 84, 87, 89, 92, 94, 97, 100,  // Juz 5
        102, 104, 106, 109, 112, 114, 117, 119,  // Juz 6
        121, 124, 126, 129, 132, 134, 137, 140,  // Juz 7
        142, 144, 146, 148, 151, 154, 156, 158,  // Juz 8
        162, 164, 167, 170, 173, 175, 177, 179,  // Juz 9
        182, 184, 187, 189, 192, 194, 196, 199,  // Juz 10
        201, 204, 206, 209, 212, 214, 217, 219,  // Juz 11
        222, 224, 226, 228, 231, 233, 236, 238,  // Juz 12
        242, 244, 247, 249, 252, 254, 256, 259,  // Juz 13
        262, 264, 267, 270, 272, 275, 277, 280,  // Juz 14
        282, 284, 287, 289, 292, 295, 297, 299,  // Juz 15
        302, 304, 306, 309, 312, 315, 317, 319,  // Juz 16
        322, 324, 326, 329, 332, 334, 336, 339,  // Juz 17
        342, 344, 347, 350, 352, 354, 356, 359,  // Juz 18
        362, 364, 367, 369, 371, 374, 377, 379,  // Juz 19
        382, 384, 386, 389, 392, 394, 396, 399,  // Juz 20
        402, 404, 407, 410, 413, 415, 418, 420,  // Juz 21
        422, 425, 426, 429, 431, 433, 436, 439,  // Juz 22
        442, 444, 446, 449, 451, 454, 456, 459,  // Juz 23
        462, 464, 467, 469, 472, 474, 477, 479,  // Juz 24
        482, 484, 486, 488, 491, 493, 496, 499,  // Juz 25
        502, 505, 507, 510, 513, 515, 517, 519,  // Juz 26
        522, 524, 526, 529, 531, 534, 536, 539,  // Juz 27
        542, 544, 547, 550, 553, 554, 558, 560,  // Juz 28
        562, 564, 566, 569, 572, 575, 577, 579,  // Juz 29
        582, 585, 587, 589, 591, 594, 596, 600,  // Juz 30
    ]

    /// Every fourth quarter opens a hizb.
    public static let madaniHizbStartPages: [UInt16] = stride(from: 0, to: madaniRubStartPages.count, by: 4)
        .map { madaniRubStartPages[$0] }

    public static func startPageForJuz(_ juz: UInt8, script: MushafScript = .madani1421) -> UInt16 {
        let clamped = Int(min(max(1, juz), 30))
        let madani = madaniJuzStartPages[clamped - 1]
        return fromMadaniPage(madani, script: script)
    }

    public static func juzForPage(_ pageNumber: UInt16, script: MushafScript = .madani1421) -> UInt8 {
        let madani = toMadaniPage(pageNumber, script: script)
        var juz: UInt8 = 1
        for (idx, start) in madaniJuzStartPages.enumerated() {
            if madani >= start { juz = UInt8(idx + 1) } else { break }
        }
        return juz
    }

    public static func startPageForHizb(_ hizb: UInt8, script: MushafScript = .madani1421) -> UInt16 {
        let clamped = Int(min(max(1, hizb), 60))
        let madani = madaniHizbStartPages[clamped - 1]
        return fromMadaniPage(madani, script: script)
    }

    public static func hizbForPage(_ pageNumber: UInt16, script: MushafScript = .madani1421) -> UInt8 {
        UInt8(rubIndexForPage(pageNumber, script: script) / 4 + 1)
    }

    /// The page quarter `rub` (`1...240`) starts on.
    public static func startPageForRub(_ rub: Int, script: MushafScript = .madani1421) -> UInt16 {
        let clamped = min(max(1, rub), madaniRubStartPages.count)
        return fromMadaniPage(madaniRubStartPages[clamped - 1], script: script)
    }

    /// Computes the Rub' (quarter-hizb) index `0..3` within the active Hizb.
    public static func rubQuarterForPage(_ pageNumber: UInt16, script: MushafScript = .madani1421) -> Int {
        rubIndexForPage(pageNumber, script: script) % 4
    }

    /// Index, from 0, of the last quarter that starts on or before the page (Rust `rub_for_page`).
    private static func rubIndexForPage(_ pageNumber: UInt16, script: MushafScript) -> Int {
        let madani = toMadaniPage(pageNumber, script: script)
        return madaniRubStartPages.lastIndex { $0 <= madani } ?? 0
    }

    public static func rubMarkerLabel(_ pageNumber: UInt16, script: MushafScript = .madani1421) -> String {
        let hizb = hizbForPage(pageNumber, script: script)
        switch rubQuarterForPage(pageNumber, script: script) {
        case 0: return "Hizb \(hizb)"
        case 1: return "¼ Hizb \(hizb)"
        case 2: return "½ Hizb \(hizb)"
        default: return "¾ Hizb \(hizb)"
        }
    }

    public static func rubArabicLabel(_ pageNumber: UInt16, script: MushafScript = .madani1421) -> String {
        let hizb = toEasternArabicDigits(Int(hizbForPage(pageNumber, script: script)))
        switch rubQuarterForPage(pageNumber, script: script) {
        case 0: return "۞ الحزب \(hizb)"
        case 1: return "۞ ربع الحزب \(hizb)"
        case 2: return "۞ نصف الحزب \(hizb)"
        default: return "۞ ثلاثة أرباع الحزب \(hizb)"
        }
    }

    public static func shortRewayahLabel(_ rewayah: RewayahId) -> String {
        switch rewayah {
        case .hafs: return "Hafs"
        case .warsh: return "Warsh"
        case .qalun: return "Qalun"
        case .shubah: return "Shu'bah"
        case .duri: return "Al-Duri (Abu Amr)"
        case .susi: return "Al-Susi"
        case .bazzi: return "Al-Bazzi"
        case .qunbul: return "Qunbul"
        }
    }

    public static func toEasternArabicDigits(_ value: Int) -> String {
        let raw = String(value)
        var out = ""
        out.reserveCapacity(raw.count)
        for ch in raw {
            if let ascii = ch.asciiValue, ascii >= 48 && ascii <= 57 {
                let scalar = UnicodeScalar(0x0660 + Int(ascii - 48))!
                out.append(Character(scalar))
            } else {
                out.append(ch)
            }
        }
        return out
    }

    /// Digits of the language's numbering system (`bayaan-i18n/src/registry.rs`).
    public static func localizedDigits(_ value: Int, language: LanguageCode) -> String {
        let zero: UInt32
        switch language {
        case .ar: zero = 0x0660
        case .fa: zero = 0x06F0
        case .bn: zero = 0x09E6
        case .hi: zero = 0x0966
        default: return String(value)
        }
        return String(String(value).map { ch -> Character in
            guard let digit = ch.wholeNumberValue, let scalar = UnicodeScalar(zero + UInt32(digit)) else { return ch }
            return Character(scalar)
        })
    }

    // MARK: - Dual-Page Spread Math

    public static func spreadCount(totalPages: UInt16) -> Int {
        (Int(max(1, totalPages)) + 1) / 2
    }

    public static func spreadIndexForPage(_ pageNumber: UInt16, totalPages: UInt16) -> Int {
        let clamped = Int(min(max(1, pageNumber), max(1, totalPages)))
        return (clamped - 1) / 2
    }

    public static func spreadForIndex(_ spreadIndex: Int, totalPages: UInt16) -> MushafSpreadPair {
        let safeTotal = max(1, totalPages)
        let maxSpread = max(0, spreadCount(totalPages: safeTotal) - 1)
        let idx = min(max(0, spreadIndex), maxSpread)
        let rightPage = UInt16(idx * 2 + 1)
        let candidateLeft = idx * 2 + 2
        return MushafSpreadPair(
            spreadIndex: idx,
            rightPage: rightPage,
            leftPage: candidateLeft <= Int(safeTotal) ? UInt16(candidateLeft) : nil
        )
    }

    public static func spreadForPage(_ pageNumber: UInt16, totalPages: UInt16) -> MushafSpreadPair {
        spreadForIndex(spreadIndexForPage(pageNumber, totalPages: totalPages), totalPages: totalPages)
    }

    public static func allSpreads(totalPages: UInt16) -> [MushafSpreadPair] {
        (0..<spreadCount(totalPages: totalPages)).map { spreadForIndex($0, totalPages: totalPages) }
    }

    public static func surahOnPageFallback(_ pageNumber: UInt16, surahs: [SurahMeta], script: MushafScript) -> SurahMeta? {
        let madani = toMadaniPage(pageNumber, script: script)
        return surahs.last { $0.startPage <= madani } ?? surahs.first
    }

    /// Exact `origin/develop` `pageToSurah[page]` mapping (`services/mushaf/mushafLayout.ts:53-66`):
    /// returns the last surah whose opening page is `<= pageNumber` (e.g. Page 604 -> Surah 114 `An-Nas`).
    public static func primarySurahForPage(
        _ pageNumber: UInt16,
        surahs: [SurahMeta],
        script: MushafScript = .madani1405
    ) -> SurahMeta? {
        surahOnPageFallback(pageNumber, surahs: surahs, script: script)
    }

    /// The surah the reader's header names: the one asked for while its page is shown, else the page's
    /// own (`askedSurah` in `components/mushaf/main.tsx`). Several surahs can start on one page.
    public static func headerSurah(
        page: UInt16,
        asked: MushafAskedSurah?,
        surahs: [SurahMeta],
        script: MushafScript = .madani1405
    ) -> SurahMeta? {
        if let asked, asked.page == page, let meta = surahs.first(where: { $0.id == asked.surahId }) {
            return meta
        }
        return primarySurahForPage(page, surahs: surahs, script: script)
    }

    /// Exact `origin/develop` `getSurahNamesForPage` (`components/mushaf/main.tsx:151-181`):
    /// joins all surahs that have a `surahName` header line on this page with `" · "`, falling back
    /// to `primarySurahForPage` when no header appears on the page.
    public static func surahLabelForPage(
        _ pageNumber: UInt16,
        layout: PageLayout?,
        surahs: [SurahMeta],
        script: MushafScript = .madani1405
    ) -> String {
        if let layout {
            var seen: Set<UInt16> = []
            var names: [String] = []
            for line in layout.lines where line.lineType == .surahName {
                if let sId = line.surahNumber, sId >= 1, sId <= 114, seen.insert(sId).inserted {
                    if let meta = surahs.first(where: { $0.id == sId }) {
                        names.append(meta.name)
                    }
                }
            }
            if !names.isEmpty {
                return names.joined(separator: " · ")
            }
        }
        return primarySurahForPage(pageNumber, surahs: surahs, script: script)?.name ?? ""
    }

    public static func toMadaniPage(_ pageNumber: UInt16, script: MushafScript) -> UInt16 {
        _ = script
        return min(max(1, pageNumber), MushafRenderer.totalPagesAllRenderers)
    }

    public static func fromMadaniPage(_ madaniPage: UInt16, script: MushafScript) -> UInt16 {
        _ = script
        return min(max(1, madaniPage), MushafRenderer.totalPagesAllRenderers)
    }
}

// MARK: - Quick Jump Smart Parser

public enum QuickJumpResult: Identifiable, Hashable, Sendable {
    case surah(surah: SurahMeta, startPage: UInt16, primaryLabel: String, secondaryLabel: String)
    case verse(verseKey: VerseKey, surahName: String, primaryLabel: String, secondaryLabel: String)
    case page(pageNumber: UInt16, primaryLabel: String, secondaryLabel: String)
    case juz(juzNumber: UInt8, startPage: UInt16, primaryLabel: String, secondaryLabel: String)
    case hizb(hizbNumber: UInt8, startPage: UInt16, primaryLabel: String, secondaryLabel: String)

    public var id: String {
        switch self {
        case .surah(let s, _, _, _): return "surah-\(s.id)"
        case .verse(let vk, _, _, _): return "verse-\(vk.keyString)"
        case .page(let p, _, _): return "page-\(p)"
        case .juz(let j, _, _, _): return "juz-\(j)"
        case .hizb(let h, _, _, _): return "hizb-\(h)"
        }
    }

    public var primaryLabel: String {
        switch self {
        case .surah(_, _, let p, _),
             .verse(_, _, let p, _),
             .page(_, let p, _),
             .juz(_, _, let p, _),
             .hizb(_, _, let p, _):
            return p
        }
    }

    public var secondaryLabel: String {
        switch self {
        case .surah(_, _, _, let s),
             .verse(_, _, _, let s),
             .page(_, _, let s),
             .juz(_, _, _, let s),
             .hizb(_, _, _, let s):
            return s
        }
    }
}

public enum QuickJumpParser {
    private static let specialJuzAliases: [String: UInt8] = [
        "amma": 30,
        "juz amma": 30,
        "عم": 30,
        "tabarak": 29,
        "juz tabarak": 29,
        "تبارك": 29,
    ]

    private static let specialVerseAliases: [String: VerseKey] = [
        "kursi": VerseKey(surah: 2, ayah: 255),
        "ayat al-kursi": VerseKey(surah: 2, ayah: 255),
        "ayatul kursi": VerseKey(surah: 2, ayah: 255),
        "آية الكرسي": VerseKey(surah: 2, ayah: 255),
    ]

    /// - Parameter rewayah: the text on screen. A typed surah and ayah name its own verse; the result
    ///   carries that verse's Hafs key, for the page and the highlight, and is labelled with its own number.
    public static func parse(
        rawQuery: String,
        script: MushafScript = .madani1421,
        surahs: [SurahMeta] = [],
        rewayah: RewayahId = .hafs,
        engine: (any BayaanEngineProtocol)? = nil
    ) -> [QuickJumpResult] {
        let surahs = surahs.isEmpty ? (engine?.surahs() ?? []) : surahs
        let q = normalizeDigits(rawQuery.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !q.isEmpty else { return [] }
        let lower = q.lowercased()
        var results: [QuickJumpResult] = []

        // 1. Named verse shortcuts
        if let vk = specialVerseAliases[lower] {
            // Every alias names Ayat al-Kursi; Rust says which verse of the rewayah holds it.
            let shown = rewayah == .hafs
                ? RewayahVerseNumber(surah: vk.surah, ayah: vk.ayah)
                : engine?.parseNavigationCommandForRewayah(
                    input: "ayatul kursi",
                    script: script,
                    rewayah: rewayah
                )?.rewayahVerse
            results.append(buildVerseResult(vk, shown: shown, detail: "Ayat al-Kursi", surahs: surahs))
            return results
        }

        // 2. Ask Rust / Engine parseNavigationCommand first when available
        if let found = navigation(rawQuery, script: script, rewayah: rewayah, engine: engine) {
            switch found.command {
            case .verse(let vk):
                results.append(buildVerseResult(vk, shown: found.shown, detail: nil, surahs: surahs))
                return results
            case .page(let p):
                let surah = MushafMetadata.surahOnPageFallback(p, surahs: surahs, script: script)
                let juz = MushafMetadata.juzForPage(p, script: script)
                results.append(.page(
                    pageNumber: p,
                    primaryLabel: "Page \(p)",
                    secondaryLabel: "\(surah?.name ?? "Quran") · Juz \(juz)"
                ))
                return results
            case .juz(let j):
                results.append(buildJuzResult(j, script: script, surahs: surahs))
                // A nickname is a surah's too: "tabarak" is Al-Mulk, "amma" An-Naba. "juz 30" names only the juz.
                if !q.contains(where: \.isNumber) {
                    let ranked = rankedSurahs(q, surahs: surahs, engine: engine) ?? []
                    results += ranked.map { buildSurahResult($0, script: script) }
                }
                return results
            case .hizb(let h):
                results.append(buildHizbResult(h, script: script, surahs: surahs))
                return results
            case .surah(let sId):
                if let surah = surahs.first(where: { $0.id == sId }) {
                    results.append(buildSurahResult(surah, script: script))
                    // A name can match others too ("nas" is also in An-Nasr); a numbered command cannot.
                    if !q.contains(where: \.isNumber) {
                        let ranked = rankedSurahs(q, surahs: surahs, engine: engine) ?? []
                        results += ranked.filter { $0.id != sId }.map { buildSurahResult($0, script: script) }
                    }
                    return results
                }
            }
        }

        // 3. Explicit page prefix
        for prefix in ["page ", "pg ", "p ", "p.", "صفحة "] {
            if lower.hasPrefix(prefix) {
                let rest = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if let p = UInt16(rest), (1...script.totalPages).contains(p) {
                    let surah = MushafMetadata.surahOnPageFallback(p, surahs: surahs, script: script)
                    let juz = MushafMetadata.juzForPage(p, script: script)
                    results.append(.page(
                        pageNumber: p,
                        primaryLabel: "Page \(p)",
                        secondaryLabel: "\(surah?.name ?? "Quran") · Juz \(juz)"
                    ))
                }
                return results
            }
        }

        // 4. All Juz / Hizb listing keywords
        if lower == "juz" || lower == "jz" || q == "جزء" {
            return (1...30).map { buildJuzResult(UInt8($0), script: script, surahs: surahs) }
        }
        if lower == "hizb" || q == "حزب" {
            return (1...60).map { buildHizbResult(UInt8($0), script: script, surahs: surahs) }
        }

        // 5. Explicit Juz N or alias
        if let alias = specialJuzAliases[lower] {
            results.append(buildJuzResult(alias, script: script, surahs: surahs))
        }
        for prefix in ["juz ", "jz ", "j ", "para ", "جزء "] {
            if lower.hasPrefix(prefix) {
                let rest = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if let j = UInt8(rest), (1...30).contains(j) {
                    results.append(buildJuzResult(j, script: script, surahs: surahs))
                }
                return results
            }
        }

        // 6. Explicit Hizb N
        for prefix in ["hizb ", "hz ", "h ", "حزب "] {
            if lower.hasPrefix(prefix) {
                let rest = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if let h = UInt8(rest), (1...60).contains(h) {
                    results.append(buildHizbResult(h, script: script, surahs: surahs))
                }
                return results
            }
        }

        // 7. Verse key N:M or N-M. Only Hafs: another rewayah counts its own verses (step 2).
        let normalizedSeparator = q.replacingOccurrences(of: "-", with: ":")
        if rewayah == .hafs, let vk = try? VerseKey.parse(normalizedSeparator) {
            let arName = surahs.first { $0.id == vk.surah }?.nameArabic ?? ""
            let shown = RewayahVerseNumber(surah: vk.surah, ayah: vk.ayah)
            results.append(buildVerseResult(vk, shown: shown, detail: arName, surahs: surahs))
            return results
        }

        // 8. Plain integer -> Surah, Juz, Hizb, Page candidates
        if let num = Int(q) {
            if (1...114).contains(num), let surah = surahs.first(where: { $0.id == UInt16(num) }) {
                results.append(buildSurahResult(surah, script: script))
            }
            if (1...Int(script.totalPages)).contains(num) {
                let p = UInt16(num)
                let surah = MushafMetadata.surahOnPageFallback(p, surahs: surahs, script: script)
                results.append(.page(
                    pageNumber: p,
                    primaryLabel: "Page \(p)",
                    secondaryLabel: "\(surah?.name ?? "Quran") · Juz \(MushafMetadata.juzForPage(p, script: script))"
                ))
            }
            if (1...30).contains(num) {
                results.append(buildJuzResult(UInt8(num), script: script, surahs: surahs))
            }
            if (1...60).contains(num) {
                results.append(buildHizbResult(UInt8(num), script: script, surahs: surahs))
            }
            return results
        }

        // 9. Surah names
        let matches = rankedSurahs(q, surahs: surahs, engine: engine) ?? surahsContaining(q, in: surahs)
        results += matches.map { buildSurahResult($0, script: script) }
        return results
    }

    /// The command a query names for the text on screen, and the verse number to show for a verse.
    private static func navigation(
        _ rawQuery: String,
        script: MushafScript,
        rewayah: RewayahId,
        engine: (any BayaanEngineProtocol)?
    ) -> (command: NavigationCommand, shown: RewayahVerseNumber?)? {
        guard rewayah != .hafs else {
            guard let command = engine?.parseNavigationCommand(input: rawQuery, script: script) else { return nil }
            var shown: RewayahVerseNumber?
            if case .verse(let vk) = command { shown = RewayahVerseNumber(surah: vk.surah, ayah: vk.ayah) }
            return (command, shown)
        }
        guard let parsed = engine?.parseNavigationCommandForRewayah(
            input: coordinateSpelling(rawQuery),
            script: script,
            rewayah: rewayah
        ), case .navigate(let command) = parsed.command else { return nil }
        return (command, parsed.rewayahVerse)
    }

    /// "2-254" as "2:254", the spelling Rust reads as a verse; other queries unchanged.
    static func coordinateSpelling(_ query: String) -> String {
        let parts = query.split(separator: "-", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else {
            return query
        }
        return parts.joined(separator: ":")
    }

    /// `verseKey` is the Hafs key that the page and the highlight take; `shown` is the number to name
    /// the verse by, `nil` for none.
    private static func buildVerseResult(
        _ verseKey: VerseKey,
        shown: RewayahVerseNumber?,
        detail: String?,
        surahs: [SurahMeta]
    ) -> QuickJumpResult {
        let surahName = surahs.first { $0.id == verseKey.surah }?.name ?? "Surah \(verseKey.surah)"
        let number = shown.map { " \($0.surah):\($0.ayah)" } ?? ""
        let secondary = [detail, shown.map { "Verse \($0.ayah)" }].compactMap { $0 }
        return .verse(
            verseKey: verseKey,
            surahName: surahName,
            primaryLabel: surahName + number,
            secondaryLabel: secondary.joined(separator: " · ")
        )
    }

    /// The ranked name search (RN `rankSurahs`): parts of names, typos and other names.
    /// `nil` when it cannot be asked.
    private static func rankedSurahs(
        _ query: String,
        surahs: [SurahMeta],
        engine: (any BayaanEngineProtocol)?
    ) -> [SurahMeta]? {
        guard let hits = try? engine?.searchSurahs(query: query, limit: nil, cancel: nil) else { return nil }
        return hits.compactMap { hit in surahs.first { $0.id == hit.surahId } }
    }

    /// Without an engine: names that hold the query (English, meaning or Arabic).
    private static func surahsContaining(_ query: String, in surahs: [SurahMeta]) -> [SurahMeta] {
        let stripped = stripArabicDiacritics(query)
        let matching = surahs.filter { surah in
            surah.name.localizedCaseInsensitiveContains(query)
                || surah.translatedNameEnglish.localizedCaseInsensitiveContains(query)
                || stripArabicDiacritics(surah.nameArabic).contains(stripped)
        }
        return Array(matching.prefix(20))
    }

    private static func buildSurahResult(_ surah: SurahMeta, script: MushafScript) -> QuickJumpResult {
        let page = MushafMetadata.fromMadaniPage(surah.startPage, script: script)
        return .surah(
            surah: surah,
            startPage: page,
            primaryLabel: "\(surah.id). \(surah.name)",
            secondaryLabel: "\(surah.nameArabic) · \(surah.versesCount) verses · Page \(page)"
        )
    }

    private static func buildJuzResult(_ juz: UInt8, script: MushafScript, surahs: [SurahMeta]) -> QuickJumpResult {
        let startPage = MushafMetadata.startPageForJuz(juz, script: script)
        let openingSurah = MushafMetadata.surahOnPageFallback(startPage, surahs: surahs, script: script)
        let title = switch juz {
        case 30: "Juz 'Amma (30)"
        case 29: "Juz Tabarak (29)"
        default: "Juz \(juz)"
        }
        return .juz(
            juzNumber: juz,
            startPage: startPage,
            primaryLabel: title,
            secondaryLabel: "\(openingSurah?.name ?? "Quran") · Page \(startPage)"
        )
    }

    private static func buildHizbResult(_ hizb: UInt8, script: MushafScript, surahs: [SurahMeta]) -> QuickJumpResult {
        let startPage = MushafMetadata.startPageForHizb(hizb, script: script)
        let juz = MushafMetadata.juzForPage(startPage, script: script)
        let openingSurah = MushafMetadata.surahOnPageFallback(startPage, surahs: surahs, script: script)
        return .hizb(
            hizbNumber: hizb,
            startPage: startPage,
            primaryLabel: "Hizb \(hizb)",
            secondaryLabel: "Juz \(juz) · \(openingSurah?.name ?? "Quran") · Page \(startPage)"
        )
    }

    public static func normalizeDigits(_ input: String) -> String {
        var out = ""
        out.reserveCapacity(input.count)
        for scalar in input.unicodeScalars {
            let v = scalar.value
            if (0x0660...0x0669).contains(v) {
                out.append(Character(UnicodeScalar(48 + (v - 0x0660))!))
            } else if (0x06F0...0x06F9).contains(v) {
                out.append(Character(UnicodeScalar(48 + (v - 0x06F0))!))
            } else {
                out.append(Character(scalar))
            }
        }
        return out
    }

    private static func stripArabicDiacritics(_ input: String) -> String {
        input.unicodeScalars.filter { scalar in
            let v = scalar.value
            return !((0x064B...0x065F).contains(v) || v == 0x0670 || (0x06D6...0x06ED).contains(v))
        }.reduce(into: "") { $0.append(Character($1)) }
    }
}
