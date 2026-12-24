import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - 1. Add To Collection Sheet (`components/sheets/AddToCollectionSheet.tsx` 1:1)

public struct AddToCollectionSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let engine: (any BayaanEngineProtocol)?
    public let onUploadRecitation: () -> Void
    public let onCreatePlaylist: () -> Void
    public let onAddFavoriteReciter: () -> Void

    public init(
        engine: (any BayaanEngineProtocol)? = nil,
        onUploadRecitation: @escaping () -> Void,
        onCreatePlaylist: @escaping () -> Void,
        onAddFavoriteReciter: @escaping () -> Void
    ) {
        self.engine = engine
        self.onUploadRecitation = onUploadRecitation
        self.onCreatePlaylist = onCreatePlaylist
        self.onAddFavoriteReciter = onAddFavoriteReciter
    }

    public var body: some View {
        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true
        ) {
            VStack(spacing: 0) {
                Text(
                    CollectionCategoryKind.tOpt(
                        engine,
                        "sheets:addToCollection.title",
                        language: language,
                        en: "Add to Collection",
                        ar: "إضافة إلى مكتبتي"
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .padding(.top, BayaanScale.ms(4))
                    .padding(.bottom, BayaanScale.ms(14))

                BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(12)) {
                    optionRow(
                        id: "upload",
                        title: CollectionCategoryKind.tOpt(
                            engine,
                            "sheets:addToCollection.uploadRecitation",
                            language: language,
                            en: "Upload Recitation",
                            ar: "رفع تلاوة"
                        ),
                        accessibilityId: "add_to_collection_upload"
                    ) {
                        BayaanSheetVectorIcon(.featherMic, size: BayaanScale.ms(18), color: theme.text)
                    } action: {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                            onUploadRecitation()
                        }
                    }

                    BayaanSheetCardDivider(textColor: theme.text, horizontalInset: BayaanScale.ms(14))

                    optionRow(
                        id: "playlist",
                        title: CollectionCategoryKind.tOpt(
                            engine,
                            "sheets:addToCollection.createPlaylist",
                            language: language,
                            en: "Create New Playlist",
                            ar: "إنشاء قائمة تشغيل جديدة"
                        ),
                        accessibilityId: "add_to_collection_playlist"
                    ) {
                        BayaanIconView(.playlist, size: BayaanScale.ms(18), color: theme.text)
                    } action: {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                            onCreatePlaylist()
                        }
                    }

                    BayaanSheetCardDivider(textColor: theme.text, horizontalInset: BayaanScale.ms(14))

                    optionRow(
                        id: "reciter",
                        title: CollectionCategoryKind.tOpt(
                            engine,
                            "sheets:addToCollection.addFavoriteReciter",
                            language: language,
                            en: "Add Favorite Reciter",
                            ar: "إضافة قارئ مفضّل"
                        ),
                        accessibilityId: "add_to_collection_reciter"
                    ) {
                        BayaanIconView(.star, size: BayaanScale.ms(18), color: theme.text)
                    } action: {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                            onAddFavoriteReciter()
                        }
                    }
                }
            }
            .padding(.horizontal, BayaanScale.ms(20))
            .padding(.bottom, BayaanScale.ms(32))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("add_to_collection_sheet")
    }

    private func optionRow<Icon: View>(
        id: String,
        title: String,
        accessibilityId: String,
        @ViewBuilder icon: () -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: BayaanScale.ms(10)) {
                icon()
                    .frame(width: 22, height: 22)
                Text(title)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                Spacer()
            }
            .padding(.vertical, BayaanScale.ms(11))
            .padding(.horizontal, BayaanScale.ms(14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityId)
    }
}

// MARK: - 2. Create / Edit Playlist Sheet (`components/sheets/CreatePlaylistSheet.tsx` 1:1)

public struct CreatePlaylistSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let engine: (any BayaanEngineProtocol)?
    public let isEditMode: Bool
    public let initialName: String
    public let onSave: (_ name: String, _ colorHex: String) -> Void

    @State private var playlistName: String
    @State private var selectedColorHex: String
    @FocusState private var nameFieldFocused: Bool

    public init(
        engine: (any BayaanEngineProtocol)? = nil,
        isEditMode: Bool = false,
        initialName: String = "",
        initialColorHex: String,
        onSave: @escaping (_ name: String, _ colorHex: String) -> Void
    ) {
        self.engine = engine
        self.isEditMode = isEditMode
        self.initialName = initialName
        self.onSave = onSave
        self._playlistName = State(initialValue: initialName)
        self._selectedColorHex = State(initialValue: initialColorHex)
    }

    private var trimmedName: String {
        playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && trimmedName.count <= 50
    }

    public var body: some View {
        let previewColor = Color(bayaanHex: selectedColorHex)
        let charCountText: String = {
            let raw = "\(playlistName.count)/50"
            if let engine {
                return engine.localizeDigits(language: language, text: raw)
            }
            return raw
        }()

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            fixedHeightFraction: 0.62
        ) {
            VStack(spacing: 0) {
                // Header
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Text(
                            CollectionCategoryKind.tOpt(
                                engine,
                                "common:actions.cancel",
                                language: language,
                                en: "Cancel",
                                ar: "إلغاء"
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                    }
                    .frame(minWidth: BayaanScale.ms(60), alignment: .leading)

                    Spacer()

                    Text(
                        isEditMode
                            ? CollectionCategoryKind.tOpt(
                                engine,
                                "sheets:createPlaylist.editTitle",
                                language: language,
                                en: "Edit Playlist",
                                ar: "تعديل قائمة التشغيل"
                            )
                            : CollectionCategoryKind.tOpt(
                                engine,
                                "sheets:createPlaylist.title",
                                language: language,
                                en: "New Playlist",
                                ar: "قائمة تشغيل جديدة"
                            )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer()

                    Button {
                        guard canSave else { return }
                        onSave(trimmedName, selectedColorHex)
                        dismiss()
                    } label: {
                        Text(
                            CollectionCategoryKind.tOpt(
                                engine,
                                "common:actions.save",
                                language: language,
                                en: "Save",
                                ar: "حفظ"
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .opacity(canSave ? 1.0 : 0.4)
                    }
                    .disabled(!canSave)
                    .frame(minWidth: BayaanScale.ms(60), alignment: .trailing)
                    .accessibilityIdentifier("create_playlist_save_button")
                }
                .padding(.horizontal, BayaanScale.ms(20))
                .padding(.vertical, BayaanScale.ms(16))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                }

                ScrollView(showsIndicators: false) {
                    VStack(spacing: BayaanScale.ms(20)) {
                        // Hero Preview Card (`CreatePlaylistSheet.tsx:123-154`)
                        VStack(spacing: 0) {
                            ZStack {
                                Circle()
                                    .fill(previewColor.opacity(0.20))
                                    .frame(width: BayaanScale.ms(64), height: BayaanScale.ms(64))
                                    .shadow(color: previewColor.opacity(0.15), radius: 8, y: 4)
                                Circle()
                                    .fill(previewColor.opacity(0.15))
                                    .frame(width: BayaanScale.ms(56), height: BayaanScale.ms(56))
                                BayaanIconView(.playlist, size: BayaanScale.ms(30), color: previewColor)
                            }
                            .padding(.bottom, BayaanScale.ms(12))

                            Text(
                                trimmedName.isEmpty
                                    ? CollectionCategoryKind.tOpt(
                                        engine,
                                        "sheets:createPlaylist.previewName",
                                        language: language,
                                        en: "Your Playlist",
                                        ar: "قائمة التشغيل"
                                    )
                                    : trimmedName
                            )
                                .bayaanTextStyle(size: BayaanScale.ms(17), weight: .bold, language: language, tracking: -0.3)
                                .foregroundStyle(theme.text)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .frame(minHeight: BayaanScale.ms(22))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(BayaanScale.ms(20))
                        .background(
                            LinearGradient(
                                colors: [previewColor.opacity(0.20), previewColor.opacity(0.05)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                        )
                        .shadow(color: Color.black.opacity(0.08), radius: 8, y: 4)

                        // Name Input (maxLength 50 + live char count)
                        VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
                            HStack {
                                Text(
                                    CollectionCategoryKind.tOpt(
                                        engine,
                                        "sheets:createPlaylist.nameLabel",
                                        language: language,
                                        en: "Playlist Name",
                                        ar: "اسم قائمة التشغيل"
                                    )
                                )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                                    .foregroundStyle(theme.textSecondary)
                                Spacer()
                                Text(charCountText)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                                    .foregroundStyle(theme.textTertiary)
                            }

                            HStack(spacing: BayaanScale.ms(10)) {
                                Image(systemName: "pencil")
                                    .font(.system(size: BayaanScale.ms(14)))
                                    .foregroundStyle(theme.textSecondary)
                                TextField(
                                    CollectionCategoryKind.tOpt(
                                        engine,
                                        "sheets:createPlaylist.namePlaceholder",
                                        language: language,
                                        en: "e.g., Morning Recitations",
                                        ar: "مثال: تلاوات الصباح"
                                    ),
                                    text: $playlistName
                                )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                                    .foregroundStyle(theme.text)
                                    .focused($nameFieldFocused)
                                    .autocorrectionDisabled(true)
                                    .onChange(of: playlistName) { _, newValue in
                                        if newValue.count > 50 {
                                            playlistName = String(newValue.prefix(50))
                                        }
                                    }
                                    .accessibilityIdentifier("create_playlist_name_field")
                            }
                            .padding(.horizontal, BayaanScale.ms(16))
                            .padding(.vertical, BayaanScale.ms(12))
                            .background(
                                theme.text.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                    .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
                            )
                        }

                        // Exact 12 canonical playlist colors (`CreatePlaylistSheet.tsx:30-43`)
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6),
                            spacing: 10
                        ) {
                            ForEach(UserCollectionStore.playlistColorsHex, id: \.self) { hex in
                                let isSelected = selectedColorHex.caseInsensitiveCompare(hex) == .orderedSame
                                Button {
                                    selectedColorHex = hex
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(Color(bayaanHex: hex))
                                            .frame(width: 32, height: 32)
                                        if isSelected {
                                            Circle()
                                                .strokeBorder(theme.text, lineWidth: 2.5)
                                                .frame(width: 38, height: 38)
                                        }
                                    }
                                    .frame(width: 40, height: 40)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("playlist_color_\(hex)")
                            }
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.top, BayaanScale.ms(16))
                    .padding(.bottom, BayaanScale.ms(36))
                }
            }
        }
        .onAppear {
            nameFieldFocused = true
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("create_playlist_sheet")
    }
}

// MARK: - 3. Select Playlist Sheet (`components/sheets/SelectPlaylistSheet.tsx`)

public struct SelectPlaylistSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let engine: any BayaanEngineProtocol
    @Bindable public var collectionStore: UserCollectionStore
    public let track: PlaylistTrackItem

    private enum SaveError {
        case addFailed
        case createFailed
    }

    @State private var showCreatePlaylist: Bool = false
    @State private var saveError: SaveError?
    @State private var measuredScrollHeight: CGFloat = 0

    public init(
        engine: any BayaanEngineProtocol,
        collectionStore: UserCollectionStore,
        track: PlaylistTrackItem
    ) {
        self.engine = engine
        self.collectionStore = collectionStore
        self.track = track
    }

    private var isLoved: Bool {
        collectionStore.isLovedRecitation(
            surahNumber: track.surahId,
            reciterId: track.reciterId.isEmpty ? nil : track.reciterId,
            rewayatId: track.rewayahId.isEmpty ? nil : track.rewayahId,
            userRecitationId: track.userRecitationId
        )
    }

    private var isShowingSaveError: Binding<Bool> {
        Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )
    }

    private var saveErrorTitle: String {
        CollectionCategoryKind.t(
            engine,
            "sheets:selectPlaylist.errorTitle",
            fallback: "Error",
            arFallback: "خطأ",
            language: language
        )
    }

    private var saveErrorMessage: String {
        if saveError == .createFailed {
            return CollectionCategoryKind.t(
                engine,
                "sheets:selectPlaylist.createFailed",
                fallback: "Failed to create playlist",
                arFallback: "تعذّر إنشاء قائمة التشغيل",
                language: language
            )
        }
        return CollectionCategoryKind.t(
            engine,
            "sheets:selectPlaylist.addFailed",
            fallback: "Failed to add surah to playlist",
            arFallback: "تعذّرت إضافة السورة إلى قائمة التشغيل",
            language: language
        )
    }

    private func isSameRecitation(_ item: PlaylistTrackItem) -> Bool {
        // The same upload can carry a rewayah name, a stream id or neither, depending on where it was added from.
        if let uploadId = track.userRecitationId {
            return item.userRecitationId == uploadId
        }
        return item.userRecitationId == nil
            && item.surahId == track.surahId
            && item.reciterId == track.reciterId
            && item.rewayahId == track.rewayahId
    }

    private func addToPlaylist(_ playlistId: String, alreadyAdded: Bool) {
        if !alreadyAdded {
            do {
                try collectionStore.addTrackValidated(track, toPlaylist: playlistId)
            } catch {
                saveError = .addFailed
                return
            }
        }
        dismiss()
    }

    /// Returns `false` when the playlist or its first track could not be saved.
    private func createPlaylistWithTrack(name: String, colorHex: String) -> Bool {
        do {
            try collectionStore.createPlaylist(name: name, colorHex: colorHex, adding: track)
            return true
        } catch {
            return false
        }
    }

    /// The create sheet is still closing when a failure is known, so the alert waits for it.
    private func showCreateFailure() async {
        try? await Task.sleep(for: .milliseconds(400))
        saveError = .createFailed
    }

    public var body: some View {
        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            maxHeightFraction: 0.75
        ) {
            VStack(spacing: 0) {
                Text(
                    CollectionCategoryKind.t(
                        engine,
                        "sheets:addToCollection.title",
                        fallback: "Add to Collection",
                        arFallback: "إضافة إلى مكتبتي",
                        language: language
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .padding(.vertical, BayaanScale.ms(14))

                ScrollView(showsIndicators: false) {
                    VStack(spacing: BayaanScale.ms(10)) {
                        // Loved toggle
                        Button {
                            _ = collectionStore.toggleLovedRecitation(
                                surahNumber: track.surahId,
                                reciterId: track.reciterId.isEmpty ? nil : track.reciterId,
                                rewayatId: track.rewayahId.isEmpty ? nil : track.rewayahId,
                                userRecitationId: track.userRecitationId
                            )
                        } label: {
                            HStack(spacing: BayaanScale.ms(12)) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                                        .fill(Color(bayaanHex: "#FF6B6B").opacity(0.15))
                                        .frame(width: BayaanScale.ms(46), height: BayaanScale.ms(46))
                                    BayaanIconView(.heart, size: BayaanScale.ms(22), color: Color(bayaanHex: "#FF6B6B"), filled: true)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(
                                        CollectionCategoryKind.t(
                                            engine,
                                            "sheets:selectPlaylist.loved",
                                            fallback: "Loved",
                                            arFallback: "المحبّبة",
                                            language: language
                                        )
                                    )
                                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                        .foregroundStyle(theme.text)
                                    Text(
                                        isLoved
                                            ? CollectionCategoryKind.t(
                                                engine,
                                                "home:cards.lovedSurahs",
                                                fallback: "Loved Surahs",
                                                arFallback: "السور المفضلة",
                                                language: language
                                            )
                                            : CollectionCategoryKind.t(
                                                engine,
                                                "sheets:options.addToLoved",
                                                fallback: "Add to Loved",
                                                arFallback: "إضافة إلى المحبّبة",
                                                language: language
                                            )
                                    )
                                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                                        .foregroundStyle(theme.textSecondary)
                                }
                                Spacer()
                                if isLoved {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color(bayaanHex: "#FF6B6B"))
                                }
                            }
                            .padding(.horizontal, BayaanScale.ms(16))
                            .padding(.vertical, BayaanScale.ms(8))
                        }
                        .buttonStyle(.plain)

                        // Create New Playlist bar
                        CollectionActionBarButton(
                            title: CollectionCategoryKind.t(
                                engine,
                                "sheets:addToCollection.createPlaylist",
                                fallback: "Create New Playlist",
                                arFallback: "إنشاء قائمة تشغيل جديدة",
                                language: language
                            ),
                            accessibilityId: "select_playlist_create_button"
                        ) {
                            if let sheetCoordinator {
                                sheetCoordinator.present(
                                    .createPlaylist(
                                        isEditMode: false,
                                        initialColorHex: collectionStore.nextPlaylistColorHex()
                                    ) { name, colorHex in
                                        guard !createPlaylistWithTrack(name: name, colorHex: colorHex) else { return }
                                        collectionStore.hasPendingCreatePlaylistFailure = true
                                        sheetCoordinator.present(.selectPlaylist(track: track), replaceActive: true)
                                    },
                                    replaceActive: true
                                )
                            } else {
                                showCreatePlaylist = true
                            }
                        }

                        // Existing user playlists
                        ForEach(collectionStore.playlists) { playlist in
                            let alreadyAdded = playlist.items.contains(where: { isSameRecitation($0) })
                            let color = Color(bayaanHex: playlist.colorHexString)
                            Button {
                                addToPlaylist(playlist.id, alreadyAdded: alreadyAdded)
                            } label: {
                                HStack(spacing: BayaanScale.ms(12)) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                                            .fill(color.opacity(0.15))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                                                    .strokeBorder(color.opacity(0.30), lineWidth: 1)
                                            )
                                            .frame(width: BayaanScale.ms(46), height: BayaanScale.ms(46))
                                        BayaanIconView(.playlist, size: BayaanScale.ms(22), color: color)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(playlist.name)
                                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                            .foregroundStyle(theme.text)
                                        Text(collectionSurahCountLabel(count: playlist.items.count, engine: engine))
                                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                                            .foregroundStyle(theme.textSecondary)
                                    }
                                    Spacer()
                                    if alreadyAdded {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(theme.readableAccent())
                                    }
                                }
                                .padding(.horizontal, BayaanScale.ms(16))
                                .padding(.vertical, BayaanScale.ms(6))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, BayaanScale.ms(16))
                    .onGeometryChange(for: CGFloat.self) { geo in
                        geo.size.height
                    } action: { newHeight in
                        guard newHeight > 0 else { return }
                        if abs(measuredScrollHeight - newHeight) > 0.5 {
                            measuredScrollHeight = newHeight
                        }
                    }
                }
                .frame(height: min(measuredScrollHeight > 0 ? measuredScrollHeight : 260, 480))
                .scrollDisabled(measuredScrollHeight > 0 && measuredScrollHeight <= 480)
            }
        }
        .sheet(isPresented: sheetCoordinator == nil ? $showCreatePlaylist : Binding<Bool>.constant(false)) {
            CreatePlaylistSheetView(
                engine: engine,
                isEditMode: false,
                initialColorHex: collectionStore.nextPlaylistColorHex()
            ) { name, colorHex in
                if createPlaylistWithTrack(name: name, colorHex: colorHex) {
                    dismiss()
                } else {
                    Task { await showCreateFailure() }
                }
            }
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .alert(saveErrorTitle, isPresented: isShowingSaveError) {
            Button(CollectionCategoryKind.t(engine, "common:actions.ok", fallback: "OK", language: language), role: .cancel) {}
        } message: {
            Text(saveErrorMessage)
        }
        .task {
            guard collectionStore.hasPendingCreatePlaylistFailure else { return }
            collectionStore.hasPendingCreatePlaylistFailure = false
            await showCreateFailure()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("select_playlist_sheet")
    }
}

// MARK: - 4. Playlists List Screen (User Playlists + 12 Curated System Playlists)

public struct CollectionPlaylistsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var showCreateSheet: Bool = false
    @State private var editingPlaylist: UserPlaylist?
    @State private var deletingPlaylist: UserPlaylist?
    @State private var downloadingPlaylistId: String?
    @State private var downloadingPlaylistName: String = ""
    @State private var activeBatchTaskIds: [String] = []

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenVerse: ((VerseKey) -> Void)? = nil
    ) {
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onOpenVerse = onOpenVerse
    }

    private var titleText: String {
        CollectionCategoryKind.t(engine, "common:terms.playlists", fallback: "Playlists")
    }

    private var activeBatchStats: (done: Int, total: Int, inFlight: Bool) {
        guard !activeBatchTaskIds.isEmpty else { return (0, 0, false) }
        var done = 0
        var inFlight = false
        for tid in activeBatchTaskIds {
            if let task = downloadExecutor.tasks[tid] {
                if task.state.isTerminal {
                    done += 1
                } else {
                    inFlight = true
                }
            } else {
                done += 1
            }
        }
        return (done, activeBatchTaskIds.count, inFlight)
    }

    public var body: some View {
        Group {
            if collectionStore.playlists.isEmpty {
                CollectionMaxWidthContainer {
                    CollectionEmptyStateView(
                        title: CollectionCategoryKind.t(
                            engine,
                            "collection:playlistsScreen.emptyTitle",
                            fallback: "No playlists yet"
                        ),
                        subtitle: CollectionCategoryKind.t(
                            engine,
                            "collection:playlistsScreen.emptySubtitle",
                            fallback: "Create playlists to see them here"
                        ),
                        actionTitle: CollectionCategoryKind.t(
                            engine,
                            "collection:playlistsScreen.createNew",
                            fallback: "Create New Playlist"
                        ),
                        actionSystemImage: "plus"
                    ) {
                        if let sheetCoordinator {
                            sheetCoordinator.present(
                                .createPlaylist(
                                    isEditMode: false,
                                    initialColorHex: collectionStore.nextPlaylistColorHex()
                                ) { name, colorHex in
                                    collectionStore.createPlaylist(name: name, colorHex: colorHex)
                                }
                            )
                        } else {
                            showCreateSheet = true
                        }
                    } glyph: {
                        BayaanIconView(.playlist, size: BayaanScale.ms(48), color: theme.textSecondary)
                    }
                    .accessibilityIdentifier("collection_playlists_empty")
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
                                    "collection:playlistsScreen.count",
                                    count: collectionStore.playlists.count,
                                    fallback: collectionStore.playlists.count == 1 ? "{{count}} playlist" : "{{count}} playlists",
                                    arFallback: collectionStore.playlists.count == 1 ? "قائمة تشغيل واحدة" : (collectionStore.playlists.count == 2 ? "قائمتا تشغيل" : "{{count}} قوائم تشغيل"),
                                    language: language
                                )
                            ) {
                                BayaanIconView(.playlist, size: BayaanScale.ms(30), color: theme.text)
                            }

                            CollectionActionBarButton(
                                title: CollectionCategoryKind.t(
                                    engine,
                                    "collection:playlistsScreen.createNew",
                                    fallback: "Create New Playlist"
                                ),
                                accessibilityId: "collection_create_playlist_button"
                            ) {
                                if let sheetCoordinator {
                                    sheetCoordinator.present(
                                        .createPlaylist(
                                            isEditMode: false,
                                            initialColorHex: collectionStore.nextPlaylistColorHex()
                                        ) { name, colorHex in
                                            collectionStore.createPlaylist(name: name, colorHex: colorHex)
                                        }
                                    )
                                } else {
                                    showCreateSheet = true
                                }
                            }
                            .padding(.vertical, BayaanScale.ms(8))

                            let stats = activeBatchStats
                            if stats.inFlight && stats.total > 0 {
                                let progressLabel = CollectionCategoryKind.tPlural(
                                    engine,
                                    "sheets:playlistContext.itemsProgress",
                                    count: stats.total,
                                    params: [
                                        TranslationParam(key: "current", value: engine.formatNumber(Int64(stats.done))),
                                        TranslationParam(key: "count", value: engine.formatNumber(Int64(stats.total))),
                                    ],
                                    fallback: "{{current}} of {{count}} items",
                                    arFallback: "{{current}} من {{count}} عناصر",
                                    language: language
                                )
                                HStack(spacing: BayaanScale.ms(10)) {
                                    ProgressView()
                                        .tint(theme.text)
                                    Text("\(downloadingPlaylistName): \(progressLabel)")
                                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                                        .foregroundStyle(theme.textSecondary)
                                        .lineLimit(1)
                                    Spacer()
                                    Button(
                                        CollectionCategoryKind.t(
                                            engine,
                                            "common:actions.cancel",
                                            fallback: "Cancel",
                                            arFallback: "إلغاء",
                                            language: language
                                        )
                                    ) {
                                        for tid in activeBatchTaskIds {
                                            downloadExecutor.cancel(taskId: tid)
                                        }
                                        activeBatchTaskIds = []
                                        downloadingPlaylistId = nil
                                    }
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                    .foregroundStyle(theme.error)
                                }
                                .padding(BayaanScale.ms(12))
                                .background(
                                    theme.text.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                                )
                                .padding(.horizontal, BayaanScale.ms(16))
                                .padding(.bottom, BayaanScale.ms(8))
                            }

                            LazyVStack(spacing: 0) {
                                ForEach(collectionStore.playlists) { playlist in
                                    playlistRow(playlist)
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
        .sheet(isPresented: sheetCoordinator == nil ? $showCreateSheet : Binding<Bool>.constant(false)) {
            CreatePlaylistSheetView(
                engine: engine,
                isEditMode: false,
                initialColorHex: collectionStore.nextPlaylistColorHex()
            ) { name, colorHex in
                collectionStore.createPlaylist(name: name, colorHex: colorHex)
            }
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .sheet(item: sheetCoordinator == nil ? $editingPlaylist : Binding<UserPlaylist?>.constant(nil)) { playlist in
            CreatePlaylistSheetView(
                engine: engine,
                isEditMode: true,
                initialName: playlist.name,
                initialColorHex: playlist.colorHexString
            ) { name, colorHex in
                collectionStore.updatePlaylist(id: playlist.id, name: name, colorHex: colorHex)
            }
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .confirmationDialog(
            CollectionCategoryKind.t(
                engine,
                "sheets:playlistContext.deleteTitle",
                fallback: "Delete Playlist",
                arFallback: "حذف قائمة التشغيل",
                language: language
            ),
            isPresented: Binding(
                get: { deletingPlaylist != nil },
                set: { if !$0 { deletingPlaylist = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "sheets:playlistContext.delete",
                    fallback: "Delete Playlist",
                    arFallback: "حذف قائمة التشغيل",
                    language: language
                ),
                role: .destructive
            ) {
                if let pl = deletingPlaylist {
                    collectionStore.deletePlaylist(id: pl.id)
                }
                deletingPlaylist = nil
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
            ) { deletingPlaylist = nil }
        } message: {
            Text(
                CollectionCategoryKind.tWith(
                    engine,
                    "sheets:playlistContext.deleteMessage",
                    params: [TranslationParam(key: "name", value: deletingPlaylist?.name ?? "")],
                    fallback: "Are you sure you want to delete \"{{name}}\"? This action cannot be undone.",
                    arFallback: "هل أنت متأكد من حذف «{{name}}»؟ لا يمكن التراجع عن هذا الإجراء.",
                    language: language
                )
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_playlists_screen")
    }

    private func playlistRow(_ playlist: UserPlaylist) -> some View {
        let color = Color(bayaanHex: playlist.colorHexString)

        let menu = CollectionOptionsPayload(
            title: playlist.name,
            subtitle: collectionSurahCountLabel(count: playlist.items.count, engine: engine),
            options: [
                CollectionOptionItem(
                    id: "edit",
                    label: CollectionCategoryKind.t(engine, "sheets:playlistContext.edit", fallback: "Edit Playlist"),
                    systemImage: "pencil"
                ) {
                    if let sheetCoordinator {
                        sheetCoordinator.present(
                            .createPlaylist(
                                isEditMode: true,
                                initialName: playlist.name,
                                initialColorHex: playlist.colorHexString
                            ) { name, colorHex in
                                collectionStore.updatePlaylist(id: playlist.id, name: name, colorHex: colorHex)
                            },
                            replaceActive: true
                        )
                    } else {
                        editingPlaylist = playlist
                    }
                },
                CollectionOptionItem(
                    id: "download",
                    label: CollectionCategoryKind.t(engine, "sheets:playlistContext.download", fallback: "Download Playlist"),
                    systemImage: "arrow.down.circle",
                    isDisabled: playlist.items.allSatisfy { $0.userRecitationId != nil } || activeBatchStats.inFlight
                ) {
                    enqueuePlaylistDownload(playlist)
                },
                CollectionOptionItem(
                    id: "delete",
                    label: CollectionCategoryKind.t(engine, "sheets:playlistContext.delete", fallback: "Delete Playlist"),
                    systemImage: "minus.circle",
                    isDestructive: true
                ) {
                    deletingPlaylist = playlist
                },
            ]
        ).buildMenuModel()

        return HStack(spacing: 0) {
            NavigationLink {
                CollectionPlaylistDetailView(
                    playlistId: playlist.id,
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    onOpenVerse: onOpenVerse
                )
            } label: {
                HStack(spacing: BayaanScale.ms(12)) {
                    ZStack {
                        RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                            .fill(color.opacity(0.15))
                            .overlay(
                                RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                                    .strokeBorder(color.opacity(0.30), lineWidth: 1)
                            )
                            .frame(width: BayaanScale.ms(50), height: BayaanScale.ms(50))
                        BayaanIconView(.playlist, size: BayaanScale.ms(24), color: color)
                    }

                    VStack(alignment: .leading, spacing: BayaanScale.ms(1)) {
                        Text(playlist.name)
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                        Text(collectionSurahCountLabel(count: playlist.items.count, engine: engine))
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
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
                accessibilityIdentifier: "playlist_row_options_\(playlist.id)",
                onPhoneFallback: sheetCoordinator != nil
                    ? { sheetCoordinator?.present(.playlistContext(model: menu)) }
                    : nil
            ) {
                Image(systemName: "ellipsis")
                    .font(.system(size: BayaanScale.ms(16), weight: .medium))
                    .foregroundStyle(theme.text)
                    .padding(BayaanScale.ms(10))
                    .contentShape(Rectangle())
            }
            .padding(.trailing, BayaanScale.ms(8))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_playlist_row_\(playlist.id)")
    }

    private func enqueuePlaylistDownload(_ playlist: UserPlaylist) {
        let downloadable = playlist.items.filter { $0.userRecitationId == nil && !$0.reciterId.isEmpty }
        guard !downloadable.isEmpty else { return }
        downloadingPlaylistId = playlist.id
        downloadingPlaylistName = playlist.name
        var taskIds: [String] = []
        for item in downloadable {
            if let plan = try? downloadExecutor.downloadSurah(
                reciterId: item.reciterId,
                rewayatId: item.rewayahId.isEmpty ? nil : item.rewayahId,
                surah: item.surahId,
                isBatch: true
            ) {
                taskIds.append(contentsOf: plan.specs.map(\.taskId))
            }
        }
        activeBatchTaskIds = taskIds
        if taskIds.isEmpty {
            downloadingPlaylistId = nil
        }
    }
}

// MARK: - 5. User Playlist Detail Screen (`components/playlist-detail/PlaylistDetail.tsx`)

public struct CollectionPlaylistDetailView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let playlistId: String
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var showEditSheet: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var isReordering: Bool = false
    @State private var activeBatchTaskIds: [String] = []
    @State private var selectPlaylistTrack: PlaylistTrackItem?
    @State private var shareURLItem: String?
    @State private var navigateToReciter: CatalogReciter?
    @State private var surahInfoTarget: SurahMeta?

    private var batchDownloadStats: (done: Int, total: Int, inFlight: Bool) {
        guard !activeBatchTaskIds.isEmpty else { return (0, 0, false) }
        var done = 0
        var inFlight = false
        for tid in activeBatchTaskIds {
            if let task = downloadExecutor.tasks[tid] {
                if task.state.isTerminal {
                    done += 1
                } else {
                    inFlight = true
                }
            } else {
                done += 1
            }
        }
        return (done, activeBatchTaskIds.count, inFlight)
    }

    public init(
        playlistId: String,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenVerse: ((VerseKey) -> Void)? = nil
    ) {
        self.playlistId = playlistId
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onOpenVerse = onOpenVerse
    }

    private var livePlaylist: UserPlaylist? {
        collectionStore.playlists.first(where: { $0.id == playlistId })
    }

    public var body: some View {
        Group {
            if let playlist = livePlaylist {
                playlistContent(playlist)
            } else {
                // Stale deleted playlist guard (`PlaylistDetail.tsx`)
                CollectionEmptyStateView(
                    title: CollectionCategoryKind.t(
                        engine,
                        "collection:playlistDetail.notFound",
                        fallback: "This playlist no longer exists",
                        arFallback: "قائمة التشغيل هذه لم تعد موجودة",
                        language: language
                    ),
                    subtitle: CollectionCategoryKind.t(
                        engine,
                        "home:systemPlaylist.notFound",
                        fallback: "Playlist not found",
                        arFallback: "لم يتم العثور على قائمة التشغيل",
                        language: language
                    ),
                    actionTitle: CollectionCategoryKind.t(
                        engine,
                        "common:actions.back",
                        fallback: "Back",
                        arFallback: "رجوع",
                        language: language
                    ),
                    actionSystemImage: "arrow.backward"
                ) {
                    dismiss()
                } glyph: {
                    BayaanIconView(.playlist, size: BayaanScale.ms(40), color: theme.textSecondary.opacity(0.45))
                }
                .background(theme.background.ignoresSafeArea())
            }
        }
        .navigationTitle(
            livePlaylist?.name ?? CollectionCategoryKind.t(
                engine,
                "common:terms.playlist",
                fallback: "Playlist",
                arFallback: "قائمة تشغيل",
                language: language
            )
        )
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if let playlist = livePlaylist, playlist.items.count > 1 {
                ToolbarItem(placement: .primaryAction) {
                    Button(
                        isReordering
                            ? CollectionCategoryKind.t(engine, "common:actions.done", fallback: "Done", arFallback: "تم", language: language)
                            : CollectionCategoryKind.t(engine, "common:actions.edit", fallback: "Edit", arFallback: "تعديل", language: language)
                    ) {
                        isReordering.toggle()
                    }
                    .font(BayaanFont.ui(size: 14, weight: .semibold, language: language))
                    .accessibilityIdentifier("playlist_reorder_toggle")
                }
            }
        }
        .sheet(isPresented: sheetCoordinator == nil ? $showEditSheet : Binding<Bool>.constant(false)) {
            if let playlist = livePlaylist {
                CreatePlaylistSheetView(
                    engine: engine,
                    isEditMode: true,
                    initialName: playlist.name,
                    initialColorHex: playlist.colorHexString
                ) { name, colorHex in
                    collectionStore.updatePlaylist(id: playlist.id, name: name, colorHex: colorHex)
                }
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
            }
        }
        .sheet(item: sheetCoordinator == nil ? $selectPlaylistTrack : Binding<PlaylistTrackItem?>.constant(nil)) { track in
            SelectPlaylistSheetView(engine: engine, collectionStore: collectionStore, track: track)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        .sheet(item: sheetCoordinator == nil ? $surahInfoTarget : Binding<SurahMeta?>.constant(nil)) { surah in
            CollectionSurahInfoSheetView(surah: surah, onOpenInMushaf: onOpenVerse)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        #if os(iOS)
        .sheet(
            isPresented: Binding(
                get: { shareURLItem != nil },
                set: { if !$0 { shareURLItem = nil } }
            )
        ) {
            if let raw = shareURLItem, let url = URL(string: raw) {
                CollectionActivityShareSheet(items: [url])
            }
        }
        #endif
        .navigationDestination(item: $navigateToReciter) { reciter in
            ReciterDetailView(
                reciter: reciter,
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                onOpenSurahInMushaf: { surahId in
                    onOpenVerse?(VerseKey(surah: surahId, ayah: 1))
                }
            )
        }
        .confirmationDialog(
            CollectionCategoryKind.t(
                engine,
                "sheets:playlistContext.deleteTitle",
                fallback: "Delete Playlist",
                arFallback: "حذف قائمة التشغيل",
                language: language
            ),
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "sheets:playlistContext.delete",
                    fallback: "Delete Playlist",
                    arFallback: "حذف قائمة التشغيل",
                    language: language
                ),
                role: .destructive
            ) {
                collectionStore.deletePlaylist(id: playlistId)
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
                    "sheets:playlistContext.deleteMessage",
                    params: [TranslationParam(key: "name", value: livePlaylist?.name ?? "")],
                    fallback: "Are you sure you want to delete \"{{name}}\"? This action cannot be undone.",
                    arFallback: "هل أنت متأكد من حذف «{{name}}»؟ لا يمكن التراجع عن هذا الإجراء.",
                    language: language
                )
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_playlist_detail_screen")
    }

    @ViewBuilder
    private func playlistContent(_ playlist: UserPlaylist) -> some View {
        let batchStats = batchDownloadStats
        let listedItems = collectionStore.listedItems(of: playlist)
        let headerMenu = CollectionOptionsPayload(
            title: playlist.name,
            subtitle: collectionSurahCountLabel(count: playlist.items.count, engine: engine),
            options: [
                CollectionOptionItem(
                    id: "edit",
                    label: CollectionCategoryKind.t(engine, "sheets:playlistContext.edit", fallback: "Edit Playlist"),
                    systemImage: "pencil"
                ) {
                    if let sheetCoordinator {
                        sheetCoordinator.present(
                            .createPlaylist(
                                isEditMode: true,
                                initialName: playlist.name,
                                initialColorHex: playlist.colorHexString
                            ) { name, colorHex in
                                collectionStore.updatePlaylist(id: playlist.id, name: name, colorHex: colorHex)
                            },
                            replaceActive: true
                        )
                    } else {
                        showEditSheet = true
                    }
                },
                CollectionOptionItem(
                    id: "download",
                    label: batchStats.inFlight
                        ? CollectionCategoryKind.t(engine, "common:status.downloading", fallback: "Downloading...")
                        : CollectionCategoryKind.t(engine, "sheets:playlistContext.download", fallback: "Download Playlist"),
                    systemImage: "arrow.down.circle",
                    isDisabled: batchStats.inFlight || listedItems.allSatisfy { $0.userRecitationId != nil }
                ) {
                    startPlaylistDownload(playlist)
                },
                CollectionOptionItem(
                    id: "delete",
                    label: CollectionCategoryKind.t(engine, "sheets:playlistContext.delete", fallback: "Delete Playlist"),
                    systemImage: "minus.circle",
                    isDestructive: true
                ) {
                    showDeleteConfirm = true
                },
            ]
        ).buildMenuModel()

        if isReordering {
            List {
                ForEach(playlist.items) { item in
                    let isUpload = item.userRecitationId != nil
                    let surahMeta = isUpload ? nil : (try? engine.surah(number: item.surahId))
                    let reciterMeta = isUpload ? nil : (try? engine.reciter(id: item.reciterId))
                    let uploadTitle = item.userRecitationId.flatMap {
                        collectionStore.displayTitle(forUploadId: $0, language: language)
                    }
                    let displaySurah = uploadTitle ?? surahMeta.map { M5Formatting.surahDisplayName($0, language: language) } ?? item.surahName
                    // The name of a reciter that left the catalogue is only its id.
                    let displayReciter = isUpload
                        ? item.reciterName
                        : reciterMeta.map { M5Formatting.reciterDisplayName($0, language: language) } ?? ""
                    let rowTitle = item.surahId == 0
                        ? displaySurah
                        : CollectionTrackRow.titleText(surahId: item.surahId, surahName: displaySurah, language: language)
                    HStack(spacing: BayaanScale.ms(12)) {
                        Text(verbatim: rowTitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                        Spacer()
                        Text(displayReciter)
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                    }
                    .listRowBackground(theme.background)
                }
                .onMove { source, destination in
                    collectionStore.movePlaylistItems(playlistId: playlist.id, from: source, to: destination)
                }
                .onDelete { offsets in
                    for idx in offsets {
                        collectionStore.removeTrack(itemId: playlist.items[idx].id, fromPlaylist: playlist.id)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(theme.background.ignoresSafeArea())
            #if os(iOS)
            .environment(\.editMode, .constant(.active))
            #endif
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                CollectionMaxWidthContainer {
                    VStack(spacing: 0) {
                        CollectionHeroHeader(
                            title: playlist.name,
                            subtitle: collectionSurahCountLabel(count: playlist.items.count, engine: engine),
                            optionsMenuModel: headerMenu,
                            onPhoneOptionsFallback: sheetCoordinator != nil
                                ? { sheetCoordinator?.present(.playlistContext(model: headerMenu)) }
                                : nil,
                            onPlayAll: { playTracks(listedItems) },
                            onShuffle: { playTracks(listedItems.shuffled()) },
                            actionsDisabled: listedItems.isEmpty
                        ) {
                            BayaanIconView(.playlist, size: BayaanScale.ms(30), color: theme.text)
                        }

                        if batchStats.inFlight && batchStats.total > 0 {
                            let progressLabel = CollectionCategoryKind.tPlural(
                                engine,
                                "sheets:playlistContext.itemsProgress",
                                count: batchStats.total,
                                params: [
                                    TranslationParam(key: "current", value: engine.formatNumber(Int64(batchStats.done))),
                                    TranslationParam(key: "count", value: engine.formatNumber(Int64(batchStats.total))),
                                ],
                                fallback: "{{current}} of {{count}} items",
                                arFallback: "{{current}} من {{count}} عناصر",
                                language: language
                            )
                            VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                                HStack {
                                    Text(
                                        "\(CollectionCategoryKind.t(engine, "sheets:playlistContext.downloadingPlaylist", fallback: "Downloading playlist...", arFallback: "جارٍ تنزيل قائمة التشغيل...", language: language)) \(progressLabel)"
                                    )
                                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                        .foregroundStyle(theme.text)
                                    Spacer()
                                    Button(
                                        CollectionCategoryKind.t(
                                            engine,
                                            "common:actions.cancel",
                                            fallback: "Cancel",
                                            arFallback: "إلغاء",
                                            language: language
                                        )
                                    ) {
                                        for tid in activeBatchTaskIds {
                                            downloadExecutor.cancel(taskId: tid)
                                        }
                                        activeBatchTaskIds = []
                                    }
                                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                    .foregroundStyle(theme.error)
                                }
                                ProgressView(value: Double(batchStats.done), total: Double(batchStats.total))
                                    .tint(theme.text)
                            }
                            .padding(BayaanScale.ms(12))
                            .background(
                                theme.text.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                            )
                            .padding(.horizontal, BayaanScale.ms(16))
                            .padding(.bottom, BayaanScale.ms(12))
                        }

                        if playlist.items.isEmpty {
                            CollectionEmptyStateView(
                                title: CollectionCategoryKind.t(
                                    engine,
                                    "collection:playlistDetail.empty",
                                    fallback: "No surahs in this playlist",
                                    arFallback: "لا توجد سور في قائمة التشغيل هذه",
                                    language: language
                                ),
                                subtitle: CollectionCategoryKind.t(
                                    engine,
                                    "collection:playlistsScreen.emptySubtitle",
                                    fallback: "Create playlists to see them here",
                                    arFallback: "أنشئ قوائم تشغيل لتظهر هنا",
                                    language: language
                                ),
                                ignoresSafeArea: false
                            ) {
                                BayaanIconView(.playlist, size: BayaanScale.ms(40), color: theme.textSecondary.opacity(0.65))
                            }
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(listedItems) { item in
                                    playlistTrackRow(item, listedItems: listedItems, in: playlist)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 108)
                }
            }
            .background(theme.background.ignoresSafeArea())
        }
    }

    private func playlistTrackRow(
        _ item: PlaylistTrackItem,
        listedItems: [PlaylistTrackItem],
        in playlist: UserPlaylist
    ) -> some View {
        let reciter = try? engine.reciter(id: item.reciterId)
        let isUpload = item.userRecitationId != nil
        let uploadTitle = item.userRecitationId.flatMap {
            collectionStore.displayTitle(forUploadId: $0, language: language)
        }
        let surahMeta = try? engine.surah(number: item.surahId)
        let stream = isUpload ? nil : reciter.flatMap {
            UserCollectionStore.playableStream(in: $0, rewayatId: item.rewayahId, surah: item.surahId)
        }
        let playableRewayahId = stream?.id ?? (item.rewayahId.isEmpty ? nil : item.rewayahId)
        let activeDownload = isUpload ? nil : downloadExecutor.activeSurahTask(
            reciterId: item.reciterId,
            rewayatId: playableRewayahId,
            surah: item.surahId
        )
        let isDownloaded = !isUpload && downloadExecutor.localSurahAudioURLIfDownloaded(
            reciterId: item.reciterId,
            rewayatId: item.rewayahId.isEmpty ? nil : item.rewayahId,
            surah: item.surahId
        ) != nil
        let isLoved = collectionStore.isLovedRecitation(
            surahNumber: item.surahId,
            reciterId: item.reciterId.isEmpty ? nil : item.reciterId,
            rewayatId: item.rewayahId.isEmpty ? nil : item.rewayahId,
            userRecitationId: item.userRecitationId
        )
        let isCurrent: Bool = {
            if let uploadId = item.userRecitationId {
                return player.currentTrackSummary?.id == "upload-\(uploadId)"
            }
            return player.currentTrackSummary?.id.hasPrefix("upload-") != true
                && player.currentTrackSummary?.surah == item.surahId
                && player.currentTrackSummary?.reciterId == item.reciterId
        }()

        var options: [CollectionOptionItem] = [
            CollectionOptionItem(
                id: "love",
                label: isLoved
                    ? CollectionCategoryKind.t(engine, "sheets:options.removeFromLoved", fallback: "Remove from Loved")
                    : CollectionCategoryKind.t(engine, "sheets:options.addToLoved", fallback: "Add to Loved"),
                systemImage: isLoved ? "heart.fill" : "heart",
                isDisabled: item.reciterId.isEmpty && !isUpload
            ) {
                _ = collectionStore.toggleLovedRecitation(
                    surahNumber: item.surahId,
                    reciterId: item.reciterId.isEmpty ? nil : item.reciterId,
                    rewayatId: item.rewayahId.isEmpty ? nil : item.rewayahId,
                    userRecitationId: item.userRecitationId
                )
            },
        ]
        if !isUpload && !item.reciterId.isEmpty {
            options.append(
                CollectionOptionItem(
                    id: "download",
                    label: savedRowDownloadLabel(
                        isDownloaded: isDownloaded,
                        activeDownload: activeDownload,
                        engine: engine,
                        language: language
                    ),
                    systemImage: isDownloaded ? "checkmark.circle" : "arrow.down.circle",
                    isDisabled: isDownloaded || activeDownload != nil
                ) {
                    _ = try? downloadExecutor.downloadSurah(
                        reciterId: item.reciterId,
                        rewayatId: item.rewayahId.isEmpty ? nil : item.rewayahId,
                        surah: item.surahId
                    )
                }
            )
        }
        options.append(
            CollectionOptionItem(
                id: "queue",
                label: CollectionCategoryKind.t(engine, "sheets:options.addToQueue", fallback: "Add to Queue"),
                systemImage: "text.badge.plus",
                isDisabled: isUpload && uploadTitle == nil
            ) {
                guard let queued = collectionStore.audioTrack(for: item) else { return }
                player.addToQueue([queued], source: .main)
            }
        )
        options.append(
            CollectionOptionItem(
                id: "collection",
                label: CollectionCategoryKind.t(engine, "sheets:options.addToCollection", fallback: "Add to Collection"),
                systemImage: "plus.circle"
            ) {
                if let sheetCoordinator {
                    sheetCoordinator.present(.selectPlaylist(track: item), replaceActive: true)
                } else {
                    selectPlaylistTrack = item
                }
            }
        )
        if let rec = reciter, !isUpload {
            options.append(
                CollectionOptionItem(
                    id: "share",
                    label: CollectionCategoryKind.t(engine, "common:actions.share", fallback: "Share"),
                    systemImage: "square.and.arrow.up"
                ) {
                    shareURLItem = engine.shareRecitationUrl(
                        reciterSlug: rec.slug,
                        surahNum: item.surahId,
                        rewayahId: playableRewayahId,
                        timestampSec: nil
                    )
                }
            )
            options.append(
                CollectionOptionItem(
                    id: "reciter",
                    label: CollectionCategoryKind.t(engine, "sheets:options.goToReciter", fallback: "Go to Reciter"),
                    systemImage: "person"
                ) {
                    navigateToReciter = rec
                }
            )
        }
        if let surahMeta {
            options.append(
                CollectionOptionItem(
                    id: "surah_info",
                    label: CollectionCategoryKind.t(engine, "sheets:options.learnAboutSurah", fallback: "Learn About Surah"),
                    systemImage: "info.circle"
                ) {
                    if let sheetCoordinator {
                        sheetCoordinator.present(
                            .surahOptions(
                                model: OptionsMenuModel(title: surahMeta.name, entries: [], onSelect: { _ in }),
                                surahInfo: surahMeta,
                                showInfoInitially: true
                            ),
                            replaceActive: true
                        )
                    } else {
                        surahInfoTarget = surahMeta
                    }
                }
            )
        }
        options.append(
            CollectionOptionItem(
                id: "remove",
                label: CollectionCategoryKind.t(engine, "sheets:options.removeFromPlaylist", fallback: "Remove from Playlist"),
                systemImage: "minus.circle",
                isDestructive: true
            ) {
                collectionStore.removeTrack(itemId: item.id, fromPlaylist: playlist.id)
            }
        )

        let displaySurahName: String = {
            if isUpload {
                return uploadTitle ?? item.surahName
            }
            return surahMeta.map { M5Formatting.surahDisplayName($0, language: language) } ?? item.surahName
        }()
        let displayReciterName: String = {
            if !isUpload, let rec = reciter {
                return language == .ar ? (rec.nameArabic ?? rec.name) : rec.name
            }
            return item.reciterName
        }()

        let menu = CollectionOptionsPayload(
            title: displaySurahName,
            subtitle: displayReciterName,
            options: options
        ).buildMenuModel()

        return CollectionTrackRow(
            surahId: item.surahId,
            surahName: displaySurahName,
            reciterId: item.reciterId,
            reciterSlug: reciter?.slug,
            reciterName: displayReciterName,
            reciterImageUrl: reciter?.imageUrl,
            rewayatLabel: savedRowRewayahLabel(isUpload: isUpload, stream: stream, engine: engine, language: language),
            isDownloaded: isDownloaded,
            isDownloading: activeDownload != nil,
            downloadProgress: activeDownload?.progress ?? 0,
            isCurrentTrack: isCurrent,
            isPlaying: isCurrent && player.isActivelyPlaying,
            optionsMenuModel: menu,
            accessibilityId: "playlist_track_row_\(item.id)"
        ) {
            playTracks(listedItems, startingAt: item.id)
        }
    }

    private func playTracks(_ items: [PlaylistTrackItem], startingAt itemId: String? = nil) {
        guard let queue = UserCollectionStore.playbackQueue(items, startingAt: itemId, track: { item in
            collectionStore.audioTrack(for: item)
        }) else { return }
        player.loadQueue(
            source: .main,
            tracks: queue.tracks,
            startIndex: UInt32(queue.startIndex),
            autoPlay: true,
            allowAutoResume: false
        )
    }

    private func startPlaylistDownload(_ playlist: UserPlaylist) {
        let downloadable = playlist.items.filter { $0.userRecitationId == nil && !$0.reciterId.isEmpty }
        guard !downloadable.isEmpty else { return }
        var taskIds: [String] = []
        for item in downloadable {
            if let plan = try? downloadExecutor.downloadSurah(
                reciterId: item.reciterId,
                rewayatId: item.rewayahId.isEmpty ? nil : item.rewayahId,
                surah: item.surahId,
                isBatch: true
            ) {
                taskIds.append(contentsOf: plan.specs.map(\.taskId))
            }
        }
        activeBatchTaskIds = taskIds
    }
}

// MARK: - 6. System Playlist Detail Screen (`components/system-playlist/SystemPlaylistDetail.tsx`)

public struct CollectionSystemPlaylistDetailView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let meta: SystemPlaylistLocalizedMetaModel
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var selectedReciter: CatalogReciter?
    @State private var selectedRewayah: CatalogRewayatStream?
    @State private var showReciterSwitcher: Bool = false

    public init(
        meta: SystemPlaylistLocalizedMetaModel,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenVerse: ((VerseKey) -> Void)? = nil
    ) {
        self.meta = meta
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onOpenVerse = onOpenVerse
    }

    private var displayTitle: String {
        language == .ar ? meta.titleAr : meta.titleEn
    }

    private var displayDescription: String {
        language == .ar ? meta.descriptionAr : meta.descriptionEn
    }

    public var body: some View {
        let accent = Color(bayaanHex: meta.backgroundColor)
        let surahsById = Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0) })

        ScrollView(.vertical, showsIndicators: false) {
            CollectionMaxWidthContainer {
                VStack(spacing: 0) {
                    // Header with Bayaan Curated badge + description + reciter pill + Play/Shuffle
                    VStack(spacing: BayaanScale.ms(10)) {
                        Text(
                            CollectionCategoryKind.tWith(
                                engine,
                                "collection:systemPlaylist.curatedBadge",
                                params: [TranslationParam(key: "appName", value: language == .ar ? "بيان" : "Bayaan")],
                                fallback: "Bayaan Curated",
                                arFallback: "مختارات بيان",
                                language: language
                            )
                        )
                            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .bold, language: language))
                            .foregroundStyle(accent)
                            .padding(.horizontal, BayaanScale.ms(10))
                            .padding(.vertical, BayaanScale.ms(4))
                            .background(accent.opacity(0.14), in: Capsule())

                        Text(displayTitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(22), weight: .bold, language: language))
                            .foregroundStyle(theme.text)
                            .multilineTextAlignment(.center)

                        Text(displayDescription)
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .multilineTextAlignment(.center)

                        Text("\(collectionSurahCountLabel(count: meta.surahIds.count, engine: engine)) · \(collectionFormatDuration(seconds: meta.estimatedDurationSecs, language: language, engine: engine))")
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)

                        if let rec = selectedReciter {
                            Button {
                                if let sheetCoordinator {
                                    sheetCoordinator.present(
                                        .selectReciter(
                                            surahNumber: meta.surahIds.first ?? 1,
                                            customReciters: nil,
                                            selectedReciterId: selectedReciter?.id,
                                            onSelectReciter: { picked in
                                                selectedReciter = picked
                                                selectedRewayah = (try? engine.sortReciterRewayatForProfile(reciterId: picked.id))?.first ?? picked.rewayat.first
                                            }
                                        )
                                    )
                                } else {
                                    showReciterSwitcher = true
                                }
                            } label: {
                                HStack(spacing: BayaanScale.ms(8)) {
                                    CollectionReciterImageView(
                                        reciterId: rec.id,
                                        slug: rec.slug,
                                        name: rec.name,
                                        imageUrl: rec.imageUrl,
                                        size: 24,
                                        cornerRadius: 12,
                                        placeholderIconSize: 12
                                    )
                                    Text(language == .ar ? (rec.nameArabic ?? rec.name) : rec.name)
                                        .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: language))
                                        .foregroundStyle(theme.text)
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(theme.textSecondary)
                                }
                                .padding(.horizontal, BayaanScale.ms(12))
                                .padding(.vertical, BayaanScale.ms(6))
                                .background(theme.text.opacity(0.06), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        // Play All & Shuffle
                        HStack(spacing: BayaanScale.ms(16)) {
                            Button {
                                playSystemPlaylist(shuffled: false, startIndex: 0)
                            } label: {
                                BayaanIconView(.play, size: BayaanScale.ms(16), color: theme.background)
                                    .padding(.leading, BayaanScale.ms(3))
                                    .frame(width: BayaanScale.ms(42), height: BayaanScale.ms(42))
                                    .background(theme.text, in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                            }
                            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.94))

                            Button {
                                playSystemPlaylist(shuffled: true, startIndex: 0)
                            } label: {
                                BayaanIconView(.shuffle, size: BayaanScale.ms(20), color: theme.text)
                                    .frame(width: BayaanScale.ms(42), height: BayaanScale.ms(42))
                                    .background(theme.textSecondary.opacity(0.08), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                            }
                            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.94))
                        }
                        .environment(\.layoutDirection, .leftToRight)
                        .padding(.top, BayaanScale.ms(4))
                    }
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.vertical, BayaanScale.ms(16))

                    LazyVStack(spacing: 0) {
                        ForEach(Array(meta.surahIds.enumerated()), id: \.offset) { idx, surahId in
                            let surah = surahsById[surahId]
                            let surahName = language == .ar
                                ? (surah?.nameArabic ?? "سورة \(surahId)")
                                : (surah?.name ?? "Surah \(surahId)")
                            let rec = selectedReciter
                            CollectionTrackRow(
                                surahId: surahId,
                                surahName: surahName,
                                reciterId: rec?.id ?? "",
                                reciterSlug: rec?.slug,
                                reciterName: rec.map { language == .ar ? ($0.nameArabic ?? $0.name) : $0.name } ?? "",
                                reciterImageUrl: rec?.imageUrl,
                                rewayatLabel: selectedRewayah.map {
                                    collectionRewayahEntryDisplayName(
                                        slug: $0.slug,
                                        rawFallback: $0.displayName,
                                        engine: engine,
                                        language: language
                                    )
                                },
                                isDownloaded: false,
                                isCurrentTrack: player.currentTrackSummary?.surah == surahId && player.currentTrackSummary?.reciterId == rec?.id,
                                optionsMenuModel: nil,
                                accessibilityId: "system_playlist_surah_\(surahId)"
                            ) {
                                playSystemPlaylist(shuffled: false, startIndex: idx)
                            }
                        }
                    }
                }
                .padding(.bottom, 108)
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(displayTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            if selectedReciter == nil {
                if let resolved = try? engine.resolveReciterForSystemPlaylist(playlistId: meta.id) {
                    selectedReciter = resolved.reciter
                    selectedRewayah = resolved.rewayah
                }
            }
        }
        .sheet(isPresented: sheetCoordinator == nil ? $showReciterSwitcher : Binding<Bool>.constant(false)) {
            ReciterSinglePickerSheet(
                engine: engine,
                selectedReciterId: selectedReciter?.id
            ) { rec in
                selectedReciter = rec
                selectedRewayah = (try? engine.sortReciterRewayatForProfile(reciterId: rec.id))?.first ?? rec.rewayat.first
            }
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("system_playlist_detail_\(meta.id)")
    }

    private func playSystemPlaylist(shuffled: Bool, startIndex: Int) {
        guard let rec = selectedReciter else { return }
        let rew = selectedRewayah ?? rec.rewayat.first
        let surahsById = Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0) })
        let ids = shuffled ? meta.surahIds.shuffled() : meta.surahIds
        let tracks: [AudioTrack] = ids.compactMap { sid in
            guard let url = try? engine.buildSurahAudioUrl(reciterId: rec.id, rewayahId: rew?.id, surah: sid) else {
                return nil
            }
            let surah = surahsById[sid]
            let sName = language == .ar ? (surah?.nameArabic ?? "سورة \(sid)") : (surah?.name ?? "Surah \(sid)")
            let rName = language == .ar ? (rec.nameArabic ?? rec.name) : rec.name
            return AudioTrack(
                id: "sys-\(meta.id)-\(rec.id)-\(sid)",
                source: .main,
                title: sName,
                subtitle: rName,
                artist: rName,
                artworkUrl: rec.imageUrl,
                url: url,
                surah: sid,
                reciterId: rec.id,
                rewayahId: rew?.id
            )
        }
        guard !tracks.isEmpty else { return }
        let idx = max(0, min(startIndex, tracks.count - 1))
        player.loadQueue(source: .main, tracks: tracks, startIndex: UInt32(idx), autoPlay: true)
    }
}

private struct ReciterSinglePickerSheet: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    let engine: any BayaanEngineProtocol
    let selectedReciterId: String?
    let onSelect: (CatalogReciter) -> Void

    @State private var query: String = ""

    private var reciters: [CatalogReciter] {
        let all = (try? engine.listRecitersSortedByName(arabic: language == .ar)) ?? []
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return all }
        if let ranked = try? engine.rankReciters(query: q, limit: 50, cancel: nil) {
            let byId = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
            return ranked.compactMap { byId[$0.reciterId] }
        }
        return all.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            List(reciters) { rec in
                Button {
                    onSelect(rec)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        ReciterAvatarView(name: rec.name, imageUrl: rec.imageUrl, size: 42)
                        Text(language == .ar ? (rec.nameArabic ?? rec.name) : rec.name)
                            .font(BayaanFont.ui(size: 14, weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                        Spacer()
                        if rec.id == selectedReciterId {
                            Image(systemName: "checkmark")
                                .foregroundStyle(theme.readableAccent())
                        }
                    }
                }
                .listRowBackground(theme.background)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(theme.background.ignoresSafeArea())
            .searchable(
                text: $query,
                prompt: CollectionCategoryKind.t(
                    engine,
                    "sheets:reciterPicker.searchPlaceholder",
                    fallback: "Search reciters...",
                    arFallback: "ابحث عن قارئ…",
                    language: language
                )
            )
            .navigationTitle(
                CollectionCategoryKind.t(
                    engine,
                    "sheets:selectReciter.title",
                    fallback: "Select Reciter",
                    arFallback: "اختيار القارئ",
                    language: language
                )
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(
                        CollectionCategoryKind.t(
                            engine,
                            "common:actions.close",
                            fallback: "Close",
                            arFallback: "إغلاق",
                            language: language
                        )
                    ) { dismiss() }
                }
            }
        }
    }
}

// MARK: - 7. Favorite Reciters Screen (`app/(tabs)/(c.collection)/collection/favorite-reciters.tsx`)

public struct CollectionFavoriteRecitersView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var showSearchBar: Bool = false
    @State private var searchQuery: String = ""
    @State private var showAddPicker: Bool = false

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenVerse: ((VerseKey) -> Void)? = nil
    ) {
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onOpenVerse = onOpenVerse
    }

    private var titleText: String {
        CollectionCategoryKind.t(engine, "common:terms.reciters", fallback: "Reciters")
    }

    private var favoriteReciters: [CatalogReciter] {
        let allFavs = collectionStore.favoriteReciterIds
            .compactMap { try? engine.reciter(id: $0) }
            .sorted { a, b in
                let na = language == .ar ? (a.nameArabic ?? a.name) : a.name
                let nb = language == .ar ? (b.nameArabic ?? b.name) : b.name
                return na.localizedCaseInsensitiveCompare(nb) == .orderedAscending
            }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return allFavs }
        if let ranked = try? engine.rankReciters(query: q, limit: nil, cancel: nil) {
            let favMap = Dictionary(uniqueKeysWithValues: allFavs.map { ($0.id, $0) })
            return ranked.compactMap { favMap[$0.reciterId] }
        }
        return allFavs.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    public var body: some View {
        Group {
            if collectionStore.favoriteReciterIds.isEmpty {
                CollectionMaxWidthContainer {
                    CollectionEmptyStateView(
                        title: CollectionCategoryKind.t(
                            engine,
                            "collection:favoriteRecitersScreen.emptyTitle",
                            fallback: "No favorite reciters yet"
                        ),
                        subtitle: CollectionCategoryKind.t(
                            engine,
                            "collection:favoriteRecitersScreen.emptySubtitle",
                            fallback: "Add reciters to see them here"
                        ),
                        actionTitle: CollectionCategoryKind.t(
                            engine,
                            "collection:favoriteRecitersScreen.addReciters",
                            fallback: "Add Reciters"
                        ),
                        actionSystemImage: "plus"
                    ) {
                        if let sheetCoordinator {
                            sheetCoordinator.present(.favoriteReciters)
                        } else {
                            showAddPicker = true
                        }
                    } glyph: {
                        CollectionProfileIconView(size: BayaanScale.ms(48), color: theme.textSecondary, filled: true)
                    }
                    .accessibilityIdentifier("collection_favorite_reciters_empty")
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
                                    "home:browse.reciterCount",
                                    count: collectionStore.favoriteReciterIds.count,
                                    fallback: collectionStore.favoriteReciterIds.count == 1 ? "{{count}} reciter" : "{{count}} reciters",
                                    arFallback: collectionStore.favoriteReciterIds.count == 1 ? "قارئ واحد" : (collectionStore.favoriteReciterIds.count == 2 ? "قارئان" : "{{count}} قرّاء"),
                                    language: language
                                )
                            ) {
                                CollectionProfileIconView(size: BayaanScale.ms(30), color: theme.text, filled: true)
                            }

                            CollectionActionBarButton(
                                title: CollectionCategoryKind.t(
                                    engine,
                                    "collection:favoriteRecitersScreen.addReciters",
                                    fallback: "Add Reciters"
                                ),
                                accessibilityId: "favorite_reciters_add_button"
                            ) {
                                if let sheetCoordinator {
                                    sheetCoordinator.present(.favoriteReciters)
                                } else {
                                    showAddPicker = true
                                }
                            }
                            .padding(.vertical, BayaanScale.ms(8))

                            if showSearchBar {
                                HStack(spacing: BayaanScale.ms(8)) {
                                    Image(systemName: "magnifyingglass")
                                        .foregroundStyle(theme.textSecondary)
                                    TextField(
                                        CollectionCategoryKind.t(
                                            engine,
                                            "collection:favoriteRecitersScreen.searchPlaceholder",
                                            fallback: "Search favorite reciters"
                                        ),
                                        text: $searchQuery
                                    )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                                    .foregroundStyle(theme.text)
                                    if !searchQuery.isEmpty {
                                        Button { searchQuery = "" } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundStyle(theme.textSecondary)
                                        }
                                    }
                                }
                                .padding(.horizontal, BayaanScale.ms(12))
                                .padding(.vertical, BayaanScale.ms(10))
                                .background(
                                    theme.text.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                )
                                .padding(.horizontal, BayaanScale.ms(16))
                                .padding(.bottom, BayaanScale.ms(8))
                            }

                            if favoriteReciters.isEmpty {
                                CollectionEmptyStateView(
                                    title: CollectionCategoryKind.t(engine, "common:status.noResults", fallback: "No results found"),
                                    subtitle: CollectionCategoryKind.t(engine, "collection:searchModal.tryDifferent", fallback: "Try different keywords"),
                                    ignoresSafeArea: false
                                ) {
                                    CollectionProfileIconView(size: BayaanScale.ms(40), color: theme.textSecondary.opacity(0.65), filled: true)
                                }
                            } else {
                                LazyVStack(spacing: 0) {
                                    ForEach(favoriteReciters) { reciter in
                                        reciterRow(reciter)
                                    }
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
        .toolbar {
            if !collectionStore.favoriteReciterIds.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showSearchBar.toggle()
                        if !showSearchBar { searchQuery = "" }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(theme.text)
                    }
                    .accessibilityLabel(
                        CollectionCategoryKind.t(
                            engine,
                            "sheets:reciterPicker.searchPlaceholder",
                            fallback: "Search reciters...",
                            arFallback: "ابحث عن قارئ…",
                            language: language
                        )
                    )
                }
            }
        }
        .sheet(isPresented: sheetCoordinator == nil ? $showAddPicker : Binding<Bool>.constant(false)) {
            FavoriteRecitersPickerSheet(engine: engine, collectionStore: collectionStore)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_favorite_reciters_screen")
    }

    private func reciterRow(_ reciter: CatalogReciter) -> some View {
        let displayName = language == .ar ? (reciter.nameArabic ?? reciter.name) : reciter.name
        let rewayatSummary = M5Formatting.reciterRewayatSubtitle(
            reciter,
            engine: engine,
            language: language
        )

        let optionsPayload = CollectionOptionsPayload(
            title: displayName,
            subtitle: rewayatSummary,
            options: [
                CollectionOptionItem(
                    id: "remove",
                    label: CollectionCategoryKind.t(
                        engine,
                        "collection:favoriteRecitersScreen.removeFromFavorites",
                        fallback: "Remove from Favorites"
                    ),
                    systemImage: "person.badge.minus",
                    isDestructive: true
                ) {
                    collectionStore.toggleFavoriteReciter(reciter.id)
                },
            ]
        )
        let optionsModel = optionsPayload.buildMenuModel()

        return HStack(spacing: 0) {
            NavigationLink {
                ReciterDetailView(
                    reciter: reciter,
                    engine: engine,
                    player: player,
                    collectionStore: collectionStore,
                    downloadExecutor: downloadExecutor,
                    onOpenSurahInMushaf: { surahId in
                        onOpenVerse?(VerseKey(surah: surahId, ayah: 1))
                    }
                )
            } label: {
                HStack(spacing: BayaanScale.ms(12)) {
                    ReciterAvatarView(name: reciter.name, imageUrl: reciter.imageUrl, size: BayaanScale.ms(50))
                    VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                        Text(displayName)
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                        Text(rewayatSummary)
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .padding(.vertical, BayaanScale.ms(8))
                .padding(.leading, BayaanScale.ms(18))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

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
                accessibilityIdentifier: "favorite_reciter_options_\(reciter.id)",
                onPhoneFallback: sheetCoordinator != nil
                    ? { sheetCoordinator?.present(.collectionOptions(payload: optionsPayload)) }
                    : nil
            ) {
                Image(systemName: "ellipsis")
                    .font(.system(size: BayaanScale.ms(16), weight: .medium))
                    .foregroundStyle(theme.text)
                    .padding(BayaanScale.ms(10))
                    .contentShape(Rectangle())
            }
            .padding(.trailing, BayaanScale.ms(8))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("favorite_reciter_row_\(reciter.id)")
    }
}

// MARK: - Favorite Reciters Multi-Select Picker Sheet (`ReciterPickerSheet.tsx`)

public struct FavoriteRecitersPickerSheet: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let engine: any BayaanEngineProtocol
    @Bindable public var collectionStore: UserCollectionStore

    @State private var searchQuery: String = ""
    @State private var selectedIds: Set<String>

    public init(engine: any BayaanEngineProtocol, collectionStore: UserCollectionStore) {
        self.engine = engine
        self.collectionStore = collectionStore
        self._selectedIds = State(initialValue: collectionStore.favoriteReciterIds)
    }

    private var displayedReciters: [CatalogReciter] {
        let all = (try? engine.listRecitersSortedByName(arabic: language == .ar)) ?? []
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return all }
        if let ranked = try? engine.rankReciters(query: q, limit: 80, cancel: nil) {
            let map = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
            return ranked.compactMap { map[$0.reciterId] }
        }
        return all.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    public var body: some View {
        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            fixedHeightFraction: 0.85
        ) {
            VStack(spacing: 0) {
                HStack {
                    Button(
                        CollectionCategoryKind.t(
                            engine,
                            "common:actions.cancel",
                            fallback: "Cancel",
                            arFallback: "إلغاء",
                            language: language
                        )
                    ) { dismiss() }
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .frame(minWidth: BayaanScale.ms(60), alignment: .leading)

                    Spacer()

                    Text(
                        CollectionCategoryKind.t(
                            engine,
                            "sheets:favoriteReciters.title",
                            fallback: "Favorite Reciters",
                            arFallback: "القرّاء المفضّلون",
                            language: language
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(17), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer()

                    Button(
                        CollectionCategoryKind.t(
                            engine,
                            "common:actions.done",
                            fallback: "Done",
                            arFallback: "تم",
                            language: language
                        )
                    ) {
                        collectionStore.setFavoriteRecitersBatch(Array(selectedIds))
                        dismiss()
                    }
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .frame(minWidth: BayaanScale.ms(60), alignment: .trailing)
                    .accessibilityIdentifier("favorite_reciters_picker_done")
                }
                .padding(.horizontal, BayaanScale.ms(20))
                .padding(.vertical, BayaanScale.ms(14))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.text.opacity(0.06)).frame(height: 1)
                }

                // Search bar
                HStack(spacing: BayaanScale.ms(8)) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(theme.textSecondary)
                    TextField(
                        CollectionCategoryKind.t(
                            engine,
                            "sheets:reciterPicker.searchPlaceholder",
                            fallback: "Search reciters...",
                            arFallback: "ابحث عن قارئ…",
                            language: language
                        ),
                        text: $searchQuery
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                        .foregroundStyle(theme.text)
                        .accessibilityIdentifier("favorite_reciters_picker_search")
                    if !searchQuery.isEmpty {
                        Button { searchQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(theme.textSecondary)
                        }
                    }
                }
                .padding(.horizontal, BayaanScale.ms(12))
                .padding(.vertical, BayaanScale.ms(10))
                .background(
                    theme.text.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.vertical, BayaanScale.ms(10))

                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(displayedReciters) { rec in
                            let isSelected = selectedIds.contains(rec.id)
                            let displayName = language == .ar ? (rec.nameArabic ?? rec.name) : rec.name
                            Button {
                                if isSelected {
                                    selectedIds.remove(rec.id)
                                } else {
                                    selectedIds.insert(rec.id)
                                }
                            } label: {
                                HStack(spacing: BayaanScale.ms(12)) {
                                    ReciterAvatarView(name: rec.name, imageUrl: rec.imageUrl, size: BayaanScale.ms(46))
                                    Text(displayName)
                                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                        .foregroundStyle(theme.text)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: BayaanScale.ms(20)))
                                        .foregroundStyle(isSelected ? theme.readableAccent() : theme.textSecondary.opacity(0.4))
                                }
                                .padding(.horizontal, BayaanScale.ms(18))
                                .padding(.vertical, BayaanScale.ms(8))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, BayaanScale.ms(28))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("favorite_reciters_picker_sheet")
    }
}

// MARK: - 8. Loved Surahs Screen (`app/(tabs)/(c.collection)/collection/loved.tsx` + `LovedHeader.tsx`)

public struct CollectionLovedView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var showUnloveAllConfirm: Bool = false
    @State private var selectPlaylistTrack: PlaylistTrackItem?
    @State private var shareURLItem: String?
    @State private var navigateToReciter: CatalogReciter?
    @State private var surahInfoTarget: SurahMeta?

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenVerse: ((VerseKey) -> Void)? = nil
    ) {
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onOpenVerse = onOpenVerse
    }

    private var titleText: String {
        CollectionCategoryKind.t(engine, "collection:collectionScreen.loved", fallback: "Loved")
    }

    private func isAllDownloaded(_ tracks: [LovedTrack]) -> Bool {
        !tracks.isEmpty && tracks.allSatisfy { track in
            downloadExecutor.localSurahAudioURLIfDownloaded(
                reciterId: track.reciterId,
                rewayatId: track.rewayahId.isEmpty ? nil : track.rewayahId,
                surah: track.surahId
            ) != nil
        }
    }

    private var headerOptionsModel: OptionsMenuModel {
        let downloadable = collectionStore.listedLovedTracks.filter { $0.userRecitationId == nil }
        let allDownloaded = isAllDownloaded(downloadable)
        return CollectionOptionsPayload(
            title: titleText,
            subtitle: collectionSurahCountLabel(count: collectionStore.lovedTracks.count, engine: engine),
            options: [
                CollectionOptionItem(
                    id: "download_all",
                    label: allDownloaded
                        ? CollectionCategoryKind.t(engine, "collection:lovedScreen.allDownloaded", fallback: "All Downloaded")
                        : CollectionCategoryKind.t(engine, "collection:lovedScreen.downloadAll", fallback: "Download All"),
                    systemImage: "arrow.down.circle",
                    isDisabled: allDownloaded || downloadable.isEmpty
                ) {
                    for track in downloadable {
                        _ = try? downloadExecutor.downloadSurah(
                            reciterId: track.reciterId,
                            rewayatId: track.rewayahId.isEmpty ? nil : track.rewayahId,
                            surah: track.surahId,
                            isBatch: true
                        )
                    }
                },
                CollectionOptionItem(
                    id: "unlove_all",
                    label: CollectionCategoryKind.t(engine, "collection:lovedScreen.unloveAll", fallback: "Unlove All Surahs"),
                    systemImage: "heart",
                    isDestructive: true
                ) {
                    showUnloveAllConfirm = true
                },
            ]
        ).buildMenuModel()
    }

    public var body: some View {
        Group {
            if collectionStore.lovedTracks.isEmpty {
                CollectionMaxWidthContainer {
                    CollectionEmptyStateView(
                        title: CollectionCategoryKind.t(
                            engine,
                            "collection:collectionScreen.empty.loved",
                            fallback: "No loved surahs yet"
                        ),
                        subtitle: CollectionCategoryKind.t(
                            engine,
                            "collection:lovedScreen.emptySubtitle",
                            fallback: "Love surahs to see them here"
                        )
                    ) {
                        BayaanIconView(.heart, size: BayaanScale.ms(48), color: theme.textSecondary, filled: true)
                    }
                    .accessibilityIdentifier("collection_loved_empty")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
            } else {
                let listedTracks = collectionStore.listedLovedTracks
                ScrollView(.vertical, showsIndicators: false) {
                    CollectionMaxWidthContainer {
                        VStack(spacing: 0) {
                            CollectionHeroHeader(
                                title: titleText,
                                subtitle: collectionSurahCountLabel(count: collectionStore.lovedTracks.count, engine: engine),
                                optionsMenuModel: headerOptionsModel,
                                onPlayAll: { playLovedQueue(listedTracks) },
                                onShuffle: { playLovedQueue(listedTracks.shuffled()) },
                                actionsDisabled: listedTracks.isEmpty
                            ) {
                                BayaanIconView(.heart, size: BayaanScale.ms(30), color: theme.text, filled: true)
                            }

                            LazyVStack(spacing: 0) {
                                ForEach(listedTracks) { track in
                                    lovedTrackRow(track, listedTracks: listedTracks)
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
        .sheet(item: sheetCoordinator == nil ? $selectPlaylistTrack : Binding<PlaylistTrackItem?>.constant(nil)) { track in
            SelectPlaylistSheetView(engine: engine, collectionStore: collectionStore, track: track)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        .sheet(item: sheetCoordinator == nil ? $surahInfoTarget : Binding<SurahMeta?>.constant(nil)) { surah in
            CollectionSurahInfoSheetView(surah: surah, onOpenInMushaf: onOpenVerse)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        #if os(iOS)
        .sheet(
            isPresented: Binding(
                get: { shareURLItem != nil },
                set: { if !$0 { shareURLItem = nil } }
            )
        ) {
            if let raw = shareURLItem, let url = URL(string: raw) {
                CollectionActivityShareSheet(items: [url])
            }
        }
        #endif
        .navigationDestination(item: $navigateToReciter) { reciter in
            ReciterDetailView(
                reciter: reciter,
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                onOpenSurahInMushaf: { surahId in
                    onOpenVerse?(VerseKey(surah: surahId, ayah: 1))
                }
            )
        }
        .confirmationDialog(
            CollectionCategoryKind.t(
                engine,
                "collection:lovedScreen.unloveAllTitle",
                fallback: "Unlove All Surahs?",
                arFallback: "إزالة كل السور المحبّبة؟",
                language: language
            ),
            isPresented: $showUnloveAllConfirm,
            titleVisibility: .visible
        ) {
            Button(
                CollectionCategoryKind.t(
                    engine,
                    "collection:lovedScreen.unloveAll",
                    fallback: "Unlove All Surahs",
                    arFallback: "إزالة كل السور المحبّبة",
                    language: language
                ),
                role: .destructive
            ) {
                collectionStore.clearAllLovedSurahs()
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
                CollectionCategoryKind.t(
                    engine,
                    "collection:lovedScreen.unloveAllConfirm",
                    fallback: "This removes every surah from your Loved list. This can't be undone.",
                    arFallback: "سيؤدي هذا إلى إزالة جميع السور من قائمة المحبّبة. لا يمكن التراجع عن ذلك.",
                    language: language
                )
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_loved_screen")
    }

    private func lovedTrackRow(_ track: LovedTrack, listedTracks: [LovedTrack]) -> some View {
        let reciter = try? engine.reciter(id: track.reciterId)
        let isUpload = track.userRecitationId != nil
        let uploadTitle = track.userRecitationId.flatMap {
            collectionStore.displayTitle(forUploadId: $0, language: language)
        }
        let surahMeta = try? engine.surah(number: track.surahId)
        let stream = isUpload ? nil : reciter.flatMap {
            UserCollectionStore.playableStream(in: $0, rewayatId: track.rewayahId, surah: track.surahId)
        }
        let playableRewayahId = stream?.id ?? (track.rewayahId.isEmpty ? nil : track.rewayahId)
        let activeDownload = isUpload ? nil : downloadExecutor.activeSurahTask(
            reciterId: track.reciterId,
            rewayatId: playableRewayahId,
            surah: track.surahId
        )
        let isDownloaded = !isUpload && downloadExecutor.localSurahAudioURLIfDownloaded(
            reciterId: track.reciterId,
            rewayatId: track.rewayahId.isEmpty ? nil : track.rewayahId,
            surah: track.surahId
        ) != nil
        let isCurrent: Bool = {
            if let uploadId = track.userRecitationId {
                return player.currentTrackSummary?.id == "upload-\(uploadId)"
            }
            return player.currentTrackSummary?.id.hasPrefix("upload-") != true
                && player.currentTrackSummary?.surah == track.surahId
                && player.currentTrackSummary?.reciterId == track.reciterId
        }()

        var options: [CollectionOptionItem] = [
            CollectionOptionItem(
                id: "unlove",
                label: CollectionCategoryKind.t(engine, "sheets:options.removeFromLoved", fallback: "Remove from Loved"),
                systemImage: "heart.fill",
                isDestructive: false
            ) {
                collectionStore.toggleLovedTrack(track)
            },
        ]
        if !isUpload && !track.reciterId.isEmpty {
            options.append(
                CollectionOptionItem(
                    id: "download",
                    label: savedRowDownloadLabel(
                        isDownloaded: isDownloaded,
                        activeDownload: activeDownload,
                        engine: engine,
                        language: language
                    ),
                    systemImage: isDownloaded ? "checkmark.circle" : "arrow.down.circle",
                    isDisabled: isDownloaded || activeDownload != nil
                ) {
                    _ = try? downloadExecutor.downloadSurah(
                        reciterId: track.reciterId,
                        rewayatId: track.rewayahId.isEmpty ? nil : track.rewayahId,
                        surah: track.surahId
                    )
                }
            )
        }
        options.append(
            CollectionOptionItem(
                id: "queue",
                label: CollectionCategoryKind.t(engine, "sheets:options.addToQueue", fallback: "Add to Queue"),
                systemImage: "text.badge.plus",
                isDisabled: isUpload && uploadTitle == nil
            ) {
                guard let queued = collectionStore.audioTrack(for: track) else { return }
                player.addToQueue([queued], source: .main)
            }
        )
        options.append(
            CollectionOptionItem(
                id: "collection",
                label: CollectionCategoryKind.t(engine, "sheets:options.addToCollection", fallback: "Add to Collection"),
                systemImage: "plus.circle"
            ) {
                let item = PlaylistTrackItem(
                    surahId: track.surahId,
                    surahName: track.surahName,
                    reciterId: track.reciterId,
                    reciterName: track.reciterName,
                    rewayahId: playableRewayahId ?? "",
                    audioUrl: track.audioUrl,
                    userRecitationId: track.userRecitationId
                )
                if let sheetCoordinator {
                    sheetCoordinator.present(.selectPlaylist(track: item), replaceActive: true)
                } else {
                    selectPlaylistTrack = item
                }
            }
        )
        if let rec = reciter, !isUpload {
            options.append(
                CollectionOptionItem(
                    id: "share",
                    label: CollectionCategoryKind.t(engine, "common:actions.share", fallback: "Share"),
                    systemImage: "square.and.arrow.up"
                ) {
                    shareURLItem = engine.shareRecitationUrl(
                        reciterSlug: rec.slug,
                        surahNum: track.surahId,
                        rewayahId: playableRewayahId,
                        timestampSec: nil
                    )
                }
            )
            options.append(
                CollectionOptionItem(
                    id: "reciter",
                    label: CollectionCategoryKind.t(engine, "sheets:options.goToReciter", fallback: "Go to Reciter"),
                    systemImage: "person"
                ) {
                    navigateToReciter = rec
                }
            )
        }

        if let surahMeta {
            options.append(
                CollectionOptionItem(
                    id: "surah_info",
                    label: CollectionCategoryKind.t(engine, "sheets:options.learnAboutSurah", fallback: "Learn About Surah"),
                    systemImage: "info.circle"
                ) {
                    if let sheetCoordinator {
                        sheetCoordinator.present(
                            .surahOptions(
                                model: OptionsMenuModel(title: surahMeta.name, entries: [], onSelect: { _ in }),
                                surahInfo: surahMeta,
                                showInfoInitially: true
                            ),
                            replaceActive: true
                        )
                    } else {
                        surahInfoTarget = surahMeta
                    }
                }
            )
        }

        let displaySurahName: String = {
            if isUpload {
                return uploadTitle ?? track.surahName
            }
            return surahMeta.map { M5Formatting.surahDisplayName($0, language: language) } ?? track.surahName
        }()
        let displayReciterName: String = {
            if !isUpload, let rec = reciter {
                return language == .ar ? (rec.nameArabic ?? rec.name) : rec.name
            }
            return track.reciterName
        }()

        let menu = CollectionOptionsPayload(
            title: displaySurahName,
            subtitle: displayReciterName,
            options: options
        ).buildMenuModel()

        return CollectionTrackRow(
            surahId: track.surahId,
            surahName: displaySurahName,
            reciterId: track.reciterId,
            reciterSlug: reciter?.slug,
            reciterName: displayReciterName,
            reciterImageUrl: reciter?.imageUrl,
            rewayatLabel: savedRowRewayahLabel(isUpload: isUpload, stream: stream, engine: engine, language: language),
            isDownloaded: isDownloaded,
            isDownloading: activeDownload != nil,
            downloadProgress: activeDownload?.progress ?? 0,
            isCurrentTrack: isCurrent,
            isPlaying: isCurrent && player.isActivelyPlaying,
            optionsMenuModel: menu,
            accessibilityId: "collection_loved_row_\(track.id)"
        ) {
            playLovedQueue(listedTracks, startingAt: track.id)
        }
    }

    private func playLovedQueue(_ list: [LovedTrack], startingAt trackId: String? = nil) {
        guard let queue = UserCollectionStore.playbackQueue(list, startingAt: trackId, track: { track in
            collectionStore.audioTrack(for: track)
        }) else { return }
        player.loadQueue(
            source: .main,
            tracks: queue.tracks,
            startIndex: UInt32(queue.startIndex),
            autoPlay: true,
            allowAutoResume: false
        )
    }
}

// MARK: - Playlist and Loved row helpers

private extension BayaanDownloadExecutor {
    /// The unfinished download of a surah. Task ids always hold the stream id, so pass the resolved one.
    func activeSurahTask(reciterId: String, rewayatId: String?, surah: UInt16) -> DownloadStatusModel? {
        tasks.values.first {
            ($0.state == .downloading || $0.state == .pending || $0.state == .verifying)
                && Self.matchesSurahTask($0, reciterId: reciterId, rewayatId: rewayatId, surah: surah)
        }
    }
}

@MainActor
private func savedRowDownloadLabel(
    isDownloaded: Bool,
    activeDownload: DownloadStatusModel?,
    engine: any BayaanEngineProtocol,
    language: LanguageCode
) -> String {
    if let activeDownload {
        let percent = Int((activeDownload.progress * 100).rounded())
        return CollectionCategoryKind.tWith(
            engine,
            "sheets:options.downloading",
            params: [TranslationParam(key: "percent", value: "\(percent)")],
            fallback: "Downloading {{percent}}%",
            arFallback: "جارٍ التنزيل {{percent}}٪",
            language: language
        )
    }
    return isDownloaded
        ? CollectionCategoryKind.t(engine, "sheets:options.downloaded", fallback: "Downloaded")
        : CollectionCategoryKind.t(engine, "common:actions.download", fallback: "Download")
}

@MainActor
private func savedRowRewayahLabel(
    isUpload: Bool,
    stream: CatalogRewayatStream?,
    engine: any BayaanEngineProtocol,
    language: LanguageCode
) -> String? {
    if isUpload {
        return CollectionCategoryKind.t(
            engine,
            "sheets:uploads.uploadedAudio",
            fallback: "Uploaded Audio",
            arFallback: "مقطع صوتي مرفوع",
            language: language
        )
    }
    return stream.map { collectionRewayatRowLabel($0, engine: engine, language: language) }
}
