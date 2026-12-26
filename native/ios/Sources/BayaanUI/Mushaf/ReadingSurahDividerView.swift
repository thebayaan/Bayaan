import BayaanCoreModels
import CoreText
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Ornamental Calligraphic SurahDivider (`SurahDivider.tsx` 1:1)

struct ReadingSurahDividerView: View {
    let surahNumber: UInt16
    let width: CGFloat
    let dividerColor: Color
    let nameColor: Color
    var fallbackLabel: String? = nil
    /// Name of the surah, read after its number.
    var accessibilityName: String? = nil
    var language: LanguageCode = .en

    private var spokenName: String {
        [fallbackLabel ?? "Surah \(surahNumber)", accessibilityName].compactMap { $0 }.joined(separator: ", ")
    }

    private var computedHeight: CGFloat {
        // `quran-common.ttf` U+E000 has advance ~804.7 @100pt and ascent+descent = 100 @100pt -> ratio ~0.1243
        max(36, width * (100.0 / 804.6875))
    }

    var body: some View {
        #if os(iOS)
        ReadingSurahDividerUIViewRepresentable(
            surahNumber: surahNumber,
            targetWidth: width,
            dividerColor: UIColor(dividerColor),
            nameColor: UIColor(nameColor),
            spokenName: spokenName
        )
        .frame(width: width, height: computedHeight)
        #else
        Text(fallbackLabel ?? "Surah \(surahNumber)")
            .font(BayaanFont.ui(size: 18, weight: .semibold, language: language))
            .foregroundStyle(nameColor)
            .frame(width: width, height: 36)
            .accessibilityLabel(spokenName)
            .accessibilityAddTraits(.isHeader)
        #endif
    }
}

#if os(iOS)
private struct ReadingSurahDividerUIViewRepresentable: UIViewRepresentable {
    let surahNumber: UInt16
    let targetWidth: CGFloat
    let dividerColor: UIColor
    let nameColor: UIColor
    let spokenName: String

    func makeUIView(context: Context) -> ReadingSurahDividerCanvasUIView {
        let view = ReadingSurahDividerCanvasUIView()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.contentMode = .redraw
        view.isAccessibilityElement = true
        view.accessibilityTraits = .header
        return view
    }

    func updateUIView(_ uiView: ReadingSurahDividerCanvasUIView, context: Context) {
        uiView.accessibilityLabel = spokenName
        uiView.configure(
            surahNumber: surahNumber,
            targetWidth: targetWidth,
            dividerColor: dividerColor,
            nameColor: nameColor
        )
    }
}

private final class ReadingSurahDividerCanvasUIView: UIView {
    private var surahNumber: UInt16 = 1
    private var targetWidth: CGFloat = 320
    private var dividerColor: UIColor = .secondaryLabel
    private var nameColor: UIColor = .label

    func configure(surahNumber: UInt16, targetWidth: CGFloat, dividerColor: UIColor, nameColor: UIColor) {
        self.surahNumber = surahNumber
        self.targetWidth = max(100, targetWidth)
        self.dividerColor = dividerColor
        self.nameColor = nameColor
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.clear(rect)

        let resolver = BayaanAssetResolver.shared
        let width = min(bounds.width, targetWidth)
        let xOrigin = (bounds.width - width) * 0.5
        let centerX = xOrigin + width * 0.5
        let centerY = bounds.height * 0.5

        var scaledSize: CGFloat = bounds.height

        // 1. Ornamental divider (`quran-common.ttf` U+E000) scaled to full `width`, `scaleY = 0.85`
        if let probe = resolver.ctFont(filename: "quran-common.ttf", size: 100) {
            var ch = BayaanSurahHeaderGlyphs.dividerChar
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(probe, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(probe, .horizontal, &gid, &adv, 1)
                if adv.width > 1 {
                    scaledSize = 100.0 * (width / adv.width)
                }
                if let divFont = resolver.ctFont(filename: "quran-common.ttf", size: scaledSize) {
                    var sAdv = CGSize.zero
                    CTFontGetAdvancesForGlyphs(divFont, .horizontal, &gid, &sAdv, 1)
                    let divAsc = CTFontGetAscent(divFont)
                    let divDesc = CTFontGetDescent(divFont)
                    let divGlyphH = divAsc + divDesc
                    let baselineY = max(0, (bounds.height - divGlyphH) * 0.5) + divAsc
                    let drawX = xOrigin + (width - sAdv.width) * 0.5

                    ctx.saveGState()
                    ctx.textMatrix = .identity
                    ctx.translateBy(x: centerX, y: centerY)
                    ctx.scaleBy(x: 1.0, y: 0.85)
                    ctx.translateBy(x: -centerX, y: -centerY)
                    ctx.translateBy(x: 0, y: baselineY)
                    ctx.scaleBy(x: 1.0, y: -1.0)
                    ctx.setFillColor(dividerColor.cgColor)
                    var pos = CGPoint(x: drawX, y: 0)
                    CTFontDrawGlyphs(divFont, &gid, &pos, 1, ctx)
                    ctx.restoreGState()
                }
            }
        }

        // 2. Calligraphic Surah Name (`surah-name-qcf.ttf`) at exact `SurahDivider.tsx:16` `NAME_SCALE = 0.32`,
        //    centered via SkParagraph font-metrics (`SkiaSurahHeader.tsx:104-112`) rather than ink bbox.
        let nameSize = scaledSize * 0.32
        if let scalar = BayaanSurahHeaderGlyphs.qcfScalar(for: surahNumber),
           let qcfFont = resolver.ctFont(filename: "surah-name-qcf.ttf", size: nameSize) {
            var ch = UniChar(scalar.value)
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(qcfFont, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(qcfFont, .horizontal, &gid, &adv, 1)
                let qAsc = CTFontGetAscent(qcfFont)
                let qDesc = CTFontGetDescent(qcfFont)
                let x = -adv.width * 0.5
                let yOff = -(qAsc - qDesc) * 0.5

                ctx.saveGState()
                ctx.beginTransparencyLayer(in: bounds, auxiliaryInfo: nil)
                ctx.saveGState()
                ctx.textMatrix = .identity
                ctx.translateBy(x: centerX, y: centerY)
                ctx.scaleBy(x: 1.0, y: -1.0)
                ctx.setFillColor(nameColor.cgColor)
                var pos = CGPoint(x: x, y: yOff)
                CTFontDrawGlyphs(qcfFont, &gid, &pos, 1, ctx)
                ctx.restoreGState()
                ctx.setBlendMode(.sourceIn)
                ctx.setFillColor(nameColor.cgColor)
                ctx.fill(bounds)
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            }
        }
    }
}
#endif
