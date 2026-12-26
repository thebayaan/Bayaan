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

    /// One change of the saved list, as the toggle and reorder callbacks make it.
    enum Step: Hashable, Sendable {
        case toggle(String)
        case move(from: Int, to: Int)
    }

    let rows: [Row]
    private let savedIds: [String]

    /// Without a list of editions there is nothing to compare with, so every saved id is kept.
    init(savedIds: [String], installed: [TranslationEditionModel]) {
        self.savedIds = savedIds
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

    /// The Switch pill (`TranslationContent.tsx`, `handleSelectTranslation`): `editionId` takes the active
    /// translation's place, the other selected ones stay in their order. The steps are applied in order.
    func stepsToActivate(_ editionId: String) -> [Step] {
        let previous = rows.first?.editionId
        guard previous != editionId else { return [] }
        var steps: [Step] = []
        var from = savedIds.count
        if let index = savedIds.firstIndex(of: editionId) {
            from = index
        } else {
            steps.append(.toggle(editionId))
        }
        if from > 0 { steps.append(.move(from: from, to: 0)) }
        if let previous { steps.append(.toggle(previous)) }
        return steps
    }

    /// The last translation that has text stays on; without it no verse would have a translation.
    func canToggle(_ editionId: String) -> Bool {
        rows.count > 1 || rows.first?.editionId != editionId
    }
}
