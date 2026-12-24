import BayaanCoreModels
import CoreText
import SwiftUI

// MARK: - Surah Header (`SurahDivider.tsx`)

/// The `quran-common.ttf` frame (U+E000) across the rect, drawn 0.85 high as the mushaf does.
private struct PlayerSurahFrameShape: Shape {
    /// The glyph is 804.6875 wide and 100 high at 100 pt.
    static let aspectRatio: CGFloat = 804.6875 / 100

    /// Shapes mirror in right-to-left by default; the glyph is drawn as it is.
    var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }

    func path(in rect: CGRect) -> Path {
        guard let font = BayaanAssetResolver.shared.ctFont(filename: "quran-common.ttf", size: 100) else {
            return Path()
        }
        var character = BayaanSurahHeaderGlyphs.dividerChar
        var glyph: CGGlyph = 0
        guard CTFontGetGlyphsForCharacters(font, &character, &glyph, 1), glyph != 0,
              let outline = CTFontCreatePathForGlyph(font, glyph, nil)
        else { return Path() }
        var advance = CGSize.zero
        CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
        guard advance.width > 1 else { return Path() }
        let scale = rect.width / advance.width
        // Glyph coordinates run upwards from the baseline.
        let baseline = rect.midY + (CTFontGetAscent(font) - CTFontGetDescent(font)) / 2 * scale
        let transform = CGAffineTransform(
            a: scale,
            b: 0,
            c: 0,
            d: -scale * 0.85,
            tx: rect.minX,
            ty: rect.midY + (baseline - rect.midY) * 0.85
        )
        return Path(outline).applying(transform)
    }
}

struct PlayerSurahDividerView: View {
    let surahNumber: UInt16
    let name: String
    let spokenName: String
    let frameColor: Color
    let nameColor: Color

    var body: some View {
        PlayerSurahFrameShape()
            .fill(frameColor)
            .aspectRatio(PlayerSurahFrameShape.aspectRatio, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    PlayerSurahNameQCFView(
                        surahNumber: surahNumber,
                        // `NAME_SCALE` of the frame's font size, which is its height.
                        fontSize: geometry.size.width / PlayerSurahFrameShape.aspectRatio * 0.32,
                        color: nameColor,
                        fallbackText: name
                    )
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
            .padding(.vertical, BayaanScale.vs(4))
            .accessibilityElement()
            .accessibilityLabel(spokenName)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("player_surah_header")
    }
}
