import BayaanCoreModels
import Foundation
import SwiftUI

/// All 21 canonical `origin/develop` color rules: **20 Hafs-only Tajweed rules + `silah` (`#8A4FFF`)**
/// matching `mushaf_contract_reference.json` (`constants/tajweedColors.ts:2-48`) and Rust `TAJWEED_RULE_DEFINITIONS`.
///
/// Retired categories (`tashil`, `madd`, `ibdal`, `taghliz`, `minor`) are intentionally omitted/unpainted.
public enum TajweedRule: String, CaseIterable, Sendable, Identifiable {
    case maddaNecessary = "madda_necessary"
    case maddaObligatoryMottasel = "madda_obligatory_mottasel"
    case maddaObligatoryMonfasel = "madda_obligatory_monfasel"
    case maddaPermissible = "madda_permissible"
    case maddaNormal = "madda_normal"
    case customAlefMaksora = "custom-alef-maksora"
    case ghunnah = "ghunnah"
    case idghamGhunnah = "idgham_ghunnah"
    case idghamShafawi = "idgham_shafawi"
    case ikhafa = "ikhafa"
    case ikhafaShafawi = "ikhafa_shafawi"
    case iqlab = "iqlab"
    case qalaqah = "qalaqah"
    case tafkhim = "tafkhim"
    case idghamMutajanisayn = "idgham_mutajanisayn"
    case idghamMutaqaribayn = "idgham_mutaqaribayn"
    case idghamWoGhunnah = "idgham_wo_ghunnah"
    case slnt = "slnt"
    case hamWasl = "ham_wasl"
    case laamShamsiyah = "laam_shamsiyah"
    case silah = "silah"

    public var id: String { rawValue }

    /// The 20 Hafs-only Tajweed rules (excluding non-Hafs `silah`).
    public static var hafsRules: [TajweedRule] {
        allCases.filter { $0 != .silah }
    }

    /// True for the 20 Hafs-only Tajweed rules (`false` for non-Hafs `silah` `#8A4FFF`).
    public var isHafsOnly: Bool { self != .silah }

    /// Exact `origin/develop` Hafs-only gate (`isTajweedEnabled(showTajweed, textRewayah)`).
    public static func isTajweedAllowed(for rewayah: RewayahId) -> Bool {
        rewayah == .hafs
    }

    /// Whole-word Rewayah Diff Background (`rgba(255, 107, 53, 0.30)` = `0x4DFF6B35`).
    public static let rewayahDiffBackground = Color(.sRGB, red: 1.0, green: 107.0 / 255.0, blue: 53.0 / 255.0, opacity: 0.30)

    /// Silah foreground color (`#8A4FFF`).
    public static let silahColor = Color(.sRGB, red: 0x8A / 255.0, green: 0x4F / 255.0, blue: 0xFF / 255.0, opacity: 1.0)

    public var displayName: String {
        switch self {
        case .maddaNecessary: return "Madd Lazim (6)"
        case .maddaObligatoryMottasel, .maddaObligatoryMonfasel: return "Madd Wajib (4–5)"
        case .maddaPermissible: return "Madd Jaiz (2/4/6)"
        case .maddaNormal, .customAlefMaksora: return "Madd Tabi'i (2)"
        case .ghunnah, .idghamGhunnah, .idghamShafawi, .ikhafa, .ikhafaShafawi:
            return "Ghunnah / Idgham / Ikhfa"
        case .iqlab: return "Iqlab"
        case .qalaqah: return "Qalqalah"
        case .tafkhim, .idghamMutajanisayn, .idghamMutaqaribayn, .idghamWoGhunnah:
            return "Tafkhim / Idgham w/o Ghunnah"
        case .slnt, .hamWasl, .laamShamsiyah:
            return "Silent / Hamzat Wasl / Lam Shamsiyyah"
        case .silah: return "Silah"
        }
    }

    public var arabicName: String {
        switch self {
        case .maddaNecessary: return "مد لازم"
        case .maddaObligatoryMottasel, .maddaObligatoryMonfasel: return "مد واجب"
        case .maddaPermissible: return "مد جائز"
        case .maddaNormal, .customAlefMaksora: return "مد طبيعي"
        case .ghunnah, .idghamGhunnah, .idghamShafawi, .ikhafa, .ikhafaShafawi:
            return "غنة / إخفاء / إدغام"
        case .iqlab: return "إقلاب"
        case .qalaqah: return "قلقلة"
        case .tafkhim, .idghamMutajanisayn, .idghamMutaqaribayn, .idghamWoGhunnah:
            return "تفخيم"
        case .slnt, .hamWasl, .laamShamsiyah:
            return "همزة وصل / لام شمسية"
        case .silah: return "صلة"
        }
    }

    public var lightColorHex: UInt32 {
        switch self {
        case .maddaNecessary:
            return 0xFFBF0100
        case .maddaObligatoryMottasel, .maddaObligatoryMonfasel:
            return 0xFFFF3EAE
        case .maddaPermissible:
            return 0xFFF47215
        case .maddaNormal, .customAlefMaksora:
            return 0xFFC38A07
        case .ghunnah, .idghamGhunnah, .idghamShafawi, .ikhafa, .ikhafaShafawi, .iqlab:
            return 0xFF0CBF71
        case .qalaqah:
            return 0xFF57CFFF
        case .tafkhim, .idghamMutajanisayn, .idghamMutaqaribayn, .idghamWoGhunnah:
            return 0xFF0088C7
        case .slnt, .hamWasl, .laamShamsiyah:
            return 0xFFAAAAAA
        case .silah:
            return 0xFF8A4FFF
        }
    }

    public func color(isDarkMode: Bool) -> Color {
        let r = Double((lightColorHex >> 16) & 0xFF) / 255.0
        let g = Double((lightColorHex >> 8) & 0xFF) / 255.0
        let b = Double(lightColorHex & 0xFF) / 255.0
        guard isDarkMode else {
            return Color(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
        }
        return Self.lightenForDarkSurface(r: r, g: g, b: b)
    }

    /// Rainbow pill gradient preview colors matching `MushafSettingsContent.tsx`.
    public static func gradientPreviewColors(isDarkMode: Bool) -> [Color] {
        [
            TajweedRule.maddaNecessary.color(isDarkMode: isDarkMode),
            TajweedRule.maddaObligatoryMottasel.color(isDarkMode: isDarkMode),
            TajweedRule.maddaPermissible.color(isDarkMode: isDarkMode),
            TajweedRule.maddaNormal.color(isDarkMode: isDarkMode),
            TajweedRule.ghunnah.color(isDarkMode: isDarkMode),
            TajweedRule.qalaqah.color(isDarkMode: isDarkMode),
            TajweedRule.tafkhim.color(isDarkMode: isDarkMode),
        ]
    }

    public static func fromRuleKey(_ key: String) -> TajweedRule? {
        TajweedRule(rawValue: key)
    }

    /// Lightens each RGB/HSL component by +28..30% for crisp readability on dark Mushaf surfaces.
    private static func lightenForDarkSurface(r: Double, g: Double, b: Double) -> Color {
        let factor = 0.28
        return Color(
            .sRGB,
            red: min(1.0, max(0.0, r + (1.0 - r) * factor)),
            green: min(1.0, max(0.0, g + (1.0 - g) * factor)),
            blue: min(1.0, max(0.0, b + (1.0 - b) * factor)),
            opacity: 1.0
        )
    }
}

public struct TajweedTextSpan: Hashable, Sendable {
    public let start: Int
    public let endExclusive: Int
    public let rule: TajweedRule

    public init(start: Int, endExclusive: Int, rule: TajweedRule) {
        self.start = start
        self.endExclusive = endExclusive
        self.rule = rule
    }
}

/// Pure presentation helper applying Rust-computed character-offset Tajweed spans
/// (`FfiTajweedSpan`) and Allah/Rabb spans (`FfiAllahNameSpan`) onto SwiftUI `AttributedString`.
///
/// Zero Tajweed or Allah-name rule parsing lives in Swift — all linguistic analysis runs
/// strictly inside Rust `bayaan-mushaf` (`tajweed.rs`, `reading.rs`).
public enum TajweedSpanRenderer {
    /// Applies Rust-computed character-offset Tajweed and optional Allah/Rabb spans to `text`.
    public static func attributedString(
        text: String,
        tajweedSpans: [LineTajweedSpanModel] = [],
        allahNameSpans: [AllahNameSpanModel] = [],
        defaultColor: Color,
        isDarkMode: Bool,
        tajweedEnabled: Bool = true,
        highlightDivineNames: Bool = false,
        divineNameColor: Color = AllahNameHighlightPalette.gold.color(isDark: false)
    ) -> AttributedString {
        var attr = AttributedString(text)
        attr.foregroundColor = defaultColor
        let scalars = text.unicodeScalars
        let total = scalars.count

        if tajweedEnabled && !tajweedSpans.isEmpty {
            for span in tajweedSpans {
                let s = max(0, min(Int(span.startChar), total))
                let e = max(s, min(Int(span.endChar), total))
                guard e > s else { continue }
                let startScalar = scalars.index(scalars.startIndex, offsetBy: s)
                let endScalar = scalars.index(scalars.startIndex, offsetBy: e)
                if let attrStart = AttributedString.Index(startScalar, within: attr),
                   let attrEnd = AttributedString.Index(endScalar, within: attr) {
                    let color = TajweedRule.fromRuleKey(span.ruleKey)?.color(isDarkMode: isDarkMode)
                        ?? Color(argb: span.colorArgb)
                    attr[attrStart..<attrEnd].foregroundColor = color
                }
            }
        }

        if highlightDivineNames && !allahNameSpans.isEmpty {
            for span in allahNameSpans {
                let s = max(0, min(Int(span.startChar), total))
                let e = max(s, min(Int(span.endChar), total))
                guard e > s else { continue }
                let startScalar = scalars.index(scalars.startIndex, offsetBy: s)
                let endScalar = scalars.index(scalars.startIndex, offsetBy: e)
                if let attrStart = AttributedString.Index(startScalar, within: attr),
                   let attrEnd = AttributedString.Index(endScalar, within: attr) {
                    attr[attrStart..<attrEnd].foregroundColor = divineNameColor
                }
            }
        }

        return attr
    }

    /// Slices verse-level Rust `LineTajweedSpanModel` spans to a word's character range `[startChar, endChar)`.
    public static func sliceTajweedSpans(
        _ spans: [LineTajweedSpanModel],
        startChar: UInt32,
        endChar: UInt32
    ) -> [LineTajweedSpanModel] {
        guard endChar > startChar, !spans.isEmpty else { return [] }
        return spans.compactMap { span in
            let lo = max(span.startChar, startChar)
            let hi = min(span.endChar, endChar)
            guard hi > lo else { return nil }
            return LineTajweedSpanModel(
                ruleKey: span.ruleKey,
                colorHex: span.colorHex,
                colorArgb: span.colorArgb,
                startChar: lo - startChar,
                endChar: hi - startChar
            )
        }
    }

    /// Slices verse-level Rust `AllahNameSpanModel` spans to a word's character range `[startChar, endChar)`.
    public static func sliceAllahSpans(
        _ spans: [AllahNameSpanModel],
        startChar: UInt32,
        endChar: UInt32
    ) -> [AllahNameSpanModel] {
        guard endChar > startChar, !spans.isEmpty else { return [] }
        return spans.compactMap { span in
            let lo = max(span.startChar, startChar)
            let hi = min(span.endChar, endChar)
            guard hi > lo else { return nil }
            return AllahNameSpanModel(
                startByte: 0,
                endByte: 0,
                startChar: lo - startChar,
                endChar: hi - startChar
            )
        }
    }
}
