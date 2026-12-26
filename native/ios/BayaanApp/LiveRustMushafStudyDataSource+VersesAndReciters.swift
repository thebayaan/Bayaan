import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import Foundation

extension LiveRustMushafStudyDataSource {
    /// Arabic passage titles by the first verse of the passage; `FfiAyahTheme` carries only the English one.
    private static let arabicThemeTitles: [String: String] = {
        struct Catalog: Decodable {
            let themes: [String: String]
        }
        guard let url = Bundle.main.resourceURL?
            .appendingPathComponent("bayaan_data/data/quran-themes.ar.json"),
            let data = try? Data(contentsOf: url),
            let catalog = try? JSONDecoder().decode(Catalog.self, from: data)
        else {
            return [:]
        }
        return catalog.themes
    }()

    public func getAyahTheme(verseKey: BayaanCoreModels.VerseKey) -> AyahThemeInfo {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        if let first = try? rustEngine.rawEngine.themesForVerse(verseKey: ffiKey).first {
            let related: [BayaanCoreModels.VerseKey]
            if first.ayahFrom > 0 && first.ayahFrom <= first.ayahTo {
                let cappedEnd = min(first.ayahTo, UInt16(min(Int(UInt16.max), Int(first.ayahFrom) + 11)))
                related = (first.ayahFrom...cappedEnd).map {
                    BayaanCoreModels.VerseKey(surah: first.surahNumber, ayah: $0)
                }
            } else {
                related = [verseKey]
            }
            let arabicTitle = rustEngine.currentLanguage() == .ar
                ? Self.arabicThemeTitles["\(first.surahNumber):\(first.ayahFrom)"]
                : nil
            // The keywords exist in English only.
            let keywords = arabicTitle == nil ? first.keywords : []
            return AyahThemeInfo(
                verseKey: verseKey,
                themeTitle: arabicTitle ?? first.theme,
                summary: keywords.joined(separator: " · "),
                surahId: first.surahNumber,
                ayahFrom: first.ayahFrom,
                ayahTo: first.ayahTo,
                tags: keywords,
                relatedVerses: related
            )
        }
        return AyahThemeInfo(
            verseKey: verseKey,
            themeTitle: "",
            summary: "",
            surahId: verseKey.surah,
            ayahFrom: verseKey.ayah,
            ayahTo: verseKey.ayah,
            tags: [],
            relatedVerses: []
        )
    }

    public func getVerseArabicText(
        verseKey: BayaanCoreModels.VerseKey,
        script: BayaanCoreModels.MushafScript,
        rewayah: BayaanCoreModels.RewayahId
    ) -> String {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        let ffiRewayah: BayaanFFI.RewayahId = switch rewayah {
        case .hafs: .hafs
        case .warsh: .warsh
        case .qalun: .qalun
        case .shubah: .shubah
        case .duri: .duri
        case .susi: .susi
        case .bazzi: .bazzi
        case .qunbul: .qunbul
        }
        if let text = try? rustEngine.rawEngine.getVerseArabicText(rewayah: ffiRewayah, verseKey: ffiKey),
           !text.isEmpty {
            return text
        }
        // The word-by-word rows hold Hafs text only.
        guard rewayah == .hafs else { return "" }
        return rustEngine.wbwForVerse(verseKey: verseKey, language: nil)
            .map(\.textUthmani)
            .joined(separator: " ")
    }

    /// Always constructs the canonical 1-based word-only Hafs WBW audio URL via Rust
    /// (`https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3` — ignoring DB total-token `explicitUrl`
    /// per `origin/develop` `services/wbw/wordAudio.ts:6-31` & ADR-004).
    public func buildWbwAudioUrl(
        verseKey: BayaanCoreModels.VerseKey,
        wordPosition: UInt16,
        explicitUrl: String?
    ) -> String {
        (try? rustEngine.buildWbwWordAudioUrl(surah: verseKey.surah, ayah: verseKey.ayah, position: wordPosition)) ?? ""
    }

    public func setVerseHighlight(
        verseKey: BayaanCoreModels.VerseKey,
        swatchKeyOrHex: String,
        pageNumber: UInt16?
    ) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let color: BayaanFFI.FfiHighlightColor = switch swatchKeyOrHex.lowercased() {
        case "green", "#b8f0c0": .green
        case "blue", "#b0d4ff": .blue
        case "orange", "#ffd4b0": .orange
        case "purple", "#d4b0ff": .purple
        default: .yellow
        }
        _ = try? rustEngine.setVerseHighlightColor(
            id: "hl-\(verseKey.keyString)",
            verseKey: verseKey,
            color: color,
            pageNumber: pageNumber,
            nowMs: nowMs
        )
    }

    public func removeHighlight(verseKey: BayaanCoreModels.VerseKey) {
        _ = try? rustEngine.deleteHighlightsForVerse(verseKey: verseKey)
    }

    public func getAvailableReciters() -> [ReciterOptionModel] {
        guard let list = try? rustEngine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        ) else {
            return []
        }
        let isArabic = rustEngine.currentLanguage() == .ar
        return list.compactMap { r -> ReciterOptionModel? in
            // The mushaf plays a verse by its timings, so as in RN only timed recordings are offered.
            guard let stream = r.rewayat.first(where: \.hasTimestamps) else { return nil }
            let displayName: String = {
                if let resolved = try? rustEngine.reciterDisplayName(reciterId: r.id, arabic: isArabic) {
                    let trimmed = resolved.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        return trimmed
                    }
                }
                if isArabic,
                   let ar = r.nameArabic?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !ar.isEmpty {
                    return ar
                }
                return r.name
            }()
            return ReciterOptionModel(
                id: r.id,
                name: displayName,
                style: stream.rawStyle,
                rewayahId: stream.id,
                audioServerUrl: stream.serverUrl,
                hasTimestamps: true
            )
        }
    }
}
