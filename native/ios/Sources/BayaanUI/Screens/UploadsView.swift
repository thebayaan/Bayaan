import BayaanCoreModels
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

// MARK: - Canonical Recitation Metadata Options (`constants/recitationOptions.ts` + `data/rewayat.ts`)

enum BayaanUploadMetadataOptions {
    static let defaultRewayah = "Hafs A'n Assem"
    static let defaultStyle = "murattal"

    /// The same types as `importAudio.ts`. `.audio` would also offer files that cannot play, such as MIDI.
    static let importContentTypes: [UTType] = {
        var types: [UTType] = [.mp3, .mpeg4Audio, .wav]
        for fileExtension in ["m4a", "aac"] {
            if let type = UTType(filenameExtension: fileExtension, conformingTo: .audio) {
                types.append(type)
            }
        }
        return types
    }()

    static let rewayat21: [(raw: String, slug: String)] = [
        ("Hafs A'n Assem", "hafs-an-assem"),
        ("Warsh A'n Nafi'", "warsh-an-nafi"),
        ("Qalon A'n Nafi'", "qalon-an-nafi"),
        ("Albizi A'n Ibn Katheer", "albizi-an-ibn-katheer"),
        ("Qunbol A'n Ibn Katheer", "qunbol-an-ibn-katheer"),
        ("Aldori A'n Abi Amr", "aldori-an-abi-amr"),
        ("Assosi A'n Abi Amr", "assosi-an-abi-amr"),
        ("Ibn Thakwan A'n Ibn Amer", "ibn-thakwan-an-ibn-amer"),
        ("Hesham A'n Ibn Amer", "hesham-an-ibn-amer"),
        ("Shu'bah A'n Assem", "shubah-an-assem"),
        ("Khalaf A'n Hamzah", "khalaf-an-hamzah"),
        ("Khallad A'n Hamzah", "khallad-an-hamzah"),
        ("AlDorai A'n Al-Kisa'ai", "aldorai-an-alkisaai"),
        ("Abu Al-Harith A'n Al-Kisa'i", "abu-al-harith-an-alkisai"),
        ("Ibn Jammaz A'n Abi Ja'far", "ibn-jammaz-an-abi-jafar"),
        ("Ibn Wardan A'n Abi Ja'far", "ibn-wardan-an-abi-jafar"),
        ("Rowis and Rawh A'n Yakoob Al Hadrami", "rowis-rawh-an-yakoob"),
        ("Rawh A'n Ya'qub", "rawh-an-yaqub"),
        ("Ruwais A'n Ya'qub", "ruwais-an-yaqub"),
        ("Idris A'n Khalaf Al-Bazzar", "idris-an-khalaf"),
        ("Ishaq A'n Khalaf Al-Bazzar", "ishaq-an-khalaf"),
    ]

    static let styles4: [(id: String, fallback: String)] = [
        ("murattal", "Murattal"),
        ("mojawwad", "Mojawwad"),
        ("molim", "Molim"),
        ("hadr", "Hadr"),
    ]

    static func localizedRewayah(_ raw: String, engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
        M5Formatting.localizedRewayahName(
            slug: raw,
            fallback: raw,
            engine: engine,
            language: language
        )
    }

    static func localizedCategory(
        _ category: UserUploadCategoryKind,
        forOrganize: Bool = false,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        switch category {
        case .dua:
            if forOrganize {
                return CollectionCategoryKind.t(engine, "sheets:organize.categoryDua", fallback: "Du'a", arFallback: "دعاء", language: language)
            }
            return CollectionCategoryKind.t(engine, "collection:uploadsScreen.category.dua", fallback: "Dua", arFallback: "دعاء", language: language)
        case .lecture:
            return CollectionCategoryKind.t(engine, "sheets:uploads.categories.lecture", fallback: "Lecture", arFallback: "محاضرة", language: language)
        case .tafsir:
            return CollectionCategoryKind.t(engine, "sheets:uploads.categories.tafsir", fallback: "Tafsir", arFallback: "تفسير", language: language)
        case .other:
            return CollectionCategoryKind.t(engine, "sheets:uploads.categories.other", fallback: "Other", arFallback: "أخرى", language: language)
        }
    }
}

// MARK: - Native `UIDocumentPickerViewController` Wrapper (iOS Audio Import)

#if os(iOS)
public struct BayaanAudioDocumentPicker: UIViewControllerRepresentable {
    public let allowsMultipleSelection: Bool
    public let onPickURLs: ([URL]) -> Void
    public let onCancel: () -> Void

    public init(
        allowsMultipleSelection: Bool = true,
        onPickURLs: @escaping ([URL]) -> Void,
        onCancel: @escaping () -> Void = {}
    ) {
        self.allowsMultipleSelection = allowsMultipleSelection
        self.onPickURLs = onPickURLs
        self.onCancel = onCancel
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(onPickURLs: onPickURLs, onCancel: onCancel)
    }

    public func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: BayaanUploadMetadataOptions.importContentTypes,
            asCopy: true
        )
        picker.allowsMultipleSelection = allowsMultipleSelection
        picker.delegate = context.coordinator
        return picker
    }

    public func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    @MainActor
    public final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPickURLs: ([URL]) -> Void
        let onCancel: () -> Void

        init(onPickURLs: @escaping ([URL]) -> Void, onCancel: @escaping () -> Void) {
            self.onPickURLs = onPickURLs
            self.onCancel = onCancel
        }

        public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPickURLs(urls)
        }

        public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}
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

// MARK: - Organize Recitation Sheet (`components/sheets/OrganizeRecitationSheet.tsx` 1:1)

public struct OrganizeRecitationSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let engine: any BayaanEngineProtocol
    @Bindable public var collectionStore: UserCollectionStore
    public let upload: UserAudioUpload
    public let onSaved: () -> Void
    public let onDeleted: () -> Void

    /// Also the scroll id of the field's section.
    private enum SearchField: String {
        case surah
        case reciter
    }

    private let initialDraft: OrganizeUploadDraft
    @State private var draft: OrganizeUploadDraft
    @State private var surahQuery: String = ""
    @State private var reciterQuery: String = ""
    @State private var showMoreOptions: Bool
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

    private var selectedSurahMeta: SurahMeta? {
        draft.surahId.flatMap { try? engine.surah(number: $0) }
    }

    private var filteredSurahs: [SurahMeta] {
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

    private var filteredReciters: [CatalogReciter] {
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

    private var filteredCustomReciters: [CustomReciterRecord] {
        Array(OrganizeSearch.customReciters(collectionStore.customReciters, matching: reciterQuery).prefix(3))
    }

    private var selectedReciterDisplay: String? {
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

    public var body: some View {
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

    /// Nothing until a type is chosen; More Options only once a reciter is chosen.
    @ViewBuilder
    private var typeSpecificFields: some View {
        if let uploadType = draft.uploadType {
            if uploadType == .surah {
                surahModeFields
            } else {
                otherModeFields
            }
            reciterPickerSection
            if selectedReciterDisplay != nil {
                moreOptionsSection
            }
        }
    }

    // MARK: - Surah Mode Fields

    @ViewBuilder
    private var surahModeFields: some View {
        sectionLabel(
            CollectionCategoryKind.t(
                engine,
                "sheets:organize.surah",
                fallback: "Surah",
                arFallback: "سورة",
                language: language
            )
        )
        .id(SearchField.surah)
        if let surah = selectedSurahMeta {
            HStack(spacing: BayaanScale.ms(10)) {
                Text(BayaanSurahCalligraphy.glyph(for: surah.id))
                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(20)))
                    .foregroundStyle(theme.text)
                Text(OrganizeSearch.surahLabel(surah, engine: engine, language: language))
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                Spacer()
                Button {
                    draft.selectSurah(nil)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(10))
            .background(theme.text.opacity(0.08), in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))
            .padding(.bottom, BayaanScale.ms(20))

            // Optional Verse Range (clamped 1..versesCount)
            sectionLabel(
                CollectionCategoryKind.t(
                    engine,
                    "sheets:organize.verseRangeOptional",
                    fallback: "Verse range (optional)",
                    arFallback: "نطاق الآيات (اختياري)",
                    language: language
                )
            )
            HStack(spacing: BayaanScale.ms(12)) {
                verseField(
                    CollectionCategoryKind.t(engine, "sheets:repeat.from", fallback: "From", arFallback: "من", language: language),
                    text: $draft.startVerseText,
                    versesCount: surah.versesCount
                )

                Text(
                    CollectionCategoryKind.t(engine, "sheets:repeat.to", fallback: "To", arFallback: "إلى", language: language)
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                    .foregroundStyle(theme.textSecondary)

                verseField(
                    engine.formatNumber(Int64(surah.versesCount)),
                    text: $draft.endVerseText,
                    versesCount: surah.versesCount
                )

                Text(
                    CollectionCategoryKind.tPlural(
                        engine,
                        "sheets:organize.ofVerses",
                        count: Int(surah.versesCount),
                        fallback: "of {{count}} verses",
                        arFallback: "من {{count}} آيات",
                        language: language
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary)
            }
            .padding(.bottom, BayaanScale.ms(24))
        } else {
            searchInputBox(
                placeholder: CollectionCategoryKind.t(
                    engine,
                    "sheets:organize.searchSurahs",
                    fallback: "Search surahs...",
                    arFallback: "ابحث عن سورة...",
                    language: language
                ),
                text: $surahQuery,
                field: .surah
            )
                .accessibilityIdentifier("organize_surah_search_field")
            if !filteredSurahs.isEmpty {
                VStack(spacing: 0) {
                    ForEach(filteredSurahs) { surah in
                        Button {
                            draft.selectSurah(surah.id)
                            surahQuery = ""
                        } label: {
                            HStack(spacing: BayaanScale.ms(10)) {
                                Text(BayaanSurahCalligraphy.glyph(for: surah.id))
                                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(20)))
                                    .foregroundStyle(theme.text)
                                resultText(
                                    OrganizeSearch.surahLabel(surah, engine: engine, language: language),
                                    detail: M5Formatting.surahMeaning(surah, language: language)
                                )
                                Spacer()
                            }
                            .padding(.horizontal, BayaanScale.ms(14))
                            .padding(.vertical, BayaanScale.ms(10))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(theme.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                .padding(.top, BayaanScale.ms(6))
            }
            Spacer().frame(height: BayaanScale.ms(20))
        }

        // Recording Type (`studio` / `salah`)
        sectionLabel(
            CollectionCategoryKind.t(
                engine,
                "sheets:organize.recording",
                fallback: "Recording",
                arFallback: "التسجيل",
                language: language
            )
        )
        HStack(spacing: BayaanScale.ms(8)) {
            pillChip(
                CollectionCategoryKind.t(
                    engine,
                    "sheets:uploads.studio",
                    fallback: "Studio",
                    arFallback: "استوديو",
                    language: language
                ),
                systemImage: "mic",
                isSelected: draft.recordingType == .studio
            ) {
                draft.recordingType = draft.recordingType == .studio ? nil : .studio
            }
            pillChip(
                CollectionCategoryKind.t(
                    engine,
                    "sheets:uploads.salah",
                    fallback: "Salah",
                    arFallback: "صلاة",
                    language: language
                ),
                systemImage: "moon",
                isSelected: draft.recordingType == .salah
            ) {
                draft.recordingType = draft.recordingType == .salah ? nil : .salah
            }
        }
        .padding(.bottom, BayaanScale.ms(24))
    }

    // MARK: - Other Mode Fields

    @ViewBuilder
    private var otherModeFields: some View {
        sectionLabel(
            CollectionCategoryKind.t(
                engine,
                "sheets:organize.title",
                fallback: "Title",
                arFallback: "العنوان",
                language: language
            )
        )
        TextField(
            CollectionCategoryKind.t(
                engine,
                "sheets:organize.titlePlaceholder",
                fallback: "e.g., Morning Adhkar",
                arFallback: "مثال: أذكار الصباح",
                language: language
            ),
            text: $draft.title
        )
            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
            .foregroundStyle(theme.text)
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(12))
            .background(theme.text.opacity(0.06), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
            .onChange(of: draft.title) { _, val in
                let limited = OrganizeUploadDraft.limitedTitle(val)
                if limited != val { draft.title = limited }
            }
            .padding(.bottom, BayaanScale.ms(20))
            .accessibilityIdentifier("organize_title_field")

        sectionLabel(
            CollectionCategoryKind.t(
                engine,
                "sheets:organize.category",
                fallback: "Category",
                arFallback: "الفئة",
                language: language
            )
        )
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: BayaanScale.ms(8)) {
                ForEach(UserUploadCategoryKind.allCases, id: \.self) { cat in
                    pillChip(
                        BayaanUploadMetadataOptions.localizedCategory(
                            cat,
                            forOrganize: true,
                            engine: engine,
                            language: language
                        ),
                        isSelected: draft.category == cat
                    ) {
                        draft.toggleCategory(cat)
                    }
                }
            }
        }
        .padding(.bottom, BayaanScale.ms(24))
    }

    // MARK: - Reciter Picker Section

    @ViewBuilder
    private var reciterPickerSection: some View {
        sectionLabel(
            CollectionCategoryKind.t(
                engine,
                "sheets:mushafPlayer.reciter",
                fallback: "Reciter",
                arFallback: "القارئ",
                language: language
            )
        )
        .id(SearchField.reciter)
        if let recName = selectedReciterDisplay {
            HStack(spacing: BayaanScale.ms(10)) {
                CollectionProfileIconView(size: BayaanScale.ms(18), color: theme.text, filled: true)
                Text(recName)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                Spacer()
                Button {
                    draft.clearReciter()
                    showMoreOptions = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(10))
            .background(theme.text.opacity(0.08), in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))
            .padding(.bottom, BayaanScale.ms(24))
        } else {
            searchInputBox(
                placeholder: CollectionCategoryKind.t(
                    engine,
                    "sheets:organize.searchReciters",
                    fallback: "Search reciters...",
                    arFallback: "ابحث عن قارئ...",
                    language: language
                ),
                text: $reciterQuery,
                field: .reciter
            )
                .accessibilityIdentifier("organize_reciter_search_field")
            let trimmed = reciterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                VStack(spacing: 0) {
                    // Inline Create Custom Reciter option (`OrganizeRecitationSheet.tsx`)
                    if !collectionStore.customReciters.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                        Button {
                            draft.selectNewReciter(name: trimmed)
                            showMoreOptions = false
                            reciterQuery = ""
                        } label: {
                            HStack(spacing: BayaanScale.ms(8)) {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(theme.readableAccent())
                                Text(
                                    CollectionCategoryKind.tWith(
                                        engine,
                                        "sheets:organize.createReciter",
                                        params: [TranslationParam(key: "name", value: trimmed)],
                                        fallback: "Create \"{{name}}\"",
                                        arFallback: "إنشاء «{{name}}»",
                                        language: language
                                    )
                                )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                    .foregroundStyle(theme.readableAccent())
                                Spacer()
                            }
                            .padding(.horizontal, BayaanScale.ms(14))
                            .padding(.vertical, BayaanScale.ms(10))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(filteredReciters) { rec in
                        Button {
                            draft.selectReciter(id: rec.id)
                            reciterQuery = ""
                        } label: {
                            HStack(spacing: BayaanScale.ms(10)) {
                                ReciterAvatarView(name: rec.name, imageUrl: rec.imageUrl, size: 30)
                                Text(language == .ar ? (rec.nameArabic ?? rec.name) : rec.name)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                                    .foregroundStyle(theme.text)
                                Spacer()
                            }
                            .padding(.horizontal, BayaanScale.ms(14))
                            .padding(.vertical, BayaanScale.ms(10))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(filteredCustomReciters) { custom in
                        Button {
                            draft.selectCustomReciter(id: custom.id)
                            showMoreOptions = false
                            reciterQuery = ""
                        } label: {
                            HStack(spacing: BayaanScale.ms(10)) {
                                CollectionProfileIconView(size: BayaanScale.ms(18), color: theme.textSecondary, filled: true)
                                resultText(
                                    custom.name,
                                    detail: CollectionCategoryKind.t(
                                        engine,
                                        "sheets:organize.customReciter",
                                        fallback: "Custom reciter",
                                        arFallback: "قارئ مخصّص",
                                        language: language
                                    )
                                )
                                Spacer()
                            }
                            .padding(.horizontal, BayaanScale.ms(14))
                            .padding(.vertical, BayaanScale.ms(10))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(theme.text.opacity(0.04), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                .padding(.top, BayaanScale.ms(6))
            }
            Spacer().frame(height: BayaanScale.ms(20))
        }
    }

    // MARK: - Collapsible More Options (21 Rewayat + 4 Styles)

    @ViewBuilder
    private var moreOptionsSection: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                showMoreOptions.toggle()
            }
        } label: {
            HStack {
                Text(
                    CollectionCategoryKind.t(
                        engine,
                        "sheets:organize.moreOptions",
                        fallback: "More Options",
                        arFallback: "خيارات إضافية",
                        language: language
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                Spacer()
                Image(systemName: showMoreOptions ? "chevron.up" : "chevron.down")
                    .font(.system(size: BayaanScale.ms(13), weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
            }
            .padding(.vertical, BayaanScale.ms(10))
        }
        .buttonStyle(.plain)

        if showMoreOptions {
            VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                sectionLabel(
                    CollectionCategoryKind.t(
                        engine,
                        "sheets:organize.rewayah",
                        fallback: "Rewayah",
                        arFallback: "الرواية",
                        language: language
                    )
                )
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: BayaanScale.ms(8)) {
                        ForEach(BayaanUploadMetadataOptions.rewayat21, id: \.raw) { rew in
                            pillChip(
                                collectionRewayahEntryDisplayName(
                                    slug: rew.slug,
                                    rawFallback: rew.raw,
                                    engine: engine,
                                    language: language
                                ),
                                isSelected: draft.rewayah == rew.raw
                            ) {
                                draft.rewayah = rew.raw
                            }
                        }
                    }
                }

                sectionLabel(
                    CollectionCategoryKind.t(
                        engine,
                        "sheets:organize.style",
                        fallback: "Style",
                        arFallback: "الأسلوب",
                        language: language
                    )
                )
                HStack(spacing: BayaanScale.ms(8)) {
                    ForEach(BayaanUploadMetadataOptions.styles4, id: \.id) { style in
                        pillChip(
                            collectionRecitationStyleDisplayName(
                                style.id,
                                engine: engine,
                                language: language
                            ),
                            isSelected: draft.style == style.id
                        ) {
                            draft.style = style.id
                        }
                    }
                }
            }
            .padding(.bottom, BayaanScale.ms(16))
        }
    }

    // MARK: - Shared Helpers

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .bayaanTextStyle(size: BayaanScale.ms(13), weight: .semibold, language: language, tracking: 0.5)
            .foregroundStyle(theme.textSecondary)
            .padding(.bottom, BayaanScale.ms(10))
    }

    private func verseField(_ placeholder: String, text: Binding<String>, versesCount: UInt16) -> some View {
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

    private func resultText(_ title: String, detail: String?) -> some View {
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

    private func searchInputBox(placeholder: String, text: Binding<String>, field: SearchField) -> some View {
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

    private func pillChip(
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
