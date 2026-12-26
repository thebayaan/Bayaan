import BayaanCoreModels
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

extension ReciterDetailView {
    // MARK: - Tab 0: `UploadsTabContent` (`UploadsTabContent.tsx` 1:1)

    @ViewBuilder
    func uploadsTabContent(isTablet: Bool, inSearch: Bool) -> some View {
        let uploads = inSearch ? searchedUploads : allReciterUploads

        VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
            // `Add Recitation` Button
            Button {
                guard swipeTapGuard.allowsTap() else { return }
                showUploadFileImporter = true
            } label: {
                HStack(spacing: BayaanScale.ms(8)) {
                    if isImportingUploads {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        M5FeatherIconView(.plus, size: BayaanScale.ms(16), color: theme.text)
                    }
                    Text(
                        BayaanLocalizedText.t(
                            engine,
                            "player:uploads.addRecitation",
                            language: language,
                            en: "Add Recitation",
                            ar: "إضافة تلاوة"
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                }
                .frame(maxWidth: .infinity)
                .frame(height: BayaanScale.ms(44))
                .background(
                    theme.text.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        .stroke(theme.text.opacity(0.10), lineWidth: 1)
                )
            }
            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.98))
            .disabled(isImportingUploads)
            .padding(.horizontal, BayaanScale.ms(16))
            .accessibilityIdentifier("reciter_uploads_add_button")

            if uploads.isEmpty && !allReciterUploads.isEmpty {
                // Only a search hides uploads.
                uploadsNoResults
            } else if uploads.isEmpty {
                VStack(spacing: BayaanScale.ms(8)) {
                    M5FeatherIconView(.music, size: BayaanScale.ms(32), color: theme.textSecondary.opacity(0.30))
                    Text(
                        BayaanLocalizedText.t(
                            engine,
                            "player:uploads.emptyTitle",
                            language: language,
                            en: "No uploads yet",
                            ar: "لا توجد تلاوات مرفوعة بعد"
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                        .foregroundStyle(theme.textSecondary)
                    Text(
                        BayaanLocalizedText.t(
                            engine,
                            "player:uploads.emptySubtitle",
                            language: language,
                            en: "Upload recitations to see them here",
                            ar: "ارفع تلاواتك لتظهر هنا"
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary.opacity(0.7))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, BayaanScale.ms(28))
                .padding(.vertical, BayaanScale.ms(48))
                .accessibilityIdentifier("reciter_uploads_empty")
            } else if viewMode == .card {
                let cols: [GridItem] = isTablet
                    ? [GridItem(.adaptive(minimum: BayaanScale.ms(150)), spacing: BayaanScale.ms(12))]
                    : [
                        GridItem(.flexible(), spacing: BayaanScale.ms(12)),
                        GridItem(.flexible(), spacing: BayaanScale.ms(12)),
                    ]
                LazyVGrid(columns: cols, spacing: BayaanScale.ms(12)) {
                    ForEach(uploads) { upload in
                        uploadCardTile(upload, allUploads: uploads)
                    }
                }
                .padding(.horizontal, BayaanScale.ms(16))
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(uploads) { upload in
                        uploadListRow(upload, allUploads: uploads)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reciter_uploads_tab_content")
    }

    private var uploadsNoResults: some View {
        Text(
            BayaanLocalizedText.t(
                engine,
                "common:status.noResults",
                language: language,
                en: "No results found",
                ar: "لا توجد نتائج"
            )
        )
        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
        .foregroundStyle(theme.textSecondary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, BayaanScale.ms(48))
    }

    private func uploadListRow(_ upload: UserAudioUpload, allUploads: [UserAudioUpload]) -> some View {
        ReciterUploadRowView(
            upload: upload,
            displayTitle: uploadDisplayTitle(upload),
            isLoved: isUploadLoved(upload),
            engine: engine,
            player: player,
            menu: uploadOptionsMenu(upload, allUploads: allUploads),
            onPlay: { playFromTap { playUpload(upload, in: allUploads) } },
            onPhoneOptions: sheetCoordinator == nil
                ? nil
                : { presentUploadOptions(upload, allUploads: allUploads) }
        )
    }

    private func uploadCardTile(_ upload: UserAudioUpload, allUploads: [UserAudioUpload]) -> some View {
        ReciterUploadCardView(
            upload: upload,
            displayTitle: uploadDisplayTitle(upload),
            engine: engine,
            player: player,
            menu: uploadOptionsMenu(upload, allUploads: allUploads),
            onPlay: { playFromTap { playUpload(upload, in: allUploads) } }
        )
    }

    private func uploadSurah(_ upload: UserAudioUpload) -> SurahMeta? {
        upload.surahId.flatMap { surahById[$0] }
    }

    func uploadDisplayTitle(_ upload: UserAudioUpload) -> String {
        collectionStore.displayTitle(for: upload, language: language)
    }

    func isUploadLoved(_ upload: UserAudioUpload) -> Bool {
        guard let surahId = upload.surahId else { return false }
        return collectionStore.isLovedRecitation(
            surahNumber: surahId,
            reciterId: resolvedReciter.id,
            rewayatId: nil,
            userRecitationId: upload.id
        )
    }

    // MARK: - Upload Options

    private func uploadOptionsMenu(
        _ upload: UserAudioUpload,
        allUploads: [UserAudioUpload],
        inSheet: Bool = false
    ) -> OptionsMenuModel {
        CollectionOptionsPayload(
            title: uploadDisplayTitle(upload),
            subtitle: reciterDisplayName,
            options: ReciterUploadOptions.items(
                hasSurah: uploadSurah(upload) != nil,
                isLoved: isUploadLoved(upload),
                engine: engine,
                language: language,
                perform: { performUploadAction($0, on: upload, allUploads: allUploads, inSheet: inSheet) }
            )
        ).buildMenuModel()
    }

    private func presentUploadOptions(_ upload: UserAudioUpload, allUploads: [UserAudioUpload]) {
        pendingDeleteUpload = nil
        sheetCoordinator?.present(
            .uploadOptions(model: uploadOptionsMenu(upload, allUploads: allUploads, inSheet: true)),
            onDismiss: {
                guard let pending = pendingDeleteUpload else { return }
                pendingDeleteUpload = nil
                deletingUpload = pending
            }
        )
    }

    private func performUploadAction(
        _ action: ReciterUploadAction,
        on upload: UserAudioUpload,
        allUploads: [UserAudioUpload],
        inSheet: Bool
    ) {
        switch action {
        case .play:
            playUpload(upload, in: allUploads)
        case .organize:
            presentOrganizeUpload(upload)
        case .queue:
            player.addToQueue([uploadTrack(upload)], source: .main)
        case .love:
            guard let surahId = upload.surahId else { return }
            _ = collectionStore.toggleLovedRecitation(
                surahNumber: surahId,
                reciterId: resolvedReciter.id,
                rewayatId: nil,
                userRecitationId: upload.id
            )
        case .collection:
            presentSelectPlaylist(for: upload)
        case .surahInfo:
            guard let surah = uploadSurah(upload) else { return }
            presentSurahInfo(surah, title: uploadDisplayTitle(upload))
        case .delete:
            // UIKit drops a dialog presented while the options sheet is still closing. The coordinator
            // can't tell: its `activeSheet` is already nil by the time the sheet reports the choice.
            if inSheet {
                pendingDeleteUpload = upload
            } else {
                deletingUpload = upload
            }
        }
    }

    private func presentSelectPlaylist(for upload: UserAudioUpload) {
        guard let surahId = upload.surahId else { return }
        presentSelectPlaylist(
            PlaylistTrackItem(
                surahId: surahId,
                surahName: uploadDisplayTitle(upload),
                reciterId: resolvedReciter.id,
                reciterName: reciterDisplayName,
                rewayahId: "",
                audioUrl: collectionStore.localURL(for: upload).absoluteString,
                userRecitationId: upload.id
            )
        )
    }

    func presentSelectPlaylist(_ track: PlaylistTrackItem) {
        if let sheetCoordinator {
            sheetCoordinator.present(.selectPlaylist(track: track), replaceActive: true)
        } else {
            selectPlaylistTrack = track
        }
    }

    func presentSurahInfo(_ surah: SurahMeta, title: String) {
        if let sheetCoordinator {
            sheetCoordinator.present(
                .surahOptions(
                    model: OptionsMenuModel(title: title, entries: [], onSelect: { _ in }),
                    surahInfo: surah,
                    showInfoInitially: true
                ),
                replaceActive: true
            )
        } else {
            surahInfoTarget = surah
        }
    }

    private func deleteUpload(_ upload: UserAudioUpload) {
        let path = collectionStore.localURL(for: upload).path
        _ = collectionStore.deleteUploadsCascade(ids: [upload.id])
        player.purgeDeletedUploads(uploadIds: [upload.id], filePaths: [path])
    }

    var uploadPresentations: ReciterUploadPresentationsModifier {
        ReciterUploadPresentationsModifier(
            engine: engine,
            collectionStore: collectionStore,
            onOpenSurahInMushaf: onOpenSurahInMushaf,
            displayTitle: { uploadDisplayTitle($0) },
            onDelete: { deleteUpload($0) },
            deletingUpload: $deletingUpload,
            selectPlaylistTrack: $selectPlaylistTrack,
            surahInfoTarget: $surahInfoTarget
        )
    }
}
