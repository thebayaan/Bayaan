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
/// 60 Hizb start pages, 30 Juz start pages, Rub' quarter labels,
/// Eastern Arabic numeral formatting, Rewayah short labels, and Dual-Page spread pairing.
public enum MushafMetadata {
    public static let madaniJuzStartPages: [UInt16] = [
        1, 22, 42, 62, 82, 102, 121, 142, 162, 182,
        201, 222, 242, 262, 282, 302, 322, 342, 362, 382,
        402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
    ]

    public static let madaniHizbStartPages: [UInt16] = [
        1, 12, 22, 32, 42, 52, 62, 72, 82, 92,
        102, 112, 121, 132, 142, 152, 162, 173, 182, 192,
        201, 212, 222, 232, 242, 252, 262, 272, 282, 292,
        302, 312, 322, 332, 342, 352, 362, 372, 382, 392,
        402, 412, 422, 432, 442, 452, 462, 472, 482, 492,
        502, 512, 522, 532, 542, 553, 562, 572, 582, 591,
    ]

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
        let madani = toMadaniPage(pageNumber, script: script)
        var hizb: UInt8 = 1
        for (idx, start) in madaniHizbStartPages.enumerated() {
            if madani >= start { hizb = UInt8(idx + 1) } else { break }
        }
        return hizb
    }

    /// Computes the Rub' (quarter-hizb) index `0..3` within the active Hizb.
    public static func rubQuarterForPage(_ pageNumber: UInt16, script: MushafScript = .madani1421) -> Int {
        let madani = Int(toMadaniPage(pageNumber, script: script))
        let hizb = Int(hizbForPage(UInt16(madani), script: .madani1421))
        let start = Int(madaniHizbStartPages[hizb - 1])
        let end = hizb < 60 ? Int(madaniHizbStartPages[hizb]) : 605
        let span = max(1, end - start)
        let offset = max(0, madani - start)
        return min(3, max(0, (offset * 4) / span))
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
        case .duri: return "Al-Duri"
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

    public static func localizedDigits(_ value: Int, language: LanguageCode) -> String {
        switch language {
        case .ar:
            return toEasternArabicDigits(value)
        case .fa:
            return String(value).map { ch -> Character in
                if let ascii = ch.asciiValue, ascii >= 48 && ascii <= 57 {
                    return Character(UnicodeScalar(0x06F0 + Int(ascii - 48))!)
                }
                return ch
            }.reduce(into: "") { $0.append($1) }
        default:
            return String(value)
        }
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

    public static func parse(
        rawQuery: String,
        script: MushafScript = .madani1421,
        surahs: [SurahMeta] = [],
        engine: (any BayaanEngineProtocol)? = nil
    ) -> [QuickJumpResult] {
        let surahs = surahs.isEmpty ? (engine?.surahs() ?? []) : surahs
        let q = normalizeDigits(rawQuery.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !q.isEmpty else { return [] }
        let lower = q.lowercased()
        var results: [QuickJumpResult] = []

        // 1. Named verse shortcuts
        if let vk = specialVerseAliases[lower] {
            let surah = surahs.first { $0.id == vk.surah }
            let surahName = surah?.name ?? "Surah \(vk.surah)"
            results.append(.verse(
                verseKey: vk,
                surahName: surahName,
                primaryLabel: "\(surahName) \(vk.keyString)",
                secondaryLabel: "Ayat al-Kursi · Verse \(vk.ayah)"
            ))
            return results
        }

        // 2. Ask Rust / Engine parseNavigationCommand first when available
        if let cmd = engine?.parseNavigationCommand(input: rawQuery, script: script) {
            switch cmd {
            case .verse(let vk):
                let surahName = surahs.first { $0.id == vk.surah }?.name ?? "Surah \(vk.surah)"
                results.append(.verse(
                    verseKey: vk,
                    surahName: surahName,
                    primaryLabel: "\(surahName) \(vk.keyString)",
                    secondaryLabel: "Verse \(vk.ayah)"
                ))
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
                return results
            case .hizb(let h):
                results.append(buildHizbResult(h, script: script, surahs: surahs))
                return results
            case .surah(let sId):
                if let surah = surahs.first(where: { $0.id == sId }) {
                    let page = MushafMetadata.fromMadaniPage(surah.startPage, script: script)
                    results.append(.surah(
                        surah: surah,
                        startPage: page,
                        primaryLabel: "\(surah.id). \(surah.name)",
                        secondaryLabel: "\(surah.nameArabic) · \(surah.versesCount) verses · Page \(page)"
                    ))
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

        // 7. Verse key N:M or N-M
        let normalizedSeparator = q.replacingOccurrences(of: "-", with: ":")
        if let vk = try? VerseKey.parse(normalizedSeparator) {
            let surahName = surahs.first { $0.id == vk.surah }?.name ?? "Surah \(vk.surah)"
            let arName = surahs.first { $0.id == vk.surah }?.nameArabic ?? ""
            results.append(.verse(
                verseKey: vk,
                surahName: surahName,
                primaryLabel: "\(surahName) \(vk.keyString)",
                secondaryLabel: "\(arName) · Verse \(vk.ayah)"
            ))
            return results
        }

        // 8. Plain integer -> Surah, Juz, Hizb, Page candidates
        if let num = Int(q) {
            if (1...114).contains(num), let surah = surahs.first(where: { $0.id == UInt16(num) }) {
                let page = MushafMetadata.fromMadaniPage(surah.startPage, script: script)
                results.append(.surah(
                    surah: surah,
                    startPage: page,
                    primaryLabel: "\(surah.id). \(surah.name)",
                    secondaryLabel: "\(surah.nameArabic) · \(surah.versesCount) verses · Page \(page)"
                ))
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

        // 9. Surah fuzzy name search (English + Arabic + translated name)
        let stripped = stripArabicDiacritics(q)
        let matchingSurahs = surahs.filter { surah in
            surah.name.localizedCaseInsensitiveContains(q)
                || surah.translatedNameEnglish.localizedCaseInsensitiveContains(q)
                || stripArabicDiacritics(surah.nameArabic).contains(stripped)
        }
        for surah in matchingSurahs.prefix(20) {
            let page = MushafMetadata.fromMadaniPage(surah.startPage, script: script)
            results.append(.surah(
                surah: surah,
                startPage: page,
                primaryLabel: "\(surah.id). \(surah.name)",
                secondaryLabel: "\(surah.nameArabic) · \(surah.versesCount) verses · Page \(page)"
            ))
        }
        return results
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
