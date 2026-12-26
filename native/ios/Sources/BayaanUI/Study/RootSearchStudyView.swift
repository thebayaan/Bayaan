import BayaanCoreModels
import SwiftUI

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

        VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
            // Root Summary Header
            VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                HStack {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                        Text(language == .ar ? rootKeyword : rootKeyword.uppercased())
                            .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .semibold, language: language))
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
                                arTwo: "آيتين",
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
                                .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .medium, language: language))
                                .foregroundStyle(themeSpec.textSecondary)
                        }
                    }
                    Spacer()
                    Text(rootText)
                        .font(MushafFontLoader.shared.arabicReadingFont(size: BayaanScale.ms(26), weight: .bold))
                        .foregroundStyle(themeSpec.text)
                        .environment(\.layoutDirection, .rightToLeft)
                }

                if store.rewayah != .hafs {
                    Text(tr("reader:quranSearch.hafsNote", en: "Searched in the Hafs text", ar: "البحث في نص رواية حفص"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: language))
                        .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                }
            }
            .padding(BayaanScale.ms(14))
            .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
            )

            // Lemma filter chips
            if !store.rootLemmas.isEmpty {
                let allFormsLabel = RootLemmaChipText.allForms(
                    tr("reader:quranSearch.allForms", en: "All forms", ar: "كل الصيغ"),
                    root: store.matchedRoot,
                    lemmas: store.rootLemmas,
                    language: language
                )

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: BayaanScale.ms(8)) {
                        let isAllSelected = store.selectedRootLemmaId == nil && store.selectedRootLemma == nil
                        Button {
                            store.filterRootByLemmaId(nil, lemmaText: nil)
                        } label: {
                            Text(allFormsLabel)
                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                .foregroundStyle(isAllSelected ? themeSpec.text : themeSpec.textSecondary)
                                .padding(.horizontal, BayaanScale.ms(12))
                                .padding(.vertical, BayaanScale.ms(6))
                                .background(
                                    isAllSelected ? themeSpec.text.opacity(0.15) : themeSpec.text.opacity(0.06),
                                    in: Capsule()
                                )
                                .bayaanPointerHover(cornerRadius: BayaanScale.ms(16))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isAllSelected ? .isSelected : [])

                        ForEach(store.rootLemmas) { item in
                            lemmaChip(item)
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
                    .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: language))
                    .tracking(BayaanTypographyRegistry.safeTracking(1.1, for: language))
                    .foregroundStyle(themeSpec.textSecondary.opacity(0.70))

                let query = pagingQuery
                let shown = paging.shown(of: store.rootSearchHits.count, for: query)
                LazyVStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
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

    /// One form of the root, or the root's words without a lemma ("Other forms").
    private func lemmaChip(_ item: QuranRootLemmaModel) -> some View {
        let lemma = item.lemma.flatMap { $0.isEmpty ? nil : $0 }
        let selected = store.selectedRootLemmaId == item.id || (lemma != nil && store.selectedRootLemma == lemma)
        let label = RootLemmaChipText.lemma(
            lemma,
            otherForms: tr("reader:quranSearch.otherForms", en: "Other forms", ar: "صيغ أخرى"),
            words: item.words,
            language: language
        )
        return Button {
            store.filterRootByLemmaId(item.id, lemmaText: lemma)
        } label: {
            Text(label)
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: lemma == nil ? language : .ar))
                .foregroundStyle(selected ? themeSpec.text : themeSpec.textSecondary)
                .padding(.horizontal, BayaanScale.ms(12))
                .padding(.vertical, BayaanScale.ms(6))
                .background(
                    selected ? themeSpec.text.opacity(0.15) : themeSpec.text.opacity(0.06),
                    in: Capsule()
                )
                .bayaanPointerHover(cornerRadius: BayaanScale.ms(16))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var searchingRow: some View {
        HStack(spacing: BayaanScale.ms(8)) {
            ProgressView()
                .controlSize(.small)
            Text(tr("reader:quranSearch.searching", en: "Searching the Quran…", ar: "جارٍ البحث في القرآن…"))
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                .foregroundStyle(themeSpec.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(BayaanScale.ms(20))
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
                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: language))
                    .foregroundStyle(themeSpec.text)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.ms(8))
                    .bayaanPointerHover(cornerRadius: BayaanScale.ms(10))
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
            VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                HStack {
                    Text(verseLabel(hit))
                        .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: language))
                        .foregroundStyle(themeSpec.text)
                    Spacer()
                    Image(systemName: "arrow.forward")
                        .font(.system(size: BayaanScale.ms(11.5), weight: .semibold))
                        .foregroundStyle(themeSpec.textSecondary)
                }
                hitTexts(hit)
            }
            .padding(BayaanScale.ms(14))
            .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
            )
            .bayaanPointerHover(cornerRadius: BayaanScale.ms(12))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func hitTexts(_ hit: SearchHit) -> some View {
        if !hit.arabicSnippet.isEmpty {
            Text(markedSnippet(hit))
                .font(MushafFontLoader.shared.digitalKhattReadingFont(for: .dkV2, rewayah: .hafs, size: BayaanScale.ms(18)))
                .foregroundStyle(themeSpec.textSecondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .rightToLeft)
        }
        if !hit.translationSnippet.isEmpty {
            Text(hit.translationSnippet)
                .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .regular, language: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.85))
                .lineLimit(2)
        }
    }
}
