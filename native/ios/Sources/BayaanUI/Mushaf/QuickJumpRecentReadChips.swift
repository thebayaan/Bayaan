import BayaanCoreModels
import SwiftUI

/// Recent reads above the bookmarks (`RecentReadChips`, `components/mushaf/MushafSearchView.tsx`): the
/// places to return to, the one being read first.
struct QuickJumpRecentReadChips: View {
    let store: MushafReaderStore
    let surahName: (SurahMeta) -> String
    let pageLabel: (UInt16) -> String
    let onOpen: () -> Void

    struct Chip: Identifiable, Equatable {
        /// Place in `recentReads`, which a tap resumes.
        let index: Int
        let surah: SurahMeta
        let page: UInt16

        var id: Int { index }
    }

    /// A place without a surah has no chip; the others keep their index.
    nonisolated static func chips(of places: [MushafRecentRead], surahs: [SurahMeta]) -> [Chip] {
        places.enumerated().compactMap { index, place in
            guard let surah = surahs.first(where: { $0.id == place.surahId }) else { return nil }
            return Chip(index: index, surah: surah, page: place.page)
        }
    }

    private func text(_ key: String, fallbackEn: String, fallbackAr: String) -> String {
        let value = store.engine.translateLocalized(key, localizeDigits: true)
        if !value.isEmpty && value != key { return value }
        return store.engine.isLanguageRTL(store.language) ? fallbackAr : fallbackEn
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            heading
            chips
        }
    }

    private var heading: some View {
        HStack {
            Text(text("reader:search.recentReads", fallbackEn: "Recent reads", fallbackAr: "قراءات حديثة"))
                .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: store.language))
                .textCase(store.engine.isLanguageRTL(store.language) ? nil : .uppercase)
                .foregroundStyle(store.themeSpec.sectionLabelColor)
            Spacer()
            clearButton
        }
        .padding(.horizontal, 16)
    }

    private var clearButton: some View {
        Button {
            store.clearRecentReads()
        } label: {
            Text(text("common:actions.clear", fallbackEn: "Clear", fallbackAr: "مسح"))
                .font(BayaanFont.ui(size: 12.5, weight: .medium, language: store.language))
                .foregroundStyle(store.themeSpec.textSecondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quick_jump_clear_recent_reads")
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Self.chips(of: store.recentReads, surahs: store.surahs)) { item in
                    chip(item)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func chip(_ item: Chip) -> some View {
        let theme = store.themeSpec
        return Button {
            store.resumeRecentRead(at: item.index)
            onOpen()
        } label: {
            HStack(spacing: 5) {
                Text(surahName(item.surah))
                    .font(BayaanFont.ui(size: 12, weight: .semibold, language: store.language))
                    .foregroundStyle(theme.text)
                Text(pageLabel(item.page))
                    .font(BayaanFont.ui(size: 11.5, weight: .regular, language: store.language))
                    .foregroundStyle(theme.textSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.sheetCardBackground, in: Capsule())
            .overlay(Capsule().stroke(theme.sheetCardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quick_jump_recent_read_\(item.index)")
    }
}
