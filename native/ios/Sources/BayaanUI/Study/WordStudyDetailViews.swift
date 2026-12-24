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

// MARK: - 3. Root Search View (`origin/develop` RootSearchContent.tsx)

/// Root Search drill-in opened from a WordCard Morphology root chip.
/// Powered by Rust `searchRoot`, `searchRootById`, `searchAllRoots`, and `searchRootLemmas`.
public struct RootSearchStudyView: View {
    @Environment(\.bayaanLanguage) private var language

    @Bindable public var store: VerseStudyStore
    public let searchState: RootSearchState
    public let themeSpec: MushafReadingThemeSpec
    public let onJumpToVerse: (VerseKey) -> Void
    /// Opens an ayah on the words of the root (their 1-based positions); without it, `onJumpToVerse`
    /// opens the ayah alone.
    public let onOpenHit: ((VerseKey, [UInt32]) -> Void)?

    @State private var paging = RootSearchPaging()
    @State private var verseUnits = SearchVerseUnits()

    public init(
        store: VerseStudyStore,
        searchState: RootSearchState = .done,
        themeSpec: MushafReadingThemeSpec,
        onJumpToVerse: @escaping (VerseKey) -> Void,
        onOpenHit: ((VerseKey, [UInt32]) -> Void)? = nil
    ) {
        self.store = store
        self.searchState = searchState
        self.themeSpec = themeSpec
        self.onJumpToVerse = onJumpToVerse
        self.onOpenHit = onOpenHit
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: store.engine, language: language, en: en, ar: ar)
    }

    public var body: some View {
        let rootText = store.rootTarget?.root ?? store.matchedRoot?.root ?? ""
        let rootKeyword = tr("reader:quranSearch.rootKeyword", en: "root", ar: "جذر")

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

            // The root's ayahs in mushaf order
            if searchState == .searching {
                searchingRow
            } else if searchState == .failed {
                EmptyStudyStateCard(
                    title: tr("sheets:verseActions.rootSearch", en: "Root search", ar: "البحث بالجذر"),
                    message: tr(
                        "reader:quranSearch.loadFailed",
                        en: "Couldn't search the Quran text.",
                        ar: "تعذّر البحث في نص القرآن."
                    ),
                    themeSpec: themeSpec
                )
            } else if store.rootSearchHits.isEmpty {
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

                let query = pagingQuery
                let shown = paging.shown(of: store.rootSearchHits.count, for: query)
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(store.rootSearchHits.prefix(shown)) { hit in
                        hitCard(hit)
                    }
                }
                showMoreButton(
                    count: paging.nextPage(of: store.rootSearchHits.count, for: query),
                    query: query
                )
            }
        }
        .onChange(of: pagingQuery) {
            // Coming back to an earlier form also starts at the first page.
            paging = RootSearchPaging()
        }
        .task(id: unitsRequest) {
            await loadVerseUnits(unitsRequest)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("root_search_screen")
    }

    private var pagingQuery: RootSearchPaging.Query {
        RootSearchPaging.Query(
            root: store.rootTarget?.root ?? store.matchedRoot?.root ?? "",
            lemmaId: store.selectedRootLemmaId,
            lemma: store.selectedRootLemma
        )
    }

    private var searchingRow: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(tr("reader:quranSearch.searching", en: "Searching the Quran…", ar: "جارٍ البحث في القرآن…"))
                .font(BayaanFont.ui(size: 13, weight: .regular, language: language))
                .foregroundStyle(themeSpec.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("root_search_loading")
    }

    @ViewBuilder
    private func showMoreButton(count: Int, query: RootSearchPaging.Query) -> some View {
        if count > 0 {
            let label = BayaanPlayerStudyL10n.tPlural(
                "reader:quranSearch.showMore",
                count: count,
                engine: store.engine,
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
                paging.showMore(for: query)
            } label: {
                Text(label)
                    .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: language))
                    .foregroundStyle(themeSpec.text)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .bayaanPointerHover(cornerRadius: 10)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("root_search_show_more")
        }
    }

    /// The ayah as the sheet's mushaf numbers it: the verse holding the first word of the root, or the
    /// Hafs verse, saying so, while the verses load and where none holds the word (`hitLabel`).
    private func verseLabel(_ hit: SearchHit) -> String {
        let surah = hit.verseKey.surah
        let surahName = store.surahs.first { $0.id == surah }
            .map { M5Formatting.surahDisplayName($0, language: language) }
            ?? BayaanPlayerStudyL10n.surahNumberLabel(surah, engine: store.engine, language: language)
        let reference = MushafSearchVerses.hitReference(
            verseKey: hit.verseKey,
            position: hit.matchedPositions.first ?? 1,
            rewayah: store.rewayah,
            units: verseUnits.units(forSurah: surah, rewayah: store.rewayah)
        )
        let verse = "\(surahName) \(ListeningFormatting.localizeDigits(reference.key, language: language))"
        guard let rewayah = reference.rewayah else { return verse }
        let short = BayaanPlayerStudyL10n.shortRewayah(rewayah, engine: store.engine, language: language)
        return "\(verse) · \(short)"
    }

    /// The surahs of the ayahs on screen.
    private var unitsRequest: SearchVerseUnits.Request {
        let shown = paging.shown(of: store.rootSearchHits.count, for: pagingQuery)
        return SearchVerseUnits.Request(
            rewayah: store.rewayah,
            surahs: store.rootSearchHits.prefix(shown).map(\.verseKey.surah)
        )
    }

    private func loadVerseUnits(_ request: SearchVerseUnits.Request) async {
        let missing = verseUnits.missing(from: request)
        guard !missing.isEmpty else { return }
        let engine = store.engine
        let rewayah = request.rewayah
        let loaded = await Task.detached(priority: .userInitiated) { () -> [UInt16: [VerseUnitModel]] in
            var bySurah: [UInt16: [VerseUnitModel]] = [:]
            for surah in missing {
                bySurah[surah] = (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
            }
            return bySurah
        }.value
        guard !Task.isCancelled else { return }
        verseUnits.add(loaded, rewayah: rewayah)
    }

    private func openHit(_ hit: SearchHit) {
        if let onOpenHit {
            onOpenHit(hit.verseKey, hit.matchedPositions)
        } else {
            onJumpToVerse(hit.verseKey)
        }
    }

    /// The ayah with the words of the root tinted, cut to 20 words around them as in the Quran search results.
    private func markedSnippet(_ hit: SearchHit) -> AttributedString {
        let snippet = hit.verseSnippet
        var result = AttributedString(snippet.text)
        let ranges = QuranSnippetWords.highlightRanges(
            in: snippet.text,
            verseKey: hit.verseKey,
            positions: snippet.matchedPositions
        )
        for range in ranges {
            if let start = AttributedString.Index(range.lowerBound, within: result),
               let end = AttributedString.Index(range.upperBound, within: result)
            {
                result[start..<end].backgroundColor = themeSpec.searchFlashFill
            }
        }
        if snippet.cutStart { result = AttributedString("… ") + result }
        if snippet.cutEnd { result += AttributedString(" …") }
        return result
    }

    private func hitCard(_ hit: SearchHit) -> some View {
        Button {
            openHit(hit)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(verseLabel(hit))
                        .font(BayaanFont.ui(size: 13.5, weight: .semibold, language: language))
                        .foregroundStyle(themeSpec.text)
                    Spacer()
                    Image(systemName: "arrow.forward")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(themeSpec.textSecondary)
                }
                hitTexts(hit)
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

    @ViewBuilder
    private func hitTexts(_ hit: SearchHit) -> some View {
        if !hit.arabicSnippet.isEmpty {
            Text(markedSnippet(hit))
                .font(MushafFontLoader.shared.digitalKhattReadingFont(for: .dkV2, rewayah: .hafs, size: 18))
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
        .font(BayaanFont.ui(size: 11, weight: .regular, language: language))
        .foregroundStyle(themeSpec.textSecondary.opacity(0.72))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 5. Rasm al-Uthmani (الرسم العثماني)

public struct RasmStudyView: View {
    @Environment(\.bayaanLanguage) private var language

    public let bundle: WordStudyBundleModel?
    /// The verse's words: the Mushaf row is left out without them.
    public let words: [WbwWord]
    public let themeSpec: MushafReadingThemeSpec
    public let fontScale: Float
    public let engine: (any BayaanEngineProtocol)?

    public init(
        bundle: WordStudyBundleModel?,
        words: [WbwWord] = [],
        themeSpec: MushafReadingThemeSpec,
        fontScale: Float,
        engine: (any BayaanEngineProtocol)? = nil
    ) {
        self.bundle = bundle
        self.words = words
        self.themeSpec = themeSpec
        self.fontScale = fontScale
        self.engine = engine
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    public var body: some View {
        let units = RasmWordUnit.units(from: bundle?.rasmNotes ?? [])
        let titleLabel = tr("sheets:wordStudy.rasm.title", en: "Rasm", ar: "الرسم")

        if units.isEmpty {
            EmptyStudyStateCard(
                title: titleLabel,
                message: tr("common:status.empty", en: "Nothing here yet", ar: "لا يوجد شيء هنا بعد"),
                themeSpec: themeSpec
            )
        } else {
            let countDigits = ListeningFormatting.localizeDigits("\(units.count)", language: language)
            VStack(alignment: .leading, spacing: 10) {
                Text("\(titleLabel) (\(countDigits))")
                    .font(BayaanFont.ui(size: 13, weight: .bold, language: language))
                    .foregroundStyle(themeSpec.text)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ForEach(units, id: \.self) { unit in
                    let rangeDigits = unit.wordTo > unit.wordFrom
                        ? ListeningFormatting.localizeDigits("\(unit.wordFrom)–\(unit.wordTo)", language: language)
                        : ListeningFormatting.localizeDigits("\(unit.wordFrom)", language: language)
                    let wordBadge = BayaanPlayerStudyL10n.tWith(
                        "sheets:irab.wordN",
                        params: [TranslationParam(key: "n", value: rangeDigits)],
                        engine: engine,
                        language: language,
                        en: "word {{n}}",
                        ar: "الكلمة {{n}}"
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        Text(wordBadge)
                            .font(BayaanFont.ui(size: 11.5, weight: .regular, language: language))
                            .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                        RasmUnitView(
                            unit: unit,
                            mushafText: unit.mushafText(in: words),
                            arabicSize: CGFloat(22 * min(max(0.85, fontScale), 1.4)),
                            language: language,
                            themeSpec: themeSpec,
                            engine: engine
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                    )
                }
            }
        }
    }
}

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
