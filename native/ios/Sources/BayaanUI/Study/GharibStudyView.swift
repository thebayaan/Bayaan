import BayaanCoreModels
import SwiftUI

private let longGharibGlossLimit = 360

// MARK: - 4. Gharib al-Quran (غريب القرآن)

public struct GharibStudyView: View {
    @Environment(\.bayaanLanguage) private var language

    public let bundle: WordStudyBundleModel?
    public let gharibSources: [WordStudySourceModel]?
    public let themeSpec: MushafReadingThemeSpec
    public let fontScale: Float
    public let engine: (any BayaanEngineProtocol)?

    @State private var expandedIds: Set<String> = []

    public init(
        bundle: WordStudyBundleModel?,
        gharibSources: [WordStudySourceModel]? = nil,
        themeSpec: MushafReadingThemeSpec,
        fontScale: Float,
        engine: (any BayaanEngineProtocol)? = nil
    ) {
        self.bundle = bundle
        self.gharibSources = gharibSources
        self.themeSpec = themeSpec
        self.fontScale = fontScale
        self.engine = engine
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    public var body: some View {
        let entries = bundle?.gharibEntries ?? []
        // `bundle.sources` may combine independent Gharib/Rasm/I'rab SQLite DBs that each start
        // `sources.id` at 1 (with Gharib ordered first). Prefer explicit `gharibSources` when
        // supplied and always merge with `uniquingKeysWith` so colliding IDs never trap.
        let sourceList = gharibSources ?? bundle?.sources ?? []
        let sourcesById = Dictionary(sourceList.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let titleLabel = tr("sheets:wordStudy.gharib.title", en: "Arabic meaning", ar: "معنى الكلمة")

        if entries.isEmpty {
            EmptyStudyStateCard(
                title: titleLabel,
                message: tr("common:status.empty", en: "Nothing here yet", ar: "لا يوجد شيء هنا بعد"),
                themeSpec: themeSpec
            )
        } else {
            let countDigits = ListeningFormatting.localizeDigits("\(entries.count)", language: language)
            VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                Text("\(titleLabel) (\(countDigits))")
                    .font(BayaanFont.ui(size: StudyTypeScale.callout, weight: .bold, language: language))
                    .foregroundStyle(themeSpec.text)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ForEach(entries) { entry in
                    let isLong = entry.gloss.count > longGharibGlossLimit
                    let isOpen = expandedIds.contains(entry.id)
                    let displayGloss = (isLong && !isOpen)
                        ? String(entry.gloss.prefix(longGharibGlossLimit)) + "…"
                        : entry.gloss

                    VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                        HStack {
                            Text("«\(entry.headword)»")
                                .font(MushafFontLoader.shared.arabicReadingFont(size: BayaanScale.ms(22) * CGFloat(min(max(0.85, fontScale), 1.4)), weight: .bold))
                                .foregroundStyle(themeSpec.text)
                            Spacer()
                            if let from = entry.wordFrom {
                                let rangeDigits = entry.wordTo.map {
                                    $0 > from
                                        ? ListeningFormatting.localizeDigits("\(from)–\($0)", language: language)
                                        : ListeningFormatting.localizeDigits("\(from)", language: language)
                                } ?? ListeningFormatting.localizeDigits("\(from)", language: language)
                                let wordBadge = BayaanPlayerStudyL10n.tWith(
                                    "sheets:irab.wordN",
                                    params: [TranslationParam(key: "n", value: rangeDigits)],
                                    engine: engine,
                                    language: language,
                                    en: "word {{n}}",
                                    ar: "الكلمة {{n}}"
                                )
                                Text(wordBadge)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .medium, language: language))
                                    .foregroundStyle(themeSpec.textSecondary)
                                    .padding(.horizontal, BayaanScale.ms(7))
                                    .padding(.vertical, BayaanScale.ms(3))
                                    .background(themeSpec.text.opacity(0.06), in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous))
                            }
                        }

                        Text(displayGloss)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15) * CGFloat(min(max(0.85, fontScale), 1.4)), weight: .regular, language: .ar))
                            .foregroundStyle(themeSpec.text)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if !entry.note.isEmpty {
                            Text(entry.note)
                                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .regular, language: .ar))
                                .foregroundStyle(themeSpec.textSecondary)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if isLong {
                            Button(
                                isOpen
                                    ? tr("common:actions.showLess", en: "Show less", ar: "عرض أقل")
                                    : tr("common:actions.showMore", en: "Show more", ar: "عرض المزيد")
                            ) {
                                if isOpen { expandedIds.remove(entry.id) } else { expandedIds.insert(entry.id) }
                            }
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                            .foregroundStyle(themeSpec.text)
                            .padding(.horizontal, BayaanScale.ms(8))
                            .padding(.vertical, BayaanScale.ms(3))
                            .bayaanPointerHover(cornerRadius: BayaanScale.ms(8))
                        }

                        if let src = sourcesById[entry.sourceId] {
                            Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
                            Text("\(src.nameAr) — \(src.authorAr)")
                                .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: .ar))
                                .foregroundStyle(themeSpec.textSecondary.opacity(0.72))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(BayaanScale.ms(14))
                    .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                    )
                    .environment(\.layoutDirection, .rightToLeft)
                }

                ForEach(
                    WordStudyCitation.publishers(of: entries, sources: sourcesById, isRTL: language.isRTL),
                    id: \.self
                ) { publisher in
                    publisherLine(publisher)
                }
            }
        }
    }

    private func publisherLine(_ publisher: String) -> some View {
        let isolated = "\u{2068}\(publisher)\u{2069}"
        return Text(
            BayaanPlayerStudyL10n.tWith(
                "sheets:wordStudy.gharib.sources",
                params: [TranslationParam(key: "source", value: isolated)],
                engine: engine,
                language: language,
                en: "Text from \(isolated).",
                ar: "النص من \(isolated)."
            )
        )
        .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
        .foregroundStyle(themeSpec.textSecondary.opacity(0.72))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
