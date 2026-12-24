import BayaanCoreModels

/// The active translations that the Translation screen lists. A saved id can name an edition that is
/// not on the device (deleted, or chosen when every edition of the catalogue was offered). It has no
/// text, so it is left out here; the saved list is not changed.
struct ActiveTranslationList: Hashable, Sendable {
    struct Row: Hashable, Sendable {
        let editionId: String
        /// Place in the saved list, which is what the reorder callback works on.
        let savedIndex: Int
    }

    let rows: [Row]

    /// Without a list of editions there is nothing to compare with, so every saved id is kept.
    init(savedIds: [String], installed: [TranslationEditionModel]) {
        let installedIds = Set(installed.map(\.identifier))
        rows = savedIds.enumerated().compactMap { index, id in
            guard installedIds.isEmpty || installedIds.contains(id) else { return nil }
            return Row(editionId: id, savedIndex: index)
        }
    }

    /// The saved index of the row above (-1) or below (+1), or nil at the end of the list.
    func savedIndex(from row: Int, by offset: Int) -> Int? {
        let target = row + offset
        return rows.indices.contains(target) ? rows[target].savedIndex : nil
    }

    /// The last translation that has text stays on; without it no verse would have a translation.
    func canToggle(_ editionId: String) -> Bool {
        rows.count > 1 || rows.first?.editionId != editionId
    }
}
