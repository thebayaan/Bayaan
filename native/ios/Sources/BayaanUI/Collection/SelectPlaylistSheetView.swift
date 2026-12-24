import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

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
                                        Text(playlistRowSubtitle(count: playlist.items.count, engine: engine, language: language))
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
