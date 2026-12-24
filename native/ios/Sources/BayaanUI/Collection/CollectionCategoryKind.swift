import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Exact 7 Ordered Collection Categories (ZERO Highlights Category)

public enum CollectionCategoryKind: String, CaseIterable, Hashable, Sendable, Identifiable {
    case playlists
    case reciters
    case downloads
    case loved
    case bookmarks
    case notes
    case uploads

    public var id: String { rawValue }

    public var tintHex: String {
        switch self {
        case .playlists: return "#6366F1"
        case .reciters: return "#3B82F6"
        case .downloads: return "#10AC84"
        case .loved: return "#FF6B6B"
        case .bookmarks: return "#F59E0B"
        case .notes: return "#3B82F6"
        case .uploads: return "#8B5CF6"
        }
    }

    public var tintColor: Color {
        Color(bayaanHex: tintHex)
    }

    public var accessibilityId: String {
        "collection_category_\(rawValue)"
    }

    public func label(engine: any BayaanEngineProtocol) -> String {
        switch self {
        case .playlists: return Self.t(engine, "common:terms.playlists", fallback: "Playlists", arFallback: "قوائم التشغيل")
        case .reciters: return Self.t(engine, "common:terms.reciters", fallback: "Reciters", arFallback: "القرّاء")
        case .downloads: return Self.t(engine, "common:terms.downloads", fallback: "Downloads", arFallback: "التنزيلات")
        case .loved: return Self.t(engine, "collection:collectionScreen.loved", fallback: "Loved", arFallback: "المحبّبة")
        case .bookmarks: return Self.t(engine, "common:terms.bookmarks", fallback: "Bookmarks", arFallback: "العلامات المرجعية")
        case .notes: return Self.t(engine, "collection:collectionScreen.notes", fallback: "Notes", arFallback: "الملاحظات")
        case .uploads: return Self.t(engine, "common:terms.uploads", fallback: "Uploads", arFallback: "الملفات المستوردة")
        }
    }

    public func emptyText(engine: any BayaanEngineProtocol) -> String {
        switch self {
        case .playlists: return Self.t(engine, "collection:collectionScreen.empty.playlists", fallback: "Create your first playlist", arFallback: "أنشئ أول قائمة تشغيل")
        case .reciters: return Self.t(engine, "collection:collectionScreen.empty.reciters", fallback: "No favorites yet", arFallback: "لا توجد مفضلات بعد")
        case .downloads: return Self.t(engine, "collection:collectionScreen.empty.downloads", fallback: "No downloads yet", arFallback: "لا توجد تنزيلات بعد")
        case .loved: return Self.t(engine, "collection:collectionScreen.empty.loved", fallback: "No loved surahs yet", arFallback: "لا توجد سور محبّبة بعد")
        case .bookmarks: return Self.t(engine, "collection:collectionScreen.empty.bookmarks", fallback: "No bookmarks yet", arFallback: "لا توجد علامات مرجعية بعد")
        case .notes: return Self.t(engine, "collection:collectionScreen.empty.notes", fallback: "No notes yet", arFallback: "لا توجد ملاحظات بعد")
        case .uploads: return Self.t(engine, "collection:collectionScreen.empty.uploads", fallback: "No uploads yet", arFallback: "لا توجد ملفات مستوردة بعد")
        }
    }

    @MainActor
    @ViewBuilder
    public func iconView(size: CGFloat = 22, color: Color? = nil) -> some View {
        let fg = color ?? tintColor
        switch self {
        case .playlists:
            BayaanIconView(.playlist, size: size, color: fg)
        case .reciters:
            CollectionProfileIconView(size: size, color: fg, filled: true)
        case .downloads:
            BayaanIconView(.download, size: size, color: fg)
        case .loved:
            BayaanIconView(.heart, size: size, color: fg, filled: true)
        case .bookmarks:
            BayaanExtendedIconView(.featherBookmark, size: size, color: fg)
        case .notes:
            BayaanExtendedIconView(.featherFileText, size: size, color: fg)
        case .uploads:
            BayaanIconView(.microphone, size: size, color: fg)
        }
    }

    public static func t(
        _ engine: any BayaanEngineProtocol,
        _ key: String,
        fallback: String,
        arFallback: String? = nil,
        language: LanguageCode? = nil
    ) -> String {
        let translated = engine.translateLocalized(key, localizeDigits: true)
        if !translated.isEmpty && translated != key {
            return translated
        }
        let resolved = language ?? engine.currentLanguage()
        if resolved == .ar, let arFallback {
            return arFallback
        }
        return fallback
    }

    public static func tOpt(
        _ engine: (any BayaanEngineProtocol)?,
        _ key: String,
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        if let engine {
            let translated = engine.translateLocalized(key, localizeDigits: true)
            if !translated.isEmpty && translated != key {
                return translated
            }
        }
        return language == .ar ? ar : en
    }

    public static func tWith(
        _ engine: any BayaanEngineProtocol,
        _ key: String,
        params: [TranslationParam],
        fallback: String,
        arFallback: String? = nil,
        language: LanguageCode? = nil
    ) -> String {
        let translated = engine.translateWithLocalized(
            key: key,
            params: params,
            localizeDigits: true
        )
        if !translated.isEmpty && translated != key && !translated.contains("{{") {
            return translated
        }
        let resolved = language ?? engine.currentLanguage()
        let template = (resolved == .ar ? arFallback : nil) ?? fallback
        var result = template
        for param in params {
            result = result.replacingOccurrences(of: "{{\(param.key)}}", with: param.value)
        }
        return engine.localizeDigits(language: resolved, text: result)
    }

    public static func tPlural(
        _ engine: any BayaanEngineProtocol,
        _ key: String,
        count: Int,
        params: [TranslationParam] = [],
        fallback: String,
        arFallback: String? = nil,
        language: LanguageCode? = nil
    ) -> String {
        let formatted = engine.formatNumber(Int64(count))
        var allParams = params
        if !allParams.contains(where: { $0.key == "count" }) {
            allParams.append(TranslationParam(key: "count", value: formatted))
        }
        let localized = engine.translatePlural(
            key: key,
            count: Int64(count),
            params: allParams
        )
        if !localized.isEmpty && localized != key && !localized.contains("{{") {
            return localized
        }
        let resolved = language ?? engine.currentLanguage()
        let template = (resolved == .ar ? arFallback : nil) ?? fallback
        var result = template
        for param in allParams {
            result = result.replacingOccurrences(of: "{{\(param.key)}}", with: param.value)
        }
        return engine.localizeDigits(language: resolved, text: result)
    }
}

public func collectionItemCountSubtitle(count: Int, emptyText: String, engine: any BayaanEngineProtocol) -> String {
    guard count > 0 else { return emptyText }
    let formatted = engine.formatNumber(Int64(count))
    return CollectionCategoryKind.tPlural(
        engine,
        "collection:collectionScreen.itemsCount",
        count: count,
        fallback: count == 1 ? "\(formatted) item" : "\(formatted) items",
        arFallback: count == 1 ? "عنصر واحد" : (count == 2 ? "عنصران" : "\(formatted) عناصر")
    )
}

public func collectionSurahCountLabel(count: Int, engine: any BayaanEngineProtocol) -> String {
    let formatted = engine.formatNumber(Int64(count))
    return CollectionCategoryKind.tPlural(
        engine,
        "common:counts.surahs",
        count: count,
        fallback: count == 1 ? "\(formatted) surah" : "\(formatted) surahs",
        arFallback: count == 0 ? "لا توجد سور" : (count == 1 ? "سورة واحدة" : (count == 2 ? "سورتان" : "\(formatted) سور"))
    )
}

public func collectionDownloadedSurahsLabel(
    count: Int,
    engine: any BayaanEngineProtocol,
    language: LanguageCode? = nil
) -> String {
    let formatted = engine.formatNumber(Int64(count))
    return CollectionCategoryKind.tPlural(
        engine,
        "collection:downloadsScreen.surahsDownloaded",
        count: count,
        fallback: count == 1 ? "\(formatted) surah downloaded" : "\(formatted) surahs downloaded",
        arFallback: count == 0 ? "لا توجد سور منزّلة" : (count == 1 ? "سورة واحدة منزّلة" : (count == 2 ? "سورتان منزّلتان" : "\(formatted) سور منزّلة")),
        language: language
    )
}

public func collectionRewayatCountLabel(
    count: Int,
    engine: any BayaanEngineProtocol,
    language: LanguageCode? = nil
) -> String {
    let formatted = engine.formatNumber(Int64(count))
    return CollectionCategoryKind.tPlural(
        engine,
        "sheets:favoriteReciters.rewayatCount",
        count: count,
        fallback: count == 1 ? "\(formatted) rewayah" : "\(formatted) rewayat",
        arFallback: count == 0 ? "لا توجد روايات" : (count == 1 ? "رواية واحدة" : (count == 2 ? "روايتان" : "\(formatted) روايات")),
        language: language
    )
}

public func collectionRewayahEntryDisplayName(
    slug: String,
    rawFallback: String,
    engine: any BayaanEngineProtocol,
    language: LanguageCode
) -> String {
    M5Formatting.localizedRewayahName(
        slug: slug,
        fallback: rawFallback,
        engine: engine,
        language: language
    )
}

public func collectionRecitationStyleDisplayName(
    _ rawStyle: String,
    engine: any BayaanEngineProtocol,
    language: LanguageCode
) -> String {
    M5Formatting.localizedRecitationStyleRaw(
        rawStyle,
        engine: engine,
        language: language
    )
}

/// "Hafs • Murattal": the line under the reciter in `CollectionTrackRow` (`TrackItem.tsx` `renderRewayatBadge`).
public func collectionRewayatRowLabel(
    _ stream: CatalogRewayatStream,
    engine: any BayaanEngineProtocol,
    language: LanguageCode
) -> String {
    let rewayah = collectionRewayahEntryDisplayName(
        slug: stream.slug,
        rawFallback: stream.displayName,
        engine: engine,
        language: language
    )
    let style = collectionRecitationStyleDisplayName(stream.rawStyle, engine: engine, language: language)
    return style.isEmpty ? rewayah : "\(rewayah) • \(style)"
}

public func collectionFormatStorageBytes(
    _ bytes: UInt64,
    engine: any BayaanEngineProtocol,
    language: LanguageCode
) -> String {
    let formatted = engine.formatStorageBytes(bytes: bytes, language: language)
    let translated = engine.translateWithLocalized(
        key: formatted.unitI18nKey,
        params: [TranslationParam(key: "value", value: formatted.value)],
        localizeDigits: true
    )
    if !translated.isEmpty && translated != formatted.unitI18nKey && !translated.contains("{{") {
        return translated
    }
    let unitAr: String
    let unitEn: String
    switch formatted.unit {
    case .bytes:
        unitAr = "بايت"
        unitEn = "Bytes"
    case .kb:
        unitAr = "كيلوبايت"
        unitEn = "KB"
    case .mb:
        unitAr = "ميغابايت"
        unitEn = "MB"
    case .gb:
        unitAr = "غيغابايت"
        unitEn = "GB"
    }
    return engine.localizeDigits(language: language, text: "\(formatted.value) \(language == .ar ? unitAr : unitEn)")
}

// MARK: - Rewayah Short Label Formatter (`utils/rewayahLabels.ts`)

public func collectionRewayahShortLabel(
    _ rewayah: RewayahId,
    language: LanguageCode = .en,
    engine: (any BayaanEngineProtocol)? = nil
) -> String {
    let key: String
    let en: String
    let ar: String
    switch rewayah {
    case .hafs:
        key = "content:rewayah.short.hafs"
        en = "Hafs"
        ar = "حفص"
    case .warsh:
        key = "content:rewayah.short.warsh"
        en = "Warsh"
        ar = "ورش"
    case .qalun:
        key = "content:rewayah.short.qalun"
        en = "Qalun"
        ar = "قالون"
    case .shubah:
        key = "content:rewayah.short.shubah"
        en = "Shu'bah"
        ar = "شعبة"
    case .duri:
        key = "content:rewayah.short.al-duri-abi-amr"
        en = "Al-Duri (Abu Amr)"
        ar = "الدوري (أبو عمرو)"
    case .susi:
        key = "content:rewayah.short.al-susi"
        en = "Al-Susi"
        ar = "السوسي"
    case .bazzi:
        key = "content:rewayah.short.al-bazzi"
        en = "Al-Bazzi"
        ar = "البزي"
    case .qunbul:
        key = "content:rewayah.short.qunbul"
        en = "Qunbul"
        ar = "قنبل"
    }
    return CollectionCategoryKind.tOpt(engine, key, language: language, en: en, ar: ar)
}

// MARK: - Duration Formatting Helper

public func collectionFormatDuration(
    seconds: UInt32,
    language: LanguageCode = .en,
    engine: (any BayaanEngineProtocol)? = nil
) -> String {
    let mins = seconds / 60
    if mins >= 60 {
        let h = mins / 60
        let m = mins % 60
        if m > 0 {
            if let engine {
                return CollectionCategoryKind.tWith(
                    engine,
                    "collection:systemPlaylist.durationHoursMinutes",
                    params: [
                        TranslationParam(key: "hours", value: "\(h)"),
                        TranslationParam(key: "minutes", value: "\(m)"),
                    ],
                    fallback: "\(h)h \(m)m",
                    arFallback: "\(h) س \(m) د",
                    language: language
                )
            }
            return language == .ar ? "\(h) س \(m) د" : "\(h)h \(m)m"
        }
        if let engine {
            return CollectionCategoryKind.tWith(
                engine,
                "collection:systemPlaylist.durationHours",
                params: [TranslationParam(key: "hours", value: "\(h)")],
                fallback: "\(h)h",
                arFallback: "\(h) س",
                language: language
            )
        }
        return language == .ar ? "\(h) س" : "\(h)h"
    }
    let clampedMins = max(1, mins)
    if let engine {
        return CollectionCategoryKind.tWith(
            engine,
            "collection:systemPlaylist.durationMinutes",
            params: [TranslationParam(key: "minutes", value: "\(clampedMins)")],
            fallback: "\(clampedMins)m",
            arFallback: "\(clampedMins) د",
            language: language
        )
    }
    return language == .ar ? "\(clampedMins) د" : "\(clampedMins)m"
}

public func collectionFormatDurationMs(
    _ ms: UInt64?,
    language: LanguageCode = .en,
    engine: (any BayaanEngineProtocol)? = nil
) -> String? {
    guard let ms, ms > 0 else { return nil }
    let totalSec = Int(ms / 1000)
    let hours = totalSec / 3600
    let mins = (totalSec % 3600) / 60
    let secs = totalSec % 60
    let formatted: String = if hours > 0 {
        String(format: "%d:%02d:%02d", hours, mins, secs)
    } else {
        String(format: "%d:%02d", mins, secs)
    }
    if let engine {
        return engine.localizeDigits(language: language, text: formatted)
    }
    return formatted
}
