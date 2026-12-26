import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import Foundation

// MARK: - Live Rust Mushaf & Study Data Source (Zero Swift Fallbacks)

/// Live production `MushafStudyDataSource` backed 100% by Rust `bayaan-mushaf`
/// (slim `FfiShapedPage`, non-blocking reads, 20 Tajweed rules + Silah), `bayaan-content`,
/// and `bayaan-db` (`UserDb` + Study DBs).
public final class LiveRustMushafStudyDataSource: MushafStudyDataSource, @unchecked Sendable {
    let rustEngine: UniFfiBayaanEngine
    private let tajweedRulesById: [UInt8: BayaanCoreModels.TajweedRuleMeta]

    public init(rustEngine: UniFfiBayaanEngine) {
        self.rustEngine = rustEngine
        let rules = rustEngine.tajweedRuleDefinitions()
        self.tajweedRulesById = Dictionary(uniqueKeysWithValues: rules.map { ($0.ruleId, $0) })
    }

    func mapTajweedSpan(_ span: BayaanFFI.FfiTajweedSpan) -> LineTajweedSpanModel {
        let meta = tajweedRulesById[span.ruleId]
        let ruleKey = meta?.key ?? "rule_\(span.ruleId)"
        let colorHex = meta?.colorHex ?? String(format: "#%06X", span.colorArgb & 0x00FF_FFFF)
        return LineTajweedSpanModel(
            ruleKey: ruleKey,
            colorHex: colorHex,
            colorArgb: span.colorArgb,
            startChar: span.startChar,
            endChar: span.endChar
        )
    }

    static func mapWordStudySource(_ s: BayaanFFI.WordStudySource) -> WordStudySourceModel {
        WordStudySourceModel(
            id: s.id,
            ord: s.ord,
            nameAr: s.nameAr,
            nameEn: s.nameEn.isEmpty ? s.nameAr : s.nameEn,
            authorAr: s.authorAr,
            authorEn: s.authorEn.isEmpty ? s.authorAr : s.authorEn,
            viaAr: s.viaAr,
            viaEn: s.viaEn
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
            unnumberedBasmalaMembers: s.unnumberedBasmalaMembers.map(fromFfiRewayah),
            mergedSpan: s.mergedSpan.map {
                WordIdSpanModel(firstWordId: $0.firstWordId, lastWordId: $0.lastWordId)
            }
        )
    }
}

extension LiveRustMushafStudyDataSource: VerseTextAllahNameSource {
    public func allahNameSpans(inText text: String) -> [BayaanCoreModels.AllahNameSpanModel] {
        rustEngine.allahNameSpans(in: text)
    }
}

extension LiveRustMushafStudyDataSource: ReadableWordReadingsSource {
    public func readableVerseReadings(verseKey: BayaanCoreModels.VerseKey) -> [WordReadingSlotModel]? {
        let ffiKey = BayaanFFI.VerseKey(surah: verseKey.surah, ayah: verseKey.ayah)
        guard let slots = try? rustEngine.rawEngine.mushafVerseReadings(verseKey: ffiKey) else { return nil }
        // An unopened mushaf database answers an empty list instead of an error.
        if slots.isEmpty,
           ((try? rustEngine.rawEngine.mushafVerseWords(script: .madani1421, rewayah: .hafs, verseKey: ffiKey)) ?? [])
               .isEmpty
        {
            return nil
        }
        return slots.map(Self.mapWordReadingSlot)
    }
}
