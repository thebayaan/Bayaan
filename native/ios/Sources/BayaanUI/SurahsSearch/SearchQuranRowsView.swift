import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Search Constants (`develop-ref/components/search/quran/quranResultRows.ts`)

public enum M5SearchLayoutConstants {
    public static let quranPageSize: Int = 30
    public static let tabletTwoColMinWidth: CGFloat = 900
    public static let tabletMaxAyahWidth: CGFloat = 680
}

// MARK: - Reciter Search / Recent Row (`develop-ref/components/ReciterItem.tsx` 1:1)

/// Exact 1:1 port of `ReciterItem.tsx`:
/// `ms(50)` circular avatar (`marginEnd: ms(12)`), `ms(14)` SemiBold localized reciter name,
/// `ms(12)` Regular rewayat subtitle + optional `M5FollowAlongBadge`, `paddingV: ms(8), paddingH: ms(18)`.
public struct ReciterItemRowView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let reciter: CatalogReciter
    public let engine: any BayaanEngineProtocol
    public let accessibilityIdPrefix: String
    public var onRemove: (() -> Void)?

    public init(
        reciter: CatalogReciter,
        engine: any BayaanEngineProtocol,
        accessibilityIdPrefix: String = "search_reciter_row",
        onRemove: (() -> Void)? = nil
    ) {
        self.reciter = reciter
        self.engine = engine
        self.accessibilityIdPrefix = accessibilityIdPrefix
        self.onRemove = onRemove
    }

    public var body: some View {
        let displayName = M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
        let subtitle = M5Formatting.reciterRewayatSubtitle(reciter, engine: engine, language: language)

        HStack(spacing: 0) {
            ReciterAvatarView(
                name: reciter.name,
                imageUrl: reciter.imageUrl,
                size: BayaanScale.ms(50)
            )
            .padding(.trailing, BayaanScale.ms(12))

            VStack(alignment: .leading, spacing: BayaanScale.ms(1)) {
                Text(displayName)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)

                HStack(spacing: BayaanScale.ms(6)) {
                    Text(subtitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)

                    if reciter.hasFollowAlongTimestamps {
                        M5FollowAlongBadge(compact: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let onRemove {
                Button(action: onRemove) {
                    M5FeatherIconView(.x, size: BayaanScale.ms(15), color: theme.textSecondary.opacity(0.65))
                        .frame(width: BayaanScale.ms(32), height: BayaanScale.ms(32))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(language == .ar ? "إزالة" : "Remove")
                .accessibilityIdentifier("\(accessibilityIdPrefix)_remove_\(reciter.id)")
            }
        }
        .padding(.vertical, BayaanScale.ms(8))
        .padding(.horizontal, BayaanScale.ms(18))
        .bayaanPointerHover(cornerRadius: BayaanScale.ms(10))
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(displayName), \(subtitle)")
        .accessibilityIdentifier("\(accessibilityIdPrefix)_\(reciter.id)")
    }
}

// MARK: - Recent Verse Row (`develop-ref/components/search/quran/RecentVerseRow.tsx` 1:1)

/// Exact 1:1 port of `RecentVerseRow.tsx`:
/// `ms(60) × ms(45)` leading container with Feather `book-open` `@ms(20)`, `ms(13)` Bold reference title.
public struct RecentVerseRowView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let item: RecentSearchItemModel
    public let engine: any BayaanEngineProtocol
    /// The rewayah in the mushaf, whose verse the row names.
    public let rewayah: RewayahId
    public let onPress: () -> Void
    public let onRemove: (() -> Void)?

    @State private var units: [VerseUnitModel] = []

    public init(
        item: RecentSearchItemModel,
        engine: any BayaanEngineProtocol,
        rewayah: RewayahId = .hafs,
        onPress: @escaping () -> Void,
        onRemove: (() -> Void)? = nil
    ) {
        self.item = item
        self.engine = engine
        self.rewayah = rewayah
        self.onPress = onPress
        self.onRemove = onRemove
    }

    private var formattedTitle: String {
        if let key = try? VerseKey.parse(item.targetId),
           let surah = try? engine.surah(number: key.surah) {
            return M5Formatting.verseLabel(
                surahName: M5Formatting.surahDisplayName(surah, language: language),
                hafsKey: key,
                positions: item.positions,
                rewayah: rewayah,
                // Units of the rewayah shown before must not name a verse of this one.
                units: units.first?.rewayah == rewayah ? units : [],
                engine: engine,
                language: language
            )
        }
        // Rows saved earlier hold the ayah's text as their label, which is no title.
        return item.targetId
    }

    private func loadUnits() async {
        guard let surah = (try? VerseKey.parse(item.targetId))?.surah else { return }
        let loaded = await M5Formatting.loadVerseUnits(rewayah: rewayah, surahs: [surah], engine: engine)
        guard !Task.isCancelled else { return }
        units = loaded[surah] ?? []
    }

    private var openZone: some View {
        HStack(spacing: 0) {
            ZStack {
                M5FeatherIconView(.bookOpen, size: BayaanScale.ms(20), color: theme.text)
            }
            .frame(width: BayaanScale.ms(60), height: BayaanScale.ms(45))
            .padding(.trailing, BayaanScale.ms(4))

            Text(formattedTitle)
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .bold, language: language))
                .foregroundStyle(theme.text)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(formattedTitle)
        .accessibilityHint(QuranResultCopy.hitHint(engine: engine, language: language))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onPress() }
        .accessibilityIdentifier("search_recent_verse_\(item.targetId)")
    }

    public var body: some View {
        HStack(spacing: 0) {
            openZone

            if let onRemove {
                Button(action: onRemove) {
                    M5FeatherIconView(.x, size: BayaanScale.ms(15), color: theme.textSecondary.opacity(0.65))
                        .frame(width: BayaanScale.ms(32), height: BayaanScale.ms(32))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(language == .ar ? "إزالة" : "Remove")
                .accessibilityIdentifier("search_recent_remove_verse_\(item.targetId)")
            }
        }
        .padding(.vertical, BayaanScale.ms(9))
        .padding(.leading, BayaanScale.ms(10))
        .padding(.trailing, BayaanScale.ms(14))
        .bayaanPointerHover(cornerRadius: BayaanScale.ms(10))
        .contentShape(Rectangle())
        .onTapGesture(perform: onPress)
        .task(id: "\(rewayah.rawValue)|\(item.targetId)") { await loadUnits() }
    }
}

// MARK: - Quran Verse Hit Row (`develop-ref/components/search/quran/VerseHitRow.tsx` 1:1)

/// Maps the words of a `SearchHit.arabicSnippet` to the 1-based word positions Rust reports.
enum QuranSnippetWords {
    /// Ranges of the words at `positions`, where `firstPosition` is the position of the snippet's first word.
    static func highlightRanges(
        in snippet: String,
        verseKey: VerseKey,
        positions: [UInt32],
        firstPosition: UInt32 = 1
    ) -> [Range<String.Index>] {
        let matched = Set(positions)
        guard !matched.isEmpty else { return [] }
        return wordRanges(in: snippet, verseKey: verseKey).enumerated().compactMap { index, range in
            matched.contains(firstPosition + UInt32(index)) ? range : nil
        }
    }

    private static func wordRanges(in snippet: String, verseKey: VerseKey) -> [Range<String.Index>] {
        var ranges = snippet.split(whereSeparator: \.isWhitespace).map { $0.startIndex ..< $0.endIndex }
        // 37:130 word 3 (إِلْ يَاسِينَ) is the only Digital Khatt word that holds a space.
        if verseKey.surah == 37, verseKey.ayah == 130, ranges.count == 4 {
            let last = ranges.removeLast()
            ranges[2] = ranges[2].lowerBound ..< last.upperBound
        }
        return ranges
    }
}

/// Exact 1:1 port of `VerseHitRow.tsx`:
/// Renders verse reference (`SurahName S:A`) + match-count badge, RTL Digital Khatt Arabic text at `@ms(22)`
/// with matched-term highlight fill (`theme.text @ 0.22/0.25`), and optional translation snippet.
public struct QuranVerseHitRowView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let hit: SearchHit
    public let engine: any BayaanEngineProtocol
    public let renderer: MushafRenderer
    /// The verse as the surface names it; `nil` shows the surah name and `S:A`.
    public let label: String?
    public let onPress: () -> Void

    public init(
        hit: SearchHit,
        engine: any BayaanEngineProtocol,
        renderer: MushafRenderer = .dkV2,
        label: String? = nil,
        onPress: @escaping () -> Void
    ) {
        self.hit = hit
        self.engine = engine
        self.renderer = renderer
        self.label = label
        self.onPress = onPress
    }

    private var surahTitle: String {
        if let surah = try? engine.surah(number: hit.verseKey.surah) {
            return M5Formatting.surahDisplayName(surah, language: language)
        }
        return language == .ar
            ? "سورة \(M5Formatting.formatInt(Int(hit.verseKey.surah), engine: engine))"
            : "Surah \(hit.verseKey.surah)"
    }

    private var formattedRef: String {
        if let label { return label }
        let s = M5Formatting.formatInt(Int(hit.verseKey.surah), engine: engine)
        let a = M5Formatting.formatInt(Int(hit.verseKey.ayah), engine: engine)
        return "\(surahTitle) \(s):\(a)"
    }

    /// Badge text (`quranSearch.matchCount`), shown only when the ayah matches more than once.
    static func matchCountBadge(
        count: Int,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String? {
        guard count > 1 else { return nil }
        return QuranResultCopy.matchCount(count, engine: engine, language: language)
    }

    @ViewBuilder
    private var matchCountBadgeView: some View {
        if let badge = Self.matchCountBadge(count: hit.matches.count, engine: engine, language: language) {
            Text(badge)
                .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                .foregroundStyle(theme.text)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, BayaanScale.ms(8))
                .padding(.vertical, BayaanScale.ms(2))
                .background(
                    theme.text.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                )
        }
    }

    // Inside the right-to-left environment `.leading` is the right edge.
    private var arabicText: some View {
        Text(snippetText(hit.verseSnippet))
            .font(
                MushafFontLoader.shared.digitalKhattReadingFont(
                    for: renderer,
                    rewayah: .hafs,
                    size: BayaanScale.ms(22)
                )
            )
            .lineSpacing(BayaanScale.ms(6))
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, .rightToLeft)
    }

    public var body: some View {
        Button(action: onPress) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                HStack(alignment: .center) {
                    Text(formattedRef)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)

                    Spacer()

                    matchCountBadgeView
                }

                if !hit.arabicSnippet.isEmpty {
                    arabicText
                }

                let translation = hit.translationSnippet.trimmingCharacters(in: .whitespacesAndNewlines)
                if !translation.isEmpty && language != .ar {
                    Text(translation)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                }
            }
            .padding(.horizontal, BayaanScale.ms(18))
            .padding(.vertical, BayaanScale.ms(12))
            .bayaanPointerHover(cornerRadius: BayaanScale.ms(10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.border.opacity(0.10))
                .frame(height: 0.5)
                .padding(.horizontal, BayaanScale.ms(18))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(formattedRef), \(hit.verseSnippet.text)")
        .accessibilityIdentifier("search_verse_hit_\(hit.verseKey.keyString)")
    }

    /// The words around the first match, with "…" where the ayah was cut.
    private func snippetText(_ snippet: SearchVerseSnippetModel) -> AttributedString {
        var ellipsis = AttributedString("…")
        ellipsis.font = BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language)
        ellipsis.foregroundColor = theme.textSecondary.opacity(0.8)
        let space = AttributedString(" ")
        var line = tintedWords(snippet)
        if snippet.cutStart { line = ellipsis + space + line }
        if snippet.cutEnd { line = line + space + ellipsis }
        return line
    }

    private func tintedWords(_ snippet: SearchVerseSnippetModel) -> AttributedString {
        let raw = snippet.text
        var result = AttributedString(raw)
        result.foregroundColor = theme.text

        let highlightBg = theme.text.opacity(theme.isDarkMode ? 0.22 : 0.25)
        let ranges = QuranSnippetWords.highlightRanges(
            in: raw,
            verseKey: hit.verseKey,
            positions: snippet.matchedPositions
        )
        for range in ranges {
            if let attrStart = AttributedString.Index(range.lowerBound, within: result),
               let attrEnd = AttributedString.Index(range.upperBound, within: result) {
                result[attrStart ..< attrEnd].backgroundColor = highlightBg
            }
        }
        return result
    }
}

// MARK: - Quran Search Section Headers, Root Suggestions, Lemma Chips & Pagination

public struct QuranSectionHeaderView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let ayahCount: UInt32
    public let occurrenceCount: UInt32
    public let matchKind: QuranTextMatchKindModel?
    public let showHafsNote: Bool
    /// False where a preview lists only the first ayahs, as in the iPad All scope.
    public let showsSummary: Bool
    public let engine: any BayaanEngineProtocol
    public let onSeeAll: (() -> Void)?

    public init(
        ayahCount: UInt32,
        occurrenceCount: UInt32,
        matchKind: QuranTextMatchKindModel? = nil,
        showHafsNote: Bool = false,
        showsSummary: Bool = true,
        engine: any BayaanEngineProtocol,
        onSeeAll: (() -> Void)? = nil
    ) {
        self.ayahCount = ayahCount
        self.occurrenceCount = occurrenceCount
        self.matchKind = matchKind
        self.showHafsNote = showHafsNote
        self.showsSummary = showsSummary
        self.engine = engine
        self.onSeeAll = onSeeAll
    }

    private var summaryText: String {
        QuranResultCopy.textSummary(
            ayahs: Int(ayahCount),
            matches: Int(occurrenceCount),
            engine: engine,
            language: language
        )
    }

    private var titleLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: BayaanScale.ms(8)) {
            Text(QuranResultCopy.ayahsTitle(engine: engine, language: language).uppercased())
                .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .bold, language: language))
                .tracking(BayaanTypographyRegistry.safeTracking(0.6, for: language))
                .foregroundStyle(theme.textSecondary)

            Spacer(minLength: 0)

            if showsSummary {
                Text(summaryText)
                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .medium, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.trailing)
                    .accessibilityIdentifier("search_quran_summary")
            }

            if let onSeeAll {
                Button(action: onSeeAll) {
                    Text(language == .ar ? "عرض الكل" : "See all")
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .bayaanPointerHover(cornerRadius: 6)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tablet_search_see_all_ayahs")
            }
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
            titleLine

            if let note = QuranResultCopy.note(matchKind: matchKind, showHafsNote: showHafsNote) {
                QuranResultNoteView(note: note, engine: engine)
            }
        }
        .padding(.horizontal, BayaanScale.ms(18))
        .padding(.top, BayaanScale.ms(14))
        .padding(.bottom, BayaanScale.ms(6))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search_quran_section_header")
    }
}

/// The line under a header that says how the ayahs were found.
private struct QuranResultNoteView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let note: QuranResultCopy.Note
    let engine: any BayaanEngineProtocol

    var body: some View {
        Text(QuranResultCopy.noteText(note, engine: engine, language: language))
            .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .medium, language: language))
            .foregroundStyle(theme.text)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("search_quran_note")
    }
}

/// Stands where the ayahs go when the Quran text could not be searched.
struct QuranSearchFailedRowView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let engine: any BayaanEngineProtocol

    var body: some View {
        Text(QuranResultCopy.searchFailed(engine: engine, language: language))
            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
            .foregroundStyle(theme.textSecondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, BayaanScale.ms(18))
            .padding(.vertical, BayaanScale.ms(16))
            .accessibilityIdentifier("search_quran_failed")
    }
}

/// A line that names a root, its letters in the Quranic font.
private struct QuranRootNameText: View {
    let text: String
    let root: QuranRootModel
    let lettersSize: CGFloat

    private var styled: AttributedString {
        var result = AttributedString(text)
        if let range = result.range(of: QuranResultCopy.rootLetters(root)) {
            let font: Font = MushafFontLoader.shared.arabicReadingFont(size: lettersSize)
            result[range].font = font
        }
        return result
    }

    var body: some View {
        Text(styled)
    }
}

/// Renders suggested roots beneath text hits (`develop-ref/components/search/quran/QuranResultRowView.tsx`).
public struct QuranRootSuggestionsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.layoutDirection) private var layoutDirection

    public let roots: [QuranRootModel]
    public let engine: any BayaanEngineProtocol
    public let onSelectRoot: (QuranRootModel) -> Void

    public init(
        roots: [QuranRootModel],
        engine: any BayaanEngineProtocol,
        onSelectRoot: @escaping (QuranRootModel) -> Void
    ) {
        self.roots = roots
        self.engine = engine
        self.onSelectRoot = onSelectRoot
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(roots) { root in
                suggestionRow(root)
            }
        }
    }

    private func suggestionRow(_ root: QuranRootModel) -> some View {
        let title = QuranResultCopy.rootSuggestion(root, engine: engine, language: language)
        let hint = QuranResultCopy.rootSuggestionHint(engine: engine, language: language)

        return Button {
            onSelectRoot(root)
        } label: {
            HStack(spacing: BayaanScale.ms(12)) {
                VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                    QuranRootNameText(text: title, root: root, lettersSize: BayaanScale.ms(18))
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                    Text(hint)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                BayaanIconView(
                    layoutDirection == .rightToLeft ? .chevronLeft : .chevronRight,
                    size: BayaanScale.ms(18),
                    color: theme.text.opacity(0.7)
                )
            }
            .padding(.horizontal, BayaanScale.ms(18))
            .padding(.vertical, BayaanScale.ms(10))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .bayaanPointerHover(cornerRadius: BayaanScale.ms(12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
        .accessibilityIdentifier("search_root_suggestion_\(root.id)")
    }
}

/// Root search summary banner showing the matched root letters + total words & ayahs.
public struct QuranRootHeaderView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let root: QuranRootModel
    public let showHafsNote: Bool
    public let engine: any BayaanEngineProtocol

    public init(root: QuranRootModel, showHafsNote: Bool = false, engine: any BayaanEngineProtocol) {
        self.root = root
        self.showHafsNote = showHafsNote
        self.engine = engine
    }

    private var summaryText: String {
        QuranResultCopy.rootSummary(
            words: Int(root.words),
            ayahs: Int(root.ayahs),
            engine: engine,
            language: language
        )
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
            QuranRootNameText(
                text: QuranResultCopy.rootTitle(root, engine: engine, language: language),
                root: root,
                lettersSize: BayaanScale.ms(26)
            )
            .font(BayaanFont.ui(size: BayaanScale.ms(20), weight: .semibold, language: language))
            .foregroundStyle(theme.text)

            Text(summaryText)
                .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .medium, language: language))
                .foregroundStyle(theme.textSecondary)

            if showHafsNote {
                QuranResultNoteView(note: .hafs, engine: engine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, BayaanScale.ms(18))
        .padding(.vertical, BayaanScale.ms(10))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("search_root_header_\(root.id)")
    }
}

/// Exact 1:1 port of `develop-ref/components/search/quran/RootLemmaChips.tsx`:
/// Horizontal pill chips (`minHeight: ms(34), r: ms(17)`) for `"All forms"` + each derived lemma
/// in Uthmanic Arabic (`@ms(18)`) + `"Other forms"`.
public struct QuranRootLemmaChipsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let lemmas: [QuranRootLemmaModel]
    /// The root's word count, shown on "All forms".
    public let totalWords: UInt32
    @Binding public var selectedLemmaId: UInt32?
    public let engine: any BayaanEngineProtocol

    public init(
        lemmas: [QuranRootLemmaModel],
        totalWords: UInt32,
        selectedLemmaId: Binding<UInt32?>,
        engine: any BayaanEngineProtocol
    ) {
        self.lemmas = lemmas
        self.totalWords = totalWords
        self._selectedLemmaId = selectedLemmaId
        self.engine = engine
    }

    /// For the Mushaf search sheet, which still passes the root's ayah count.
    public init(
        lemmas: [QuranRootLemmaModel],
        totalAyahs: UInt32,
        selectedLemmaId: Binding<UInt32?>,
        engine: any BayaanEngineProtocol
    ) {
        self.init(
            lemmas: lemmas,
            totalWords: totalAyahs,
            selectedLemmaId: selectedLemmaId,
            engine: engine
        )
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: BayaanScale.ms(8)) {
                lemmaChip(
                    id: nil,
                    label: QuranResultCopy.allForms(engine: engine, language: language),
                    isArabicUthmani: false,
                    words: totalWords
                )

                ForEach(lemmas) { lemma in
                    lemmaChip(
                        id: lemma.id,
                        label: QuranResultCopy.lemmaName(lemma, engine: engine, language: language),
                        isArabicUthmani: QuranResultCopy.lemmaText(lemma) != nil,
                        words: lemma.words
                    )
                }
            }
            .padding(.horizontal, BayaanScale.ms(18))
            .padding(.vertical, BayaanScale.ms(6))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search_root_lemma_chips")
    }

    private func lemmaChip(
        id: UInt32?,
        label: String,
        isArabicUthmani: Bool,
        words: UInt32
    ) -> some View {
        let isSelected = selectedLemmaId == id
        let countStr = M5Formatting.formatInt(Int(words), engine: engine)

        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedLemmaId = id
            }
        } label: {
            HStack(spacing: BayaanScale.ms(5)) {
                Text(label)
                    .font(
                        isArabicUthmani
                            ? MushafFontLoader.shared.arabicReadingFont(size: BayaanScale.ms(18))
                            : BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: language)
                    )
                Text(countStr)
                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                    .opacity(0.75)
            }
            .foregroundStyle(isSelected ? theme.background : theme.text)
            .padding(.horizontal, BayaanScale.ms(12))
            .frame(minHeight: BayaanScale.ms(34))
            .background(
                isSelected ? theme.text : theme.text.opacity(0.06),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(17), style: .continuous)
            )
            .bayaanPointerHover(cornerRadius: BayaanScale.ms(17))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            QuranResultCopy.lemmaChipLabel(name: label, words: Int(words), engine: engine, language: language)
        )
        .accessibilityIdentifier("search_lemma_chip_\(id.map(String.init) ?? "all")")
    }
}

/// Exact 30-per-page pagination button (`QURAN_PAGE_SIZE = 30`).
public struct QuranShowMoreRowView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let remainingCount: Int
    public let engine: any BayaanEngineProtocol
    public let onShowMore: () -> Void

    public init(
        remainingCount: Int,
        engine: any BayaanEngineProtocol,
        onShowMore: @escaping () -> Void
    ) {
        self.remainingCount = remainingCount
        self.engine = engine
        self.onShowMore = onShowMore
    }

    public var body: some View {
        let title = QuranResultCopy.showMore(remaining: remainingCount, engine: engine, language: language)

        Button(action: onShowMore) {
            Text(title)
                .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: language))
                .foregroundStyle(theme.text)
                .frame(maxWidth: .infinity)
                .frame(height: BayaanScale.ms(44))
                .background(
                    theme.text.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
                .bayaanPointerHover(cornerRadius: BayaanScale.ms(12))
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.98))
        .padding(.horizontal, BayaanScale.ms(18))
        .padding(.vertical, BayaanScale.ms(12))
        .accessibilityIdentifier("search_quran_show_more")
    }
}

// MARK: - iPad `TabletSearchResults` (`develop-ref/components/search/TabletSearchResults.tsx` 1:1)

public enum TabletSearchScope: String, CaseIterable, Identifiable, Sendable {
    case all
    case reciters
    case surahs
    case ayahs

    public var id: String { rawValue }

    public func title(language: LanguageCode) -> String {
        switch (self, language == .ar) {
        case (.all, true): return "الكل"
        case (.reciters, true): return "القراء"
        case (.surahs, true): return "السور"
        case (.ayahs, true): return "الآيات"
        case (.all, false): return "All"
        case (.reciters, false): return "Reciters"
        case (.surahs, false): return "Surahs"
        case (.ayahs, false): return "Ayahs"
        }
    }
}

/// What the All scope lists beside and under the top result, which is not listed again
/// (RN `topSurahs` and `shelfReciters`).
struct TabletAllScopeRows {
    let surahs: [SurahMeta]
    let reciters: [CatalogReciter]
    /// Whether "See all" holds more than is listed here.
    let hasMoreSurahs: Bool
    let hasMoreReciters: Bool

    init(top: UnifiedCatalogHitModel?, surahHits: [SurahMeta], reciterHits: [CatalogReciter]) {
        var topSurahId: UInt16?
        var topReciterId: String?
        switch top {
        case let .surah(surahId, _): topSurahId = surahId
        case let .reciter(reciterId, _): topReciterId = reciterId
        case nil: break
        }
        surahs = Array(surahHits.filter { $0.id != topSurahId }.prefix(4))
        reciters = Array(reciterHits.filter { $0.id != topReciterId }.prefix(12))
        hasMoreSurahs = surahHits.count > surahs.count
        hasMoreReciters = reciterHits.count > reciters.count
    }
}

/// Exact 1:1 port of `TabletSearchResults.tsx` for iPad layouts (bypassed when rendering root outcomes).
public struct TabletSearchResultsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let viewportWidth: CGFloat
    public let catalogHits: [UnifiedCatalogHitModel]
    public let surahHits: [SurahMeta]
    public let reciterHits: [CatalogReciter]
    public let verseHits: [SearchHit]
    public let rootSuggestions: [QuranRootModel]
    public let visibleVerseCount: Int
    public let totalVerseCount: UInt32
    public let totalOccurrenceCount: UInt32
    public let matchKind: QuranTextMatchKindModel?
    public let showHafsNote: Bool
    public let quranSearchFailed: Bool
    public let engine: any BayaanEngineProtocol
    public let renderer: MushafRenderer
    public let player: BayaanAudioPlayer?
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onSelectSurah: (SurahMeta) -> Void
    public let onSelectReciter: (CatalogReciter) -> Void
    public let onSelectVerse: (SearchHit) -> Void
    public let onSelectRoot: (QuranRootModel) -> Void
    public let onShowMoreVerses: () -> Void
    public let onOpenSurahInMushaf: (UInt16) -> Void
    public let onPlaySurah: ((SurahMeta) -> Void)?
    public let onScopeChange: () -> Void

    @State private var scope: TabletSearchScope = .all
    @State private var reciterToOpen: CatalogReciter?

    public init(
        viewportWidth: CGFloat,
        catalogHits: [UnifiedCatalogHitModel],
        surahHits: [SurahMeta],
        reciterHits: [CatalogReciter],
        verseHits: [SearchHit],
        rootSuggestions: [QuranRootModel] = [],
        visibleVerseCount: Int,
        totalVerseCount: UInt32,
        totalOccurrenceCount: UInt32,
        matchKind: QuranTextMatchKindModel? = nil,
        showHafsNote: Bool = false,
        quranSearchFailed: Bool = false,
        engine: any BayaanEngineProtocol,
        renderer: MushafRenderer = .dkV2,
        player: BayaanAudioPlayer?,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onSelectSurah: @escaping (SurahMeta) -> Void,
        onSelectReciter: @escaping (CatalogReciter) -> Void,
        onSelectVerse: @escaping (SearchHit) -> Void,
        onSelectRoot: @escaping (QuranRootModel) -> Void = { _ in },
        onShowMoreVerses: @escaping () -> Void,
        onOpenSurahInMushaf: @escaping (UInt16) -> Void,
        onPlaySurah: ((SurahMeta) -> Void)? = nil,
        onScopeChange: @escaping () -> Void = {}
    ) {
        self.viewportWidth = viewportWidth
        self.catalogHits = catalogHits
        self.surahHits = surahHits
        self.reciterHits = reciterHits
        self.verseHits = verseHits
        self.rootSuggestions = rootSuggestions
        self.visibleVerseCount = visibleVerseCount
        self.totalVerseCount = totalVerseCount
        self.totalOccurrenceCount = totalOccurrenceCount
        self.matchKind = matchKind
        self.showHafsNote = showHafsNote
        self.quranSearchFailed = quranSearchFailed
        self.engine = engine
        self.renderer = renderer
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onSelectSurah = onSelectSurah
        self.onSelectReciter = onSelectReciter
        self.onSelectVerse = onSelectVerse
        self.onSelectRoot = onSelectRoot
        self.onShowMoreVerses = onShowMoreVerses
        self.onOpenSurahInMushaf = onOpenSurahInMushaf
        self.onPlaySurah = onPlaySurah
        self.onScopeChange = onScopeChange
    }

    private var hasAyahs: Bool {
        !verseHits.isEmpty || !rootSuggestions.isEmpty || quranSearchFailed
    }

    private var activeScopes: [TabletSearchScope] {
        var scopes: [TabletSearchScope] = [.all]
        if !reciterHits.isEmpty { scopes.append(.reciters) }
        if !surahHits.isEmpty { scopes.append(.surahs) }
        if hasAyahs { scopes.append(.ayahs) }
        return scopes
    }

    private var effectiveScope: TabletSearchScope {
        activeScopes.contains(scope) ? scope : .all
    }

    public var body: some View {
        let twoColumn = viewportWidth >= M5SearchLayoutConstants.tabletTwoColMinWidth
        let resolvedScope = effectiveScope

        VStack(alignment: .leading, spacing: BayaanScale.ms(18)) {
            // Scope chips (`h: ms(34), r: ms(17)`)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: BayaanScale.ms(8)) {
                    ForEach(activeScopes) { candidate in
                        let isSelected = resolvedScope == candidate
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                scope = candidate
                            }
                        } label: {
                            Text(candidate.title(language: language))
                                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                                .foregroundStyle(isSelected ? theme.background : theme.text)
                                .padding(.horizontal, BayaanScale.ms(14))
                                .frame(height: BayaanScale.ms(34))
                                .background(
                                    isSelected ? theme.text : theme.text.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(17), style: .continuous)
                                )
                                .bayaanPointerHover(cornerRadius: BayaanScale.ms(17))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("tablet_search_scope_\(candidate.rawValue)")
                    }
                }
                .padding(.horizontal, BayaanScale.ms(24))
            }

            switch resolvedScope {
            case .all:
                allScopeBody(twoColumn: twoColumn)
            case .reciters:
                recitersGridBody
            case .surahs:
                surahsGridBody
            case .ayahs:
                ayahsListBody(maxItems: visibleVerseCount, isAllScopePreview: false)
            }
        }
        .padding(.bottom, BayaanScale.ms(10))
        .onChange(of: activeScopes) { _, newScopes in
            if !newScopes.contains(scope) {
                scope = .all
            }
        }
        .onChange(of: resolvedScope) { _, _ in
            onScopeChange()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tablet_search_results")
        .navigationDestination(item: $reciterToOpen) { reciter in
            reciterPage(reciter)
        }
    }

    @ViewBuilder
    private func allScopeBody(twoColumn: Bool) -> some View {
        let rows = TabletAllScopeRows(top: catalogHits.first, surahHits: surahHits, reciterHits: reciterHits)

        // Top Result + the next 4 Surahs
        if let firstHit = catalogHits.first {
            if twoColumn && !rows.surahs.isEmpty {
                HStack(alignment: .top, spacing: BayaanScale.ms(20)) {
                    topResultCard(for: firstHit)
                        .frame(maxWidth: 340)
                    VStack(alignment: .leading, spacing: 0) {
                        sectionHeaderRow(
                            language == .ar ? "السور" : "Surahs",
                            moreScope: rows.hasMoreSurahs ? .surahs : nil
                        )
                        ForEach(rows.surahs) { surah in
                            tabletSurahRow(surah)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, BayaanScale.ms(24))
            } else {
                VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                    topResultCard(for: firstHit)
                        .padding(.horizontal, BayaanScale.ms(24))
                    if !rows.surahs.isEmpty {
                        sectionHeaderRow(
                            language == .ar ? "السور" : "Surahs",
                            moreScope: rows.hasMoreSurahs ? .surahs : nil
                        )
                        .padding(.horizontal, BayaanScale.ms(24))
                        ForEach(rows.surahs) { surah in
                            tabletSurahRow(surah)
                        }
                    }
                }
            }
        }

        // Ayahs section (`maxWidth: 680pt`, capped at 4 in `All` scope; `"See all"` switches to `.ayahs` scope)
        if hasAyahs {
            ayahsListBody(maxItems: 4, isAllScopePreview: true)
        }

        // Reciters horizontal shelf (up to 12 tiles @ms(104))
        if !rows.reciters.isEmpty {
            VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                sectionHeaderRow(
                    language == .ar ? "القراء" : "Reciters",
                    moreScope: rows.hasMoreReciters ? .reciters : nil
                )
                .padding(.horizontal, BayaanScale.ms(24))
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: BayaanScale.ms(14)) {
                        ForEach(rows.reciters) { reciter in
                            tabletReciterTile(reciter)
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(24))
                }
            }
        }
    }

    @ViewBuilder
    private func topResultCard(for hit: UnifiedCatalogHitModel) -> some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
            sectionTitle(language == .ar ? "أفضل نتيجة" : "Top Result")
            switch hit {
            case let .reciter(reciterId, _):
                if let reciter = reciterHits.first(where: { $0.id == reciterId }) {
                    reciterNavigationWrapper(reciter: reciter) {
                        HStack(spacing: BayaanScale.ms(14)) {
                            ReciterAvatarView(name: reciter.name, imageUrl: reciter.imageUrl, size: BayaanScale.ms(64))
                            VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                                Text(M5Formatting.reciterDisplayName(reciter, engine: engine, language: language))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(17), weight: .bold, language: language))
                                    .foregroundStyle(theme.text)
                                    .lineLimit(2)
                                Text(M5Formatting.reciterRewayatSubtitle(reciter, engine: engine, language: language))
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                                    .foregroundStyle(theme.textSecondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(BayaanScale.ms(16))
                        .background(
                            theme.text.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                        )
                        .bayaanPointerHover(cornerRadius: BayaanScale.ms(16))
                    }
                }
            case let .surah(surahId, _):
                if let surah = surahHits.first(where: { $0.id == surahId }) {
                    topSurahCard(surah)
                }
            }
        }
    }

    private func topSurahCard(_ surah: SurahMeta) -> some View {
        HStack(spacing: BayaanScale.ms(8)) {
            Button { onSelectSurah(surah) } label: {
                topSurahCardLabel(surah)
            }
            .buttonStyle(.plain)

            surahActions(surah, playSize: BayaanScale.ms(42), identifierPrefix: "tablet_search_top")
        }
        .padding(.trailing, BayaanScale.ms(10))
        .background(
            theme.text.opacity(0.05),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
        )
        .bayaanPointerHover(cornerRadius: BayaanScale.ms(16))
    }

    private func topSurahCardLabel(_ surah: SurahMeta) -> some View {
        HStack(spacing: BayaanScale.ms(14)) {
            Text(BayaanSurahCalligraphy.glyph(for: surah.id))
                .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(28)))
                .foregroundStyle(theme.text)
                .frame(width: BayaanScale.ms(64), height: BayaanScale.ms(52))
            VStack(alignment: .leading, spacing: BayaanScale.ms(3)) {
                Text("\(M5Formatting.formatInt(Int(surah.id), engine: engine)). \(M5Formatting.surahDisplayName(surah, language: language))")
                    .font(BayaanFont.ui(size: BayaanScale.ms(17), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                Text(M5Formatting.surahMeaning(surah, language: language)
                    ?? M5Formatting.versesCountLabel(surah.versesCount, engine: engine, language: language))
                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .medium, language: language))
                    .foregroundStyle(theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, BayaanScale.ms(16))
        .padding(.leading, BayaanScale.ms(16))
        .contentShape(Rectangle())
    }

    private func tabletReciterTile(_ reciter: CatalogReciter) -> some View {
        reciterNavigationWrapper(reciter: reciter) {
            VStack(spacing: BayaanScale.ms(6)) {
                ReciterAvatarView(name: reciter.name, imageUrl: reciter.imageUrl, size: BayaanScale.ms(104))
                Text(M5Formatting.reciterDisplayName(reciter, engine: engine, language: language))
                    .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .frame(width: BayaanScale.ms(104))
            }
        }
    }

    private var recitersGridBody: some View {
        let cols = [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 14)]
        return LazyVGrid(columns: cols, spacing: 16) {
            ForEach(reciterHits) { reciter in
                tabletReciterTile(reciter)
            }
        }
        .padding(.horizontal, BayaanScale.ms(24))
    }

    private var surahsGridBody: some View {
        let cols = [
            GridItem(.flexible(), spacing: 16),
            GridItem(.flexible(), spacing: 16),
        ]
        return LazyVGrid(columns: cols, spacing: 4) {
            ForEach(surahHits) { surah in
                tabletSurahRow(surah)
            }
        }
        .padding(.horizontal, BayaanScale.ms(18))
    }

    private var canPlaySurahs: Bool {
        onPlaySurah != nil || player != nil
    }

    private func playSurah(_ surah: SurahMeta) {
        if let onPlaySurah {
            onPlaySurah(surah)
        } else {
            player?.playSurahRespectingReciterChoice(surah, sheetCoordinator: sheetCoordinator)
        }
    }

    private func tabletSurahRow(_ surah: SurahMeta) -> some View {
        let isCurrent = player?.playbackState.currentTrack?.surah == surah.id
        let isPlaying = (player?.isActivelyPlaying ?? false) && isCurrent
        let longPress: (() -> Void)? = canPlaySurahs ? { playSurah(surah) } : nil
        return HStack(spacing: BayaanScale.ms(4)) {
            SurahItemRowView(
                surah: surah,
                engine: engine,
                isCurrentTrack: isCurrent,
                isPlaying: isPlaying,
                showOptionsButton: false,
                accessibilityIdPrefix: "tablet_search_surah",
                pressAction: .read,
                onPress: { onSelectSurah(surah) },
                onLongPress: longPress
            )
            .frame(maxWidth: .infinity, alignment: .leading)

            surahActions(surah, playSize: BayaanScale.ms(38), identifierPrefix: "tablet_search")
        }
        .padding(.trailing, BayaanScale.ms(6))
    }

    private func surahActions(_ surah: SurahMeta, playSize: CGFloat, identifierPrefix: String) -> some View {
        let play: (() -> Void)? = canPlaySurahs ? { playSurah(surah) } : nil
        return TabletSurahResultActions(
            surah: surah,
            engine: engine,
            player: player,
            collectionStore: collectionStore,
            downloadExecutor: downloadExecutor,
            playSize: playSize,
            identifierPrefix: identifierPrefix,
            onPlay: play,
            onOpenInMushaf: { onSelectSurah(surah) },
            onGoToReciter: { reciterToOpen = $0 }
        )
    }

    private func ayahsListBody(maxItems: Int, isAllScopePreview: Bool) -> some View {
        let displayed = Array(verseHits.prefix(maxItems))
        let remaining = max(0, verseHits.count - displayed.count)

        return VStack(alignment: .leading, spacing: 0) {
            if !verseHits.isEmpty {
                QuranSectionHeaderView(
                    ayahCount: totalVerseCount,
                    occurrenceCount: totalOccurrenceCount,
                    matchKind: matchKind,
                    showHafsNote: showHafsNote,
                    showsSummary: !isAllScopePreview,
                    engine: engine,
                    onSeeAll: (isAllScopePreview && remaining > 0)
                        ? {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                scope = .ayahs
                            }
                        }
                        : nil
                )
            } else if isAllScopePreview {
                sectionTitle(QuranResultCopy.ayahsTitle(engine: engine, language: language))
                    .padding(.horizontal, BayaanScale.ms(18))
            }
            if quranSearchFailed {
                QuranSearchFailedRowView(engine: engine)
            }
            if !rootSuggestions.isEmpty {
                QuranRootSuggestionsView(
                    roots: rootSuggestions,
                    engine: engine,
                    onSelectRoot: onSelectRoot
                )
            }
            ForEach(displayed) { hit in
                QuranVerseHitRowView(
                    hit: hit,
                    engine: engine,
                    renderer: renderer,
                    onPress: { onSelectVerse(hit) }
                )
            }
            if remaining > 0 && !isAllScopePreview {
                QuranShowMoreRowView(remainingCount: remaining, engine: engine, onShowMore: onShowMoreVerses)
            }
        }
        .frame(maxWidth: M5SearchLayoutConstants.tabletMaxAyahWidth, alignment: .leading)
        .padding(.horizontal, BayaanScale.ms(6))
    }

    private func sectionHeaderRow(_ title: String, moreScope: TabletSearchScope?) -> some View {
        HStack {
            sectionTitle(title)
            Spacer()
            if let moreScope {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        scope = moreScope
                    }
                } label: {
                    Text(language == .ar ? "عرض الكل" : "See all")
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .bayaanPointerHover(cornerRadius: 6)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tablet_search_see_all_\(moreScope.rawValue)")
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .bold, language: language))
            .foregroundStyle(theme.text)
    }

    @ViewBuilder
    private func reciterPage(_ reciter: CatalogReciter) -> some View {
        if let player {
            ReciterDetailView(
                reciter: reciter,
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                onOpenSurahInMushaf: onOpenSurahInMushaf
            )
        }
    }

    @ViewBuilder
    private func reciterNavigationWrapper<Content: View>(
        reciter: CatalogReciter,
        @ViewBuilder content: () -> Content
    ) -> some View {
        if player != nil {
            NavigationLink {
                reciterPage(reciter)
            } label: {
                content()
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded {
                onSelectReciter(reciter)
            })
        } else {
            Button { onSelectReciter(reciter) } label: {
                content()
            }
            .buttonStyle(.plain)
        }
    }
}
