import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanCoreModels.MushafScript {
    func toFfi() -> BayaanFFI.MushafScript {
        switch self {
        case .madani1405: return .madani1405
        case .madani1421: return .madani1421
        case .madani1441: return .madani1441
        case .indoPak: return .indoPak
        case .qcfV1: return .qcfV1
        case .qcfV2: return .qcfV2
        }
    }
}

extension BayaanFFI.MushafScript {
    func toCoreModel() -> BayaanCoreModels.MushafScript {
        switch self {
        case .madani1405: return .madani1405
        case .madani1421: return .madani1421
        case .madani1441: return .madani1441
        case .indoPak: return .indoPak
        case .qcfV1: return .qcfV1
        case .qcfV2: return .qcfV2
        }
    }
}

extension BayaanFFI.FfiMushafSessionState {
    func toCoreModel() -> BayaanCoreModels.MushafSessionStateModel {
        BayaanCoreModels.MushafSessionStateModel(
            script: script.toCoreModel(),
            rewayah: rewayah.toCoreModel(),
            page: page,
            viewMode: viewMode,
            lastVerseKey: lastVerseKey?.toCoreModel(),
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanCoreModels.MushafSessionStateModel {
    func toFfi() -> BayaanFFI.FfiMushafSessionState {
        BayaanFFI.FfiMushafSessionState(
            script: script.toFfi(),
            rewayah: rewayah.toFfi(),
            page: page,
            viewMode: viewMode,
            lastVerseKey: lastVerseKey?.toFfi(),
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanFFI.PageLayout {
    func toCoreModel() -> BayaanCoreModels.PageLayout {
        BayaanCoreModels.PageLayout(
            pageNumber: pageNumber,
            script: script.toCoreModel(),
            rewayah: rewayah.toCoreModel(),
            juzNumber: juzNumber ?? CanonicalMadaniPageLookup.juzForPage(pageNumber),
            hizbNumber: hizbNumber ?? CanonicalMadaniPageLookup.hizbForPage(pageNumber),
            lines: lines.map { line in
                let lt: BayaanCoreModels.MushafLineType = switch line.lineType {
                case .ayah: .ayah
                case .basmallah: .basmallah
                case .surahName: .surahName
                }
                return BayaanCoreModels.MushafLine(
                    lineNumber: line.lineNumber,
                    lineType: lt,
                    isCentered: line.isCentered,
                    surahNumber: line.surahNumber,
                    words: line.words.map { w in
                        BayaanCoreModels.MushafWord(
                            id: w.id,
                            verseKey: w.verseKey.toCoreModel(),
                            position: w.position,
                            text: w.text,
                            isAyahEnd: w.isAyahEnd
                        )
                    }
                )
            }
        )
    }
}

extension BayaanFFI.FfiWordHit {
    func toCoreModel() -> BayaanCoreModels.WordHit {
        BayaanCoreModels.WordHit(
            wordId: wordId,
            verseKey: verseKey.toCoreModel(),
            position: position,
            lineNumber: lineNumber,
            isAyahEnd: isAyahEnd,
            rect: MushafRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
        )
    }
}

extension BayaanFFI.FfiRect {
    func toMushafRect() -> BayaanCoreModels.MushafRect {
        BayaanCoreModels.MushafRect(x: x, y: y, width: width, height: height)
    }
}

extension BayaanFFI.FfiReadingProgress {
    func toCoreModel() -> BayaanCoreModels.ReadingProgressModel {
        BayaanCoreModels.ReadingProgressModel(
            id: id,
            lastPage: lastPage,
            lastVerseKey: lastVerseKey?.toCoreModel(),
            rewayah: rewayah.toCoreModel(),
            scrollOffset: scrollOffset,
            pagesRead: pagesRead,
            khatmCount: khatmCount,
            updatedAtMs: updatedAtMs
        )
    }
}
