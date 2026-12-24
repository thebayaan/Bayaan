import BayaanCoreModels
import SwiftUI

extension QuickJumpSheetView {
    var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Verses in the numbering of the rewayah on screen

    func units(forSurah surah: UInt16) -> [VerseUnitModel] {
        verseUnits.units(forSurah: surah, rewayah: store.rewayah)
    }

    /// The verse number typed in the search; `nil` for Hafs, where the navigation parser reads it.
    private var typedVerse: (surah: UInt16, ayah: Int)? {
        guard store.rewayah != .hafs, !trimmedQuery.isEmpty else { return nil }
        let engine = store.engine
        let script = store.script
        return MushafSearchVerses.typedVerse(in: trimmedQuery) {
            engine.parseNavigationCommand(input: $0, script: script)
        }
    }

    private var parsedResults: [QuickJumpResult] {
        QuickJumpParser.parse(
            rawQuery: trimmedQuery,
            script: store.script,
            surahs: store.surahs,
            engine: store.engine
        )
    }

    /// The verse the query names, by number or by a name such as Ayat al-Kursi.
    var navigationVerseTarget: MushafVerseTarget? {
        if let typed = typedVerse {
            return MushafSearchVerses.queryTarget(
                surah: typed.surah,
                ayah: typed.ayah,
                rewayah: store.rewayah,
                units: units(forSurah: typed.surah)
            )
        }
        for case .verse(let vk, _, _, _) in parsedResults {
            return namedVerseTarget(vk)
        }
        return nil
    }

    private func namedVerseTarget(_ verseKey: VerseKey) -> MushafVerseTarget? {
        MushafSearchVerses.hitTarget(
            verseKey: verseKey,
            position: 1,
            rewayah: store.rewayah,
            units: units(forSurah: verseKey.surah)
        )
    }

    var navigationResults: [QuickJumpResult] {
        if typedVerse != nil {
            return navigationVerseTarget.map { [shownVerseResult($0)] } ?? []
        }
        let parsed = parsedResults
        guard store.rewayah != .hafs else { return parsed }
        return parsed.map { result in
            // A named verse (Ayat al-Kursi) is a Hafs key.
            guard case .verse(let vk, _, _, _) = result else { return result }
            return namedVerseResult(vk)
        }
    }

    private func namedVerseResult(_ verseKey: VerseKey) -> QuickJumpResult {
        if let target = namedVerseTarget(verseKey) { return shownVerseResult(target) }
        return verseResult(verseKey, displayKey: verseKey.keyString, ayah: verseKey.ayah, rewayah: .hafs)
    }

    private func shownVerseResult(_ target: MushafVerseTarget) -> QuickJumpResult {
        verseResult(
            target.pageVerseKey,
            displayKey: target.displayKey,
            ayah: target.ayah,
            rewayah: target.rewayah
        )
    }

    private func verseResult(
        _ pageVerseKey: VerseKey,
        displayKey: String,
        ayah: UInt16,
        rewayah: RewayahId
    ) -> QuickJumpResult {
        let surahName = localizedSurahName(forId: pageVerseKey.surah)
        let verse = t(
            "reader:search.verse",
            params: [TranslationParam(key: "number", value: "\(ayah)")],
            fallbackEn: "Verse \(ayah)",
            fallbackAr: "آية \(localizedDigits(Int(ayah)))"
        )
        return .verse(
            verseKey: pageVerseKey,
            surahName: surahName,
            primaryLabel: "\(surahName) \(localizedDigits(displayKey))",
            secondaryLabel: "\(verse) · \(store.localizedShortRewayahLabel(rewayah))"
        )
    }

    func hitLabel(_ hit: SearchHit) -> String {
        let reference = MushafSearchVerses.hitReference(
            verseKey: hit.verseKey,
            position: hit.matchedPositions.first ?? 1,
            rewayah: store.rewayah,
            units: units(forSurah: hit.verseKey.surah)
        )
        let verse = "\(localizedSurahName(forId: hit.verseKey.surah)) \(localizedDigits(reference.key))"
        guard let rewayah = reference.rewayah else { return verse }
        return "\(verse) · \(store.localizedShortRewayahLabel(rewayah))"
    }

    /// Surahs whose verses the sheet names now.
    var unitsRequest: SearchVerseUnits.Request {
        guard store.rewayah != .hafs else { return .init(rewayah: .hafs, surahs: []) }
        var surahs = [selectedAyahSurah]
        if let typed = typedVerse {
            surahs.append(typed.surah)
        } else if !trimmedQuery.isEmpty {
            for case .verse(let vk, _, _, _) in navigationResults { surahs.append(vk.surah) }
        } else {
            surahs += searchHistory.compactMap(\.anchorSurah)
        }
        surahs += quranResults?.visibleHits.map(\.verseKey.surah) ?? []
        return .init(rewayah: store.rewayah, surahs: surahs)
    }

    func loadVerseUnits(_ request: SearchVerseUnits.Request) async {
        let missing = verseUnits.missing(from: request)
        guard !missing.isEmpty else { return }
        let engine = store.engine
        let rewayah = request.rewayah
        let loaded = await Task.detached(priority: .userInitiated) { () -> [UInt16: [VerseUnitModel]] in
            var bySurah: [UInt16: [VerseUnitModel]] = [:]
            for surah in missing {
                bySurah[surah] = (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
            }
            return bySurah
        }.value
        guard !Task.isCancelled else { return }
        verseUnits.add(loaded, rewayah: rewayah)
    }
}
