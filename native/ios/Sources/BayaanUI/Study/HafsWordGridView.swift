import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// Shared Hafs word-by-word RTL interactive grid matching Bayaan PR #522
/// (`HafsWordGrid.tsx` & `HafsWordGrid.kt`).
///
/// Used across:
/// - **Verse-by-Verse** inline WBW chips (`selectOnTap = false`: single tap toggles immersive chrome; long-press opens Word Study)
/// - **Word-by-Word** study drill-in (Arabic + transliteration + localized gloss)
/// - **I'rab / Word Study** word selector (Rust Tajweed spans, accent selection ring, Gharib/Rasm dot).
public struct HafsWordGridView: View {
    public let words: [WbwWord]
    public let selectedWordPosition: UInt16?
    public let themeSpec: MushafReadingThemeSpec
    public let language: LanguageCode
    public let showTranslation: Bool
    public let showTransliteration: Bool
    public let tajweedEnabled: Bool
    public let tajweedSpansByPosition: [UInt16: [LineTajweedSpanModel]]
    public let fontScale: Float
    public let annotatedPositions: Set<UInt16>
    /// The reader's Quran text settings. Without them the words take `fontScale` in the Uthmani face.
    public let arabicStyle: StudyArabicStyle?
    /// Words that hold a name of Allah, coloured while the highlight is on.
    public let divineNamePositions: Set<UInt16>
    /// The mushaf's own text of the words, by position, which takes the mushaf face. A word without one
    /// shows its word-by-word text in the Uthmani face. `tajweedSpansByPosition` is of the text shown.
    public let mushafTexts: [UInt16: String]
    public let selectOnTap: Bool
    public let onTapBackground: (() -> Void)?
    public let onWordPress: (WbwWord) -> Void
    /// With `selectOnTap`, what holding a word does; a tap still presses it.
    public let onWordLongPress: ((WbwWord) -> Void)?

    public init(
        words: [WbwWord],
        selectedWordPosition: UInt16?,
        themeSpec: MushafReadingThemeSpec,
        language: LanguageCode = .en,
        showTranslation: Bool = false,
        showTransliteration: Bool = false,
        tajweedEnabled: Bool = true,
        tajweedSpansByPosition: [UInt16: [LineTajweedSpanModel]] = [:],
        fontScale: Float = 1.0,
        annotatedPositions: Set<UInt16> = [],
        arabicStyle: StudyArabicStyle? = nil,
        divineNamePositions: Set<UInt16> = [],
        mushafTexts: [UInt16: String] = [:],
        selectOnTap: Bool = true,
        onTapBackground: (() -> Void)? = nil,
        onWordLongPress: ((WbwWord) -> Void)? = nil,
        onWordPress: @escaping (WbwWord) -> Void
    ) {
        self.words = words
        self.selectedWordPosition = selectedWordPosition
        self.themeSpec = themeSpec
        self.language = language
        self.showTranslation = showTranslation
        self.showTransliteration = showTransliteration
        self.tajweedEnabled = tajweedEnabled
        self.tajweedSpansByPosition = tajweedSpansByPosition
        self.fontScale = fontScale
        self.annotatedPositions = annotatedPositions
        self.arabicStyle = arabicStyle
        self.divineNamePositions = divineNamePositions
        self.mushafTexts = mushafTexts
        self.selectOnTap = selectOnTap
        self.onTapBackground = onTapBackground
        self.onWordPress = onWordPress
        self.onWordLongPress = onWordLongPress
    }

    public var body: some View {
        RtlFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(words) { word in
                wordChip(word)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    @ViewBuilder
    private func arabicWord(_ word: WbwWord, isSelected: Bool) -> some View {
        let style = arabicStyle ?? StudyArabicStyle()
        let mushafText = mushafTexts[word.position]
        let text = style.attributedWord(
            mushafText ?? word.textUthmani,
            isDivineName: divineNamePositions.contains(word.position),
            tajweedSpans: tajweedSpansByPosition[word.position] ?? [],
            tajweedEnabled: tajweedEnabled,
            theme: themeSpec
        )
        if let arabicStyle {
            let size = arabicStyle.size(.grid)
            Text(text)
                .font(arabicStyle.font(size: size, isMushafText: mushafText != nil))
                .studyArabicWeight(arabicStyle.weight, size: size)
        } else {
            // List view's grid stands for the verse line, which grows to this size.
            let size = CGFloat(22 * min(max(0.8, fontScale), 2.2))
            Text(text)
                .font(MushafFontLoader.shared.arabicReadingFont(size: size, weight: isSelected ? .semibold : .regular))
        }
    }

    @ViewBuilder
    private func wordChip(_ word: WbwWord) -> some View {
        let isSelected = selectedWordPosition == word.position
        let hasAnnotation = annotatedPositions.contains(word.position)
        let chipContent = VStack(spacing: 3) {
            HStack(spacing: 4) {
                arabicWord(word, isSelected: isSelected)
                if hasAnnotation {
                    Circle()
                        .fill(themeSpec.text.opacity(0.65))
                        .frame(width: 5, height: 5)
                }
            }

            if showTransliteration && !word.transliteration.isEmpty {
                Text(word.transliteration)
                    .font(BayaanFont.ui(size: 11, weight: .medium, language: language))
                    .foregroundStyle(themeSpec.textSecondary)
            }

            if showTranslation && !word.translation.isEmpty {
                Text(word.translation)
                    .font(BayaanFont.ui(size: 12, weight: .regular, language: language))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            isSelected ? themeSpec.text.opacity(0.12) : themeSpec.text.opacity(0.04),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isSelected ? themeSpec.text.opacity(0.45) : themeSpec.text.opacity(0.06), lineWidth: isSelected ? 1.5 : 1)
        )

        if selectOnTap, let onWordLongPress {
            // Not a Button: its action would also run when a hold is let go.
            chipContent
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                // These two modifiers leave the drags to the scroll view around the grid.
                .onTapGesture { onWordPress(word) }
                .onLongPressGesture(minimumDuration: 0.40) {
                    #if os(iOS)
                    BayaanHaptics.impact(.medium)
                    #endif
                    onWordLongPress(word)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
                .accessibilityAction { onWordPress(word) }
        } else if selectOnTap {
            Button {
                onWordPress(word)
            } label: {
                chipContent
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            chipContent
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onTapGesture {
                    onTapBackground?()
                }
                .highPriorityGesture(
                    LongPressGesture(minimumDuration: 0.40).onEnded { _ in
                        #if os(iOS)
                        BayaanHaptics.impact(.medium)
                        #endif
                        onWordPress(word)
                    }
                )
                .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}

/// Pure SwiftUI `Layout` placing items right-to-left (or respecting current layoutDirection)
/// with wrapping lines so Arabic Quranic word sequences always flow cleanly.
public struct RtlFlowLayout: Layout {
    public var horizontalSpacing: CGFloat
    public var verticalSpacing: CGFloat

    public init(horizontalSpacing: CGFloat = 8, verticalSpacing: CGFloat = 8) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
    }

    private func measured(_ subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        Self.fitted(subview.sizeThatFits(.unspecified), maxWidth: maxWidth) { width in
            subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
        }
    }

    /// A child wider than the line is offered the line's width, so that its text wraps.
    static func fitted(_ ideal: CGSize, maxWidth: CGFloat, measure: (CGFloat) -> CGSize) -> CGSize {
        maxWidth > 0 && ideal.width > maxWidth ? measure(maxWidth) : ideal
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = measured(subview, maxWidth: maxWidth)
            if currentX > 0 && currentX + size.width > maxWidth {
                totalWidth = max(totalWidth, currentX - horizontalSpacing)
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            currentX += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        totalWidth = max(totalWidth, max(0, currentX - horizontalSpacing))
        return CGSize(width: proposal.width ?? totalWidth, height: currentY + rowHeight)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var rows: [[(LayoutSubview, CGSize)]] = [[]]
        var currentX: CGFloat = 0

        for subview in subviews {
            let size = measured(subview, maxWidth: bounds.width)
            if currentX > 0 && currentX + size.width > bounds.width {
                rows.append([])
                currentX = 0
            }
            rows[rows.count - 1].append((subview, size))
            currentX += size.width + horizontalSpacing
        }

        var y = bounds.minY
        for row in rows {
            let rowHeight = row.map { $0.1.height }.max() ?? 0
            // Place sequentially from bounds.minX; SwiftUI automatically mirrors Layout
            // coordinates horizontally when `.environment(\.layoutDirection, .rightToLeft)` is active
            // (avoiding double-RTL inversion to LTR).
            var cursorX = bounds.minX
            for (subview, size) in row {
                subview.place(at: CGPoint(x: cursorX, y: y + (rowHeight - size.height) / 2), proposal: ProposedViewSize(size))
                cursorX += size.width + horizontalSpacing
            }
            y += rowHeight + verticalSpacing
        }
    }
}
