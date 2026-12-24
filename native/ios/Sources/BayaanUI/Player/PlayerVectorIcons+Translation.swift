import BayaanCoreModels
import Foundation
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Bundled Formatted Translation & Clickable Footnotes (`FormattedText.tsx` + `VerseItem.tsx`)

public struct PlayerVerseTranslationRecord: Sendable {
    public let rawHtml: String
    public let footnotes: [String: String]
    public let editionName: String
    public let isRTL: Bool

    public init(
        rawHtml: String,
        footnotes: [String: String],
        editionName: String,
        isRTL: Bool = false
    ) {
        self.rawHtml = rawHtml
        self.footnotes = footnotes
        self.editionName = editionName
        self.isRTL = isRTL
    }
}

/// Lazily loads bundled `bayaan_data/data/saheeh.json` off the main thread so `PlayerQuranView`
/// renders exact inline clickable blue `[1]`/`[2]` footnote markers & expandable footnote cards
/// without EVER blocking `@MainActor` with synchronous JSON disk I/O (`D2-23`).
public final class PlayerBundledTranslationLookup: @unchecked Sendable {
    public static let shared = PlayerBundledTranslationLookup()

    private struct RawSaheehEntry: Decodable {
        let t: String
        let f: [String: String]?
    }

    private let lock = NSLock()
    private var loaded = false
    private var loading = false
    private var saheehMap: [String: RawSaheehEntry] = [:]

    private init() {}

    public var isLoaded: Bool {
        lock.withLock { loaded }
    }

    /// Triggers off-main-thread decoding of bundled `saheeh.json` if not yet loaded.
    public func preloadIfNeeded() {
        let shouldStart: Bool = lock.withLock {
            if loaded || loading { return false }
            loading = true
            return true
        }
        guard shouldStart else { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            self.loadSynchronouslyOffMain()
        }
    }

    /// Async entry point used by SwiftUI `.task` to hydrate bundled footnotes off `@MainActor`.
    public func preloadAsync() async {
        if isLoaded { return }
        await Task.detached(priority: .userInitiated) { [self] in
            self.loadSynchronouslyOffMain()
        }.value
    }

    public func lookup(
        verseKey: VerseKey,
        fallbackPlainText: () -> String
    ) -> PlayerVerseTranslationRecord? {
        if !isLoaded {
            if Thread.isMainThread {
                preloadIfNeeded()
                let plain = fallbackPlainText()
                guard !plain.isEmpty else { return nil }
                return PlayerVerseTranslationRecord(
                    rawHtml: plain,
                    footnotes: [:],
                    editionName: "Saheeh International"
                )
            } else {
                loadSynchronouslyOffMain()
            }
        }
        let entry: RawSaheehEntry? = lock.withLock { saheehMap[verseKey.keyString] }
        if let entry, !entry.t.isEmpty {
            return PlayerVerseTranslationRecord(
                rawHtml: entry.t,
                footnotes: entry.f ?? [:],
                editionName: "Saheeh International"
            )
        }
        let plain = fallbackPlainText()
        guard !plain.isEmpty else { return nil }
        return PlayerVerseTranslationRecord(
            rawHtml: plain,
            footnotes: [:],
            editionName: "Saheeh International"
        )
    }

    public func lookupCombined(
        verseKeys: [VerseKey],
        fallbackPlainText: () -> String
    ) -> PlayerVerseTranslationRecord? {
        if !isLoaded {
            if Thread.isMainThread {
                preloadIfNeeded()
                let plain = fallbackPlainText()
                guard !plain.isEmpty else { return nil }
                return PlayerVerseTranslationRecord(
                    rawHtml: plain,
                    footnotes: [:],
                    editionName: "Saheeh International"
                )
            } else {
                loadSynchronouslyOffMain()
            }
        }
        var htmlParts: [String] = []
        var mergedFootnotes: [String: String] = [:]
        for key in verseKeys {
            let entry: RawSaheehEntry? = lock.withLock { saheehMap[key.keyString] }
            if let entry, !entry.t.isEmpty {
                if !htmlParts.contains(entry.t) {
                    htmlParts.append(entry.t)
                }
                if let fns = entry.f {
                    for (k, v) in fns {
                        mergedFootnotes[k] = v
                    }
                }
            }
        }
        if !htmlParts.isEmpty {
            return PlayerVerseTranslationRecord(
                rawHtml: htmlParts.joined(separator: "\n"),
                footnotes: mergedFootnotes,
                editionName: "Saheeh International"
            )
        }
        let plain = fallbackPlainText()
        guard !plain.isEmpty else { return nil }
        return PlayerVerseTranslationRecord(
            rawHtml: plain,
            footnotes: [:],
            editionName: "Saheeh International"
        )
    }

    private func loadSynchronouslyOffMain() {
        let already = lock.withLock { loaded }
        guard !already else { return }

        var candidates: [URL] = []
        if let bundleRes = Bundle.main.resourceURL {
            candidates.append(bundleRes.appendingPathComponent("bayaan_data/data/saheeh.json"))
            candidates.append(bundleRes.appendingPathComponent("data/saheeh.json"))
        }
        if let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            candidates.append(appSupport.appendingPathComponent("Bayaan/bayaan_data/data/saheeh.json"))
            candidates.append(appSupport.appendingPathComponent("bayaan_data/data/saheeh.json"))
        }

        var decoded: [String: RawSaheehEntry] = [:]
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            if let data = try? Data(contentsOf: url),
               let parsed = try? JSONDecoder().decode([String: RawSaheehEntry].self, from: data) {
                decoded = parsed
                break
            }
        }

        lock.withLock {
            if !loaded {
                saheehMap = decoded
                loaded = true
            }
            loading = false
        }
    }
}

/// Renders translation text with inline clickable blue `[1]`/`[2]` superscript footnote links,
/// expandable footnote card (`Color(text).alpha(0.10)`, `borderRadius: 8`, `padding: 12`),
/// and upright muted `"Saheeh International"` (`@ms(11)`, `Color(text).alpha(0.60)`) below.
/// Matches `develop-ref/components/utils/FormattedText.tsx:160-166` (zero extra iOS lineSpacing,
/// greedy TextKit wrapping `lineBreakStrategy = []`, upright `Manrope-Regular` attribution).
public struct PlayerFormattedTranslationView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let record: PlayerVerseTranslationRecord
    public let fontSize: CGFloat

    @State private var activeFootnoteId: String?
    /// The text size setting in percent, for the translation label, which does not follow it by itself.
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 100

    #if !os(iOS)
    private static let footnoteBlue = Color(bayaanHex: "#3498db")
    #endif

    public init(record: PlayerVerseTranslationRecord, fontSize: CGFloat = 18) {
        self.record = record
        self.fontSize = fontSize
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            #if os(iOS)
            PlayerTranslationLabelView(
                footnoteActionName: BayaanPlayerStudyL10n.t(
                    "player:verse.footnote",
                    engine: nil,
                    language: language,
                    en: "Footnote",
                    ar: "حاشية"
                ),
                language: language,
                html: record.rawHtml,
                baseFontSize: fontSize * textScale / 100,
                textColor: theme.text,
                isRTL: record.isRTL,
                onTapFootnote: { fnId in
                    withAnimation(.easeInOut(duration: 0.18)) {
                        activeFootnoteId = (activeFootnoteId == fnId) ? nil : fnId
                    }
                }
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, record.isRTL ? .rightToLeft : .leftToRight)
            #else
            Text(buildAttributedText())
                .font(BayaanFont.ui(size: fontSize, weight: .regular, language: record.isRTL ? .ar : .en))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, record.isRTL ? .rightToLeft : .leftToRight)
                .environment(\.openURL, OpenURLAction { url in
                    guard url.scheme == "bayaan-fn", let fnId = url.host else {
                        return .systemAction
                    }
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if activeFootnoteId == fnId {
                            activeFootnoteId = nil
                        } else {
                            activeFootnoteId = fnId
                        }
                    }
                    return .handled
                })
            #endif

            let displayEditionName: String = {
                if record.editionName == "Saheeh International" {
                    return BayaanPlayerStudyL10n.t(
                        "sheets:translationContent.names.saheeh",
                        engine: nil,
                        language: language,
                        en: "Saheeh International",
                        ar: "صحيح إنترناشونال (بالإنجليزية)"
                    )
                }
                return record.editionName
            }()
            Text(displayEditionName)
                .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
                .foregroundStyle(theme.text.opacity(0.60))
                .padding(.top, BayaanScale.vs(2))
                .padding(.bottom, BayaanScale.vs(4))
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)

            if let fnId = activeFootnoteId, let content = record.footnotes[fnId] {
                VStack(alignment: .leading, spacing: BayaanScale.vs(8)) {
                    HStack {
                        Text(
                            BayaanPlayerStudyL10n.t(
                                "player:verse.footnote",
                                engine: nil,
                                language: language,
                                en: "Footnote",
                                ar: "حاشية"
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .bold, language: language))
                            .foregroundStyle(theme.text)
                        Spacer()
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                activeFootnoteId = nil
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: BayaanScale.ms(14), weight: .medium))
                                .foregroundStyle(theme.text)
                                .padding(BayaanScale.ms(4))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            BayaanPlayerStudyL10n.t(
                                "common:actions.close",
                                engine: nil,
                                language: language,
                                en: "Close",
                                ar: "إغلاق"
                            )
                        )
                    }
                    .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)

                    Text(content)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: .en))
                        .foregroundStyle(theme.text)
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, .leftToRight)
                }
                .padding(BayaanScale.ms(12))
                .background(
                    theme.text.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                )
                .padding(.top, BayaanScale.vs(8))
            }
        }
    }

    #if !os(iOS)
    private func buildAttributedText() -> AttributedString {
        let raw = record.rawHtml
        guard raw.contains("<") else {
            return AttributedString(raw)
        }

        let supFontSize = max(fontSize * 0.75, 10)
        var result = AttributedString()
        let nsRaw = raw as NSString
        let fullRange = NSRange(location: 0, length: nsRaw.length)

        // Match <sup foot_note="ID">N</sup>, <b>...</b>, <i>...</i>, <u>...</u>, or any other tag
        guard let regex = try? NSRegularExpression(
            pattern: "<sup\\s+[^>]*foot_note=[\"']?([^\"'\\s>]+)[\"']?[^>]*>(.*?)</sup>|</?(?:b|i|u|sup)(?:\\s+[^>]*)?/?>",
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else {
            return AttributedString(raw)
        }

        var cursor = 0
        var isBold = false
        var isItalic = false
        var isUnderline = false

        func appendPlain(_ text: String) {
            guard !text.isEmpty else { return }
            var chunk = AttributedString(text)
            if isBold {
                chunk.font = BayaanFont.ui(size: fontSize, weight: .bold, language: .en)
            } else if isItalic {
                chunk.font = BayaanFont.ui(size: fontSize, weight: .regular, language: .en).italic()
            }
            if isUnderline {
                chunk.underlineStyle = .single
            }
            result.append(chunk)
        }

        for match in regex.matches(in: raw, options: [], range: fullRange) {
            if match.range.location > cursor {
                let between = nsRaw.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                appendPlain(between)
            }

            if match.range(at: 1).location != NSNotFound,
               match.range(at: 2).location != NSNotFound {
                let fnId = nsRaw.substring(with: match.range(at: 1))
                let fnNum = nsRaw.substring(with: match.range(at: 2))
                var marker = AttributedString("[\(fnNum)]")
                // Match `develop-ref/components/utils/FormattedText.tsx` on iOS where custom
                // `Manrope-Regular` renders footnote markers at regular weight rather than bold.
                marker.font = BayaanFont.ui(size: supFontSize, weight: .regular, language: .en)
                marker.foregroundColor = Self.footnoteBlue
                if let url = URL(string: "bayaan-fn://\(fnId)") {
                    marker.link = url
                }
                result.append(marker)
            } else {
                let tag = nsRaw.substring(with: match.range).lowercased()
                switch tag {
                case "<b>": isBold = true
                case "</b>": isBold = false
                case "<i>": isItalic = true
                case "</i>": isItalic = false
                case "<u>": isUnderline = true
                case "</u>": isUnderline = false
                default: break
                }
            }

            cursor = match.range.location + match.range.length
        }

        if cursor < nsRaw.length {
            appendPlain(nsRaw.substring(from: cursor))
        }

        return result
    }
    #endif
}

/// The `[N]` markers of a rendered translation as VoiceOver actions (`FormattedText.tsx`).
@MainActor
enum PlayerTranslationFootnotes {
    static let idKey = NSAttributedString.Key("BayaanPlayerFootnoteId")

    static func actions(
        in text: NSAttributedString,
        name: String,
        language: LanguageCode
    ) -> [(footnoteId: String, title: String)] {
        var found: [(footnoteId: String, title: String)] = []
        text.enumerateAttribute(idKey, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let footnoteId = value as? String else { return }
            let number = text.attributedSubstring(from: range).string
                .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            found.append((footnoteId, "\(name) \(ListeningFormatting.localizeDigits(number, language: language))"))
        }
        return found
    }
}

#if os(iOS)
/// UILabel-backed translation renderer for `PlayerFormattedTranslationView` matching `FormattedText.tsx:160-166`
/// and `ReadingTranslationLabelView` (`VerseByVerseView.swift`): zero extra iOS lineSpacing, greedy TextKit word
/// wrapping (`lineBreakStrategy = []`), and pass-through hit-testing so only blue `[N]` footnote taps are claimed.
private struct PlayerTranslationLabelView: UIViewRepresentable {
    let footnoteActionName: String
    let language: LanguageCode
    let html: String
    let baseFontSize: CGFloat
    let textColor: Color
    let isRTL: Bool
    let onTapFootnote: (String) -> Void

    func makeUIView(context: Context) -> PlayerTranslationUILabel {
        let label = PlayerTranslationUILabel()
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

    func updateUIView(_ uiView: PlayerTranslationUILabel, context: Context) {
        apply(to: uiView)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: PlayerTranslationUILabel,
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

    private func apply(to label: PlayerTranslationUILabel) {
        label.onTapFootnote = onTapFootnote
        label.lineBreakStrategy = []
        let attr = Self.buildNSAttributedString(
            html: html,
            baseFontSize: baseFontSize,
            textColor: UIColor(textColor),
            isRTL: isRTL
        )
        label.attributedText = attr
        label.accessibilityLabel = attr.string
        applyFootnoteActions(to: label, attr: attr)
    }

    /// VoiceOver cannot touch a marker inside the label, so each one is also an action of the label.
    private func applyFootnoteActions(to label: PlayerTranslationUILabel, attr: NSAttributedString) {
        let markers = PlayerTranslationFootnotes.actions(in: attr, name: footnoteActionName, language: language)
        // `apply` also runs while the label is measured; new actions would lose VoiceOver's place in them.
        let titles = markers.map { "\($0.footnoteId)|\($0.title)" }
        guard titles != label.footnoteActionKeys else { return }
        label.footnoteActionKeys = titles
        label.accessibilityCustomActions = markers.map { marker in
            UIAccessibilityCustomAction(name: marker.title) { [weak label] _ in
                guard let label else { return false }
                label.onTapFootnote?(marker.footnoteId)
                return true
            }
        }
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
        isRTL: Bool
    ) -> NSAttributedString {
        let cleaned = decodeEntities(html)
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byWordWrapping
        para.lineBreakStrategy = []
        para.alignment = isRTL ? .right : .left
        para.baseWritingDirection = isRTL ? .rightToLeft : .leftToRight

        guard cleaned.contains("<"),
              let regex = try? NSRegularExpression(
                  pattern: "<sup\\s+[^>]*foot_note=[\"']?([^\"'\\s>]+)[\"']?[^>]*>(.*?)</sup>|</?(?:b|i|u|sup)(?:\\s+[^>]*)?/?>",
                  options: [.caseInsensitive, .dotMatchesLineSeparators]
              )
        else {
            return NSAttributedString(
                string: cleaned,
                attributes: [
                    .font: uiFont(size: baseFontSize, bold: false, italic: false),
                    .foregroundColor: textColor,
                    .paragraphStyle: para,
                ]
            )
        }

        let result = NSMutableAttributedString()
        let nsRaw = cleaned as NSString
        let fullRange = NSRange(location: 0, length: nsRaw.length)
        let footnoteBlue = UIColor(red: 0x34 / 255.0, green: 0x98 / 255.0, blue: 0xDB / 255.0, alpha: 1.0)
        let supFont = uiFont(size: max(baseFontSize * 0.75, 10), bold: false, italic: false)

        var cursor = 0
        var isBold = false
        var isItalic = false
        var isUnderline = false

        func appendPlain(_ text: String) {
            guard !text.isEmpty else { return }
            var attrs: [NSAttributedString.Key: Any] = [
                .font: uiFont(size: baseFontSize, bold: isBold, italic: isItalic),
                .foregroundColor: textColor,
                .paragraphStyle: para,
            ]
            if isUnderline {
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            result.append(NSAttributedString(string: text, attributes: attrs))
        }

        for match in regex.matches(in: cleaned, options: [], range: fullRange) {
            if match.range.location > cursor {
                appendPlain(nsRaw.substring(with: NSRange(location: cursor, length: match.range.location - cursor)))
            }
            if match.range(at: 1).location != NSNotFound,
               match.range(at: 2).location != NSNotFound {
                let fnId = nsRaw.substring(with: match.range(at: 1))
                let fnNum = nsRaw.substring(with: match.range(at: 2))
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: supFont,
                    .foregroundColor: footnoteBlue,
                    .paragraphStyle: para,
                    PlayerTranslationFootnotes.idKey: fnId,
                ]
                result.append(NSAttributedString(string: "[\(fnNum)]", attributes: attrs))
            } else {
                switch nsRaw.substring(with: match.range).lowercased() {
                case "<b>": isBold = true
                case "</b>": isBold = false
                case "<i>": isItalic = true
                case "</i>": isItalic = false
                case "<u>": isUnderline = true
                case "</u>": isUnderline = false
                default: break
                }
            }
            cursor = match.range.location + match.range.length
        }

        if cursor < nsRaw.length {
            appendPlain(nsRaw.substring(from: cursor))
        }
        return result
    }
}

private final class PlayerTranslationUILabel: UILabel {
    var onTapFootnote: ((String) -> Void)?
    var footnoteActionKeys: [String] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        addGestureRecognizer(tap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard bounds.contains(point), footnoteId(at: point) != nil else {
            return nil
        }
        return self
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        if let fnId = footnoteId(at: recognizer.location(in: self)) {
            onTapFootnote?(fnId)
        }
    }

    private func footnoteId(at point: CGPoint) -> String? {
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
               let fnId = attr.attribute(PlayerTranslationFootnotes.idKey, at: idx, effectiveRange: nil) as? String {
                let glyphIdx = layoutManager.glyphIndexForCharacter(at: idx)
                let glyphRect = layoutManager.boundingRect(
                    forGlyphRange: NSRange(location: glyphIdx, length: 1),
                    in: textContainer
                )
                if glyphRect.insetBy(dx: -10, dy: -8).contains(adjusted) {
                    return fnId
                }
            }
        }
        return nil
    }
}
#endif
