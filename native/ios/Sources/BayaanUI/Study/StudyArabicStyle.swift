import BayaanCoreModels
import SwiftUI

/// The reader's Quran text settings, which the word grids and the word card follow (`WBWContent.tsx`,
/// `WordCard.tsx`, `WordHeaderText.tsx`): size, Text Thickness, mushaf face and Allah-name highlight.
public struct StudyArabicStyle: Equatable, Sendable {
    /// Where a word is drawn: the grids use the reading size, the card multiples of it.
    enum Use {
        case grid
        case header
        case compact
    }

    public var fontScale: Float
    public var weight: MushafTextWeight
    public var renderer: MushafRenderer
    /// The colour of the names of Allah; `nil` while the highlight is off.
    public var divineNames: AllahNameHighlightPalette?

    public init(
        fontScale: Float = 1.0,
        weight: MushafTextWeight = .normal,
        renderer: MushafRenderer = .dkV1,
        divineNames: AllahNameHighlightPalette? = nil
    ) {
        self.fontScale = fontScale
        self.weight = weight
        self.renderer = renderer
        self.divineNames = divineNames
    }

    /// The saved settings, or the defaults when they cannot be read.
    init(engine: (any BayaanEngineProtocol)?) {
        guard let settings = try? engine?.getAppSettings() else {
            self.init()
            return
        }
        self.init(settings: settings)
    }

    init(settings: AppSettingsSnapshotModel) {
        // A fresh install has not chosen its mushaf yet; the sheet's verse preview reads it the same way.
        let isUnchosen = settings.updatedAtMs == 0 && settings.mushafScript == .madani1421
        let script: MushafScript = isUnchosen ? .madani1405 : settings.mushafScript
        let weight: MushafTextWeight
        switch settings.arabicTextWeight.lowercased() {
        case "bold": weight = .bold
        case "medium": weight = .medium
        default: weight = .normal
        }
        self.init(
            fontScale: settings.arabicFontScale,
            weight: weight,
            renderer: MushafRenderer.from(script: script),
            divineNames: AllahNameHighlightPalette(rawValue: settings.allahNameHighlightColor.rawValue)
        )
    }

    /// `base` is the reading list's 26 pt verse size, at which `scale` is 1.
    static func size(_ use: Use, scale: Float, base: CGFloat) -> CGFloat {
        let reading = base * MushafReaderStore.arabicFontSize(forScale: scale) / 26
        switch use {
        case .grid: return reading
        case .header: return (reading * 1.4).rounded()
        case .compact: return (reading * 0.85).rounded()
        }
    }

    @MainActor
    func size(_ use: Use) -> CGFloat {
        Self.size(use, scale: fontScale, base: BayaanScale.ms(26))
    }

    /// The words are Hafs's in every rewayah. The mushaf face draws the mushaf's own text; the
    /// word-by-word text keeps the Uthmanic Hafs face it is encoded for (`MushafWordText`).
    func font(size: CGFloat, isMushafText: Bool) -> Font {
        guard isMushafText else { return MushafFontLoader.shared.arabicReadingFont(size: size) }
        return MushafFontLoader.shared.digitalKhattReadingFont(for: renderer, rewayah: .hafs, size: size)
    }

    /// The words the highlight colours; none while it is off or nothing can find the names.
    func divineNamePositions(in words: [WbwWord], source: (any VerseTextAllahNameSource)?) -> Set<UInt16> {
        guard divineNames != nil, let source else { return [] }
        let named = words.filter { !source.allahNameSpans(inText: $0.textUthmani).isEmpty }
        return Set(named.map(\.position))
    }

    /// A word as the grid and the card draw it: a name of Allah takes the highlight colour whole
    /// (`headerCharColors`), any other word its tajweed.
    func attributedWord(
        _ text: String,
        isDivineName: Bool,
        tajweedSpans: [LineTajweedSpanModel],
        tajweedEnabled: Bool,
        theme: MushafReadingThemeSpec
    ) -> AttributedString {
        let palette = isDivineName ? divineNames : nil
        return TajweedSpanRenderer.attributedString(
            text: text,
            tajweedSpans: palette == nil ? tajweedSpans : [],
            defaultColor: palette?.color(isDark: theme.isDark) ?? theme.text,
            isDarkMode: theme.isDark,
            tajweedEnabled: tajweedEnabled
        )
    }
}

extension MushafWordText {
    /// The mushaf's text of the words of one Hafs verse, by word-by-word position. A word the source has
    /// no text for is left out.
    static func texts(of words: [WbwWord], source: (any MushafStudyDataSource)?) -> [UInt16: String] {
        guard let source, let verse = words.first?.verseKey else { return [:] }
        let slots = Dictionary(
            source.getMushafWordSlots(verseKey: verse, rewayah: .hafs).map { ($0.position, $0.text) },
            uniquingKeysWith: { first, _ in first }
        )
        var texts: [UInt16: String] = [:]
        for word in words where word.verseKey == verse {
            texts[word.position] = text(of: word.position, in: verse, slots: slots)
        }
        return texts
    }
}

/// Thickens Arabic text as Text Thickness does on the mushaf. SwiftUI cannot outline text, so copies shifted
/// by half the outline's width are drawn under it.
private struct StudyArabicThickening: ViewModifier {
    let width: CGFloat

    func body(content: Content) -> some View {
        if width > 0 {
            content.background { copies(of: content) }
        } else {
            content
        }
    }

    private func copies(of content: Content) -> some View {
        let shift = width / 2
        return ZStack {
            content.offset(x: -shift)
            content.offset(x: shift)
            content.offset(y: -shift)
            content.offset(y: shift)
        }
        .accessibilityHidden(true)
    }
}

extension View {
    func studyArabicWeight(_ weight: MushafTextWeight, size: CGFloat) -> some View {
        modifier(StudyArabicThickening(width: weight.strokeWidth(fontSize: size)))
    }
}
