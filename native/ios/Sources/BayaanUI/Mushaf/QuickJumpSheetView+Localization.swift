import BayaanCoreModels
import SwiftUI

extension QuickJumpSheetView {
    var activeLanguage: LanguageCode {
        store.language
    }

    var isRTL: Bool {
        store.engine.isLanguageRTL(activeLanguage)
    }

    var headerTracking: CGFloat {
        CGFloat(store.engine.latinLetterSpacing(language: activeLanguage, value: 1.1))
    }

    func t(_ key: String, fallbackEn: String, fallbackAr: String) -> String {
        let val = store.engine.translateLocalized(key, localizeDigits: true)
        if !val.isEmpty && val != key {
            return val
        }
        return isRTL ? fallbackAr : fallbackEn
    }

    func t(
        _ key: String,
        params: [TranslationParam],
        fallbackEn: String,
        fallbackAr: String
    ) -> String {
        let val = store.engine.translateWithLocalized(key: key, params: params, localizeDigits: true)
        if !val.isEmpty && val != key {
            return val
        }
        return isRTL ? fallbackAr : fallbackEn
    }

    func localizedDigits(_ value: Int) -> String {
        store.engine.localizeDigits(language: activeLanguage, text: String(value))
    }

    func localizedDigits(_ text: String) -> String {
        store.engine.localizeDigits(language: activeLanguage, text: text)
    }

    func localizedTabTitle(_ tab: QuickJumpTab) -> String {
        switch tab {
        case .surahs:
            return t("common:terms.surah", fallbackEn: "Surah", fallbackAr: "سورة")
        case .page:
            return t("common:terms.page", fallbackEn: "Page", fallbackAr: "صفحة")
        case .juz:
            return t("common:terms.juz", fallbackEn: "Juz", fallbackAr: "جزء")
        case .hizb:
            let hizb = t("common:terms.hizb", fallbackEn: "Hizb", fallbackAr: "حزب")
            return isRTL ? "\(hizb) / ربع" : "\(hizb) / Rub'"
        case .ayah:
            return t("common:terms.ayah", fallbackEn: "Ayah", fallbackAr: "آية")
        }
    }

    func localizedSortTitle(_ option: SurahBrowseSortOption) -> String {
        switch option {
        case .asc:
            return t("reader:search.sortAsc", fallbackEn: "Asc", fallbackAr: "تصاعدي")
        case .desc:
            return t("reader:search.sortDesc", fallbackEn: "Desc", fallbackAr: "تنازلي")
        case .revelation:
            return t("reader:search.sortRevelation", fallbackEn: "Rev", fallbackAr: "النزول")
        }
    }

    func localizedSurahName(_ surah: SurahMeta?) -> String {
        guard let surah else {
            return t("common:terms.quran", fallbackEn: "Quran", fallbackAr: "القرآن")
        }
        if isRTL {
            return surah.nameArabic.isEmpty ? surah.name : surah.nameArabic
        }
        return surah.name
    }

    func localizedSurahName(forId surahId: UInt16) -> String {
        if let meta = store.surahs.first(where: { $0.id == surahId }) {
            return localizedSurahName(meta)
        }
        return t(
            "common:labels.surahNumber",
            params: [TranslationParam(key: "number", value: "\(surahId)")],
            fallbackEn: "Surah \(surahId)",
            fallbackAr: "سورة \(localizedDigits(Int(surahId)))"
        )
    }

    func localizedPageLabel(_ page: UInt16) -> String {
        t(
            "common:labels.pageNumber",
            params: [TranslationParam(key: "number", value: "\(page)")],
            fallbackEn: "Page \(page)",
            fallbackAr: "صفحة \(localizedDigits(Int(page)))"
        )
    }

    func localizedJuzLabel(_ juz: UInt8) -> String {
        t(
            "common:labels.juzNumber",
            params: [TranslationParam(key: "number", value: "\(juz)")],
            fallbackEn: "Juz \(juz)",
            fallbackAr: "الجزء \(localizedDigits(Int(juz)))"
        )
    }

    func localizedJuzBrowseTitle(_ juz: Int) -> String {
        if juz == 30 {
            let amma = t("reader:search.juzAmma", fallbackEn: "Juz 'Amma", fallbackAr: "جزء عمّ")
            return "\(amma) (\(localizedDigits(30)))"
        }
        if juz == 29 {
            let tabarak = t("reader:search.juzTabarak", fallbackEn: "Juz Tabarak", fallbackAr: "جزء تبارك")
            return "\(tabarak) (\(localizedDigits(29)))"
        }
        return localizedJuzLabel(UInt8(juz))
    }

    func localizedAyahCount(_ count: Int) -> String {
        let raw = store.engine.translatePlural(
            key: "common:counts.ayahs",
            count: Int64(count),
            params: [TranslationParam(key: "count", value: "\(count)")]
        )
        if !raw.isEmpty && raw != "common:counts.ayahs" {
            return localizedDigits(raw)
        }
        return isRTL ? "\(localizedDigits(count)) آية" : "\(count) verses"
    }

    func localizedSurahCount(_ count: Int) -> String {
        let raw = store.engine.translatePlural(
            key: "common:counts.surahs",
            count: Int64(count),
            params: [TranslationParam(key: "count", value: "\(count)")]
        )
        if !raw.isEmpty && raw != "common:counts.surahs" {
            return localizedDigits(raw)
        }
        return isRTL ? "\(localizedDigits(count)) سورة" : "\(count) Surahs"
    }

    func localizedQuarterLabel(_ quarter: Int) -> String {
        if isRTL {
            switch quarter {
            case 0: return "البداية"
            case 1: return "الربع"
            case 2: return "النصف"
            default: return "٣ أرباع"
            }
        }
        return Self.quarterLabel(quarter)
    }

    func localizedResultLabels(for result: QuickJumpResult) -> (primary: String, secondary: String) {
        guard isRTL else {
            return (result.primaryLabel, result.secondaryLabel)
        }
        switch result {
        case .surah(let surah, let startPage, _, _):
            let primary = "\(localizedDigits(Int(surah.id))). \(localizedSurahName(surah))"
            let revKey = surah.revelationPlace == .makkah ? "common:revelation.Makkah" : "common:revelation.Madinah"
            let rev = t(
                revKey,
                fallbackEn: surah.revelationPlace == .makkah ? "Meccan" : "Medinan",
                fallbackAr: surah.revelationPlace == .makkah ? "مكية" : "مدنية"
            )
            let secondary = "\(rev) · \(localizedAyahCount(Int(surah.versesCount))) · \(localizedPageLabel(startPage))"
            return (primary, secondary)

        case .verse(let vk, _, let rawPrimary, let rawSecondary):
            // Localized by `shownVerseResult`; `vk` is the Hafs verse, not the number to show.
            if store.rewayah != .hafs {
                return (rawPrimary, rawSecondary)
            }
            let primary = "\(localizedSurahName(forId: vk.surah)) \(localizedDigits(vk.keyString))"
            let secondary = t(
                "reader:search.verse",
                params: [TranslationParam(key: "number", value: "\(vk.ayah)")],
                fallbackEn: "Verse \(vk.ayah)",
                fallbackAr: "آية \(localizedDigits(Int(vk.ayah)))"
            )
            return (primary, secondary)

        case .page(let p, let rawPrimary, let rawSecondary):
            if rawPrimary.contains("ربع") {
                return (rawPrimary, rawSecondary)
            }
            let surah = MushafMetadata.surahOnPageFallback(p, surahs: store.surahs, script: store.script)
            let juz = MushafMetadata.juzForPage(p, script: store.script)
            return (localizedPageLabel(p), "\(localizedSurahName(surah)) · \(localizedJuzLabel(juz))")

        case .juz(let j, let startPage, _, _):
            let opening = MushafMetadata.surahOnPageFallback(startPage, surahs: store.surahs, script: store.script)
            return (localizedJuzBrowseTitle(Int(j)), "\(localizedSurahName(opening)) · \(localizedPageLabel(startPage))")

        case .hizb(let h, let startPage, _, _):
            let juz = MushafMetadata.juzForPage(startPage, script: store.script)
            let opening = MushafMetadata.surahOnPageFallback(startPage, surahs: store.surahs, script: store.script)
            let primary = "الحزب \(localizedDigits(Int(h)))"
            let secondary = "\(localizedJuzLabel(juz)) · \(localizedSurahName(opening)) · \(localizedPageLabel(startPage))"
            return (primary, secondary)
        }
    }

    private static func quarterLabel(_ quarter: Int) -> String {
        switch quarter {
        case 0: return "Start"
        case 1: return "¼"
        case 2: return "½"
        default: return "¾"
        }
    }
}
