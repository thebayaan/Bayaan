import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanCoreModels.RecitationStyleKind {
    func toFfi() -> BayaanFFI.RecitationStyle {
        switch self {
        case .murattal: return .murattal
        case .mojawwad: return .mujawwad
        case .muallim: return .muallim
        }
    }
}

extension BayaanFFI.RecitationStyle {
    func toCoreModel() -> BayaanCoreModels.RecitationStyleKind {
        switch self {
        case .murattal, .hadr, .unknown: return .murattal
        case .mujawwad: return .mojawwad
        case .muallim: return .muallim
        }
    }
}

extension BayaanCoreModels.ReciterCollectionKind {
    func toFfi() -> BayaanFFI.FfiReciterCollectionKind {
        switch self {
        case .featured: return .featured
        case .trending: return .trending
        case .bayaanOriginals: return .bayaanOriginals
        case .tajweed: return .tajweed
        case .memorization: return .memorization
        case .beginnerFriendly: return .beginnerFriendly
        case .diverseRewayat: return .diverseRewayat
        }
    }
}

extension BayaanFFI.FfiCatalogRewayahStream {
    func toCoreModel() -> BayaanCoreModels.CatalogRewayatStream {
        BayaanCoreModels.CatalogRewayatStream(
            id: id,
            reciterId: reciterId,
            rawName: rawName,
            slug: slug,
            displayName: displayName,
            mushafRewayah: mushafRewayah?.toCoreModel(),
            rawStyle: rawStyle,
            style: style.toCoreModel(),
            serverUrl: serverUrl,
            surahTotal: surahTotal,
            surahList: surahList,
            sourceType: sourceType,
            hasTimestamps: hasTimestamps,
            timestampsSurahList: timestampsSurahList
        )
    }
}

extension BayaanFFI.FfiCatalogReciter {
    func toCoreModel() -> BayaanCoreModels.CatalogReciter {
        BayaanCoreModels.CatalogReciter(
            id: id,
            name: name,
            nameArabic: nameArabic,
            slug: slug,
            imageUrl: imageUrl,
            date: date,
            rewayat: rewayat.map { $0.toCoreModel() }
        )
    }
}

extension BayaanFFI.FfiSystemPlaylistSpec {
    func toCoreModel() -> BayaanCoreModels.SystemPlaylistSpec {
        BayaanCoreModels.SystemPlaylistSpec(
            id: id,
            title: title,
            subtitle: subtitle,
            description: description,
            backgroundColor: backgroundColor,
            surahIds: surahIds,
            heightMultiplier: heightMultiplier,
            order: order
        )
    }
}

extension BayaanFFI.FfiBentoColumn {
    func toCoreModel() -> BayaanCoreModels.BentoColumnKind {
        self == .left ? .left : .right
    }
}

extension BayaanFFI.FfiSystemPlaylistLocalizedMeta {
    func toCoreModel() -> BayaanCoreModels.SystemPlaylistLocalizedMetaModel {
        BayaanCoreModels.SystemPlaylistLocalizedMetaModel(
            id: id,
            titleEn: titleEn,
            subtitleEn: subtitleEn,
            descriptionEn: descriptionEn,
            titleAr: titleAr,
            subtitleAr: subtitleAr,
            descriptionAr: descriptionAr,
            backgroundColor: backgroundColor,
            surahIds: surahIds,
            heightMultiplier: heightMultiplier,
            column: column.toCoreModel(),
            order: order,
            estimatedDurationSecs: estimatedDurationSecs
        )
    }
}

extension BayaanCoreModels.ReciterBrowseSortModeKind {
    func toFfi() -> BayaanFFI.FfiReciterBrowseSortMode {
        switch self {
        case .featured: return .featured
        case .alphabetical: return .alphabetical
        case .favorites: return .favorites
        }
    }
}

extension BayaanCoreModels.BrowseRecitersFilterModel {
    func toFfi() -> BayaanFFI.FfiBrowseRecitersFilter {
        BayaanFFI.FfiBrowseRecitersFilter(
            surahId: surahId,
            query: query,
            teacher: teacher,
            student: student,
            styles: styles,
            rewayatChipKeys: rewayatChipKeys,
            sortBy: sortBy.toFfi()
        )
    }
}
