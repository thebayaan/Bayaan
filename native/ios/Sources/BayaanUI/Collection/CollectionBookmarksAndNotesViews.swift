import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - 1. Flat Bookmarks Screen (`app/(tabs)/(c.collection)/collection/bookmarks.tsx`)

/// Strictly flat chronological Bookmarks screen (ZERO bookmark folders, ZERO highlights section).
public struct CollectionBookmarksView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.collectionListBottomPadding) private var listBottomPadding

    public let engine: any BayaanEngineProtocol
    @Bindable public var collectionStore: UserCollectionStore
    public let onOpenVerse: ((VerseKey) -> Void)?
    /// Opens the row in the rewayah it was saved in; `onOpenVerse` is used when it is `nil`.
    public let onOpenSavedVerse: ((SavedVerseOpenRequest) -> Void)?

    @State private var isOpeningVerse: Bool = false
    @State private var savedVerses = SavedVerseStore()
    @State private var previewRenderer: MushafRenderer = .dkV2
    @State private var scrollTitle = CollectionScrollTitleState()

    public init(
        engine: any BayaanEngineProtocol,
        collectionStore: UserCollectionStore,
        onOpenVerse: ((VerseKey) -> Void)? = nil,
        onOpenSavedVerse: ((SavedVerseOpenRequest) -> Void)? = nil
    ) {
        self.engine = engine
        self.collectionStore = collectionStore
        self.onOpenVerse = onOpenVerse
        self.onOpenSavedVerse = onOpenSavedVerse
    }

    private func openSavedVerse(_ ref: SavedVerseRef) {
        let request = SavedVerseOpenRequest(ref)
        if let onOpenSavedVerse {
            onOpenSavedVerse(request)
        } else {
            onOpenVerse?(request.verseKey)
        }
    }

    private var titleText: String {
        CollectionCategoryKind.t(
            engine,
            "common:terms.bookmarks",
            fallback: "Bookmarks",
            arFallback: "العلامات المرجعية",
            language: language
        )
    }

    private var neededSurahs: Set<SavedVerseStore.SurahKey> {
        SavedVerseStore.neededSurahs(for: collectionStore.flatBookmarks.map(SavedVerseRef.init(bookmark:)))
    }

    public var body: some View {
        Group {
            if collectionStore.flatBookmarks.isEmpty {
                CollectionMaxWidthContainer {
                    CollectionEmptyStateView(
                        title: CollectionCategoryKind.t(
                            engine,
                            "collection:collectionScreen.empty.bookmarks",
                            fallback: "No bookmarks yet",
                            arFallback: "لا توجد علامات مرجعية بعد",
                            language: language
                        ),
                        subtitle: CollectionCategoryKind.t(
                            engine,
                            "collection:bookmarksScreen.emptySubtitle",
                            fallback: "Bookmark verses to see them here",
                            arFallback: "ضع علامات مرجعية على الآيات لتظهر هنا",
                            language: language
                        )
                    ) {
                        BayaanExtendedIconView(
                            .featherBookmark,
                            size: BayaanScale.ms(48),
                            color: theme.textSecondary
                        )
                    }
                    .accessibilityIdentifier("collection_bookmarks_empty")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    CollectionMaxWidthContainer {
                        VStack(spacing: 0) {
                            CollectionHeroHeader(
                                title: titleText,
                                subtitle: CollectionCategoryKind.tPlural(
                                    engine,
                                    "collection:bookmarksScreen.count",
                                    count: collectionStore.flatBookmarks.count,
                                    fallback: collectionStore.flatBookmarks.count == 1 ? "{{count}} bookmark" : "{{count}} bookmarks",
                                    arFallback: collectionStore.flatBookmarks.count == 1 ? "علامة مرجعية واحدة" : (collectionStore.flatBookmarks.count == 2 ? "علامتان مرجعيتان" : "{{count}} علامات مرجعية"),
                                    language: language
                                ),
                                style: .savedVerses
                            ) {
                                BayaanExtendedIconView(
                                    .featherBookmark,
                                    size: BayaanScale.ms(30),
                                    color: theme.text
                                )
                            }

                            LazyVStack(spacing: 0) {
                                ForEach(collectionStore.flatBookmarks) { bookmark in
                                    bookmarkCard(bookmark)
                                }
                            }
                        }
                        .padding(.bottom, listBottomPadding)
                        .collectionScrollTitleContent(scrollTitle)
                    }
                }
            }
        }
        .background(theme.background.ignoresSafeArea())
        .collectionScrollTitleBar(titleText, hasContent: !collectionStore.flatBookmarks.isEmpty, state: scrollTitle)
        .onAppear {
            isOpeningVerse = false
            previewRenderer = CollectionVerseTextPreview.savedRenderer(engine: engine)
            collectionStore.refreshFromEngine(domains: [.bookmarks])
        }
        .task(id: neededSurahs) {
            await savedVerses.load(neededSurahs, engine: engine)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_bookmarks_screen")
    }

    private func openBookmark(_ ref: SavedVerseRef) {
        guard !isOpeningVerse else { return }
        isOpeningVerse = true
        #if os(iOS)
        BayaanHaptics.impact(.light)
        #endif
        openSavedVerse(ref)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            isOpeningVerse = false
        }
    }

    private func bookmarkCard(_ bookmark: FlatBookmarkModel) -> some View {
        let surahMeta = try? engine.surah(number: bookmark.surahNumber)
        let surahFallback = CollectionCategoryKind.tWith(
            engine,
            "common:labels.surahNumber",
            params: [TranslationParam(key: "number", value: "\(bookmark.surahNumber)")],
            fallback: "Surah {{number}}",
            arFallback: "سورة {{number}}",
            language: language
        )
        let surahName = language == .ar ? (surahMeta?.nameArabic ?? surahFallback) : (surahMeta?.name ?? surahFallback)
        let ref = SavedVerseRef(bookmark: bookmark)
        let description = savedVerses.description(of: ref)
        let verseLabel = description.label(
            hafsLabel: "\(bookmark.surahNumber):\(bookmark.ayahNumber)",
            engine: engine,
            language: language
        )

        let optionsPayload = CollectionOptionsPayload(
            title: surahName,
            subtitle: description.subtitle(hafsAyah: bookmark.ayahNumber, engine: engine, language: language),
            options: [
                CollectionOptionItem(
                    id: "remove",
                    label: CollectionCategoryKind.t(
                        engine,
                        "collection:bookmarksScreen.removeBookmark",
                        fallback: "Remove Bookmark",
                        arFallback: "إزالة العلامة المرجعية",
                        language: language
                    ),
                    systemImage: "minus.circle",
                    isDestructive: true
                ) {
                    collectionStore.removeFlatBookmark(
                        anchor: bookmark.verseKey,
                        fallbackVerseKey: VerseKey(surah: bookmark.surahNumber, ayah: bookmark.ayahNumber)
                    )
                },
            ]
        )

        return CollectionSavedVerseCard(
            engine: engine,
            surahNumber: bookmark.surahNumber,
            surahName: surahName,
            rewayahId: bookmark.rewayahId,
            verseLabel: verseLabel,
            options: optionsPayload,
            optionsIdentifier: "bookmark_options_\(bookmark.verseKey)",
            onOpen: { openBookmark(ref) }
        ) {
            CollectionVerseTextPreview(
                text: savedVerses.previewText(for: ref, description: description, engine: engine),
                fallbackLabel: verseLabel,
                renderer: previewRenderer,
                rewayahId: bookmark.rewayahId
            )
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.top, BayaanScale.ms(16))
            .padding(.bottom, BayaanScale.ms(18))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_bookmark_card_\(bookmark.verseKey)")
    }
}

// MARK: - 2. Multi-Verse Notes Screen (`app/(tabs)/(c.collection)/collection/notes.tsx`)

public struct CollectionNotesView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.collectionListBottomPadding) private var listBottomPadding

    public let engine: any BayaanEngineProtocol
    @Bindable public var collectionStore: UserCollectionStore
    public let onOpenVerse: ((VerseKey) -> Void)?
    /// Opens the row in the rewayah it was saved in; `onOpenVerse` is used when it is `nil`.
    public let onOpenSavedVerse: ((SavedVerseOpenRequest) -> Void)?

    @State private var editingNote: MultiVerseNoteModel?
    @State private var savedVerses = SavedVerseStore()
    @State private var previewRenderer: MushafRenderer = .dkV2
    @State private var scrollTitle = CollectionScrollTitleState()

    public init(
        engine: any BayaanEngineProtocol,
        collectionStore: UserCollectionStore,
        onOpenVerse: ((VerseKey) -> Void)? = nil,
        onOpenSavedVerse: ((SavedVerseOpenRequest) -> Void)? = nil
    ) {
        self.engine = engine
        self.collectionStore = collectionStore
        self.onOpenVerse = onOpenVerse
        self.onOpenSavedVerse = onOpenSavedVerse
    }

    private func openSavedVerse(_ ref: SavedVerseRef) {
        let request = SavedVerseOpenRequest(ref)
        if let onOpenSavedVerse {
            onOpenSavedVerse(request)
        } else {
            onOpenVerse?(request.verseKey)
        }
    }

    private var titleText: String {
        CollectionCategoryKind.t(
            engine,
            "collection:collectionScreen.notes",
            fallback: "Notes",
            arFallback: "الملاحظات",
            language: language
        )
    }

    private var neededSurahs: Set<SavedVerseStore.SurahKey> {
        SavedVerseStore.neededSurahs(for: collectionStore.notes.map(SavedVerseRef.init(note:)))
    }

    public var body: some View {
        Group {
            if collectionStore.notes.isEmpty {
                CollectionMaxWidthContainer {
                    CollectionEmptyStateView(
                        title: CollectionCategoryKind.t(
                            engine,
                            "collection:collectionScreen.empty.notes",
                            fallback: "No notes yet",
                            arFallback: "لا توجد ملاحظات بعد",
                            language: language
                        ),
                        subtitle: CollectionCategoryKind.t(
                            engine,
                            "collection:notesScreen.emptySubtitle",
                            fallback: "Add notes to verses to see them here",
                            arFallback: "أضف ملاحظات على الآيات لتظهر هنا",
                            language: language
                        )
                    ) {
                        BayaanExtendedIconView(
                            .featherFileText,
                            size: BayaanScale.ms(48),
                            color: theme.textSecondary
                        )
                    }
                    .accessibilityIdentifier("collection_notes_empty")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    CollectionMaxWidthContainer {
                        VStack(spacing: 0) {
                            CollectionHeroHeader(
                                title: titleText,
                                subtitle: CollectionCategoryKind.tPlural(
                                    engine,
                                    "collection:notesScreen.count",
                                    count: collectionStore.notes.count,
                                    fallback: collectionStore.notes.count == 1 ? "{{count}} note" : "{{count}} notes",
                                    arFallback: collectionStore.notes.count == 1 ? "ملاحظة واحدة" : (collectionStore.notes.count == 2 ? "ملاحظتان" : "{{count}} ملاحظات"),
                                    language: language
                                ),
                                style: .savedVerses
                            ) {
                                BayaanExtendedIconView(
                                    .featherFileText,
                                    size: BayaanScale.ms(30),
                                    color: theme.text
                                )
                            }

                            LazyVStack(spacing: 0) {
                                ForEach(collectionStore.notes) { note in
                                    noteCard(note)
                                }
                            }
                        }
                        .padding(.bottom, listBottomPadding)
                        .collectionScrollTitleContent(scrollTitle)
                    }
                }
            }
        }
        .background(theme.background.ignoresSafeArea())
        .collectionScrollTitleBar(titleText, hasContent: !collectionStore.notes.isEmpty, state: scrollTitle)
        .onAppear {
            previewRenderer = CollectionVerseTextPreview.savedRenderer(engine: engine)
            collectionStore.reloadNotesFromEngine()
        }
        .task(id: neededSurahs) {
            await savedVerses.load(neededSurahs, engine: engine)
        }
        .sheet(item: sheetCoordinator == nil ? $editingNote : Binding<MultiVerseNoteModel?>.constant(nil)) { note in
            VerseNoteEditorSheet(
                engine: engine,
                note: note,
                onSave: { newContent in
                    collectionStore.updateNoteContent(id: note.id, content: newContent)
                },
                onDelete: {
                    collectionStore.deleteNote(id: note.id)
                }
            )
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_notes_screen")
    }

    private func presentNoteEditor(for note: MultiVerseNoteModel, replaceActive: Bool = false) {
        if let sheetCoordinator {
            sheetCoordinator.present(
                .verseNote(
                    note: note,
                    onSave: { newContent in
                        collectionStore.updateNoteContent(id: note.id, content: newContent)
                    },
                    onDelete: {
                        collectionStore.deleteNote(id: note.id)
                    }
                ),
                replaceActive: replaceActive
            )
        } else {
            editingNote = note
        }
    }

    private func noteCard(_ note: MultiVerseNoteModel) -> some View {
        let surahMeta = try? engine.surah(number: note.surahNumber)
        let surahFallback = CollectionCategoryKind.tWith(
            engine,
            "common:labels.surahNumber",
            params: [TranslationParam(key: "number", value: "\(note.surahNumber)")],
            fallback: "Surah {{number}}",
            arFallback: "سورة {{number}}",
            language: language
        )
        let surahName = language == .ar ? (surahMeta?.nameArabic ?? surahFallback) : (surahMeta?.name ?? surahFallback)
        let ref = SavedVerseRef(note: note)
        let description = savedVerses.description(of: ref)
        let verseLabel = description.label(
            hafsLabel: Self.formatVerseRangeLabel(note: note),
            engine: engine,
            language: language
        )
        let accentColor = theme.textSecondary

        let optionsPayload = CollectionOptionsPayload(
            title: surahName,
            subtitle: description.subtitle(hafsAyah: note.ayahNumber, engine: engine, language: language),
            options: [
                CollectionOptionItem(
                    id: "open",
                    label: CollectionCategoryKind.t(
                        engine,
                        "collection:notesScreen.openVerse",
                        fallback: "Open Verse",
                        arFallback: "فتح الآية",
                        language: language
                    ),
                    systemImage: "book"
                ) {
                    openSavedVerse(ref)
                },
                CollectionOptionItem(
                    id: "edit",
                    label: CollectionCategoryKind.t(
                        engine,
                        "collection:notesScreen.editNote",
                        fallback: "Edit Note",
                        arFallback: "تعديل الملاحظة",
                        language: language
                    ),
                    systemImage: "pencil"
                ) {
                    if sheetCoordinator != nil {
                        presentNoteEditor(for: note, replaceActive: true)
                    } else {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            editingNote = note
                        }
                    }
                },
                CollectionOptionItem(
                    id: "delete",
                    label: CollectionCategoryKind.t(
                        engine,
                        "collection:notesScreen.deleteNote",
                        fallback: "Delete Note",
                        arFallback: "حذف الملاحظة",
                        language: language
                    ),
                    systemImage: "minus.circle",
                    isDestructive: true
                ) {
                    collectionStore.deleteNote(id: note.id)
                },
            ]
        )

        return CollectionSavedVerseCard(
            engine: engine,
            surahNumber: note.surahNumber,
            surahName: surahName,
            rewayahId: note.rewayahId,
            verseLabel: verseLabel,
            options: optionsPayload,
            optionsIdentifier: "note_options_\(note.id)",
            onOpen: { presentNoteEditor(for: note) }
        ) {
            // Verse preview + hairline + 2-line italic note preview
            VStack(spacing: 0) {
                CollectionVerseTextPreview(
                    text: savedVerses.previewText(for: ref, description: description, engine: engine),
                    fallbackLabel: verseLabel,
                    renderer: previewRenderer,
                    rewayahId: note.rewayahId
                )
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.top, BayaanScale.ms(16))
                .padding(.bottom, BayaanScale.ms(14))

                VStack(spacing: 0) {
                    Rectangle()
                        .fill(accentColor.opacity(0.10))
                        .frame(height: 1)
                        .padding(.bottom, BayaanScale.ms(10))

                    Text(note.content)
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language).italic())
                        .foregroundStyle(accentColor)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .lineSpacing(4)
                }
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.bottom, BayaanScale.ms(16))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_note_card_\(note.id)")
    }

    internal static func formatVerseRangeLabel(note: MultiVerseNoteModel) -> String {
        guard note.verseKeys.count > 1,
              let first = note.verseKeys.first,
              let last = note.verseKeys.last
        else {
            return "\(note.surahNumber):\(note.ayahNumber)"
        }
        let firstParts = first.split(separator: ":")
        let lastParts = last.split(separator: ":")
        guard firstParts.count >= 2, lastParts.count >= 2 else {
            return "\(note.surahNumber):\(note.ayahNumber)"
        }
        if firstParts[0] == lastParts[0] {
            return "\(firstParts[0]):\(firstParts[1])-\(lastParts[1])"
        }
        return "\(firstParts[0]):\(firstParts[1]) - \(lastParts[0]):\(lastParts[1])"
    }
}

// MARK: - 5-Color Highlight Swatch Picker (`components/sheets/verse-actions/HighlightContent.tsx` 1:1)

/// Reusable 5-color Highlight picker for Mushaf verse annotations (NOT a Collection tab/screen).
public struct CollectionHighlightPaletteView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let engine: (any BayaanEngineProtocol)?
    public let currentColor: HighlightColorKind?
    public let onSelectColor: (HighlightColorKind) -> Void
    public let onRemoveHighlight: () -> Void

    public init(
        engine: (any BayaanEngineProtocol)? = nil,
        currentColor: HighlightColorKind?,
        onSelectColor: @escaping (HighlightColorKind) -> Void,
        onRemoveHighlight: @escaping () -> Void
    ) {
        self.engine = engine
        self.currentColor = currentColor
        self.onSelectColor = onSelectColor
        self.onRemoveHighlight = onRemoveHighlight
    }

    private func colorAccessibilityLabel(for kind: HighlightColorKind) -> String {
        if language == .ar {
            let colorName: String = switch kind {
            case .yellow: "أصفر"
            case .green: "أخضر"
            case .blue: "أزرق"
            case .orange: "برتقالي"
            case .purple: "بنفسجي"
            }
            return "تظليل \(colorName)"
        }
        return "Highlight \(kind.rawValue)"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
            Text(
                CollectionCategoryKind.tOpt(
                    engine,
                    "sheets:highlight.chooseColor",
                    language: language,
                    en: "CHOOSE COLOR",
                    ar: "اختر اللون"
                )
            )
                .bayaanTextStyle(size: BayaanScale.ms(10), weight: .semibold, language: language, tracking: 1.2)
                .foregroundStyle(theme.textTertiary)

            HStack(spacing: BayaanScale.ms(14)) {
                ForEach(HighlightColorKind.allCases) { kind in
                    let isSelected = currentColor == kind
                    Button {
                        #if os(iOS)
                        BayaanHaptics.impact(.light)
                        #endif
                        onSelectColor(kind)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(BayaanHighlightPalette.swatchColor(for: kind))
                                .frame(width: BayaanScale.ms(44), height: BayaanScale.ms(44))
                                .overlay(
                                    Circle().strokeBorder(
                                        isSelected ? theme.text.opacity(0.40) : theme.text.opacity(0.08),
                                        lineWidth: isSelected ? 2.5 : 1.5
                                    )
                                )
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: BayaanScale.ms(18), weight: .bold))
                                    .foregroundStyle(Color(bayaanHex: "#333333"))
                            }
                        }
                    }
                    .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.92))
                    .accessibilityLabel(colorAccessibilityLabel(for: kind))
                    .accessibilityIdentifier("highlight_swatch_\(kind.rawValue)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(BayaanScale.ms(16))
            .background(
                theme.text.opacity(0.04),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
            )

            if currentColor != nil {
                Button {
                    #if os(iOS)
                    BayaanHaptics.impact(.light)
                    #endif
                    onRemoveHighlight()
                } label: {
                    HStack(spacing: BayaanScale.ms(8)) {
                        Image(systemName: "xmark.circle")
                            .font(.system(size: BayaanScale.ms(16), weight: .medium))
                        Text(
                            CollectionCategoryKind.tOpt(
                                engine,
                                "sheets:highlight.remove",
                                language: language,
                                en: "Remove Highlight",
                                ar: "إزالة التظليل"
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                    }
                    .foregroundStyle(Color(bayaanHex: "#ff4444"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.vs(13))
                    .background(
                        Color(bayaanHex: "#ff4444").opacity(0.08),
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("highlight_remove_button")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("highlight_palette_view")
    }
}
