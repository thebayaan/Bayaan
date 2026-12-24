import BayaanCoreModels
import SwiftUI

// MARK: - 8-Pointed Rosette Ayah Medallion

public struct AyahMedallionView: View {
    public let ayahNumber: Int
    public let diameter: CGFloat
    public let isBookmarked: Bool
    public let themeSpec: MushafReadingThemeSpec

    public init(
        ayahNumber: Int,
        diameter: CGFloat,
        isBookmarked: Bool,
        themeSpec: MushafReadingThemeSpec
    ) {
        self.ayahNumber = ayahNumber
        self.diameter = diameter
        self.isBookmarked = isBookmarked
        self.themeSpec = themeSpec
    }

    public var body: some View {
        let ornamentColor = isBookmarked ? themeSpec.bookmarkRibbon : themeSpec.ayahOrnament
        let innerSize = diameter * 0.68

        ZStack {
            Rectangle()
                .fill(ornamentColor.opacity(0.14))
                .frame(width: innerSize, height: innerSize)
                .overlay(Rectangle().stroke(ornamentColor.opacity(0.75), lineWidth: 0.9))

            Rectangle()
                .fill(ornamentColor.opacity(0.12))
                .frame(width: innerSize, height: innerSize)
                .overlay(Rectangle().stroke(ornamentColor.opacity(0.75), lineWidth: 0.9))
                .rotationEffect(.degrees(45))

            Circle()
                .fill(themeSpec.background)
                .frame(width: diameter * 0.64, height: diameter * 0.64)
                .overlay(
                    Circle().stroke(ornamentColor.opacity(0.65), lineWidth: 0.75)
                )

            Text(MushafMetadata.toEasternArabicDigits(ayahNumber))
                .font(.system(size: max(8, diameter * 0.42), weight: .bold, design: .serif))
                .foregroundStyle(ornamentColor)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .frame(width: diameter, height: diameter)
    }
}
