import SwiftUI

#if os(iOS)
import UIKit
#endif

#if os(iOS)
// MARK: - Greedy `Manrope-Regular` Translation Label with Interactive Footnotes (`FormattedText.tsx` 1:1)

/// Wraps `UILabel` with `lineBreakStrategy = []` and exact fractional `Manrope-Regular` / `Manrope-Bold`
/// `UIFont` metrics so Reading List translations wrap identically to React Native `RCTTextView`
/// (eliminating iOS SwiftUI `.standard` anti-orphan early wrapping on Verse `1:3` and integer font quantization).
struct ReadingTranslationLabelView: UIViewRepresentable {
    let html: String
    let baseFontSize: CGFloat
    let textColor: Color
    let isRtl: Bool
    let onTapFootnote: (URL) -> Void
    let onTapBackground: () -> Void
    let onLongPressRow: () -> Void

    func makeUIView(context: Context) -> ReadingTranslationUILabel {
        let label = ReadingTranslationUILabel()
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.lineBreakStrategy = []
        label.backgroundColor = .clear
        label.isOpaque = false
        label.isUserInteractionEnabled = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        label.setContentHuggingPriority(.required, for: .vertical)
        apply(to: label)
        return label
    }

    func updateUIView(_ uiView: ReadingTranslationUILabel, context: Context) {
        apply(to: uiView)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: ReadingTranslationUILabel,
        context: Context
    ) -> CGSize? {
        apply(to: uiView)
        guard let proposedWidth = proposal.width else {
            uiView.preferredMaxLayoutWidth = 0
            let ideal = uiView.sizeThatFits(
                CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            )
            return CGSize(width: ceil(ideal.width), height: ceil(ideal.height))
        }
        if proposedWidth <= 0 {
            return CGSize(width: 0, height: ceil(baseFontSize * 1.35))
        }
        if !proposedWidth.isFinite {
            uiView.preferredMaxLayoutWidth = 0
            let ideal = uiView.sizeThatFits(
                CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            )
            return CGSize(width: ceil(ideal.width), height: ceil(ideal.height))
        }
        uiView.preferredMaxLayoutWidth = proposedWidth
        let fitted = uiView.sizeThatFits(
            CGSize(width: proposedWidth, height: CGFloat.greatestFiniteMagnitude)
        )
        return CGSize(width: proposedWidth, height: ceil(fitted.height))
    }

    private func apply(to label: ReadingTranslationUILabel) {
        label.onTapFootnote = onTapFootnote
        label.onTapBackground = onTapBackground
        label.onLongPressRow = onLongPressRow
        label.lineBreakStrategy = []
        let attr = Self.buildNSAttributedString(
            html: html,
            baseFontSize: baseFontSize,
            textColor: UIColor(textColor),
            isRtl: isRtl
        )
        label.attributedText = attr
        label.accessibilityLabel = attr.string
    }

    private static func uiFont(size: CGFloat, bold: Bool, italic: Bool) -> UIFont {
        let name = BayaanFont.manropeName(for: bold ? .bold : .regular)
        let base = UIFont(name: name, size: size) ?? UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        guard italic else { return base }
        if let desc = base.fontDescriptor.withSymbolicTraits(bold ? [.traitBold, .traitItalic] : [.traitItalic]) {
            return UIFont(descriptor: desc, size: size)
        }
        return base
    }

    private static func decodeEntities(_ input: String) -> String {
        input
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }

    private static func buildNSAttributedString(
        html: String,
        baseFontSize: CGFloat,
        textColor: UIColor,
        isRtl: Bool
    ) -> NSAttributedString {
        let cleaned = decodeEntities(html)
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byWordWrapping
        para.lineBreakStrategy = []
        para.alignment = isRtl ? .right : .left
        para.baseWritingDirection = isRtl ? .rightToLeft : .leftToRight

        let pattern = #"(<\/?(?:b|i|u|sup)(?:\s+[^>]*)?\/?>)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return NSAttributedString(
                string: VerseClipboardFormatter.stripHtmlTags(cleaned),
                attributes: [
                    .font: uiFont(size: baseFontSize, bold: false, italic: false),
                    .foregroundColor: textColor,
                    .paragraphStyle: para,
                ]
            )
        }

        let ns = cleaned as NSString
        let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
        var tokens: [String] = []
        var cursor = 0
        for m in matches {
            if m.range.location > cursor {
                tokens.append(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
            }
            tokens.append(ns.substring(with: m.range))
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length {
            tokens.append(ns.substring(from: cursor))
        }

        let result = NSMutableAttributedString()
        var isBold = false
        var isItalic = false
        var isUnderline = false
        var inFootnote = false
        var currentFootnoteId = ""
        var currentFootnoteNum = ""
        let footnoteBlue = UIColor(red: 0x34 / 255.0, green: 0x98 / 255.0, blue: 0xDB / 255.0, alpha: 1.0)
        let supSize = max(baseFontSize * 0.75, 10)
        let supFont = uiFont(size: supSize, bold: false, italic: false)

        for token in tokens {
            let lower = token.lowercased()
            if lower.hasPrefix("<sup") && lower.contains("foot_note") {
                inFootnote = true
                currentFootnoteNum = ""
                if let range = token.range(of: #"foot_note\s*=\s*["']([^"']+)["']"#, options: .regularExpression) {
                    let attr = String(token[range])
                    if let firstQuote = attr.firstIndex(where: { $0 == "\"" || $0 == "'" }),
                       let lastQuote = attr.lastIndex(where: { $0 == "\"" || $0 == "'" }),
                       firstQuote < lastQuote {
                        currentFootnoteId = String(attr[attr.index(after: firstQuote)..<lastQuote])
                    } else {
                        currentFootnoteId = ""
                    }
                } else {
                    currentFootnoteId = ""
                }
                continue
            }

            switch lower {
            case "<b>":
                isBold = true
            case "</b>":
                isBold = false
            case "<i>":
                isItalic = true
            case "</i>":
                isItalic = false
            case "<u>":
                isUnderline = true
            case "</u>":
                isUnderline = false
            case "<sup>":
                inFootnote = true
                currentFootnoteId = ""
                currentFootnoteNum = ""
            case "</sup>":
                if inFootnote, !currentFootnoteNum.isEmpty {
                    let label = "[\(currentFootnoteNum)]"
                    var attrs: [NSAttributedString.Key: Any] = [
                        .font: supFont,
                        .foregroundColor: footnoteBlue,
                        .paragraphStyle: para,
                    ]
                    let safeId = (currentFootnoteId.isEmpty ? currentFootnoteNum : currentFootnoteId)
                        .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? currentFootnoteNum
                    let safeNum = currentFootnoteNum
                        .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? currentFootnoteNum
                    if let url = URL(string: "bayaan-footnote://fn/\(safeId)/\(safeNum)") {
                        attrs[ReadingTranslationUILabel.footnoteURLKey] = url
                    }
                    result.append(NSAttributedString(string: label, attributes: attrs))
                }
                inFootnote = false
                currentFootnoteId = ""
                currentFootnoteNum = ""
            default:
                if inFootnote {
                    currentFootnoteNum += token
                } else {
                    let plain = token.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                    guard !plain.isEmpty else { continue }
                    var attrs: [NSAttributedString.Key: Any] = [
                        .font: uiFont(size: baseFontSize, bold: isBold, italic: isItalic),
                        .foregroundColor: textColor,
                        .paragraphStyle: para,
                    ]
                    if isUnderline {
                        attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
                    }
                    result.append(NSAttributedString(string: plain, attributes: attrs))
                }
            }
        }
        return result
    }
}

final class ReadingTranslationUILabel: UILabel {
    static let footnoteURLKey = NSAttributedString.Key("BayaanReadingFootnoteURL")

    var onTapFootnote: ((URL) -> Void)?
    var onTapBackground: (() -> Void)?
    var onLongPressRow: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.40
        tap.require(toFail: longPress)
        addGestureRecognizer(tap)
        addGestureRecognizer(longPress)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        let pt = recognizer.location(in: self)
        if let url = footnoteURL(at: pt) {
            onTapFootnote?(url)
        } else {
            onTapBackground?()
        }
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        onLongPressRow?()
    }

    private func footnoteURL(at point: CGPoint) -> URL? {
        guard let attr = attributedText, attr.length > 0, bounds.width > 1, bounds.height > 1 else {
            return nil
        }
        let textStorage = NSTextStorage(attributedString: attr)
        let layoutManager = NSLayoutManager()
        let textContainer = NSTextContainer(size: CGSize(width: bounds.width, height: .greatestFiniteMagnitude))
        textContainer.lineFragmentPadding = 0
        textContainer.maximumNumberOfLines = numberOfLines
        textContainer.lineBreakMode = lineBreakMode
        layoutManager.addTextContainer(textContainer)
        textStorage.addLayoutManager(layoutManager)

        let usedRect = layoutManager.usedRect(for: textContainer)
        let yOffset = max(0, (bounds.height - usedRect.height) * 0.5)
        let adjusted = CGPoint(x: point.x, y: point.y - yOffset)
        var fraction: CGFloat = 0
        let charIdx = layoutManager.characterIndex(
            for: adjusted,
            in: textContainer,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        for delta in [0, -1, 1] {
            let idx = charIdx + delta
            if idx >= 0 && idx < attr.length,
               let url = attr.attribute(Self.footnoteURLKey, at: idx, effectiveRange: nil) as? URL
            {
                let glyphIdx = layoutManager.glyphIndexForCharacter(at: idx)
                let glyphRect = layoutManager.boundingRect(
                    forGlyphRange: NSRange(location: glyphIdx, length: 1),
                    in: textContainer
                )
                if glyphRect.insetBy(dx: -10, dy: -8).contains(adjusted) {
                    return url
                }
            }
        }
        return nil
    }
}
#endif
