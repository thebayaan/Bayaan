import BayaanCoreModels
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

// MARK: - Canonical Recitation Metadata Options (`constants/recitationOptions.ts` + `data/rewayat.ts`)

private enum BayaanUploadMetadataOptions {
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
        let contentTypes: [UTType] = [.mp3, .mpeg4Audio, .wav, .audio]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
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
/// - App Group (`group.com.bayaan.app`, `bayaanShareKey`) ShareExtension pending handoff pickup
/// - Full `OrganizeRecitationSheet` backed 100% by Rust `organizeUserUpload` & `deleteUserUploadsCascade`
public struct UploadsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.scenePhase) private var scenePhase

    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    public let onOpenReciter: ((CatalogReciter) -> Void)?
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var showDocumentPicker: Bool = false
    @State private var importError: String?
    @State private var importNotice: String?
    @State private var singleImportedUpload: UserAudioUpload?
    @State private var editingUpload: UserAudioUpload?
    @State private var deletingUpload: UserAudioUpload?
    @State private var showRemoveAllConfirm: Bool = false
    @State private var selectPlaylistTrack: PlaylistTrackItem?
    @State private var surahInfoTarget: SurahMeta?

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

    public var body: some View {
        Group {
            if collectionStore.uploads.isEmpty {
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
                        actionTitle: CollectionCategoryKind.t(
                            engine,
                            "collection:uploadsScreen.addRecitation",
                            fallback: "Add Recitation"
                        ),
                        actionSystemImage: "plus"
                    ) {
                        showDocumentPicker = true
                    } glyph: {
                        BayaanIconView(.microphone, size: BayaanScale.ms(48), color: theme.textSecondary)
                    }
                    .accessibilityIdentifier("collection_uploads_empty")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
            } else {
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

                            CollectionActionBarButton(
                                title: CollectionCategoryKind.t(
                                    engine,
                                    "collection:uploadsScreen.addRecitation",
                                    fallback: "Add Recitation"
                                ),
                                accessibilityId: "uploads_add_recitation_button"
                            ) {
                                showDocumentPicker = true
                            }
                            .padding(.vertical, BayaanScale.ms(8))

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

                            LazyVStack(spacing: 0) {
                                ForEach(Array(collectionStore.uploads.enumerated()), id: \.element.id) { idx, upload in
                                    uploadRow(upload, index: idx)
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
            allowedContentTypes: [.audio],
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
        .onAppear {
            handlePendingShareExtensionHandoffs()
            collectionStore.runUploadOrphanCheckIfDue()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                handlePendingShareExtensionHandoffs()
            }
        }
        .alert(
            CollectionCategoryKind.t(
                engine,
                "common:app.fileImported",
                fallback: "File imported",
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
                    "sheets:options.editDetails",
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
            Text(
                language == .ar
                    ? "تم حفظ «\(singleImportedUpload?.title ?? "")» في ملفاتك المستوردة."
                    : "\"\(singleImportedUpload?.title ?? "")\" has been saved to your uploads."
            )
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
        .confirmationDialog(
            CollectionCategoryKind.t(engine, "collection:uploadsScreen.removeAllTitle", fallback: "Remove All Uploads"),
            isPresented: $showRemoveAllConfirm,
            titleVisibility: .visible
        ) {
            Button(
                CollectionCategoryKind.t(engine, "collection:uploadsScreen.removeAll", fallback: "Remove All Uploads"),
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
        .confirmationDialog(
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
            ),
            titleVisibility: .visible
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
                    params: [TranslationParam(key: "title", value: deletingUpload?.title ?? "")],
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
        let hasReciter = catalogReciter != nil || !(upload.customReciterId ?? "").isEmpty
        let surahMeta = upload.surahId.flatMap { try? engine.surah(number: $0) }
        let displayTitle: String = {
            if let s = surahMeta {
                let sName = language == .ar ? s.nameArabic : s.name
                return "\(s.id). \(sName)"
            }
            return upload.title
        }()
        let isCurrent = player.currentTrackSummary?.id == "upload-\(upload.id)"
        let isLoved = upload.surahId.map {
            collectionStore.isLovedRecitation(
                surahNumber: $0,
                reciterId: upload.reciterId ?? upload.customReciterId,
                rewayatId: nil,
                userRecitationId: upload.id
            )
        } ?? false

        let tagLabel: String? = {
            if let recType = upload.recordingType {
                return recType == .salah
                    ? CollectionCategoryKind.t(
                        engine,
                        "collection:uploadsScreen.recordingType.salah",
                        fallback: "Salah",
                        arFallback: "صلاة",
                        language: language
                    )
                    : CollectionCategoryKind.t(
                        engine,
                        "collection:uploadsScreen.recordingType.studio",
                        fallback: "Studio",
                        arFallback: "استوديو",
                        language: language
                    )
            }
            if let cat = upload.category {
                return BayaanUploadMetadataOptions.localizedCategory(cat, engine: engine, language: language)
            }
            return nil
        }()

        let displayReciterName: String = {
            if let rec = catalogReciter {
                return M5Formatting.reciterDisplayName(rec, engine: engine, language: language)
            }
            return collectionStore.localizedReciterName(for: upload, language: language)
        }()

        let secondaryLine: String = {
            var parts: [String] = [displayReciterName]
            if let start = upload.startAyah, let end = upload.endAyah, end >= start {
                parts.append(
                    CollectionCategoryKind.tWith(
                        engine,
                        "sheets:uploads.versesRange",
                        params: [
                            TranslationParam(key: "from", value: "\(start)"),
                            TranslationParam(key: "to", value: "\(end)"),
                        ],
                        fallback: "Verses {{from}}-{{to}}",
                        arFallback: "الآيات {{from}}-{{to}}",
                        language: language
                    )
                )
            } else if let start = upload.startAyah {
                parts.append(
                    CollectionCategoryKind.tWith(
                        engine,
                        "sheets:uploads.verse",
                        params: [TranslationParam(key: "verse", value: "\(start)")],
                        fallback: "Verse {{verse}}",
                        arFallback: "الآية {{verse}}",
                        language: language
                    )
                )
            }
            if let dur = collectionFormatDurationMs(upload.durationMs, language: language, engine: engine) {
                parts.append(dur)
            } else if upload.fileSizeBytes > 0 {
                parts.append(collectionFormatStorageBytes(upload.fileSizeBytes, engine: engine, language: language))
            }
            return parts.joined(separator: " · ")
        }()

        let tertiaryLine: String? = {
            var parts: [String] = []
            if !upload.rewayahId.isEmpty && upload.rewayahId.lowercased() != "hafs" {
                parts.append(BayaanUploadMetadataOptions.localizedRewayah(upload.rewayahId, engine: engine, language: language))
            }
            if let style = upload.style, !style.isEmpty {
                parts.append(collectionRecitationStyleDisplayName(style, engine: engine, language: language))
            }
            return parts.isEmpty ? nil : parts.joined(separator: " • ")
        }()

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
                            surahName: displayTitle,
                            reciterId: rid,
                            reciterName: displayReciterName,
                            rewayahId: "",
                            audioUrl: collectionStore.localURL(for: upload).absoluteString,
                            userRecitationId: upload.id
                        )
                    )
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

        let menu = CollectionOptionsPayload(
            title: displayTitle,
            subtitle: displayReciterName,
            options: options
        ).buildMenuModel()

        return HStack(spacing: 0) {
            Button {
                playUploadsQueue(collectionStore.uploads, startIndex: index)
            } label: {
                HStack(spacing: BayaanScale.ms(10)) {
                    if let rec = catalogReciter {
                        CollectionReciterImageView(
                            reciterId: rec.id,
                            slug: rec.slug,
                            name: rec.name,
                            imageUrl: rec.imageUrl,
                            size: BayaanScale.ms(44),
                            cornerRadius: BayaanScale.ms(10),
                            placeholderIconSize: BayaanScale.ms(18)
                        )
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                                .fill(theme.text.opacity(0.06))
                                .frame(width: BayaanScale.ms(44), height: BayaanScale.ms(44))
                            Image(systemName: "music.note")
                                .font(.system(size: BayaanScale.ms(18), weight: .medium))
                                .foregroundStyle(theme.textSecondary)
                        }
                    }

                    VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                        HStack(spacing: BayaanScale.ms(6)) {
                            Text(displayTitle)
                                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .bold, language: language))
                                .foregroundStyle(isCurrent ? theme.readableAccent() : theme.text)
                                .lineLimit(1)

                            if let tagLabel {
                                Text(tagLabel)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(9), weight: .semibold, language: language))
                                    .foregroundStyle(theme.textSecondary)
                                    .padding(.horizontal, BayaanScale.ms(6))
                                    .padding(.vertical, BayaanScale.ms(1.5))
                                    .background(
                                        theme.text.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(4), style: .continuous)
                                    )
                            }
                        }

                        Text(secondaryLine)
                            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)

                        if let tertiaryLine {
                            Text(tertiaryLine)
                                .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .regular, language: language))
                                .foregroundStyle(theme.textSecondary.opacity(0.85))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)
                }
                .padding(.vertical, BayaanScale.ms(8))
                .padding(.leading, BayaanScale.ms(18))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            OptionsMenuView(
                model: menu,
                trigger: .tap,
                accessibilityLabel: CollectionCategoryKind.t(
                    engine,
                    "home:surahItem.moreOptions",
                    fallback: "More options",
                    arFallback: "خيارات إضافية",
                    language: language
                ),
                accessibilityIdentifier: "upload_row_options_\(upload.id)",
                onPhoneFallback: sheetCoordinator != nil
                    ? { sheetCoordinator?.present(.uploadOptions(model: menu)) }
                    : nil
            ) {
                Image(systemName: isCurrent ? "waveform" : "ellipsis")
                    .font(.system(size: BayaanScale.ms(16), weight: .medium))
                    .foregroundStyle(isCurrent ? theme.readableAccent() : theme.text)
                    .frame(width: BayaanScale.ms(52), height: BayaanScale.ms(50))
                    .contentShape(Rectangle())
            }
            .padding(.trailing, BayaanScale.ms(8))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_upload_row_\(upload.id)")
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
        var imported: [UserAudioUpload] = []
        for url in urls {
            do {
                let item = try collectionStore.importAudioFile(from: url)
                imported.append(item)
            } catch {
                importError = error.localizedDescription
            }
        }
        if imported.count == 1 {
            singleImportedUpload = imported[0]
        } else if imported.count > 1 {
            importNotice = CollectionCategoryKind.tPlural(
                engine,
                "common:app.filesImported",
                count: imported.count,
                fallback: "{{count}} files imported",
                arFallback: "تم استيراد {{count}} ملفات",
                language: language
            )
        }
    }

    private func handlePendingShareExtensionHandoffs() {
        let action = collectionStore.pickupPendingShareExtensionImports()
        switch action {
        case let .openOrganizeSheet(uploadId):
            if let match = collectionStore.uploads.first(where: { $0.id == uploadId }) {
                presentOrganizeUpload(match)
            }
            collectionStore.pendingShareExtensionAction = .none
        case let .navigateToUploadsList(importedCount):
            importNotice = CollectionCategoryKind.tPlural(
                engine,
                "common:app.filesImported",
                count: Int(importedCount),
                fallback: "{{count}} files imported",
                arFallback: "تم استيراد {{count}} ملفات",
                language: language
            )
            collectionStore.pendingShareExtensionAction = .none
        case .none:
            break
        }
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
        player.loadQueue(source: .main, tracks: tracks, startIndex: UInt32(clamped), autoPlay: true)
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

    @State private var uploadType: UserUploadTypeKind
    @State private var titleText: String
    @State private var selectedCategory: UserUploadCategoryKind
    @State private var selectedSurahId: UInt16?
    @State private var surahQuery: String = ""
    @State private var startVerseText: String
    @State private var endVerseText: String
    @State private var recordingType: UploadRecordingTypeKind?
    @State private var reciterQuery: String = ""
    @State private var selectedReciterId: String?
    @State private var selectedCustomReciterId: String?
    @State private var pendingCustomReciterName: String?
    @State private var isPersonal: Bool
    @State private var showMoreOptions: Bool = false
    @State private var selectedRewayah: String
    @State private var selectedStyle: String
    @State private var showDeleteConfirm: Bool = false
    @State private var saveErrorMessage: String?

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

        let initialType: UserUploadTypeKind = upload.uploadType ?? (upload.surahId != nil ? .surah : .other)
        self._uploadType = State(initialValue: initialType)
        self._titleText = State(initialValue: upload.title)
        self._selectedCategory = State(initialValue: upload.category ?? .other)
        self._selectedSurahId = State(initialValue: upload.surahId)
        self._startVerseText = State(initialValue: upload.startAyah.map(String.init) ?? "")
        self._endVerseText = State(initialValue: upload.endAyah.map(String.init) ?? "")
        self._recordingType = State(initialValue: upload.recordingType)
        self._selectedReciterId = State(initialValue: upload.reciterId)
        self._selectedCustomReciterId = State(initialValue: upload.customReciterId)
        self._pendingCustomReciterName = State(initialValue: nil)
        self._isPersonal = State(initialValue: upload.isPersonal)
        self._selectedRewayah = State(
            initialValue: upload.rewayahId.isEmpty || upload.rewayahId.lowercased() == "hafs"
                ? "Hafs A'n Assem"
                : upload.rewayahId
        )
        self._selectedStyle = State(initialValue: upload.style ?? "murattal")
    }

    private var selectedSurahMeta: SurahMeta? {
        selectedSurahId.flatMap { try? engine.surah(number: $0) }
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
        let q = reciterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return Array(
            collectionStore.customReciters
                .filter { $0.name.localizedCaseInsensitiveContains(q) }
                .prefix(3)
        )
    }

    private var selectedReciterDisplay: String? {
        if let rid = selectedReciterId, let rec = try? engine.reciter(id: rid) {
            return language == .ar ? (rec.nameArabic ?? rec.name) : rec.name
        }
        if let pending = pendingCustomReciterName, !pending.isEmpty {
            return pending
        }
        if let customId = selectedCustomReciterId, !customId.isEmpty {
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
                    .accessibilityIdentifier("organize_upload_save_button")
                }
                .padding(.horizontal, BayaanScale.ms(20))
                .padding(.vertical, BayaanScale.ms(16))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                }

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
                                Text(
                                    [
                                        collectionFormatDurationMs(upload.durationMs, language: language, engine: engine),
                                        collectionFormatStorageBytes(upload.fileSizeBytes, engine: engine, language: language),
                                    ]
                                        .compactMap { $0 }
                                        .joined(separator: " · ")
                                )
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
                                isSelected: uploadType == .surah
                            ) {
                                uploadType = .surah
                            }
                            pillChip(
                                CollectionCategoryKind.t(
                                    engine,
                                    "sheets:uploads.categories.other",
                                    fallback: "Other",
                                    arFallback: "أخرى",
                                    language: language
                                ),
                                isSelected: uploadType == .other
                            ) {
                                uploadType = .other
                            }
                        }
                        .padding(.bottom, BayaanScale.ms(24))

                        if uploadType == .surah {
                            surahModeFields
                        } else {
                            otherModeFields
                        }

                        // Reciter Picker (system + inline custom reciter)
                        reciterPickerSection

                        // Collapsible More Options (21 Rewayat + 4 Styles)
                        moreOptionsSection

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
        }
        .confirmationDialog(
            CollectionCategoryKind.t(
                engine,
                "sheets:uploads.deleteTitle",
                fallback: "Delete Recitation",
                arFallback: "حذف التلاوة",
                language: language
            ),
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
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
                    params: [TranslationParam(key: "title", value: upload.title)],
                    fallback: "Are you sure you want to delete \"{{title}}\"?",
                    arFallback: "هل أنت متأكد من حذف «{{title}}»؟",
                    language: language
                )
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("organize_recitation_sheet")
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
        if let surah = selectedSurahMeta {
            HStack(spacing: BayaanScale.ms(10)) {
                Text(BayaanSurahCalligraphy.glyph(for: surah.id))
                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(20)))
                    .foregroundStyle(theme.text)
                Text("\(surah.id). \(language == .ar ? surah.nameArabic : surah.name)")
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                Spacer()
                Button {
                    selectedSurahId = nil
                    startVerseText = ""
                    endVerseText = ""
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
                TextField(
                    CollectionCategoryKind.t(engine, "sheets:repeat.from", fallback: "From", arFallback: "من", language: language),
                    text: $startVerseText
                )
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

                Text(
                    CollectionCategoryKind.t(engine, "sheets:repeat.to", fallback: "To", arFallback: "إلى", language: language)
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                    .foregroundStyle(theme.textSecondary)

                TextField(engine.formatNumber(Int64(surah.versesCount)), text: $endVerseText)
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
                text: $surahQuery
            )
                .accessibilityIdentifier("organize_surah_search_field")
            if !filteredSurahs.isEmpty {
                VStack(spacing: 0) {
                    ForEach(filteredSurahs) { surah in
                        Button {
                            selectedSurahId = surah.id
                            surahQuery = ""
                        } label: {
                            HStack(spacing: BayaanScale.ms(10)) {
                                Text(BayaanSurahCalligraphy.glyph(for: surah.id))
                                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(20)))
                                    .foregroundStyle(theme.text)
                                Text("\(surah.id). \(language == .ar ? surah.nameArabic : surah.name)")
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
                isSelected: recordingType == .studio
            ) {
                recordingType = recordingType == .studio ? nil : .studio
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
                isSelected: recordingType == .salah
            ) {
                recordingType = recordingType == .salah ? nil : .salah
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
            text: $titleText
        )
            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
            .foregroundStyle(theme.text)
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(12))
            .background(theme.text.opacity(0.06), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
            .onChange(of: titleText) { _, val in
                if val.count > 100 { titleText = String(val.prefix(100)) }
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
                        isSelected: selectedCategory == cat
                    ) {
                        selectedCategory = cat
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
        if let recName = selectedReciterDisplay {
            HStack(spacing: BayaanScale.ms(10)) {
                CollectionProfileIconView(size: BayaanScale.ms(18), color: theme.text, filled: true)
                Text(recName)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                Spacer()
                Button {
                    selectedReciterId = nil
                    selectedCustomReciterId = nil
                    pendingCustomReciterName = nil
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
                text: $reciterQuery
            )
                .accessibilityIdentifier("organize_reciter_search_field")
            let trimmed = reciterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                VStack(spacing: 0) {
                    ForEach(filteredReciters) { rec in
                        Button {
                            selectedReciterId = rec.id
                            selectedCustomReciterId = nil
                            pendingCustomReciterName = nil
                            isPersonal = false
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
                            selectedReciterId = nil
                            selectedCustomReciterId = custom.id
                            pendingCustomReciterName = nil
                            isPersonal = false
                            reciterQuery = ""
                        } label: {
                            HStack(spacing: BayaanScale.ms(10)) {
                                CollectionProfileIconView(size: BayaanScale.ms(18), color: theme.textSecondary, filled: true)
                                Text(custom.name)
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

                    // Inline Create Custom Reciter option (`OrganizeRecitationSheet.tsx`)
                    if !collectionStore.customReciters.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                        Button {
                            selectedReciterId = nil
                            selectedCustomReciterId = nil
                            pendingCustomReciterName = trimmed
                            isPersonal = false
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
                                isSelected: selectedRewayah == rew.raw
                            ) {
                                selectedRewayah = rew.raw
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
                            isSelected: selectedStyle == style.id
                        ) {
                            selectedStyle = style.id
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

    private func searchInputBox(placeholder: String, text: Binding<String>) -> some View {
        HStack(spacing: BayaanScale.ms(8)) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(theme.textSecondary)
            TextField(placeholder, text: text)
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
        let maxVerses = selectedSurahMeta?.versesCount ?? 286
        let parsedStart: UInt16? = UInt16(startVerseText.trimmingCharacters(in: .whitespaces))
            .map { min(maxVerses, max(1, $0)) }
        let parsedEnd: UInt16? = UInt16(endVerseText.trimmingCharacters(in: .whitespaces))
            .map { min(maxVerses, max(parsedStart ?? 1, $0)) }
        let trimmedTitle = titleText.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            // Persist any newly created custom reciter into Rust `UserDb.custom_reciters` FIRST
            // so `FOREIGN KEY(custom_reciter_id)` succeeds cleanly!
            var resolvedCustomReciterId = selectedCustomReciterId
            if let newCustomName = pendingCustomReciterName,
               !newCustomName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                let created = try collectionStore.createCustomReciter(name: newCustomName)
                resolvedCustomReciterId = created.id
            }

            let patch = UserUploadOrganizeUpdateModel(
                uploadType: .set(uploadType),
                title: trimmedTitle.isEmpty ? .keep : .set(trimmedTitle),
                category: uploadType == .other ? .set(selectedCategory) : .clear,
                reciterId: selectedReciterId.map { .set($0) } ?? .clear,
                customReciterId: resolvedCustomReciterId.map { .set($0) } ?? .clear,
                surahNumber: uploadType == .surah ? (selectedSurahId.map { .set($0) } ?? .clear) : .clear,
                startVerse: uploadType == .surah ? (parsedStart.map { .set($0) } ?? .clear) : .clear,
                endVerse: uploadType == .surah ? (parsedEnd.map { .set($0) } ?? .clear) : .clear,
                rewayah: .set(selectedRewayah),
                style: .set(selectedStyle),
                recordingType: uploadType == .surah ? (recordingType.map { .set($0) } ?? .clear) : .clear,
                durationMs: .keep,
                isPersonal: selectedReciterId == nil && resolvedCustomReciterId == nil
            )
            _ = try collectionStore.organizeUploadThrowing(uploadId: upload.id, update: patch)
            onSaved()
            dismiss()
        } catch {
            saveErrorMessage = error.localizedDescription
        }
    }
}
