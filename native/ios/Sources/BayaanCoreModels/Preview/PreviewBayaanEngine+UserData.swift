import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    @discardableResult
    public func addBookmark(_ bookmark: Bookmark) -> Bool {
        lock.withLock { bookmarks[bookmark.verseKey] = bookmark }
        return true
    }

    public func removeBookmark(verseKey: VerseKey) -> Bool { lock.withLock { bookmarks.removeValue(forKey: verseKey) != nil } }

    public func listBookmarks() -> [Bookmark] { lock.withLock { bookmarks.values.sorted { $0.createdAtMs > $1.createdAtMs } } }

    @discardableResult
    public func upsertNote(_ note: VerseNote) -> Bool {
        lock.withLock { notes[note.verseKey] = note }
        return true
    }

    public func getNote(for verseKey: VerseKey) -> VerseNote? { lock.withLock { notes[verseKey] } }

    public func upsertHighlight(_ highlight: VerseHighlight) { lock.withLock { highlights[highlight.verseKey] = highlight } }

    public func highlights(forSurah surah: UInt16) -> [VerseHighlight] {
        lock.withLock { highlights.values.filter { $0.verseKey.surah == surah }.sorted { $0.verseKey.ayah < $1.verseKey.ayah } }
    }

    @discardableResult
    public func deleteHighlight(id: String) throws -> Bool {
        lock.withLock {
            guard let key = highlights.first(where: { $0.value.id == id })?.key else { return false }
            highlights.removeValue(forKey: key)
            return true
        }
    }

    @discardableResult
    public func deleteHighlightsForVerse(verseKey: VerseKey) throws -> UInt32 {
        lock.withLock { highlights.removeValue(forKey: verseKey) != nil ? 1 : 0 }
    }

    public func getAppSettings() throws -> AppSettingsSnapshotModel { lock.withLock { settings } }

    @discardableResult
    public func setAllahNameHighlightEnabled(_ enabled: Bool) throws -> AppSettingsSnapshotModel {
        let current = try getAppSettings()
        let color = current.allahNameHighlightColor == .none
            ? current.chosenAllahNameHighlightColor
            : current.allahNameHighlightColor
        return try updateAppSettings(
            AppSettingsPatchModel(setAllahNameHighlight: true, allahNameHighlightColor: enabled ? color : nil)
        )
    }

    @discardableResult
    public func updateAppSettings(_ patch: AppSettingsPatchModel) throws -> AppSettingsSnapshotModel {
        lock.withLock {
            let allahHighlight = patch.setAllahNameHighlight
                ? (patch.allahNameHighlightColor ?? .none)
                : settings.allahNameHighlightColor
            settings = AppSettingsSnapshotModel(
                language: patch.language ?? settings.language,
                readingThemeId: patch.readingThemeId ?? settings.readingThemeId,
                darkReadingThemeId: patch.darkReadingThemeId ?? settings.darkReadingThemeId,
                mushafScript: patch.mushafScript ?? settings.mushafScript,
                rewayah: patch.rewayah ?? settings.rewayah,
                tajweedEnabled: patch.tajweedEnabled ?? settings.tajweedEnabled,
                rewayahHighlightsEnabled: patch.rewayahHighlightsEnabled ?? settings.rewayahHighlightsEnabled,
                allahNameHighlightColor: allahHighlight,
                chosenAllahNameHighlightColor: allahHighlight == .none ? settings.chosenAllahNameHighlightColor : allahHighlight,
                keepScreenAwake: patch.keepScreenAwake ?? settings.keepScreenAwake,
                arabicFontScale: patch.arabicFontScale ?? settings.arabicFontScale,
                translationFontScale: patch.translationFontScale ?? settings.translationFontScale,
                activeTranslationIds: patch.activeTranslationIds ?? settings.activeTranslationIds,
                activeTafseerId: patch.setActiveTafseer ? patch.activeTafseerId : settings.activeTafseerId,
                defaultReciterId: patch.setDefaultReciter ? patch.defaultReciterId : settings.defaultReciterId,
                defaultRewayatId: patch.setDefaultReciter ? patch.defaultRewayatId : settings.defaultRewayatId,
                playbackSpeed: patch.playbackSpeed ?? settings.playbackSpeed,
                recitationHideText: patch.recitationHideText ?? settings.recitationHideText,
                recitationCheckMistakes: patch.recitationCheckMistakes ?? settings.recitationCheckMistakes,
                recitationMistakeHaptics: patch.recitationMistakeHaptics ?? settings.recitationMistakeHaptics,
                hapticsEnabled: patch.hapticsEnabled ?? settings.hapticsEnabled,
                analyticsConsent: patch.analyticsConsent ?? settings.analyticsConsent,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
                appearanceMode: patch.appearanceMode ?? settings.appearanceMode,
                pageDesign: patch.pageDesign ?? settings.pageDesign,
                arabicTextWeight: patch.arabicTextWeight ?? settings.arabicTextWeight,
                showThemes: patch.showThemes ?? settings.showThemes,
                showWbw: patch.showWbw ?? settings.showWbw,
                viewMode: patch.viewMode ?? settings.viewMode,
                scrollDirection: patch.scrollDirection ?? settings.scrollDirection,
                lastScreenWasMushaf: patch.lastScreenWasMushaf ?? settings.lastScreenWasMushaf
            )
            if let lang = patch.language { activeLanguage = lang }
            return settings
        }
    }

    public func analyticsSetConsent(_ enabled: Bool) throws {
        try updateAppSettings(AppSettingsPatchModel(analyticsConsent: enabled))
    }

    public func defaultReadingAidsForLanguage(_ language: LanguageCode) -> ReadingAidsSettingsModel {
        let showEnAids = language != .ar
        return ReadingAidsSettingsModel(
            showTranslation: showEnAids,
            showTransliteration: false,
            wbwShowTranslation: showEnAids,
            wbwShowTransliteration: false
        )
    }

    public func getReadingAidsForLanguage(_ language: LanguageCode) throws -> ReadingAidsSettingsModel {
        lock.withLock {
            let defaults = defaultReadingAidsForLanguage(language)
            let prefix = "readingAids:\(language.rawValue):"
            return ReadingAidsSettingsModel(
                showTranslation: preferences["\(prefix)showTranslation"].map { $0 == "1" } ?? defaults.showTranslation,
                showTransliteration: preferences["\(prefix)showTransliteration"].map { $0 == "1" } ?? defaults.showTransliteration,
                wbwShowTranslation: preferences["\(prefix)wbwShowTranslation"].map { $0 == "1" } ?? defaults.wbwShowTranslation,
                wbwShowTransliteration: preferences["\(prefix)wbwShowTransliteration"].map { $0 == "1" } ?? defaults.wbwShowTransliteration
            )
        }
    }

    @discardableResult
    public func updateReadingAidsForLanguage(
        _ language: LanguageCode,
        patch: ReadingAidsPatchModel
    ) throws -> ReadingAidsSettingsModel {
        lock.withLock {
            let prefix = "readingAids:\(language.rawValue):"
            if let v = patch.showTranslation { preferences["\(prefix)showTranslation"] = v ? "1" : "0" }
            if let v = patch.showTransliteration { preferences["\(prefix)showTransliteration"] = v ? "1" : "0" }
            if let v = patch.wbwShowTranslation { preferences["\(prefix)wbwShowTranslation"] = v ? "1" : "0" }
            if let v = patch.wbwShowTransliteration { preferences["\(prefix)wbwShowTransliteration"] = v ? "1" : "0" }
        }
        return try getReadingAidsForLanguage(language)
    }

    public func getMushafSessionState() throws -> MushafSessionStateModel? { lock.withLock { mushafSession } }

    public func saveMushafSessionState(_ state: MushafSessionStateModel) throws { lock.withLock { mushafSession = state } }

    public func getPreference(key: String) throws -> String? { lock.withLock { preferences[key] } }

    public func setPreference(key: String, value: String, updatedAtMs: Int64) throws { lock.withLock { preferences[key] = value } }

    @discardableResult
    public func deletePreference(key: String) throws -> Bool { lock.withLock { preferences.removeValue(forKey: key) != nil } }

    public func whatsNewShouldShow(currentVersion: String) throws -> Bool { lock.withLock { lastSeenVersion != currentVersion } }

    public func whatsNewMarkSeen(version: String) throws { lock.withLock { lastSeenVersion = version } }

    public func listPlaylists() throws -> [UserPlaylistRecord] { lock.withLock { playlists } }

    public func createPlaylist(_ playlist: UserPlaylistRecord) throws { lock.withLock { playlists.insert(playlist, at: 0) } }

    @discardableResult
    public func updatePlaylist(id: String, name: String, description: String?, color: String, updatedAtMs: Int64) throws -> Bool {
        lock.withLock {
            guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return false }
            playlists[idx].name = name
            playlists[idx].description = description
            playlists[idx].color = color
            playlists[idx].updatedAtMs = updatedAtMs
            return true
        }
    }

    @discardableResult
    public func deletePlaylist(id: String) throws -> Bool {
        lock.withLock {
            let before = playlists.count
            playlists.removeAll { $0.id == id }
            playlistTracks.removeValue(forKey: id)
            return playlists.count != before
        }
    }

    public func listPlaylistTracks(playlistId: String) throws -> [PlaylistTrackRecord] {
        lock.withLock { playlistTracks[playlistId] ?? [] }
    }

    public func addPlaylistTrack(_ track: PlaylistTrackRecord) throws {
        lock.withLock {
            playlistTracks[track.playlistId, default: []].append(track)
            if let idx = playlists.firstIndex(where: { $0.id == track.playlistId }) {
                playlists[idx].itemCount = UInt32(playlistTracks[track.playlistId]?.count ?? 0)
            }
        }
    }

    @discardableResult
    public func removePlaylistItem(itemId: String) throws -> Bool {
        lock.withLock {
            for pid in playlistTracks.keys {
                if let idx = playlistTracks[pid]?.firstIndex(where: { $0.id == itemId }) {
                    playlistTracks[pid]?.remove(at: idx)
                    return true
                }
            }
            return false
        }
    }

    public func reorderPlaylistItems(playlistId: String, orderedItemIds: [String], updatedAtMs: Int64) throws {
        lock.withLock {
            let current = playlistTracks[playlistId] ?? []
            let byId = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
            playlistTracks[playlistId] = orderedItemIds.compactMap { byId[$0] }
        }
    }

    public func listFavoriteReciters() throws -> [FavoriteReciterRecord] { lock.withLock { favoriteReciters } }

    @discardableResult
    public func toggleFavoriteReciter(reciterId: String, rewayatId: String?, nowMs: Int64) throws -> Bool {
        lock.withLock {
            if let idx = favoriteReciters.firstIndex(where: { $0.reciterId == reciterId }) {
                favoriteReciters.remove(at: idx)
                return false
            }
            favoriteReciters.append(FavoriteReciterRecord(reciterId: reciterId, rewayatId: rewayatId, createdAtMs: nowMs))
            return true
        }
    }

    public func listFavoriteSurahs() throws -> [FavoriteSurahRecord] { lock.withLock { favoriteSurahs } }

    @discardableResult
    public func toggleFavoriteSurah(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Int64
    ) throws -> Bool {
        lock.withLock {
            if let idx = favoriteSurahs.firstIndex(where: { $0.surahNumber == surahNumber && $0.reciterId == reciterId && $0.rewayatId == rewayatId }) {
                favoriteSurahs.remove(at: idx)
                return false
            }
            let id = "\(reciterId ?? "none")-\(surahNumber)-\(rewayatId ?? "hafs")"
            favoriteSurahs.insert(
                FavoriteSurahRecord(
                    id: id, surahNumber: surahNumber, reciterId: reciterId,
                    rewayatId: rewayatId, userRecitationId: userRecitationId, createdAtMs: nowMs
                ),
                at: 0
            )
            return true
        }
    }

    public func listListeningHistory(limit: UInt32) throws -> [ListeningHistoryRecord] {
        lock.withLock { Array(listeningHistory.prefix(Int(limit))) }
    }

    public func recordListeningHistory(_ entry: ListeningHistoryRecord, incrementPlays: Bool) throws {
        lock.withLock {
            listeningHistory.removeAll { $0.id == entry.id }
            listeningHistory.insert(entry, at: 0)
        }
    }

    @discardableResult
    public func clearListeningHistory() throws -> UInt32 {
        lock.withLock {
            let count = UInt32(listeningHistory.count)
            listeningHistory.removeAll()
            return count
        }
    }

    public func listUserUploads() throws -> [UserUploadRecord] { lock.withLock { uploads } }

    public func upsertUserUpload(_ upload: UserUploadRecord) throws {
        lock.withLock {
            if let idx = uploads.firstIndex(where: { $0.id == upload.id }) {
                uploads[idx] = upload
            } else {
                uploads.insert(upload, at: 0)
            }
        }
    }

    @discardableResult
    public func deleteUserUpload(id: String) throws -> Bool {
        lock.withLock {
            let before = uploads.count
            uploads.removeAll { $0.id == id }
            return uploads.count != before
        }
    }

    public func searchHistoryList(scope: String) throws -> [String] { lock.withLock { searchHistory[scope] ?? [] } }

    @discardableResult
    public func searchHistoryPush(scope: String, query: String) throws -> [String] {
        lock.withLock {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return searchHistory[scope] ?? [] }
            var list = searchHistory[scope] ?? []
            list.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
            list.insert(trimmed, at: 0)
            if list.count > 25 { list = Array(list.prefix(25)) }
            searchHistory[scope] = list
            return list
        }
    }

    public func searchHistoryClear(scope: String) throws { lock.withLock { searchHistory[scope] = [] } }
}
#endif
