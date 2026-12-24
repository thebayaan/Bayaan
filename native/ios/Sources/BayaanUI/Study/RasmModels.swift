import BayaanCoreModels
import Foundation

public enum RasmKindModel: String, Hashable, Sendable {
    case hadhf
    case ziyada
    case badal
    case hamz
    case wasl
    case fasl

    public var displayLabel: String {
        switch self {
        case .hadhf: return "حذف · Omission (Hadhf)"
        case .ziyada: return "زيادة · Addition (Ziyada)"
        case .badal: return "بدل · Substitution (Badal)"
        case .hamz: return "همز · Hamza Spelling"
        case .wasl: return "وصل · Joined (Wasl)"
        case .fasl: return "فصل · Separated (Fasl)"
        }
    }

    public func localizedLabel(
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        switch self {
        case .hadhf:
            return BayaanPlayerStudyL10n.t("sheets:wordStudy.rasm.kind.hadhf", engine: engine, language: language, en: "Omitted (ḥadhf)", ar: "الحذف")
        case .ziyada:
            return BayaanPlayerStudyL10n.t("sheets:wordStudy.rasm.kind.ziyada", engine: engine, language: language, en: "Added (ziyādah)", ar: "الزيادة")
        case .badal:
            return BayaanPlayerStudyL10n.t("sheets:wordStudy.rasm.kind.badal", engine: engine, language: language, en: "Substituted (badal)", ar: "البدل")
        case .hamz:
            return BayaanPlayerStudyL10n.t("sheets:wordStudy.rasm.kind.hamz", engine: engine, language: language, en: "Hamza (hamz)", ar: "الهمز")
        case .wasl:
            return BayaanPlayerStudyL10n.t("sheets:wordStudy.rasm.kind.wasl", engine: engine, language: language, en: "Joined (waṣl)", ar: "الوصل")
        case .fasl:
            return BayaanPlayerStudyL10n.t("sheets:wordStudy.rasm.kind.fasl", engine: engine, language: language, en: "Separated (faṣl)", ar: "الفصل")
        }
    }
}

public enum RasmBasisModel: String, CaseIterable, Hashable, Sendable {
    case sign
    case rule
    case reviewed
    case unconfirmed

    public var isShown: Bool {
        self == .sign || self == .rule || self == .reviewed
    }
}

public struct RasmNoteModel: Identifiable, Hashable, Sendable {
    public var id: String { "\(verseKey.keyString):\(wordFrom)-\(wordTo):\(kind.rawValue)" }
    public let verseKey: VerseKey
    public let wordFrom: UInt16
    public let wordTo: UInt16
    public let imlaei: String
    public let kind: RasmKindModel
    public let standard: String
    public let mushaf: String
    public let markFrom: UInt32?
    public let markTo: UInt32?
    public let basis: RasmBasisModel
    public let reviewed: Bool

    public init(
        verseKey: VerseKey,
        wordFrom: UInt16,
        wordTo: UInt16,
        imlaei: String,
        kind: RasmKindModel,
        standard: String,
        mushaf: String,
        markFrom: UInt32? = nil,
        markTo: UInt32? = nil,
        basis: RasmBasisModel = .reviewed,
        reviewed: Bool = true
    ) {
        self.verseKey = verseKey
        self.wordFrom = wordFrom
        self.wordTo = wordTo
        self.imlaei = imlaei
        self.kind = kind
        self.standard = standard
        self.mushaf = mushaf
        self.markFrom = markFrom
        self.markTo = markTo
        self.basis = basis
        self.reviewed = reviewed
    }

    public var explanation: String {
        switch kind {
        case .hadhf: return "Omitted letter in Uthmani script compared to standard spelling «\(standard)»."
        case .ziyada: return "Additional orthographic letter retained in Uthmani Mushaf «\(mushaf)»."
        case .badal: return "Letter substituted between standard «\(standard)» and Mushaf «\(mushaf)»."
        case .hamz: return "Classical Hamza seat orthography in «\(mushaf)» vs «\(standard)»."
        case .wasl: return "Two words written joined together in Uthmani Mushaf script."
        case .fasl: return "Words written separated in Uthmani Mushaf script."
        }
    }

    public func localizedExplanation(
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        switch kind {
        case .hadhf:
            let letter = standard.isEmpty ? imlaei : standard
            return BayaanPlayerStudyL10n.tWith(
                "sheets:wordStudy.rasm.note.hadhf",
                params: [TranslationParam(key: "letter", value: letter)],
                engine: engine,
                language: language,
                en: "{{letter}} is not written in the mushaf.",
                ar: "حُذفت {{letter}} في رسم المصحف."
            )
        case .ziyada:
            return BayaanPlayerStudyL10n.tWith(
                "sheets:wordStudy.rasm.note.ziyada",
                params: [TranslationParam(key: "letter", value: mushaf)],
                engine: engine,
                language: language,
                en: "The mushaf writes an extra {{letter}}.",
                ar: "زِيدت {{letter}} في رسم المصحف."
            )
        case .badal:
            let std = standard.isEmpty ? imlaei : standard
            return BayaanPlayerStudyL10n.tWith(
                "sheets:wordStudy.rasm.note.badal",
                params: [
                    TranslationParam(key: "standard", value: std),
                    TranslationParam(key: "mushaf", value: mushaf),
                ],
                engine: engine,
                language: language,
                en: "{{standard}} is written as {{mushaf}} in the mushaf.",
                ar: "رُسمت {{standard}} في المصحف على صورة {{mushaf}}."
            )
        case .hamz:
            let std = standard.isEmpty ? imlaei : standard
            return BayaanPlayerStudyL10n.tWith(
                "sheets:wordStudy.rasm.note.hamz",
                params: [
                    TranslationParam(key: "mushaf", value: mushaf),
                    TranslationParam(key: "standard", value: std),
                ],
                engine: engine,
                language: language,
                en: "The hamza is written {{mushaf}} in the mushaf and {{standard}} in the standard spelling.",
                ar: "رُسمت الهمزة في المصحف {{mushaf}}، وفي الإملاء {{standard}}."
            )
        case .wasl:
            return BayaanPlayerStudyL10n.t(
                "sheets:wordStudy.rasm.note.wasl",
                engine: engine,
                language: language,
                en: "Written as one word in the mushaf; the standard spelling separates it.",
                ar: "كُتبت في المصحف كلمةً واحدة، وتُفصل في الإملاء."
            )
        case .fasl:
            return BayaanPlayerStudyL10n.t(
                "sheets:wordStudy.rasm.note.fasl",
                engine: engine,
                language: language,
                en: "Written apart in the mushaf; the standard spelling joins the words.",
                ar: "كُتبت في المصحف مفصولة، وتُوصل في الإملاء."
            )
        }
    }
}
