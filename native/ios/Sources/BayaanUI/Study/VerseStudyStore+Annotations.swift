import BayaanCoreModels
import Foundation

extension VerseStudyStore {
    // MARK: - Annotations (Flat 1-Tap Bookmarks, Highlights, Multi-Verse Notes, Clipboard, ShareCardPresenter)

    /// Hafs storage anchors of the selection, never the rewayah's own verse numbers.
    func annotationAnchors() -> VerseAnnotationAnchors {
        annotationAnchors(unitKeys: unitKeys, hafsKeys: hafsKeys.isEmpty ? [verseKey] : hafsKeys)
    }

    private func annotationAnchors(unitKeys: [String], hafsKeys: [VerseKey]) -> VerseAnnotationAnchors {
        VerseAnnotationAnchors(
            unitKeys: unitKeys,
            hafsKeys: hafsKeys,
            rewayah: rewayah,
            units: { surah in
                (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
            }
        )
    }

    /// Makes one Hafs verse the selection. In another rewayah it stands for every verse holding its words.
    func selectHafsVerse(_ key: VerseKey) {
        hafsKeys = [key]
        unitKeys = rewayah == .hafs && !wordStudyOnly ? [key.keyString] : []
        rangeLabel = key.keyString
    }

    /// The rewayah's own verses in the selection; empty for Hafs and for words that belong to no verse.
    func selectedRewayahUnits(_ selection: VerseAnnotationAnchors) -> [VerseUnitModel] {
        guard rewayah != .hafs, !wordStudyOnly else { return [] }
        return SelectedRewayahVerse.units(named: selection.anchors) { surah in
            (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
        }
    }

    /// All verses with their text, or none when one of them cannot be read.
    func rewayahVerses(of units: [VerseUnitModel]) -> [SelectedRewayahVerse] {
        var verses: [SelectedRewayahVerse] = []
        for unit in units {
            let text = SelectedRewayahVerse.text(of: unit) { verseKey in
                try? engine.verseShareText(rewayah: rewayah, verseKey: verseKey)
            }
            guard let text else { return [] }
            verses.append(SelectedRewayahVerse(unit: unit, text: text))
        }
        return verses
    }

    func notes(for anchors: VerseAnnotationAnchors) -> [MultiVerseNoteModel] {
        var seen = Set<String>()
        return anchors.noteLookupKeys
            .flatMap { (try? engine.multiVerseNotesForVerse(anchor: $0)) ?? [] }
            .filter { seen.insert($0.id).inserted }
            .filter { !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.createdAtMs > $1.createdAtMs }
    }

    public func toggleBookmark(pageNumber: UInt16) {
        let selection = annotationAnchors()
        let targetKeys = hafsKeys.isEmpty ? [verseKey] : hafsKeys
        if isBookmarked {
            // Every row that marks the verse goes, or the verse would still look bookmarked. They go in
            // one transaction: after a failure the verse is still marked as before.
            let rows = ((try? engine.listFlatBookmarks()) ?? [])
                .filter { selection.isMarked(byRow: $0.verseKey, savedIn: $0.rewayahId) }
            let keys = Set(rows.map(\.verseKey) + selection.anchors).sorted()
            guard removeMarks(AnnotationBatchChangesModel(removeBookmarks: keys)) else { return }
            for vk in targetKeys {
                _ = engine.removeBookmark(verseKey: vk)
            }
            isBookmarked = false
        } else {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            // A verse that a stored row already marks gets no second row (`setUnitsBookmarked`).
            let rows = (try? engine.listFlatBookmarks()) ?? []
            let unmarked = verseSelections(of: selection)
                .filter { !Self.isBookmarked($0, in: rows) }
                .flatMap(\.anchors)
            var saved = true
            for anchor in unmarked {
                let vk = Self.verseKey(fromAnchor: anchor, fallback: verseKey)
                let lang = engine.currentLanguage()
                let surahName = surahs.first { $0.id == vk.surah }.map {
                    M5Formatting.surahDisplayName($0, language: lang)
                } ?? BayaanPlayerStudyL10n.surahNumberLabel(vk.surah, engine: engine, language: lang)
                let flat = FlatBookmarkModel(
                    id: "bm-\(anchor)",
                    verseKey: anchor,
                    surahNumber: vk.surah,
                    ayahNumber: vk.ayah,
                    pageNumber: pageNumber,
                    label: surahName,
                    rewayahId: rewayah,
                    createdAtMs: nowMs,
                    updatedAtMs: nowMs
                )
                let addedFlat = try? engine.addFlatBookmark(flat)
                guard addedFlat != true else { continue }
                // The older bookmark table has no word part, so it cannot hold a part of a verse.
                if VerseAnnotationAnchors.isSplitAnchor(anchor) {
                    saved = saved && addedFlat != nil
                    continue
                }
                let addedOld = engine.addBookmark(
                    Bookmark(
                        id: "bm-\(vk.keyString)",
                        verseKey: vk,
                        pageNumber: pageNumber,
                        label: surahName,
                        createdAtMs: nowMs
                    )
                )
                saved = saved && (addedOld || addedFlat != nil)
            }
            isBookmarked = saved
        }
    }

    static func isBookmarked(_ verse: VerseAnnotationAnchors, in rows: [FlatBookmarkModel]) -> Bool {
        rows.contains { verse.isMarked(byRow: $0.verseKey, savedIn: $0.rewayahId) }
    }

    /// One entry per selected verse. A range counts as bookmarked only when each of them is, and shows
    /// the highlight of the first one (`selectionAnnotations.ts`).
    func verseSelections(of selection: VerseAnnotationAnchors) -> [VerseAnnotationAnchors] {
        let units = selectedRewayahUnits(selection)
        guard !units.isEmpty else {
            return selection.anchors.map { anchor in
                let key = VerseAnnotationAnchors.Position(anchor)?.verseKey ?? verseKey
                return annotationAnchors(unitKeys: [anchor], hafsKeys: [key])
            }
        }
        return units.map { unit in
            annotationAnchors(
                unitKeys: [unit.key],
                hafsKeys: unit.hafsKeys.compactMap { VerseAnnotationAnchors.Position($0)?.verseKey }
            )
        }
    }

    private static func highlightColorKind(for hexOrKey: String) -> HighlightColorKind {
        let cleaned = hexOrKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let kind = HighlightColorKind(rawValue: cleaned) {
            return kind
        }
        if let swatch = BayaanHighlightPalette.swatches.first(where: {
            $0.hex.caseInsensitiveCompare(cleaned) == .orderedSame
                || $0.key.caseInsensitiveCompare(cleaned) == .orderedSame
        }), let kind = HighlightColorKind(rawValue: swatch.key) {
            return kind
        }
        return .yellow
    }

    private static func highlightHex(for kind: HighlightColorKind) -> String {
        BayaanHighlightPalette.swatches.first { $0.key == kind.rawValue }?.hex ?? "#FFF3B0"
    }

    static func verseKey(fromAnchor anchor: String, fallback: VerseKey) -> VerseKey {
        let parts = anchor.split(separator: ":")
        if parts.count >= 2, let s = UInt16(parts[0]), let a = UInt16(parts[1]) {
            return VerseKey(surah: s, ayah: a)
        }
        return fallback
    }

    func resolveActiveHighlight(
        for key: VerseKey,
        selection: VerseAnnotationAnchors,
        rewayah resolvedRewayah: RewayahId
    ) -> VerseHighlight? {
        let annotated = (try? engine.annotatedHighlightsForSurah(key.surah)) ?? []
        let marking = annotated.filter { selection.isMarked(byRow: $0.verseKey, savedIn: $0.rewayahId) }
        let ownRows = marking.filter { $0.rewayahId == resolvedRewayah }
        if let matched = ownRows.first(where: { selection.anchors.contains($0.verseKey) })
            ?? ownRows.first
            ?? marking.first(where: { $0.rewayahId == .hafs })
            ?? marking.first {
            return VerseHighlight(
                id: matched.id,
                verseKey: key,
                colorHex: Self.highlightHex(for: matched.color),
                updatedAtMs: matched.updatedAtMs
            )
        }
        // Annotated rows know which part of a verse they mark; this older list does not.
        guard annotated.isEmpty else { return nil }
        let first = selection.anchors.first.map { Self.verseKey(fromAnchor: $0, fallback: key) } ?? key
        return engine.highlights(forSurah: first.surah).first { $0.verseKey == first && !$0.colorHex.isEmpty }
    }

    public func startNewNoteDraft() {
        activeNoteId = nil
        noteDraft = ""
    }

    public func selectNoteForEditing(_ note: MultiVerseNoteModel) {
        activeNoteId = note.id
        noteDraft = note.content
    }

    public func setHighlightColor(_ hexOrKey: String, pageNumber: UInt16?) {
        let selection = annotationAnchors()
        let anchors = selection.anchors
        let kind = Self.highlightColorKind(for: hexOrKey)
        let resolvedHex = BayaanHighlightPalette.swatches.first {
            $0.key.caseInsensitiveCompare(hexOrKey) == .orderedSame
                || $0.hex.caseInsensitiveCompare(hexOrKey) == .orderedSame
        }?.hex ?? Self.highlightHex(for: kind)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        var lastSaved: AnnotatedHighlightModel?
        for anchor in anchors {
            let anchorKey = Self.verseKey(fromAnchor: anchor, fallback: verseKey)
            let model = AnnotatedHighlightModel(
                id: "hl-\(anchor)",
                verseKey: anchor,
                surahNumber: anchorKey.surah,
                ayahNumber: anchorKey.ayah,
                color: kind,
                pageNumber: pageNumber,
                rewayahId: rewayah,
                createdAtMs: nowMs,
                updatedAtMs: nowMs
            )
            if let saved = try? engine.upsertAnnotatedHighlight(model) {
                lastSaved = saved
            }
        }

        let firstVerse = verseSelections(of: selection).first ?? selection
        if let resolved = resolveActiveHighlight(for: verseKey, selection: firstVerse, rewayah: rewayah) {
            activeHighlight = resolved
        } else if let saved = lastSaved {
            // Headless mock engine fallback when `annotatedHighlightsForSurah` is not persisted
            activeHighlight = VerseHighlight(
                id: saved.id,
                verseKey: verseKey,
                colorHex: resolvedHex,
                updatedAtMs: saved.updatedAtMs
            )
        } else {
            activeHighlight = VerseHighlight(
                id: "hl-\(anchors.first ?? verseKey.keyString)",
                verseKey: verseKey,
                colorHex: resolvedHex,
                updatedAtMs: nowMs
            )
        }
    }

    /// The Highlight row of the actions menu (`handleHighlight`): takes an existing highlight off and returns
    /// true, so the sheet closes; otherwise opens the colours.
    func removeHighlightOrChooseColor() -> Bool {
        guard activeHighlight != nil else {
            openScreen(.highlight)
            return false
        }
        clearHighlight()
        return true
    }

    public func clearHighlight() {
        let selection = annotationAnchors()
        let targetKeys = hafsKeys.isEmpty ? [verseKey] : hafsKeys
        let rows = Set(selection.anchors.compactMap { VerseAnnotationAnchors.Position($0)?.verseKey.surah })
            .flatMap { (try? engine.annotatedHighlightsForSurah($0)) ?? [] }
            .filter { selection.isMarked(byRow: $0.verseKey, savedIn: $0.rewayahId) }
        if rows.isEmpty {
            for vk in targetKeys {
                _ = try? engine.deleteHighlightsForVerse(verseKey: vk)
            }
        } else {
            // Exactly the rows that mark the verse, in one transaction.
            let keys = Set(rows.map(\.verseKey)).sorted()
            guard removeMarks(AnnotationBatchChangesModel(removeHighlights: keys)) else { return }
        }
        activeHighlight = nil
    }

    private func removeMarks(_ changes: AnnotationBatchChangesModel) -> Bool {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        return (try? engine.applyAnnotationChanges(changes, nowMs: nowMs)) != nil
    }

    @discardableResult
    public func saveNote(tags: [String] = ["mushaf"], createNew: Bool = false) -> VerseNote? {
        let trimmed = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let selection = annotationAnchors()
        let anchors = selection.anchors
        let primaryAnchor = anchors.first ?? verseKey.keyString
        let primaryKey = Self.verseKey(fromAnchor: primaryAnchor, fallback: verseKey)

        let resolvedId: String
        if !createNew, let editId = activeNoteId,
           (try? engine.updateNoteContent(id: editId, content: trimmed, updatedAtMs: nowMs)) == true
        {
            resolvedId = editId
        } else {
            let newId = "note-\(nowMs)-\(UUID().uuidString.prefix(8))"
            let multi = MultiVerseNoteModel(
                id: newId,
                verseKey: primaryAnchor,
                surahNumber: primaryKey.surah,
                ayahNumber: primaryKey.ayah,
                content: trimmed,
                verseKeys: anchors,
                tags: tags,
                rewayahId: rewayah,
                createdAtMs: nowMs,
                updatedAtMs: nowMs
            )
            do {
                try engine.addMultiVerseNote(multi)
            } catch {
                // Neither write reached the database: keep the draft for another try.
                guard engine.upsertNote(
                    VerseNote(
                        id: newId,
                        verseKey: verseKey,
                        body: trimmed,
                        tags: tags,
                        updatedAtMs: nowMs
                    )
                ) else { return nil }
            }
            resolvedId = newId
        }

        verseNotes = notes(for: selection)
        activeNoteId = nil
        let note = VerseNote(
            id: resolvedId,
            verseKey: verseKey,
            body: trimmed,
            tags: tags,
            updatedAtMs: nowMs
        )
        existingNote = note
        noteDraft = ""
        return note
    }

    public func deleteNote(id overrideId: String? = nil) {
        let targetId = overrideId ?? activeNoteId ?? existingNote?.id
        guard let targetId else { return }
        // Real SQLite DELETE via Rust `BayaanEngine::delete_note` (zero zombie empty rows!).
        _ = try? engine.deleteNote(id: targetId)
        let remaining = notes(for: annotationAnchors())
        verseNotes = remaining
        activeNoteId = nil
        noteDraft = ""
        if let next = remaining.first {
            existingNote = VerseNote(
                id: next.id,
                verseKey: verseKey,
                body: next.content,
                tags: next.tags,
                updatedAtMs: next.updatedAtMs
            )
        } else {
            existingNote = nil
        }
    }
}
