import BayaanCoreModels
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

// MARK: - User Audio Uploads Screen (`app/(tabs)/(c.collection)/collection/uploads.tsx`)

/// User Audio Uploads screen:
/// - `UIDocumentPickerViewController` audio import -> `<Documents>/user-recitations/`
/// - Temporary picker cache copy cleanup + >100 MB non-blocking large-file warning
/// - Says how many shared files the root view imported
/// - Full `OrganizeRecitationSheet` backed 100% by Rust `organizeUserUpload` & `deleteUserUploadsCascade`
public struct UploadsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.collectionListBottomPadding) private var listBottomPadding

    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    public let onOpenReciter: ((CatalogReciter) -> Void)?
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var showDocumentPicker: Bool = false
    @State private var importError: String?
    @State private var importNotice: String?
    /// A second pick can start before the first one is done, so this counts.
    @State private var runningImports: Int = 0
    @State private var singleImportedUpload: UserAudioUpload?
    @State private var editingUpload: UserAudioUpload?
    @State private var deletingUpload: UserAudioUpload?
    @State private var showRemoveAllConfirm: Bool = false
    @State private var selectPlaylistTrack: PlaylistTrackItem?
    @State private var surahInfoTarget: SurahMeta?
    @State private var scrollTitle = CollectionScrollTitleState()

    public init(
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        onOpenReciter: ((CatalogReciter) -> Void)? = nil,
        onOpenVerse: ((VerseKey) -> Void)? = nil
    ) {
        self.player = player
        self.collectionStore = collectionStore
        self.onOpenReciter = onOpenReciter
        self.onOpenVerse = onOpenVerse
    }

    private var engine: any BayaanEngineProtocol {
        collectionStore.engine
    }

    private var titleText: String {
        CollectionCategoryKind.t(
            engine,
            "common:terms.uploads",
            fallback: "Uploads",
            arFallback: "الملفات المستوردة",
            language: language
        )
    }

    private var uploadsCountSubtitle: String {
        CollectionCategoryKind.tPlural(
            engine,
            "collection:uploadsScreen.recitationsCount",
            count: collectionStore.uploads.count,
            fallback: collectionStore.uploads.count == 1 ? "{{count}} recitation" : "{{count}} recitations",
            arFallback: collectionStore.uploads.count == 1 ? "تلاوة واحدة" : (collectionStore.uploads.count == 2 ? "تلاوتان" : "{{count}} تلاوات"),
            language: language
        )
    }

    private var headerOptionsModel: OptionsMenuModel {
        CollectionOptionsPayload(
            title: titleText,
            subtitle: uploadsCountSubtitle,
            options: [
                CollectionOptionItem(
                    id: "remove_all",
                    label: CollectionCategoryKind.t(
                        engine,
                        "collection:uploadsScreen.removeAll",
                        fallback: "Remove All Uploads",
                        arFallback: "إزالة كل الملفات المستوردة",
                        language: language
                    ),
                    systemImage: "trash",
                    isDestructive: true
                ) {
                    showRemoveAllConfirm = true
                },
            ]
        ).buildMenuModel()
    }

    private var isImporting: Bool {
        runningImports > 0
    }

    private var addButtonTitle: String {
        isImporting
            ? CollectionCategoryKind.t(
                engine,
                "collection:uploadsScreen.opening",
                fallback: "Opening...",
                arFallback: "جارٍ الفتح…",
                language: language
            )
            : CollectionCategoryKind.t(
                engine,
                "collection:uploadsScreen.addRecitation",
                fallback: "Add Recitation"
            )
    }

    @ViewBuilder
    private var uploadsContent: some View {
        if collectionStore.uploads.isEmpty {
            ZStack(alignment: .top) {
                emptyState
                if let importError {
                    bannerMessage(importError, isError: true)
                        .padding(.top, BayaanScale.ms(8))
                }
            }
        } else {
            uploadsList
        }
    }

    private var emptyState: some View {
        CollectionMaxWidthContainer {
            CollectionEmptyStateView(
                title: CollectionCategoryKind.t(
                    engine,
                    "collection:collectionScreen.empty.uploads",
                    fallback: "No uploads yet"
                ),
                subtitle: CollectionCategoryKind.t(
                    engine,
                    "collection:uploadsScreen.emptySubtitle",
                    fallback: "Upload recitations to see them here"
                ),
                actionTitle: addButtonTitle,
                actionSystemImage: "plus",
                isLoading: isImporting
            ) {
                showDocumentPicker = true
            } glyph: {
                BayaanIconView(.microphone, size: BayaanScale.ms(48), color: theme.textSecondary)
            }
            .accessibilityIdentifier("collection_uploads_empty")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }

    private var uploadsList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            CollectionMaxWidthContainer {
                VStack(spacing: 0) {
                    CollectionHeroHeader(
                        title: titleText,
                        subtitle: uploadsCountSubtitle,
                        optionsMenuModel: headerOptionsModel,
                        onPlayAll: { playUploadsQueue(collectionStore.uploads, startIndex: 0) },
                        onShuffle: { playUploadsQueue(collectionStore.uploads.shuffled(), startIndex: 0) }
                    ) {
                        BayaanIconView(.microphone, size: BayaanScale.ms(30), color: theme.text)
                    }

                    addButton
                    noticeBanners

                    LazyVStack(spacing: 0) {
                        ForEach(Array(collectionStore.uploads.enumerated()), id: \.element.id) { idx, upload in
                            uploadRow(upload, index: idx)
                        }
                    }
                }
                .padding(.bottom, listBottomPadding)
                .collectionScrollTitleContent(scrollTitle)
            }
        }
    }

    private var addButton: some View {
        CollectionActionBarButton(
            title: addButtonTitle,
            isLoading: isImporting,
            accessibilityId: "uploads_add_recitation_button"
        ) {
            showDocumentPicker = true
        }
        .padding(.vertical, BayaanScale.ms(8))
    }

    @ViewBuilder
    private var noticeBanners: some View {
        if let notice = importNotice {
            bannerMessage(notice, isError: false)
        }
        if let importError {
            bannerMessage(importError, isError: true)
        }
        if let largeFile = collectionStore.largeFileWarningFilename {
            let sizeLimit = collectionFormatStorageBytes(100 * 1024 * 1024, engine: engine, language: language)
            bannerMessage(
                language == .ar
                    ? "حجم «\(largeFile)» يتجاوز \(sizeLimit). تم استيراده محليًا في مساحة تخزين جهازك."
                    : "\"\(largeFile)\" exceeds 100 MB. It was imported locally into your device storage.",
                isError: false
            )
        }
    }

    private var observedContent: some View {
        // Not a Group: that would run onDisappear each time the list becomes empty or stops being empty.
        ZStack { uploadsContent }
            .onAppear {
                announceShareImport()
                collectionStore.runUploadOrphanCheckIfDue()
            }
            .onDisappear {
                importError = nil
                importNotice = nil
                collectionStore.largeFileWarningFilename = nil
            }
            .onChange(of: collectionStore.pendingShareExtensionAction) { _, _ in
                announceShareImport()
            }
            .task(id: importNotice) {
                guard importNotice != nil else { return }
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled {
                    importNotice = nil
                }
            }
    }

    public var body: some View {
        observedContent
        .background(theme.background.ignoresSafeArea())
        .collectionScrollTitleBar(titleText, hasContent: !collectionStore.uploads.isEmpty, state: scrollTitle)
        #if os(iOS)
        .sheet(isPresented: $showDocumentPicker) {
            BayaanAudioDocumentPicker(allowsMultipleSelection: true) { urls in
                showDocumentPicker = false
                handlePickedAudioURLs(urls)
            } onCancel: {
                showDocumentPicker = false
            }
        }
        #else
        .fileImporter(
            isPresented: $showDocumentPicker,
            allowedContentTypes: BayaanUploadMetadataOptions.importContentTypes,
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case let .success(urls):
                handlePickedAudioURLs(urls)
            case let .failure(error):
                importError = error.localizedDescription
            }
        }
        #endif
        .alert(
            CollectionCategoryKind.t(
                engine,
                "content:importAudio.fileImported",
                fallback: "File Imported",
                arFallback: "تم استيراد الملف",
                language: language
            ),
            isPresented: Binding(
                get: { singleImportedUpload != nil },
                set: { if !$0 { singleImportedUpload = nil } }
            )
        ) {
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "content:importAudio.editDetails",
                    fallback: "Edit Details",
                    arFallback: "تعديل التفاصيل",
                    language: language
                )
            ) {
                if let imported = singleImportedUpload {
                    singleImportedUpload = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        presentOrganizeUpload(imported)
                    }
                }
            }
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "common:actions.done",
                    fallback: "Done",
                    arFallback: "تم",
                    language: language
                ),
                role: .cancel
            ) {
                singleImportedUpload = nil
            }
        } message: {
            Text(singleImportedUpload?.originalFilename ?? "")
        }
        .sheet(
            item: Binding(
                get: { sheetCoordinator == nil ? editingUpload : nil },
                set: { if sheetCoordinator == nil { editingUpload = $0 } }
            )
        ) { upload in
            OrganizeRecitationSheetView(
                engine: engine,
                collectionStore: collectionStore,
                upload: upload,
                onSaved: {
                    editingUpload = nil
                },
                onDeleted: {
                    player.purgeDeletedUploads(
                        uploadIds: [upload.id],
                        filePaths: [collectionStore.localURL(for: upload).path]
                    )
                    editingUpload = nil
                }
            )
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .sheet(
            item: Binding(
                get: { sheetCoordinator == nil ? selectPlaylistTrack : nil },
                set: { if sheetCoordinator == nil { selectPlaylistTrack = $0 } }
            )
        ) { track in
            SelectPlaylistSheetView(engine: engine, collectionStore: collectionStore, track: track)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        .sheet(
            item: Binding(
                get: { sheetCoordinator == nil ? surahInfoTarget : nil },
                set: { if sheetCoordinator == nil { surahInfoTarget = $0 } }
            )
        ) { surah in
            CollectionSurahInfoSheetView(surah: surah, onOpenInMushaf: onOpenVerse)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        .alert(
            CollectionCategoryKind.t(engine, "collection:uploadsScreen.removeAllTitle", fallback: "Remove All Uploads"),
            isPresented: $showRemoveAllConfirm
        ) {
            Button(
                CollectionCategoryKind.t(engine, "common:actions.remove", fallback: "Remove"),
                role: .destructive
            ) {
                let ids = Set(collectionStore.uploads.map(\.id))
                let paths = Set(collectionStore.uploads.map { collectionStore.localURL(for: $0).path })
                _ = collectionStore.deleteAllUploadsCascade()
                player.purgeDeletedUploads(uploadIds: ids, filePaths: paths)
            }
            Button(CollectionCategoryKind.t(engine, "common:actions.cancel", fallback: "Cancel"), role: .cancel) {}
        } message: {
            Text(
                CollectionCategoryKind.t(
                    engine,
                    "collection:uploadsScreen.removeAllConfirm",
                    fallback: "All imported audio files will be permanently deleted from this device."
                )
            )
        }
        .alert(
            CollectionCategoryKind.t(
                engine,
                "sheets:uploads.deleteTitle",
                fallback: "Delete Recitation",
                arFallback: "حذف التلاوة",
                language: language
            ),
            isPresented: Binding(
                get: { deletingUpload != nil },
                set: { if !$0 { deletingUpload = nil } }
            )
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
                if let target = deletingUpload {
                    let path = collectionStore.localURL(for: target).path
                    _ = collectionStore.deleteUploadsCascade(ids: [target.id])
                    player.purgeDeletedUploads(uploadIds: [target.id], filePaths: [path])
                }
                deletingUpload = nil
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
            ) {
                deletingUpload = nil
            }
        } message: {
            Text(
                CollectionCategoryKind.tWith(
                    engine,
                    "sheets:uploads.deleteMessage",
                    params: [
                        TranslationParam(
                            key: "title",
                            value: deletingUpload.map {
                                collectionStore.displayTitle(for: $0, language: language)
                            } ?? ""
                        ),
                    ],
                    fallback: "Are you sure you want to delete \"{{title}}\"?",
                    arFallback: "هل أنت متأكد من حذف «{{title}}»؟",
                    language: language
                )
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_uploads_screen")
    }

    // MARK: - Upload Row (`uploads.tsx:881-959`)

    private func uploadRow(_ upload: UserAudioUpload, index: Int) -> some View {
        let catalogReciter = upload.reciterId.flatMap { try? engine.reciter(id: $0) }
        let title = collectionStore.displayTitle(for: upload, language: language)
        let reciterName = UploadRowText.reciterName(
            upload,
            catalogReciter: catalogReciter,
            store: collectionStore,
            language: language
        )
        let menu = uploadOptionsMenu(
            upload,
            index: index,
            title: title,
            reciterName: reciterName,
            catalogReciter: catalogReciter
        )
        return UploadRowView(
            uploadId: upload.id,
            title: ReciterUploadText.numberedTitle(upload, displayTitle: title, engine: engine),
            surahId: upload.surahId,
            tags: ReciterUploadText.tags(upload, engine: engine, language: language),
            subtitle: UploadRowText.subtitle(upload, reciterName: reciterName, engine: engine, language: language),
            rewayahLine: UploadRowText.rewayahLine(upload, engine: engine, language: language),
            catalogReciter: catalogReciter,
            engine: engine,
            player: player,
            menu: menu,
            onPlay: { playUploadsQueue(collectionStore.uploads, startIndex: index) },
            onPhoneOptions: sheetCoordinator != nil
                ? { sheetCoordinator?.present(.uploadOptions(model: menu)) }
                : nil
        )
    }

    private func uploadOptionsMenu(
        _ upload: UserAudioUpload,
        index: Int,
        title: String,
        reciterName: String?,
        catalogReciter: CatalogReciter?
    ) -> OptionsMenuModel {
        let hasReciter = catalogReciter != nil || !(upload.customReciterId ?? "").isEmpty
        let isLoved = upload.surahId.map {
            collectionStore.isLovedRecitation(
                surahNumber: $0,
                reciterId: upload.reciterId ?? upload.customReciterId,
                rewayatId: nil,
                userRecitationId: upload.id
            )
        } ?? false

        var options: [CollectionOptionItem] = [
            CollectionOptionItem(
                id: "play",
                label: CollectionCategoryKind.t(engine, "sheets:options.playNow", fallback: "Play Now"),
                systemImage: "play"
            ) {
                playUploadsQueue(collectionStore.uploads, startIndex: index)
            },
            CollectionOptionItem(
                id: "organize",
                label: CollectionCategoryKind.t(engine, "sheets:options.editDetails", fallback: "Edit Details"),
                systemImage: "slider.horizontal.3"
            ) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    presentOrganizeUpload(upload)
                }
            },
            CollectionOptionItem(
                id: "queue",
                label: CollectionCategoryKind.t(engine, "sheets:options.addToQueue", fallback: "Add to Queue"),
                systemImage: "text.badge.plus"
            ) {
                player.addToQueue([collectionStore.audioTrack(for: upload)], source: .main)
            },
        ]
        if let surahId = upload.surahId, hasReciter {
            let rid = upload.reciterId ?? upload.customReciterId ?? ""
            options.append(
                CollectionOptionItem(
                    id: "love",
                    label: isLoved
                        ? CollectionCategoryKind.t(engine, "sheets:options.removeFromLoved", fallback: "Remove from Loved")
                        : CollectionCategoryKind.t(engine, "sheets:options.addToLoved", fallback: "Add to Loved"),
                    systemImage: isLoved ? "heart.fill" : "heart"
                ) {
                    _ = collectionStore.toggleLovedRecitation(
                        surahNumber: surahId,
                        reciterId: rid.isEmpty ? nil : rid,
                        rewayatId: nil,
                        userRecitationId: upload.id
                    )
                }
            )
            options.append(
                CollectionOptionItem(
                    id: "collection",
                    label: CollectionCategoryKind.t(engine, "sheets:options.addToCollection", fallback: "Add to Collection"),
                    systemImage: "plus.circle"
                ) {
                    presentSelectPlaylist(
                        PlaylistTrackItem(
                            surahId: surahId,
                            surahName: title,
                            reciterId: rid,
                            reciterName: reciterName
                                ?? collectionStore.localizedReciterName(for: upload, language: language),
                            rewayahId: "",
                            audioUrl: collectionStore.localURL(for: upload).absoluteString,
                            userRecitationId: upload.id
                        )
                    )
                }
            )
        }
        if let rec = catalogReciter, let onOpenReciter {
            options.append(
                CollectionOptionItem(
                    id: "reciter",
                    label: CollectionCategoryKind.t(engine, "sheets:options.goToReciter", fallback: "Go to Reciter"),
                    systemImage: "person"
                ) {
                    onOpenReciter(rec)
                }
            )
        }
        if let surahId = upload.surahId {
            options.append(
                CollectionOptionItem(
                    id: "surah_info",
                    label: CollectionCategoryKind.t(engine, "sheets:options.learnAboutSurah", fallback: "Learn About Surah"),
                    systemImage: "info.circle"
                ) {
                    if let meta = try? engine.surah(number: surahId) {
                        presentSurahInfo(meta)
                    }
                }
            )
        }
        options.append(
            CollectionOptionItem(
                id: "delete",
                label: CollectionCategoryKind.t(engine, "common:actions.delete", fallback: "Delete"),
                systemImage: "trash",
                isDestructive: true
            ) {
                deletingUpload = upload
            }
        )

        return CollectionOptionsPayload(
            title: title,
            subtitle: UploadRowText.optionsSubtitle(
                upload,
                reciterName: reciterName,
                engine: engine,
                language: language
            ),
            options: options
        ).buildMenuModel()
    }

    private func bannerMessage(_ text: String, isError: Bool) -> some View {
        HStack(spacing: BayaanScale.ms(8)) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .foregroundStyle(isError ? theme.error : theme.textSecondary)
            Text(text)
                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                .foregroundStyle(isError ? theme.error : theme.textSecondary)
            Spacer()
        }
        .padding(.horizontal, BayaanScale.ms(14))
        .padding(.vertical, BayaanScale.ms(10))
        .background(
            (isError ? theme.error : theme.text).opacity(0.06),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
        )
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.bottom, BayaanScale.ms(8))
    }

    // MARK: - Import & ShareExtension Handling

    private func handlePickedAudioURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        importError = nil
        importNotice = nil
        runningImports += 1
        Task { @MainActor in
            let result = await collectionStore.importAudioFilesAsync(from: urls)
            runningImports -= 1
            importError = result.lastError?.localizedDescription
            if result.imported.count == 1 {
                singleImportedUpload = result.imported[0]
            } else if result.imported.count > 1 {
                importNotice = importedNotice(count: result.imported.count)
            }
        }
    }

    /// The root view picks up shares; this covers one that came in before this screen opened.
    private func announceShareImport() {
        guard let count = collectionStore.takeShareImportCount() else { return }
        importNotice = importedNotice(count: count)
    }

    private func importedNotice(count: Int) -> String {
        if count == 1 {
            return CollectionCategoryKind.t(
                engine,
                "common:app.fileImported",
                fallback: "File imported",
                arFallback: "تم استيراد الملف",
                language: language
            )
        }
        return CollectionCategoryKind.tPlural(
            engine,
            "common:app.filesImported",
            count: count,
            fallback: "{{count}} files imported",
            arFallback: "تم استيراد {{count}} ملفات",
            language: language
        )
    }

    private func presentOrganizeUpload(_ upload: UserAudioUpload) {
        if let sheetCoordinator {
            sheetCoordinator.present(
                .organizeRecitation(
                    upload: upload,
                    onSaved: {
                        collectionStore.refreshFromEngine()
                    },
                    onDeleted: {
                        player.purgeDeletedUploads(
                            uploadIds: [upload.id],
                            filePaths: [collectionStore.localURL(for: upload).path]
                        )
                        collectionStore.refreshFromEngine()
                    }
                ),
                replaceActive: true
            )
        } else {
            editingUpload = upload
        }
    }

    private func presentSelectPlaylist(_ track: PlaylistTrackItem) {
        if let sheetCoordinator {
            sheetCoordinator.present(.selectPlaylist(track: track), replaceActive: true)
        } else {
            selectPlaylistTrack = track
        }
    }

    private func presentSurahInfo(_ surah: SurahMeta) {
        if let sheetCoordinator {
            sheetCoordinator.present(
                .surahOptions(
                    model: OptionsMenuModel(title: surah.name, entries: [], onSelect: { _ in }),
                    surahInfo: surah,
                    showInfoInitially: true
                ),
                replaceActive: true
            )
        } else {
            surahInfoTarget = surah
        }
    }

    private func playUploadsQueue(_ list: [UserAudioUpload], startIndex: Int) {
        let tracks = list.map { collectionStore.audioTrack(for: $0) }
        guard !tracks.isEmpty else { return }
        let clamped = max(0, min(startIndex, tracks.count - 1))
        player.loadQueue(
            source: .main,
            tracks: tracks,
            startIndex: UInt32(clamped),
            autoPlay: true,
            allowAutoResume: false
        )
    }
}
