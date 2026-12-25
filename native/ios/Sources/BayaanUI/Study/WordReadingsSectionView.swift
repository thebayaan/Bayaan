import BayaanCoreModels
import SwiftUI

// MARK: - 8-Rewayah Cross-Rewayah Word Readings Section (`WordReadingsSection.tsx`)

public struct WordReadingsSectionView: View {
    @Environment(\.bayaanLanguage) private var language

    /// The word's row of the readings index; `nil` for a word that every rewayah reads alike.
    public let slot: WordReadingSlotModel?
    public let currentRewayah: RewayahId
    public let themeSpec: MushafReadingThemeSpec
    public let engine: (any BayaanEngineProtocol)?
    private let notes: WordReadings.Notes?
    /// How the current rewayah's mushaf writes the word, when the groups do not show it.
    private let currentText: String?
    private let isUnreadable: Bool
    private let onRetry: () -> Void

    public init(
        slot: WordReadingSlotModel?,
        currentRewayah: RewayahId,
        themeSpec: MushafReadingThemeSpec,
        engine: (any BayaanEngineProtocol)? = nil
    ) {
        self.init(slot: slot, currentRewayah: currentRewayah, themeSpec: themeSpec, engine: engine, notes: nil)
    }

    init(
        slot: WordReadingSlotModel?,
        currentRewayah: RewayahId,
        themeSpec: MushafReadingThemeSpec,
        engine: (any BayaanEngineProtocol)?,
        notes: WordReadings.Notes?,
        currentText: String? = nil,
        isUnreadable: Bool = false,
        onRetry: @escaping () -> Void = {}
    ) {
        self.slot = slot
        self.currentRewayah = currentRewayah
        self.themeSpec = themeSpec
        self.engine = engine
        self.notes = notes
        self.currentText = currentText
        self.isUnreadable = isUnreadable
        self.onRetry = onRetry
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    private var summaryText: String {
        if (slot?.groups.count ?? 0) > 1 {
            return tr(
                "sheets:wordReadings.differs",
                en: "Read differently across the rewayat",
                ar: "تختلف قراءتها بين الروايات"
            )
        }
        let silahRewayat = slot?.memberOverrides.filter { !$0.silahIndices.isEmpty }.map(\.rewayah) ?? []
        if !silahRewayat.isEmpty {
            let names = rewayahNames(silahRewayat)
            return BayaanPlayerStudyL10n.tWith(
                "sheets:wordReadings.alikeWithSilah",
                params: [TranslationParam(key: "names", value: names)],
                engine: engine,
                language: language,
                en: "Read the same way in all 8 rewayat; silah in {{names}}",
                ar: "تُقرأ بوجه واحد في الروايات الثماني، مع الصلة عند {{names}}"
            )
        }
        return tr(
            "sheets:wordReadings.alike",
            en: "Read the same way in all 8 rewayat",
            ar: "تُقرأ بوجه واحد في الروايات الثماني"
        )
    }

    private func shortName(_ rewayah: RewayahId) -> String {
        BayaanPlayerStudyL10n.shortRewayah(rewayah, engine: engine, language: language)
    }

    private func rewayahNames(_ rewayat: [RewayahId]) -> String {
        rewayat
            .map { shortName($0) }
            .joined(separator: tr("sheets:wordReadings.listSeparator", en: ", ", ar: "، "))
    }

    private func namesLine(_ key: String, _ rewayat: [RewayahId], en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.tWith(
            key,
            params: [TranslationParam(key: "names", value: rewayahNames(rewayat))],
            engine: engine,
            language: language,
            en: en,
            ar: ar
        )
    }

    private func verseEndLine(_ end: WordReadings.VerseEnd) -> String {
        BayaanPlayerStudyL10n.tWith(
            "sheets:wordReadings.verseEndHere",
            params: [
                TranslationParam(key: "verse", value: ListeningFormatting.localizeDigits("\(end.verse)", language: language)),
                TranslationParam(key: "names", value: rewayahNames(end.rewayat)),
            ],
            engine: engine,
            language: language,
            en: "Verse {{verse}} ends after this word in {{names}}",
            ar: "تنتهي الآية {{verse}} بعد هذه الكلمة عند {{names}}"
        )
    }

    /// What the readings alone do not say, in the order of `WordReadingsSection.tsx`.
    private var noteLines: [String] {
        guard let notes else { return [] }
        var lines: [String] = []
        if !notes.joined.isEmpty {
            lines.append(namesLine(
                "sheets:wordReadings.writtenJoined", notes.joined,
                en: "Written as one word in {{names}}", ar: "تُكتب كلمةً واحدة عند {{names}}"
            ))
        }
        if !notes.apart.isEmpty {
            lines.append(namesLine(
                "sheets:wordReadings.writtenApart", notes.apart,
                en: "Written as two words in {{names}}", ar: "تُكتب كلمتين عند {{names}}"
            ))
        }
        lines += notes.verseEnds.map { verseEndLine($0) }
        if !notes.noVerseEnd.isEmpty {
            lines.append(namesLine(
                "sheets:wordReadings.noVerseEndHere", notes.noVerseEnd,
                en: "No verse ends after this word in {{names}}", ar: "لا تنتهي آيةٌ بعد هذه الكلمة عند {{names}}"
            ))
        }
        if !notes.basmalaUnnumbered.isEmpty {
            lines.append(namesLine(
                "sheets:wordReadings.basmalaUnnumbered", notes.basmalaUnnumbered,
                en: "Bismillah is not counted as a verse of al-Fatiha in {{names}}",
                ar: "لا تُعدّ البسملة آيةً من الفاتحة عند {{names}}"
            ))
        }
        return lines
    }

    private var spanLine: String? {
        switch notes?.span {
        case .next:
            return tr("sheets:wordReadings.readTogetherNext", en: "Read together with the next word", ar: "تُقرأ مع الكلمة التي بعدها")
        case .previous:
            return tr("sheets:wordReadings.readTogetherPrevious", en: "Read together with the previous word", ar: "تُقرأ مع الكلمة التي قبلها")
        case nil:
            return nil
        }
    }

    /// The renderer chosen in the Mushaf settings.
    private var savedRenderer: MushafRenderer {
        guard let settings = try? engine?.getAppSettings() else { return .dkV2 }
        return MushafRenderer.from(script: settings.mushafScript)
    }

    /// A reading in the mushaf font of its rewayah, with the silah marks in the mushaf's silah colour
    /// (`ReadingText.tsx`). The Uthmani font lacks marks that these texts use.
    private func readingText(_ line: MemberReadingLine, renderer: MushafRenderer, size: CGFloat) -> some View {
        var text = AttributedString()
        for run in line.runs {
            var piece = AttributedString(run.text)
            piece.foregroundColor = run.marked ? TajweedRule.silahColor : themeSpec.text
            text.append(piece)
        }
        return Text(text)
            .font(MushafFontLoader.shared.digitalKhattReadingFont(for: renderer, rewayah: line.rewayah, size: size))
            .multilineTextAlignment(.leading)
    }

    /// A member's own spelling, smaller than the group's text.
    private func memberLine(_ line: MemberReadingLine, renderer: MushafRenderer) -> some View {
        let name = ReadingNarrators.name(line.rewayah, engine: engine, language: language)
        let label = BayaanPlayerStudyL10n.tWith(
            "sheets:wordReadings.memberA11y",
            params: [
                TranslationParam(key: "name", value: name),
                TranslationParam(key: "text", value: line.text),
            ],
            engine: engine,
            language: language,
            en: "{{name}}: {{text}}",
            ar: "{{name}}: {{text}}"
        )
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(name)
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
            readingText(line, renderer: renderer, size: BayaanScale.ms(19))
                .environment(\.layoutDirection, .rightToLeft)
        }
        .padding(.top, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    public var body: some View {
        let titleText = tr("sheets:wordReadings.title", en: "Readings", ar: "القراءات")

        VStack(alignment: .leading, spacing: 8) {
            Text(language == .ar ? titleText : titleText.uppercased())
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                .tracking(BayaanTypographyRegistry.safeTracking(0.5, for: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.70))

            if isUnreadable {
                loadFailedContent
            } else {
                readingsContent
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var loadFailedContent: some View {
        smallText(tr("sheets:wordReadings.loadFailed", en: "Couldn't load the readings.", ar: "تعذّر تحميل القراءات."))
        Button(action: onRetry) {
            Text(tr("common:actions.tryAgain", en: "Try again", ar: "حاول مجددًا"))
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .bayaanPointerHover(cornerRadius: BayaanScale.ms(8))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var readingsContent: some View {
        let renderer = savedRenderer

        Text(summaryText)
            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
            .foregroundStyle(themeSpec.textSecondary.opacity(0.85))
        if let spanLine {
            smallText(spanLine)
        }
        if let slot {
            groupCard(slot, renderer: renderer)
        } else if let currentText {
            currentRewayahCard(currentText, renderer: renderer)
        }
        ForEach(noteLines, id: \.self) { line in
            smallText(line)
        }
        smallText(
            tr(
                "sheets:wordReadings.scope",
                en: "Covers 8 rewayat from 4 of the 10 readers. Most differences in pronunciation rules, such as madd length and tashil, are not listed.",
                ar: "تشمل ثماني روايات لأربعة من القرّاء العشرة. ولا يُذكر أكثر الفروق في أحكام الأداء كمقادير المد والتسهيل."
            )
        )
        smallText(
            tr(
                "sheets:wordReadings.source",
                en: "Text of each rewayah from the KFGQPC riwayah editions.",
                ar: "نص كل رواية من إصدارات مجمع الملك فهد لطباعة المصحف الشريف."
            )
        )
    }

    private func smallText(_ text: String) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
            .foregroundStyle(themeSpec.textSecondary.opacity(0.72))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The current rewayah's own spelling of a word that has no row.
    private func currentRewayahCard(_ text: String, renderer: MushafRenderer) -> some View {
        let group = WordReadingGroupModel(kind: .differs, text: text, members: [currentRewayah])
        let label = ReadingNarrators.groupLabel(group, current: currentRewayah, engine: engine, language: language)
        return VStack(alignment: .leading, spacing: 4) {
            readingText(MemberReadingLine(rewayah: currentRewayah, text: text), renderer: renderer, size: BayaanScale.ms(24))
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .rightToLeft)
            narratorsRow([currentRewayah])
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .background(themeSpec.background.opacity(0.55), in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    /// The readers of a text, with "Current" when the shown rewayah is one of them.
    private func narratorsRow(_ members: [RewayahId]) -> some View {
        let isCurrent = members.contains(currentRewayah)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(ReadingNarrators.line(members, engine: engine, language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: isCurrent ? .semibold : .regular, language: language))
                .foregroundStyle(isCurrent ? themeSpec.text : themeSpec.textSecondary.opacity(0.75))
            if isCurrent {
                Text(tr("sheets:wordReadings.current", en: "Current", ar: "الحالية"))
                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .semibold, language: language))
                    .foregroundStyle(themeSpec.text)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(themeSpec.text.opacity(0.08), in: Capsule())
            }
        }
    }

    private func groupCard(_ slot: WordReadingSlotModel, renderer: MushafRenderer) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(slot.groups.enumerated()), id: \.offset) { idx, group in
                if idx > 0 {
                    Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
                }
                groupRow(group, in: slot, renderer: renderer)
            }
        }
        .background(themeSpec.background.opacity(0.55), in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
    }

    private func groupRow(_ group: WordReadingGroupModel, in slot: WordReadingSlotModel, renderer: MushafRenderer) -> some View {
        let isDiff = group.kind == .differs
        let includesCurrent = group.members.contains(currentRewayah)
        let ownLines = MemberReadingLine.lines(of: group, in: slot, current: currentRewayah, mushafText: currentText)

        return HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(
                    isDiff
                        ? TajweedRule.rewayahDiffBackground.opacity(2.6)
                        : (includesCurrent ? themeSpec.text : themeSpec.textSecondary.opacity(0.25))
                )
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 4) {
                groupReading(group, in: slot, renderer: renderer)

                ForEach(ownLines, id: \.rewayah) { line in
                    memberLine(line, renderer: renderer)
                }
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .bayaanPointerHover(cornerRadius: BayaanScale.ms(8))
    }

    /// A group's text and readers, one element to a screen reader.
    private func groupReading(_ group: WordReadingGroupModel, in slot: WordReadingSlotModel, renderer: MushafRenderer) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if group.kind == .omitted {
                Text(tr("sheets:wordReadings.notRead", en: "Not read", ar: "لا تُقرأ"))
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .medium, language: language))
                    .italic()
                    .foregroundStyle(themeSpec.textSecondary)
            } else {
                readingText(MemberReadingLine.groupLine(of: group, in: slot), renderer: renderer, size: BayaanScale.ms(24))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, .rightToLeft)
            }

            narratorsRow(group.members)

            if group.kind == .differs {
                smallText(tr("sheets:wordReadings.differsFromHafs", en: "Differs from Hafs", ar: "تختلف عن حفص"))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ReadingNarrators.groupLabel(group, current: currentRewayah, engine: engine, language: language))
    }
}
