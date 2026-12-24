import BayaanCoreModels
import Foundation

/// The editable values of `OrganizeRecitationSheetView`. Two drafts of the same upload are equal
/// until the user changes something.
struct OrganizeUploadDraft: Equatable, Sendable {
    /// `UPLOAD_OTHER_TITLE_MAX_LEN` in bayaan-db, which counts Unicode scalars.
    static let maxTitleScalars = 100

    var uploadType: UserUploadTypeKind?
    var title: String
    var category: UserUploadCategoryKind?
    var surahId: UInt16?
    var startVerseText: String
    var endVerseText: String
    var recordingType: UploadRecordingTypeKind?
    private(set) var reciterId: String?
    private(set) var customReciterId: String?
    private(set) var pendingCustomReciterName: String?
    var rewayah: String
    var style: String
    /// Files from the share extension are stored under a UUID, so the title holds their only real name.
    private let sharedFileName: String?

    init(upload: UserAudioUpload) {
        uploadType = upload.uploadType
        // Imports store the file name as the title; it is not a title the user chose.
        let fileStem = (upload.originalFilename as NSString).deletingPathExtension
        let isFileName = upload.title == fileStem || upload.title == upload.originalFilename
        title = isFileName ? "" : Self.limitedTitle(upload.title)
        sharedFileName = !isFileName && UUID(uuidString: fileStem) != nil ? upload.title : nil
        category = upload.category
        surahId = upload.surahId
        startVerseText = upload.startAyah.map(String.init) ?? ""
        endVerseText = upload.endAyah.map(String.init) ?? ""
        recordingType = upload.recordingType
        let storedCustomId = upload.customReciterId.flatMap { $0.isEmpty ? nil : $0 }
        customReciterId = storedCustomId
        reciterId = storedCustomId == nil ? upload.reciterId.flatMap { $0.isEmpty ? nil : $0 } : nil
        pendingCustomReciterName = nil
        rewayah = upload.rewayahId.isEmpty || upload.rewayahId.lowercased() == "hafs"
            ? BayaanUploadMetadataOptions.defaultRewayah
            : upload.rewayahId
        style = upload.style.flatMap { $0.isEmpty ? nil : $0 } ?? BayaanUploadMetadataOptions.defaultStyle
    }

    var hasDefaultRecitationOptions: Bool {
        rewayah == BayaanUploadMetadataOptions.defaultRewayah
            && style == BayaanUploadMetadataOptions.defaultStyle
    }

    // MARK: - Edits

    mutating func toggleType(_ type: UserUploadTypeKind) {
        uploadType = uploadType == type ? nil : type
    }

    mutating func toggleCategory(_ value: UserUploadCategoryKind) {
        category = category == value ? nil : value
    }

    mutating func selectSurah(_ id: UInt16?) {
        surahId = id
        startVerseText = ""
        endVerseText = ""
    }

    mutating func selectReciter(id: String) {
        reciterId = id
        customReciterId = nil
        pendingCustomReciterName = nil
    }

    mutating func selectCustomReciter(id: String) {
        clearReciter()
        customReciterId = id
    }

    /// The reciter is created on save.
    mutating func selectNewReciter(name: String) {
        clearReciter()
        pendingCustomReciterName = name
    }

    /// Keeps the rewayah and style chosen for the new reciter, unlike `selectCustomReciter`.
    mutating func resolvePendingReciter(id: String) {
        pendingCustomReciterName = nil
        customReciterId = id
    }

    /// Also resets the rewayah and style, which are only shown for a chosen reciter.
    mutating func clearReciter() {
        reciterId = nil
        customReciterId = nil
        pendingCustomReciterName = nil
        rewayah = BayaanUploadMetadataOptions.defaultRewayah
        style = BayaanUploadMetadataOptions.defaultStyle
    }

    // MARK: - Input Limits

    /// Cuts to the length Rust accepts without splitting a letter from its vowel marks.
    static func limitedTitle(_ text: String) -> String {
        var result = String(text.prefix(maxTitleScalars))
        while result.unicodeScalars.count > maxTitleScalars {
            result.removeLast()
        }
        return result
    }

    static func parseVerse(_ text: String, max: UInt16) -> UInt16? {
        let digits = QuickJumpParser.normalizeDigits(text).filter { $0.isASCII && $0.isNumber }
        guard let value = UInt16(digits.prefix(3)), value >= 1 else { return nil }
        return min(value, max)
    }

    /// What a verse field shows after an edit, so that it never shows a number that is not saved.
    static func verseFieldText(_ text: String, max: UInt16) -> String {
        parseVerse(text, max: max).map(String.init) ?? ""
    }

    // MARK: - Saving

    func update(versesCount: UInt16) -> UserUploadOrganizeUpdateModel {
        let isSurah = uploadType == .surah
        let isOther = uploadType == .other
        let ownTitle = isOther ? title.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let savedTitle = ownTitle.isEmpty ? sharedFileName : ownTitle
        var start = Self.parseVerse(startVerseText, max: versesCount)
        var end = Self.parseVerse(endVerseText, max: versesCount)
        // Rust rejects a reversed range.
        if let first = start, let last = end, first > last {
            start = last
            end = first
        }
        return UserUploadOrganizeUpdateModel(
            uploadType: Self.patch(uploadType),
            title: Self.patch(savedTitle.map(Self.limitedTitle)),
            category: Self.patch(isOther ? category : nil),
            reciterId: Self.patch(reciterId),
            customReciterId: Self.patch(customReciterId),
            surahNumber: Self.patch(isSurah ? surahId : nil),
            startVerse: Self.patch(isSurah ? start : nil),
            endVerse: Self.patch(isSurah ? end : nil),
            rewayah: .set(rewayah),
            style: .set(style),
            recordingType: Self.patch(isSurah ? recordingType : nil),
            durationMs: .keep,
            isPersonal: reciterId == nil && customReciterId == nil
        )
    }

    private static func patch<Value: Hashable & Sendable>(_ value: Value?) -> FieldPatchModel<Value> {
        value.map { .set($0) } ?? .clear
    }
}

// MARK: - Picker Search

/// Texts and matching for the surah and reciter searches in `OrganizeRecitationSheetView`.
enum OrganizeSearch {
    static func surahLabel(
        _ surah: SurahMeta,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        let number = M5Formatting.formatInt(Int(surah.id), engine: engine)
        return "\(number). \(M5Formatting.surahDisplayName(surah, language: language))"
    }

    /// Reciters whose name has every word of the query, in any order, with a full match first.
    static func customReciters(
        _ reciters: [CustomReciterRecord],
        matching query: String
    ) -> [CustomReciterRecord] {
        let folded = fold(query)
        let words = folded.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return [] }
        let hits = reciters.filter { reciter in
            let name = fold(reciter.name)
            return words.allSatisfy { name.contains($0) }
        }
        return hits.filter { fold($0.name) == folded } + hits.filter { fold($0.name) != folded }
    }

    /// Ignores case, accents, Arabic vowel marks and the hamza on a letter.
    private static func fold(_ text: String) -> String {
        let scalars = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .decomposedStringWithCanonicalMapping
            .unicodeScalars
            .filter { $0.properties.generalCategory != .nonspacingMark }
        return String(String.UnicodeScalarView(scalars)).lowercased()
    }
}
