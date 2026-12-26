import BayaanCoreModels
import SwiftUI

// MARK: - Ornamental Surah Header Banner

public struct OrnamentalSurahBannerView: View {
    public let surahNumber: UInt16?
    public let surahs: [SurahMeta]
    public let bannerDescriptor: SurahBannerDescriptorModel?
    public let lineHeight: CGFloat
    public let contentWidth: CGFloat
    public let baseFontSize: CGFloat
    public let mushafFont: Font
    public let themeSpec: MushafReadingThemeSpec

    public init(
        surahNumber: UInt16?,
        surahs: [SurahMeta],
        bannerDescriptor: SurahBannerDescriptorModel? = nil,
        lineHeight: CGFloat,
        contentWidth: CGFloat,
        baseFontSize: CGFloat,
        mushafFont: Font,
        themeSpec: MushafReadingThemeSpec
    ) {
        self.surahNumber = surahNumber
        self.surahs = surahs
        self.bannerDescriptor = bannerDescriptor
        self.lineHeight = lineHeight
        self.contentWidth = contentWidth
        self.baseFontSize = baseFontSize
        self.mushafFont = mushafFont
        self.themeSpec = themeSpec
    }

    public var body: some View {
        let meta = surahNumber.flatMap { id in surahs.first { $0.id == id } }
        let title = bannerDescriptor?.nameArabicPrefixed
            ?? meta.map { "سورة \($0.nameArabic)" }
            ?? "سورة"
        let placeLabel: String? = bannerDescriptor?.revelationLabelAr
            ?? meta.map { $0.revelationPlace == .makkah ? "مكية" : "مدنية" }
        let countLabel: String? = bannerDescriptor.map { "آياتها \($0.ayahCountLocalized)" }
            ?? meta.map { "آياتها \(MushafMetadata.toEasternArabicDigits(Int($0.versesCount)))" }

        let bannerHeight = max(22, lineHeight * 0.80)
        let diamondSize = min(max(7, bannerHeight * 0.36), 12)

        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(themeSpec.surahBannerFill)
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(themeSpec.surahBannerBorder, lineWidth: 1.3)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(themeSpec.surahBannerBorder.opacity(0.45), lineWidth: 0.75)
                .padding(2.5)

            HStack(spacing: 8) {
                FiligreeDiamondView(color: themeSpec.ayahOrnament)
                    .frame(width: diamondSize, height: diamondSize)

                if contentWidth > 220, let countLabel {
                    Text(countLabel)
                        .font(.system(size: min(max(8.5, baseFontSize * 0.40), 11.5), weight: .medium))
                        .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                }

                Spacer(minLength: 4)

                Text(title)
                    .font(mushafFont)
                    .fontWeight(.semibold)
                    .foregroundStyle(themeSpec.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Spacer(minLength: 4)

                if contentWidth > 220, let placeLabel {
                    Text(placeLabel)
                        .font(.system(size: min(max(8.5, baseFontSize * 0.40), 11.5), weight: .medium))
                        .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                }

                FiligreeDiamondView(color: themeSpec.ayahOrnament)
                    .frame(width: diamondSize, height: diamondSize)
            }
            .padding(.horizontal, 12)
        }
        .frame(height: bannerHeight)
    }
}

// MARK: - Geometric Ornaments

private struct FiligreeDiamondView: View {
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            Path { path in
                path.move(to: CGPoint(x: w / 2, y: 0))
                path.addLine(to: CGPoint(x: w, y: h / 2))
                path.addLine(to: CGPoint(x: w / 2, y: h))
                path.addLine(to: CGPoint(x: 0, y: h / 2))
                path.closeSubpath()
            }
            .fill(color.opacity(0.22))
            .overlay(
                Path { path in
                    path.move(to: CGPoint(x: w / 2, y: 0))
                    path.addLine(to: CGPoint(x: w, y: h / 2))
                    path.addLine(to: CGPoint(x: w / 2, y: h))
                    path.addLine(to: CGPoint(x: 0, y: h / 2))
                    path.closeSubpath()
                }
                .stroke(color.opacity(0.85), lineWidth: 1)
            )
        }
    }
}
