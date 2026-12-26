import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanCoreModels.HighlightColorKind {
    func toFfi() -> BayaanFFI.FfiHighlightColor {
        switch self {
        case .yellow: return .yellow
        case .green: return .green
        case .blue: return .blue
        case .orange: return .orange
        case .purple: return .purple
        }
    }
}

extension BayaanFFI.FfiHighlightColor {
    func toCoreModel() -> BayaanCoreModels.HighlightColorKind {
        switch self {
        case .yellow: return .yellow
        case .green: return .green
        case .blue: return .blue
        case .orange: return .orange
        case .purple: return .purple
        }
    }
}

extension BayaanCoreModels.FlatBookmarkModel {
    func toFfi() -> BayaanFFI.FfiFlatBookmark {
        BayaanFFI.FfiFlatBookmark(
            id: id,
            verseKey: verseKey,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            pageNumber: pageNumber,
            label: label,
            rewayahId: rewayahId.toFfi(),
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanFFI.FfiFlatBookmark {
    func toCoreModel() -> BayaanCoreModels.FlatBookmarkModel {
        BayaanCoreModels.FlatBookmarkModel(
            id: id,
            verseKey: verseKey,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            pageNumber: pageNumber,
            label: label,
            rewayahId: rewayahId.toCoreModel(),
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanCoreModels.MultiVerseNoteModel {
    func toFfi() -> BayaanFFI.FfiMultiVerseNote {
        BayaanFFI.FfiMultiVerseNote(
            id: id,
            verseKey: verseKey,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            content: content,
            verseKeys: verseKeys,
            tags: tags,
            rewayahId: rewayahId.toFfi(),
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanFFI.FfiMultiVerseNote {
    func toCoreModel() -> BayaanCoreModels.MultiVerseNoteModel {
        BayaanCoreModels.MultiVerseNoteModel(
            id: id,
            verseKey: verseKey,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            content: content,
            verseKeys: verseKeys,
            tags: tags,
            rewayahId: rewayahId.toCoreModel(),
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanCoreModels.AnnotatedHighlightModel {
    func toFfi() -> BayaanFFI.FfiAnnotatedHighlight {
        BayaanFFI.FfiAnnotatedHighlight(
            id: id,
            verseKey: verseKey,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            color: color.toFfi(),
            pageNumber: pageNumber,
            rewayahId: rewayahId.toFfi(),
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanFFI.FfiAnnotatedHighlight {
    func toCoreModel() -> BayaanCoreModels.AnnotatedHighlightModel {
        BayaanCoreModels.AnnotatedHighlightModel(
            id: id,
            verseKey: verseKey,
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            color: color.toCoreModel(),
            pageNumber: pageNumber,
            rewayahId: rewayahId.toCoreModel(),
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanCoreModels.AnnotationBatchChangesModel {
    func toFfi() -> BayaanFFI.FfiAnnotationBatchChanges {
        BayaanFFI.FfiAnnotationBatchChanges(
            removeBookmarks: removeBookmarks,
            addBookmarks: addBookmarks.map {
                BayaanFFI.FfiAnnotationBatchBookmark(
                    verseKey: $0.verseKey,
                    pageNumber: $0.pageNumber,
                    label: $0.label,
                    rewayahId: $0.rewayahId.toFfi()
                )
            },
            removeHighlights: removeHighlights,
            upsertHighlights: upsertHighlights.map {
                BayaanFFI.FfiAnnotationBatchHighlight(
                    verseKey: $0.verseKey,
                    color: $0.color.toFfi(),
                    pageNumber: $0.pageNumber,
                    rewayahId: $0.rewayahId.toFfi(),
                    createdAtOf: $0.createdAtOf
                )
            }
        )
    }
}
