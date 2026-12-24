#if os(iOS)
import BayaanCoreModels
import SwiftUI
import UIKit

/// UIKit `UILabel` wrapper enforcing strict greedy word wrapping (`lineBreakStrategy = []`)
/// so `"Welcome to\nBayaan"` wraps identically to React Native `RCTText` instead of iOS 26
/// SwiftUI `Text`'s balanced line-breaking (`M8-R2-01`).
struct WhatsNewGreedyTitleLabel: UIViewRepresentable {
    /// Read so that a change of the system text size updates the label.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let text: String
    let fontSize: CGFloat
    let language: LanguageCode
    let textColor: Color
    let maxWidth: CGFloat

    func makeUIView(context _: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.lineBreakStrategy = []
        label.textAlignment = .center
        label.backgroundColor = .clear
        label.isOpaque = false
        label.setContentHuggingPriority(.required, for: .vertical)
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        configure(label)
        return label
    }

    func updateUIView(_ label: UILabel, context _: Context) {
        configure(label)
    }

    private func configure(_ label: UILabel) {
        let baseFont: UIFont
        if let name = BayaanFont.fontName(for: language, weight: .bold),
           let font = UIFont(name: name, size: fontSize)
        {
            baseFont = font
        } else {
            baseFont = UIFont.systemFont(ofSize: fontSize, weight: .bold)
        }
        // Scales with the text size as `BayaanFont.ui` does for the rest of the card.
        let textStyle: UIFont.TextStyle
        switch BayaanFont.textStyle(for: fontSize) {
        case .title2: textStyle = .title2
        case .title: textStyle = .title1
        default: textStyle = .largeTitle
        }
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        let uiFont = UIFontMetrics(forTextStyle: textStyle).scaledFont(for: baseFont, compatibleWith: traits)

        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.baseWritingDirection = language.isRTL ? .rightToLeft : .leftToRight
        style.lineBreakMode = .byWordWrapping
        style.lineBreakStrategy = []

        label.semanticContentAttribute = language.isRTL ? .forceRightToLeft : .forceLeftToRight
        label.preferredMaxLayoutWidth = maxWidth
        label.attributedText = NSAttributedString(
            string: text,
            attributes: [
                .font: uiFont,
                .foregroundColor: UIColor(textColor),
                .paragraphStyle: style,
            ]
        )
        label.accessibilityLabel = text
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: UILabel,
        context _: Context
    ) -> CGSize? {
        let targetWidth: CGFloat
        if let proposed = proposal.width, proposed.isFinite, proposed > 0 {
            targetWidth = min(proposed, maxWidth)
        } else {
            targetWidth = maxWidth
        }
        uiView.preferredMaxLayoutWidth = targetWidth
        let fitted = uiView.sizeThatFits(CGSize(width: targetWidth, height: .greatestFiniteMagnitude))
        let scale = max(uiView.window?.screen.scale ?? UIScreen.main.scale, 1.0)
        let pixelSnappedHeight = ceil(fitted.height * scale) / scale
        return CGSize(width: targetWidth, height: pixelSnappedHeight)
    }
}
#endif
