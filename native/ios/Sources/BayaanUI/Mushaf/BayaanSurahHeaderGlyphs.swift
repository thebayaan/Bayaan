import BayaanCoreModels
import CoreText
import Foundation

/// Exact QCF Surah Name codepoints (`surah-name-qcf.ttf`) ported 1:1 from
/// `Bayaan/constants/surahNameGlyphs.ts` (each glyph includes decorative "سورة" icon).
public enum BayaanSurahHeaderGlyphs {
    public static let dividerChar: UniChar = 0xE000

    public static let qcfCodepoints: [UInt32] = [
        // Surahs 1-21
        0xFC45, 0xFC46, 0xFC47, 0xFC4A, 0xFC4B, 0xFC4E, 0xFC4F, 0xFC51,
        0xFC52, 0xFC53, 0xFC55, 0xFC56, 0xFC58, 0xFC5A, 0xFC5B, 0xFC5C,
        0xFC5D, 0xFC5E, 0xFC61, 0xFC62, 0xFC64,
        // Surahs 22-114
        0xFB51, 0xFB52, 0xFB54, 0xFB55, 0xFB57, 0xFB58, 0xFB5A, 0xFB5B,
        0xFB5D, 0xFB5E, 0xFB60, 0xFB61, 0xFB63, 0xFB64, 0xFB66, 0xFB67,
        0xFB69, 0xFB6A, 0xFB6C, 0xFB6D, 0xFB6F, 0xFB70, 0xFB72, 0xFB73,
        0xFB75, 0xFB76, 0xFB78, 0xFB79, 0xFB7B, 0xFB7C, 0xFB7E, 0xFB7F,
        0xFB81, 0xFB82, 0xFB84, 0xFB85, 0xFB87, 0xFB88, 0xFB8A, 0xFB8B,
        0xFB8D, 0xFB8E, 0xFB90, 0xFB91, 0xFB93, 0xFB94, 0xFB96, 0xFB97,
        0xFB99, 0xFB9A, 0xFB9C, 0xFB9D, 0xFB9F, 0xFBA0, 0xFBA2, 0xFBA3,
        0xFBA5, 0xFBA6, 0xFBA8, 0xFBA9, 0xFBAB, 0xFBAC, 0xFBAE, 0xFBAF,
        0xFBB1, 0xFBB2, 0xFBB4, 0xFBB5, 0xFBB7, 0xFBB8, 0xFBBA, 0xFBBB,
        0xFBBD, 0xFBBE, 0xFBC0, 0xFBC1, 0xFBD3, 0xFBD4, 0xFBD6, 0xFBD7,
        0xFBD9, 0xFBDA, 0xFBDC, 0xFBDD, 0xFBDF, 0xFBE0, 0xFBE2, 0xFBE3,
        0xFBE5, 0xFBE6, 0xFBE8, 0xFBE9, 0xFBEB,
    ]

    public static func qcfScalar(for surahNumber: UInt16) -> UnicodeScalar? {
        let idx = Int(surahNumber) - 1
        guard idx >= 0, idx < qcfCodepoints.count else { return nil }
        return UnicodeScalar(qcfCodepoints[idx])
    }

    public static func fontFilename(for renderer: MushafRenderer, rewayah: RewayahId) -> String {
        switch renderer.effective(for: rewayah) {
        case .dkV1:
            return "DigitalKhattQuranicV1.otf"
        case .dkIndopak where rewayah == .hafs:
            return "DigitalKhattIndoPak.otf"
        case .dkV2, .dkIndopak, .qcfV2:
            return "DigitalKhattFont.otf"
        }
    }

    public static func fontFilename(for script: MushafScript) -> String {
        switch script {
        case .indoPak:
            return "DigitalKhattIndoPak.otf"
        case .madani1405:
            return "DigitalKhattQuranicV1.otf"
        case .madani1421, .madani1441, .qcfV1, .qcfV2:
            return "DigitalKhattFont.otf"
        }
    }
}
