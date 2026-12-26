import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import SwiftUI
import XCTest

extension LiveRustMushafStudyAdapter {
    // MARK: - FFI Enum & Model Mappers

    static func toFfiRenderer(_ r: BayaanCoreModels.MushafRenderer) -> BayaanFFI.MushafRenderer {
        switch r {
        case .dkV1: return .dkV1
        case .dkV2: return .dkV2
        case .dkIndopak: return .dkIndopak
        case .qcfV2: return .qcfV2
        }
    }

    private static func fromFfiRenderer(_ r: BayaanFFI.MushafRenderer) -> BayaanCoreModels.MushafRenderer {
        switch r {
        case .dkV1: return .dkV1
        case .dkV2: return .dkV2
        case .dkIndopak: return .dkIndopak
        case .qcfV2: return .qcfV2
        }
    }

    static func toFfiScript(_ s: BayaanCoreModels.MushafScript) -> BayaanFFI.MushafScript {
        switch s {
        case .madani1405: return .madani1405
        case .madani1421: return .madani1421
        case .madani1441: return .madani1441
        case .indoPak: return .indoPak
        case .qcfV1: return .qcfV1
        case .qcfV2: return .qcfV2
        }
    }

    private static func fromFfiScript(_ s: BayaanFFI.MushafScript) -> BayaanCoreModels.MushafScript {
        switch s {
        case .madani1405: return .madani1405
        case .madani1421: return .madani1421
        case .madani1441: return .madani1441
        case .indoPak: return .indoPak
        case .qcfV1: return .qcfV1
        case .qcfV2: return .qcfV2
        }
    }

    static func toFfiRewayah(_ r: BayaanCoreModels.RewayahId) -> BayaanFFI.RewayahId {
        switch r {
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

    private static func fromFfiRewayah(_ r: BayaanFFI.RewayahId) -> BayaanCoreModels.RewayahId {
        switch r {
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

    static func toFfiLanguage(_ l: BayaanCoreModels.LanguageCode) -> BayaanFFI.LanguageCode {
        switch l {
        case .en: return .en
        case .ar: return .ar
        case .id: return .id
        case .ur: return .ur
        case .tr: return .tr
        case .fr: return .fr
        case .bn: return .bn
        case .ms: return .ms
        case .fa: return .fa
        case .es: return .es
        case .de: return .de
        case .ru: return .ru
        case .hi: return .hi
        case .sw: return .sw
        case .ha: return .ha
        case .uz: return .uz
        case .bs: return .bs
        case .nl: return .nl
        case .ml: return .ml
        case .ta: return .ta
        }
    }

    static func mapRendererResolution(_ ffi: BayaanFFI.FfiRendererResolution) -> RendererResolutionModel {
        RendererResolutionModel(
            requestedRenderer: fromFfiRenderer(ffi.requestedRenderer),
            effectiveRenderer: fromFfiRenderer(ffi.effectiveRenderer),
            rewayah: fromFfiRewayah(ffi.rewayah),
            totalPages: ffi.totalPages,
            isCompatible: ffi.isCompatible,
            hafsOnlyGated: ffi.hafsOnlyGated,
            usesQcfGlyphs: ffi.usesQcfGlyphs,
            usesDkFallback: ffi.usesDkFallback,
            dkFontFamily: ffi.dkFontFamily,
            layoutScript: fromFfiScript(ffi.layoutScript),
            tajweedAllowed: ffi.tajweedAllowed,
            countsFatihahBasmala: ffi.countsFatihahBasmala,
            fallbackReason: ffi.fallbackReason
        )
    }

    static func mapTaxonomyEntry(_ ffi: BayaanFFI.FfiRewayahTaxonomyEntry) -> RewayahTaxonomyEntryModel {
        RewayahTaxonomyEntryModel(
            slug: ffi.slug,
            bundledId: ffi.bundledId.map(fromFfiRewayah),
            qariId: ffi.qariId,
            hasTextData: ffi.hasTextData,
            hasDiffData: ffi.hasDiffData,
            shortNameEn: ffi.shortNameEn,
            longNameEn: ffi.longNameEn,
            shortNameArabic: ffi.shortNameArabic,
            longNameArabic: ffi.longNameArabic
        )
    }

    static func mapPageLayout(_ ffi: BayaanFFI.PageLayout) -> BayaanCoreModels.PageLayout {
        BayaanCoreModels.PageLayout(
            pageNumber: ffi.pageNumber,
            script: fromFfiScript(ffi.script),
            rewayah: fromFfiRewayah(ffi.rewayah),
            juzNumber: ffi.juzNumber ?? 1,
            hizbNumber: ffi.hizbNumber ?? 1,
            lines: ffi.lines.map { line in
                let lt: BayaanCoreModels.MushafLineType = switch line.lineType {
                case .surahName: .surahName
                case .basmallah: .basmallah
                case .ayah: .ayah
                }
                return BayaanCoreModels.MushafLine(
                    lineNumber: line.lineNumber,
                    lineType: lt,
                    isCentered: line.isCentered,
                    surahNumber: line.surahNumber,
                    words: line.words.map { w in
                        BayaanCoreModels.MushafWord(
                            id: w.id,
                            verseKey: BayaanCoreModels.VerseKey(surah: w.verseKey.surah, ayah: w.verseKey.ayah),
                            position: w.position,
                            text: w.text,
                            isAyahEnd: w.isAyahEnd
                        )
                    }
                )
            }
        )
    }

    static func mapVerseUnitSelection(_ sel: BayaanFFI.FfiVerseUnitSelection) -> VerseUnitSelectionModel {
        VerseUnitSelectionModel(
            rewayah: fromFfiRewayah(sel.rewayah),
            pageNumber: sel.pageNumber,
            units: sel.units.map { u in
                VerseUnitModel(
                    rewayah: fromFfiRewayah(u.rewayah),
                    surah: u.surah,
                    ayah: u.ayah,
                    key: u.key,
                    index: u.index,
                    firstWordId: u.firstWordId,
                    lastWordId: u.lastWordId,
                    hafsKeys: u.hafsKeys,
                    anchorKey: u.anchorKey
                )
            },
            hafsKeys: sel.hafsKeys,
            rangeLabel: sel.rangeLabel,
            isUnnumberedFatihaBasmala: sel.isUnnumberedFatihaBasmala,
            orderedPageUnitKeys: sel.orderedPageUnitKeys
        )
    }

    static func mapQcfPlacedLine(_ m: BayaanFFI.FfiQcfPlacedLine) -> QcfPlacedLineModel {
        let lt: BayaanCoreModels.MushafLineType = switch m.lineType {
        case .surahName: .surahName
        case .basmallah: .basmallah
        case .ayah: .ayah
        }
        return QcfPlacedLineModel(
            lineIndex: m.lineIndex,
            lineNumber: m.lineNumber,
            lineType: lt,
            isCentered: m.isCentered,
            surahNumber: m.surahNumber,
            yTop: m.yTop,
            height: m.height,
            baseline: m.baseline,
            fontSize: m.fontSize,
            gap: m.gap,
            wordXs: m.wordXs,
            wordWidths: m.wordWidths
        )
    }

    static func mapSimilarMatch(_ m: BayaanFFI.SimilarVerseMatch) -> SimilarVerseMatchModel {
        SimilarVerseMatchModel(
            matchedVerseKey: BayaanCoreModels.VerseKey(surah: m.matchedVerseKey.surah, ayah: m.matchedVerseKey.ayah),
            matchedWordsCount: m.matchedWordsCount,
            coverage: m.coverage,
            score: m.score,
            wordRanges: m.wordRanges.map { WordRangeModel(fromWord: $0.from, toWord: $0.to) }
        )
    }

    static func mapIrabBookPassages(_ bp: BayaanFFI.FfiIrabBookPassages) -> IrabBookPassagesModel {
        IrabBookPassagesModel(
            bookId: bp.bookId,
            bookNameAr: bp.bookNameAr,
            authorAr: bp.authorAr,
            passages: bp.passages.map { p in
                IrabPassageModel(
                    id: p.id,
                    bookId: p.bookId,
                    bookNameAr: p.bookNameAr,
                    authorAr: p.authorAr,
                    part: p.part,
                    page: p.page,
                    text: p.text
                )
            }
        )
    }

    static func mapWordStudySource(_ s: BayaanFFI.WordStudySource) -> WordStudySourceModel {
        WordStudySourceModel(
            id: s.id,
            ord: s.ord,
            nameAr: s.nameAr,
            nameEn: s.nameEn.isEmpty ? s.nameAr : s.nameEn,
            authorAr: s.authorAr,
            authorEn: s.authorEn.isEmpty ? s.authorAr : s.authorEn
        )
    }

    static func mapWordReadingSlot(_ s: BayaanFFI.FfiWordReadingSlot) -> WordReadingSlotModel {
        WordReadingSlotModel(
            verseKey: BayaanCoreModels.VerseKey(surah: s.verseKey.surah, ayah: s.verseKey.ayah),
            position: s.position,
            wordId: s.wordId,
            texts: s.texts,
            groups: s.groups.map { g in
                let kind: WordReadingGroupKindModel = switch g.kind {
                case .asHafs: .asHafs
                case .differs: .differs
                case .omitted: .omitted
                }
                return WordReadingGroupModel(
                    kind: kind,
                    text: g.text,
                    members: g.members.map(fromFfiRewayah)
                )
            },
            memberOverrides: s.memberOverrides.map { o in
                MemberReadingOverrideModel(
                    rewayah: fromFfiRewayah(o.rewayah),
                    ownText: o.ownText,
                    silahIndices: o.silahIndices,
                    verseEndOverride: o.verseEndOverride,
                    wordCountOverride: o.wordCountOverride
                )
            },
            unnumberedBasmalaMembers: s.unnumberedBasmalaMembers.map(fromFfiRewayah)
        )
    }
}
