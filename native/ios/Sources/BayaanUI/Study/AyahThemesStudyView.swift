import BayaanCoreModels
import SwiftUI

// MARK: - 6. Ayah Themes (موضوعات الآيات)

public struct AyahThemesStudyView: View {
    @Environment(\.bayaanLanguage) private var language

    public let themeInfo: AyahThemeInfo?
    /// The rewayah whose verse numbers the passage is given in.
    public let rewayah: RewayahId
    public let surahs: [SurahMeta]
    public let themeSpec: MushafReadingThemeSpec
    public let engine: (any BayaanEngineProtocol)?
    public let onJumpToVerse: (VerseKey) -> Void

    public init(
        themeInfo: AyahThemeInfo?,
        rewayah: RewayahId = .hafs,
        surahs: [SurahMeta],
        themeSpec: MushafReadingThemeSpec,
        engine: (any BayaanEngineProtocol)? = nil,
        onJumpToVerse: @escaping (VerseKey) -> Void
    ) {
        self.themeInfo = themeInfo
        self.rewayah = rewayah
        self.surahs = surahs
        self.themeSpec = themeSpec
        self.engine = engine
        self.onJumpToVerse = onJumpToVerse
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    /// The passage in the shown rewayah's own numbering. It stays empty, as in the reference app, when no verse of
    /// the rewayah holds it: Hafs numbers would name other verses there.
    private func passage(of themeInfo: AyahThemeInfo) -> ThemePassage {
        guard rewayah != .hafs else {
            return ThemePassage(rangeLabel: themeInfo.passageRangeLabel, verseCount: themeInfo.verseCount)
        }
        let units = (try? engine?.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: themeInfo.surahId)) ?? []
        return ThemePassage.inRewayah(
            surah: themeInfo.surahId,
            ayahFrom: themeInfo.ayahFrom,
            ayahTo: themeInfo.ayahTo,
            units: units
        ) ?? ThemePassage(rangeLabel: "", verseCount: 0)
    }

    public var body: some View {
        if let themeInfo, !themeInfo.themeTitle.isEmpty {
            let surahName = surahs.first { $0.id == themeInfo.surahId }
                .map { M5Formatting.surahDisplayName($0, language: language) }
                ?? BayaanPlayerStudyL10n.surahNumberLabel(themeInfo.surahId, engine: engine, language: language)
            let shownPassage = passage(of: themeInfo)

            VStack(alignment: .leading, spacing: 12) {
                Text(themeInfo.themeTitle)
                    .font(BayaanFont.ui(size: 17, weight: .bold, language: language))
                    .foregroundStyle(themeSpec.text)

                VStack(spacing: 0) {
                    infoRow(label: tr("common:terms.surah", en: "Surah", ar: "سورة"), value: surahName)
                    Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1).padding(.horizontal, 14)
                    infoRow(
                        label: tr("sheets:themeContent.passage", en: "Passage", ar: "المقطع"),
                        value: ListeningFormatting.localizeDigits(shownPassage.rangeLabel, language: language)
                    )
                    Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1).padding(.horizontal, 14)
                    infoRow(
                        label: tr("sheets:themeContent.verses", en: "Verses", ar: "الآيات"),
                        value: ListeningFormatting.localizeDigits("\(shownPassage.verseCount)", language: language)
                    )
                }
                .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                )
            }
        } else {
            EmptyStudyStateCard(
                title: tr("sheets:verseActions.theme", en: "Theme", ar: "الموضوع"),
                message: tr("sheets:themeContent.empty", en: "No thematic data for this verse.", ar: "لا توجد بيانات موضوعية لهذه الآية."),
                themeSpec: themeSpec
            )
        }
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(BayaanFont.ui(size: 13.5, weight: .medium, language: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
            Spacer()
            Text(value)
                .font(BayaanFont.ui(size: 13.5, weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}
