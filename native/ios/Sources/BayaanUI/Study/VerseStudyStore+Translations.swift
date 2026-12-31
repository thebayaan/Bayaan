import BayaanCoreModels
import Foundation

extension VerseStudyStore {
    /// Reads the edition lists and texts again after the Translations & Tafaseer page closes.
    /// The selection, the shown verse and the screen stay.
    func reloadContentEditions() {
        if let settings = try? engine.getAppSettings() {
            let ids = settings.activeTranslationIds.filter { !$0.isEmpty }
            selectedTranslationIds = ids.isEmpty ? [BayaanTranslationDefaults.editionId] : ids
        }
        selectedTafseerId = Self.savedTafseerId(in: engine)
        availableTranslations = dataSource?.getAvailableTranslations() ?? []
        availableTafaseer = dataSource?.getAvailableTafaseer() ?? []
        reloadTranslations()
        reloadTafseer()
    }

    public func toggleTranslationEdition(_ editionId: String) {
        if let idx = selectedTranslationIds.firstIndex(of: editionId) {
            if selectedTranslationIds.count > 1 {
                selectedTranslationIds.remove(at: idx)
            }
        } else {
            selectedTranslationIds.append(editionId)
        }
        reloadTranslations()
    }

    public func reorderTranslationEdition(fromIndex: Int, toIndex: Int) {
        guard selectedTranslationIds.indices.contains(fromIndex),
              selectedTranslationIds.indices.contains(toIndex),
              fromIndex != toIndex else { return }
        let moved = selectedTranslationIds.remove(at: fromIndex)
        selectedTranslationIds.insert(moved, at: toIndex)
        reloadTranslations()
    }

    public func selectTafseerEdition(_ editionId: String) {
        selectedTafseerId = editionId
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(setActiveTafseer: true, activeTafseerId: editionId)
        )
        _ = try? engine.deletePreference(key: Self.activeTafseerClearedKey)
        reloadTafseer()
    }

    /// Says for each Hafs verse of the page that the rewayah divides that its whole translation or tafsir is
    /// shown (`sharedHafsVerseNote`).
    func pagerNotes(language: LanguageCode) -> [String] {
        guard let page = pagerPage else { return [] }
        let isTafseer = activeScreen == .tafseer
        if isTafseer {
            guard let tafseer, TafseerPassages.hasText(tafseer) else { return [] }
        }
        return page.dividedVerses.map { sharedHafsVerseNote($0, isTafseer: isTafseer, language: language) }
    }

    func sharedHafsVerseNote(
        _ divided: VersePagerPage.DividedVerse,
        isTafseer: Bool,
        language: LanguageCode
    ) -> String {
        BayaanPlayerStudyL10n.tWith(
            isTafseer ? "native:verseUnits.sharedTafseer" : "native:verseUnits.sharedTranslation",
            params: [
                TranslationParam(key: "hafs", value: divided.hafsKey.keyString),
                TranslationParam(
                    key: "rewayah",
                    value: BayaanPlayerStudyL10n.shortRewayah(rewayah, engine: engine, language: language)
                ),
                TranslationParam(key: "verses", value: Self.list(divided.unitKeys, language: language)),
            ],
            engine: engine,
            language: language,
            en: isTafseer
                ? "Tafsir of all of Hafs {{hafs}}, which {{rewayah}} divides between verses {{verses}}."
                : "Translation of all of Hafs {{hafs}}, which {{rewayah}} divides between verses {{verses}}.",
            ar: isTafseer
                ? "تفسير الآية {{hafs}} برواية حفص كاملةً، وهي في رواية {{rewayah}} مقسومة بين {{verses}}."
                : "ترجمة الآية {{hafs}} برواية حفص كاملةً، وهي في رواية {{rewayah}} مقسومة بين {{verses}}."
        )
    }

    /// "1:6 and 1:7" or "22:19, 22:20 and 22:21".
    private static func list(_ keys: [String], language: LanguageCode) -> String {
        guard let last = keys.last, keys.count > 1 else { return keys.first ?? "" }
        let head = keys.dropLast().joined(separator: language == .ar ? "، " : ", ")
        return language == .ar ? "\(head) و\(last)" : "\(head) and \(last)"
    }

    public nonisolated static func adjacentVerseKey(current: VerseKey, delta: Int) -> VerseKey? {
        guard delta != 0 else { return current }
        if delta > 0 {
            let maxAyah = QuranCatalog.verseCount(forSurah: current.surah)
            if current.ayah < maxAyah {
                return VerseKey(surah: current.surah, ayah: current.ayah + 1)
            } else if current.surah < 114 {
                return VerseKey(surah: current.surah + 1, ayah: 1)
            }
            return nil
        } else {
            if current.ayah > 1 {
                return VerseKey(surah: current.surah, ayah: current.ayah - 1)
            } else if current.surah > 1 {
                let prevSurah = current.surah - 1
                let lastAyah = QuranCatalog.verseCount(forSurah: prevSurah)
                return VerseKey(surah: prevSurah, ayah: lastAyah)
            }
            return nil
        }
    }
}
