import BayaanCoreModels
import SwiftUI

private let longGharibGlossLimit = 360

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
    public let sourceWords: [WbwWord]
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
        sourceWords: [WbwWord] = [],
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
        self.sourceWords = sourceWords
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

    private func phraseSnippet(for group: SharedPhraseGroupModel) -> String {
        let range = group.sourceFrom...max(group.sourceFrom, group.sourceTo)
        let matched = sourceWords.filter { range.contains($0.position) }.map(\.textUthmani)
        return matched.joined(separator: " ")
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
                    let snippet = phraseSnippet(for: group)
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
                    let rangeDigits = group.sourceTo > group.sourceFrom
                        ? ListeningFormatting.localizeDigits("\(group.sourceFrom)–\(group.sourceTo)", language: language)
                        : ListeningFormatting.localizeDigits("\(group.sourceFrom)", language: language)
                    let wordsRangeLabel = BayaanPlayerStudyL10n.tWith(
                        "sheets:irab.wordN",
                        params: [TranslationParam(key: "n", value: rangeDigits)],
                        engine: engine,
                        language: language,
                        en: "word {{n}}",
                        ar: "الكلمة {{n}}"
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
                            Text(wordsRangeLabel)
                                .font(BayaanFont.ui(size: 11, weight: .regular, language: language))
                                .foregroundStyle(themeSpec.textSecondary.opacity(0.70))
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

// MARK: - 3. Root Search View (`origin/develop` RootSearchContent.tsx)

/// Root Search drill-in opened from a WordCard Morphology root chip.
/// Powered by Rust `searchRoot`, `searchRootById`, `searchAllRoots`, and `searchRootLemmas`.
public struct RootSearchStudyView: View {
    @Environment(\.bayaanLanguage) private var language

    @Bindable public var store: VerseStudyStore
    public let themeSpec: MushafReadingThemeSpec
    public let onJumpToVerse: (VerseKey) -> Void

    public init(
        store: VerseStudyStore,
        themeSpec: MushafReadingThemeSpec,
        onJumpToVerse: @escaping (VerseKey) -> Void
    ) {
        self.store = store
        self.themeSpec = themeSpec
        self.onJumpToVerse = onJumpToVerse
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: store.engine, language: language, en: en, ar: ar)
    }

    public var body: some View {
        let rootText = store.rootTarget?.root ?? store.matchedRoot?.root ?? ""
        let rootKeyword = tr("reader:quranSearch.rootKeyword", en: "root", ar: "جذر")
        let hafsShort = BayaanPlayerStudyL10n.shortRewayah(.hafs, engine: store.engine, language: language)

        VStack(alignment: .leading, spacing: 12) {
            // Root Summary Header
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(language == .ar ? rootKeyword : rootKeyword.uppercased())
                            .font(BayaanFont.ui(size: 10, weight: .semibold, language: language))
                            .tracking(BayaanTypographyRegistry.safeTracking(1.1, for: language))
                            .foregroundStyle(themeSpec.textSecondary.opacity(0.70))
                        if let meta = store.matchedRoot {
                            let wordsText = BayaanPlayerStudyL10n.tPlural(
                                "reader:quranSearch.wordCount",
                                count: Int(meta.words),
                                engine: store.engine,
                                language: language,
                                enOne: "{{count}} word",
                                enOther: "{{count}} words",
                                arOne: "كلمة واحدة",
                                arTwo: "كلمتان",
                                arFew: "{{count}} كلمات",
                                arMany: "{{count}} كلمة",
                                arOther: "{{count}} كلمة"
                            )
                            let ayahsText = BayaanPlayerStudyL10n.tPlural(
                                "reader:quranSearch.inAyahCount",
                                count: Int(meta.ayahs),
                                engine: store.engine,
                                language: language,
                                enOne: "{{count}} ayah",
                                enOther: "{{count}} ayahs",
                                arOne: "آية واحدة",
                                arTwo: "آيتان",
                                arFew: "{{count}} آيات",
                                arMany: "{{count}} آية",
                                arOther: "{{count}} آية"
                            )
                            let summary = BayaanPlayerStudyL10n.tWith(
                                "reader:quranSearch.rootSummary",
                                params: [
                                    TranslationParam(key: "words", value: wordsText),
                                    TranslationParam(key: "ayahs", value: ayahsText),
                                ],
                                engine: store.engine,
                                language: language,
                                en: "{{words}} in {{ayahs}}",
                                ar: "{{words}} في {{ayahs}}"
                            )
                            Text(summary)
                                .font(BayaanFont.ui(size: 12.5, weight: .medium, language: language))
                                .foregroundStyle(themeSpec.textSecondary)
                        }
                    }
                    Spacer()
                    Text(rootText)
                        .font(MushafFontLoader.shared.arabicReadingFont(size: 26, weight: .bold))
                        .foregroundStyle(themeSpec.text)
                        .environment(\.layoutDirection, .rightToLeft)
                }

                if store.rewayah != .hafs {
                    Text(tr("reader:quranSearch.hafsNote", en: "Searched in the Hafs text", ar: "البحث في نص رواية حفص"))
                        .font(BayaanFont.ui(size: 11.5, weight: .regular, language: language))
                        .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                }
            }
            .padding(14)
            .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
            )

            // Lemma filter chips
            if !store.rootLemmas.isEmpty {
                let totalAyahsDigits = ListeningFormatting.localizeDigits(
                    "\(store.matchedRoot?.ayahs ?? UInt32(store.rootSearchHits.count))",
                    language: language
                )
                let allFormsLabel = "\(tr("reader:quranSearch.allForms", en: "All forms", ar: "كل الصيغ")) (\(totalAyahsDigits))"

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button {
                            store.filterRootByLemmaId(nil, lemmaText: nil)
                        } label: {
                            let isAllSelected = store.selectedRootLemmaId == nil && store.selectedRootLemma == nil
                            Text(allFormsLabel)
                                .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                                .foregroundStyle(isAllSelected ? themeSpec.text : themeSpec.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    isAllSelected ? themeSpec.text.opacity(0.15) : themeSpec.text.opacity(0.06),
                                    in: Capsule()
                                )
                                .bayaanPointerHover(cornerRadius: 16)
                        }
                        .buttonStyle(.plain)

                        ForEach(store.rootLemmas) { item in
                            if let lemma = item.lemma, !lemma.isEmpty {
                                let selected = store.selectedRootLemmaId == item.id || store.selectedRootLemma == lemma
                                let itemDigits = ListeningFormatting.localizeDigits("\(item.ayahs)", language: language)
                                Button {
                                    store.filterRootByLemmaId(item.id, lemmaText: lemma)
                                } label: {
                                    Text("\(lemma) (\(itemDigits))")
                                        .font(BayaanFont.ui(size: 13, weight: .semibold, language: .ar))
                                        .foregroundStyle(selected ? themeSpec.text : themeSpec.textSecondary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(
                                            selected ? themeSpec.text.opacity(0.15) : themeSpec.text.opacity(0.06),
                                            in: Capsule()
                                        )
                                        .bayaanPointerHover(cornerRadius: 16)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .environment(\.layoutDirection, .rightToLeft)
            }

            // Ranked Verse Occurrences from Rust `searchQuran`
            if store.rootSearchHits.isEmpty {
                EmptyStudyStateCard(
                    title: tr("sheets:verseActions.rootSearch", en: "Root search", ar: "البحث بالجذر"),
                    message: BayaanPlayerStudyL10n.tWith(
                        "reader:quranSearch.noRoot",
                        params: [TranslationParam(key: "root", value: rootText)],
                        engine: store.engine,
                        language: language,
                        en: "No root “{{root}}” in the Quran",
                        ar: "لا يوجد الجذر «{{root}}» في القرآن"
                    ),
                    themeSpec: themeSpec
                )
            } else {
                let hitsHeader = BayaanPlayerStudyL10n.tPlural(
                    "reader:quranSearch.ayahCount",
                    count: store.rootSearchHits.count,
                    engine: store.engine,
                    language: language,
                    enOne: "{{count}} ayah",
                    enOther: "{{count}} ayahs",
                    arOne: "آية واحدة",
                    arTwo: "آيتان",
                    arFew: "{{count}} آيات",
                    arMany: "{{count}} آية",
                    arOther: "{{count}} آية"
                )
                Text(language == .ar ? hitsHeader : hitsHeader.uppercased())
                    .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(1.1, for: language))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.70))

                ForEach(store.rootSearchHits) { hit in
                    let surahName = store.surahs.first { $0.id == hit.verseKey.surah }
                        .map { M5Formatting.surahDisplayName($0, language: language) }
                        ?? BayaanPlayerStudyL10n.surahNumberLabel(hit.verseKey.surah, engine: store.engine, language: language)
                    let keyDigits = ListeningFormatting.localizeDigits(hit.verseKey.keyString, language: language)
                    let label = store.rewayah == .hafs
                        ? "\(surahName) \(keyDigits)"
                        : "\(surahName) \(keyDigits) · \(hafsShort)"
                    Button {
                        onJumpToVerse(hit.verseKey)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(label)
                                    .font(BayaanFont.ui(size: 13.5, weight: .semibold, language: language))
                                    .foregroundStyle(themeSpec.text)
                                Spacer()
                                Image(systemName: "arrow.forward")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(themeSpec.textSecondary)
                            }
                            if !hit.arabicSnippet.isEmpty {
                                Text(hit.arabicSnippet)
                                    .font(MushafFontLoader.shared.arabicReadingFont(size: 18))
                                    .foregroundStyle(themeSpec.textSecondary)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .environment(\.layoutDirection, .rightToLeft)
                            }
                            if !hit.translationSnippet.isEmpty {
                                Text(hit.translationSnippet)
                                    .font(BayaanFont.ui(size: 12.5, weight: .regular, language: language))
                                    .foregroundStyle(themeSpec.textSecondary.opacity(0.85))
                                    .lineLimit(2)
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
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("root_search_screen")
    }
}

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
            VStack(alignment: .leading, spacing: 10) {
                Text("\(titleLabel) (\(countDigits))")
                    .font(BayaanFont.ui(size: 13, weight: .bold, language: language))
                    .foregroundStyle(themeSpec.text)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ForEach(entries) { entry in
                    let isLong = entry.gloss.count > longGharibGlossLimit
                    let isOpen = expandedIds.contains(entry.id)
                    let displayGloss = (isLong && !isOpen)
                        ? String(entry.gloss.prefix(longGharibGlossLimit)) + "…"
                        : entry.gloss

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("«\(entry.headword)»")
                                .font(MushafFontLoader.shared.arabicReadingFont(size: CGFloat(22 * min(max(0.85, fontScale), 1.4)), weight: .bold))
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
                                    .font(BayaanFont.ui(size: 10.5, weight: .medium, language: language))
                                    .foregroundStyle(themeSpec.textSecondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(themeSpec.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                        }

                        Text(displayGloss)
                            .font(BayaanFont.ui(size: CGFloat(15 * min(max(0.85, fontScale), 1.4)), weight: .regular, language: .ar))
                            .foregroundStyle(themeSpec.text)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if !entry.note.isEmpty {
                            Text(entry.note)
                                .font(BayaanFont.ui(size: 13.5, weight: .regular, language: .ar))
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
                            .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                            .foregroundStyle(themeSpec.text)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .bayaanPointerHover(cornerRadius: 6)
                        }

                        if let src = sourcesById[entry.sourceId] {
                            Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)
                            Text("\(src.nameAr) — \(src.authorAr)")
                                .font(BayaanFont.ui(size: 11.5, weight: .regular, language: .ar))
                                .foregroundStyle(themeSpec.textSecondary.opacity(0.72))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                    )
                    .environment(\.layoutDirection, .rightToLeft)
                }
            }
        }
    }
}

// MARK: - 5. Rasm al-Uthmani (الرسم العثماني)

public struct RasmStudyView: View {
    @Environment(\.bayaanLanguage) private var language

    public let bundle: WordStudyBundleModel?
    public let themeSpec: MushafReadingThemeSpec
    public let fontScale: Float
    public let engine: (any BayaanEngineProtocol)?

    public init(
        bundle: WordStudyBundleModel?,
        themeSpec: MushafReadingThemeSpec,
        fontScale: Float,
        engine: (any BayaanEngineProtocol)? = nil
    ) {
        self.bundle = bundle
        self.themeSpec = themeSpec
        self.fontScale = fontScale
        self.engine = engine
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    public var body: some View {
        let shownNotes = bundle?.rasmNotes.filter { $0.basis.isShown } ?? []
        let titleLabel = tr("sheets:wordStudy.rasm.title", en: "Rasm", ar: "الرسم")
        let mushafLabel = tr("sheets:wordStudy.rasm.uthmani", en: "Mushaf", ar: "العثماني")
        let standardLabel = tr("sheets:wordStudy.rasm.imlaei", en: "Standard", ar: "الإملائي")

        if shownNotes.isEmpty {
            EmptyStudyStateCard(
                title: titleLabel,
                message: tr("common:status.empty", en: "Nothing here yet", ar: "لا يوجد شيء هنا بعد"),
                themeSpec: themeSpec
            )
        } else {
            let countDigits = ListeningFormatting.localizeDigits("\(shownNotes.count)", language: language)
            VStack(alignment: .leading, spacing: 10) {
                Text("\(titleLabel) (\(countDigits))")
                    .font(BayaanFont.ui(size: 13, weight: .bold, language: language))
                    .foregroundStyle(themeSpec.text)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ForEach(shownNotes) { note in
                    let rangeDigits = note.wordTo > note.wordFrom
                        ? ListeningFormatting.localizeDigits("\(note.wordFrom)–\(note.wordTo)", language: language)
                        : ListeningFormatting.localizeDigits("\(note.wordFrom)", language: language)
                    let wordBadge = BayaanPlayerStudyL10n.tWith(
                        "sheets:irab.wordN",
                        params: [TranslationParam(key: "n", value: rangeDigits)],
                        engine: engine,
                        language: language,
                        en: "word {{n}}",
                        ar: "الكلمة {{n}}"
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(note.kind.localizedLabel(engine: engine, language: language))
                                .font(BayaanFont.ui(size: 11.5, weight: .semibold, language: language))
                                .foregroundStyle(themeSpec.text)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(themeSpec.text.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            Spacer()
                            Text(wordBadge)
                                .font(BayaanFont.ui(size: 11.5, weight: .regular, language: language))
                                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                        }

                        HStack {
                            Text(note.mushaf)
                                .font(MushafFontLoader.shared.arabicReadingFont(size: CGFloat(22 * min(max(0.85, fontScale), 1.4))))
                                .foregroundStyle(themeSpec.text)
                            Spacer()
                            Text(mushafLabel)
                                .font(BayaanFont.ui(size: 12, weight: .regular, language: language))
                                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                        }

                        Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1)

                        HStack {
                            Text(note.standard.isEmpty ? note.imlaei : note.standard)
                                .font(MushafFontLoader.shared.arabicReadingFont(size: CGFloat(20 * min(max(0.85, fontScale), 1.4))))
                                .foregroundStyle(themeSpec.text)
                            Spacer()
                            Text(standardLabel)
                                .font(BayaanFont.ui(size: 12, weight: .regular, language: language))
                                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                        }

                        Text(note.localizedExplanation(engine: engine, language: language))
                            .font(BayaanFont.ui(size: 13, weight: .regular, language: language))
                            .foregroundStyle(themeSpec.textSecondary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                    )
                    .environment(\.layoutDirection, .rightToLeft)
                }
            }
        }
    }
}

// MARK: - 6. Ayah Themes (موضوعات الآيات)

public struct AyahThemesStudyView: View {
    @Environment(\.bayaanLanguage) private var language

    public let themeInfo: AyahThemeInfo?
    public let surahs: [SurahMeta]
    public let themeSpec: MushafReadingThemeSpec
    public let engine: (any BayaanEngineProtocol)?
    public let onJumpToVerse: (VerseKey) -> Void

    public init(
        themeInfo: AyahThemeInfo?,
        surahs: [SurahMeta],
        themeSpec: MushafReadingThemeSpec,
        engine: (any BayaanEngineProtocol)? = nil,
        onJumpToVerse: @escaping (VerseKey) -> Void
    ) {
        self.themeInfo = themeInfo
        self.surahs = surahs
        self.themeSpec = themeSpec
        self.engine = engine
        self.onJumpToVerse = onJumpToVerse
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    public var body: some View {
        if let themeInfo, !themeInfo.themeTitle.isEmpty {
            let surahName = surahs.first { $0.id == themeInfo.surahId }
                .map { M5Formatting.surahDisplayName($0, language: language) }
                ?? BayaanPlayerStudyL10n.surahNumberLabel(themeInfo.surahId, engine: engine, language: language)
            let relatedHeading = tr("sheets:verseActions.similarVerses", en: "Similar Verses", ar: "آيات متشابهة")

            VStack(alignment: .leading, spacing: 12) {
                Text(themeInfo.themeTitle)
                    .font(BayaanFont.ui(size: 17, weight: .bold, language: language))
                    .foregroundStyle(themeSpec.text)

                if !themeInfo.summary.isEmpty {
                    Text(themeInfo.summary)
                        .font(BayaanFont.ui(size: 14, weight: .regular, language: language))
                        .foregroundStyle(themeSpec.textSecondary)
                }

                if !themeInfo.tags.isEmpty {
                    RtlFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                        ForEach(themeInfo.tags, id: \.self) { tag in
                            Text("#\(tag)")
                                .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                                .foregroundStyle(themeSpec.text)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(themeSpec.text.opacity(0.08), in: Capsule())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
                }

                VStack(spacing: 0) {
                    infoRow(label: tr("common:terms.surah", en: "Surah", ar: "سورة"), value: surahName)
                    Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1).padding(.horizontal, 14)
                    infoRow(
                        label: tr("sheets:themeContent.passage", en: "Passage", ar: "المقطع"),
                        value: ListeningFormatting.localizeDigits(themeInfo.passageRangeLabel, language: language)
                    )
                    Rectangle().fill(themeSpec.text.opacity(0.06)).frame(height: 1).padding(.horizontal, 14)
                    infoRow(
                        label: tr("sheets:themeContent.verses", en: "Verses", ar: "الآيات"),
                        value: ListeningFormatting.localizeDigits("\(themeInfo.verseCount)", language: language)
                    )
                }
                .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                )

                if !themeInfo.relatedVerses.isEmpty {
                    Text(language == .ar ? relatedHeading : relatedHeading.uppercased())
                        .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: language))
                        .tracking(BayaanTypographyRegistry.safeTracking(1.2, for: language))
                        .foregroundStyle(themeSpec.textSecondary.opacity(0.70))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(themeInfo.relatedVerses) { vk in
                                let targetName = surahs.first { $0.id == vk.surah }
                                    .map { M5Formatting.surahDisplayName($0, language: language) }
                                    ?? BayaanPlayerStudyL10n.surahNumberLabel(vk.surah, engine: engine, language: language)
                                let keyDigits = ListeningFormatting.localizeDigits(vk.keyString, language: language)
                                Button {
                                    onJumpToVerse(vk)
                                } label: {
                                    HStack(spacing: 5) {
                                        Text("\(targetName) \(keyDigits)")
                                            .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: language))
                                            .foregroundStyle(themeSpec.text)
                                        Image(systemName: "arrow.forward")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(themeSpec.textSecondary)
                                    }
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(themeSpec.text.opacity(0.06), lineWidth: 1))
                                    .bayaanPointerHover(cornerRadius: 10)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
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
