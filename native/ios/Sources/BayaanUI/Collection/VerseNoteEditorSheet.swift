import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Verse Note Editor Sheet (`components/sheets/VerseNoteSheet.tsx` 1:1)

public struct VerseNoteEditorSheet: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let engine: any BayaanEngineProtocol
    public let note: MultiVerseNoteModel
    public let onSave: (String) -> Void
    public let onDelete: (() -> Void)?

    @State private var draftText: String
    @State private var isSaving: Bool = false
    @FocusState private var isEditorFocused: Bool
    @State private var savedVerses = SavedVerseStore()
    @State private var previewRenderer: MushafRenderer = .dkV2

    public init(
        engine: any BayaanEngineProtocol,
        note: MultiVerseNoteModel,
        onSave: @escaping (String) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        self.engine = engine
        self.note = note
        self.onSave = onSave
        self.onDelete = onDelete
        self._draftText = State(initialValue: note.content)
    }

    private var canSave: Bool {
        !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSaving
    }

    private func titleText(verseLabel: String?) -> String {
        guard let verseLabel else {
            return CollectionCategoryKind.t(
                engine,
                "sheets:note.editTitleWithoutRef",
                fallback: "Edit Note",
                arFallback: "تعديل الملاحظة",
                language: language
            )
        }
        return CollectionCategoryKind.tWith(
            engine,
            "sheets:note.editTitle",
            params: [TranslationParam(key: "ref", value: verseLabel)],
            fallback: "Edit Note for {{ref}}",
            arFallback: "تعديل الملاحظة على {{ref}}",
            language: language
        )
    }

    public var body: some View {
        let ref = SavedVerseRef(note: note)
        let description = savedVerses.description(of: ref)
        let verseLabel = description.label(
            hafsLabel: CollectionNotesView.formatVerseRangeLabel(note: note),
            engine: engine,
            language: language
        )
        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            maxHeightFraction: 0.85
        ) {
            VStack(spacing: 0) {
                // Header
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

                    Text(titleText(verseLabel: verseLabel))
                        .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer()

                    // Keeps the title centered opposite Cancel.
                    Color.clear
                        .frame(width: BayaanScale.ms(60), height: 1)
                }
                .padding(.horizontal, BayaanScale.ms(20))
                .padding(.vertical, BayaanScale.ms(14))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                }

                ScrollView(showsIndicators: false) {
                    VStack(spacing: BayaanScale.ms(16)) {
                        // Verse preview box
                        CollectionVerseTextPreview(
                            text: savedVerses.previewText(for: ref, description: description, engine: engine),
                            fallbackLabel: verseLabel,
                            renderer: previewRenderer,
                            rewayahId: note.rewayahId
                        )
                        .padding(BayaanScale.ms(14))
                        .background(
                            theme.text.opacity(0.03),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
                        )

                        noteEditor
                        saveButton

                        if let onDelete {
                            Button {
                                onDelete()
                                dismiss()
                            } label: {
                                HStack(spacing: BayaanScale.ms(8)) {
                                    Image(systemName: "minus.circle")
                                        .font(.system(size: BayaanScale.ms(16), weight: .medium))
                                    Text(
                                        CollectionCategoryKind.t(
                                            engine,
                                            "sheets:note.delete",
                                            fallback: "Delete Note",
                                            arFallback: "حذف الملاحظة",
                                            language: language
                                        )
                                    )
                                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                }
                                .foregroundStyle(Color(bayaanHex: "#EF4444"))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, BayaanScale.ms(13))
                                .background(
                                    Color(bayaanHex: "#EF4444").opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("verse_note_delete_button")
                        }
                    }
                    .padding(BayaanScale.ms(20))
                }
            }
        }
        .onAppear {
            previewRenderer = CollectionVerseTextPreview.savedRenderer(engine: engine)
        }
        .task {
            // The keyboard can come up only once the sheet is on screen.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            isEditorFocused = true
        }
        .task(id: note.id) {
            await savedVerses.load(SavedVerseStore.neededSurahs(for: [SavedVerseRef(note: note)]), engine: engine)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("verse_note_editor_sheet")
    }

    private var noteEditor: some View {
        TextEditor(text: $draftText)
            .focused($isEditorFocused)
            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .regular, language: language))
            .foregroundStyle(theme.text)
            .scrollContentBackground(.hidden)
            .frame(minHeight: BayaanScale.ms(140))
            .overlay(alignment: .topLeading) {
                if draftText.isEmpty {
                    // Lines up with the text container inset of `TextEditor`.
                    Text(
                        CollectionCategoryKind.t(
                            engine,
                            "sheets:note.placeholder",
                            fallback: "Write your note here...",
                            arFallback: "اكتب ملاحظتك هنا…",
                            language: language
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(BayaanScale.ms(12))
            .background(
                theme.text.opacity(0.04),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    .strokeBorder(theme.text.opacity(0.08), lineWidth: 1)
            )
            .accessibilityIdentifier("verse_note_editor_field")
    }

    private var saveButton: some View {
        let ink = canSave ? theme.text : theme.textSecondary
        return Button {
            save()
        } label: {
            HStack(spacing: BayaanScale.ms(8)) {
                BayaanSheetVectorIcon(.featherSave, size: BayaanScale.ms(18), color: ink)
                Text(
                    CollectionCategoryKind.t(
                        engine,
                        "sheets:note.update",
                        fallback: "Update Note",
                        arFallback: "تحديث الملاحظة",
                        language: language
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                    .foregroundStyle(ink)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, BayaanScale.vs(12))
            .background(
                canSave ? theme.text.opacity(0.10) : theme.textSecondary.opacity(0.20),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .disabled(!canSave)
        .accessibilityIdentifier("verse_note_save_button")
    }

    /// Stays open with the text when the note could not be written, so that saving can be tried again.
    private func save() {
        guard canSave else { return }
        isSaving = true
        let content = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave(content)
        if Self.isSaved(content, noteId: note.id, engine: engine) {
            dismiss()
        } else {
            isSaving = false
        }
    }

    /// `onSave` reports no result, so the stored note is read back.
    nonisolated static func isSaved(_ content: String, noteId: String, engine: any BayaanEngineProtocol) -> Bool {
        guard let stored = try? engine.getMultiVerseNote(id: noteId) else { return false }
        return stored.content == content
    }
}
