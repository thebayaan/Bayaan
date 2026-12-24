import BayaanCoreModels
import SwiftUI

// MARK: - Font Scale Toolbar Stepper

private struct StudyFontScaleStepper: View {
    @Environment(\.bayaanLanguage) private var language
    let fontScale: Float
    let themeSpec: MushafReadingThemeSpec
    let engine: (any BayaanEngineProtocol)?
    let onFontScaleChange: (Float) -> Void

    init(
        fontScale: Float,
        themeSpec: MushafReadingThemeSpec,
        engine: (any BayaanEngineProtocol)? = nil,
        onFontScaleChange: @escaping (Float) -> Void
    ) {
        self.fontScale = fontScale
        self.themeSpec = themeSpec
        self.engine = engine
        self.onFontScaleChange = onFontScaleChange
    }

    var body: some View {
        let pct = Int((fontScale * 100).rounded())
        HStack(spacing: 6) {
            Button {
                onFontScaleChange(max(0.8, fontScale - 0.1))
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(themeSpec.text)
                    .frame(width: 28, height: 28)
                    .background(themeSpec.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(fontScale <= 0.82)

            Text(BayaanPlayerStudyL10n.percent(pct, engine: engine, language: language))
                .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
                .frame(minWidth: 42)

            Button {
                onFontScaleChange(min(1.6, fontScale + 0.1))
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(themeSpec.text)
                    .frame(width: 28, height: 28)
                    .background(themeSpec.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(fontScale >= 1.58)
        }
    }
}

// MARK: - Parallel Multi-Translation View

/// Parallel Multi-Translation Stack matching `TranslationContent.tsx`:
/// The selected translations, then the reader's other ones, each with per-translation RTL handling and a
/// Switch pill that makes it the active one, inline font scale controls, and an expandable
/// "Manage & Reorder Translations" panel.
public struct TranslationStudyView: View {
    @Environment(\.bayaanLanguage) private var language

    public let translations: [VerseTranslationModel]
    public let availableEditions: [TranslationEditionModel]
    public let selectedEditionIds: [String]
    /// The shown verse in the editions that are not selected; `nil` when the caller does not load them.
    public let otherTranslations: [VerseTranslationModel]?
    public let fontScale: Float
    public let themeSpec: MushafReadingThemeSpec
    public let engine: (any BayaanEngineProtocol)?
    public let onFontScaleChange: (Float) -> Void
    public let onToggleEdition: (String) -> Void
    public let onReorderEdition: (Int, Int) -> Void

    @State private var showManagePanel: Bool = false

    public init(
        translations: [VerseTranslationModel],
        availableEditions: [TranslationEditionModel],
        selectedEditionIds: [String],
        otherTranslations: [VerseTranslationModel]? = nil,
        fontScale: Float,
        themeSpec: MushafReadingThemeSpec,
        engine: (any BayaanEngineProtocol)? = nil,
        onFontScaleChange: @escaping (Float) -> Void,
        onToggleEdition: @escaping (String) -> Void,
        onReorderEdition: @escaping (Int, Int) -> Void
    ) {
        self.translations = translations
        self.availableEditions = availableEditions
        self.selectedEditionIds = selectedEditionIds
        self.otherTranslations = otherTranslations
        self.fontScale = fontScale
        self.themeSpec = themeSpec
        self.engine = engine
        self.onFontScaleChange = onFontScaleChange
        self.onToggleEdition = onToggleEdition
        self.onReorderEdition = onReorderEdition
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    private func localizedEditionName(identifier: String, fallbackName: String, nativeName: String? = nil) -> String {
        let lower = identifier.lowercased()
        if lower == "saheeh" || lower == "en.sahih" || lower == "20" || fallbackName.localizedCaseInsensitiveContains("saheeh") {
            return tr("sheets:translationContent.names.saheeh", en: "Saheeh International", ar: "صحيح إنترناشونال (بالإنجليزية)")
        }
        if lower == "clearquran" || lower == "clear_quran" || lower == "131" || fallbackName.localizedCaseInsensitiveContains("clear quran") {
            return tr("sheets:translationContent.names.clearQuran", en: "The Clear Quran", ar: "القرآن الواضح (بالإنجليزية)")
        }
        if language == .ar, let nativeName, !nativeName.isEmpty {
            return nativeName
        }
        return fallbackName
    }

    private func localizedLanguageCode(_ code: String) -> String {
        let lower = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return "" }
        if let engine, engine.currentLanguage() == language {
            let key = "home:languages.\(lower)"
            let resolved = engine.translateLocalized(key, localizeDigits: true)
            if !resolved.isEmpty && resolved != key {
                return resolved
            }
        }
        if language == .ar {
            switch lower {
            case "en": return "الإنجليزية"
            case "ar": return "العربية"
            case "fr": return "الفرنسية"
            case "de": return "الألمانية"
            case "es": return "الإسبانية"
            case "ur": return "الأردية"
            case "tr": return "التركية"
            case "id": return "الإندونيسية"
            case "ru": return "الروسية"
            case "bn": return "البنغالية"
            case "fa": return "الفارسية"
            default: break
            }
        }
        return code.uppercased()
    }

    private var activeList: ActiveTranslationList {
        ActiveTranslationList(savedIds: selectedEditionIds, installed: availableEditions)
    }

    public var body: some View {
        let countDigits = ListeningFormatting.localizeDigits("\(activeList.rows.count)", language: language)
        // The panel adds, removes and orders; switching is the pill on a translation.
        let manageLabel = "\(tr("common:actions.edit", en: "Edit", ar: "تعديل")) (\(countDigits))"

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                StudyFontScaleStepper(
                    fontScale: fontScale,
                    themeSpec: themeSpec,
                    engine: engine,
                    onFontScaleChange: onFontScaleChange
                )
                Spacer()
                Button {
                    showManagePanel.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 12.5, weight: .medium))
                        Text(showManagePanel ? tr("common:actions.done", en: "Done", ar: "تم") : manageLabel)
                            .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                    }
                    .foregroundStyle(showManagePanel ? themeSpec.background : themeSpec.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        showManagePanel ? themeSpec.text : themeSpec.text.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }

            if showManagePanel {
                managePanel
            }

            if translations.isEmpty {
                EmptyStudyStateCard(
                    title: tr("sheets:translationContent.notAvailable", en: "Translation not available", ar: "الترجمة غير متاحة"),
                    message: tr("home:translations.noTranslations", en: "No translations found", ar: "لم يتم العثور على ترجمات"),
                    themeSpec: themeSpec
                )
            } else {
                ForEach(Array(translations.enumerated()), id: \.element.id) { idx, item in
                    translationCard(
                        editionId: item.editionId,
                        editionName: item.editionName,
                        text: item.text,
                        direction: item.direction,
                        place: idx == 0 ? .active : .selected
                    )
                }
            }

            otherTranslationCards
        }
    }

    private enum CardPlace {
        case active
        case selected
        case other
    }

    /// Every other edition of the reader, below the selected ones (`TranslationContent.tsx`,
    /// `otherTranslationIds`).
    @ViewBuilder
    private var otherTranslationCards: some View {
        if let otherTranslations {
            let others = availableEditions.filter { !selectedEditionIds.contains($0.identifier) }
            ForEach(others) { edition in
                translationCard(
                    editionId: edition.identifier,
                    editionName: edition.englishName,
                    text: otherTranslations.first { $0.editionId == edition.identifier }?.text ?? "",
                    direction: edition.direction,
                    place: .other
                )
            }
        }
    }

    private func translationCard(
        editionId: String,
        editionName: String,
        text: String,
        direction: TextDirection,
        place: CardPlace
    ) -> some View {
        let name = localizedEditionName(identifier: editionId, fallbackName: editionName)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(language == .ar ? name : name.uppercased())
                    .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(1.1, for: language))
                    .foregroundStyle(place == .active ? themeSpec.text : themeSpec.textSecondary.opacity(0.70))
                Spacer()
                if place == .active {
                    activeBadge
                } else {
                    switchPill(editionId: editionId, name: name)
                }
            }
            translationBody(
                VerseClipboardFormatter.stripHtmlTags(text),
                isRtl: direction == .rtl,
                color: place == .other ? themeSpec.textSecondary : themeSpec.text
            )
        }
        .padding(14)
        .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
        )
    }

    private var activeBadge: some View {
        Text(tr("home:translations.active", en: "Active", ar: "مفعّل"))
            .font(BayaanFont.ui(size: 10, weight: .semibold, language: language))
            .foregroundStyle(themeSpec.text)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(themeSpec.text.opacity(0.10), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func switchPill(editionId: String, name: String) -> some View {
        let title = tr("sheets:translationContent.switch", en: "Switch", ar: "تبديل")
        return Button {
            makeActive(editionId)
        } label: {
            Text(title)
                .font(BayaanFont.ui(size: 11, weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(themeSpec.text.opacity(0.10), in: Capsule())
                .bayaanPointerHover(cornerRadius: 12)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(name)")
    }

    private func makeActive(_ editionId: String) {
        for step in activeList.stepsToActivate(editionId) {
            switch step {
            case .toggle(let id):
                onToggleEdition(id)
            case .move(let from, let to):
                onReorderEdition(from, to)
            }
        }
    }

    @ViewBuilder
    private func translationBody(_ cleanedText: String, isRtl: Bool, color: Color) -> some View {
        if cleanedText.isEmpty {
            Text(tr("sheets:translationContent.notAvailable", en: "Translation not available", ar: "الترجمة غير متاحة"))
                .font(BayaanFont.ui(size: 13, weight: .regular, language: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
        } else {
            let bodySize = CGFloat(15.5 * min(max(0.8, fontScale), 1.6))
            Text(cleanedText)
                .font(BayaanFont.ui(size: bodySize, weight: .regular, language: isRtl ? .ar : language))
                .lineSpacing(6)
                .foregroundStyle(color)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, isRtl ? .rightToLeft : .leftToRight)
        }
    }

    private var managePanel: some View {
        let active = activeList
        return VStack(alignment: .leading, spacing: 8) {
            Text(tr("home:translations.activeTranslation", en: "ACTIVE TRANSLATION", ar: "الترجمة الحالية"))
                .font(BayaanFont.ui(size: 10, weight: .semibold, language: language))
                .tracking(BayaanTypographyRegistry.safeTracking(1.1, for: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.70))

            ForEach(Array(active.rows.enumerated()), id: \.element.editionId) { idx, row in
                let id = row.editionId
                let indexAbove = active.savedIndex(from: idx, by: -1)
                let indexBelow = active.savedIndex(from: idx, by: 1)
                let edition = availableEditions.first { $0.identifier == id }
                let idxDigits = ListeningFormatting.localizeDigits("\(idx + 1)", language: language)
                let editionTitle = localizedEditionName(
                    identifier: id,
                    fallbackName: edition?.englishName ?? id,
                    nativeName: edition?.name
                )
                HStack {
                    Text("\(idxDigits). \(editionTitle)")
                        .font(BayaanFont.ui(size: 13, weight: .semibold, language: language))
                        .foregroundStyle(themeSpec.text)
                    Spacer()
                    Button {
                        if let indexAbove { onReorderEdition(row.savedIndex, indexAbove) }
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(themeSpec.text)
                    }
                    .buttonStyle(.plain)
                    .disabled(indexAbove == nil)

                    Button {
                        if let indexBelow { onReorderEdition(row.savedIndex, indexBelow) }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(themeSpec.text)
                    }
                    .buttonStyle(.plain)
                    .disabled(indexBelow == nil)
                }
                .padding(.vertical, 3)
            }

            if !availableEditions.isEmpty {
                Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
                Text(tr("home:translations.available", en: "AVAILABLE", ar: "المتاحة"))
                    .font(BayaanFont.ui(size: 10, weight: .semibold, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(1.1, for: language))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.70))

                ForEach(availableEditions) { edition in
                    let isSelected = selectedEditionIds.contains(edition.identifier)
                    let editionTitle = localizedEditionName(
                        identifier: edition.identifier,
                        fallbackName: edition.englishName,
                        nativeName: edition.name
                    )
                    let langLabel = localizedLanguageCode(edition.language)
                    Button {
                        if active.canToggle(edition.identifier) { onToggleEdition(edition.identifier) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(editionTitle)
                                    .font(BayaanFont.ui(size: 13.5, weight: isSelected ? .semibold : .regular, language: language))
                                    .foregroundStyle(themeSpec.text)
                                Text("\(edition.name) · \(langLabel)")
                                    .font(BayaanFont.ui(size: 11.5, weight: .regular, language: language))
                                    .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                            }
                            Spacer()
                            if isSelected {
                                BayaanIconView(.check, size: 16, color: themeSpec.text.opacity(0.70))
                            }
                        }
                        .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
        )
    }
}

// MARK: - Multi-Tafseer Reader View

/// Multi-Tafseer Reader matching `TafseerContent.tsx`:
/// Switcher chips, Rust sanitized `sections` & structured HTML blocks, font size stepper,
/// and Manage Tafaseer picker.
public struct TafseerStudyView: View {
    @Environment(\.bayaanLanguage) private var language

    public let tafseer: VerseTafseerModel?
    public let availableTafaseer: [TafseerEditionModel]
    public let selectedTafseerId: String
    public let fontScale: Float
    public let themeSpec: MushafReadingThemeSpec
    public let engine: (any BayaanEngineProtocol)?
    public let onSelectTafseer: (String) -> Void
    public let onFontScaleChange: (Float) -> Void
    /// Opens the Translations & Tafaseer page, where a tafseer can be downloaded.
    public let onOpenSettings: (() -> Void)?

    @State private var showManageTafaseer: Bool = false

    public init(
        tafseer: VerseTafseerModel?,
        availableTafaseer: [TafseerEditionModel],
        selectedTafseerId: String,
        fontScale: Float,
        themeSpec: MushafReadingThemeSpec,
        engine: (any BayaanEngineProtocol)? = nil,
        onSelectTafseer: @escaping (String) -> Void,
        onFontScaleChange: @escaping (Float) -> Void,
        onOpenSettings: (() -> Void)? = nil
    ) {
        self.tafseer = tafseer
        self.availableTafaseer = availableTafaseer
        self.selectedTafseerId = selectedTafseerId
        self.fontScale = fontScale
        self.themeSpec = themeSpec
        self.engine = engine
        self.onSelectTafseer = onSelectTafseer
        self.onFontScaleChange = onFontScaleChange
        self.onOpenSettings = onOpenSettings
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    private func localizedTafseerName(id: String, englishName: String, nativeName: String? = nil) -> String {
        if let engine, engine.currentLanguage() == language {
            let key = "home:tafseerNames.\(id)"
            let resolved = engine.translateLocalized(key, localizeDigits: false)
            if !resolved.isEmpty && resolved != key && !resolved.hasPrefix("home:tafseerNames.") {
                return language == .ar ? engine.localizeDigits(language: language, text: resolved) : resolved
            }
        }
        if language == .ar, let nativeName, !nativeName.isEmpty {
            return nativeName
        }
        return englishName
    }

    private var notAvailableText: String {
        tr("sheets:tafseerContent.notAvailable", en: "Tafseer not available for this verse", ar: "التفسير غير متاح لهذه الآية")
    }

    /// Names the verses of a passage that covers more than the open one.
    private func rangeBadge(of tafseer: VerseTafseerModel) -> String? {
        let range = TafseerPassageRange.label(
            surah: tafseer.surahNumber,
            fromAyah: tafseer.fromAyah,
            toAyah: tafseer.toAyah
        )
        guard let range else { return nil }
        let digits = ListeningFormatting.localizeDigits(range, language: language)
        return BayaanPlayerStudyL10n.tWith(
            "sheets:tafseerContent.versesRange",
            params: [TranslationParam(key: "range", value: digits)],
            engine: engine,
            language: language,
            en: "VERSES {{range}}",
            ar: "الآيات {{range}}"
        )
    }

    /// Nothing downloaded is not the same as a tafseer without text for this verse
    /// (`TafseerContent.tsx`, `hasNoTafaseer`).
    @ViewBuilder
    private var emptyState: some View {
        if !availableTafaseer.isEmpty {
            Text(notAvailableText)
                .font(BayaanFont.ui(size: 13, weight: .regular, language: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if let onOpenSettings {
            Button {
                onOpenSettings()
            } label: {
                nothingDownloadedCard(
                    message: tr(
                        "sheets:tafseerContent.emptyMessage",
                        en: "Tap here to download a tafseer and view commentary.",
                        ar: "اضغط هنا لتنزيل تفسير وعرض الشرح."
                    )
                )
            }
            .buttonStyle(.plain)
        } else {
            nothingDownloadedCard(message: notAvailableText)
        }
    }

    private func nothingDownloadedCard(message: String) -> some View {
        EmptyStudyStateCard(
            title: tr("sheets:tafseerContent.emptyTitle", en: "No Tafaseer Downloaded", ar: "لا توجد تفاسير منزّلة"),
            message: message,
            themeSpec: themeSpec
        )
    }

    private enum DisplayBlock {
        case heading(String)
        case paragraph([TafseerInlineSpanModel])
        case quote(String)
    }

    /// Rust's sanitized sections, or the text's own blocks when there are none.
    private func displayBlocks(of tafseer: VerseTafseerModel) -> [DisplayBlock] {
        guard tafseer.sections.isEmpty else {
            return tafseer.sections.map { node -> DisplayBlock in
                switch node {
                case .heading(let text): return .heading(text)
                case .paragraph(let content): return .paragraph(TafseerParagraphRuns.of(content))
                case .quote(let text): return .quote(text)
                }
            }
        }
        let text = tafseer.rawHtml.isEmpty ? tafseer.plainText : tafseer.rawHtml
        return TafseerTextFormatter.parseBlocks(text).map { block -> DisplayBlock in
            switch block {
            case .heading(let text): return .heading(text)
            case .paragraph(let text): return .paragraph(TafseerParagraphRuns.of(text))
            case .quranQuote(let text): return .quote(text)
            }
        }
    }

    private func tafseerFont(_ style: TafseerSpanStyle) -> Font {
        let size = BayaanScale.ms(CGFloat(style.size)) * CGFloat(min(max(0.8, fontScale), 1.6))
        let font: Font
        if style.usesScheherazade {
            font = MushafFontLoader.shared.scheherazadeRegularFont(size: size)
        } else {
            // A translated tafsir is set in the Latin face whatever the app's language.
            font = BayaanFont.ui(size: size, weight: style.isMedium ? .medium : .regular, language: .en)
        }
        return style.isItalic ? font.italic() : font
    }

    private func tafseerInk(_ style: TafseerSpanStyle) -> Color {
        (style.usesSecondaryColor ? themeSpec.textSecondary : themeSpec.text).opacity(style.opacity)
    }

    /// The spans of a paragraph as one text, each kind in its own style.
    private func styledParagraph(_ spans: [TafseerInlineSpanModel], isRtl: Bool) -> AttributedString {
        var result = AttributedString()
        for span in spans {
            let style = TafseerSpanStyle.of(span.kind, isRTL: isRtl)
            var piece = AttributedString(span.text)
            piece.font = tafseerFont(style)
            piece.foregroundColor = tafseerInk(style)
            result.append(piece)
        }
        return result
    }

    @ViewBuilder
    private func tafseerBlock(_ block: DisplayBlock, isRtl: Bool) -> some View {
        switch block {
        case .heading(let text):
            let style = TafseerSpanStyle.heading(isRTL: isRtl)
            Text(text)
                .font(tafseerFont(style).weight(isRtl ? .regular : .semibold))
                .foregroundStyle(tafseerInk(style))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .quote(let text):
            let style = TafseerSpanStyle.of(.quranQuote, isRTL: isRtl)
            Text(text)
                .font(tafseerFont(style))
                .foregroundStyle(tafseerInk(style))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(themeSpec.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .environment(\.layoutDirection, .rightToLeft)
        case .paragraph(let spans):
            // Scheherazade's own line is already about twice its size.
            Text(styledParagraph(spans, isRtl: isRtl))
                .lineSpacing(isRtl ? 0 : 6)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                StudyFontScaleStepper(
                    fontScale: fontScale,
                    themeSpec: themeSpec,
                    engine: engine,
                    onFontScaleChange: onFontScaleChange
                )
                Spacer()
                Button {
                    showManageTafaseer.toggle()
                } label: {
                    Text(
                        showManageTafaseer
                            ? tr("common:actions.done", en: "Done", ar: "تم")
                            : tr("sheets:tafseerContent.select", en: "Select Tafseer", ar: "اختر التفسير")
                    )
                    .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                    .foregroundStyle(showManageTafaseer ? themeSpec.background : themeSpec.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        showManageTafaseer ? themeSpec.text : themeSpec.text.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }

            // Switcher chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(availableTafaseer) { ed in
                        let selected = ed.identifier == selectedTafseerId
                        let edLabel = localizedTafseerName(
                            id: ed.identifier,
                            englishName: ed.englishName,
                            nativeName: ed.name
                        )
                        Button {
                            onSelectTafseer(ed.identifier)
                        } label: {
                            Text(edLabel)
                                .font(BayaanFont.ui(size: 12, weight: selected ? .semibold : .medium, language: language))
                                .foregroundStyle(selected ? themeSpec.text : themeSpec.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    selected ? themeSpec.text.opacity(0.15) : themeSpec.text.opacity(0.06),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if showManageTafaseer {
                VStack(spacing: 8) {
                    ForEach(availableTafaseer) { ed in
                        let selected = ed.identifier == selectedTafseerId
                        let edLabel = localizedTafseerName(
                            id: ed.identifier,
                            englishName: ed.englishName,
                            nativeName: ed.name
                        )
                        Button {
                            onSelectTafseer(ed.identifier)
                            showManageTafaseer = false
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(edLabel)
                                        .font(BayaanFont.ui(size: 13.5, weight: .semibold, language: language))
                                        .foregroundStyle(themeSpec.text)
                                    Text("\(ed.name)\(ed.authorName.map { " · \($0)" } ?? "")")
                                        .font(BayaanFont.ui(size: 11.5, weight: .regular, language: language))
                                        .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                                }
                                Spacer()
                                if selected {
                                    BayaanIconView(.check, size: 16, color: themeSpec.text.opacity(0.70))
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
                .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                )
            }

            if let tafseer, TafseerPassages.hasText(tafseer) {
                let isRtl = tafseer.direction == .rtl
                let matchedEdition = availableTafaseer.first { $0.identifier == tafseer.editionId }
                let displayEdition = localizedTafseerName(
                    id: tafseer.editionId,
                    englishName: tafseer.editionName,
                    nativeName: matchedEdition?.name
                )
                VStack(alignment: .leading, spacing: 10) {
                    Text(language == .ar ? displayEdition : displayEdition.uppercased())
                        .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: language))
                        .tracking(BayaanTypographyRegistry.safeTracking(1.1, for: language))
                        .foregroundStyle(themeSpec.text)
                    if let badge = rangeBadge(of: tafseer) {
                        Text(badge)
                            .font(BayaanFont.ui(size: 11, weight: .medium, language: language))
                            .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(displayBlocks(of: tafseer).enumerated()), id: \.offset) { _, block in
                            tafseerBlock(block, isRtl: isRtl)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, isRtl ? .rightToLeft : .leftToRight)
                }
                .padding(14)
                .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                )
            } else {
                emptyState
            }
        }
    }
}
