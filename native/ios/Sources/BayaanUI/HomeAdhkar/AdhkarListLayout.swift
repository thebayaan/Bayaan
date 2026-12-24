import BayaanCoreModels
import SwiftUI

/// Columns and margins of the adhkar screens. The breakpoints are about the window
/// (`DhikrCardRow.tsx`, `utils/gridLayout.ts`); on iPad the pane beside the sidebar is narrower.
struct AdhkarPaneLayout: Equatable {
    static let twoColumnMinWidth: CGFloat = 900

    let isTablet: Bool
    let isTwoColumn: Bool
    let margin: CGFloat
    let gap: CGFloat

    /// Without a window width the pane decides, for callers that do not know the window.
    init(paneWidth: CGFloat, windowWidth: CGFloat?, isTabletShell: Bool) {
        let breakpointWidth = windowWidth ?? paneWidth
        let isTablet = windowWidth == nil ? paneWidth >= 700 : isTabletShell
        let spacing = HomePageSpacing.forWindowWidth(breakpointWidth)
        self.isTablet = isTablet
        self.isTwoColumn = isTablet && breakpointWidth >= Self.twoColumnMinWidth
        self.margin = spacing.margin
        self.gap = spacing.gap
    }
}

/// One row of cards on a wide iPad.
struct AdhkarCardRow<Entry>: Identifiable {
    let id: String
    let entries: [Entry]
}

/// Rows, scroll targets and "Now playing" pill direction, shared by the category and Saved lists.
enum AdhkarListRows {
    static func pairs<Entry>(_ entries: [Entry], dhikrId: (Entry) -> String) -> [AdhkarCardRow<Entry>] {
        stride(from: 0, to: entries.count, by: 2).map { start in
            AdhkarCardRow(
                id: rowId(firstDhikrId: dhikrId(entries[start])),
                entries: Array(entries[start..<min(start + 2, entries.count)])
            )
        }
    }

    /// The id to scroll to for a dhikr. A lazy stack only knows the ids of its own rows before it has
    /// built them, so with two columns that is the row and not the card. Rows never cross a section.
    static func scrollTarget(dhikrId: String, sections: [[String]], isTwoColumn: Bool) -> String? {
        for section in sections {
            guard let index = section.firstIndex(of: dhikrId) else { continue }
            return isTwoColumn ? rowId(firstDhikrId: section[index - index % 2]) : dhikrId
        }
        return nil
    }

    /// `jumpPillDirection` (`AdhkarJumpPill.tsx`): nil while the target is visible or nothing has reported yet.
    static func jumpDirection(visible: [Int], target: Int) -> AdhkarJumpDirection? {
        guard let first = visible.min(), !visible.contains(target) else { return nil }
        return target < first ? .up : .down
    }

    private static func rowId(firstDhikrId: String) -> String {
        "row-\(firstDhikrId)"
    }
}

/// Reports whether at least half of a card is on screen. iOS 17 can only tell that the lazy stack
/// holds the card.
struct AdhkarCardVisibilityModifier: ViewModifier {
    let onChange: (Bool) -> Void

    @State private var isHalfVisible = false

    func body(content: Content) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            content
                .onScrollVisibilityChange(threshold: 0.5) { visible in
                    isHalfVisible = visible
                    onChange(visible)
                }
                // Returning from the reader does not report the scroll visibility again.
                .onAppear { onChange(isHalfVisible) }
                .onDisappear { onChange(false) }
        } else {
            content
                .onAppear { onChange(true) }
                .onDisappear { onChange(false) }
        }
    }
}

/// Size and colour of a segment by its kind (`toneSize` / `toneColors` in `AdhkarArabicText.tsx`).
enum AdhkarSegmentTone {
    static func scale(for kind: AdhkarSegmentKindModel) -> CGFloat {
        kind == .narration ? 0.80 : 1
    }

    static func color(for kind: AdhkarSegmentKindModel, theme: BayaanTheme) -> Color {
        switch kind {
        case .dhikr: return theme.text
        case .narration: return theme.textSecondary
        case .addition: return theme.text.opacity(0.75)
        }
    }
}

/// The mushaf settings that Quran passages in adhkar follow (`AdhkarQuranPassage.tsx`).
public struct AdhkarQuranTextStyle: Equatable, Sendable {
    public var renderer: MushafRenderer
    public var weight: MushafTextWeight
    /// The colour of the names of Allah, `.none` while the highlight is off.
    public var allahNames: AllahHighlightStyle

    public init(
        renderer: MushafRenderer = .dkV1,
        weight: MushafTextWeight = .normal,
        allahNames: AllahHighlightStyle = .none
    ) {
        self.renderer = renderer
        self.weight = weight
        self.allahNames = allahNames
    }

    public init(settings: AppSettingsSnapshotModel) {
        self.init(
            renderer: MushafRenderer.from(script: settings.mushafScript),
            weight: MushafTextWeight.allCases.first {
                $0.rawValue.lowercased() == settings.arabicTextWeight.lowercased()
            } ?? .normal,
            allahNames: settings.allahNameHighlightColor
        )
    }

    /// `text` with the names of Allah in `color`. Spans count Unicode scalars.
    static func tinted(_ text: String, names spans: [AllahNameSpanModel], color: Color) -> AttributedString {
        let scalars = Array(text.unicodeScalars)
        func piece(_ range: Range<Int>) -> AttributedString {
            AttributedString(String(String.UnicodeScalarView(scalars[range])))
        }
        var result = AttributedString()
        var position = 0
        for span in spans.sorted(by: { $0.startChar < $1.startChar }) {
            let start = Int(span.startChar)
            let end = Int(span.endChar)
            guard start >= position, end > start, end <= scalars.count else { continue }
            result += piece(position ..< start)
            var name = piece(start ..< end)
            name.foregroundColor = color
            result += name
            position = end
        }
        return result + piece(position ..< scalars.count)
    }

    /// `getArabicTextWeightStrokeWidth` (`utils/skiaTextWeight.ts`).
    func strokeWidth(fontSize: CGFloat) -> CGFloat {
        switch weight {
        case .normal: return 0
        case .medium: return max(0.25, fontSize * 0.015)
        case .bold: return max(0.45, fontSize * 0.028)
        }
    }
}

/// Thickens glyphs as an outline of `strokeWidth` would. SwiftUI text has no stroke attribute, and the
/// Digital Khatt fonts have one weight.
struct AdhkarGlyphStrokeModifier: ViewModifier {
    let strokeWidth: CGFloat

    func body(content: Content) -> some View {
        let reach = strokeWidth / 2
        if reach > 0 {
            content.background {
                ZStack {
                    content.offset(x: reach)
                    content.offset(x: -reach)
                    content.offset(y: reach)
                    content.offset(y: -reach)
                }
                .accessibilityHidden(true)
            }
        } else {
            content
        }
    }
}

/// Which Quran passages of a row have mushaf words. The words are missing until the mushaf database opens.
enum AdhkarPassageText {
    static func resolved(_ index: Int, in texts: [String]) -> String? {
        guard texts.indices.contains(index), !texts[index].isEmpty else { return nil }
        return texts[index]
    }

    static func isComplete(passageCount: Int, resolvedTexts: [String]) -> Bool {
        passageCount == 0
            || (resolvedTexts.count == passageCount && resolvedTexts.allSatisfy { !$0.isEmpty })
    }
}

enum AdhkarReaderMetrics {
    /// Free space after the last line of a dhikr. Where the mini player is drawn over the content,
    /// the text must be able to scroll clear of it.
    @MainActor
    static func bottomSpace(isMiniPlayerVisible: Bool, miniPlayerCoversContent: Bool) -> CGFloat {
        isMiniPlayerVisible && miniPlayerCoversContent ? 108 : BayaanScale.ms(40)
    }

    /// A tenth of the clip per step, as the system slider does.
    static func steppedPosition(from position: Double, duration: Double, forward: Bool) -> Double {
        let step = duration * 0.10
        return min(duration, max(0, position + (forward ? step : -step)))
    }
}
