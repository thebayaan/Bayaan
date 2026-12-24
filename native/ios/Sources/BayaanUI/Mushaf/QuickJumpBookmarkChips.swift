import BayaanCoreModels
import SwiftUI

/// Bookmarks above the browse tabs (`components/mushaf/BookmarkChips.tsx`). A chip reads like the
/// Bookmarks list: the verse in the rewayah it was saved in, naming that rewayah when another one is on
/// screen. It opens in that rewayah.
struct QuickJumpBookmarkChips: View {
    let store: MushafReaderStore
    let surahName: (UInt16) -> String
    let onOpen: () -> Void

    /// What each bookmark stores, by id; `nil` while it is read.
    @State private var savedRefs: [String: SavedVerseRef]?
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

    private var bookmarks: [Bookmark] {
        Array(store.bookmarks.prefix(10))
    }

    /// `verse` is `nil` while its rewayah's verses load: no Hafs number stands in for it.
    nonisolated static func text(surahName: String, verse: String?, otherRewayah: String?) -> String {
        let name = [surahName, verse].compactMap { $0 }.joined(separator: " ")
        return [name, otherRewayah].compactMap { $0 }.joined(separator: " · ")
    }

    private func chipText(_ bookmark: Bookmark) -> String {
        let key = bookmark.verseKey
        let name = surahName(key.surah)
        guard let savedRefs else { return name }
        let ref = savedRefs[bookmark.id]
        let description = ref.map { savedVerses.description(of: $0) } ?? SavedVerseDescription.hafs
        let rewayah = ref?.rewayahId ?? .hafs
        return Self.text(
            surahName: name,
            verse: description.label(hafsLabel: key.keyString, engine: store.engine, language: store.language),
            otherRewayah: rewayah == store.rewayah ? nil : store.localizedShortRewayahLabel(rewayah)
        )
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(bookmarks) { bookmark in
                    chip(bookmark)
                }
            }
            .padding(.horizontal, 16)
        }
        .task(id: bookmarks.map(\.id)) {
            await loadSavedVerses()
        }
    }

    private func chip(_ bookmark: Bookmark) -> some View {
        let theme = store.themeSpec
        return Button {
            open(bookmark)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.bookmarkRibbon)
                Text(chipText(bookmark))
                    .font(BayaanFont.ui(size: 12, weight: .medium, language: store.language))
                    .foregroundStyle(theme.text)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.sheetCardBackground, in: Capsule())
            .overlay(Capsule().stroke(theme.sheetCardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func open(_ bookmark: Bookmark) {
        if let ref = savedRefs?[bookmark.id] {
            store.restoreSavedRewayah(ref.rewayahId)
        }
        store.highlightSearchResult(verseKey: bookmark.verseKey)
        onOpen()
    }

    private func loadSavedVerses() async {
        let engine = store.engine
        let shown = Set(bookmarks.map(\.id))
        let rows = await Task.detached(priority: .userInitiated) {
            (try? engine.listFlatBookmarks()) ?? []
        }.value
        guard !Task.isCancelled else { return }
        var refs: [String: SavedVerseRef] = [:]
        for row in rows where shown.contains(row.id) {
            refs[row.id] = SavedVerseRef(bookmark: row)
        }
        savedRefs = refs
        await savedVerses.load(SavedVerseStore.neededSurahs(for: Array(refs.values)), engine: engine)
    }
}
