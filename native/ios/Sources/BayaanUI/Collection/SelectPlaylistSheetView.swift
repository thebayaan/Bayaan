import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - 3. Select Playlist Sheet (`components/sheets/SelectPlaylistSheet.tsx`)

public struct SelectPlaylistSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @State private var viewActions = BayaanViewActions()

    public let engine: any BayaanEngineProtocol
    @Bindable public var collectionStore: UserCollectionStore
    public let track: PlaylistTrackItem

    private enum SaveError {
        case addFailed
        case createFailed
    }

    private enum CreateOutcome {
        case saved
        case failed
    }

    @State private var showCreatePlaylist: Bool = false
    @State private var createOutcome: CreateOutcome?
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

    /// Runs once the create sheet has closed: a cancelled sheet leaves this one open.
    private func finishCreate() {
        let outcome = createOutcome
        createOutcome = nil
        switch outcome {
        case .saved: dismiss()
        case .failed: saveError = .createFailed
        case nil: break
        }
    }

    private var surahHeader: some View {
        let surah = try? engine.surah(number: track.surahId)
        let name = surah.map { M5Formatting.surahDisplayName($0, language: language) } ?? track.surahName
        let meaning = surah.flatMap { M5Formatting.surahMeaning($0, language: language) }
        return VStack(spacing: BayaanScale.ms(2)) {
            Text(name)
                .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                .foregroundStyle(theme.text)
            if let meaning {
                Text(meaning)
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                    .foregroundStyle(theme.textTertiary)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.bottom, BayaanScale.ms(6))
    }

    private var lovedTile: some View {
        let tint = isLoved ? Color(bayaanHex: "#FF6B6B") : theme.text
        return ZStack {
            RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                .fill(tint.opacity(isLoved ? 0.15 : 0.08))
                .frame(width: BayaanScale.ms(46), height: BayaanScale.ms(46))
            BayaanIconView(.heart, size: BayaanScale.ms(22), color: tint, filled: isLoved)
        }
    }

    @ViewBuilder
    private var playlistsHeading: some View {
        if collectionStore.playlists.isEmpty {
            VStack(spacing: BayaanScale.ms(12)) {
                BayaanIconView(.playlist, size: BayaanScale.ms(40), color: theme.textSecondary)
                Text(
                    CollectionCategoryKind.t(
                        engine,
                        "sheets:selectPlaylist.empty",
                        fallback: "No playlists yet. Create your first playlist above!",
                        arFallback: "لا توجد قوائم تشغيل بعد. أنشئ أول قائمة من الأعلى!",
                        language: language
                    )
                )
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.vertical, BayaanScale.ms(24))
        } else {
            Text(
                CollectionCategoryKind.t(
                    engine,
                    "sheets:selectPlaylist.yourPlaylists",
                    fallback: "Your Playlists",
                    arFallback: "قوائم التشغيل",
                    language: language
                )
            )
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                .foregroundStyle(theme.textSecondary)
                .textCase(.uppercase)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.top, BayaanScale.ms(6))
        }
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
                        surahHeader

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
                                lovedTile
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
                            .contentShape(Rectangle())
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
                            showCreatePlaylist = true
                        }

                        playlistsHeading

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
        .unlessExperiment("nested") { view in
        if BayaanExperiment.has("leaf") {
        view.bayaanNestedSheet(isPresented: $showCreatePlaylist, onDismiss: { finishCreate() }) {
            CreatePlaylistSheetView(
                engine: engine,
                isEditMode: false,
                initialColorHex: collectionStore.nextPlaylistColorHex()
            ) { name, colorHex in
                createOutcome = createPlaylistWithTrack(name: name, colorHex: colorHex) ? .saved : .failed
            }
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .alert(saveErrorTitle, isPresented: isShowingSaveError) {
            Button(CollectionCategoryKind.t(engine, "common:actions.ok", fallback: "OK", language: language), role: .cancel) {}
        } message: {
            Text(saveErrorMessage)
        }
        } else {
        view.sheet(isPresented: $showCreatePlaylist, onDismiss: { finishCreate() }) {
            CreatePlaylistSheetView(
                engine: engine,
                isEditMode: false,
                initialColorHex: collectionStore.nextPlaylistColorHex()
            ) { name, colorHex in
                createOutcome = createPlaylistWithTrack(name: name, colorHex: colorHex) ? .saved : .failed
            }
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .alert(saveErrorTitle, isPresented: isShowingSaveError) {
            Button(CollectionCategoryKind.t(engine, "common:actions.ok", fallback: "OK", language: language), role: .cancel) {}
        } message: {
            Text(saveErrorMessage)
        }
        }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("select_playlist_sheet")
    }
}
