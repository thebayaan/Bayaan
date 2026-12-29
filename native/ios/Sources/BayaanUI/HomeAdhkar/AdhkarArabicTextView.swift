import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Main-Actor Adhkar Text Parse Cache (Zero FFI/SQLite Overhead in SwiftUI `body`)

@MainActor
private final class AdhkarTextParseCache {
    static let shared = AdhkarTextParseCache()

    struct ArabicKey: Hashable {
        let engineId: ObjectIdentifier
        let dhikrId: String
        let arabic: String
    }

    struct LatinKey: Hashable {
        let engineId: ObjectIdentifier
        let text: String
    }

    struct CardLabelKey: Hashable {
        let engineId: ObjectIdentifier
        let arabic: String
        let translation: String?
    }

    enum ArabicBlock {
        case text([AdhkarArabicSegmentModel])
        case quran(AdhkarArabicSegmentModel, Int)
    }

    struct ParsedArabicEntry {
        let segments: [AdhkarArabicSegmentModel]
        let resolvedTexts: [String]
        let hasQuranSegments: Bool
        let blocks: [ArabicBlock]
    }

    private static let maxEntries = 1024

    private var arabicCache: [ArabicKey: ParsedArabicEntry] = [:]
    private var transliterationCache: [LatinKey: [AdhkarArabicSegmentModel]] = [:]
    private var translationCache: [LatinKey: [AdhkarTranslationSegmentModel]] = [:]
    private var cardLabelCache: [CardLabelKey: String] = [:]

    private init() {}

    func parsedArabic(
        dhikrId: String,
        arabic: String,
        engine: any BayaanEngineProtocol
    ) -> ParsedArabicEntry {
        let key = ArabicKey(engineId: ObjectIdentifier(engine), dhikrId: dhikrId, arabic: arabic)
        if let cached = arabicCache[key] {
            return cached
        }
        let resolved = try? engine.adhkarResolvedQuranPassages(dhikrId: dhikrId)
        let ranges = resolved?.ranges ?? ((try? engine.adhkarQuranPassagesForDhikr(dhikrId))?.ranges ?? [])
        let resolvedTexts = resolved?.resolvedTexts ?? []
        let segments = engine.adhkarParseArabicSegments(arabic: arabic, quranRanges: ranges)
        let hasQuranSegments = segments.contains(where: { $0.quranIndex != nil })
        let blocks = hasQuranSegments ? Self.groupBlocks(segments) : []
        let entry = ParsedArabicEntry(
            segments: segments,
            resolvedTexts: resolvedTexts,
            hasQuranSegments: hasQuranSegments,
            blocks: blocks
        )
        // Avoid caching unresolved Quran passages before background DB hydration finishes.
        if AdhkarPassageText.isComplete(passageCount: ranges.count, resolvedTexts: resolvedTexts) {
            if arabicCache.count >= Self.maxEntries {
                arabicCache.removeAll(keepingCapacity: true)
            }
            arabicCache[key] = entry
        }
        return entry
    }

    func transliterationSegments(
        text: String,
        engine: any BayaanEngineProtocol
    ) -> [AdhkarArabicSegmentModel] {
        let key = LatinKey(engineId: ObjectIdentifier(engine), text: text)
        if let cached = transliterationCache[key] {
            return cached
        }
        let segments = engine.adhkarParseArabicSegments(arabic: text, quranRanges: [])
        if transliterationCache.count >= Self.maxEntries {
            transliterationCache.removeAll(keepingCapacity: true)
        }
        transliterationCache[key] = segments
        return segments
    }

    func translationSegments(
        text: String,
        engine: any BayaanEngineProtocol
    ) -> [AdhkarTranslationSegmentModel] {
        let key = LatinKey(engineId: ObjectIdentifier(engine), text: text)
        if let cached = translationCache[key] {
            return cached
        }
        let segments = engine.adhkarSegmentTranslation(text)
        if translationCache.count >= Self.maxEntries {
            translationCache.removeAll(keepingCapacity: true)
        }
        translationCache[key] = segments
        return segments
    }

    func cardLabel(
        arabic: String,
        translation: String?,
        engine: any BayaanEngineProtocol
    ) -> String {
        let key = CardLabelKey(engineId: ObjectIdentifier(engine), arabic: arabic, translation: translation)
        if let cached = cardLabelCache[key] {
            return cached
        }
        let label = engine.adhkarCardLabel(arabic: arabic, translation: translation)
        if cardLabelCache.count >= Self.maxEntries {
            cardLabelCache.removeAll(keepingCapacity: true)
        }
        cardLabelCache[key] = label
        return label
    }

    private static func groupBlocks(_ segments: [AdhkarArabicSegmentModel]) -> [ArabicBlock] {
        var blocks: [ArabicBlock] = []
        for seg in segments {
            if let qIdx = seg.quranIndex {
                blocks.append(.quran(seg, Int(qIdx)))
                continue
            }
            let trimmed = seg.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let cleanSeg = AdhkarArabicSegmentModel(kind: seg.kind, text: trimmed, quranIndex: nil)
            if case var .text(existing) = blocks.last {
                existing.append(cleanSeg)
                blocks[blocks.count - 1] = .text(existing)
            } else {
                blocks.append(.text([cleanSeg]))
            }
        }
        return blocks
    }
}

// MARK: - Arabic Text + Digital Khatt Quran Passage Renderer (`AdhkarArabicText.tsx` 1:1)

/// Renders dhikr Arabic text segmented by Rust (`engine.adhkarResolvedQuranPassages` +
/// `engine.adhkarParseArabicSegments` covering all 55 Digital Khatt Quran-mapped rows):
/// - `.dhikr`: `"ScheherazadeNew-Regular"` at `fontSize`, `theme.text`
/// - `.narration`: `0.8x` fontSize, `theme.textSecondary`
/// - `.addition`: `0.75` opacity
/// - Quran passage segments (`quranIndex != nil`): Hafs Mushaf words with ornate `U+06DD` ayah
///   rosettes in the mushaf font and weight of `quranStyle`, with the size and colour of their kind,
///   zero background card box, physical right alignment, `gap = fontSize * 0.4`.
public struct AdhkarArabicTextView: View {
    @Environment(\.bayaanTheme) private var theme
    /// Dynamic Type in percent. The scaling font initialiser rounds the size, which moves line breaks.
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 100

    public let dhikrId: String
    public let arabic: String
    public let fontSize: CGFloat
    public let engine: any BayaanEngineProtocol
    public let alignment: TextAlignment
    public let quranStyle: AdhkarQuranTextStyle

    public init(
        dhikrId: String,
        arabic: String,
        fontSize: CGFloat,
        engine: any BayaanEngineProtocol,
        alignment: TextAlignment = .trailing,
        quranStyle: AdhkarQuranTextStyle = AdhkarQuranTextStyle()
    ) {
        self.dhikrId = dhikrId
        self.arabic = arabic
        self.fontSize = fontSize
        self.engine = engine
        self.alignment = alignment
        self.quranStyle = quranStyle
    }

    // Inside `.environment(\.layoutDirection, .rightToLeft)`, `.leading` is the physical RIGHT edge
    // matching `writingDirection: 'rtl', textAlign: 'right'` in `DhikrReader.tsx:314-315`.
    private var rtlTextAlign: TextAlignment { alignment == .center ? .center : .leading }
    private var frameAlign: Alignment { alignment == .center ? .center : .leading }

    public var body: some View {
        let parsed = AdhkarTextParseCache.shared.parsedArabic(
            dhikrId: dhikrId,
            arabic: arabic,
            engine: engine
        )
        let segments = parsed.segments
        let resolvedTexts = parsed.resolvedTexts
        let scaledSize = BayaanScale.ms(fontSize)
        let hAlign: HorizontalAlignment = alignment == .center ? .center : .leading

        Group {
            if parsed.hasQuranSegments {
                let blocks = parsed.blocks
                VStack(alignment: hAlign, spacing: scaledSize * 0.40) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        switch block {
                        case let .quran(seg, idx):
                            if let quranText = AdhkarPassageText.resolved(idx, in: resolvedTexts) {
                                quranPassage(quranText, segment: seg, scaledSize: scaledSize)
                            } else {
                                // The mushaf fonts are made for the mushaf's own spelling, not the row's.
                                textBlock([seg], scaledSize: scaledSize)
                            }
                        case let .text(textSegments):
                            textBlock(textSegments, scaledSize: scaledSize)
                        }
                    }
                }
            } else if segments.isEmpty {
                Text(arabic)
                    .font(
                        MushafFontLoader.shared.scheherazadeRegularFont(size: scaledSize * textScale / 100, fixed: true)
                    )
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(rtlTextAlign)
                    .frame(maxWidth: .infinity, alignment: frameAlign)
            } else {
                combinedAttributedText(segments: segments, scaledSize: scaledSize)
                    .multilineTextAlignment(rtlTextAlign)
                    .frame(maxWidth: .infinity, alignment: frameAlign)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    /// The Digital Khatt fonts have `asc+desc = 2.20em` and `hhea.lineGap = 0.20em`
    /// (`2.40em` natural Skia pitch = ~202px @3x at ms(26)); SwiftUI adds `.lineSpacing`
    /// directly on top of `asc+desc`, so `size * 0.20` matches SkiaVerseText 1:1.
    private func quranPassage(
        _ text: String,
        segment: AdhkarArabicSegmentModel,
        scaledSize: CGFloat
    ) -> some View {
        let size = scaledSize * AdhkarSegmentTone.scale(for: segment.kind)
        return passageText(text)
            .font(
                MushafFontLoader.shared.digitalKhattReadingFont(
                    for: quranStyle.renderer,
                    rewayah: .hafs,
                    size: size * textScale / 100,
                    fixed: true
                )
            )
            .foregroundStyle(AdhkarSegmentTone.color(for: segment.kind, theme: theme))
            .lineSpacing(size * 0.20)
            .multilineTextAlignment(rtlTextAlign)
            .frame(maxWidth: .infinity, alignment: frameAlign)
            .modifier(AdhkarGlyphStrokeModifier(strokeWidth: quranStyle.strokeWidth(fontSize: size)))
            // The mushaf words carry marks and an ayah sign that VoiceOver cannot read.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(segment.text)
    }

    private func passageText(_ text: String) -> Text {
        guard let palette = AllahNameHighlightPalette(rawValue: quranStyle.allahNames.rawValue) else {
            return Text(text)
        }
        return Text(
            AdhkarQuranTextStyle.tinted(
                text,
                names: engine.allahNameSpans(in: text),
                color: palette.color(isDark: theme.isDarkMode)
            )
        )
    }

    /// `ScheherazadeNew-Regular` natural hhea height is `2.04em` vs RN `lineHeight: 1.80em`
    /// (excess `0.24em` sits in the top ascender padding above Bismillah).
    private func textBlock(_ segments: [AdhkarArabicSegmentModel], scaledSize: CGFloat) -> some View {
        combinedAttributedText(segments: segments, scaledSize: scaledSize)
            .multilineTextAlignment(rtlTextAlign)
            .padding(.top, alignment == .center ? 0 : -scaledSize * 0.24)
            .frame(maxWidth: .infinity, alignment: frameAlign)
    }

    private func styledSegmentText(_ segment: AdhkarArabicSegmentModel, scaledSize: CGFloat) -> Text {
        let size = scaledSize * AdhkarSegmentTone.scale(for: segment.kind)
        return Text(segment.text)
            .font(MushafFontLoader.shared.scheherazadeRegularFont(size: size * textScale / 100, fixed: true))
            .foregroundStyle(AdhkarSegmentTone.color(for: segment.kind, theme: theme))
    }

    private func combinedAttributedText(segments: [AdhkarArabicSegmentModel], scaledSize: CGFloat) -> Text {
        var result = Text("")
        for (index, seg) in segments.enumerated() {
            if index > 0 {
                result = Text("\(result) ")
            }
            result = Text("\(result)\(styledSegmentText(seg, scaledSize: scaledSize))")
        }
        return result
    }
}

// MARK: - Latin Text Renderer (`AdhkarLatinText.tsx` 1:1)

public enum AdhkarLatinVariant: String, Hashable, Sendable {
    case translation
    case transliteration
}

/// Renders translation (`adhkarSegmentTranslation`) or transliteration (`adhkarParseArabicSegments`)
/// strictly matching `origin/develop/components/adhkar/AdhkarLatinText.tsx`:
/// - `translation`: `.dhikr` (base), `.narration` (0.85x, faded 0.30), `.reference` (0.75x, faded 0.30,
///   newline before non-digit reference labels like `Soorah al-Ikhlaas 112`).
/// - `transliteration`: `.dhikr` (base), `.narration` (0.85x, faded 0.30), `.addition` (base size, faded 0.25).
public struct AdhkarLatinTextView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let text: String
    public let variant: AdhkarLatinVariant
    public let fontSize: CGFloat
    public let isItalicBase: Bool
    public let baseColor: Color
    public let engine: (any BayaanEngineProtocol)?
    public let alignment: TextAlignment
    /// `nil` means light for italic text and regular otherwise.
    public let weight: Font.Weight?
    /// Extra space between lines, as a part of the font size.
    public let lineSpacingRatio: CGFloat

    public init(
        text: String,
        variant: AdhkarLatinVariant = .translation,
        fontSize: CGFloat,
        isItalicBase: Bool = false,
        baseColor: Color,
        engine: (any BayaanEngineProtocol)? = nil,
        alignment: TextAlignment = .leading,
        weight: Font.Weight? = nil,
        lineSpacingRatio: CGFloat = 0.55
    ) {
        self.text = text
        self.variant = variant
        self.fontSize = fontSize
        self.isItalicBase = isItalicBase
        self.baseColor = baseColor
        self.engine = engine
        self.alignment = alignment
        self.weight = weight
        self.lineSpacingRatio = lineSpacingRatio
    }

    private static func isAsciiDigitsOnly(_ s: String) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy { $0.value >= 48 && $0.value <= 57 }
    }

    public var body: some View {
        let scaled = BayaanScale.ms(fontSize)
        let weight: Font.Weight = self.weight ?? (isItalicBase ? .light : .regular)
        let combined: Text = {
            switch variant {
            case .transliteration:
                let segments = engine.map {
                    AdhkarTextParseCache.shared.transliterationSegments(text: text, engine: $0)
                } ?? []
                guard !segments.isEmpty else {
                    let base = Text(text)
                        .font(BayaanFont.ui(size: scaled, weight: weight, language: language))
                        .foregroundStyle(baseColor)
                    return isItalicBase ? base.italic() : base
                }
                var acc = Text("")
                for (idx, seg) in segments.enumerated() {
                    if idx > 0 {
                        acc = Text("\(acc) ")
                    }
                    let segSize: CGFloat
                    let segColor: Color
                    switch seg.kind {
                    case .dhikr:
                        segSize = scaled
                        segColor = baseColor
                    case .narration:
                        segSize = scaled * 0.85
                        segColor = baseColor.opacity(0.70)
                    case .addition:
                        segSize = scaled
                        segColor = baseColor.opacity(0.75)
                    }
                    let chunk = Text(seg.text)
                        .font(BayaanFont.ui(size: segSize, weight: weight, language: language))
                        .foregroundStyle(segColor)
                    let styled = isItalicBase ? chunk.italic() : chunk
                    acc = Text("\(acc)\(styled)")
                }
                return acc

            case .translation:
                let segments = engine.map {
                    AdhkarTextParseCache.shared.translationSegments(text: text, engine: $0)
                } ?? []
                guard !segments.isEmpty else {
                    let base = Text(text)
                        .font(BayaanFont.ui(size: scaled, weight: weight, language: language))
                        .foregroundStyle(baseColor)
                    return isItalicBase ? base.italic() : base
                }
                var acc = Text("")
                for (idx, seg) in segments.enumerated() {
                    if idx > 0 {
                        let sep = (seg.kind == .reference && !Self.isAsciiDigitsOnly(seg.text)) ? "\n" : " "
                        acc = Text("\(acc)\(sep)")
                    }
                    let segSize: CGFloat
                    let segColor: Color
                    switch seg.kind {
                    case .dhikr:
                        segSize = scaled
                        segColor = baseColor
                    case .narration:
                        segSize = scaled * 0.85
                        segColor = baseColor.opacity(0.70)
                    case .reference:
                        segSize = scaled * 0.75
                        segColor = baseColor.opacity(0.70)
                    }
                    let chunk = Text(seg.text)
                        .font(BayaanFont.ui(size: segSize, weight: weight, language: language))
                        .foregroundStyle(segColor)
                    let styled = isItalicBase ? chunk.italic() : chunk
                    acc = Text("\(acc)\(styled)")
                }
                return acc
            }
        }()
        return combined
            .lineSpacing(scaled * lineSpacingRatio)
            .multilineTextAlignment(alignment)
            .frame(maxWidth: .infinity, alignment: alignment == .center ? .center : .leading)
            .environment(\.layoutDirection, .leftToRight)
    }
}

// MARK: - Manuscript Dhikr List Item Card (`components/adhkar/DhikrListItem.tsx` 1:1)

public struct DhikrListItemCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let dhikr: DhikrItem
    public let indexNumber: Int
    public let isCurrent: Bool
    public let isPlaying: Bool
    public let showTranslation: Bool
    public let fillHeight: Bool
    public let quranStyle: AdhkarQuranTextStyle
    public let engine: any BayaanEngineProtocol
    public let onPress: () -> Void

    public init(
        dhikr: DhikrItem,
        indexNumber: Int,
        isCurrent: Bool,
        isPlaying: Bool,
        showTranslation: Bool = true,
        fillHeight: Bool = false,
        quranStyle: AdhkarQuranTextStyle = AdhkarQuranTextStyle(),
        engine: any BayaanEngineProtocol,
        onPress: @escaping () -> Void
    ) {
        self.dhikr = dhikr
        self.indexNumber = indexNumber
        self.isCurrent = isCurrent
        self.isPlaying = isPlaying
        self.showTranslation = showTranslation
        self.fillHeight = fillHeight
        self.quranStyle = quranStyle
        self.engine = engine
        self.onPress = onPress
    }

    public var body: some View {
        let cardBg: Color = isCurrent
            ? theme.cardRGBA.mixed(with: theme.textRGBA, weight: 0.06).color
            : theme.card
        let repeatText: String? = {
            if dhikr.repeatCount > 1 {
                return AdhkarMetadataLookup.tWith(
                    engine,
                    "player:adhkar.repeatTimes",
                    params: [
                        TranslationParam(key: "times", value: engine.formatNumber(Int64(dhikr.repeatCount))),
                    ],
                    fallback: language == .ar ? "التكرار ×\(dhikr.repeatCount)" : "Repeat \(dhikr.repeatCount)×"
                )
            }
            return nil
        }()

        Button(action: onPress) {
            let accent = theme.textSecondary
            VStack(spacing: 0) {
                // The band at the top: line, number and playing bars, line.
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(accent.opacity(0.2))
                        .frame(height: 1)
                        .padding(.leading, BayaanScale.ms(16))

                    HStack(spacing: BayaanScale.ms(8)) {
                        Text(engine.formatNumber(Int64(indexNumber)))
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                            .foregroundStyle(accent)
                        if isCurrent {
                            AdhkarPlayingBarsView(size: BayaanScale.ms(12), color: accent, active: isPlaying)
                        }
                    }
                    .fixedSize()
                    .padding(.horizontal, BayaanScale.ms(20))

                    Rectangle()
                        .fill(accent.opacity(0.2))
                        .frame(height: 1)
                        .padding(.trailing, BayaanScale.ms(16))
                }
                .padding(.vertical, BayaanScale.ms(8))
                .background(accent.opacity(0.05))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(accent.opacity(0.1)).frame(height: 1)
                }

                AdhkarArabicTextView(
                    dhikrId: dhikr.id,
                    arabic: dhikr.arabic,
                    fontSize: 18,
                    engine: engine,
                    alignment: .center,
                    quranStyle: quranStyle
                )
                .padding([.horizontal, .top], BayaanScale.ms(20))
                .padding(.bottom, BayaanScale.ms(16))

                if showTranslation, !dhikr.translation.isEmpty {
                    VStack(spacing: BayaanScale.ms(12)) {
                        Rectangle()
                            .fill(accent.opacity(0.1))
                            .frame(height: 1)
                        // Manrope's own line height is 1.366em; RN sets 20 for 13.
                        AdhkarLatinTextView(
                            text: dhikr.translation,
                            variant: .translation,
                            fontSize: 13,
                            isItalicBase: true,
                            baseColor: accent,
                            engine: engine,
                            alignment: .center,
                            weight: .regular,
                            lineSpacingRatio: 0.17
                        )
                    }
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.bottom, BayaanScale.ms(16))
                }

                if fillHeight {
                    Spacer(minLength: 0)
                }

                // The band at the bottom: how often to repeat, or a dot.
                Group {
                    if let repeatText {
                        Text(repeatText)
                            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                            .foregroundStyle(accent)
                    } else {
                        Circle()
                            .fill(accent)
                            .frame(width: BayaanScale.ms(6), height: BayaanScale.ms(6))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(10))
                .background(accent.opacity(0.05))
                .overlay(alignment: .top) {
                    Rectangle().fill(accent.opacity(0.15)).frame(height: 1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .top)
            .background(cardBg)
            .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
                    .strokeBorder(accent.opacity(0.15), lineWidth: 1)
            )
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.985))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            AdhkarTextParseCache.shared.cardLabel(
                arabic: dhikr.arabic,
                translation: dhikr.translation.isEmpty ? nil : dhikr.translation,
                engine: engine
            )
        )
        .accessibilityIdentifier("dhikr_list_item_\(dhikr.id)")
    }
}
