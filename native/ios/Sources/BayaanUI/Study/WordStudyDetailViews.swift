import BayaanCoreModels
import SwiftUI

// MARK: - 1. Distinct Screen: Similar Verses ('similar' / QUL matching-ayah.db)

/// Dedicated `'similar'` (`matching-ayah.db`) screen matching `origin/develop`
/// `SimilarVersesContent.tsx (section='similar')`:
/// - Distinct from Shared Phrases (`mutashabihat.db`)
/// - Prefixes references with `"Hafs S:A"` when viewing a non-Hafs rewayah
/// - Shows initial 20 matches with `"Show more (+N)"` expansion
/// - Tapping any match jumps directly to that verse in the Mushaf.
public struct SimilarVersesStudyView: View {
    @Environment(\.bayaanLanguage) private var language

    public let sourceVerseKey: VerseKey
    public let rewayah: RewayahId
    public let matches: [SimilarVerseMatchModel]
    public let verseArabicPreviews: [VerseKey: String]
    public let surahs: [SurahMeta]
    public let themeSpec: MushafReadingThemeSpec
    public let engine: (any BayaanEngineProtocol)?
    public let onJumpToVerse: (VerseKey) -> Void

    @State private var showAll: Bool = false

    public init(
        sourceVerseKey: VerseKey,
        rewayah: RewayahId = .hafs,
        matches: [SimilarVerseMatchModel],
        verseArabicPreviews: [VerseKey: String],
        surahs: [SurahMeta],
        themeSpec: MushafReadingThemeSpec,
        engine: (any BayaanEngineProtocol)? = nil,
        onJumpToVerse: @escaping (VerseKey) -> Void
    ) {
        self.sourceVerseKey = sourceVerseKey
        self.rewayah = rewayah
        self.matches = matches
        self.verseArabicPreviews = verseArabicPreviews
        self.surahs = surahs
        self.themeSpec = themeSpec
        self.engine = engine
        self.onJumpToVerse = onJumpToVerse
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    private var filteredMatches: [SimilarVerseMatchModel] {
        matches.filter { $0.matchedVerseKey != sourceVerseKey }
    }

    public var body: some View {
        let all = filteredMatches
        if all.isEmpty {
            EmptyStudyStateCard(
                title: tr("sheets:verseActions.similarVerses", en: "Similar Verses", ar: "آيات متشابهة"),
                message: tr("sheets:similar.empty", en: "No similar verses found for this ayah.", ar: "لم يُعثر على آيات متشابهة لهذه الآية."),
                themeSpec: themeSpec
            )
        } else {
            let visible = showAll ? all : Array(all.prefix(20))
            let sectionLabel = tr("sheets:similar.similarWording", en: "SIMILAR WORDING", ar: "صياغة متشابهة")
            let countDigits = ListeningFormatting.localizeDigits("\(all.count)", language: language)
            VStack(alignment: .leading, spacing: 10) {
                Text("\(sectionLabel) (\(countDigits))")
                    .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(1.2, for: language))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.70))

                ForEach(visible) { match in
                    let surahName = surahs.first { $0.id == match.matchedVerseKey.surah }
                        .map { M5Formatting.surahDisplayName($0, language: language) }
                        ?? BayaanPlayerStudyL10n.surahNumberLabel(match.matchedVerseKey.surah, engine: engine, language: language)
                    let keyDigits = ListeningFormatting.localizeDigits(match.matchedVerseKey.keyString, language: language)
                    let refLabel = rewayah == .hafs
                        ? keyDigits
                        : BayaanPlayerStudyL10n.tWith(
                            "sheets:irab.hafsVerse",
                            params: [TranslationParam(key: "verse", value: keyDigits)],
                            engine: engine,
                            language: language,
                            en: "Hafs {{verse}}",
                            ar: "حفص {{verse}}"
                        )
                    let preview = verseArabicPreviews[match.matchedVerseKey] ?? ""

                    Button {
                        onJumpToVerse(match.matchedVerseKey)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("\(refLabel) · \(surahName)")
                                    .font(BayaanFont.ui(size: 13.5, weight: .semibold, language: language))
                                    .foregroundStyle(themeSpec.text)
                                Spacer()
                                if match.score > 0 {
                                    Text(BayaanPlayerStudyL10n.percent(Int(match.score), engine: engine, language: language))
                                        .font(BayaanFont.ui(size: 11.5, weight: .bold, language: language))
                                        .foregroundStyle(themeSpec.text)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2.5)
                                        .background(themeSpec.text.opacity(0.08), in: Capsule())
                                }
                                Image(systemName: "arrow.forward")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                            }

                            if !preview.isEmpty {
                                Text(preview)
                                    .font(MushafFontLoader.shared.arabicReadingFont(size: 17.5))
                                    .foregroundStyle(themeSpec.textSecondary)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .environment(\.layoutDirection, .rightToLeft)
                            }
                        }
                        .padding(14)
                        .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                        )
                        .bayaanPointerHover(cornerRadius: 12)
                    }
                    .buttonStyle(.plain)
                }

                if all.count > 20 {
                    let remaining = all.count - 20
                    let toggleLabel = showAll
                        ? tr("common:actions.showLess", en: "Show less", ar: "عرض أقل")
                        : BayaanPlayerStudyL10n.tPlural(
                            "reader:quranSearch.showMore",
                            count: remaining,
                            engine: engine,
                            language: language,
                            enOne: "Show {{count}} more",
                            enOther: "Show {{count}} more",
                            arOne: "عرض آية أخرى",
                            arTwo: "عرض آيتين أخريين",
                            arFew: "عرض {{count}} آيات أخرى",
                            arMany: "عرض {{count}} آية أخرى",
                            arOther: "عرض {{count}} آية أخرى"
                        )
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showAll.toggle()
                        }
                    } label: {
                        Text(toggleLabel)
                            .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: language))
                            .foregroundStyle(themeSpec.text)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .bayaanPointerHover(cornerRadius: 10)
                    }
                    .buttonStyle(.plain)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("similar_verses_screen")
        }
    }
}

// MARK: - 2. Distinct Screen: Shared Phrases ('phrases' / QUL mutashabihat.db)

/// Dedicated `'phrases'` (`mutashabihat.db`) screen matching `origin/develop`
/// `SimilarVersesContent.tsx (section='phrases')`:
/// - Completely distinct from Similar Verses (`matching-ayah.db`)
/// - Shows the shared Arabic phrase excerpt (`sourceFrom..sourceTo`) + `"Found in N occurrences"`
/// - Tap a match row to expand its full Arabic verse preview + `"Go to Verse →"` CTA.
public struct SharedPhrasesStudyView: View {
    @Environment(\.bayaanLanguage) private var language

    public let sourceVerseKey: VerseKey
    public let rewayah: RewayahId
    public let phraseTexts: [UInt32: String]
    public let phraseGroups: [SharedPhraseGroupModel]
    public let verseArabicPreviews: [VerseKey: String]
    public let surahs: [SurahMeta]
    public let themeSpec: MushafReadingThemeSpec
    public let engine: (any BayaanEngineProtocol)?
    public let onResolvePreview: (VerseKey) -> String
    public let onJumpToVerse: (VerseKey) -> Void

    @State private var expandedVerses: Set<String> = []
    @State private var expandedPhrases: Set<UInt32> = []

    public init(
        sourceVerseKey: VerseKey,
        rewayah: RewayahId = .hafs,
        phraseTexts: [UInt32: String] = [:],
        phraseGroups: [SharedPhraseGroupModel],
        verseArabicPreviews: [VerseKey: String],
        surahs: [SurahMeta],
        themeSpec: MushafReadingThemeSpec,
        engine: (any BayaanEngineProtocol)? = nil,
        onResolvePreview: @escaping (VerseKey) -> String = { _ in "" },
        onJumpToVerse: @escaping (VerseKey) -> Void
    ) {
        self.sourceVerseKey = sourceVerseKey
        self.rewayah = rewayah
        self.phraseTexts = phraseTexts
        self.phraseGroups = phraseGroups
        self.verseArabicPreviews = verseArabicPreviews
        self.surahs = surahs
        self.themeSpec = themeSpec
        self.engine = engine
        self.onResolvePreview = onResolvePreview
        self.onJumpToVerse = onJumpToVerse
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    public var body: some View {
        let nonEmptyGroups = phraseGroups.filter { g in g.matches.contains { $0.matchedVerseKey != sourceVerseKey } }

        if nonEmptyGroups.isEmpty {
            EmptyStudyStateCard(
                title: tr("sheets:verseActions.sharedPhrases", en: "Shared Phrases", ar: "عبارات مشتركة"),
                message: tr("sheets:similar.empty", en: "No similar verses found for this ayah.", ar: "لم يُعثر على آيات متشابهة لهذه الآية."),
                themeSpec: themeSpec
            )
        } else {
            let sectionLabel = tr("sheets:similar.sharedPhrases", en: "SHARED PHRASES", ar: "عبارات مشتركة")
            let countDigits = ListeningFormatting.localizeDigits("\(nonEmptyGroups.count)", language: language)
            let goToVerseLabel = tr("sheets:similar.goToVerse", en: "Go to verse", ar: "الانتقال إلى الآية")

            VStack(alignment: .leading, spacing: 12) {
                Text("\(sectionLabel) (\(countDigits))")
                    .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(1.2, for: language))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.70))

                ForEach(nonEmptyGroups) { group in
                    let others = group.matches.filter { $0.matchedVerseKey != sourceVerseKey }
                    let snippet = phraseTexts[group.phraseId] ?? ""
                    let showAllInPhrase = expandedPhrases.contains(group.phraseId)
                    let visibleOthers = showAllInPhrase ? others : Array(others.prefix(10))
                    let occurrencesCount = max(Int(group.totalOccurrences), others.count + 1)
                    let foundInText = BayaanPlayerStudyL10n.tPlural(
                        "sheets:similar.foundIn",
                        count: occurrencesCount,
                        engine: engine,
                        language: language,
                        enOne: "Found in {{count}} verse",
                        enOther: "Found in {{count}} verses",
                        arOne: "وردت في آية واحدة",
                        arTwo: "وردت في آيتين",
                        arFew: "وردت في {{count}} آيات",
                        arMany: "وردت في {{count}} آية",
                        arOther: "وردت في {{count}} آية"
                    )
                    let surahsCountText = BayaanPlayerStudyL10n.tPlural(
                        "common:counts.surahs",
                        count: Int(group.surahsCount),
                        engine: engine,
                        language: language,
                        enOne: "{{count}} surah",
                        enOther: "{{count}} surahs",
                        arOne: "سورة واحدة",
                        arTwo: "سورتان",
                        arFew: "{{count}} سور",
                        arMany: "{{count}} سورة",
                        arOther: "{{count}} سورة"
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        if !snippet.isEmpty {
                            Text(snippet)
                                .font(MushafFontLoader.shared.arabicReadingFont(size: 20, weight: .semibold))
                                .foregroundStyle(themeSpec.text)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .environment(\.layoutDirection, .rightToLeft)
                        }

                        HStack {
                            Text("\(foundInText) · \(surahsCountText)")
                                .font(BayaanFont.ui(size: 11.5, weight: .medium, language: language))
                                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                            Spacer()
                        }

                        VStack(spacing: 0) {
                            ForEach(Array(visibleOthers.enumerated()), id: \.element.id) { idx, match in
                                if idx > 0 {
                                    Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
                                }
                                let rowId = "\(group.phraseId):\(match.matchedVerseKey.keyString)"
                                let isExpanded = expandedVerses.contains(rowId)
                                let surahName = surahs.first { $0.id == match.matchedVerseKey.surah }
                                    .map { M5Formatting.surahDisplayName($0, language: language) }
                                    ?? BayaanPlayerStudyL10n.surahNumberLabel(match.matchedVerseKey.surah, engine: engine, language: language)
                                let keyDigits = ListeningFormatting.localizeDigits(match.matchedVerseKey.keyString, language: language)
                                let refLabel = rewayah == .hafs
                                    ? keyDigits
                                    : BayaanPlayerStudyL10n.tWith(
                                        "sheets:irab.hafsVerse",
                                        params: [TranslationParam(key: "verse", value: keyDigits)],
                                        engine: engine,
                                        language: language,
                                        en: "Hafs {{verse}}",
                                        ar: "حفص {{verse}}"
                                    )

                                VStack(alignment: .leading, spacing: 8) {
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            if isExpanded {
                                                expandedVerses.remove(rowId)
                                            } else {
                                                expandedVerses.insert(rowId)
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(themeSpec.textSecondary)
                                                .frame(width: 16)
                                            Text(refLabel)
                                                .font(BayaanFont.ui(size: 13.5, weight: .semibold, language: language))
                                                .foregroundStyle(themeSpec.text)
                                            Text(surahName)
                                                .font(BayaanFont.ui(size: 12.5, weight: .regular, language: language))
                                                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                                            Spacer()
                                        }
                                        .padding(.vertical, 8)
                                        .bayaanPointerHover(cornerRadius: 8)
                                    }
                                    .buttonStyle(.plain)

                                    if isExpanded {
                                        let preview = verseArabicPreviews[match.matchedVerseKey]
                                            ?? onResolvePreview(match.matchedVerseKey)
                                        if !preview.isEmpty {
                                            Text(preview)
                                                .font(MushafFontLoader.shared.arabicReadingFont(size: 18.5))
                                                .foregroundStyle(themeSpec.text)
                                                .multilineTextAlignment(.leading)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .environment(\.layoutDirection, .rightToLeft)
                                        }

                                        HStack {
                                            Spacer()
                                            Button {
                                                onJumpToVerse(match.matchedVerseKey)
                                            } label: {
                                                HStack(spacing: 4) {
                                                    Text(goToVerseLabel)
                                                        .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                                                    Image(systemName: "arrow.forward")
                                                        .font(.system(size: 11, weight: .semibold))
                                                }
                                                .foregroundStyle(themeSpec.text)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 5)
                                                .background(themeSpec.text.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                                .bayaanPointerHover(cornerRadius: 8)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.bottom, 6)
                                    }
                                }
                            }
                        }

                        if others.count > 10 {
                            let remaining = others.count - 10
                            let toggleLabel = showAllInPhrase
                                ? tr("common:actions.showLess", en: "Show less", ar: "عرض أقل")
                                : BayaanPlayerStudyL10n.tPlural(
                                    "reader:quranSearch.showMore",
                                    count: remaining,
                                    engine: engine,
                                    language: language,
                                    enOne: "Show {{count}} more",
                                    enOther: "Show {{count}} more",
                                    arOne: "عرض آية أخرى",
                                    arTwo: "عرض آيتين أخريين",
                                    arFew: "عرض {{count}} آيات أخرى",
                                    arMany: "عرض {{count}} آية أخرى",
                                    arOther: "عرض {{count}} آية أخرى"
                                )
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    if showAllInPhrase {
                                        expandedPhrases.remove(group.phraseId)
                                    } else {
                                        expandedPhrases.insert(group.phraseId)
                                    }
                                }
                            } label: {
                                Text(toggleLabel)
                                    .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                                    .foregroundStyle(themeSpec.text)
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 4)
                                    .padding(.vertical, 4)
                                    .bayaanPointerHover(cornerRadius: 8)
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
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("shared_phrases_screen")
        }
    }
}

// MARK: - Source-Compatible Legacy Aliases

public struct MatchingAyahsStudyView: View {
    public let sourceVerseKey: VerseKey
    public let groups: [SimilarVerseGroupModel]
    public let verseArabicPreviews: [VerseKey: String]
    public let surahs: [SurahMeta]
    public let themeSpec: MushafReadingThemeSpec
    public let onJumpToVerse: (VerseKey) -> Void

    public init(
        sourceVerseKey: VerseKey,
        groups: [SimilarVerseGroupModel],
        verseArabicPreviews: [VerseKey: String],
        surahs: [SurahMeta],
        themeSpec: MushafReadingThemeSpec,
        onJumpToVerse: @escaping (VerseKey) -> Void
    ) {
        self.sourceVerseKey = sourceVerseKey
        self.groups = groups
        self.verseArabicPreviews = verseArabicPreviews
        self.surahs = surahs
        self.themeSpec = themeSpec
        self.onJumpToVerse = onJumpToVerse
    }

    public var body: some View {
        SimilarVersesStudyView(
            sourceVerseKey: sourceVerseKey,
            matches: groups.flatMap(\.matches),
            verseArabicPreviews: verseArabicPreviews,
            surahs: surahs,
            themeSpec: themeSpec,
            onJumpToVerse: onJumpToVerse
        )
    }
}

public struct MutashabihatStudyView: View {
    public let sourceVerseKey: VerseKey
    public let sourceArabicText: String
    public let groups: [SimilarVerseGroupModel]
    public let verseArabicPreviews: [VerseKey: String]
    public let surahs: [SurahMeta]
    public let themeSpec: MushafReadingThemeSpec
    public let onJumpToVerse: (VerseKey) -> Void

    public init(
        sourceVerseKey: VerseKey,
        sourceArabicText: String,
        groups: [SimilarVerseGroupModel],
        verseArabicPreviews: [VerseKey: String],
        surahs: [SurahMeta],
        themeSpec: MushafReadingThemeSpec,
        onJumpToVerse: @escaping (VerseKey) -> Void
    ) {
        self.sourceVerseKey = sourceVerseKey
        self.sourceArabicText = sourceArabicText
        self.groups = groups
        self.verseArabicPreviews = verseArabicPreviews
        self.surahs = surahs
        self.themeSpec = themeSpec
        self.onJumpToVerse = onJumpToVerse
    }

    public var body: some View {
        let converted = groups.enumerated().map { idx, g in
            SharedPhraseGroupModel(
                phraseId: g.phraseId ?? UInt32(idx + 1),
                sourceVerseKey: g.sourceVerseKey,
                sourceFrom: g.sourceFrom ?? 1,
                sourceTo: g.sourceTo ?? 1,
                surahsCount: g.surahsCount,
                ayahsCount: g.ayahsCount,
                totalOccurrences: g.ayahsCount,
                matches: g.matches
            )
        }
        SharedPhrasesStudyView(
            sourceVerseKey: sourceVerseKey,
            phraseGroups: converted,
            verseArabicPreviews: verseArabicPreviews,
            surahs: surahs,
            themeSpec: themeSpec,
            onJumpToVerse: onJumpToVerse
        )
    }
}

// MARK: - Empty Study State Card

public struct EmptyStudyStateCard: View {
    @Environment(\.bayaanLanguage) private var language

    public let title: String
    public let message: String
    public let themeSpec: MushafReadingThemeSpec

    public init(title: String, message: String, themeSpec: MushafReadingThemeSpec) {
        self.title = title
        self.message = message
        self.themeSpec = themeSpec
    }

    public var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(BayaanFont.ui(size: 15, weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
            Text(message)
                .font(BayaanFont.ui(size: 13, weight: .regular, language: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
        )
    }
}
