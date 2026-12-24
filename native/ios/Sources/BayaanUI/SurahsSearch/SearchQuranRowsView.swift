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
    /// Only the Follow Along sheet marks its reciters; search rows do not.
    public let showFollowAlong: Bool
    public var onRemove: (() -> Void)?

    public init(
        reciter: CatalogReciter,
        engine: any BayaanEngineProtocol,
        accessibilityIdPrefix: String = "search_reciter_row",
        showFollowAlong: Bool = true,
        onRemove: (() -> Void)? = nil
    ) {
        self.reciter = reciter
        self.engine = engine
        self.accessibilityIdPrefix = accessibilityIdPrefix
        self.showFollowAlong = showFollowAlong
        self.onRemove = onRemove
    }

    public var body: some View {
        let displayName = M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
        let subtitle = M5Formatting.browseReciterCardSubtitle(reciter, engine: engine, language: language)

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

                    if showFollowAlong && reciter.hasFollowAlongTimestamps {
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
        .accessibilityHint(QuranResultCopy.hitHint(engine: engine, language: language))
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
