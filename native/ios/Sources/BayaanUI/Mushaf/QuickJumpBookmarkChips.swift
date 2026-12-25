import BayaanCoreModels
import SwiftUI

/// Bookmarks above the browse tabs (`components/mushaf/BookmarkChips.tsx`), all of them. A chip reads
/// like the Bookmarks list: the verse in the rewayah it was saved in, naming that rewayah when another one
/// is on screen. It opens in that rewayah, on that verse.
struct QuickJumpBookmarkChips: View {
    let store: MushafReaderStore
    let surahName: (UInt16) -> String
    let onOpen: () -> Void

    @State private var savedVerses = SavedVerseStore()

    init(
        store: MushafReaderStore,
        surahName: @escaping (UInt16) -> String,
        onOpen: @escaping () -> Void
    ) {
        self.store = store
        self.surahName = surahName
        self.onOpen = onOpen
    }

    /// What a bookmark stores: its Hafs anchor and the rewayah it was saved in.
    nonisolated static func savedRef(_ bookmark: Bookmark) -> SavedVerseRef {
        SavedVerseRef(
            surahNumber: bookmark.verseKey.surah,
            ayahNumber: bookmark.verseKey.ayah,
            verseKey: bookmark.anchor,
            rewayahId: bookmark.rewayahId
        )
    }

    /// The verse a bookmark of another rewayah than Hafs opens, from that rewayah's `units`: the one
    /// holding its anchored word (`unitForRouteAnchor`). `nil` for Hafs, and when no verse holds it.
    nonisolated static func verseTarget(of bookmark: Bookmark, units: [VerseUnitModel]) -> MushafVerseTarget? {
        guard bookmark.rewayahId != .hafs else { return nil }
        let word = VerseAnnotationAnchors.Position(bookmark.anchor)?.word ?? 1
        return MushafSearchVerses.hitTarget(
            verseKey: bookmark.verseKey,
            position: UInt32(word),
            rewayah: bookmark.rewayahId,
            units: units
        )
    }

    /// `verse` is `nil` while its rewayah's verses load: no Hafs number stands in for it.
    nonisolated static func text(surahName: String, verse: String?, otherRewayah: String?) -> String {
        let name = [surahName, verse].compactMap { $0 }.joined(separator: " ")
        return [name, otherRewayah].compactMap { $0 }.joined(separator: " · ")
    }

    private var neededSurahs: Set<SavedVerseStore.SurahKey> {
        SavedVerseStore.neededSurahs(for: store.bookmarks.map { Self.savedRef($0) })
    }

    private var title: String {
        let key = "common:terms.bookmarks"
        let value = store.engine.translateLocalized(key, localizeDigits: true)
        if !value.isEmpty && value != key { return value }
        return store.engine.isLanguageRTL(store.language) ? "الإشارات المرجعية" : "Bookmarks"
    }

    private func chipText(_ bookmark: Bookmark) -> String {
        let key = bookmark.verseKey
        let description = savedVerses.description(of: Self.savedRef(bookmark))
        let rewayah = bookmark.rewayahId
        return Self.text(
            surahName: surahName(key.surah),
            verse: description.label(hafsLabel: key.keyString, engine: store.engine, language: store.language),
            otherRewayah: rewayah == store.rewayah ? nil : store.localizedShortRewayahLabel(rewayah)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
            heading
            chips
        }
        .task(id: neededSurahs) {
            await savedVerses.load(neededSurahs, engine: store.engine)
        }
    }

    private var heading: some View {
        Text(title)
            .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: store.language))
            .textCase(store.engine.isLanguageRTL(store.language) ? nil : .uppercase)
            .foregroundStyle(store.themeSpec.chrome.textTertiary)
            .padding(.horizontal, BayaanScale.ms(16))
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: BayaanScale.ms(8)) {
                ForEach(store.bookmarks) { bookmark in
                    chip(bookmark)
                }
            }
            .padding(.horizontal, BayaanScale.ms(16))
        }
        // A lazy row takes all the height it is offered.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func chip(_ bookmark: Bookmark) -> some View {
        let theme = store.themeSpec
        return Button {
            open(bookmark)
        } label: {
            HStack(spacing: BayaanScale.ms(5)) {
                Image(systemName: "bookmark.fill")
                    .font(.system(size: BayaanScale.ms(11)))
                    .foregroundStyle(theme.bookmarkRibbon)
                Text(chipText(bookmark))
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: store.language))
                    .foregroundStyle(theme.text)
            }
            .padding(.horizontal, BayaanScale.ms(10))
            .padding(.vertical, BayaanScale.ms(6))
            .background(theme.sheetCardBackground, in: Capsule())
            .overlay(Capsule().stroke(theme.sheetCardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func open(_ bookmark: Bookmark) {
        store.restoreSavedRewayah(bookmark.rewayahId)
        if let target = Self.verseTarget(of: bookmark, units: units(of: bookmark)) {
            store.openSearchTarget(target)
        } else {
            store.highlightSearchResult(verseKey: bookmark.verseKey)
        }
        onOpen()
    }

    private func units(of bookmark: Bookmark) -> [VerseUnitModel] {
        guard bookmark.rewayahId != .hafs else { return [] }
        let surah = bookmark.verseKey.surah
        return (try? store.engine.rewayahVerseUnitsForSurah(rewayah: bookmark.rewayahId, surah: surah)) ?? []
    }
}
