import BayaanCoreModels
import SwiftUI

extension FullPlayerView {
    var playerOptionsPayload: PlayerOptionsPayload {
        playerOptionsPayload(for: currentTrack, surah: currentSurahMeta)
    }

    /// The options of `track`, whatever plays by the time one is chosen.
    func playerOptionsPayload(for track: AudioTrack?, surah: SurahMeta?) -> PlayerOptionsPayload {
        let hasSurahControls = Self.supportsSurahControls(track)
        let isUpload = (track?.localPath != nil && track?.id.hasPrefix("upload-") == true && track?.source != .adhkar)
        let isLoved = track.map { player.isTrackLoved($0) } ?? false
        let isDownloaded: Bool = {
            guard let track, !isUpload, track.source != .adhkar else { return false }
            // The queue keeps the path after the download is removed.
            if let local = track.localPath, FileManager.default.fileExists(atPath: local) { return true }
            if let s = track.surah, let rid = track.reciterId, !rid.isEmpty {
                if let executor = player.downloadExecutor,
                   executor.localSurahAudioURLIfDownloaded(reciterId: rid, rewayatId: track.rewayahId, surah: s) != nil {
                    return true
                }
                return BayaanAudioURLResolver.resolveOfflineSurahURL(
                    surah: s,
                    reciterId: rid,
                    rewayatId: track.rewayahId,
                    unkeyedRewayatId: (try? player.engine.reciter(id: rid))?.rewayat.first?.id
                ) != nil
            }
            return false
        }()

        let activeDownloadTask: DownloadStatusModel? = {
            guard let track, !isUpload, track.source != .adhkar,
                  let surahNum = track.surah,
                  let rid = track.reciterId, !rid.isEmpty,
                  let executor = player.downloadExecutor
            else { return nil }
            return executor.tasks.values.first {
                BayaanDownloadExecutor.matchesSurahTask($0, reciterId: rid, rewayatId: track.rewayahId, surah: surahNum)
                    && ($0.state == .downloading || $0.state == .pending || $0.state == .verifying)
            }
        }()

        let addToCollectionHandler: (() -> Void)? = if surah == nil {
            nil
        } else if let cb = onAddToCollection {
            {
                if let track { cb(track) }
            }
        } else if let sheetCoordinator {
            {
                if let track, let surahNum = track.surah {
                    let item = PlaylistTrackItem(
                        surahId: surahNum,
                        surahName: track.title,
                        reciterId: track.reciterId ?? "",
                        reciterName: track.artist,
                        rewayahId: track.rewayahId ?? "",
                        audioUrl: track.url,
                        userRecitationId: isUpload ? track.id.replacingOccurrences(of: "upload-", with: "") : nil
                    )
                    sheetCoordinator.present(.selectPlaylist(track: item), replaceActive: true)
                }
            }
        } else {
            nil
        }

        let goToReciterHandler: (() -> Void)? = if openableReciterId(of: track) != nil {
            {
                if let rid = track?.reciterId, let onGoToReciter {
                    closePlayer()
                    onGoToReciter(rid)
                } else {
                    presentPlayerSheet(.reciterSwitcher, replaceActive: true)
                }
            }
        } else {
            nil
        }

        let editDetailsHandler: (() -> Void)? = if isUpload, let track {
            {
                dismissActiveSheet()
                if let onEditUploadTrack {
                    onEditUploadTrack(track)
                } else {
                    presentOrganizeSheetForUploadTrack(track)
                }
            }
        } else {
            nil
        }
        let learnAboutSurahHandler: (() -> Void)? = surah != nil ? { transitionSheet(to: .surahInfo) } : nil
        let canDownloadSurah = track != nil
            && track?.source != .adhkar
            && !isUpload
            && track?.surah != nil
            && !(track?.reciterId ?? "").isEmpty
            && (onDownloadTrack != nil || player.downloadExecutor != nil)
        let downloadHandler: (() -> Void)? = !canDownloadSurah ? nil : {
            guard let track else { return }
            if let onDownloadTrack {
                onDownloadTrack(track)
                return
            }
            guard let executor = player.downloadExecutor,
                  let surahNum = track.surah,
                  let rid = track.reciterId,
                  !rid.isEmpty
            else { return }
            if let activeDownloadTask {
                executor.cancel(taskId: activeDownloadTask.taskId)
                return
            }
            guard !isDownloaded else { return }
            let serverUrl = (try? engine.reciter(id: rid))?.rewayat
                .first(where: { track.rewayahId == nil || $0.id == track.rewayahId })?.serverUrl
            ReciterDownloadTracker.shared.startSurah(
                executor: executor,
                onFailure: { [player, engine, language] isOffline in
                    guard let meta = try? engine.surah(number: surahNum) else { return }
                    player.postNotice(
                        ReciterDownloadText.failureNotice(
                            surah: meta,
                            isOffline: isOffline,
                            engine: engine,
                            language: language
                        )
                    )
                },
                download: {
                    if let serverUrl, !serverUrl.isEmpty {
                        return try executor.downloadSurah(
                            serverUrl: serverUrl,
                            reciterId: rid,
                            rewayatId: track.rewayahId,
                            surah: surahNum
                        )
                    }
                    return try executor.downloadSurah(
                        reciterId: rid,
                        rewayatId: track.rewayahId,
                        surah: surahNum
                    )
                }
            )
        }

        return PlayerOptionsPayload(
            surah: surah,
            track: track,
            reciterId: hasSurahControls ? track?.reciterId : nil,
            rewayatId: hasSurahControls ? track?.rewayahId : nil,
            isUserUpload: isUpload,
            isLoved: isLoved,
            isDownloaded: isDownloaded,
            isDownloading: activeDownloadTask != nil,
            downloadProgress: activeDownloadTask?.progress ?? 0,
            activeVerseKey: nil,
            onEditDetails: editDetailsHandler,
            onDownload: downloadHandler,
            onAddToCollection: addToCollectionHandler,
            onToggleLove: {
                if let track { player.toggleLove(track) }
            },
            onShare: canShare(track) ? { presentShare(of: track) } : nil,
            onGoToReciter: goToReciterHandler,
            onLearnAboutSurah: learnAboutSurahHandler,
            onOpenRepeatStudio: nil,
            onOpenQueueSheet: nil,
            onJumpToVerse: nil,
            engine: engine,
            language: language
        )
    }

    @MainActor
    private func presentOrganizeSheetForUploadTrack(_ track: AudioTrack) {
        guard let sheetCoordinator else { return }
        let uploadId = track.id.hasPrefix("upload-")
            ? String(track.id.dropFirst("upload-".count))
            : track.id
        let record = (try? engine.listUserUploads())?.first(where: { $0.id == uploadId })
        let upload = Self.uploadToOrganize(track: track, uploadId: uploadId, record: record)
        sheetCoordinator.present(
            .organizeRecitation(
                upload: upload,
                onSaved: nil,
                onDeleted: {
                    player.purgeDeletedUploads(
                        uploadIds: [upload.id],
                        filePaths: track.localPath.map { [$0] } ?? []
                    )
                }
            ),
            replaceActive: true
        )
    }

    /// The stored record as it is: the track shows a display title, a custom reciter as its reciter
    /// and sometimes a catalogue stream id as its rewayah, which the sheet would save.
    static func uploadToOrganize(
        track: AudioTrack,
        uploadId: String,
        record: UserUploadRecord?
    ) -> UserAudioUpload {
        guard let record else {
            let localFilename = track.localPath.map { URL(fileURLWithPath: $0).lastPathComponent }
                ?? "\(uploadId).mp3"
            return UserAudioUpload(
                id: uploadId,
                title: track.title,
                reciterName: track.artist,
                surahId: track.surah,
                startAyah: track.ayah,
                localFilename: localFilename,
                fileSizeBytes: 0,
                originalFilename: localFilename,
                reciterId: track.reciterId,
                durationMs: track.durationMs
            )
        }
        return UserAudioUpload(
            id: record.id,
            title: record.title ?? record.originalFilename,
            reciterName: track.artist,
            surahId: record.surahNumber,
            startAyah: record.startVerse,
            endAyah: record.endVerse,
            rewayahId: record.rewayah ?? "hafs",
            localFilename: record.localPath,
            fileSizeBytes: 0,
            createdAtMs: record.createdAtMs,
            originalFilename: record.originalFilename,
            reciterId: record.reciterId,
            customReciterId: record.customReciterId,
            style: record.style,
            uploadType: record.uploadType,
            category: record.category,
            recordingType: record.recordingType,
            durationMs: record.durationMs ?? track.durationMs,
            isPersonal: record.isPersonal
        )
    }
}
