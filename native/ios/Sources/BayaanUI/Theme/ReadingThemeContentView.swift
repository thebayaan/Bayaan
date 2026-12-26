import BayaanCoreModels
import CoreGraphics
import CoreText
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Appearance segment matching `origin/develop` `components/ReadingThemeContent.tsx` (`System | Light | Dark`).
public enum BayaanAppearanceSegment: String, CaseIterable, Hashable, Sendable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var i18nKey: String {
        switch self {
        case .system: return "settings:readingTheme.system"
        case .light: return "settings:readingTheme.light"
        case .dark: return "settings:readingTheme.dark"
        }
    }

    public var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

private extension BayaanReadingThemeID {
    var contentI18nKey: String {
        switch self {
        case .default: return "content:readingThemes.default"
        case .parchment: return "content:readingThemes.parchment"
        case .white: return "content:readingThemes.white"
        case .sage: return "content:readingThemes.sage"
        case .rose: return "content:readingThemes.rose"
        case .cool: return "content:readingThemes.cool"
        case .sand: return "content:readingThemes.sand"
        case .darkDefault: return "content:readingThemes.darkDefault"
        case .darkSepia: return "content:readingThemes.darkSepia"
        case .oled: return "content:readingThemes.oled"
        case .darkSage: return "content:readingThemes.darkSage"
        case .charcoal: return "content:readingThemes.charcoal"
        case .indigo: return "content:readingThemes.indigo"
        case .darkAmber: return "content:readingThemes.darkAmber"
        }
    }

    var backgroundArgbUInt32: UInt32 {
        let rgba = paletteSpec.backgroundRGBA
        let r = UInt32((rgba.r * 255.0).rounded()) & 0xFF
        let g = UInt32((rgba.g * 255.0).rounded()) & 0xFF
        let b = UInt32((rgba.b * 255.0).rounded()) & 0xFF
        return 0xFF00_0000 | (r << 16) | (g << 8) | b
    }
}

/// 1:1 native SwiftUI port of `origin/develop/components/ReadingThemeContent.tsx`:
/// - Live `@ms(240)`-tall (phone) / `minHeight: @ms(240)` (iPad) Surah An-Nas Digital Khatt Mushaf preview
///   sourced from Rust `engine.readingThemePreviewContent(rewayah:)` (ornamental `quran-common.ttf` divider,
///   `surah-name-qcf.ttf` Surah 114 calligraphic header, rewayah-authentic Basmala & 6 verses)
/// - Outer screen chrome strictly stays Light (`#f4f3ec`) or Dark (`#050b10`); ONLY the preview card tints (`M8-02`)
/// - Disclosure caption: "Changing appearance mode applies to the entire app" (`Manrope-Regular @ms(11)`)
/// - Native `UISegmentedControl` (`32pt`, SF Pro) `System | Light | Dark` with Rust positional auto-pairing (`M8-07`, `M8-B4`)
/// - Wrapped 5-column grid of ONLY the active mode's 7 Rust-sourced theme chips (`60x72@ms`, radius `@ms(14)`,
///   gap `@ms(10)`, `2.5pt` selected border + `1.06` scale, `'ب'` in `ScheherazadeNew-Regular @ms(18)`,
///   `Manrope-Medium @ms(8)` localized label).
public struct ReadingThemeContentView: View {
    @Environment(\.bayaanLanguage) private var envLanguage
    @Binding public var selectedTheme: BayaanReadingThemeID
    @Binding public var appearanceMode: BayaanAppearanceSegment
    public let renderer: MushafRenderer
    public let rewayah: RewayahId
    public let engine: (any BayaanEngineProtocol)?
    public let languageOverride: LanguageCode?
    public let onThemeSelected: ((BayaanReadingThemeID) -> Void)?
    /// The last preview text loaded. It stays up while another riwayah's loads.
    @State private var previewContent: ReadingThemePreviewContentModel?

    public init(
        selectedTheme: Binding<BayaanReadingThemeID>,
        appearanceMode: Binding<BayaanAppearanceSegment>? = nil,
        renderer: MushafRenderer = .dkV1,
        rewayah: RewayahId = .hafs,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode? = nil,
        onThemeSelected: ((BayaanReadingThemeID) -> Void)? = nil
    ) {
        self._selectedTheme = selectedTheme
        if let appearanceMode {
            self._appearanceMode = appearanceMode
        } else {
            self._appearanceMode = Binding(
                get: { selectedTheme.wrappedValue.isDark ? .dark : .light },
                set: { next in
                    let wantDark = next == .dark
                    if selectedTheme.wrappedValue.isDark != wantDark {
                        let paired: BayaanReadingThemeID
                        if let engine {
                            paired = selectedTheme.wrappedValue.switchedMode(
                                to: wantDark ? .dark : .light,
                                using: engine
                            )
                        } else {
                            paired = selectedTheme.wrappedValue.pairedCounterpart
                        }
                        selectedTheme.wrappedValue = paired
                        onThemeSelected?(paired)
                    }
                }
            )
        }
        self.renderer = renderer
        self.rewayah = rewayah
        self.engine = engine
        self.languageOverride = language
        self.onThemeSelected = onThemeSelected
    }

    private var activeLanguage: LanguageCode {
        languageOverride ?? engine?.currentLanguage() ?? envLanguage
    }

    private func localized(_ key: String, fallback: String) -> String {
        guard let engine else { return fallback }
        let value = engine.translateLocalized(key, localizeDigits: true)
        return (value.isEmpty || value == key) ? fallback : value
    }

    private func localizedThemeName(for option: BayaanReadingThemeID, definition: ReadingThemeDefinition?) -> String {
        if let definition {
            let fallback = definition.name.isEmpty ? option.displayName : definition.name
            return localized(definition.nameKey, fallback: fallback)
        }
        let fallback = engine?.readingThemeEnglishLabel(id: option.rawValue) ?? option.displayName
        return localized(option.contentI18nKey, fallback: fallback)
    }

    private func triggerSelectionHaptic() {
        #if os(iOS)
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        #endif
    }

    /// App-chrome theme (`#f4f3ec` light / `#050b10` dark — NEVER tinted by Parchment/Sage/Sepia `M8-02`).
    private var activeChromeTheme: BayaanTheme {
        BayaanTheme(readingThemeID: selectedTheme)
    }

    private var effectiveIsDark: Bool {
        selectedTheme.isDark
    }

    private var rustDefinitions: [ReadingThemeDefinition] {
        engine?.readingThemeDefinitions() ?? []
    }

    private var visibleThemeEntries: [(id: BayaanReadingThemeID, definition: ReadingThemeDefinition?)] {
        if let engine {
            let defs = effectiveIsDark
                ? BayaanReadingTheme.darkDefinitions(from: engine)
                : BayaanReadingTheme.lightDefinitions(from: engine)
            if !defs.isEmpty {
                return defs.compactMap { def in
                    guard let themeID = BayaanReadingThemeID(rawValue: def.id) else { return nil }
                    return (themeID, def)
                }
            }
        }
        let ids = effectiveIsDark ? BayaanReadingThemeID.darkThemes : BayaanReadingThemeID.lightThemes
        return ids.map { ($0, nil) }
    }

    private var selectedPreviewSpec: BayaanReadingThemeSpec {
        if let def = rustDefinitions.first(where: { $0.id == selectedTheme.rawValue }) {
            return BayaanReadingThemeSpec(definition: def)
        }
        return selectedTheme.paletteSpec
    }

    private var dkFontFilename: String {
        switch renderer {
        case .dkIndopak: return "DigitalKhattIndoPak.otf"
        case .dkV1: return "DigitalKhattQuranicV1.otf"
        case .dkV2, .qcfV2: return "DigitalKhattFont.otf"
        }
    }

    public var body: some View {
        let theme = activeChromeTheme
        let chipW = BayaanScale.ms(60)
        let chipH = BayaanScale.ms(72)
        let chipGap = BayaanScale.ms(10)
        let hPad = BayaanScale.ms(16)

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                // 1. Live Surah An-Nas Digital Khatt Miniature Preview (ONLY element tinted by Reading Theme)
                SurahAnNasMiniaturePreview(
                    themeSpec: selectedPreviewSpec,
                    fontFilename: dkFontFilename,
                    rewayah: previewContent?.rewayah ?? rewayah,
                    basmalaText: previewContent?.basmala,
                    versesText: previewContent?.joinedVersesText
                )
                // Before the first load the card only holds its place, so the fallback's Hafs text
                // never flashes for another riwayah.
                .opacity(engine != nil && previewContent == nil ? 0 : 1)
                .padding(.bottom, BayaanScale.ms(12))

                // 2. Disclosure text
                Text(localized("settings:readingTheme.disclosure", fallback: "Changing appearance mode applies to the entire app"))
                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: activeLanguage))
                    .foregroundStyle(theme.textTertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, BayaanScale.ms(8))

                // 3. Native iOS `UISegmentedControl` (`32pt`, SF Pro) — System | Light | Dark (`M8-07`)
                appearanceSegmentedControl
                    .padding(.bottom, BayaanScale.ms(15))

                // 4. Wrapped 5-column chip grid (ONLY the active mode's 7 Rust-sourced themes)
                ReadingThemeChipWrapLayout(spacing: chipGap) {
                    ForEach(visibleThemeEntries, id: \.id) { entry in
                        themeChip(option: entry.id, definition: entry.definition, width: chipW, height: chipH)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("reading_theme_chip_grid")
            }
            .padding(.horizontal, hPad)
            .padding(.bottom, BayaanScale.ms(40))
            .frame(maxWidth: BayaanScale.isTablet ? 640 : .infinity, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(theme.background.ignoresSafeArea())
        .task(id: rewayah) {
            guard let engine else { return }
            let wanted = rewayah
            // The engine reads whole tables for this, so not on the main actor.
            let content = await Task.detached(priority: .userInitiated) {
                engine.readingThemePreviewContent(rewayah: wanted)
            }.value
            if !Task.isCancelled {
                previewContent = content
            }
        }
        .navigationTitle(localized("settings:layout.readingTheme", fallback: "Reading Theme"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func selectAppearanceMode(_ newMode: BayaanAppearanceSegment) {
        triggerSelectionHaptic()
        appearanceMode = newMode
        let next = Self.theme(
            for: newMode,
            from: selectedTheme,
            systemIsDark: BayaanAppearanceController.shared.currentSystemIsDark(),
            engine: engine
        )
        if next != selectedTheme {
            selectedTheme = next
            onThemeSelected?(next)
        }
    }

    /// Light and Dark pair by position (`autoPairAndSwitchMode`, `ReadingThemeContent.tsx`). System never
    /// pairs: it shows the theme saved for the device's mode, so that choice is not overwritten.
    static func theme(
        for mode: BayaanAppearanceSegment,
        from current: BayaanReadingThemeID,
        systemIsDark: Bool,
        engine: (any BayaanEngineProtocol)?
    ) -> BayaanReadingThemeID {
        let isDark: Bool
        switch mode {
        case .system: isDark = systemIsDark
        case .light: isDark = false
        case .dark: isDark = true
        }
        guard current.isDark != isDark else { return current }
        guard let engine else { return current.pairedCounterpart }
        if mode == .system, let settings = try? engine.getAppSettings() {
            let savedId = isDark ? settings.darkReadingThemeId : settings.readingThemeId
            if let saved = BayaanReadingThemeID(rawValue: savedId), saved.isDark == isDark {
                return saved
            }
        }
        return current.switchedMode(to: isDark ? .dark : .light, using: engine)
    }

    private var appearanceSegmentedControl: some View {
        let segments = BayaanAppearanceSegment.allCases
        let titles = segments.map { localized($0.i18nKey, fallback: $0.label) }
        let identifiers = segments.map { "reading_theme_appearance_\($0.rawValue)" }
        let selectedIndexBinding = Binding<Int>(
            get: { segments.firstIndex(of: appearanceMode) ?? 0 },
            set: { idx in
                guard segments.indices.contains(idx) else { return }
                let segment = segments[idx]
                guard segment != appearanceMode else { return }
                selectAppearanceMode(segment)
            }
        )

        return BayaanNativeSegmentedControl(
            titles: titles,
            segmentIdentifiers: identifiers,
            containerIdentifier: "reading_theme_appearance_segment",
            selectedIndex: selectedIndexBinding,
            isDarkMode: effectiveIsDark,
            isRTL: activeLanguage.isRTL,
            preferredHeight: 32
        )
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func themeChip(
        option: BayaanReadingThemeID,
        definition: ReadingThemeDefinition?,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let spec = definition.map(BayaanReadingThemeSpec.init(definition:)) ?? option.paletteSpec
        let isSelected = (option == selectedTheme)
        let chipName = localizedThemeName(for: option, definition: definition)
        let bgArgb = definition?.backgroundArgb ?? option.backgroundArgbUInt32
        let needsSubtleBorder: Bool = {
            if let engine {
                return engine.needsDarkChipSubtleBorder(backgroundArgb: bgArgb)
            }
            let rgba = spec.backgroundRGBA
            let brightness = Int((rgba.r * 255).rounded()) + Int((rgba.g * 255).rounded()) + Int((rgba.b * 255).rounded())
            return brightness < 120
        }()
        let borderColor: Color = {
            if isSelected { return spec.textRGBA.color }
            if needsSubtleBorder { return Color.white.opacity(0.12) }
            return Color.clear
        }()

        Button {
            triggerSelectionHaptic()
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                selectedTheme = option
                onThemeSelected?(option)
            }
        } label: {
            VStack(spacing: BayaanScale.ms(2)) {
                Text("\u{0628}")
                    .font(MushafFontLoader.shared.scheherazadeRegularFont(size: BayaanScale.ms(18)))
                    .foregroundStyle(spec.textRGBA.color)
                    .lineLimit(1)
                Text(chipName)
                    .font(BayaanFont.ui(size: BayaanScale.ms(8), weight: .medium, language: activeLanguage))
                    .foregroundStyle(spec.textRGBA.color.opacity(0.70))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(width: width, height: height)
            .background(
                RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                    .fill(spec.backgroundRGBA.color)
            )
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 2.5)
            )
            .scaleEffect(isSelected ? 1.06 : 1.0)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(chipName)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("reading_theme_chip_\(option.rawValue)")
    }
}

// MARK: - Wrapping Flow Layout (`flexDirection: 'row', flexWrap: 'wrap', gap: ms(10)`)

private struct ReadingThemeChipWrapLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .greatestFiniteMagnitude
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowH: CGFloat = 0
        var usedW: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxW + 0.5 {
                x = 0
                y += rowH + spacing
                rowH = 0
            }
            x += size.width + spacing
            usedW = max(usedW, x - spacing)
            rowH = max(rowH, size.height)
        }
        return CGSize(width: min(maxW, usedW), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowH: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX + 0.5 {
                x = bounds.minX
                y += rowH + spacing
                rowH = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowH = max(rowH, size.height)
        }
    }
}

// MARK: - Live Surah An-Nas Digital Khatt Miniature Preview

private struct SurahAnNasMiniaturePreview: View {
    let themeSpec: BayaanReadingThemeSpec
    let fontFilename: String
    let rewayah: RewayahId
    let basmalaText: String?
    let versesText: String?

    @Environment(\.bayaanLanguage) private var language
    @State private var measuredWidth: CGFloat = 0

    private static let fallbackBasmalaText = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ"
    private static let fallbackAnNasVerses =
        "قُلْ أَعُوذُ بِرَبِّ ٱلنَّاسِ \u{06DD}١ " +
        "مَلِكِ ٱلنَّاسِ \u{06DD}٢ " +
        "إِلَـٰهِ ٱلنَّاسِ \u{06DD}٣ " +
        "مِن شَرِّ ٱلْوَسْوَاسِ ٱلْخَنَّاسِ \u{06DD}٤ " +
        "ٱلَّذِى يُوَسْوِسُ فِى صُدُورِ ٱلنَّاسِ \u{06DD}٥ " +
        "مِنَ ٱلْجِنَّةِ وَٱلنَّاسِ \u{06DD}٦"

    private var resolvedBasmala: String {
        if let basmalaText, !basmalaText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return basmalaText
        }
        return Self.fallbackBasmalaText
    }

    private var resolvedVerses: String {
        if let versesText, !versesText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return versesText
        }
        return Self.fallbackAnNasVerses
    }

    var body: some View {
        let previewHeight = BayaanScale.ms(240)
        let padH = BayaanScale.ms(12)
        let padV = BayaanScale.ms(10)
        let effectiveHeight: CGFloat = {
            guard BayaanScale.isTablet else { return previewHeight }
            #if os(iOS)
            let innerW = max(120, (measuredWidth > 0 ? measuredWidth : 560) - padH * 2)
            let contentH = SurahAnNasPreviewUIView.measuredHeight(
                innerWidth: innerW,
                fontFilename: fontFilename,
                basmalaText: resolvedBasmala,
                versesText: resolvedVerses
            )
            return max(previewHeight, contentH + padV * 2)
            #else
            return previewHeight
            #endif
        }()

        GeometryReader { proxy in
            let innerWidth = max(120, proxy.size.width - padH * 2)
            #if os(iOS)
            SurahAnNasPreviewCanvasUIView(
                innerWidth: innerWidth,
                textColor: UIColor(themeSpec.textRGBA.color),
                dividerColor: UIColor(themeSpec.textSecondaryRGBA.color),
                backgroundColor: UIColor(themeSpec.backgroundRGBA.color),
                fontFilename: fontFilename,
                useHafsBasmalaGlyphs: rewayah == .hafs,
                basmalaText: resolvedBasmala,
                versesText: resolvedVerses
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, padH)
            .padding(.vertical, padV)
            .onAppear {
                if abs(measuredWidth - proxy.size.width) > 1 {
                    measuredWidth = proxy.size.width
                }
            }
            .onChange(of: proxy.size.width) { _, nextW in
                if abs(measuredWidth - nextW) > 1 {
                    measuredWidth = nextW
                }
            }
            #else
            VStack(spacing: 8) {
                Text("سورة الناس")
                    .font(BayaanFont.surahCalligraphy(size: 22))
                    .foregroundStyle(themeSpec.textRGBA.color)
                Text(resolvedBasmala)
                    .font(BayaanFont.quranArabic(size: 16))
                    .foregroundStyle(themeSpec.textRGBA.color)
                Text(resolvedVerses)
                    .font(BayaanFont.quranArabic(size: 18))
                    .foregroundStyle(themeSpec.textRGBA.color)
                    .multilineTextAlignment(.center)
                    .environment(\.layoutDirection, .rightToLeft)
            }
            .padding(.horizontal, padH)
            .padding(.vertical, padV)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            #endif
        }
        .frame(height: effectiveHeight)
        .background(
            RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                .fill(themeSpec.backgroundRGBA.color)
        )
        .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(language == .ar ? "معاينة سمة سورة الناس" : "Surah An-Nas theme preview")
    }
}

#if os(iOS)
private struct SurahAnNasPreviewCanvasUIView: UIViewRepresentable {
    let innerWidth: CGFloat
    let textColor: UIColor
    let dividerColor: UIColor
    let backgroundColor: UIColor
    let fontFilename: String
    let useHafsBasmalaGlyphs: Bool
    let basmalaText: String
    let versesText: String

    func makeUIView(context: Context) -> SurahAnNasPreviewUIView {
        let view = SurahAnNasPreviewUIView()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.contentMode = .redraw
        return view
    }

    func updateUIView(_ uiView: SurahAnNasPreviewUIView, context: Context) {
        uiView.configure(
            innerWidth: innerWidth,
            textColor: textColor,
            dividerColor: dividerColor,
            backgroundColor: backgroundColor,
            fontFilename: fontFilename,
            useHafsBasmalaGlyphs: useHafsBasmalaGlyphs,
            basmalaText: basmalaText,
            versesText: versesText
        )
    }
}

private final class SurahAnNasPreviewUIView: UIView {
    private var innerWidth: CGFloat = 320
    private var textColor: UIColor = .label
    private var dividerColor: UIColor = .secondaryLabel
    private var bgColor: UIColor = .clear
    private var fontFilename: String = "DigitalKhattQuranicV1.otf"
    private var useHafsBasmalaGlyphs: Bool = true
    private var basmalaText: String = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ"
    private var anNasVerses: String =
        "قُلْ أَعُوذُ بِرَبِّ ٱلنَّاسِ \u{06DD}١ " +
        "مَلِكِ ٱلنَّاسِ \u{06DD}٢ " +
        "إِلَـٰهِ ٱلنَّاسِ \u{06DD}٣ " +
        "مِن شَرِّ ٱلْوَسْوَاسِ ٱلْخَنَّاسِ \u{06DD}٤ " +
        "ٱلَّذِى يُوَسْوِسُ فِى صُدُورِ ٱلنَّاسِ \u{06DD}٥ " +
        "مِنَ ٱلْجِنَّةِ وَٱلنَّاسِ \u{06DD}٦"

    private static let refContentWidth: CGFloat = 960
    private static let refVerseFontSize: CGFloat = 48
    private static let refBasmallahRatio: CGFloat = 0.85
    private static let refHeaderNameRatio: CGFloat = 0.40
    private static let refHeaderBottomGap: CGFloat = 30
    private static let refBasmallahBottomGap: CGFloat = 10
    private static let refVerseLineHeightMultiplier: CGFloat = 1.8
    private static let dkFontSizeRef: CGFloat = 1000
    private static let dkSpaceWidthRef: CGFloat = 100

    private static func fontWithBasmFeature(_ baseFont: CTFont) -> CTFont {
        let featureSetting: [CFString: Any] = [
            kCTFontOpenTypeFeatureTag: "basm",
            kCTFontOpenTypeFeatureValue: 1,
        ]
        let attrs: [CFString: Any] = [
            kCTFontFeatureSettingsAttribute: [featureSetting],
        ]
        let descriptor = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
        return CTFontCreateCopyWithAttributes(baseFont, CTFontGetSize(baseFont), nil, descriptor)
    }

    static func measuredHeight(
        innerWidth: CGFloat,
        fontFilename: String,
        basmalaText: String,
        versesText: String
    ) -> CGFloat {
        let resolver = BayaanAssetResolver.shared
        let width = max(120, innerWidth)
        let scale = width / refContentWidth
        let verseFontSize = max(12, refVerseFontSize * scale)
        let basmFontSize = max(11, verseFontSize * refBasmallahRatio)
        let headerGap = refHeaderBottomGap * scale
        let basmGap = refBasmallahBottomGap * scale

        var dividerHeight: CGFloat = verseFontSize * 1.8
        if let refFont = resolver.ctFont(filename: "quran-common.ttf", size: 100) {
            var ch: UniChar = 0xE000
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(refFont, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(refFont, .horizontal, &gid, &adv, 1)
                if adv.width > 1 {
                    let dividerFontSize = (width / adv.width) * 100.0
                    if let scaled = resolver.ctFont(filename: "quran-common.ttf", size: dividerFontSize) {
                        dividerHeight = CTFontGetAscent(scaled) + CTFontGetDescent(scaled)
                    }
                }
            }
        }

        let dkFont = resolver.ctFont(filename: fontFilename, size: verseFontSize)
            ?? resolver.ctFont(filename: "DigitalKhattQuranicV1.otf", size: verseFontSize)
            ?? resolver.ctFont(filename: "DigitalKhattFont.otf", size: verseFontSize)
            ?? CTFontCreateWithName("GeezaPro" as CFString, verseFontSize, nil)
        let basmBaseFont = resolver.ctFont(filename: fontFilename, size: basmFontSize)
            ?? resolver.ctFont(filename: "DigitalKhattQuranicV1.otf", size: basmFontSize)
            ?? resolver.ctFont(filename: "DigitalKhattFont.otf", size: basmFontSize)
            ?? CTFontCreateWithName("GeezaPro" as CFString, basmFontSize, nil)
        let basmFont = fontWithBasmFeature(basmBaseFont)
        let basmHeight = CTFontGetAscent(basmFont) + CTFontGetDescent(basmFont) + CTFontGetLeading(basmFont)

        let rtlCenterPara = NSMutableParagraphStyle()
        rtlCenterPara.alignment = .center
        rtlCenterPara.baseWritingDirection = .rightToLeft
        let ayaKern = dkSpaceWidthRef * (verseFontSize / dkFontSizeRef)
        let verseAttr = NSMutableAttributedString(
            string: versesText,
            attributes: [.font: dkFont, .paragraphStyle: rtlCenterPara]
        )
        let nsVerses = versesText as NSString
        for i in 0..<nsVerses.length where nsVerses.character(at: i) == 0x20 {
            let prev = i > 0 ? nsVerses.character(at: i - 1) : 0
            let next = i + 1 < nsVerses.length ? nsVerses.character(at: i + 1) : 0
            if (prev >= 0x0660 && prev <= 0x0669) || next == 0x06DD {
                verseAttr.addAttribute(.kern, value: ayaKern, range: NSRange(location: i, length: 1))
            }
        }
        let verseTypesetter = CTTypesetterCreateWithAttributedString(verseAttr)
        var lineCount = 0
        var idx: CFIndex = 0
        while idx < verseAttr.length {
            let count = max(1, CTTypesetterSuggestLineBreak(verseTypesetter, idx, Double(width)))
            lineCount += 1
            idx += count
        }
        let dkLineHeight = max(
            verseFontSize * refVerseLineHeightMultiplier,
            CTFontGetAscent(dkFont) + CTFontGetDescent(dkFont) + CTFontGetLeading(dkFont)
        )
        let verseTotalHeight = CGFloat(max(1, lineCount)) * dkLineHeight
        return ceil(dividerHeight + headerGap + basmHeight + basmGap + verseTotalHeight)
    }

    func configure(
        innerWidth: CGFloat,
        textColor: UIColor,
        dividerColor: UIColor,
        backgroundColor: UIColor,
        fontFilename: String,
        useHafsBasmalaGlyphs: Bool,
        basmalaText: String,
        versesText: String
    ) {
        self.innerWidth = max(120, innerWidth)
        self.textColor = textColor
        self.dividerColor = dividerColor
        self.bgColor = backgroundColor
        self.fontFilename = fontFilename
        self.useHafsBasmalaGlyphs = useHafsBasmalaGlyphs
        self.basmalaText = basmalaText
        self.anNasVerses = versesText
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.clear(rect)
        let resolver = BayaanAssetResolver.shared
        let width = min(bounds.width, innerWidth)
        let xOrigin = (bounds.width - width) * 0.5
        let scale = width / Self.refContentWidth
        let verseFontSize = max(12, Self.refVerseFontSize * scale)
        let basmFontSize = max(11, verseFontSize * Self.refBasmallahRatio)
        let headerGap = Self.refHeaderBottomGap * scale
        let basmGap = Self.refBasmallahBottomGap * scale

        // 1. Measure divider (`quran-common.ttf` U+E000) to span full `width`
        var dividerFont: CTFont?
        var dividerGlyph: CGGlyph = 0
        var dividerAdv: CGFloat = 0
        var dividerHeight: CGFloat = verseFontSize * 1.8
        var dividerFontSize: CGFloat = verseFontSize * 1.8

        if let refFont = resolver.ctFont(filename: "quran-common.ttf", size: 100) {
            var ch: UniChar = 0xE000
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(refFont, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(refFont, .horizontal, &gid, &adv, 1)
                if adv.width > 1 {
                    dividerFontSize = (width / adv.width) * 100.0
                    if let scaled = resolver.ctFont(filename: "quran-common.ttf", size: dividerFontSize) {
                        dividerFont = scaled
                        dividerGlyph = gid
                        var sAdv = CGSize.zero
                        CTFontGetAdvancesForGlyphs(scaled, .horizontal, &gid, &sAdv, 1)
                        dividerAdv = sAdv.width
                        dividerHeight = CTFontGetAscent(scaled) + CTFontGetDescent(scaled)
                    }
                }
            }
        }

        // 2. Measure Surah 114 QCF calligraphic name (`surah-name-qcf.ttf`, `0xFBEB`) with font-metrics centering
        let qcfScalar: UniChar = BayaanSurahHeaderGlyphs.qcfScalar(for: 114).map { UniChar($0.value) } ?? 0xFBEB
        var nameFont: CTFont?
        var nameGlyph: CGGlyph = 0
        var nameAdvanceWidth: CGFloat = 0
        if let nf = resolver.ctFont(filename: "surah-name-qcf.ttf", size: dividerFontSize * Self.refHeaderNameRatio) {
            var ch = qcfScalar
            var gid: CGGlyph = 0
            if CTFontGetGlyphsForCharacters(nf, &ch, &gid, 1), gid != 0 {
                var adv = CGSize.zero
                CTFontGetAdvancesForGlyphs(nf, .horizontal, &gid, &adv, 1)
                nameFont = nf
                nameGlyph = gid
                nameAdvanceWidth = adv.width
            }
        }

        // 3. Build Basmala (`basm=1` OpenType feature) & Verses (`heightMultiplier = 1.8`, `ayaLetterSpacing`)
        let dkFont = resolver.ctFont(filename: fontFilename, size: verseFontSize)
            ?? resolver.ctFont(filename: "DigitalKhattQuranicV1.otf", size: verseFontSize)
            ?? resolver.ctFont(filename: "DigitalKhattFont.otf", size: verseFontSize)
            ?? CTFontCreateWithName("GeezaPro" as CFString, verseFontSize, nil)

        let basmBaseFont = resolver.ctFont(filename: fontFilename, size: basmFontSize)
            ?? resolver.ctFont(filename: "DigitalKhattQuranicV1.otf", size: basmFontSize)
            ?? resolver.ctFont(filename: "DigitalKhattFont.otf", size: basmFontSize)
            ?? CTFontCreateWithName("GeezaPro" as CFString, basmFontSize, nil)
        let basmFont = Self.fontWithBasmFeature(basmBaseFont)

        let rtlCenterPara = NSMutableParagraphStyle()
        rtlCenterPara.alignment = .center
        rtlCenterPara.baseWritingDirection = .rightToLeft

        let basmAttr = NSAttributedString(
            string: basmalaText,
            attributes: [.font: basmFont, .foregroundColor: textColor, .paragraphStyle: rtlCenterPara]
        )
        let basmLine = CTLineCreateWithAttributedString(basmAttr)
        let basmAsc = CTFontGetAscent(basmFont)
        let basmDesc = CTFontGetDescent(basmFont)
        let basmLead = CTFontGetLeading(basmFont)
        let basmHeight = basmAsc + basmDesc + basmLead

        // Apply `ayaLetterSpacing = SPACEWIDTH * (verseFontSize / 1000)` around ayah markers (`ReadingThemeContent.tsx:413-450`)
        let ayaKern = Self.dkSpaceWidthRef * (verseFontSize / Self.dkFontSizeRef)
        let verseAttr = NSMutableAttributedString(
            string: anNasVerses,
            attributes: [.font: dkFont, .foregroundColor: textColor, .paragraphStyle: rtlCenterPara]
        )
        let nsVerses = anNasVerses as NSString
        for i in 0..<nsVerses.length {
            if nsVerses.character(at: i) == 0x20 {
                let prev = i > 0 ? nsVerses.character(at: i - 1) : 0
                let next = i + 1 < nsVerses.length ? nsVerses.character(at: i + 1) : 0
                if (prev >= 0x0660 && prev <= 0x0669) || next == 0x06DD {
                    verseAttr.addAttribute(.kern, value: ayaKern, range: NSRange(location: i, length: 1))
                }
            }
        }

        let verseTypesetter = CTTypesetterCreateWithAttributedString(verseAttr)
        var verseLines: [CTLine] = []
        var idx: CFIndex = 0
        while idx < verseAttr.length {
            let count = max(1, CTTypesetterSuggestLineBreak(verseTypesetter, idx, Double(width)))
            verseLines.append(CTTypesetterCreateLine(verseTypesetter, CFRangeMake(idx, count)))
            idx += count
        }

        let dkAsc = CTFontGetAscent(dkFont)
        let dkDesc = CTFontGetDescent(dkFont)
        let dkLead = CTFontGetLeading(dkFont)
        // Exact `ReadingThemeContent.tsx:75,428` SkParagraph `heightMultiplier: 1.8`
        // (`max(1.8 * fontSize, ascent + descent + leading)` = `40.9pt` for DK V1 at `17.05pt`).
        let verseLineHeight = max(verseFontSize * Self.refVerseLineHeightMultiplier, dkAsc + dkDesc + dkLead)
        let verseHalfLeading = max(0, (verseLineHeight - (dkAsc + dkDesc)) * 0.5)
        let verseBaselineOffset = (dkAsc + verseHalfLeading).rounded()
        let verseTotalHeight = CGFloat(max(1, verseLines.count)) * verseLineHeight

        let totalHeight = dividerHeight + headerGap + basmHeight + basmGap + verseTotalHeight
        var y = max(0, (bounds.height - totalHeight) * 0.5)

        // Draw Divider
        let headerCenterX = xOrigin + width * 0.5
        let headerCenterY = y + dividerHeight * 0.5
        if let dividerFont, dividerGlyph != 0 {
            let asc = CTFontGetAscent(dividerFont)
            let baselineY = y + asc
            let drawX = xOrigin + (width - dividerAdv) * 0.5
            ctx.saveGState()
            ctx.textMatrix = .identity
            ctx.setFillColor(dividerColor.cgColor)
            ctx.translateBy(x: 0, y: baselineY)
            ctx.scaleBy(x: 1, y: -1)
            var g = dividerGlyph
            var p = CGPoint(x: drawX, y: 0)
            CTFontDrawGlyphs(dividerFont, &g, &p, 1, ctx)
            ctx.restoreGState()
        }

        // Draw QCF Surah 114 Name centered via font-metrics (`ReadingThemeContent.tsx:500`, SourceIn recolor)
        if let nameFont, nameGlyph != 0 {
            let qAsc = CTFontGetAscent(nameFont)
            let qDesc = CTFontGetDescent(nameFont)
            let layerRect = CGRect(x: xOrigin, y: y, width: width, height: dividerHeight)
            ctx.saveGState()
            ctx.beginTransparencyLayer(in: layerRect, auxiliaryInfo: nil)
            ctx.saveGState()
            ctx.textMatrix = .identity
            ctx.translateBy(x: headerCenterX, y: headerCenterY)
            ctx.scaleBy(x: 1, y: -1)
            var g = nameGlyph
            var p = CGPoint(x: -nameAdvanceWidth * 0.5, y: -(qAsc - qDesc) * 0.5)
            CTFontDrawGlyphs(nameFont, &g, &p, 1, ctx)
            ctx.restoreGState()
            ctx.setBlendMode(.sourceIn)
            ctx.setFillColor(textColor.cgColor)
            ctx.fill(layerRect)
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }

        y += dividerHeight + headerGap

        // Draw Basmala (`basm=1`) via exact HarfBuzz-shaped glyph coordinates for Hafs, or live CoreText for non-Hafs rewayat
        let basmBaselineY = y + ceil(basmAsc)
        let drewHafsGlyphs = useHafsBasmalaGlyphs && DigitalKhattBasmalaGlyphs.draw(
            ctx: ctx,
            fontFilename: fontFilename,
            fontSize: basmFontSize,
            centerX: headerCenterX,
            baselineY: basmBaselineY,
            color: textColor.cgColor,
            resolver: resolver
        )
        if !drewHafsGlyphs {
            let basmPenX = xOrigin + CGFloat(CTLineGetPenOffsetForFlush(basmLine, 0.5, Double(width)))
            ctx.saveGState()
            ctx.translateBy(x: basmPenX, y: basmBaselineY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.textMatrix = .identity
            ctx.textPosition = .zero
            CTLineDraw(basmLine, ctx)
            ctx.restoreGState()
        }

        y += basmHeight + basmGap

        // Draw Verses (exact 3-line centered RTL Digital Khatt layout with SkParagraph half-leading)
        for (lineIdx, line) in verseLines.enumerated() {
            let penX = xOrigin + CGFloat(CTLineGetPenOffsetForFlush(line, 0.5, Double(width)))
            let baselineY = y + CGFloat(lineIdx) * verseLineHeight + verseBaselineOffset
            ctx.saveGState()
            ctx.translateBy(x: penX, y: baselineY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.textMatrix = .identity
            ctx.textPosition = .zero
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }
    }
}
#endif
