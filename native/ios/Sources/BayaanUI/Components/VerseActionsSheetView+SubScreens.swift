import BayaanCoreModels
import SwiftUI

extension VerseActionsSheetView {
    // MARK: - Sub-Screens (Word by Word, Highlight, Note, Share)

    /// One verse that spans several Hafs verses shows the words of each of them.
    @ViewBuilder
    var wordByWordSubScreen: some View {
        if store.wordByWordParts.isEmpty {
            wordByWordGrid(
                verseKey: store.verseKey,
                words: store.verseWbwWords,
                wordStudy: store.wordStudy,
                selected: store.selectedWordPosition
            )
        } else {
            ForEach(store.wordByWordParts) { part in
                wordByWordGrid(
                    verseKey: part.verseKey,
                    words: part.words,
                    wordStudy: part.wordStudy,
                    selected: part.verseKey == store.verseKey ? store.selectedWordPosition : nil
                )
            }
        }
    }

    private func wordByWordGrid(
        verseKey key: VerseKey,
        words: [WbwWord],
        wordStudy: WordStudyBundleModel?,
        selected: UInt16?
    ) -> some View {
        let showsTajweed = tajweedEnabled && store.rewayah == .hafs && cachedWordTajweedKey == wordTajweedCacheKey
        return WordByWordStudyView(
            verseKey: key,
            rewayah: store.rewayah,
            words: words,
            wordStudy: wordStudy,
            language: uiLanguage,
            tajweedEnabled: tajweedEnabled,
            tajweedSpansByPosition: showsTajweed ? cachedWordTajweedByPosition : [:],
            fontScale: store.fontScale,
            themeSpec: themeSpec,
            initialSelectedPosition: selected,
            studyPositions: store.studyPositions(of: key),
            engine: engine,
            dataSource: store.dataSource,
            onPlayWordAudio: { word in
                playWordClip(word)
            },
            onOpenWordDetail: { position in
                store.openWordStudy(fromWordByWord: position, of: key)
            }
        )
    }

    var highlightSubScreen: some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
            Text(tr("sheets:highlight.chooseColor", en: "CHOOSE COLOR", ar: "اختر اللون"))
                .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .semibold, language: uiLanguage))
                .tracking(BayaanTypographyRegistry.safeTracking(1.2, for: uiLanguage))
                .foregroundStyle(verseRefColor)
                .padding(.leading, BayaanScale.ms(2))

            HStack(spacing: BayaanScale.ms(14)) {
                ForEach(BayaanHighlightPalette.swatches) { swatch in
                    let isSelected = store.activeHighlight?.colorHex.caseInsensitiveCompare(swatch.hex) == .orderedSame
                        || store.activeHighlight?.colorHex.caseInsensitiveCompare(swatch.key) == .orderedSame
                    Button {
                        store.setHighlightColor(swatch.hex, pageNumber: selectionPageNumber)
                        dismiss()
                    } label: {
                        Circle()
                            .fill(swatch.swatchColor)
                            .frame(width: BayaanScale.ms(44), height: BayaanScale.ms(44))
                            .overlay(
                                Circle().strokeBorder(
                                    isSelected
                                        ? themeSpec.text.opacity(0.55)
                                        : themeSpec.text.opacity(themeSpec.isDark ? 0.18 : 0.22),
                                    lineWidth: isSelected ? 2.5 : 1.5
                                )
                            )
                            .overlay {
                                if isSelected {
                                    BayaanIconView(.check, size: BayaanScale.ms(20), color: Color(bayaanHex: "#333333"))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .bayaanPointerHover(cornerRadius: BayaanScale.ms(22))
                    .accessibilityLabel(
                        BayaanPlayerStudyL10n.highlightColorName(
                            forKey: swatch.key,
                            fallback: swatch.displayName,
                            language: uiLanguage
                        )
                    )
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    .accessibilityIdentifier("verse_highlight_swatch_\(swatch.key)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(BayaanScale.ms(16))
            .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    .strokeBorder(themeSpec.text.opacity(0.06), lineWidth: 1)
            )

            if store.activeHighlight != nil {
                Button {
                    store.clearHighlight()
                    dismiss()
                } label: {
                    HStack(spacing: BayaanScale.ms(8)) {
                        BayaanSheetVectorIcon(.featherXCircle, size: BayaanScale.ms(16), color: Color(bayaanHex: "#ff4444"))
                        Text(tr("sheets:highlight.remove", en: "Remove Highlight", ar: "إزالة التظليل"))
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: uiLanguage))
                            .foregroundStyle(Color(bayaanHex: "#ff4444"))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.vs(13))
                    .background(Color(bayaanHex: "#ff4444", alpha: 0.08), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                    .bayaanPointerHover(cornerRadius: BayaanScale.ms(12))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("verse_highlight_remove")
            }
        }
    }

    /// Matches `NoteContent.tsx:45-121` & `VerseNoteSheet.tsx`:
    /// - Default opens a fresh blank draft so users can create unlimited independent notes per verse/range (`createNew: true`).
    /// - Existing notes on the verse are listed cleanly below for optional inline editing or deletion.
    var personalNoteSubScreen: some View {
        let canSave = !store.noteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isEditingExisting = store.activeNoteId != nil
        let noteHeading = isEditingExisting
            ? BayaanPlayerStudyL10n.sectionTitle(
                tr("sheets:note.editTitleWithoutRef", en: "Edit Note", ar: "تعديل الملاحظة"),
                language: uiLanguage
            )
            : BayaanPlayerStudyL10n.sectionTitle(
                tr("sheets:note.titleWithoutRef", en: "Note", ar: "ملاحظة"),
                language: uiLanguage
            )
        let savedNotesHeading = "\(BayaanPlayerStudyL10n.sectionTitle(tr("collection:collectionScreen.notes", en: "Notes", ar: "الملاحظات"), language: uiLanguage)) (\(ListeningFormatting.localizeDigits("\(store.verseNotes.count)", language: uiLanguage)))"

        return VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
            HStack {
                Text(noteHeading)
                    .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: uiLanguage))
                    .tracking(BayaanTypographyRegistry.safeTracking(1.2, for: uiLanguage))
                    .foregroundStyle(secondaryInkColor.opacity(0.70))

                Spacer()

                if isEditingExisting {
                    Button {
                        store.startNewNoteDraft()
                    } label: {
                        Text(tr("sheets:verseActions.addNote", en: "Add Note", ar: "إضافة ملاحظة"))
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: uiLanguage))
                            .foregroundStyle(secondaryInkColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("verse_note_add_new_button")
                }
            }

            ZStack(alignment: .topLeading) {
                if store.noteDraft.isEmpty {
                    Text(tr("sheets:note.placeholder", en: "Write your note here...", ar: "اكتب ملاحظتك هنا…"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .regular, language: uiLanguage))
                        .foregroundStyle(secondaryInkColor.opacity(0.50))
                        .padding(.horizontal, BayaanScale.ms(19))
                        .padding(.vertical, BayaanScale.ms(22))
                        .allowsHitTesting(false)
                }

                TextEditor(text: $store.noteDraft)
                    .focused($isNoteFocused)
                    .task { await focusNoteAfterTransition() }
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .regular, language: uiLanguage))
                    .foregroundStyle(themeSpec.text)
                    .frame(minHeight: BayaanScale.vs(120))
                    .padding(BayaanScale.ms(14))
                    .scrollContentBackground(.hidden)
                    .accessibilityIdentifier("verse_note_draft_editor")
            }
            .background(
                themeSpec.card,
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
            )

            VStack(spacing: BayaanScale.vs(10)) {
                Button {
                    if store.saveNote(createNew: !isEditingExisting) != nil {
                        dismiss()
                    }
                } label: {
                    HStack(spacing: BayaanScale.ms(8)) {
                        BayaanSheetVectorIcon(
                            .featherSave,
                            size: BayaanScale.ms(18),
                            color: canSave ? themeSpec.text : secondaryInkColor
                        )
                        Text(
                            isEditingExisting
                                ? tr("sheets:note.update", en: "Update Note", ar: "تحديث الملاحظة")
                                : tr("sheets:note.save", en: "Save Note", ar: "حفظ الملاحظة")
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: uiLanguage))
                            .foregroundStyle(canSave ? themeSpec.text : secondaryInkColor)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.vs(12))
                    .background(
                        canSave ? themeSpec.text.opacity(0.10) : secondaryInkColor.opacity(0.20),
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    )
                    .bayaanPointerHover(cornerRadius: BayaanScale.ms(12))
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
                .accessibilityIdentifier("verse_note_save_cta")

                if let editId = store.activeNoteId {
                    Button {
                        store.deleteNote(id: editId)
                        dismiss()
                    } label: {
                        HStack(spacing: BayaanScale.ms(8)) {
                            BayaanSheetVectorIcon(
                                .featherMinusCircle,
                                size: BayaanScale.ms(18),
                                color: Color(bayaanHex: "#ff4444")
                            )
                            Text(tr("common:actions.delete", en: "Delete", ar: "حذف"))
                                .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: uiLanguage))
                                .foregroundStyle(Color(bayaanHex: "#ff4444"))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, BayaanScale.vs(14))
                        .background(
                            Color(bayaanHex: "#ff4444", alpha: 0.10),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("verse_note_delete_cta")
                }
            }

            if !store.verseNotes.isEmpty {
                VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
                    Text(savedNotesHeading)
                        .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: uiLanguage))
                        .tracking(BayaanTypographyRegistry.safeTracking(1.2, for: uiLanguage))
                        .foregroundStyle(secondaryInkColor.opacity(0.70))
                        .padding(.top, BayaanScale.ms(6))

                    ForEach(store.verseNotes) { note in
                        let isSelected = store.activeNoteId == note.id
                        Button {
                            store.selectNoteForEditing(note)
                            isNoteFocused = true
                        } label: {
                            HStack(spacing: BayaanScale.ms(10)) {
                                Text(note.content)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: uiLanguage))
                                    .foregroundStyle(themeSpec.text)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                Text(
                                    isSelected
                                        ? (uiLanguage == .ar ? "قيد التعديل" : "Editing")
                                        : tr("common:actions.edit", en: "Edit", ar: "تعديل")
                                )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: uiLanguage))
                                    .foregroundStyle(secondaryInkColor)
                            }
                            .padding(.horizontal, BayaanScale.ms(12))
                            .padding(.vertical, BayaanScale.ms(10))
                            .background(
                                isSelected ? themeSpec.text.opacity(0.10) : themeSpec.text.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                            )
                            .bayaanPointerHover(cornerRadius: BayaanScale.ms(10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("verse_existing_note_\(note.id)")
                    }
                }
            }
        }
    }

    /// A field takes no focus while its screen is still sliding in.
    private func focusNoteAfterTransition() async {
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        isNoteFocused = true
    }

    var shareVerseSubScreen: some View {
        let input = store.makeStudioShareCardInput(
            language: uiLanguage,
            digitalKhattFontFilename: resolvedShareCardFontFilename
        )
        return InlineShareCardStudioView(
            input: input,
            engine: engine,
            overrideIsDarkMode: themeSpec.isDark,
            onDone: {
                dismiss()
            }
        )
    }
}
