import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Add To Playlist Picker Sheet (Backed by Rust UserDb Playlists)

public struct HomeAddToPlaylistRequest: Identifiable, Hashable, Sendable {
    public let id: String
    public let surahId: UInt16
    public let reciterId: String
    public let rewayatId: String?
    public let userRecitationId: String?
    public let displayTitle: String

    public init(
        id: String = UUID().uuidString,
        surahId: UInt16,
        reciterId: String,
        rewayatId: String?,
        userRecitationId: String?,
        displayTitle: String
    ) {
        self.id = id
        self.surahId = surahId
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.userRecitationId = userRecitationId
        self.displayTitle = displayTitle
    }
}

public struct HomeAddToPlaylistSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let request: HomeAddToPlaylistRequest
    public let engine: any BayaanEngineProtocol
    public let onAdded: (String) -> Void

    @State private var playlists: [UserPlaylistRecord] = []
    @State private var newPlaylistName: String = ""
    @State private var errorMessage: String?

    public init(
        request: HomeAddToPlaylistRequest,
        engine: any BayaanEngineProtocol,
        onAdded: @escaping (String) -> Void = { _ in }
    ) {
        self.request = request
        self.engine = engine
        self.onAdded = onAdded
    }

    public var body: some View {
        let addToPlaylistTitle = BayaanLocalizedText.t(
            engine,
            "collection:collectionScreen.addToCollection",
            language: language,
            en: "Add to Collection",
            ar: "إضافة إلى مكتبتي"
        )
        let newPlaylistPlaceholder = BayaanLocalizedText.t(
            engine,
            "sheets:createPlaylist.nameLabel",
            language: language,
            en: "Playlist Name",
            ar: "اسم قائمة التشغيل"
        )
        let createButtonLabel = BayaanLocalizedText.t(
            engine,
            "common:actions.create",
            language: language,
            en: "Create",
            ar: "إنشاء"
        )

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            dismissAccessibilityIdentifier: "home_add_to_playlist_dismiss"
        ) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                    Text(addToPlaylistTitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                    Text(request.displayTitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, BayaanScale.ms(18))

                HStack(spacing: BayaanScale.ms(8)) {
                    TextField(newPlaylistPlaceholder, text: $newPlaylistName)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                        .padding(.horizontal, BayaanScale.ms(12))
                        .padding(.vertical, BayaanScale.ms(10))
                        .background(theme.text.opacity(0.06), in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))

                    Button(createButtonLabel) {
                        createAndAdd()
                    }
                    .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: language))
                    .foregroundStyle(.white)
                    .padding(.horizontal, BayaanScale.ms(14))
                    .padding(.vertical, BayaanScale.ms(10))
                    .background(theme.primary, in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous))
                    .buttonStyle(.plain)
                    .disabled(newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, BayaanScale.ms(16))

                if let errorMessage {
                    Text(errorMessage)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                        .foregroundStyle(theme.error)
                        .padding(.horizontal, BayaanScale.ms(18))
                }

                if !playlists.isEmpty {
                    ScrollView {
                        BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                            ForEach(Array(playlists.enumerated()), id: \.element.id) { idx, playlist in
                                let itemCount = Int(playlist.itemCount)
                                let formattedItemCount = engine.formatNumber(Int64(itemCount))
                                let surahCountText = BayaanLocalizedText.tPlural(
                                    engine,
                                    "common:counts.surahs",
                                    count: Int64(itemCount),
                                    params: [TranslationParam(key: "count", value: formattedItemCount)],
                                    language: language,
                                    en: itemCount == 1 ? "1 surah" : "\(itemCount) surahs",
                                    ar: itemCount == 0 ? "لا توجد سور" : (itemCount == 1 ? "سورة واحدة" : "\(itemCount) سورة")
                                )
                                Button {
                                    addTrack(to: playlist)
                                } label: {
                                    HStack(spacing: BayaanScale.ms(12)) {
                                        Circle()
                                            .fill(Color(bayaanHex: playlist.color).opacity(0.18))
                                            .frame(width: BayaanScale.ms(32), height: BayaanScale.ms(32))
                                            .overlay {
                                                BayaanIconView(.playlist, size: BayaanScale.ms(15), color: Color(bayaanHex: playlist.color))
                                            }
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(playlist.name)
                                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                                .foregroundStyle(theme.text)
                                            Text(surahCountText)
                                                .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: language))
                                                .foregroundStyle(theme.textSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "plus.circle")
                                            .foregroundStyle(theme.textSecondary)
                                    }
                                    .padding(.horizontal, BayaanScale.ms(14))
                                    .padding(.vertical, BayaanScale.ms(11))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if idx < playlists.count - 1 {
                                    BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                                }
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(16))
                    }
                    .frame(maxHeight: 280)
                }
            }
            .padding(.bottom, BayaanScale.ms(20))
        }
        .onAppear {
            playlists = (try? engine.listPlaylists()) ?? []
        }
    }

    private func createAndAdd() {
        errorMessage = nil
        do {
            let validName = try engine.validatePlaylistName(newPlaylistName)
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let color = engine.pickNextPlaylistColor(existingColors: playlists.map(\.color))
            let created = UserPlaylistRecord(
                id: UUID().uuidString,
                name: validName,
                description: nil,
                color: color,
                createdAtMs: nowMs,
                updatedAtMs: nowMs,
                itemCount: 0
            )
            try engine.createPlaylist(created)
            BayaanAnalytics.track(.playlistModified(.create, trackCount: 0))
            addTrack(to: created)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func addTrack(to playlist: UserPlaylistRecord) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let existingCount = (try? engine.listPlaylistTracks(playlistId: playlist.id).count) ?? Int(playlist.itemCount)
        let track = PlaylistTrackRecord(
            id: UUID().uuidString,
            playlistId: playlist.id,
            surahNumber: request.surahId,
            reciterId: request.reciterId,
            rewayatId: request.rewayatId,
            userRecitationId: request.userRecitationId,
            orderIndex: UInt32(existingCount),
            addedAtMs: nowMs
        )
        if (try? engine.addPlaylistTrackDedup(track, nowMs: nowMs)) == true {
            BayaanAnalytics.track(.playlistModified(.addTrack, trackCount: existingCount + 1))
        }
        onAdded(playlist.id)
        dismiss()
    }
}
