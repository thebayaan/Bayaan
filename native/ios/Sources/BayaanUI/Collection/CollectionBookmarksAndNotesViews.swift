import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Saved Verse Card Pieces (`components/collection/CollectionVersePreview.tsx`)

/// Full Arabic text of a saved row in the user's Mushaf font. `text` is `nil` while its rewayah loads.
internal struct CollectionVerseTextPreview: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let text: String?
    /// Shown when the rewayah has no text for the verse.
    let fallbackLabel: String?
    let renderer: MushafRenderer
    let rewayahId: RewayahId

    /// The renderer chosen in the Mushaf settings.
    static func savedRenderer(engine: any BayaanEngineProtocol) -> MushafRenderer {
        guard let settings = try? engine.getAppSettings() else { return .dkV2 }
        return MushafRenderer.from(script: settings.mushafScript)
    }

    var body: some View {
        if let text, text.isEmpty {
            Text(fallbackLabel ?? "")
                .font(BayaanFont.ui(size: 14, weight: .medium, language: language))
                .foregroundStyle(theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .center)
        } else {
            Text(text ?? " ")
                .font(MushafFontLoader.shared.digitalKhattReadingFont(for: renderer, rewayah: rewayahId, size: 22))
                .dynamicTypeSize(.large) // fixed 22 pt, as the Skia preview
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
                .lineSpacing(8)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .center)
                .environment(\.layoutDirection, .rightToLeft)
        }
    }
}

/// Verse number pill of a bookmark or note card; hidden while the number is not known yet.
private struct CollectionVersePill: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let label: String?

    var body: some View {
        if let label {
            Text(label)
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                .foregroundStyle(theme.textSecondary)
                .padding(.horizontal, BayaanScale.ms(6))
                .padding(.vertical, BayaanScale.ms(3))
                .background(
                    theme.textSecondary.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
                )
        }
    }
}

// MARK: - 1. Flat Bookmarks Screen (`app/(tabs)/(c.collection)/collection/bookmarks.tsx`)

/// Strictly flat chronological Bookmarks screen (ZERO bookmark folders, ZERO highlights section).
public struct CollectionBookmarksView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let engine: any BayaanEngineProtocol
    @Bindable public var collectionStore: UserCollectionStore
    public let onOpenVerse: ((VerseKey) -> Void)?
    /// Opens the row in the rewayah it was saved in; `onOpenVerse` is used when it is `nil`.
    public let onOpenSavedVerse: ((SavedVerseOpenRequest) -> Void)?

    @State private var isOpeningVerse: Bool = false
    @State private var savedVerses = SavedVerseStore()
    @State private var previewRenderer: MushafRenderer = .dkV2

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
                                )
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
                        .padding(.bottom, 108)
                    }
                }
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(titleText)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            isOpeningVerse = false
            previewRenderer = CollectionVerseTextPreview.savedRenderer(engine: engine)
            collectionStore.refreshFromEngine()
        }
        .task(id: neededSurahs) {
            await savedVerses.load(neededSurahs, engine: engine)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_bookmarks_screen")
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
        let accentColor = theme.textSecondary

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
        let optionsModel = optionsPayload.buildMenuModel()

        return VStack(spacing: 0) {
            // Top bar: verse pill + optional non-Hafs rewayah pill + hairlines + SurahNames glyph + •••
            HStack(spacing: 0) {
                CollectionVersePill(label: verseLabel)

                if bookmark.rewayahId != .hafs {
                    Text(collectionRewayahShortLabel(bookmark.rewayahId, language: language, engine: engine))
                        .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .medium, language: language))
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, BayaanScale.ms(6))
                        .padding(.vertical, BayaanScale.ms(3))
                        .background(
                            accentColor.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
                        )
                        .padding(.leading, BayaanScale.ms(6))
                }

                Rectangle()
                    .fill(accentColor.opacity(0.20))
                    .frame(height: 1)
                    .padding(.horizontal, BayaanScale.ms(10))

                Text(BayaanSurahCalligraphy.glyph(for: bookmark.surahNumber))
                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(22)))
                    .foregroundStyle(accentColor)
                    .lineLimit(1)

                Rectangle()
                    .fill(accentColor.opacity(0.20))
                    .frame(height: 1)
                    .padding(.horizontal, BayaanScale.ms(10))

                OptionsMenuView(
                    model: optionsModel,
                    trigger: .tap,
                    accessibilityLabel: CollectionCategoryKind.t(
                        engine,
                        "home:surahItem.moreOptions",
                        fallback: "More options",
                        arFallback: "خيارات إضافية",
                        language: language
                    ),
                    accessibilityIdentifier: "bookmark_options_\(bookmark.verseKey)",
                    onPhoneFallback: sheetCoordinator != nil
                        ? { sheetCoordinator?.present(.collectionOptions(payload: optionsPayload)) }
                        : nil
                ) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: BayaanScale.ms(16), weight: .medium))
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, BayaanScale.ms(12))
                        .padding(.vertical, BayaanScale.ms(4))
                        .contentShape(Rectangle())
                }
            }
            .padding(.vertical, BayaanScale.ms(10))
            .padding(.leading, BayaanScale.ms(14))
            .background(accentColor.opacity(0.05))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(accentColor.opacity(0.10))
                    .frame(height: 1)
            }

            // Arabic verse preview body (tap opens Mushaf)
            Button {
                guard !isOpeningVerse else { return }
                isOpeningVerse = true
                #if os(iOS)
                BayaanHaptics.impact(.light)
                #endif
                openSavedVerse(ref)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    isOpeningVerse = false
                }
            } label: {
                CollectionVerseTextPreview(
                    text: savedVerses.previewText(for: ref, description: description, engine: engine),
                    fallbackLabel: verseLabel,
                    renderer: previewRenderer,
                    rewayahId: bookmark.rewayahId
                )
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.top, BayaanScale.ms(16))
                .padding(.bottom, BayaanScale.ms(18))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(theme.card)
        .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
                .strokeBorder(accentColor.opacity(0.15), lineWidth: 1)
        )
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.vertical, BayaanScale.ms(6))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_bookmark_card_\(bookmark.verseKey)")
    }
}

// MARK: - 2. Multi-Verse Notes Screen (`app/(tabs)/(c.collection)/collection/notes.tsx`)

public struct CollectionNotesView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let engine: any BayaanEngineProtocol
    @Bindable public var collectionStore: UserCollectionStore
    public let onOpenVerse: ((VerseKey) -> Void)?
    /// Opens the row in the rewayah it was saved in; `onOpenVerse` is used when it is `nil`.
    public let onOpenSavedVerse: ((SavedVerseOpenRequest) -> Void)?

    @State private var editingNote: MultiVerseNoteModel?
    @State private var savedVerses = SavedVerseStore()
    @State private var previewRenderer: MushafRenderer = .dkV2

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
                                )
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
                        .padding(.bottom, 108)
                    }
                }
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(titleText)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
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
        let optionsModel = optionsPayload.buildMenuModel()

        return VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 0) {
                CollectionVersePill(label: verseLabel)

                if note.rewayahId != .hafs {
                    Text(collectionRewayahShortLabel(note.rewayahId, language: language, engine: engine))
                        .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .medium, language: language))
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, BayaanScale.ms(6))
                        .padding(.vertical, BayaanScale.ms(3))
                        .background(
                            accentColor.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
                        )
                        .padding(.leading, BayaanScale.ms(6))
                }

                Rectangle()
                    .fill(accentColor.opacity(0.20))
                    .frame(height: 1)
                    .padding(.horizontal, BayaanScale.ms(10))

                Text(BayaanSurahCalligraphy.glyph(for: note.surahNumber))
                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(22)))
                    .foregroundStyle(accentColor)
                    .lineLimit(1)

                Rectangle()
                    .fill(accentColor.opacity(0.20))
                    .frame(height: 1)
                    .padding(.horizontal, BayaanScale.ms(10))

                OptionsMenuView(
                    model: optionsModel,
                    trigger: .tap,
                    accessibilityLabel: CollectionCategoryKind.t(
                        engine,
                        "home:surahItem.moreOptions",
                        fallback: "More options",
                        arFallback: "خيارات إضافية",
                        language: language
                    ),
                    accessibilityIdentifier: "note_options_\(note.id)",
                    onPhoneFallback: sheetCoordinator != nil
                        ? { sheetCoordinator?.present(.collectionOptions(payload: optionsPayload)) }
                        : nil
                ) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: BayaanScale.ms(16), weight: .medium))
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, BayaanScale.ms(12))
                        .padding(.vertical, BayaanScale.ms(4))
                        .contentShape(Rectangle())
                }
            }
            .padding(.vertical, BayaanScale.ms(10))
            .padding(.leading, BayaanScale.ms(14))
            .background(accentColor.opacity(0.05))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(accentColor.opacity(0.10))
                    .frame(height: 1)
            }

            // Body: verse preview + hairline + 2-line italic note preview (tap opens editor)
            Button {
                presentNoteEditor(for: note)
            } label: {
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
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(theme.card)
        .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
                .strokeBorder(accentColor.opacity(0.15), lineWidth: 1)
        )
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.vertical, BayaanScale.ms(6))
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

                    Button {
                        guard canSave else { return }
                        isSaving = true
                        onSave(draftText.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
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
                            .opacity(canSave ? 1.0 : 0.4)
                    }
                    .disabled(!canSave)
                    .frame(minWidth: BayaanScale.ms(60), alignment: .trailing)
                    .accessibilityIdentifier("verse_note_save_button")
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

                        // Multiline editor
                        TextEditor(text: $draftText)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .regular, language: language))
                            .foregroundStyle(theme.text)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: BayaanScale.ms(140))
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
        .task(id: note.id) {
            await savedVerses.load(SavedVerseStore.neededSurahs(for: [SavedVerseRef(note: note)]), engine: engine)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("verse_note_editor_sheet")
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
