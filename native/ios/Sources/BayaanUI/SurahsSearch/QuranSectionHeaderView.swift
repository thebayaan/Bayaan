import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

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
                .accessibilityAddTraits(.isHeader)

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
        .accessibilityAddTraits(.isHeader)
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
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
