import BayaanCoreModels
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

extension ReciterDetailView {
    // MARK: - Rust Profile Hydration, Off-Main Surah Search & Deep-Link `?t=<seconds>` Jump

    func runProfileSurahSearch(_ raw: String) {
        activeSearchCancelToken?.cancel()
        surahSearchTask?.cancel()
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchedSurahIds = nil
            return
        }
        let eng = engine
        let token = eng.createCancellationToken()
        activeSearchCancelToken = token
        surahSearchTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: 120_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled, !token.isCancelled else { return }
            let ids: [UInt16]? = await Task.detached(priority: .userInitiated) {
                guard !Task.isCancelled, !token.isCancelled else { return nil }
                do {
                    let ranked = try eng.searchSurahs(query: trimmed, limit: nil, cancel: token)
                    return ranked.map(\.surahId)
                } catch BayaanError.cancelled {
                    return nil
                } catch {
                    return nil
                }
            }.value
            guard !Task.isCancelled, !token.isCancelled, let ids else { return }
            self.searchedSurahIds = ids
        }
    }

    /// Resolves a `?rewayah=<uuid_or_slug>` parameter or saved preference against `sortedRewayat`
    /// using exact ID, case-insensitive slug/`RewayahId`, and Rust canonical `resolveRewayatInput`.
    public static func findRewayatIndex(
        matching target: String,
        in streams: [CatalogRewayatStream],
        preferringSurah surahId: UInt16? = nil,
        engine: any BayaanEngineProtocol
    ) -> Int? {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Exact catalog stream UUID match
        if let exact = streams.firstIndex(where: { $0.id == trimmed }) {
            return exact
        }

        // Helper to prefer a stream containing `surahId` when multiple styles share the same rewayah
        func pickBest(_ matchingIndices: [Int]) -> Int? {
            guard !matchingIndices.isEmpty else { return nil }
            if let surahId,
               let withSurah = matchingIndices.first(where: {
                   let list = streams[$0].surahList
                   return list.isEmpty || list.contains(surahId)
               }) {
                return withSurah
            }
            return matchingIndices.first
        }

        // 2. Direct slug or Mushaf RewayahId match
        let lower = trimmed.lowercased()
        let directMatches = streams.indices.filter { idx in
            let rew = streams[idx]
            return rew.slug.lowercased() == lower
                || rew.mushafRewayah?.rawValue.lowercased() == lower
        }
        if let chosen = pickBest(directMatches) {
            return chosen
        }

        // 3. Canonical Rust registry resolution (`warsh`, `hafs`, `qalun`, aliases, raw API names)
        if let canonical = engine.resolveRewayatInput(rawOrSlug: trimmed) {
            let canonicalMatches = streams.indices.filter { idx in
                let rew = streams[idx]
                if rew.slug.caseInsensitiveCompare(canonical.slug) == .orderedSame
                    || rew.slug.caseInsensitiveCompare(canonical.rewayatId) == .orderedSame {
                    return true
                }
                if let cid = canonical.canonicalRewayahId,
                   rew.mushafRewayah?.rawValue.caseInsensitiveCompare(cid) == .orderedSame {
                    return true
                }
                if let mushaf = canonical.mushafRewayah, rew.mushafRewayah == mushaf {
                    return true
                }
                if engine.resolveRewayatInput(rawOrSlug: rew.rawName)?.rewayatId == canonical.rewayatId {
                    return true
                }
                if engine.resolveRewayatInput(rawOrSlug: rew.slug)?.rewayatId == canonical.rewayatId {
                    return true
                }
                return false
            }
            if let chosen = pickBest(canonicalMatches) {
                return chosen
            }
        }

        return nil
    }

    /// Computes the initial selected tab index (`0` = Uploads, `1...N` = `sortedRewayat`) honoring
    /// `?rewayah=<uuid_or_slug>` and the saved rewayah. Only rewayat are saved now; `"uploads"`, which
    /// earlier versions saved, counts as no preference.
    public static func resolveInitialTabIndex(
        sortedRewayat: [CatalogRewayatStream],
        initialRewayatId: String?,
        deepLinkSurahId: UInt16?,
        savedPreference: String?,
        engine: any BayaanEngineProtocol
    ) -> Int {
        if let targetRew = initialRewayatId,
           let idx = findRewayatIndex(
               matching: targetRew,
               in: sortedRewayat,
               preferringSurah: deepLinkSurahId,
               engine: engine
           ) {
            return idx + 1
        }
        if let targetSurahId = deepLinkSurahId {
            // Deep-link recitation playback must never stay on `"uploads"` (tab 0) when streams exist.
            if let savedPref = savedPreference,
               savedPref != "uploads",
               let idx = findRewayatIndex(
                   matching: savedPref,
                   in: sortedRewayat,
                   preferringSurah: targetSurahId,
                   engine: engine
               ) {
                return idx + 1
            }
            if !sortedRewayat.isEmpty {
                let matchingIdx = sortedRewayat.firstIndex(where: {
                    $0.surahList.isEmpty || $0.surahList.contains(targetSurahId)
                }) ?? 0
                return matchingIdx + 1
            }
            return 0
        }
        if let savedPref = savedPreference,
           savedPref != "uploads",
           let idx = findRewayatIndex(matching: savedPref, in: sortedRewayat, engine: engine) {
            return idx + 1
        }
        return sortedRewayat.isEmpty ? 0 : 1
    }

    func loadProfileFromRust() async {
        let eng = engine
        let rid = reciter.id
        let slug = reciter.slug
        let loaded = await Task.detached(priority: .userInitiated) { () -> (CatalogReciter?, [CatalogRewayatStream]) in
            let fresh = (try? eng.reciter(id: rid)) ?? (try? eng.reciterBySlug(slug: slug))
            let targetId = fresh?.id ?? rid
            let sorted = (try? eng.sortReciterRewayatForProfile(reciterId: targetId)) ?? (fresh?.rewayat ?? [])
            return (fresh, sorted)
        }.value

        guard !Task.isCancelled else { return }
        if let fresh = loaded.0 {
            resolvedReciter = fresh
        }
        sortedRewayat = loaded.1.isEmpty ? resolvedReciter.rewayat : loaded.1

        let deepLinkSurahId: UInt16? = {
            guard let sid = initialSurahId, (1...114).contains(sid) else { return nil }
            return sid
        }()

        if !hasLoadedProfile {
            hasLoadedProfile = true
            // A catalogue reciter only, never the stand-in of an unknown link.
            if let shown = loaded.0 {
                BayaanAnalytics.track(.reciterSelected(reciterId: shown.id, reciterName: shown.name))
            }
            if let rawMode = try? engine.getPreference(key: Self.viewModePrefKey),
               let parsedMode = SurahBrowseViewMode(rawValue: rawMode) {
                viewMode = parsedMode
            }
            if let rawSort = try? engine.getPreference(key: Self.sortOptionPrefKey),
               let parsedSort = SurahBrowseSortOption(rawValue: rawSort) {
                sortOption = parsedSort
            }

            let savedPref = try? engine.getPreference(key: Self.reciterPreferenceKeyPrefix + resolvedReciter.id)
            selectedTabIndex = Self.resolveInitialTabIndex(
                sortedRewayat: sortedRewayat,
                initialRewayatId: initialRewayatId,
                deepLinkSurahId: deepLinkSurahId,
                savedPreference: savedPref,
                engine: engine
            )
        }

        rebuildCachedSurahList()
        refreshDownloadedSurahs()

        // Handle `?t=<seconds>` deep-link recitation jump once (`app/reciter/[slug]/[surah].tsx:95-104`)
        if !hasHandledInitialDeepLink, let targetSurahId = deepLinkSurahId {
            hasHandledInitialDeepLink = true
            // Ensure a valid rewayah tab (never `"uploads"`) is active when streams exist.
            if selectedTabIndex == 0, !sortedRewayat.isEmpty {
                let fallbackIdx = sortedRewayat.firstIndex(where: {
                    $0.surahList.isEmpty || $0.surahList.contains(targetSurahId)
                }) ?? 0
                selectedTabIndex = fallbackIdx + 1
            }
            // Ensure active rewayah contains `targetSurahId`; fall back to a rewayah on this reciter that contains it.
            if let active = activeRewayat, !active.surahList.isEmpty, !active.surahList.contains(targetSurahId),
               let fallbackIdx = sortedRewayat.firstIndex(where: { $0.surahList.isEmpty || $0.surahList.contains(targetSurahId) }) {
                selectedTabIndex = fallbackIdx + 1
            }
            guard let active = activeRewayat else { return }
            let canPlaySurah = active.surahList.isEmpty || active.surahList.contains(targetSurahId)
            if canPlaySurah, let surah = try? engine.surah(number: targetSurahId) {
                let seekMs: UInt64 = (initialTimestampSec.map { max(0, $0) } ?? 0) > 0
                    ? UInt64(max(0, initialTimestampSec ?? 0)) * 1000
                    : 0
                // A link plays only the surah it names.
                playSurah(surah, orderedSurahs: [surah], startPositionMs: seekMs)
            }
        }
    }

    // MARK: - Playback, Downloads & Upload Import Handlers

    /// The address a queued surah keeps. The player looks for a download itself each time it loads a
    /// track, so a remote address survives the download being removed. It streams `?v=` recordings even
    /// when they are downloaded, so those keep the file's address, or they would not play offline.
    static func trackURL(remote: String?, downloadedFile: () -> URL?) -> String? {
        if let remote, !remote.contains("?v=") {
            return remote
        }
        return downloadedFile()?.absoluteString ?? remote
    }

    /// `items` from `startIndex` to the end, then the ones before it, so that playback goes round.
    public static func rotatedQueue<Item>(_ items: [Item], startingAt startIndex: Int) -> [Item] {
        guard items.indices.contains(startIndex) else { return items }
        return Array(items[startIndex...]) + Array(items[..<startIndex])
    }

    /// The name the timing numbering is picked by. It does not know labels such as "Al-Duri (Abu Amr)".
    static func timingRewayahName(for rewayat: CatalogRewayatStream) -> String {
        rewayat.rawName.isEmpty ? rewayat.displayName : rewayat.rawName
    }

    func remoteAudioURL(for surah: SurahMeta, rewayat: CatalogRewayatStream) -> String? {
        try? engine.buildSurahAudioUrlFromServer(
            serverUrl: rewayat.serverUrl,
            rewayatId: rewayat.id,
            surah: surah.id
        )
    }

    func trackForSurah(_ surah: SurahMeta, rewayat: CatalogRewayatStream) -> AudioTrack? {
        let address = Self.trackURL(remote: remoteAudioURL(for: surah, rewayat: rewayat)) {
            downloadExecutor.localSurahAudioURLIfDownloaded(
                reciterId: resolvedReciter.id,
                rewayatId: rewayat.id,
                surah: surah.id
            )
        }
        guard let address else { return nil }
        return AudioTrack(
            id: "\(resolvedReciter.id)-\(rewayat.id)-\(surah.id)",
            source: .main,
            title: M5Formatting.surahDisplayName(surah, language: language),
            subtitle: rewayat.displayName.isEmpty ? rewayat.rawName : rewayat.displayName,
            artist: reciterDisplayName,
            artworkUrl: resolvedReciter.imageUrl,
            url: address,
            surah: surah.id,
            reciterId: resolvedReciter.id,
            rewayahId: rewayat.id
        )
    }

    func playSurah(_ surah: SurahMeta, orderedSurahs: [SurahMeta], startPositionMs: UInt64 = 0) {
        guard let rew = activeRewayat else { return }
        let tracks = orderedSurahs.compactMap { trackForSurah($0, rewayat: rew) }
        guard let startIdx = tracks.firstIndex(where: { $0.surah == surah.id }) else { return }

        player.loadQueue(
            source: .main,
            tracks: Self.rotatedQueue(tracks, startingAt: startIdx),
            startIndex: 0,
            autoPlay: true,
            startPositionMs: startPositionMs,
            allowAutoResume: false
        )
        player.loadLiveTimestamps(
            rewayahId: rew.id,
            surah: surah.id,
            reciterRewayahName: Self.timingRewayahName(for: rew)
        )
    }

    func playAll(shuffled: Bool) {
        #if os(iOS)
        BayaanHaptics.impact(.medium)
        #endif

        guard let rew = heroRewayat else { return }
        let lookup = surahById
        let hasActiveSearchResults = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && searchedSurahIds != nil
        let built: BuiltSurahListModel = hasActiveSearchResults
            ? engine.buildSurahListItemsPreservingOrder(
                surahIds: filteredSurahIdsForHeroRewayat,
                isListView: true,
                numColumns: 1,
                juzHeaders: false
            )
            : engine.buildSurahListItems(
                mode: sortOption.sortModeKind,
                surahIdsOverride: filteredSurahIdsForHeroRewayat,
                isListView: true,
                numColumns: 1,
                juzHeaders: false
            )
        let orderedSurahs = built.items.flatMap { row -> [SurahMeta] in
            if case let .surahRow(ids, _, _, _) = row {
                return ids.compactMap { lookup[$0] }
            }
            return []
        }
        var tracks = orderedSurahs.compactMap { trackForSurah($0, rewayat: rew) }
        if shuffled { tracks.shuffle() }
        guard let first = tracks.first else { return }
        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true, allowAutoResume: false)
        if let sid = first.surah {
            player.loadLiveTimestamps(
                rewayahId: rew.id,
                surah: sid,
                reciterRewayahName: Self.timingRewayahName(for: rew)
            )
        }
    }

    /// The store's track with this reciter's portrait, which the store leaves out.
    func uploadTrack(_ upload: UserAudioUpload) -> AudioTrack {
        let track = collectionStore.audioTrack(for: upload)
        return AudioTrack(
            id: track.id,
            source: track.source,
            title: track.title,
            subtitle: track.subtitle,
            artist: track.artist,
            artworkUrl: resolvedReciter.imageUrl,
            url: track.url,
            durationMs: track.durationMs,
            surah: track.surah,
            localPath: track.localPath,
            reciterId: track.reciterId,
            rewayahId: track.rewayahId
        )
    }

    func playUpload(_ upload: UserAudioUpload, in uploads: [UserAudioUpload]) {
        let tracks = uploads.map { uploadTrack($0) }
        let idx = uploads.firstIndex(where: { $0.id == upload.id }) ?? 0
        guard !tracks.isEmpty else { return }
        player.loadQueue(
            source: .main,
            tracks: tracks,
            startIndex: UInt32(min(idx, tracks.count - 1)),
            autoPlay: true,
            allowAutoResume: false
        )
    }

    func handleDownloadAllTap() {
        guard let rew = heroRewayat else { return }
        let tracker = ReciterDownloadTracker.shared
        let key = downloadKey(for: rew)
        if tracker.stopBatch(key) { return }

        if activeDownloadStats.allDownloaded {
            downloadAllResult = .alreadyDownloaded
            return
        }

        // The surahs shown, as in RN, so a search or the heart filter narrows them.
        let shownIds = cachedFilteredSurahIds.isEmpty ? filteredSurahIdsForHeroRewayat : cachedFilteredSurahIds
        let activeTasks = ReciterSurahTasks.active(
            in: downloadExecutor.tasks,
            reciterId: resolvedReciter.id,
            rewayatId: rew.id
        )
        let surahs = shownIds.filter { !cachedDownloadedSurahIds.contains($0) && activeTasks[$0] == nil }
        tracker.startBatch(key, surahs: surahs, executor: downloadExecutor) { surah in
            try downloadExecutor.downloadSurah(
                serverUrl: rew.serverUrl,
                reciterId: resolvedReciter.id,
                rewayatId: rew.id,
                surah: surah,
                isBatch: true
            )
        }
    }

    private func downloadJuz(_ juzSection: JuzHeaderSectionModel) {
        guard let rew = activeRewayat else { return }
        let available = Set(filteredSurahIdsForHeroRewayat)
        for sid in juzSection.surahIds where available.contains(sid) {
            _ = try? downloadExecutor.downloadSurah(
                serverUrl: rew.serverUrl,
                reciterId: resolvedReciter.id,
                rewayatId: rew.id,
                surah: sid,
                isBatch: true
            )
        }
    }

    func handleImportedAudioFiles(_ result: Result<[URL], Error>) {
        switch result {
        case let .success(urls):
            guard !urls.isEmpty, !isImportingUploads else { return }
            isImportingUploads = true
            Task { @MainActor in
                let result = await collectionStore.importAudioFilesAsync(from: urls, reciterId: resolvedReciter.id)
                isImportingUploads = false
                guard isPageVisible else { return }
                if let error = result.lastError {
                    uploadImportError = error.localizedDescription
                }
                if urls.count == 1, let single = result.imported.first {
                    presentOrganizeUpload(single)
                }
            }
        case let .failure(error):
            uploadImportError = error.localizedDescription
        }
    }

    func presentOrganizeUpload(_ upload: UserAudioUpload) {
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
                            filePaths: [collectionStore.uploadsDirectory.appendingPathComponent(upload.localFilename).path]
                        )
                        collectionStore.refreshFromEngine()
                    }
                )
            )
        } else {
            editingUpload = upload
        }
    }

    func persistViewMode(_ mode: SurahBrowseViewMode) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: Self.viewModePrefKey, value: mode.rawValue, updatedAtMs: nowMs)
    }

    func persistSortOption(_ option: SurahBrowseSortOption) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: Self.sortOptionPrefKey, value: option.rawValue, updatedAtMs: nowMs)
    }

    func persistSelectedRewayatTab(index: Int) {
        guard sortedRewayat.indices.contains(index - 1) else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(
            key: Self.reciterPreferenceKeyPrefix + resolvedReciter.id,
            value: sortedRewayat[index - 1].id,
            updatedAtMs: nowMs
        )
    }
}
