import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

extension HomeView {
    // MARK: - Playback & Action Dispatchers

    func playRandomRecitation() {
        guard !isRandomLoading else { return }
        isRandomLoading = true
        let seed = Int64(Date().timeIntervalSince1970 * 1000) ^ Int64.random(in: 1...999_999)
        let engineRef = engine
        let activeLanguage = language
        let isArabic = activeLanguage == .ar

        Task {
            let tracks: [AudioTrack] = await Task.detached(priority: .userInitiated) {
                guard let picks = try? engineRef.pickRandomRecitations(count: 15, seed: seed),
                      !picks.isEmpty
                else {
                    return []
                }
                let surahsById = Dictionary(uniqueKeysWithValues: engineRef.surahs().map { ($0.id, $0) })
                return picks.compactMap { pick -> AudioTrack? in
                    guard let surah = surahsById[pick.surahId],
                          let url = try? engineRef.buildSurahAudioUrl(
                              reciterId: pick.reciterId,
                              rewayahId: pick.rewayatId,
                              surah: pick.surahId
                          )
                    else { return nil }
                    let localizedReciter: String = {
                        if let name = try? engineRef.reciterDisplayName(reciterId: pick.reciterId, arabic: isArabic),
                           !name.isEmpty
                        {
                            return name
                        }
                        return pick.reciterName
                    }()
                    return AudioTrack(
                        id: "\(pick.reciterId)-\(pick.rewayatId)-\(pick.surahId)",
                        source: .main,
                        title: M5Formatting.surahDisplayName(surah, language: activeLanguage),
                        subtitle: surah.nameArabic,
                        artist: localizedReciter,
                        url: url,
                        durationMs: UInt64(surah.versesCount) * 8_000,
                        surah: pick.surahId,
                        ayah: 1,
                        reciterId: pick.reciterId,
                        rewayahId: pick.rewayatId
                    )
                }
            }.value

            isRandomLoading = false
            HomeRandomRecitation.play(
                tracks,
                tapId: String(seed),
                engine: engine,
                player: player,
                language: activeLanguage
            )
        }
    }

    /// Whether the Quran player holds the card's recitation. Adhkar and Mushaf audio only pause it.
    func isHistoryEntryCurrent(_ entry: ListeningHistoryRecord) -> Bool {
        guard let track = player.mainPlayerTrack else { return false }
        if entry.isUserUpload, let uploadId = entry.userRecitationId {
            return track.id == "upload-\(uploadId)"
        }
        // The Mushaf player has its own track for the same surah, which a card must not pause.
        guard track.source == .main else { return false }
        let rewayahMatches: Bool = {
            if let entryRev = entry.rewayatId, !entryRev.isEmpty,
               let trackRev = track.rewayahId, !trackRev.isEmpty
            {
                return entryRev == trackRev
            }
            return true
        }()
        return track.reciterId == entry.reciterId && track.surah == entry.surahNumber && rewayahMatches
    }

    func resumeRecentEntry(_ entry: ListeningHistoryRecord, reciter: CatalogReciter?) {
        let positionMs = HomeRecents.resumePositionMs(
            positionMs: entry.positionMs,
            durationMs: entry.durationMs
        )
        if entry.isUserUpload {
            guard let uploadId = entry.userRecitationId, !uploadId.isEmpty else { return }
            let match = uploadsById[uploadId]
                ?? ((try? engine.listUserUploads()) ?? []).first(where: { $0.id == uploadId })
            guard let match else {
                // Upload is missing/deleted — never fall through to default catalog Surah playback.
                postResumeFailure()
                return
            }
            let surahMeta = match.surahNumber.flatMap { try? engine.surah(number: $0) }
            let artistName: String = {
                if let rid = match.reciterId, !rid.isEmpty,
                   let rec = recitersById[rid] ?? (try? engine.reciter(id: rid))
                {
                    return M5Formatting.reciterDisplayName(rec, engine: engine, language: language)
                }
                return HomeRecentCardText.reciterName(for: entry, reciter: nil, engine: engine, language: language)
            }()
            let started = player.playUploadedRecitation(
                match,
                reciterName: artistName,
                surahMeta: surahMeta,
                startPositionMs: positionMs > 1000 ? positionMs : 0
            )
            if !started {
                postResumeFailure()
            }
            return
        }

        guard let surahId = entry.surahNumber,
              let resolvedReciter = reciter ?? (try? engine.reciter(id: entry.reciterId))
        else {
            postResumeFailure()
            return
        }
        let started = HomeRecents.resume(
            surahId: surahId,
            reciter: resolvedReciter,
            rewayatId: entry.rewayatId,
            startPositionMs: positionMs,
            engine: engine,
            player: player,
            language: language
        )
        if !started {
            postResumeFailure()
        }
    }

    private func postResumeFailure() {
        player.postNotice(HomeRecents.failureNotice(engine: engine, language: language))
    }

    func openCatalogReciter(_ reciter: CatalogReciter) {
        let rewayahLabel: String = {
            if let first = reciter.rewayat.first {
                return M5Formatting.localizedRewayahName(
                    slug: first.slug,
                    fallback: first.displayName,
                    engine: engine,
                    language: language
                )
            }
            return language == .ar ? "حفص" : "Hafs 'an 'Asim"
        }()
        onOpenReciter(
            HomeReciterSummary(
                id: reciter.id,
                name: M5Formatting.reciterDisplayName(reciter, engine: engine, language: language),
                rewayahLabel: rewayahLabel,
                imageUrl: reciter.imageUrl
            )
        )
    }

    func openAdhkarSession(_ session: AdhkarPlaybackSessionModel) {
        let dhikrId = coordinator.currentItem?.dhikrId
        if let onOpenAdhkarSession {
            onOpenAdhkarSession(session.listId, dhikrId)
        } else {
            onOpenAdhkar(session.listId)
        }
    }

    func clearRecentListening() {
        if let collectionStore {
            collectionStore.clearListeningHistory()
        } else {
            _ = try? engine.clearListeningHistory()
        }
        scheduleRefreshFeed()
    }

    private func isRecentEntryLoved(
        isUpload: Bool,
        uploadId: String?,
        reciterId: String?,
        surahId: UInt16?,
        rewayatId: String?
    ) -> Bool {
        if isUpload {
            guard let uploadId, !uploadId.isEmpty else { return false }
            if player.lovedTrackIDs.contains("upload-\(uploadId)") || lovedUploadPrefIds.contains(uploadId) {
                return true
            }
            if let store = collectionStore {
                return store.lovedTracks.contains { $0.userRecitationId == uploadId }
            }
            return lovedSurahRecords.contains { $0.userRecitationId == uploadId }
        }
        guard let rId = reciterId, !rId.isEmpty, let sId = surahId else { return false }
        let targetRewayat = rewayatId ?? ""
        if let store = collectionStore {
            return store.lovedTracks.contains { track in
                track.userRecitationId == nil
                    && track.surahId == sId
                    && track.reciterId == rId
                    && (targetRewayat.isEmpty ? track.rewayahId.isEmpty : (track.rewayahId == targetRewayat || track.rewayahId.isEmpty))
            }
        }
        return lovedSurahRecords.contains { rec in
            (rec.userRecitationId?.isEmpty ?? true)
                && rec.surahNumber == sId
                && (rec.reciterId ?? "") == rId
                && (targetRewayat.isEmpty ? (rec.rewayatId?.isEmpty ?? true) : (rec.rewayatId == targetRewayat || (rec.rewayatId?.isEmpty ?? true)))
        }
    }

    func makeOptionsRequest(
        forRecent entry: ListeningHistoryRecord,
        reciter: CatalogReciter?,
        surahTitle: String
    ) -> HomeCardOptionsRequest {
        let isUpload = HomeRecentCardText.isUpload(entry)
        let upload: UserUploadRecord? = {
            guard isUpload, let uploadId = entry.userRecitationId, !uploadId.isEmpty else { return nil }
            return uploadsById[uploadId]
        }()

        let uploadCatalogReciterId = upload?.reciterId.flatMap { $0.isEmpty ? nil : $0 }
        let uploadSurahId = upload?.surahNumber ?? entry.surahNumber
        let actionReciterId: String? = isUpload
            ? uploadCatalogReciterId
            : (entry.reciterId.isEmpty ? nil : entry.reciterId)
        let actionSurahId: UInt16? = isUpload ? uploadSurahId : entry.surahNumber

        let isLoved = isRecentEntryLoved(
            isUpload: isUpload,
            uploadId: entry.userRecitationId,
            reciterId: actionReciterId,
            surahId: actionSurahId,
            rewayatId: entry.rewayatId
        )

        let reciterName = HomeRecentCardText.reciterName(
            for: entry,
            reciter: reciter,
            engine: engine,
            language: language
        )
        let activeFavorites = collectionStore?.favoriteReciterIds ?? favoriteReciterIds
        let isFavorite = actionReciterId.map { activeFavorites.contains($0) } ?? false
        let uploadTitle: String? = upload?.title.flatMap { $0.isEmpty ? nil : $0 }
            ?? actionSurahId.flatMap { surahNamesById[$0] }
            ?? upload.map { ($0.originalFilename as NSString).deletingPathExtension }
        let resolvedSurahName = HomeRecentCardText.surahTitle(
            for: entry,
            surahName: surahTitle,
            uploadTitle: uploadTitle
        )

        let input = HomeCardOptionsInputModel(
            reciterId: entry.reciterId,
            reciterName: reciterName,
            surahId: entry.surahNumber,
            surahName: resolvedSurahName,
            rewayatId: entry.rewayatId,
            userRecitationId: isUpload ? entry.userRecitationId : nil,
            uploadResolved: upload != nil,
            uploadReciterId: uploadCatalogReciterId,
            uploadSurahId: uploadSurahId,
            isFavoriteReciter: isFavorite,
            isLoved: isLoved,
            variant: .recent
        )
        return HomeCardOptionsRequest(
            id: "recent:\(entry.id)",
            input: input,
            reciterSlug: reciter?.slug,
            reciterImageUrl: reciter?.imageUrl,
            recentEntryId: entry.id
        )
    }

    func makeOptionsRequest(forReciter reciter: CatalogReciter) -> HomeCardOptionsRequest {
        let activeFavorites = collectionStore?.favoriteReciterIds ?? favoriteReciterIds
        let input = HomeCardOptionsInputModel(
            reciterId: reciter.id,
            reciterName: M5Formatting.reciterDisplayName(reciter, engine: engine, language: language),
            rewayatId: reciter.rewayat.first?.id,
            isFavoriteReciter: activeFavorites.contains(reciter.id),
            isLoved: false,
            variant: .reciter
        )
        return HomeCardOptionsRequest(
            id: "reciter:\(reciter.id)",
            input: input,
            reciterSlug: reciter.slug,
            reciterImageUrl: reciter.imageUrl
        )
    }

    func handleHomeCardAction(_ action: HomeCardActionIdModel, for request: HomeCardOptionsRequest) {
        let input = request.input
        let isUpload = input.userRecitationId?.isEmpty == false
        let catalogReciterId: String? = isUpload
            ? input.uploadReciterId.flatMap { $0.isEmpty ? nil : $0 }
            : (input.reciterId.isEmpty ? nil : input.reciterId)
        let reciter = recitersById[input.reciterId] ?? (try? engine.reciter(id: input.reciterId))

        switch action {
        case .continue:
            let isAudible = player.currentPlaybackStatus == .playing
                || player.currentPlaybackStatus == .loading
                || player.currentPlaybackStatus == .buffering
            if let entryId = request.recentEntryId,
               let recent = recentEntries.first(where: { $0.id == entryId })
            {
                // Per `RecentReciterCard.tsx:194-200, 260`: "Continue playing" never pauses or
                // reloads/rewinds an already-active track; if paused, resume in place.
                if isHistoryEntryCurrent(recent) {
                    if !player.isMainPlayerActive {
                        player.playMainPlayer()
                    } else if !isAudible {
                        player.dispatch(.play)
                    }
                } else {
                    resumeRecentEntry(recent, reciter: reciter)
                }
            } else if isUpload {
                guard let uploadId = input.userRecitationId,
                      let upload = uploadsById[uploadId] ?? ((try? engine.listUserUploads()) ?? []).first(where: { $0.id == uploadId })
                else { return }
                let surahMeta = upload.surahNumber.flatMap { try? engine.surah(number: $0) }
                _ = player.playUploadedRecitation(
                    upload,
                    reciterName: input.reciterName,
                    surahMeta: surahMeta,
                    startPositionMs: 0
                )
            } else if let surahId = input.surahId {
                if let track = player.currentTrackSummary,
                   track.reciterId == input.reciterId,
                   track.surah == surahId
                {
                    if !isAudible {
                        player.dispatch(.play)
                    }
                    return
                }
                guard let reciter else { return }
                HomeRecents.resume(
                    surahId: surahId,
                    reciter: reciter,
                    rewayatId: input.rewayatId,
                    startPositionMs: nil,
                    engine: engine,
                    player: player,
                    language: language
                )
            }

        case .queue:
            if let uploadId = input.userRecitationId,
               let upload = uploadsById[uploadId] ?? ((try? engine.listUserUploads()) ?? []).first(where: { $0.id == uploadId }),
               let fileURL = BayaanAudioURLResolver.resolveUploadedRecitationURL(localPath: upload.localPath) {
                if let collectionStore, let stored = collectionStore.uploads.first(where: { $0.id == uploadId }) {
                    player.addToQueue([collectionStore.audioTrack(for: stored)], source: .main)
                    return
                }
                let surahMeta = upload.surahNumber.flatMap { try? engine.surah(number: $0) }
                let surahName = surahMeta.map { M5Formatting.surahDisplayName($0, language: language) }
                let ownTitle = upload.title
                    ?? surahName
                    ?? (upload.originalFilename as NSString).deletingPathExtension
                let track = AudioTrack(
                    id: "upload-\(upload.id)",
                    source: .main,
                    title: upload.uploadType == .surah ? surahName ?? ownTitle : ownTitle,
                    subtitle: upload.rewayah ?? upload.style ?? BayaanLocalizedText.t(
                        engine,
                        "sheets:uploads.upload",
                        language: language,
                        en: "Upload",
                        ar: "مرفوع"
                    ),
                    artist: input.reciterName,
                    url: fileURL.absoluteString,
                    durationMs: upload.durationMs,
                    surah: upload.surahNumber,
                    ayah: upload.startVerse,
                    localPath: fileURL.path,
                    reciterId: upload.reciterId,
                    rewayahId: upload.rewayah
                )
                player.addToQueue([track], source: .main)
                return
            }
            guard !isUpload,
                  let surahId = input.surahId,
                  let surah = try? engine.surah(number: surahId),
                  let url = try? engine.buildSurahAudioUrl(
                      reciterId: input.reciterId,
                      rewayahId: input.rewayatId,
                      surah: surahId
                  )
            else { return }
            let track = AudioTrack(
                id: "\(input.reciterId)-\(input.rewayatId ?? "default")-\(surahId)",
                source: .main,
                title: input.surahName ?? M5Formatting.surahDisplayName(surah, language: language),
                subtitle: surah.nameArabic,
                artist: input.reciterName,
                url: url,
                durationMs: UInt64(surah.versesCount) * 8_000,
                surah: surahId,
                ayah: 1,
                reciterId: input.reciterId,
                rewayahId: input.rewayatId
            )
            player.addToQueue([track], source: .main)

        case .reciter:
            guard let targetReciterId = catalogReciterId else { return }
            onWillZoomFromSource?(nil)
            if let targetReciter = recitersById[targetReciterId] ?? (try? engine.reciter(id: targetReciterId)) {
                openCatalogReciter(targetReciter)
            } else {
                onOpenReciter(HomeReciterSummary(id: targetReciterId, name: input.reciterName))
            }

        case .favorite:
            guard let targetReciterId = catalogReciterId else { return }
            if let collectionStore {
                collectionStore.toggleFavoriteReciter(targetReciterId, rewayatId: input.rewayatId)
            } else {
                let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                _ = try? engine.toggleFavoriteReciter(
                    reciterId: targetReciterId,
                    rewayatId: input.rewayatId,
                    nowMs: nowMs
                )
            }
            scheduleRefreshFeed()

        case .love:
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            if isUpload {
                guard let uploadId = input.userRecitationId, !uploadId.isEmpty else { return }
                let upload = uploadsById[uploadId] ?? ((try? engine.listUserUploads()) ?? []).first(where: { $0.id == uploadId })
                let surahId: UInt16 = upload?.surahNumber ?? input.uploadSurahId ?? input.surahId ?? 0
                let uploadReciterId: String? = upload?.reciterId.flatMap { $0.isEmpty ? nil : $0 }
                    ?? upload?.customReciterId.flatMap { $0.isEmpty ? nil : $0 }
                    ?? input.uploadReciterId.flatMap { $0.isEmpty ? nil : $0 }
                do {
                    let added = try engine.toggleLovedRecitation(
                        surahNumber: surahId,
                        reciterId: uploadReciterId,
                        rewayatId: "",
                        userRecitationId: uploadId,
                        nowMs: nowMs
                    )
                    BayaanAnalytics.track(.favoriteToggled(surahId: Int(surahId), reciterId: uploadReciterId, added: added))
                    collectionStore?.refreshFromEngine()
                } catch {
                    // Fallback matching `BayaanAudioPlayer.toggleLoveCurrentTrack` when Rust rejects `surahNumber == 0`.
                    let prefKey = "loved_upload:upload-\(uploadId)"
                    let currentlyLoved = ((try? engine.getPreference(key: prefKey)) ?? nil) == "1"
                    if currentlyLoved {
                        _ = try? engine.deletePreference(key: prefKey)
                    } else {
                        try? engine.setPreference(key: prefKey, value: "1", updatedAtMs: nowMs)
                    }
                    BayaanAnalytics.track(
                        .favoriteToggled(surahId: Int(surahId), reciterId: uploadReciterId, added: !currentlyLoved)
                    )
                }
                player.refreshLovedTracksFromEngine()
                scheduleRefreshFeed()
                return
            }

            guard let surahId = input.surahId, let targetReciterId = catalogReciterId else { return }
            if let collectionStore {
                _ = collectionStore.toggleLovedRecitation(
                    surahNumber: surahId,
                    reciterId: targetReciterId,
                    rewayatId: input.rewayatId,
                    userRecitationId: nil
                )
            } else if let added = try? engine.toggleLovedRecitation(
                surahNumber: surahId,
                reciterId: targetReciterId,
                rewayatId: input.rewayatId,
                userRecitationId: nil,
                nowMs: nowMs
            ) {
                BayaanAnalytics.track(.favoriteToggled(surahId: Int(surahId), reciterId: targetReciterId, added: added))
            }
            player.refreshLovedTracksFromEngine()
            scheduleRefreshFeed()

        case .collection:
            if isUpload {
                guard let uploadId = input.userRecitationId, !uploadId.isEmpty else { return }
                let upload = uploadsById[uploadId] ?? ((try? engine.listUserUploads()) ?? []).first(where: { $0.id == uploadId })
                let surahId: UInt16 = upload?.surahNumber ?? input.uploadSurahId ?? input.surahId ?? 0
                let targetReciterId: String = upload?.reciterId.flatMap { $0.isEmpty ? nil : $0 }
                    ?? upload?.customReciterId.flatMap { $0.isEmpty ? nil : $0 }
                    ?? input.uploadReciterId.flatMap { $0.isEmpty ? nil : $0 }
                    ?? ""
                let uploadLabel: String = upload?.title.flatMap { $0.isEmpty ? nil : $0 }
                    ?? input.surahName
                    ?? (surahId > 0 ? (surahNamesById[surahId] ?? localizedSurahNumber(surahId)) : upload?.originalFilename)
                    ?? BayaanLocalizedText.t(
                        engine,
                        "sheets:uploads.uploadedAudio",
                        language: language,
                        en: "Uploaded Audio",
                        ar: "مقطع صوتي مرفوع"
                    )
                let localAudioUrl: String = {
                    if let upload,
                       let fileURL = BayaanAudioURLResolver.resolveUploadedRecitationURL(localPath: upload.localPath)
                    {
                        return fileURL.absoluteString
                    }
                    return upload?.localPath ?? ""
                }()
                if let sheetCoordinator {
                    let track = PlaylistTrackItem(
                        surahId: surahId,
                        surahName: uploadLabel,
                        reciterId: targetReciterId,
                        reciterName: input.reciterName,
                        rewayahId: upload?.rewayah ?? "",
                        audioUrl: localAudioUrl,
                        userRecitationId: uploadId
                    )
                    sheetCoordinator.present(
                        .selectPlaylist(track: track),
                        replaceActive: true,
                        onDismiss: {
                            scheduleRefreshFeed()
                        }
                    )
                } else {
                    addToPlaylistRequest = HomeAddToPlaylistRequest(
                        surahId: surahId,
                        reciterId: targetReciterId,
                        rewayatId: upload?.rewayah,
                        userRecitationId: uploadId,
                        displayTitle: "\(uploadLabel) · \(input.reciterName)"
                    )
                }
                return
            }

            guard let surahId = input.surahId, let targetReciterId = catalogReciterId else { return }
            let surahLabel = surahNamesById[surahId] ?? input.surahName ?? localizedSurahNumber(surahId)
            if let sheetCoordinator {
                let audioUrl = (try? engine.buildSurahAudioUrl(
                    reciterId: targetReciterId,
                    rewayahId: input.rewayatId,
                    surah: surahId
                )) ?? ""
                let track = PlaylistTrackItem(
                    surahId: surahId,
                    surahName: surahLabel,
                    reciterId: targetReciterId,
                    reciterName: input.reciterName,
                    rewayahId: input.rewayatId ?? "",
                    audioUrl: audioUrl,
                    userRecitationId: nil
                )
                sheetCoordinator.present(
                    .selectPlaylist(track: track),
                    replaceActive: true,
                    onDismiss: {
                        scheduleRefreshFeed()
                    }
                )
            } else {
                addToPlaylistRequest = HomeAddToPlaylistRequest(
                    surahId: surahId,
                    reciterId: targetReciterId,
                    rewayatId: input.rewayatId,
                    userRecitationId: nil,
                    displayTitle: "\(surahLabel) · \(input.reciterName)"
                )
            }

        case .share:
            let slug = request.reciterSlug ?? reciter?.slug ?? input.reciterId
            if let surahId = input.surahId {
                let url = engine.shareRecitationUrl(
                    reciterSlug: slug,
                    surahNum: surahId,
                    rewayahId: input.rewayatId,
                    timestampSec: nil
                )
                BayaanAnalytics.track(.shareCreated(url: url))
                BayaanSystemSharePresenter.presentURL(url)
            } else {
                let url = engine.shareReciterUrl(slug: slug)
                BayaanAnalytics.track(.shareCreated(url: url))
                BayaanSystemSharePresenter.presentURL(url)
            }

        case .remove:
            guard let targetId = request.recentEntryId else { return }
            removeRecentCard(rowId: targetId)
        }
    }

    /// Deletes every history row behind the card. Otherwise the reciter's previous surah would
    /// take the card's place.
    private func removeRecentCard(rowId: String) {
        let engineRef = engine
        Task {
            await Task.detached(priority: .userInitiated) {
                let rows = (try? engineRef.listListeningHistory(limit: .max)) ?? []
                // Oldest first, so that a refresh meanwhile still finds the row the card shows.
                for id in HomeRecents.rowIds(sharingCardWith: rowId, in: rows).reversed() {
                    _ = try? engineRef.removeListeningHistoryEntry(id: id)
                }
            }.value
            collectionStore?.refreshFromEngine()
            scheduleRefreshFeed()
        }
    }
}
