import BayaanCoreModels
import SwiftUI

private let settingsSampleVerse = "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ ۝١"

/// 1:1 Production `origin/develop` Mushaf Settings (`components/MushafSettingsContent.tsx`
/// & `components/sheets/MushafLayoutPanel.tsx`):
/// - Edge-to-edge `BayaanActionSheetContainer` (`0.82` height) when presented from Mushaf, or pushed route from Settings
/// - Exact monochrome `Manrope` typography & `BayaanSheetGroupedCard` (`text@4%`, `1pt border text@6%`, `r=@ms(14)`)
/// - Exact section order: `VIEW TYPE` (Mushaf / List), `SCROLL DIRECTION` (Horizontal / Vertical),
///   `PAGE DESIGN` (Fullscreen / Book), `READING THEME` (single-row drill-in to `ReadingThemeContentView`),
///   `WORD BY WORD` (English Meanings / Transliteration), `FONT SIZE` (List view only), `TEXT THICKNESS`,
///   `DIVINE NAMES` + `Thematic Highlighting`, `RECITATION` (Check my recitation, Recognition model, Recitation history),
///   `FONT` (Tajweed + 4 canonical 604p formats), `REWAYAH` (8+12 taxonomy).
public struct MushafSettingsSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @Bindable public var store: MushafReaderStore
    public let hifzController: IosRecitationController?
    public let onOpenRecitationModels: (() -> Void)?
    public let onSyncThemeMode: ((BayaanThemeMode) -> Void)?
    public let onSyncReadingTheme: ((BayaanReadingTheme) -> Void)?
    public let onOpenReadingTheme: (() -> Void)?
    public let isPushed: Bool
    public let showDragIndicator: Bool
    private let externalAppearanceMode: Binding<BayaanAppearanceSegment>?

    private static let defaultSaheehBasmalaRaw =
        "In the name of Allāh,<sup foot_note=\"195932\">1</sup> the Entirely Merciful, the Especially Merciful.<sup foot_note=\"195933\">2</sup>"

    @State private var showReadingTheme: Bool = false
    @State private var rewayahAccordionExpanded: Bool = false
    @State private var showDiffLegend: Bool = false
    @State private var showClearHistoryAlert: Bool = false
    @State private var showRemoveModelAlert: Bool = false
    @State private var qcfStats: QcfCacheStatsModel?
    @State private var qcfActionMessage: String?

    public init(
        store: MushafReaderStore,
        hifzController: IosRecitationController? = nil,
        onOpenRecitationModels: (() -> Void)? = nil,
        onSyncThemeMode: ((BayaanThemeMode) -> Void)? = nil,
        onOpenReadingTheme: (() -> Void)? = nil,
        isPushed: Bool = false,
        showDragIndicator: Bool = true,
        appearanceMode: Binding<BayaanAppearanceSegment>? = nil,
        onSyncReadingTheme: ((BayaanReadingTheme) -> Void)? = nil
    ) {
        self.store = store
        self.hifzController = hifzController
        self.onOpenRecitationModels = onOpenRecitationModels
        self.onSyncThemeMode = onSyncThemeMode
        self.onSyncReadingTheme = onSyncReadingTheme
        self.onOpenReadingTheme = onOpenReadingTheme
        self.isPushed = isPushed
        self.showDragIndicator = showDragIndicator
        self.externalAppearanceMode = appearanceMode
    }

    /// Exact canonical `origin/develop` `constants/readingThemes.ts:29-239` names.
    public static func canonicalThemeName(for id: ReadingThemeId) -> String {
        BayaanReadingTheme(rawValue: id.rawValue)?.displayName ?? id.displayName
    }

    private var activeLanguage: LanguageCode {
        store.language
    }

    private var isRTL: Bool {
        store.engine.isLanguageRTL(activeLanguage)
    }

    private func t(_ key: String, fallback: String) -> String {
        let val = store.engine.translateLocalized(key, localizeDigits: true)
        return (val.isEmpty || val == key) ? fallback : val
    }

    private func t(_ key: String, params: [TranslationParam], fallback: String) -> String {
        let val = store.engine.translateWithLocalized(
            key: key,
            params: params,
            localizeDigits: true
        )
        return (val.isEmpty || val == key) ? fallback : val
    }

    private func t(_ key: String, fallbackEn: String, fallbackAr: String) -> String {
        let val = store.engine.translateLocalized(key, localizeDigits: true)
        if !val.isEmpty && val != key { return val }
        return isRTL ? fallbackAr : fallbackEn
    }

    private func t(
        _ key: String,
        params: [TranslationParam],
        fallbackEn: String,
        fallbackAr: String
    ) -> String {
        let val = store.engine.translateWithLocalized(
            key: key,
            params: params,
            localizeDigits: true
        )
        if !val.isEmpty && val != key { return val }
        return isRTL ? fallbackAr : fallbackEn
    }

    private func localizedAllahPaletteName(_ option: AllahNameHighlightPalette) -> String {
        let fallbackAr: String = switch option {
        case .gold: "ذهبي"
        case .emerald: "زمردي"
        case .blue: "أزرق"
        case .rose: "وردي"
        }
        return t(
            "content:allahHighlight.\(option.rawValue)",
            fallbackEn: option.displayName,
            fallbackAr: fallbackAr
        )
    }

    private static func isRTLText(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (0x0590...0x08FF).contains(v)
                || (0xFB50...0xFDFF).contains(v)
                || (0xFE70...0xFEFF).contains(v)
        }
    }

    private func localizedDigits(_ value: Int) -> String {
        store.engine.localizeDigits(language: activeLanguage, text: String(value))
    }

    private var headerTracking: CGFloat {
        CGFloat(store.engine.latinLetterSpacing(language: activeLanguage, value: 1.2))
    }

    private func localizedThemeName(for id: ReadingThemeId) -> String {
        BayaanReadingTheme(rawValue: id.rawValue)?.localizedDisplayName(using: store.engine)
            ?? Self.canonicalThemeName(for: id)
    }

    private var activeRecitationController: IosRecitationController? {
        hifzController ?? IosRecitationController.activeShared
    }

    /// Matches `origin/develop/components/MushafSettingsContent.tsx:1222-1224` &
    /// `i18n/locales/en/settings.json:298` (`Using: Saheeh International Translation with footnotes`),
    /// using localized `settings:mushafSettings.translationSource` for the default bundled edition or
    /// the dynamically looked-up Rust translation catalog entry when customized.
    private var translationSourceHelperText: String {
        let defaultSource = t(
            "settings:mushafSettings.translationSource",
            fallback: "Using: Saheeh International Translation with footnotes"
        )
        let activeId = (try? store.engine.getAppSettings())?.activeTranslationIds.first
        if let activeId, !activeId.isEmpty, activeId != "saheeh" {
            let catalogEntry = (try? store.engine.listTranslationCatalog(language: activeLanguage))?
                .first { $0.id == activeId }
            let displayName: String = {
                if let entry = catalogEntry {
                    return !entry.name.isEmpty ? entry.name : entry.englishName
                }
                return activeId
            }()
            let prefix: String
            if let colonIdx = defaultSource.firstIndex(of: ":") {
                prefix = String(defaultSource[...colonIdx])
            } else {
                prefix = isRTL ? "المستخدمة:" : "Using:"
            }
            return "\(prefix) \(displayName)"
        }
        return defaultSource
    }

    private var translationPreviewRawText: String {
        let activeId = (try? store.engine.getAppSettings())?.activeTranslationIds.first ?? "saheeh"
        if let entry = (try? store.engine.fetchVerseTranslations(
            surah: 1,
            ayah: 1,
            editionIds: [activeId]
        ))?.first {
            if !entry.rawText.isEmpty {
                return entry.rawText
            }
            if !entry.text.isEmpty {
                return entry.text
            }
        }
        if activeId != "saheeh",
           let saheeh = (try? store.engine.fetchVerseTranslations(
               surah: 1,
               ayah: 1,
               editionIds: ["saheeh"]
           ))?.first
        {
            if !saheeh.rawText.isEmpty { return saheeh.rawText }
            if !saheeh.text.isEmpty { return saheeh.text }
        }
        return Self.defaultSaheehBasmalaRaw
    }

    /// Parses `<sup foot_note="...">N</sup>` (and `<sup>N</sup>`) matching
    /// `origin/develop/components/utils/FormattedText.tsx:24-137`.
    private func formattedTranslationPreview(
        rawText: String,
        fontSize: CGFloat,
        textColor: Color,
        previewLanguage: LanguageCode
    ) -> AttributedString {
        var result = AttributedString()
        let baseFont = BayaanFont.ui(size: fontSize, weight: .regular, language: previewLanguage)
        let supSize = max(fontSize * 0.75, 10)
        // Match RN iOS `FormattedText.tsx:125,175` where `{ fontWeight: 'bold' }` merges over
        // `fontFamily: 'Manrope-Regular'` and renders `Manrope-Regular` (`M8-R3-02`).
        let supFont = BayaanFont.ui(size: supSize, weight: .regular, language: previewLanguage)
        let footnoteBlue = Color(bayaanHex: "#3498db")

        let pattern = #"<sup(?:\s+[^>]*)?>(.*?)</sup>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            var plain = AttributedString(rawText)
            plain.font = baseFont
            plain.foregroundColor = textColor
            return plain
        }

        let nsText = rawText as NSString
        let matches = regex.matches(in: rawText, range: NSRange(location: 0, length: nsText.length))
        var cursor = 0

        for match in matches {
            let fullRange = match.range
            if fullRange.location > cursor {
                let plainSlice = nsText.substring(
                    with: NSRange(location: cursor, length: fullRange.location - cursor)
                )
                var segment = AttributedString(plainSlice)
                segment.font = baseFont
                segment.foregroundColor = textColor
                result.append(segment)
            }

            let innerRange = match.range(at: 1)
            let numberText = innerRange.location != NSNotFound
                ? nsText.substring(with: innerRange)
                : ""
            if !numberText.isEmpty {
                let tagText = nsText.substring(with: fullRange)
                let isFootnote = tagText.contains("foot_note")
                var supSegment = AttributedString(isFootnote ? "[\(numberText)]" : numberText)
                supSegment.font = supFont
                supSegment.foregroundColor = isFootnote ? footnoteBlue : textColor
                result.append(supSegment)
            }
            cursor = fullRange.location + fullRange.length
        }

        if cursor < nsText.length {
            let tail = nsText.substring(from: cursor)
            var segment = AttributedString(tail)
            segment.font = baseFont
            segment.foregroundColor = textColor
            result.append(segment)
        }
        return result
    }

    private var activeAppearanceMode: BayaanAppearanceSegment {
        externalAppearanceMode?.wrappedValue ?? store.appearanceMode
    }

    /// System shows the theme saved for the device's mode; only an explicit Light or Dark pairs themes.
    private func savedReadingTheme(dark: Bool) -> ReadingThemeId? {
        guard let settings = try? store.engine.getAppSettings(),
              let saved = ReadingThemeId.fromId(dark ? settings.darkReadingThemeId : settings.readingThemeId),
              saved.isDark == dark
        else { return nil }
        return saved
    }

    private var appearanceModeBinding: Binding<BayaanAppearanceSegment> {
        Binding(
            get: { externalAppearanceMode?.wrappedValue ?? store.appearanceMode },
            set: { next in
                store.setAppearanceMode(next)
                externalAppearanceMode?.wrappedValue = next

                let targetIsDark: Bool
                switch next {
                case .system:
                    targetIsDark = BayaanAppearanceController.shared.currentSystemIsDark()
                case .light:
                    targetIsDark = false
                case .dark:
                    targetIsDark = true
                }

                let resolved: ReadingThemeId
                if store.readingThemeId.isDark != targetIsDark {
                    if next == .system, let saved = savedReadingTheme(dark: targetIsDark) {
                        resolved = saved
                    } else if let currentBayaan = BayaanReadingTheme(rawValue: store.readingThemeId.rawValue) {
                        let paired = currentBayaan.switchedMode(
                            to: targetIsDark ? .dark : .light,
                            using: store.engine
                        )
                        resolved = ReadingThemeId.fromId(paired.rawValue) ?? (targetIsDark ? .darkNavy : .cream)
                    } else {
                        resolved = targetIsDark ? .darkNavy : .cream
                    }
                    store.setReadingTheme(resolved)
                } else {
                    resolved = store.readingThemeId
                }

                onSyncThemeMode?(resolved.mappedThemeMode)
                if let bayaanTheme = BayaanReadingTheme(rawValue: resolved.rawValue) {
                    onSyncReadingTheme?(bayaanTheme)
                }
            }
        )
    }

    private var isVerticalScroll: Bool {
        store.isVerticalScroll
    }

    private func setVerticalScroll(_ vertical: Bool) {
        store.setScrollDirection(vertical ? "vertical" : "horizontal")
    }

    /// Exact `styles/colorSchemes.ts` `textTertiary` (`#48646b` light / `#888888` dark).
    private func textTertiaryColor(for theme: MushafReadingThemeSpec) -> Color {
        theme.isDark ? Color(bayaanHex: "#888888") : Color(bayaanHex: "#48646b")
    }

    private var rewayahLabel: String {
        localizedRewayahShortLabel(store.rewayah)
    }

    private func localizedRewayahShortLabel(_ id: RewayahId) -> String {
        if isRTL {
            if let ar = availableTaxonomyEntries.first(where: { $0.bundledId == id })?.shortNameArabic, !ar.isEmpty {
                return ar
            }
            return store.localizedShortRewayahLabel(id)
        }
        return MushafMetadata.shortRewayahLabel(id)
    }

    private var isHafs: Bool {
        store.rewayah == .hafs
    }

    private var availableTaxonomyEntries: [RewayahTaxonomyEntryModel] {
        let bundled = store.rewayahTaxonomy.filter(\.hasTextData)
        if !bundled.isEmpty { return bundled }
        return RewayahId.allCases.map { rew in
            RewayahTaxonomyEntryModel(
                slug: rew.rawValue,
                bundledId: rew,
                qariId: "",
                hasTextData: true,
                hasDiffData: rew != .hafs,
                shortNameEn: MushafMetadata.shortRewayahLabel(rew),
                longNameEn: rew.displayNameEn,
                shortNameArabic: rew.displayNameArabic,
                longNameArabic: rew.displayNameArabic
            )
        }
    }

    private var unavailableTaxonomyEntries: [RewayahTaxonomyEntryModel] {
        store.rewayahTaxonomy.filter { !$0.hasTextData }
    }

    private var currentRewayahLongLabel: String {
        if let entry = availableTaxonomyEntries.first(where: { $0.bundledId == store.rewayah }) {
            return isRTL ? entry.longNameArabic : entry.longNameEn
        }
        return isRTL ? store.rewayah.displayNameArabic : store.rewayah.displayNameEn
    }

    private func localizedWeightLabel(_ weight: MushafTextWeight) -> String {
        switch weight {
        case .normal: return t("settings:mushafSettings.weights.normal.label", fallback: "Normal")
        case .medium: return t("settings:mushafSettings.weights.medium.label", fallback: "Medium")
        case .bold: return t("settings:mushafSettings.weights.bold.label", fallback: "Bold")
        }
    }

    private func localizedWeightSubtitle(_ weight: MushafTextWeight) -> String {
        switch weight {
        case .normal: return t("settings:mushafSettings.weights.normal.description", fallback: "Original mushaf weight")
        case .medium: return t("settings:mushafSettings.weights.medium.description", fallback: "Slightly more prominent")
        case .bold: return t("settings:mushafSettings.weights.bold.description", fallback: "Maximum prominence")
        }
    }

    private func localizedFontLabel(_ format: MushafRenderer) -> String {
        switch format {
        case .dkV1: return t("settings:mushafSettings.fonts.dkV1.label", fallback: format.displayNameEn)
        case .dkV2: return t("settings:mushafSettings.fonts.dkV2.label", fallback: format.displayNameEn)
        case .dkIndopak: return t("settings:mushafSettings.fonts.indopak.label", fallback: format.displayNameEn)
        case .qcfV2: return t("settings:mushafSettings.fonts.qcfV2.label", fallback: format.displayNameEn)
        }
    }

    private func localizedFontDescription(_ format: MushafRenderer) -> String {
        switch format {
        case .dkV1: return t("settings:mushafSettings.fonts.dkV1.description", fallback: format.descriptionEn)
        case .dkV2: return t("settings:mushafSettings.fonts.dkV2.description", fallback: format.descriptionEn)
        case .dkIndopak: return t("settings:mushafSettings.fonts.indopak.description", fallback: format.descriptionEn)
        case .qcfV2: return t("settings:mushafSettings.fonts.qcfV2.description", fallback: format.descriptionEn)
        }
    }

    /// Discrete 1..10 font size level matching `MushafSettingsContent.tsx:172-383`
    /// where default `fontScale == 1.0` maps directly to middle-of-scale `'5'` (`26pt`).
    private var fontSizeLevel: Int {
        let clamped = min(max(0.75, Double(store.fontScale)), 1.80)
        if clamped <= 1.0 {
            return max(1, min(5, Int((((clamped - 0.75) / 0.25) * 4.0).rounded()) + 1))
        }
        return max(5, min(10, Int((((clamped - 1.0) / 0.80) * 5.0).rounded()) + 5))
    }

    private func setFontSizeLevel(_ level: Int) {
        let clamped = max(1, min(10, level))
        let scale: Double
        if clamped <= 5 {
            scale = 0.75 + (Double(clamped - 1) / 4.0) * 0.25
        } else {
            scale = 1.0 + (Double(clamped - 5) / 5.0) * 0.80
        }
        store.setFontScale(Float(scale))
    }

    private var transliterationFontSizeLevel: Int {
        store.transliterationFontSizeLevel
    }

    private var translationFontSizeLevel: Int {
        store.translationFontSizeLevel
    }

    private func setTransliterationFontSizeLevel(_ level: Int) {
        store.setTransliterationFontSizeLevel(level)
    }

    private func setTranslationFontSizeLevel(_ level: Int) {
        store.setTranslationFontSizeLevel(level)
    }

    private static func actualFontSize(forDisplayLevel level: Int) -> CGFloat {
        MushafReaderStore.actualFontSize(forDisplayLevel: level)
    }

    private var readingThemeBinding: Binding<BayaanReadingThemeID> {
        Binding(
            get: { BayaanReadingThemeID(rawValue: store.readingThemeId.rawValue) ?? .default },
            set: { next in
                if let mapped = ReadingThemeId.fromId(next.rawValue) {
                    store.setReadingTheme(mapped)
                    onSyncThemeMode?(mapped.mappedThemeMode)
                    if let bayaanTheme = BayaanReadingTheme(rawValue: mapped.rawValue) {
                        onSyncReadingTheme?(bayaanTheme)
                    }
                }
            }
        )
    }

    public var body: some View {
        // Use canonical app chrome (`#f4f3ec` light / `#050b10` dark) so selecting Parchment,
        // Sage, Sepia, or OLED never washes Mushaf Settings in the reading-paper tint (`M8-02`).
        let theme = MushafReadingThemeSpec.spec(for: store.themeSpec.isDark ? .darkNavy : .cream)
        let titleText = t("settings:mushafSettings.title", fallback: "Mushaf Settings")
        let readingThemeTitle = t("settings:layout.readingTheme", fallback: "Reading Theme")
        let backLabel = t("common:actions.back", fallback: "Back")

        if isPushed {
            settingsScrollBody(theme: theme)
                .background(theme.background.ignoresSafeArea())
                .navigationTitle(titleText)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(titleText)
                            .font(BayaanFont.ui(size: 17, weight: .semibold, language: activeLanguage))
                            .foregroundStyle(theme.text)
                    }
                }
                #endif
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("mushaf_settings_sheet")
                .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        } else {
            BayaanActionSheetContainer(
                backgroundColor: theme.background,
                textColor: theme.text,
                showDragIndicator: showDragIndicator,
                showHairlineBorder: true,
                fixedHeightFraction: 0.82,
                dismissAccessibilityIdentifier: "mushaf_settings_done",
                onDismiss: { dismiss() }
            ) {
                VStack(spacing: 0) {
                    if showReadingTheme {
                        // Sub-panel header (`MushafLayoutPanel.tsx:74-90,133-161`)
                        HStack(spacing: 0) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    showReadingTheme = false
                                }
                            } label: {
                                HStack(spacing: BayaanScale.ms(4)) {
                                    BayaanExtendedIconView(
                                        isRTL ? .featherChevronRight : .featherChevronLeft,
                                        size: BayaanScale.ms(20),
                                        color: theme.text
                                    )
                                    Text(backLabel)
                                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: activeLanguage))
                                        .foregroundStyle(theme.text)
                                }
                                .frame(minWidth: BayaanScale.ms(60), alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(backLabel)
                            .accessibilityIdentifier("mushaf_settings_theme_back")

                            Spacer(minLength: 4)

                            Text(readingThemeTitle)
                                .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .bold, language: activeLanguage))
                                .foregroundStyle(theme.text)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            Color.clear
                                .frame(width: BayaanScale.ms(60), height: 1)
                        }
                        .padding(.horizontal, BayaanScale.ms(12))
                        .padding(.vertical, BayaanScale.ms(10))
                        .overlay(alignment: .bottom) {
                            Rectangle()
                                .fill(theme.text.opacity(0.06))
                                .frame(height: 1.0 / max(displayScale, 1.0))
                        }
                        .padding(.bottom, BayaanScale.ms(12))

                        ReadingThemeContentView(
                            selectedTheme: readingThemeBinding,
                            appearanceMode: appearanceModeBinding,
                            renderer: store.renderer,
                            rewayah: store.rewayah,
                            engine: store.engine,
                            language: activeLanguage
                        )
                    } else {
                        Text(titleText)
                            .font(BayaanFont.ui(size: BayaanScale.ms(20), weight: .bold, language: activeLanguage))
                            .foregroundStyle(theme.text)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, BayaanScale.ms(8))
                            .padding(.bottom, BayaanScale.ms(12))

                        settingsScrollBody(theme: theme)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("mushaf_settings_sheet")
            .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        }
    }

    @ViewBuilder
    private func settingsScrollBody(theme: MushafReadingThemeSpec) -> some View {
        let allahEnabledBinding = Binding<Bool>(
            get: { store.allahNameHighlightEnabled },
            set: { store.setAllahNameHighlight(enabled: $0) }
        )
        let rewayahDiffsBinding = Binding<Bool>(
            get: { store.showRewayahDiffs },
            set: { store.setShowRewayahDiffs($0) }
        )
        let transliterationBinding = Binding<Bool>(
            get: { isHafs && store.showTransliterationInVerseMode },
            set: { next in
                guard isHafs else { return }
                store.showTransliterationInVerseMode = next
            }
        )
        let readingThemeTitle = t("settings:layout.readingTheme", fallback: "Reading Theme")
        let madani1421Label = t("settings:mushafSettings.fonts.dkV2.label", fallback: "Madani 1421")

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                // 0. Rewayah Startup Fallback Banner
                if let failedRewayah = store.rewayahFallbackFrom {
                    rewayahFallbackBanner(failedRewayah: failedRewayah, theme: theme)
                        .padding(.bottom, BayaanScale.vs(14))
                }

                // 1. VIEW TYPE (`MushafSettingsContent.tsx:907-958`) — strictly 2 single-line rows
                sectionHeader(t("settings:mushafSettings.viewTypeHeader", fallback: "View Type"), theme: theme, isFirst: true)
                BayaanSheetGroupedCard(textColor: theme.text) {
                    singleLineIconRow(
                        icon: .mushafPagePill,
                        title: t("settings:mushafSettings.viewMushaf", fallback: "Mushaf"),
                        selected: store.readingMode != .verseByVerse,
                        theme: theme,
                        identifier: "settings_view_classic"
                    ) {
                        store.setReadingMode(.classicPage)
                    }
                    BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                    singleLineIconRow(
                        icon: .listViewPill,
                        title: t("settings:mushafSettings.viewList", fallback: "List"),
                        selected: store.readingMode == .verseByVerse,
                        theme: theme,
                        identifier: "settings_view_list"
                    ) {
                        store.setReadingMode(.verseByVerse)
                    }
                }

                // 2. SCROLL DIRECTION (`MushafSettingsContent.tsx:960-1011`)
                sectionHeader(t("settings:mushafSettings.scrollDirectionHeader", fallback: "Scroll Direction"), theme: theme)
                BayaanSheetGroupedCard(textColor: theme.text) {
                    singleLineIconRow(
                        icon: .horizontalScrollPill,
                        title: t("settings:mushafSettings.horizontal", fallback: "Horizontal"),
                        selected: !isVerticalScroll,
                        theme: theme,
                        identifier: "settings_scroll_horizontal"
                    ) {
                        setVerticalScroll(false)
                    }
                    BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                    singleLineIconRow(
                        icon: .verticalScrollPill,
                        title: t("settings:mushafSettings.vertical", fallback: "Vertical"),
                        selected: isVerticalScroll,
                        theme: theme,
                        identifier: "settings_scroll_vertical"
                    ) {
                        setVerticalScroll(true)
                    }
                }

                // 3. PAGE DESIGN (`MushafSettingsContent.tsx:1014-1069`) — Fullscreen FIRST, Book SECOND
                if store.readingMode != .verseByVerse && !isVerticalScroll {
                    sectionHeader(t("settings:mushafSettings.pageDesignHeader", fallback: "Page Design"), theme: theme)
                    BayaanSheetGroupedCard(textColor: theme.text) {
                        singleLineIconRow(
                            icon: .fullscreenPill,
                            title: t("settings:mushafSettings.fullscreen", fallback: "Fullscreen"),
                            selected: store.pageDesign == .fullscreen,
                            theme: theme,
                            identifier: "settings_page_design_fullscreen"
                        ) {
                            store.pageDesign = .fullscreen
                        }
                        BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                        singleLineIconRow(
                            icon: .bookLayoutPill,
                            title: t("settings:mushafSettings.book", fallback: "Book"),
                            selected: store.pageDesign == .book,
                            theme: theme,
                            identifier: "settings_page_design_book"
                        ) {
                            store.pageDesign = .book
                        }
                    }
                }

                // 4. READING THEME (`MushafSettingsContent.tsx:1073-1098`) — single drill-in row to ReadingThemeContentView
                sectionHeader(t("settings:mushafSettings.readingThemeHeader", fallback: "Reading Theme"), theme: theme)
                BayaanSheetGroupedCard(textColor: theme.text) {
                    if isPushed {
                        if let onOpenReadingTheme {
                            Button(action: onOpenReadingTheme) {
                                readingThemeRowLabel(theme: theme)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("mushaf_settings_reading_theme_row")
                        } else {
                            NavigationLink {
                                ReadingThemeContentView(
                                    selectedTheme: readingThemeBinding,
                                    appearanceMode: appearanceModeBinding,
                                    renderer: store.renderer,
                                    rewayah: store.rewayah,
                                    engine: store.engine,
                                    language: activeLanguage
                                )
                                .navigationTitle(readingThemeTitle)
                                #if os(iOS)
                                .navigationBarTitleDisplayMode(.inline)
                                .toolbar {
                                    ToolbarItem(placement: .principal) {
                                        Text(readingThemeTitle)
                                            .font(BayaanFont.ui(size: 17, weight: .semibold, language: activeLanguage))
                                            .foregroundStyle(theme.text)
                                    }
                                }
                                #endif
                            } label: {
                                readingThemeRowLabel(theme: theme)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("mushaf_settings_reading_theme_row")
                        }
                    } else {
                        Button {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                showReadingTheme = true
                            }
                        } label: {
                            readingThemeRowLabel(theme: theme)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("mushaf_settings_reading_theme_row")
                    }
                }

                // 5. WORD BY WORD (`MushafSettingsContent.tsx:1100-1159`)
                sectionHeader(t("settings:mushafSettings.wordByWordHeader", fallback: "Word by Word"), theme: theme)
                BayaanSheetGroupedCard(textColor: theme.text) {
                    if store.readingMode == .verseByVerse {
                        HStack {
                            Text(t("settings:mushafSettings.wordByWord", fallback: "Word by Word"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: activeLanguage))
                                .foregroundStyle(theme.text.opacity(0.85))
                            Spacer()
                            Toggle(t("settings:mushafSettings.wordByWord", fallback: "Word by Word"), isOn: Binding(
                                get: { store.wbwInlineEnabled },
                                set: { store.setWbwInlineEnabled($0) }
                            ))
                            .labelsHidden()
                            .tint(theme.text.opacity(0.65))
                            .scaleEffect(0.80)
                        }
                        .padding(.horizontal, BayaanScale.ms(14))
                        .padding(.vertical, BayaanScale.vs(8))
                        BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                    }

                    singleLineCheckRow(
                        title: t("settings:mushafSettings.englishMeanings", fallback: "English Meanings"),
                        selected: store.wbwShowTranslation,
                        disabled: false,
                        theme: theme,
                        identifier: "settings_wbw_meanings"
                    ) {
                        store.wbwShowTranslation.toggle()
                    }
                    BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                    singleLineCheckRow(
                        title: t("settings:mushafSettings.transliteration", fallback: "Transliteration"),
                        selected: isHafs && store.wbwShowTransliteration,
                        disabled: !isHafs,
                        theme: theme,
                        identifier: "settings_wbw_transliteration"
                    ) {
                        guard isHafs else { return }
                        store.wbwShowTransliteration.toggle()
                    }
                }

                // 6. FONT SIZE, TRANSLITERATION & TRANSLATION (`MushafSettingsContent.tsx:1161-1241`)
                //    Shown when pushed from Settings (`context !== 'mushaf'`) OR in List view mode (`viewMode === 'list'`).
                if isPushed || store.readingMode == .verseByVerse {
                    BayaanSheetGroupedCard(textColor: theme.text) {
                        VStack(spacing: 0) {
                            fontSizeStepperRow(
                                label: t("settings:mushafSettings.arabicFontSize", fallback: "Arabic Font Size"),
                                level: fontSizeLevel,
                                theme: theme,
                                onDecrement: { setFontSizeLevel(fontSizeLevel - 1) },
                                onIncrement: { setFontSizeLevel(fontSizeLevel + 1) }
                            )

                            let sampleTajweed = store.rustSampleTajweedSpans(
                                text: settingsSampleVerse,
                                verseKey: VerseKey(surah: 1, ayah: 1),
                                darkMode: theme.isDark
                            )
                            let sampleAllah = store.rustSampleAllahSpans(darkMode: theme.isDark)
                            let preview = TajweedSpanRenderer.attributedString(
                                text: settingsSampleVerse,
                                tajweedSpans: sampleTajweed,
                                allahNameSpans: sampleAllah,
                                defaultColor: theme.text,
                                isDarkMode: theme.isDark,
                                tajweedEnabled: store.effectiveTajweedEnabled,
                                highlightDivineNames: store.allahNameHighlightEnabled,
                                divineNameColor: store.allahNamePalette.color(isDark: theme.isDark)
                            )
                            // `.leading` inside `.rightToLeft` pins the Arabic Basmalah flush to the
                            // physical RIGHT edge in both LTR and RTL app modes (`M8-05`).
                            Text(preview)
                                .font(
                                    MushafFontLoader.shared.digitalKhattReadingFont(
                                        for: store.renderer,
                                        rewayah: store.rewayah,
                                        size: BayaanScale.ms(Self.actualFontSize(forDisplayLevel: fontSizeLevel))
                                    )
                                )
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, BayaanScale.vs(10))
                                .padding(.horizontal, BayaanScale.ms(8))
                                .padding(.top, BayaanScale.vs(5))
                                .opacity(0.80)
                                .environment(\.layoutDirection, .rightToLeft)
                        }
                        .padding(.horizontal, BayaanScale.ms(14))
                    }
                    .padding(.top, BayaanScale.vs(16))

                    BayaanSheetGroupedCard(textColor: theme.text) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack {
                                Text(t("settings:mushafSettings.transliteration", fallback: "Transliteration"))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: activeLanguage))
                                    .foregroundStyle(theme.text.opacity(isHafs ? 0.85 : 0.35))
                                Spacer()
                                Toggle(t("settings:mushafSettings.transliteration", fallback: "Transliteration"), isOn: transliterationBinding)
                                    .labelsHidden()
                                    .tint(theme.text.opacity(0.65))
                                    .scaleEffect(0.80)
                                    .disabled(!isHafs)
                                    .opacity(isHafs ? 1.0 : 0.45)
                                    .accessibilityIdentifier("settings_show_transliteration_toggle")
                            }
                            .padding(.vertical, BayaanScale.vs(8))

                            if isHafs && store.showTransliterationInVerseMode {
                                BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                                fontSizeStepperRow(
                                    label: t("settings:mushafSettings.fontSize", fallback: "Font Size"),
                                    level: transliterationFontSizeLevel,
                                    theme: theme,
                                    onDecrement: { setTransliterationFontSizeLevel(transliterationFontSizeLevel - 1) },
                                    onIncrement: { setTransliterationFontSizeLevel(transliterationFontSizeLevel + 1) }
                                )
                                Text("Bismi Allahi alrrahmani alrraheemi")
                                    .font(BayaanFont.ui(size: BayaanScale.ms(Self.actualFontSize(forDisplayLevel: transliterationFontSizeLevel)), weight: .regular, language: .en))
                                    .foregroundStyle(theme.text)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, BayaanScale.vs(10))
                                    .padding(.horizontal, BayaanScale.ms(8))
                                    .padding(.top, BayaanScale.vs(5))
                                    .opacity(0.80)
                                    .environment(\.layoutDirection, .leftToRight)
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(14))
                    }
                    .padding(.top, BayaanScale.vs(16))

                    BayaanSheetGroupedCard(textColor: theme.text) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack {
                                Text(t("settings:mushafSettings.translation", fallback: "Translation"))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: activeLanguage))
                                    .foregroundStyle(theme.text.opacity(0.85))
                                Spacer()
                                Toggle(t("settings:mushafSettings.translation", fallback: "Translation"), isOn: $store.showTranslationsInVerseMode)
                                    .labelsHidden()
                                    .tint(theme.text.opacity(0.65))
                                    .scaleEffect(0.80)
                                    .accessibilityIdentifier("settings_show_translation_toggle")
                            }
                            .padding(.vertical, BayaanScale.vs(8))

                            Text(translationSourceHelperText)
                                .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: activeLanguage))
                                .foregroundStyle(textTertiaryColor(for: theme))
                                .padding(.top, BayaanScale.vs(4))
                                .padding(.bottom, BayaanScale.vs(8))
                                .padding(.horizontal, BayaanScale.ms(16))

                            if store.showTranslationsInVerseMode {
                                BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                                fontSizeStepperRow(
                                    label: t("settings:mushafSettings.fontSize", fallback: "Font Size"),
                                    level: translationFontSizeLevel,
                                    theme: theme,
                                    onDecrement: { setTranslationFontSizeLevel(translationFontSizeLevel - 1) },
                                    onIncrement: { setTranslationFontSizeLevel(translationFontSizeLevel + 1) }
                                )
                                let previewSize = BayaanScale.ms(Self.actualFontSize(forDisplayLevel: translationFontSizeLevel))
                                let previewRaw = translationPreviewRawText
                                let previewIsRTL = Self.isRTLText(previewRaw)
                                Text(
                                    formattedTranslationPreview(
                                        rawText: previewRaw,
                                        fontSize: previewSize,
                                        textColor: theme.text,
                                        previewLanguage: previewIsRTL ? .ar : .en
                                    )
                                )
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, BayaanScale.vs(10))
                                .padding(.horizontal, BayaanScale.ms(8))
                                .padding(.top, BayaanScale.vs(5))
                                .opacity(0.80)
                                .environment(\.layoutDirection, previewIsRTL ? .rightToLeft : .leftToRight)
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(14))
                    }
                    .padding(.top, BayaanScale.vs(16))
                }

                // 7. TEXT THICKNESS (`MushafSettingsContent.tsx:500-555,1243-1252`)
                sectionHeader(t("settings:mushafSettings.textThicknessHeader", fallback: "Text Thickness"), theme: theme)
                BayaanSheetGroupedCard(textColor: theme.text) {
                    ForEach(Array(MushafTextWeight.allCases.enumerated()), id: \.element.id) { idx, weight in
                        if idx > 0 { BayaanSheetCardDivider(textColor: theme.text, hairline: true) }
                        let selected = store.arabicTextWeight == weight
                        Button {
                            store.arabicTextWeight = weight
                        } label: {
                            HStack(spacing: BayaanScale.ms(12)) {
                                monochromeRadio(selected: selected, disabled: false, theme: theme)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(localizedWeightLabel(weight))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: activeLanguage))
                                        .foregroundStyle(selected ? theme.text : theme.text.opacity(0.85))
                                    Text(localizedWeightSubtitle(weight))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: activeLanguage))
                                        .foregroundStyle(textTertiaryColor(for: theme))
                                }
                                Spacer()
                            }
                            .padding(.horizontal, BayaanScale.ms(14))
                            .padding(.vertical, BayaanScale.vs(12))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                        .accessibilityIdentifier("settings_text_weight_\(weight.rawValue)")
                    }
                }

                // 8. DIVINE NAMES & THEMATIC HIGHLIGHTING (`MushafSettingsContent.tsx:1254-1299`)
                sectionHeader(t("settings:mushafSettings.divineNamesHeader", fallback: "Divine Names"), theme: theme)
                BayaanSheetGroupedCard(textColor: theme.text) {
                    VStack(alignment: .leading, spacing: BayaanScale.vs(6)) {
                        HStack {
                            Text(t("settings:mushafSettings.highlightAllah", fallback: "Highlight Allah / Rabb"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: activeLanguage))
                                .foregroundStyle(theme.text.opacity(0.85))
                            Spacer()
                            Toggle(t("settings:mushafSettings.highlightAllah", fallback: "Highlight Allah / Rabb"), isOn: allahEnabledBinding)
                                .labelsHidden()
                                .tint(theme.text.opacity(0.65))
                                .scaleEffect(0.80)
                                .accessibilityIdentifier("settings_allah_highlight_toggle")
                        }

                        Text(
                            t(
                                "settings:mushafSettings.highlightAllahHelper",
                                fallback: "Highlights Allah's name and divine title forms like Rabb in the mushaf."
                            )
                        )
                        .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: activeLanguage))
                        .foregroundStyle(textTertiaryColor(for: theme))

                        if store.allahNameHighlightEnabled {
                            BayaanSheetCardDivider(textColor: theme.text, horizontalInset: 0, hairline: true)
                                .padding(.vertical, BayaanScale.vs(4))

                            HStack(spacing: BayaanScale.ms(10)) {
                                ForEach(AllahNameHighlightPalette.allCases) { option in
                                    let active = store.allahNamePalette == option
                                    Button {
                                        store.setAllahNameHighlight(enabled: true, palette: option)
                                    } label: {
                                        Circle()
                                            .fill(option.color(isDark: theme.isDark))
                                            .frame(width: BayaanScale.ms(28), height: BayaanScale.ms(28))
                                            .overlay {
                                                if active {
                                                    BayaanExtendedIconView(
                                                        .featherCheck,
                                                        size: BayaanScale.ms(16),
                                                        color: Color(bayaanHex: "#111111")
                                                            .opacity(theme.isDark ? 0.90 : 0.75)
                                                    )
                                                }
                                            }
                                            .overlay(
                                                Circle().strokeBorder(
                                                    active
                                                        ? theme.text.opacity(theme.isDark ? 0.90 : 0.75)
                                                        : theme.text.opacity(0.12),
                                                    lineWidth: 1.5
                                                )
                                            )
                                            .scaleEffect(active ? 1.04 : 1.0)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(localizedAllahPaletteName(option))
                                    .accessibilityAddTraits(active ? [.isSelected] : [])
                                    .accessibilityIdentifier("settings_allah_color_\(option.rawValue)")
                                }
                                Spacer()
                            }
                            .padding(.top, BayaanScale.vs(2))
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(14))
                    .padding(.vertical, BayaanScale.vs(10))
                }

                // Separate Thematic Highlighting card (`MushafSettingsContent.tsx:1285-1299`)
                BayaanSheetGroupedCard(textColor: theme.text) {
                    VStack(alignment: .leading, spacing: BayaanScale.vs(4)) {
                        HStack {
                            Text(t("settings:mushafSettings.thematicHighlighting", fallback: "Thematic Highlighting"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: activeLanguage))
                                .foregroundStyle(theme.text.opacity(0.85))
                            Spacer()
                            Toggle(t("settings:mushafSettings.thematicHighlighting", fallback: "Thematic Highlighting"), isOn: Binding(
                                get: { store.showThemes },
                                set: { store.setShowThemes($0) }
                            ))
                            .labelsHidden()
                            .tint(theme.text.opacity(0.65))
                            .scaleEffect(0.80)
                            .accessibilityIdentifier("settings_show_themes_toggle")
                        }
                        Text(
                            t(
                                "settings:mushafSettings.thematicHelper",
                                fallback: "Alternating highlights by thematic passage"
                            )
                        )
                        .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: activeLanguage))
                        .foregroundStyle(textTertiaryColor(for: theme))
                    }
                    .padding(.horizontal, BayaanScale.ms(14))
                    .padding(.vertical, BayaanScale.vs(10))
                }
                .padding(.top, BayaanScale.vs(16))

                // 9. RECITATION (`MushafSettingsContent.tsx:617-697,1326-1360`, iOS Hafs-only)
                if store.isRecitationAvailable {
                    sectionHeader(t("settings:mushafSettings.recitationHeader", fallback: "Recitation"), theme: theme)
                    BayaanSheetGroupedCard(textColor: theme.text) {
                        VStack(alignment: .leading, spacing: BayaanScale.vs(6)) {
                            HStack {
                                Text(t("settings:mushafSettings.recitation.checkLabel", fallback: "Check my recitation"))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: activeLanguage))
                                    .foregroundStyle(theme.text.opacity(0.85))
                                Spacer()
                                Toggle(t("settings:mushafSettings.recitation.checkLabel", fallback: "Check my recitation"), isOn: $store.recitationCheckMistakes)
                                    .labelsHidden()
                                    .tint(theme.text.opacity(0.65))
                                    .scaleEffect(0.80)
                                    .accessibilityIdentifier("settings_recitation_check_mistakes")
                            }

                            Text(
                                t(
                                    "settings:mushafSettings.recitation.checkHelper",
                                    fallback: "Marks a word in red when you may have missed it or said a different word. Tajweed and harakat are not checked."
                                )
                            )
                            .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: activeLanguage))
                            .foregroundStyle(textTertiaryColor(for: theme))

                            if store.recitationCheckMistakes {
                                HStack {
                                    Text(t("settings:mushafSettings.recitation.hapticsLabel", fallback: "Vibrate on mistakes"))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: activeLanguage))
                                        .foregroundStyle(theme.text.opacity(0.85))
                                    Spacer()
                                    Toggle(t("settings:mushafSettings.recitation.hapticsLabel", fallback: "Vibrate on mistakes"), isOn: $store.recitationMistakeHaptics)
                                        .labelsHidden()
                                        .tint(theme.text.opacity(0.65))
                                        .scaleEffect(0.80)
                                        .accessibilityIdentifier("settings_recitation_mistake_haptics")
                                }
                                .padding(.top, BayaanScale.vs(4))
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(14))
                        .padding(.vertical, BayaanScale.vs(10))
                    }

                    // Separate Recognition model + Recitation history card (`MushafSettingsContent.tsx:618-696`)
                    BayaanSheetGroupedCard(textColor: theme.text) {
                        VStack(alignment: .leading, spacing: BayaanScale.vs(6)) {
                            recognitionModelRow(theme: theme)

                            Text(
                                t(
                                    "settings:mushafSettings.recitation.modelHelper",
                                    fallback: "Used by the mic in the mushaf bar to follow your recitation. Runs on your device; audio never leaves your phone. Hafs only."
                                )
                            )
                            .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: activeLanguage))
                            .foregroundStyle(textTertiaryColor(for: theme))

                            BayaanSheetCardDivider(textColor: theme.text, horizontalInset: 0, hairline: true)
                                .padding(.vertical, BayaanScale.vs(4))

                            HStack {
                                Text(t("settings:mushafSettings.recitation.historyLabel", fallback: "Recitation history"))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: activeLanguage))
                                    .foregroundStyle(theme.text.opacity(0.85))
                                Spacer()
                                Button {
                                    showClearHistoryAlert = true
                                } label: {
                                    Text(t("common:actions.clear", fallback: "Clear"))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: activeLanguage))
                                        .foregroundStyle(theme.textSecondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("settings_recitation_clear_history")
                            }

                            Text(
                                t(
                                    "settings:mushafSettings.recitation.historyHelper",
                                    fallback: "Which ayat you recited, kept on this phone only. Audio is never saved."
                                )
                            )
                            .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: activeLanguage))
                            .foregroundStyle(textTertiaryColor(for: theme))
                        }
                        .padding(.horizontal, BayaanScale.ms(14))
                        .padding(.vertical, BayaanScale.vs(10))
                    }
                    .padding(.top, BayaanScale.vs(16))
                }

                // 10. FONT (`MushafSettingsContent.tsx:1363-1434`) — Tajweed card + 4-font radio card
                sectionHeader(t("settings:mushafSettings.fontHeader", fallback: "Font"), theme: theme)
                BayaanSheetGroupedCard(textColor: theme.text) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t("settings:mushafSettings.tajweedColoring", fallback: "Tajweed Coloring"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: activeLanguage))
                                .foregroundStyle(isHafs ? theme.text : theme.textSecondary.opacity(0.55))
                            Text(
                                isHafs
                                    ? t("settings:mushafSettings.tajweedDescription", fallback: "Highlight rules with colors")
                                    : t(
                                        "settings:mushafSettings.hafsOnlyTajweed",
                                        params: [TranslationParam(key: "rewayah", value: rewayahLabel)],
                                        fallback: "Hafs only. Not shown for \(rewayahLabel)."
                                    )
                            )
                            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: activeLanguage))
                            .foregroundStyle(textTertiaryColor(for: theme))
                        }
                        Spacer()
                        tajweedRainbowPill(theme: theme)
                    }
                    .padding(.horizontal, BayaanScale.ms(14))
                    .padding(.vertical, BayaanScale.vs(10))
                }

                BayaanSheetGroupedCard(textColor: theme.text) {
                    ForEach(Array(MushafRenderer.allCases.enumerated()), id: \.element.id) { idx, format in
                        if idx > 0 { BayaanSheetCardDivider(textColor: theme.text, hairline: true) }
                        let isSelected = store.renderer == format
                        let isDisabled = format.isHafsOnly && !isHafs
                        let descriptionText: String = {
                            if isDisabled {
                                return t(
                                    "settings:mushafSettings.hafsOnlyFont",
                                    params: [TranslationParam(key: "rewayah", value: rewayahLabel)],
                                    fallback: "Hafs only. This font lacks marks used by \(rewayahLabel)."
                                )
                            }
                            if format == .qcfV2 && !isHafs {
                                return t(
                                    "settings:mushafSettings.qcfOtherRewayat",
                                    params: [TranslationParam(key: "font", value: madani1421Label)],
                                    fallback: "Mushaf 1440's printed glyphs are Hafs. Other rewayat are shown in \(madani1421Label)."
                                )
                            }
                            return localizedFontDescription(format)
                        }()

                        Button {
                            _ = store.setRenderer(format)
                            refreshQcfStatsIfNeeded()
                        } label: {
                            HStack(spacing: BayaanScale.ms(12)) {
                                monochromeRadio(selected: isSelected, disabled: isDisabled, theme: theme)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(localizedFontLabel(format))
                                        .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: activeLanguage))
                                        .foregroundStyle(
                                            isDisabled
                                                ? theme.text.opacity(0.60)
                                                : (isSelected ? theme.text : theme.text.opacity(0.85))
                                        )
                                    Text(descriptionText)
                                        .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: activeLanguage))
                                        .foregroundStyle(textTertiaryColor(for: theme))
                                }

                                Spacer()
                            }
                            .padding(.horizontal, BayaanScale.ms(14))
                            .padding(.vertical, BayaanScale.vs(12))
                            .opacity(isDisabled ? 0.45 : 1.0)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isDisabled)
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                        .accessibilityIdentifier("settings_format_\(format.rawValue)")
                    }
                }
                .padding(.top, BayaanScale.vs(16))

                if store.renderer == .qcfV2 {
                    qcfCacheManagementCard(theme: theme)
                        .padding(.top, BayaanScale.vs(8))
                }

                // 11. REWAYAH (`MushafSettingsContent.tsx:1439-1472`)
                sectionHeader(t("settings:mushafSettings.rewayahHeader", fallback: "Rewayah"), theme: theme)
                if !isHafs {
                    rewayahDiffsCard(binding: rewayahDiffsBinding, theme: theme)
                        .padding(.bottom, BayaanScale.vs(8))
                }
                if store.renderer == .dkIndopak {
                    helperFootnote(
                        t(
                            "settings:mushafSettings.indopakHafsOnly",
                            params: [TranslationParam(key: "font", value: madani1421Label)],
                            fallback: "IndoPak shows Hafs only. Choosing another rewayah switches the font to \(madani1421Label)."
                        ),
                        theme: theme
                    )
                    .padding(.bottom, BayaanScale.vs(8))
                } else if store.renderer == .qcfV2 {
                    helperFootnote(
                        t(
                            "settings:mushafSettings.qcfOtherRewayat",
                            params: [TranslationParam(key: "font", value: madani1421Label)],
                            fallback: "Mushaf 1440's printed glyphs are Hafs. Other rewayat are shown in \(madani1421Label)."
                        ),
                        theme: theme
                    )
                    .padding(.bottom, BayaanScale.vs(8))
                }
                rewayahAccordionCard(theme: theme)
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.top, isPushed ? BayaanScale.ms(16) : 0)
            .padding(.bottom, BayaanScale.vs(40))
        }
        .accessibilityIdentifier("mushaf_settings_scroll")
        .alert(
            t("settings:mushafSettings.recitation.historyConfirmTitle", fallback: "Clear recitation history?"),
            isPresented: $showClearHistoryAlert
        ) {
            Button(t("common:actions.cancel", fallback: "Cancel"), role: .cancel) {}
            Button(t("common:actions.clear", fallback: "Clear"), role: .destructive) {
                activeRecitationController?.clearRecitationHistory()
            }
        } message: {
            Text(
                t(
                    "settings:mushafSettings.recitation.historyConfirmMessage",
                    fallback: "Deletes the ayat, peeks and pauses saved from your recitations on this phone."
                )
            )
        }
        .onAppear {
            store.syncPersistedSettingsFromEngine()
            refreshQcfStatsIfNeeded()
        }
    }

    // MARK: - Sub-Components

    private func readingThemeRowLabel(theme: MushafReadingThemeSpec) -> some View {
        let labelText = activeAppearanceMode == .system
            ? t("settings:mushafSettings.system", fallback: "System")
            : localizedThemeName(for: store.readingThemeId)
        return HStack {
            Text(labelText)
                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: activeLanguage))
                .foregroundStyle(theme.text.opacity(0.85))
            Spacer()
            BayaanExtendedIconView(
                isRTL ? .featherChevronLeft : .featherChevronRight,
                size: BayaanScale.ms(18),
                color: theme.text.opacity(0.20)
            )
        }
        .padding(.horizontal, BayaanScale.ms(14))
        .padding(.vertical, BayaanScale.vs(12))
        .contentShape(Rectangle())
    }

    private var recognitionModelRowState: RecitationModelRowState {
        let state = activeRecitationController?.modelManager.state
        return RecitationModelRowState(
            isDownloading: state?.isDownloading ?? false,
            fraction: state?.overallFraction ?? 0,
            isReady: state?.isV1BundleReady ?? false
        )
    }

    private func recognitionModelStatus(_ state: RecitationModelRowState) -> String {
        let size = HifzModelArtifact.v1TotalDownloadMB
        let sizeParam = [TranslationParam(key: "size", value: "\(size)")]
        switch state {
        case let .downloading(percent):
            return t(
                "settings:mushafSettings.recitation.modelDownloading",
                params: [TranslationParam(key: "percent", value: "\(percent)")],
                fallback: "Downloading \(percent)%"
            )
        case .downloaded:
            return t(
                "settings:mushafSettings.recitation.modelDownloaded",
                params: sizeParam,
                fallback: "Downloaded, \(size) MB"
            )
        case .notDownloaded:
            return t(
                "settings:mushafSettings.recitation.modelNotDownloaded",
                params: sizeParam,
                fallback: "Not downloaded, \(size) MB"
            )
        }
    }

    /// Only a model that is not on the phone opens the download sheet; a downloaded one is removed from here,
    /// after a confirmation (`RecitationModelControl`, `MushafSettingsContent.tsx`).
    private func recognitionModelRow(theme: MushafReadingThemeSpec) -> some View {
        let state = recognitionModelRowState
        return Group {
            if state == .notDownloaded {
                Button {
                    onOpenRecitationModels?()
                } label: {
                    recognitionModelRowContent(state, theme: theme)
                }
                .buttonStyle(.plain)
                .disabled(onOpenRecitationModels == nil)
            } else {
                recognitionModelRowContent(state, theme: theme)
                    .accessibilityElement(children: .contain)
            }
        }
        .accessibilityIdentifier("settings_recitation_model_row")
        .alert(
            t("settings:mushafSettings.recitation.removeTitle", fallback: "Remove recognition model?"),
            isPresented: $showRemoveModelAlert
        ) {
            Button(t("common:actions.cancel", fallback: "Cancel"), role: .cancel) {}
            Button(t("common:actions.remove", fallback: "Remove"), role: .destructive) {
                activeRecitationController?.deleteDownloadedModels()
            }
        } message: {
            Text(removeModelMessage)
        }
    }

    private var removeModelMessage: String {
        let size = HifzModelArtifact.v1TotalDownloadMB
        return t(
            "settings:mushafSettings.recitation.removeMessage",
            params: [TranslationParam(key: "size", value: "\(size)")],
            fallback: "Frees \(size) MB. It downloads again the next time you tap the mic."
        )
    }

    private func recognitionModelRowContent(
        _ state: RecitationModelRowState,
        theme: MushafReadingThemeSpec
    ) -> some View {
        HStack(spacing: BayaanScale.ms(8)) {
            Text(t("settings:mushafSettings.recitation.modelLabel", fallback: "Recognition model"))
                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: activeLanguage))
                .foregroundStyle(theme.text.opacity(0.85))
            Spacer()
            if case .downloading = state {
                ProgressView()
                    .controlSize(.small)
                    .tint(theme.text)
            }
            Text(recognitionModelStatus(state))
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: activeLanguage))
                .foregroundStyle(theme.textSecondary)
            recognitionModelAccessory(state, theme: theme)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func recognitionModelAccessory(
        _ state: RecitationModelRowState,
        theme: MushafReadingThemeSpec
    ) -> some View {
        if state == .downloaded {
            Button {
                showRemoveModelAlert = true
            } label: {
                BayaanExtendedIconView(
                    .featherMinusCircle,
                    size: BayaanScale.ms(18),
                    color: theme.text.opacity(0.60)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(t("settings:mushafSettings.recitation.removeModel", fallback: "Remove recognition model"))
            .accessibilityIdentifier("settings_recitation_model_remove")
        } else if state == .notDownloaded && onOpenRecitationModels != nil {
            BayaanExtendedIconView(
                isRTL ? .featherChevronLeft : .featherChevronRight,
                size: BayaanScale.ms(18),
                color: theme.text.opacity(0.60)
            )
        }
    }

    private nonisolated static func stepperIconCanvas(isPlus: Bool, color: Color) -> Canvas<EmptyView> {
        let renderer: @Sendable (inout GraphicsContext, CGSize) -> Void = { ctx, size in
            let s = min(size.width, size.height) / 24.0
            var p = Path()
            if isPlus {
                p.move(to: CGPoint(x: 12 * s, y: 5 * s))
                p.addLine(to: CGPoint(x: 12 * s, y: 19 * s))
            }
            p.move(to: CGPoint(x: 5 * s, y: 12 * s))
            p.addLine(to: CGPoint(x: 19 * s, y: 12 * s))
            ctx.stroke(
                p,
                with: .color(color),
                style: StrokeStyle(lineWidth: 2.0 * s, lineCap: .round, lineJoin: .round)
            )
        }
        return Canvas(renderer: renderer)
    }

    private func fontSizeStepperRow(
        label: String,
        level: Int,
        theme: MushafReadingThemeSpec,
        onDecrement: @escaping () -> Void,
        onIncrement: @escaping () -> Void
    ) -> some View {
        HStack {
            Text(label)
                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: activeLanguage))
                .foregroundStyle(theme.text.opacity(0.85))
            Spacer()
            HStack(spacing: BayaanScale.ms(8)) {
                Button(action: onDecrement) {
                    Self.stepperIconCanvas(
                        isPlus: false,
                        color: level <= 1 ? theme.textSecondary.opacity(0.30) : theme.text
                    )
                    .frame(width: BayaanScale.ms(16), height: BayaanScale.ms(16))
                    .frame(width: BayaanScale.ms(32), height: BayaanScale.ms(32))
                    .background(theme.text.opacity(0.04), in: Circle())
                    .overlay(Circle().strokeBorder(theme.text.opacity(0.06), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .opacity(level <= 1 ? 0.40 : 1.0)
                .disabled(level <= 1)

                Text(localizedDigits(level))
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: activeLanguage))
                    .foregroundStyle(theme.text)
                    .frame(minWidth: BayaanScale.ms(24))

                Button(action: onIncrement) {
                    Self.stepperIconCanvas(
                        isPlus: true,
                        color: level >= 10 ? theme.textSecondary.opacity(0.30) : theme.text
                    )
                    .frame(width: BayaanScale.ms(16), height: BayaanScale.ms(16))
                    .frame(width: BayaanScale.ms(32), height: BayaanScale.ms(32))
                    .background(theme.text.opacity(0.04), in: Circle())
                    .overlay(Circle().strokeBorder(theme.text.opacity(0.06), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .opacity(level >= 10 ? 0.40 : 1.0)
                .disabled(level >= 10)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(localizedDigits(level))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    if level < 10 { onIncrement() }
                case .decrement:
                    if level > 1 { onDecrement() }
                @unknown default:
                    break
                }
            }
        }
        .padding(.vertical, BayaanScale.vs(8))
    }

    private func singleLineIconRow(
        icon: BayaanExtendedIcon,
        title: String,
        selected: Bool,
        theme: MushafReadingThemeSpec,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: BayaanScale.ms(12)) {
                BayaanExtendedIconView(
                    icon,
                    size: BayaanScale.ms(20),
                    color: theme.text.opacity(0.70)
                )
                Text(title)
                    .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: activeLanguage))
                    .foregroundStyle(theme.text.opacity(0.85))
                Spacer()
                if selected {
                    BayaanExtendedIconView(
                        .featherCheck,
                        size: BayaanScale.ms(18),
                        color: theme.text.opacity(0.70)
                    )
                }
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.vs(12) - 0.08)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier(identifier)
    }

    private func singleLineCheckRow(
        title: String,
        selected: Bool,
        disabled: Bool,
        theme: MushafReadingThemeSpec,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: activeLanguage))
                    .foregroundStyle(theme.text.opacity(disabled ? 0.35 : 0.85))
                Spacer()
                if selected {
                    BayaanExtendedIconView(
                        .featherCheck,
                        size: BayaanScale.ms(18),
                        color: theme.text.opacity(0.70)
                    )
                }
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.vs(12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier(identifier)
    }

    private func monochromeRadio(selected: Bool, disabled: Bool, theme: MushafReadingThemeSpec) -> some View {
        ZStack {
            Circle()
                .stroke(
                    selected ? theme.text : theme.text.opacity(disabled ? 0.18 : 0.20),
                    lineWidth: 1.5
                )
                .frame(width: BayaanScale.ms(20), height: BayaanScale.ms(20))
            if selected {
                Circle()
                    .fill(theme.text)
                    .frame(width: BayaanScale.ms(10), height: BayaanScale.ms(10))
            }
        }
    }

    private func rewayahFallbackBanner(failedRewayah: RewayahId, theme: MushafReadingThemeSpec) -> some View {
        let failedName = localizedRewayahShortLabel(failedRewayah)
        let params = [TranslationParam(key: "rewayah", value: failedName)]
        return BayaanSheetGroupedCard(textColor: theme.text) {
            VStack(alignment: .leading, spacing: 8) {
                Text(
                    t(
                        "settings:mushafSettings.fallback.title",
                        params: params,
                        fallback: "Couldn't load \(failedName)"
                    )
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: activeLanguage))
                .foregroundStyle(theme.text)
                Text(
                    t(
                        "settings:mushafSettings.fallback.body",
                        params: params,
                        fallback: "Hafs is shown instead. \(failedName) stays your rewayah and is tried again the next time the app opens."
                    )
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: activeLanguage))
                .foregroundStyle(theme.textSecondary.opacity(0.80))
                HStack(spacing: 10) {
                    Button(t("settings:mushafSettings.fallback.retry", fallback: "Try again")) {
                        store.clearRewayahFallback()
                        store.setRewayah(failedRewayah)
                    }
                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: activeLanguage))
                    .foregroundStyle(theme.background)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(theme.text, in: RoundedRectangle(cornerRadius: 8))

                    Button(t("settings:mushafSettings.fallback.keep", fallback: "Keep Hafs")) {
                        store.clearRewayahFallback()
                    }
                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: activeLanguage))
                    .foregroundStyle(theme.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(theme.text.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
            .padding(BayaanScale.ms(14))
        }
    }

    private func qcfCacheManagementCard(theme: MushafReadingThemeSpec) -> some View {
        BayaanSheetGroupedCard(textColor: theme.text) {
            VStack(alignment: .leading, spacing: 10) {
                Text(t("settings:mushafSettings.fonts.qcfV2.label", fallback: "Mushaf 1440"))
                    .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: activeLanguage))
                    .foregroundStyle(theme.text)
                if let stats = qcfStats {
                    let mb = Double(stats.diskBytes) / (1024.0 * 1024.0)
                    let mbText = store.engine.formatDecimal(language: activeLanguage, value: mb, decimals: 1)
                    let pagesText = store.engine.localizeDigits(
                        language: activeLanguage,
                        text: "\(stats.downloadedPagesOnDisk) / 604"
                    )
                    let lruText = store.engine.localizeDigits(
                        language: activeLanguage,
                        text: "\(stats.loadedTypefaces)/\(stats.capacity)"
                    )
                    let mbFormatted = t(
                        "content:units.mb",
                        params: [TranslationParam(key: "value", value: mbText)],
                        fallbackEn: "\(mbText) MB",
                        fallbackAr: "\(mbText) ميغابايت"
                    )
                    Text("\(pagesText) (\(mbFormatted)) · \(lruText)")
                        .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: activeLanguage))
                        .foregroundStyle(theme.textSecondary.opacity(0.75))
                } else {
                    Text(t("settings:mushafSettings.fonts.qcfV2.description", fallback: "The 1441H Madinah print, glyph for glyph"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: activeLanguage))
                        .foregroundStyle(theme.textSecondary.opacity(0.75))
                }

                HStack(spacing: 8) {
                    Button {
                        QCFV4FontCache.shared.clearMemoryCache()
                        QCFPreparedLayoutCache.shared.clear()
                        qcfActionMessage = t("settings:storage.clearCacheSuccess", fallback: "Cache has been cleared.")
                        refreshQcfStatsIfNeeded()
                    } label: {
                        Text(t("settings:storage.clearCacheTitle", fallback: "Clear cache"))
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: activeLanguage))
                            .foregroundStyle(theme.text)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(theme.text.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)

                    Button {
                        let docs = QCFV4FontCache.defaultDocumentsDirectory().path
                        let report = store.dataSource?.qcfSweepLegacyFonts(documentsDir: docs)
                        let removed = (report?.removedLegacyFiles ?? 0) + (report?.removedStaleParts ?? 0)
                        qcfActionMessage = removed > 0
                            ? store.engine.localizeDigits(language: activeLanguage, text: "\(removed)")
                            : t("settings:storage.clearCacheSuccess", fallback: "Cache has been cleared.")
                        refreshQcfStatsIfNeeded()
                    } label: {
                        Text(t("common:actions.clear", fallback: "Clear"))
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: activeLanguage))
                            .foregroundStyle(theme.text)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(theme.text.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                }

                if let msg = qcfActionMessage {
                    Text(msg)
                        .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .medium, language: activeLanguage))
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .padding(BayaanScale.ms(14))
        }
    }

    private func rewayahDiffsCard(binding: Binding<Bool>, theme: MushafReadingThemeSpec) -> some View {
        BayaanSheetGroupedCard(textColor: theme.text) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(t("settings:mushafSettings.showDifferences", fallback: "Show Differences"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: activeLanguage))
                        .foregroundStyle(theme.text)
                    Spacer()
                    Toggle(t("settings:mushafSettings.showDifferences", fallback: "Show Differences"), isOn: binding)
                        .labelsHidden()
                        .tint(theme.text.opacity(0.65))
                        .scaleEffect(0.80)
                        .accessibilityIdentifier("settings_show_rewayah_diffs")
                }

                Text(
                    t(
                        "settings:mushafSettings.legendV2.summary.wordsAndSilah",
                        fallback: "Tints words that read differently from Hafs and colors silah marks. Pronunciation rules such as tashil, imalah and taqlil are not highlighted."
                    )
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: activeLanguage))
                .foregroundStyle(textTertiaryColor(for: theme))

                BayaanSheetCardDivider(textColor: theme.text, horizontalInset: 0, hairline: true)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showDiffLegend.toggle()
                    }
                } label: {
                    HStack {
                        Text(t("settings:mushafSettings.colorLegend", fallback: "Color legend"))
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: activeLanguage))
                            .foregroundStyle(theme.text)
                        Spacer()
                        BayaanExtendedIconView(
                            .featherChevronDown,
                            size: BayaanScale.ms(14),
                            color: theme.textSecondary
                        )
                        .rotationEffect(.degrees(showDiffLegend ? 180 : 0))
                    }
                }
                .buttonStyle(.plain)

                if showDiffLegend {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 5)
                                .fill(TajweedRule.rewayahDiffBackground)
                                .frame(width: 24, height: 16)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t("settings:mushafSettings.legendV2.labels.wordVariant", fallback: "Word variant"))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: activeLanguage))
                                    .foregroundStyle(theme.text)
                                Text(t("settings:mushafSettings.legendV2.descriptions.wordVariant", fallback: "Word that reads differently from Hafs"))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: activeLanguage))
                                    .foregroundStyle(theme.textSecondary.opacity(0.75))
                            }
                        }

                        HStack(spacing: 10) {
                            Circle()
                                .fill(TajweedRule.silahColor)
                                .frame(width: 16, height: 16)
                                .padding(.horizontal, 4)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t("settings:mushafSettings.legendV2.labels.silah", fallback: "Silah"))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: activeLanguage))
                                    .foregroundStyle(theme.text)
                                Text(t("settings:mushafSettings.legendV2.descriptions.silahDifference", fallback: "Pronoun-lengthening mark (ۥ / ۦ) that differs from Hafs"))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: activeLanguage))
                                    .foregroundStyle(theme.textSecondary.opacity(0.75))
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(BayaanScale.ms(14))
        }
    }

    private func rewayahAccordionCard(theme: MushafReadingThemeSpec) -> some View {
        BayaanSheetGroupedCard(textColor: theme.text) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    rewayahAccordionExpanded.toggle()
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t("settings:mushafSettings.currentlyReading", fallback: "Currently reading"))
                            .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: activeLanguage))
                            .textCase(isRTL ? nil : .uppercase)
                            .tracking(headerTracking)
                            .foregroundStyle(textTertiaryColor(for: theme))
                        Text(currentRewayahLongLabel)
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: activeLanguage))
                            .foregroundStyle(theme.text)
                    }
                    Spacer()
                    BayaanExtendedIconView(
                        .featherChevronDown,
                        size: BayaanScale.ms(16),
                        color: theme.textSecondary
                    )
                    .rotationEffect(.degrees(rewayahAccordionExpanded ? 180 : 0))
                }
                .padding(.horizontal, BayaanScale.ms(14))
                .padding(.vertical, BayaanScale.vs(12))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(rewayahAccordionAccessibilityLabel)
            .accessibilityIdentifier("settings_rewayah_accordion")

            if rewayahAccordionExpanded {
                BayaanSheetCardDivider(textColor: theme.text, hairline: true)

                ForEach(Array(availableTaxonomyEntries.enumerated()), id: \.element.id) { idx, entry in
                    if idx > 0 { BayaanSheetCardDivider(textColor: theme.text, hairline: true) }
                    if let bundledId = entry.bundledId {
                        let selected = store.rewayah == bundledId
                        Button {
                            store.setRewayah(bundledId)
                        } label: {
                            HStack(spacing: BayaanScale.ms(12)) {
                                monochromeRadio(selected: selected, disabled: false, theme: theme)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(isRTL ? entry.longNameArabic : entry.longNameEn)
                                        .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: selected ? .bold : .medium, language: activeLanguage))
                                        .foregroundStyle(theme.text)
                                    Text(isRTL ? entry.longNameEn : entry.longNameArabic)
                                        .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: isRTL ? .en : .ar))
                                        .foregroundStyle(textTertiaryColor(for: theme))
                                }
                                Spacer()
                            }
                            .padding(.horizontal, BayaanScale.ms(14))
                            .padding(.vertical, BayaanScale.vs(10))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                        .accessibilityIdentifier("settings_rewayah_\(bundledId.rawValue)")
                    }
                }

                if !unavailableTaxonomyEntries.isEmpty {
                    BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                    Text(
                        "\(t("settings:mushafSettings.previewUnavailableHeader", fallback: "Text preview not yet available")) (\(localizedDigits(unavailableTaxonomyEntries.count)))"
                    )
                    .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: activeLanguage))
                    .textCase(isRTL ? nil : .uppercase)
                    .tracking(headerTracking)
                    .foregroundStyle(textTertiaryColor(for: theme))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, BayaanScale.ms(14))
                    .padding(.top, 10)
                    .padding(.bottom, 4)

                    ForEach(Array(unavailableTaxonomyEntries.enumerated()), id: \.element.id) { idx, entry in
                        if idx > 0 { BayaanSheetCardDivider(textColor: theme.text, hairline: true) }
                        HStack(spacing: BayaanScale.ms(12)) {
                            monochromeRadio(selected: false, disabled: true, theme: theme)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(isRTL ? entry.longNameArabic : entry.longNameEn)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: activeLanguage))
                                    .foregroundStyle(theme.textSecondary.opacity(0.45))
                                Text(isRTL ? entry.longNameEn : entry.longNameArabic)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: isRTL ? .en : .ar))
                                    .foregroundStyle(theme.textSecondary.opacity(0.35))
                            }
                            Spacer()
                        }
                        .padding(.horizontal, BayaanScale.ms(14))
                        .padding(.vertical, BayaanScale.vs(8))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(previewUnavailableAccessibilityLabel(entry))
                    }
                }
            }
        }
    }

    private var rewayahAccordionAccessibilityLabel: String {
        let key = rewayahAccordionExpanded ? "rewayahCollapseLabel" : "rewayahExpandLabel"
        let action = rewayahAccordionExpanded ? "Collapse" : "Expand"
        return t(
            "settings:mushafSettings.\(key)",
            params: [TranslationParam(key: "name", value: currentRewayahLongLabel)],
            fallback: "Rewayah: \(currentRewayahLongLabel). \(action) to change."
        )
    }

    private func previewUnavailableAccessibilityLabel(_ entry: RewayahTaxonomyEntryModel) -> String {
        let name = isRTL ? entry.longNameArabic : entry.longNameEn
        return t(
            "settings:mushafSettings.previewUnavailableLabel",
            params: [TranslationParam(key: "name", value: name)],
            fallback: "\(name), text preview not yet available"
        )
    }

    private func tajweedRainbowPill(theme: MushafReadingThemeSpec) -> some View {
        let colors = TajweedRule.gradientPreviewColors(isDarkMode: theme.isDark)
        let effectiveOn = store.effectiveTajweedEnabled
        return Button {
            guard isHafs else { return }
            store.setTajweedEnabled(!store.tajweedEnabled)
        } label: {
            HStack(spacing: BayaanScale.ms(6)) {
                LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
                    .frame(width: BayaanScale.ms(50), height: BayaanScale.ms(8))
                    .clipShape(Capsule())
                    .opacity(effectiveOn ? 1.0 : 0.25)
                Text(
                    effectiveOn
                        ? t("settings:mushafSettings.on", fallback: "ON")
                        : t("settings:mushafSettings.off", fallback: "OFF")
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: activeLanguage))
                .foregroundStyle(effectiveOn ? theme.text : theme.textSecondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: BayaanScale.ms(30))
            }
            .padding(.horizontal, BayaanScale.ms(8))
            .padding(.vertical, BayaanScale.ms(4))
            .background(
                theme.text.opacity(0.04),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
            )
            .opacity(isHafs ? 1.0 : 0.50)
        }
        .buttonStyle(.plain)
        .disabled(!isHafs)
        .accessibilityLabel(t("settings:mushafSettings.tajweedColoring", fallback: "Tajweed Coloring"))
        .accessibilityValue(
            effectiveOn
                ? t("settings:mushafSettings.on", fallback: "ON")
                : t("settings:mushafSettings.off", fallback: "OFF")
        )
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier("settings_tajweed_toggle")
    }

    private func refreshQcfStatsIfNeeded() {
        guard store.renderer == .qcfV2 else { return }
        let docs = QCFV4FontCache.defaultDocumentsDirectory().path
        qcfStats = store.dataSource?.qcfCacheStats(documentsDir: docs)
    }

    private func helperFootnote(_ text: String, theme: MushafReadingThemeSpec) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: activeLanguage))
            .foregroundStyle(textTertiaryColor(for: theme))
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, BayaanScale.ms(4))
            .padding(.top, BayaanScale.vs(4))
    }

    private func sectionHeader(_ title: String, theme: MushafReadingThemeSpec, isFirst: Bool = false) -> some View {
        Text(title)
            .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: activeLanguage))
            .textCase(isRTL ? nil : .uppercase)
            .tracking(headerTracking)
            .foregroundStyle(textTertiaryColor(for: theme))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, BayaanScale.ms(4))
            .padding(.top, isFirst ? 0 : BayaanScale.vs(16) - 0.25)
            .padding(.bottom, BayaanScale.vs(4))
    }
}
