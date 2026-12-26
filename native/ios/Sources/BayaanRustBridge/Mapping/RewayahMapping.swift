import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanCoreModels.RewayahId {
    func toFfi() -> BayaanFFI.RewayahId {
        switch self {
        case .hafs: return .hafs
        case .warsh: return .warsh
        case .qalun: return .qalun
        case .shubah: return .shubah
        case .duri: return .duri
        case .susi: return .susi
        case .bazzi: return .bazzi
        case .qunbul: return .qunbul
        }
    }
}

extension BayaanFFI.RewayahId {
    func toCoreModel() -> BayaanCoreModels.RewayahId {
        switch self {
        case .hafs: return .hafs
        case .warsh: return .warsh
        case .qalun: return .qalun
        case .shubah: return .shubah
        case .duri: return .duri
        case .susi: return .susi
        case .bazzi: return .bazzi
        case .qunbul: return .qunbul
        }
    }
}

extension BayaanFFI.FfiQiraatTeacherInfo {
    func toCoreModel() -> BayaanCoreModels.QiraatTeacherInfoModel {
        BayaanCoreModels.QiraatTeacherInfoModel(
            key: key,
            i18nPersonKey: i18nPersonKey,
            nameEn: nameEn,
            nameAr: nameAr
        )
    }
}

extension BayaanFFI.FfiCanonicalRewayahEntry {
    func toCoreModel() -> BayaanCoreModels.CanonicalRewayahEntryModel {
        BayaanCoreModels.CanonicalRewayahEntryModel(
            slug: slug,
            rewayatId: rewayatId,
            canonicalRewayahId: canonicalRewayahId,
            canonicalApiName: canonicalApiName,
            displayName: displayName,
            displayNameAr: displayNameAr,
            description: description,
            teacher: teacher,
            student: student,
            aliases: aliases,
            mushafRewayah: mushafRewayah?.toCoreModel()
        )
    }
}

extension BayaanFFI.FfiResolvedRewayatTeacherStudent {
    func toCoreModel() -> BayaanCoreModels.ResolvedRewayatTeacherStudentModel {
        BayaanCoreModels.ResolvedRewayatTeacherStudentModel(
            teacher: teacher,
            student: student,
            canonicalSlug: canonicalSlug,
            canonicalRewayahId: canonicalRewayahId,
            displayName: displayName
        )
    }
}

extension BayaanFFI.FfiAvailableRewayatChip {
    func toCoreModel() -> BayaanCoreModels.AvailableRewayatChipModel {
        BayaanCoreModels.AvailableRewayatChipModel(
            key: key,
            labelEn: labelEn,
            labelAr: labelAr,
            reciterCount: reciterCount
        )
    }
}
