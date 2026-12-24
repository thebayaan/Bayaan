import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.SearchHit {
    func toCoreModel(pageNumber: UInt16) -> BayaanCoreModels.SearchHit {
        let vk = verseKey.toCoreModel()
        return BayaanCoreModels.SearchHit(
            verseKey: vk,
            arabicSnippet: snippet ?? vk.keyString,
            translationSnippet: "",
            pageNumber: pageNumber,
            score: score,
            matches: matches.map {
                BayaanCoreModels.SearchMatchSpanModel(position: $0.position, length: $0.length)
            }
        )
    }
}

extension BayaanFFI.FfiUnifiedCatalogHit {
    func toCoreModel() -> BayaanCoreModels.UnifiedCatalogHitModel {
        switch self {
        case let .surah(surahId, score):
            return .surah(surahId: surahId, score: score)
        case let .reciter(reciterId, score):
            return .reciter(reciterId: reciterId, score: score)
        }
    }
}

extension BayaanCoreModels.RecentSearchItemKindModel {
    func toFfi() -> BayaanFFI.FfiRecentSearchItemKind {
        switch self {
        case .surah: return .surah
        case .reciter: return .reciter
        case .verse: return .verse
        }
    }
}

extension BayaanFFI.FfiRecentSearchItemKind {
    func toCoreModel() -> BayaanCoreModels.RecentSearchItemKindModel {
        switch self {
        case .surah: return .surah
        case .reciter: return .reciter
        case .verse: return .verse
        }
    }
}

extension BayaanCoreModels.RecentSearchItemModel {
    func toFfi() -> BayaanFFI.FfiRecentSearchItem {
        BayaanFFI.FfiRecentSearchItem(
            kind: kind.toFfi(),
            targetId: targetId,
            positions: positions,
            displayLabel: displayLabel,
            payloadJson: payloadJson,
            timestampMs: timestampMs
        )
    }
}

extension BayaanFFI.FfiRecentSearchItem {
    func toCoreModel() -> BayaanCoreModels.RecentSearchItemModel {
        BayaanCoreModels.RecentSearchItemModel(
            kind: kind.toCoreModel(),
            targetId: targetId,
            positions: positions,
            displayLabel: displayLabel,
            payloadJson: payloadJson,
            timestampMs: timestampMs
        )
    }
}
