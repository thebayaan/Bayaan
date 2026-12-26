import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiUserUpload {
    func toCoreModel() -> BayaanCoreModels.UserUploadRecord {
        BayaanCoreModels.UserUploadRecord(
            id: id,
            localPath: localPath,
            originalFilename: originalFilename,
            title: title,
            reciterId: reciterId,
            customReciterId: customReciterId,
            surahNumber: surahNumber,
            startVerse: startVerse,
            endVerse: endVerse,
            durationMs: durationMs,
            rewayah: rewayah,
            style: style,
            isPersonal: isPersonal,
            uploadType: uploadType?.toCoreModel(),
            category: category?.toCoreModel(),
            recordingType: recordingType?.toCoreModel(),
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanCoreModels.UserUploadRecord {
    func toFfi() -> BayaanFFI.FfiUserUpload {
        BayaanFFI.FfiUserUpload(
            id: id,
            localPath: localPath,
            originalFilename: originalFilename,
            title: title,
            reciterId: reciterId,
            customReciterId: customReciterId,
            surahNumber: surahNumber,
            startVerse: startVerse,
            endVerse: endVerse,
            durationMs: durationMs,
            uploadType: uploadType?.toFfi(),
            category: category?.toFfi(),
            rewayah: rewayah,
            style: style,
            recordingType: recordingType?.toFfi(),
            isPersonal: isPersonal,
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanCoreModels.UserUploadTypeKind {
    func toFfi() -> BayaanFFI.FfiUserUploadType {
        self == .surah ? .surah : .other
    }
}

extension BayaanFFI.FfiUserUploadType {
    func toCoreModel() -> BayaanCoreModels.UserUploadTypeKind {
        self == .surah ? .surah : .other
    }
}

extension BayaanCoreModels.UserUploadCategoryKind {
    func toFfi() -> BayaanFFI.FfiUserUploadCategory {
        switch self {
        case .dua: return .dua
        case .lecture: return .lecture
        case .tafsir: return .tafsir
        case .other: return .other
        }
    }
}

extension BayaanFFI.FfiUserUploadCategory {
    func toCoreModel() -> BayaanCoreModels.UserUploadCategoryKind {
        switch self {
        case .dua: return .dua
        case .lecture: return .lecture
        case .tafsir: return .tafsir
        case .other: return .other
        }
    }
}

extension BayaanCoreModels.UploadRecordingTypeKind {
    func toFfi() -> BayaanFFI.FfiUploadRecordingType {
        self == .studio ? .studio : .salah
    }
}

extension BayaanFFI.FfiUploadRecordingType {
    func toCoreModel() -> BayaanCoreModels.UploadRecordingTypeKind {
        self == .studio ? .studio : .salah
    }
}

extension BayaanCoreModels.FieldPatchModel where Value == String {
    func toFfiStringPatch() -> BayaanFFI.FfiStringPatch {
        switch self {
        case .keep: return .keep
        case let .set(value): return .set(value: value)
        case .clear: return .clear
        }
    }
}

extension BayaanCoreModels.FieldPatchModel where Value == UInt16 {
    func toFfiU16Patch() -> BayaanFFI.FfiU16Patch {
        switch self {
        case .keep: return .keep
        case let .set(value): return .set(value: value)
        case .clear: return .clear
        }
    }
}

extension BayaanCoreModels.FieldPatchModel where Value == UInt64 {
    func toFfiU64Patch() -> BayaanFFI.FfiU64Patch {
        switch self {
        case .keep: return .keep
        case let .set(value): return .set(value: value)
        case .clear: return .clear
        }
    }
}

extension BayaanCoreModels.UserUploadOrganizeUpdateModel {
    func toFfi() -> BayaanFFI.FfiUserUploadOrganizeUpdate {
        let upType: BayaanFFI.FfiUploadTypePatch
        switch uploadType {
        case .keep: upType = .keep
        case let .set(v): upType = .set(value: v.toFfi())
        case .clear: upType = .clear
        }

        let cat: BayaanFFI.FfiUploadCategoryPatch
        switch category {
        case .keep: cat = .keep
        case let .set(v): cat = .set(value: v.toFfi())
        case .clear: cat = .clear
        }

        let recType: BayaanFFI.FfiUploadRecordingTypePatch
        switch recordingType {
        case .keep: recType = .keep
        case let .set(v): recType = .set(value: v.toFfi())
        case .clear: recType = .clear
        }

        return BayaanFFI.FfiUserUploadOrganizeUpdate(
            uploadType: upType,
            title: title.toFfiStringPatch(),
            category: cat,
            reciterId: reciterId.toFfiStringPatch(),
            customReciterId: customReciterId.toFfiStringPatch(),
            surahNumber: surahNumber.toFfiU16Patch(),
            startVerse: startVerse.toFfiU16Patch(),
            endVerse: endVerse.toFfiU16Patch(),
            rewayah: rewayah.toFfiStringPatch(),
            style: style.toFfiStringPatch(),
            recordingType: recType,
            durationMs: durationMs.toFfiU64Patch(),
            isPersonal: isPersonal
        )
    }
}

extension BayaanFFI.FfiUploadDeletionCascadeReport {
    func toCoreModel() -> BayaanCoreModels.UploadDeletionCascadeReportModel {
        BayaanCoreModels.UploadDeletionCascadeReportModel(
            uploadsDeleted: uploadsDeleted,
            lovedRemoved: lovedRemoved,
            playlistItemsRemoved: playlistItemsRemoved,
            listeningHistoryRemoved: listeningHistoryRemoved,
            filePathsToDelete: filePathsToDelete
        )
    }
}

extension BayaanFFI.FfiShareExtensionMediaFile {
    func toCoreModel() -> BayaanCoreModels.ShareExtensionMediaFileModel {
        BayaanCoreModels.ShareExtensionMediaFileModel(
            path: path,
            mimeType: mimeType,
            fileName: fileName,
            fileSize: fileSize,
            durationMs: durationMs
        )
    }
}

extension BayaanCoreModels.ShareExtensionMediaFileModel {
    func toFfi() -> BayaanFFI.FfiShareExtensionMediaFile {
        BayaanFFI.FfiShareExtensionMediaFile(
            path: path,
            mimeType: mimeType,
            fileName: fileName,
            fileSize: fileSize,
            durationMs: durationMs
        )
    }
}

extension BayaanFFI.FfiShareExtensionHandoff {
    func toCoreModel() -> BayaanCoreModels.ShareExtensionHandoffModel {
        BayaanCoreModels.ShareExtensionHandoffModel(
            appGroupId: appGroupId,
            defaultsKey: defaultsKey,
            nonce: nonce,
            redirectType: redirectType,
            audioFiles: audioFiles.map { $0.toCoreModel() },
            skippedNonAudioCount: skippedNonAudioCount
        )
    }
}

extension BayaanCoreModels.ShareExtensionHandoffModel {
    func toFfi() -> BayaanFFI.FfiShareExtensionHandoff {
        BayaanFFI.FfiShareExtensionHandoff(
            appGroupId: appGroupId,
            defaultsKey: defaultsKey,
            nonce: nonce,
            redirectType: redirectType,
            audioFiles: audioFiles.map { $0.toFfi() },
            skippedNonAudioCount: skippedNonAudioCount
        )
    }
}

extension BayaanFFI.FfiCustomReciter {
    func toCoreModel() -> BayaanCoreModels.CustomReciterRecord {
        BayaanCoreModels.CustomReciterRecord(
            id: id,
            name: name,
            imageUri: imageUri,
            createdAtMs: createdAtMs
        )
    }
}
