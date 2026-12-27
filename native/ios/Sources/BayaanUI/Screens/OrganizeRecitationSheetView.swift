import BayaanCoreModels
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

// MARK: - Organize Recitation Sheet (`components/sheets/OrganizeRecitationSheet.tsx` 1:1)

public struct OrganizeRecitationSheetView: View {
    @Environment(\.bayaanTheme) var theme
    @Environment(\.bayaanLanguage) var language
    @State private var viewActions = BayaanViewActions()

    public let engine: any BayaanEngineProtocol
    @Bindable public var collectionStore: UserCollectionStore
    public let upload: UserAudioUpload
    public let onSaved: () -> Void
    public let onDeleted: () -> Void

    /// Also the scroll id of the field's section.
    enum SearchField: String {
        case surah
        case reciter
    }

    private let initialDraft: OrganizeUploadDraft
    @State var draft: OrganizeUploadDraft
    @State var surahQuery: String = ""
    @State var reciterQuery: String = ""
    @State var showMoreOptions: Bool
    @State private var showDeleteConfirm: Bool = false
    @State private var saveErrorMessage: String?
    @FocusState private var focusedSearch: SearchField?

    public init(
        engine: any BayaanEngineProtocol,
        collectionStore: UserCollectionStore,
        upload: UserAudioUpload,
        onSaved: @escaping () -> Void = {},
        onDeleted: @escaping () -> Void = {}
    ) {
        self.engine = engine
        self.collectionStore = collectionStore
        self.upload = upload
        self.onSaved = onSaved
        self.onDeleted = onDeleted

        let initialDraft = OrganizeUploadDraft(upload: upload)
        self.initialDraft = initialDraft
        self._draft = State(initialValue: initialDraft)
        self._showMoreOptions = State(initialValue: !initialDraft.hasDefaultRecitationOptions)
    }

    private var hasChanges: Bool {
        draft != initialDraft
    }

    private var fileInfoLine: String {
        var parts: [String] = []
        if let duration = collectionFormatDurationMs(upload.durationMs, language: language, engine: engine) {
            parts.append(duration)
        }
        if upload.fileSizeBytes > 0 {
            parts.append(collectionFormatStorageBytes(upload.fileSizeBytes, engine: engine, language: language))
        }
        return parts.joined(separator: " · ")
    }

    var selectedSurahMeta: SurahMeta? {
        draft.surahId.flatMap { try? engine.surah(number: $0) }
    }

    var filteredSurahs: [SurahMeta] {
        let q = surahQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        if let hits = try? engine.searchSurahs(query: q, limit: 8, cancel: nil) {
            return hits.compactMap { try? engine.surah(number: $0.surahId) }
        }
        return Array(
            engine.surahs().filter {
                $0.name.localizedCaseInsensitiveContains(q)
                    || $0.nameArabic.contains(q)
                    || String($0.id) == q
            }.prefix(8)
        )
    }

    var filteredReciters: [CatalogReciter] {
        let q = reciterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        if let ranked = try? engine.rankReciters(query: q, limit: 5, cancel: nil) {
            return ranked.compactMap { try? engine.reciter(id: $0.reciterId) }
        }
        return Array(
            ((try? engine.listRecitersSortedByName(arabic: language == .ar)) ?? [])
                .filter { $0.name.localizedCaseInsensitiveContains(q) }
                .prefix(5)
        )
    }

    var filteredCustomReciters: [CustomReciterRecord] {
        let query = reciterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return (try? engine.searchCustomReciters(query: query, limit: 3)) ?? []
    }

    var selectedReciterDisplay: String? {
        if let rid = draft.reciterId, let rec = try? engine.reciter(id: rid) {
            return language == .ar ? (rec.nameArabic ?? rec.name) : rec.name
        }
        if let pending = draft.pendingCustomReciterName, !pending.isEmpty {
            return pending
        }
        if let customId = draft.customReciterId, !customId.isEmpty {
            if let existing = collectionStore.customReciters.first(where: { $0.id == customId }) {
                return existing.name
            }
            return customId
        }
        return nil
    }

    private func dismiss() {
        viewActions.dismiss()
    }

    public var body: some View {
        viewBody.readsViewActions(into: viewActions)
    }

    @ViewBuilder private var viewBody: some View {
        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            fixedHeightFraction: 0.92
        ) {
            VStack(spacing: 0) {
                // Header (`OrganizeRecitationSheet.tsx:1721-1729`)
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Text(
                            CollectionCategoryKind.t(
                                engine,
                                "common:actions.cancel",
                                fallback: "Cancel",
                                arFallback: "إلغاء",
                                language: language
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                    }
                    .frame(minWidth: BayaanScale.ms(60), alignment: .leading)

                    Spacer()

                    Text(
                        CollectionCategoryKind.t(
                            engine,
                            "sheets:options.editDetails",
                            fallback: "Edit Details",
                            arFallback: "تعديل التفاصيل",
                            language: language
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer()

                    Button {
                        saveChanges()
                    } label: {
                        Text(
                            CollectionCategoryKind.t(
                                engine,
                                "common:actions.save",
                                fallback: "Save",
                                arFallback: "حفظ",
                                language: language
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                    }
                    .frame(minWidth: BayaanScale.ms(60), alignment: .trailing)
                    .disabled(!hasChanges)
                    .opacity(hasChanges ? 1 : 0.4)
                    .accessibilityIdentifier("organize_upload_save_button")
                }
                .padding(.horizontal, BayaanScale.ms(20))
                .padding(.vertical, BayaanScale.ms(16))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                }

                scrollingForm
            }
        }
        .alert(
            CollectionCategoryKind.t(
                engine,
                "sheets:uploads.deleteTitle",
                fallback: "Delete Recitation",
                arFallback: "حذف التلاوة",
                language: language
            ),
            isPresented: $showDeleteConfirm
        ) {
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "common:actions.delete",
                    fallback: "Delete",
                    arFallback: "حذف",
                    language: language
                ),
                role: .destructive
            ) {
                _ = collectionStore.deleteUploadsCascade(ids: [upload.id])
                onDeleted()
                dismiss()
            }
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "common:actions.cancel",
                    fallback: "Cancel",
                    arFallback: "إلغاء",
                    language: language
                ),
                role: .cancel
            ) {}
        } message: {
            Text(
                CollectionCategoryKind.tWith(
                    engine,
                    "sheets:uploads.deleteMessage",
                    params: [
                        TranslationParam(
                            key: "title",
                            value: collectionStore.displayTitle(for: upload, language: language)
                        ),
                    ],
                    fallback: "Are you sure you want to delete \"{{title}}\"?",
                    arFallback: "هل أنت متأكد من حذف «{{title}}»؟",
                    language: language
                )
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("organize_recitation_sheet")
    }

    private var searchScrollTrigger: [String?] {
        [focusedSearch?.rawValue, surahQuery, reciterQuery]
    }

    /// Keeps the section being searched at the top, so that the keyboard does not cover its results.
    private var scrollingForm: some View {
        ScrollViewReader { proxy in
            formContent
                .task(id: searchScrollTrigger) {
                    guard let section = focusedSearch else { return }
                    // Lets the keyboard open first, and waits for a pause in typing.
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !Task.isCancelled else { return }
                    withAnimation {
                        proxy.scrollTo(section, anchor: .top)
                    }
                }
        }
    }

    private var formContent: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                if let saveErrorMessage {
                    HStack(spacing: BayaanScale.ms(8)) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(theme.error)
                        Text(saveErrorMessage)
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                            .foregroundStyle(theme.error)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, BayaanScale.ms(12))
                    .padding(.vertical, BayaanScale.ms(10))
                    .background(
                        theme.error.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                    )
                    .padding(.top, BayaanScale.ms(12))
                    .accessibilityIdentifier("organize_upload_error_banner")
                }

                // File Info Row
                HStack(spacing: BayaanScale.ms(12)) {
                    ZStack {
                        Circle()
                            .fill(theme.text.opacity(0.06))
                            .frame(width: BayaanScale.ms(36), height: BayaanScale.ms(36))
                        Image(systemName: "music.note")
                            .font(.system(size: BayaanScale.ms(16)))
                            .foregroundStyle(theme.text)
                    }
                    VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                        Text(upload.originalFilename)
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                        Text(fileInfoLine)
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                    }
                    Spacer()
                }
                .padding(.vertical, BayaanScale.ms(16))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                }
                .padding(.bottom, BayaanScale.ms(20))

                // Type Pill Chips (Surah vs Other)
                sectionLabel(
                    CollectionCategoryKind.t(
                        engine,
                        "sheets:organize.type",
                        fallback: "Type",
                        arFallback: "النوع",
                        language: language
                    )
                )
                HStack(spacing: BayaanScale.ms(8)) {
                    pillChip(
                        CollectionCategoryKind.t(
                            engine,
                            "sheets:organize.surah",
                            fallback: "Surah",
                            arFallback: "سورة",
                            language: language
                        ),
                        isSelected: draft.uploadType == .surah
                    ) {
                        draft.toggleType(.surah)
                    }
                    pillChip(
                        CollectionCategoryKind.t(
                            engine,
                            "sheets:uploads.categories.other",
                            fallback: "Other",
                            arFallback: "أخرى",
                            language: language
                        ),
                        isSelected: draft.uploadType == .other
                    ) {
                        draft.toggleType(.other)
                    }
                }
                .padding(.bottom, BayaanScale.ms(24))

                typeSpecificFields

                // Bottom Destructive Delete CTA (`OrganizeRecitationSheet.tsx:1770-1778`)
                Button {
                    showDeleteConfirm = true
                } label: {
                    HStack(spacing: BayaanScale.ms(8)) {
                        Image(systemName: "minus.circle")
                            .font(.system(size: BayaanScale.ms(16)))
                        Text(
                            CollectionCategoryKind.t(
                                engine,
                                "sheets:uploads.deleteTitle",
                                fallback: "Delete Recitation",
                                arFallback: "حذف التلاوة",
                                language: language
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    }
                    .foregroundStyle(Color(bayaanHex: "#EF4444"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.ms(14))
                    .background(
                        Color(bayaanHex: "#EF4444").opacity(0.08),
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .padding(.top, BayaanScale.ms(16))
                .accessibilityIdentifier("organize_upload_delete_button")
            }
            .padding(.horizontal, BayaanScale.ms(20))
            .padding(.bottom, BayaanScale.ms(40))
        }
    }

    // MARK: - Shared Helpers

    func sectionLabel(_ title: String) -> some View {
        Text(title)
            .bayaanTextStyle(size: BayaanScale.ms(13), weight: .semibold, language: language, tracking: 0.5)
            .foregroundStyle(theme.textSecondary)
            .padding(.bottom, BayaanScale.ms(10))
    }

    func verseField(_ placeholder: String, text: Binding<String>, versesCount: UInt16) -> some View {
        TextField(placeholder, text: text)
            #if os(iOS)
            .keyboardType(.numberPad)
            #endif
            .multilineTextAlignment(.center)
            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
            .foregroundStyle(theme.text)
            .padding(.horizontal, BayaanScale.ms(12))
            .padding(.vertical, BayaanScale.ms(10))
            .frame(width: BayaanScale.ms(64))
            .background(theme.text.opacity(0.06), in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))
            .onChange(of: text.wrappedValue) { _, val in
                let corrected = OrganizeUploadDraft.verseFieldText(val, max: versesCount)
                if corrected != val { text.wrappedValue = corrected }
            }
    }

    func resultText(_ title: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(1)) {
            Text(title)
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                .foregroundStyle(theme.text)
            if let detail {
                Text(detail)
                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary)
            }
        }
    }

    func searchInputBox(placeholder: String, text: Binding<String>, field: SearchField) -> some View {
        HStack(spacing: BayaanScale.ms(8)) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(theme.textSecondary)
            TextField(placeholder, text: text)
                .focused($focusedSearch, equals: field)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(field == .reciter ? TextInputAutocapitalization.words : .never)
                #endif
                .submitLabel(.search)
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                .foregroundStyle(theme.text)
                .padding(.vertical, BayaanScale.ms(12))
        }
        .padding(.horizontal, BayaanScale.ms(12))
        .background(theme.text.opacity(0.06), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
    }

    func pillChip(
        _ label: String,
        systemImage: String? = nil,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: BayaanScale.ms(6)) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: BayaanScale.ms(13)))
                }
                Text(label)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: isSelected ? .semibold : .medium, language: language))
            }
            .foregroundStyle(isSelected ? theme.text : theme.textSecondary)
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.vertical, BayaanScale.ms(8))
            .background(
                theme.text.opacity(isSelected ? 0.12 : 0.06),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    isSelected ? theme.text.opacity(0.20) : Color.clear,
                    lineWidth: 1
                )
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func saveChanges() {
        saveErrorMessage = nil
        var resolved = draft
        do {
            // Persist any newly created custom reciter into Rust `UserDb.custom_reciters` FIRST
            // so `FOREIGN KEY(custom_reciter_id)` succeeds cleanly!
            if let newCustomName = draft.pendingCustomReciterName {
                let created = try collectionStore.createCustomReciter(name: newCustomName)
                resolved.resolvePendingReciter(id: created.id)
            }
            _ = try collectionStore.organizeUploadThrowing(
                uploadId: upload.id,
                update: resolved.update(versesCount: selectedSurahMeta?.versesCount ?? 286)
            )
            onSaved()
            dismiss()
        } catch {
            saveErrorMessage = CollectionCategoryKind.t(
                engine,
                "content:errors.unexpected",
                fallback: "An unexpected error occurred. Please try again.",
                arFallback: "حدث خطأ غير متوقع. يُرجى المحاولة مرة أخرى.",
                language: language
            )
        }
    }
}
