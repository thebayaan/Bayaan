import BayaanCoreModels
import SwiftUI

// MARK: - Basmallah Line

public struct BasmallahLineView: View {
    public let text: String
    public let font: Font
    public let lineHeight: CGFloat
    public let themeSpec: MushafReadingThemeSpec
    public let isRecited: Bool

    public init(
        text: String = "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ",
        font: Font,
        lineHeight: CGFloat,
        themeSpec: MushafReadingThemeSpec,
        isRecited: Bool = false
    ) {
        self.text = text
        self.font = font
        self.lineHeight = lineHeight
        self.themeSpec = themeSpec
        self.isRecited = isRecited
    }

    public var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(themeSpec.ayahOrnament.opacity(0.45))
                .frame(width: 3.2, height: 3.2)
            Text(text)
                .font(font)
                .fontWeight(.medium)
                .foregroundStyle(themeSpec.basmalaColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Circle()
                .fill(themeSpec.ayahOrnament.opacity(0.45))
                .frame(width: 3.2, height: 3.2)
        }
        .frame(maxHeight: lineHeight)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(isRecited ? themeSpec.activeVerseFill : Color.clear)
        )
        .frame(maxWidth: .infinity, maxHeight: lineHeight)
    }
}
