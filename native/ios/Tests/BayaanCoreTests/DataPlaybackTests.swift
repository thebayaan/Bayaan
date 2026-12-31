import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import SQLite3
import XCTest

final class DataPlaybackTests: XCTestCase {
    @MainActor
    func testAudioSessionCoordinatorArbitratesUnifiedTransitionsAndMicCapture() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        XCTAssertEqual(coordinator.currentMode, .inactive)

        let track = AudioTrack(
            id: "main-1",
            source: .main,
            title: "Al-Fatihah",
            subtitle: "Alafasy",
            artist: "Alafasy",
            url: "https://server8.mp3quran.net/afs/001.mp3",
            durationMs: 45_000,
            surah: 1,
            ayah: 1
        )
        let playTransition = try engine.audioUnifiedLoadQueue(
            source: .main,
            tracks: [track],
            startIndex: 0,
            autoPlay: true
        )
        coordinator.applyEffects(from: playTransition)
        XCTAssertEqual(coordinator.currentMode, .playback)

        let micOn = try coordinator.setMicActive(true, engine: engine)
        XCTAssertTrue(micOn.micActive)
        XCTAssertEqual(coordinator.currentMode, .micCapture)

        let micOff = try coordinator.setMicActive(false, engine: engine)
        XCTAssertFalse(micOff.micActive)
        XCTAssertNotEqual(coordinator.currentMode, .micCapture)
    }

    @MainActor
    func testAudioPlayerUsesRustTimestampParserAndCanonicalDefaultReciter() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let settings = AppSettingsStore(engine: engine)
        XCTAssertEqual(settings.defaultReciterId, BayaanAudioPlayer.defaultReciterId)

        let surah1 = try engine.surah(number: 1)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingAudioBackend(),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        player.playSurah(surah1)

        let cdnJson = """
        {"ayahs":[
            {"ayah_number":1,"timestamp_from":0,"timestamp_to":4200},
            {"ayah_number":2,"timestamp_from":4200,"timestamp_to":8900},
            {"ayah_number":3,"timestamp_from":8900,"timestamp_to":12400},
            {"ayah_number":4,"timestamp_from":12400,"timestamp_to":16000},
            {"ayah_number":5,"timestamp_from":16000,"timestamp_to":21000},
            {"ayah_number":6,"timestamp_from":21000,"timestamp_to":25000},
            {"ayah_number":7,"timestamp_from":25000,"timestamp_to":38000}
        ]}
        """
        // The reciter's rewayah is unknown here, so verses are tracked only when all 7 have an entry.
        player.applyCdnTimestampsJson(
            rewayahId: BayaanAudioPlayer.defaultRewayahId,
            surah: 1,
            json: cdnJson,
            seekToAyah: 2
        )
        XCTAssertEqual(player.currentSurahTimestamps.count, 7)
        XCTAssertEqual(player.currentSurahTimestamps[1].timestampFromMs, 4200)
        XCTAssertEqual(player.currentSurahTimestamps[1].timestampToMs, 8900)
        XCTAssertEqual(player.currentAyahTimestamp?.ayahNumber, 2)
    }

    @MainActor
    func testRecitersViewOffMainShelfLoadPreservesFollowAlongBeforeAndAfterHydration() async throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
            .appendingPathComponent("bayaan_reciters_race_\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }
        let assets = tempDir.appendingPathComponent("bayaan_data", isDirectory: true)
        try writeFollowAlongAssets(into: assets)

        let userDbPath = tempDir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine.openFast(
            assets.path,
            userDbPath: userDbPath,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        XCTAssertFalse(engine.isHydrated())

        // Simulate Frame-1 BrowseAllRecitersView off-main load racing ahead of hydrateBackground().
        let allPre = try await Task.detached(priority: .userInitiated) {
            try engine.searchReciters(query: nil, rewayahFilter: nil, styleFilter: nil, favoritesOnly: false)
        }.value
        XCTAssertEqual(allPre.count, 2)
        let preFollowAlong = allPre.filter(\.hasFollowAlongTimestamps).map(\.id)
        XCTAssertEqual(
            preFollowAlong,
            ["alafasy"],
            "Cold-launch catalog load before hydrateBackground must preserve Follow-Along timestamps."
        )

        // BrowseAllRecitersView Rust browseReciters filter must also preserve Follow-Along reciters.
        let browsePre = try await Task.detached(priority: .userInitiated) {
            try engine.browseReciters(
                filter: BrowseRecitersFilterModel(sortBy: .alphabetical),
                arabic: false,
                cancel: nil
            ).filter(\.hasFollowAlongTimestamps)
        }.value
        XCTAssertEqual(browsePre.map(\.id), preFollowAlong)

        // Now complete background hydration and re-verify Follow-Along reciters remain intact.
        let token = UniFfiBayaanEngine.makeCancellationToken()
        let report = try await Task.detached(priority: .userInitiated) {
            try engine.hydrateBackground(cancel: token)
        }.value
        XCTAssertTrue(report.timestampsLoaded)
        XCTAssertTrue(engine.isHydrated())

        let postHydration = try await Task.detached(priority: .userInitiated) {
            try engine.searchReciters(query: nil, rewayahFilter: nil, styleFilter: nil, favoritesOnly: false)
        }.value
        let postFollowAlong = postHydration.filter(\.hasFollowAlongTimestamps).map(\.id)
        XCTAssertEqual(postFollowAlong, preFollowAlong)
    }

    /// Two reciters, with verse timings for the first one's recitation only. The app no longer bundles a
    /// `timestamps.db`, so the test brings its own.
    private func writeFollowAlongAssets(into assets: URL) throws {
        let data = assets.appendingPathComponent("data", isDirectory: true)
        let databases = assets.appendingPathComponent("databases", isDirectory: true)
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: databases, withIntermediateDirectories: true)

        let reciters = [("alafasy", "Mishary Alafasi", "hafs-1"), ("other", "Another Reciter", "hafs-2")].map {
            """
            {"id": "\($0.0)", "name": "\($0.1)", "rewayat": [{"id": "\($0.2)", "name": "Hafs A'n Assem",
              "style": "murattal", "server": "https://server8.mp3quran.net/afs", "surah_total": 114,
              "surah_list": [1, 2]}]}
            """
        }
        try "[\(reciters.joined(separator: ","))]".write(
            to: data.appendingPathComponent("reciters-fallback.json"),
            atomically: true,
            encoding: .utf8
        )

        var database: OpaquePointer?
        let opened = sqlite3_open(databases.appendingPathComponent("timestamps.db").path, &database)
        defer { sqlite3_close(database) }
        XCTAssertEqual(opened, SQLITE_OK)
        let timings = """
        CREATE TABLE timestamp_meta (
            rewayat_id TEXT PRIMARY KEY, slug TEXT NOT NULL, source TEXT NOT NULL, audio_source TEXT NOT NULL,
            version INTEGER NOT NULL, total_ayahs INTEGER NOT NULL, has_word_segments INTEGER NOT NULL,
            audio_url_pattern TEXT, url_padding TEXT NOT NULL);
        CREATE TABLE ayah_timestamps (
            rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL,
            timestamp_from INTEGER NOT NULL, timestamp_to INTEGER NOT NULL, duration_ms INTEGER NOT NULL,
            PRIMARY KEY (rewayat_id, surah_number, ayah_number));
        INSERT INTO timestamp_meta VALUES ('hafs-1', 'alafasy', 'qdc', 'r2', 2, 1, 0, NULL, '3');
        INSERT INTO ayah_timestamps VALUES ('hafs-1', 1, 1, 0, 5000, 5000);
        """
        XCTAssertEqual(sqlite3_exec(database, timings, nil, nil, nil), SQLITE_OK)
    }

    // MARK: - R3 Regression Tests (M5 / M6 / M7)

    @MainActor
    func testR3ReciterDetailDeepLinkUploadsPrefRewayahSlugAndStartPosition() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_r3_reciter_dl")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Find a real multi-rewayah reciter having both Hafs and Warsh streams.
        let allReciters = try engine.browseReciters(
            filter: BrowseRecitersFilterModel(),
            arabic: false,
            cancel: nil
        )
        let multiRewayah = try XCTUnwrap(
            allReciters.first(where: { rec in
                rec.rewayat.contains(where: { $0.mushafRewayah == .hafs })
                    && rec.rewayat.contains(where: { $0.mushafRewayah == .warsh })
            }),
            "Catalog must contain at least one reciter with both Hafs and Warsh streams"
        )
        let sorted = try engine.sortReciterRewayatForProfile(reciterId: multiRewayah.id)
        XCTAssertGreaterThanOrEqual(sorted.count, 2)

        // @ai-start
        // 1. `"uploads"`, saved by earlier versions, is no preference: the first rewayah opens, as in RN.
        let uploadsTab = ReciterDetailView.resolveInitialTabIndex(
            sortedRewayat: sorted,
            initialRewayatId: nil,
            deepLinkSurahId: nil,
            savedPreference: "uploads",
            engine: engine
        )
        XCTAssertEqual(uploadsTab, 1, "A profile must not reopen on My Uploads")
        // @ai-end

        // 2. With `?t=45` recitation deep link (`deepLinkSurahId = 1`), saved `"uploads"` MUST be overridden!
        let deepLinkOverrideTab = ReciterDetailView.resolveInitialTabIndex(
            sortedRewayat: sorted,
            initialRewayatId: nil,
            deepLinkSurahId: 1,
            savedPreference: "uploads",
            engine: engine
        )
        XCTAssertGreaterThanOrEqual(
            deepLinkOverrideTab,
            1,
            "Recitation deep link with saved 'uploads' preference must select a valid rewayah stream tab (never tab 0)"
        )

        // 3. `?rewayah=warsh` (canonical slug, NOT UUID!) matches the Warsh stream even when saved pref is `"uploads"`.
        let warshSlugTab = ReciterDetailView.resolveInitialTabIndex(
            sortedRewayat: sorted,
            initialRewayatId: "warsh",
            deepLinkSurahId: 1,
            savedPreference: "uploads",
            engine: engine
        )
        XCTAssertGreaterThanOrEqual(warshSlugTab, 1)
        XCTAssertEqual(
            sorted[warshSlugTab - 1].mushafRewayah,
            .warsh,
            "?rewayah=warsh slug must resolve to the reciter's Warsh stream"
        )

        // 4. Exact UUID `?rewayah=<uuid>` also resolves to the exact stream.
        let warshStream = try XCTUnwrap(sorted.first(where: { $0.mushafRewayah == .warsh }))
        let warshUuidTab = ReciterDetailView.resolveInitialTabIndex(
            sortedRewayat: sorted,
            initialRewayatId: warshStream.id,
            deepLinkSurahId: 1,
            savedPreference: "uploads",
            engine: engine
        )
        XCTAssertEqual(sorted[warshUuidTab - 1].id, warshStream.id)

        // 5. Verify BayaanDeepLinkRouter parses `?t=45&rewayah=warsh` via Rust & BayaanAudioPlayer forwards startPositionMs.
        let parsed = BayaanDeepLinkRouter.parse(
            URL(string: "bayaan://reciter/yaser-salamah/1?t=45&rewayah=warsh")!,
            engine: engine
        )
        XCTAssertEqual(
            parsed,
            .reciter(slug: "yaser-salamah", surah: 1, rewayah: "warsh", timestampSec: 45)
        )

        let backend = RecordingAudioBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)
        let track = AudioTrack(
            id: "\(multiRewayah.id)-\(warshStream.id)-1",
            source: .main,
            title: "Al-Fatihah",
            subtitle: multiRewayah.name,
            artist: multiRewayah.name,
            url: "https://server8.mp3quran.net/afs/001.mp3",
            surah: 1,
            reciterId: multiRewayah.id,
            rewayahId: warshStream.id
        )
        player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true, startPositionMs: 45_000)
        let loadedStartPos: UInt64? = backend.effects.compactMap { effect in
            if case let .loadAndPlay(_, _, startPos, _) = effect { return startPos }
            return nil
        }.last
        XCTAssertEqual(loadedStartPos, 45_000, "Reciter deep link ?t=45 must load with startPositionMs == 45_000")
    }

    @MainActor
    func testR3AdhkarPlaybackCoordinatorPausedSkipAndLoadingInterruption() async throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_r3_adhkar_coord")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let backend = RecordingAudioBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)
        let coordinator = AdhkarPlaybackCoordinator()
        coordinator.bindGlobalPlayer(player, engine: engine)

        // 1. Start Play-All on morning-adhkar -> session enters `.loading`.
        coordinator.pressPlayAll(listId: "morning-adhkar", engine: engine, player: player)
        XCTAssertEqual(coordinator.session?.status, .loading)
        XCTAssertEqual(player.activeChannel, .adhkar)

        // 2. Competing Main audio starts while Adhkar is still `.loading` -> MUST pause Adhkar (never trap in `.loading`).
        let quranTrack = AudioTrack(
            id: "main-1",
            source: .main,
            title: "Al-Fatihah",
            subtitle: "Mishary",
            artist: "Mishary",
            url: "https://server8.mp3quran.net/afs/001.mp3",
            surah: 1
        )
        player.loadQueue(source: .main, tracks: [quranTrack], startIndex: 0, autoPlay: true)
        XCTAssertEqual(player.activeChannel, .main)
        XCTAssertEqual(
            coordinator.session?.status,
            .paused,
            "Competing audio focus during .loading must pause Adhkar session"
        )

        // 3. External pause/interruption arriving during `.loading` -> MUST transition `.loading -> .paused`.
        coordinator.stop(engine: engine, player: player)
        coordinator.pressPlayAll(listId: "morning-adhkar", engine: engine, player: player)
        XCTAssertEqual(coordinator.session?.status, .loading)
        player.dispatch(.pause)
        XCTAssertEqual(
            coordinator.session?.status,
            .paused,
            "External pause arriving during .loading must transition Adhkar session to .paused"
        )

        // 4. Paused Lock-Screen Next skip MUST advance track AND schedule `.play` so UI never deadlocks in `.loading`.
        let initialDhikrId = try XCTUnwrap(coordinator.currentItem?.dhikrId)
        backend.effects.removeAll()
        player.dispatch(.skipNext)
        // Wait for the token-guarded @MainActor resume task to run after LoadPaused.
        try await Task.sleep(nanoseconds: 80_000_000)

        let skippedDhikrId = try XCTUnwrap(coordinator.currentItem?.dhikrId)
        XCTAssertNotEqual(skippedDhikrId, initialDhikrId, "Lock-Screen Next must advance to the next dhikr")
        let didResumeAfterPausedSkip = backend.effects.contains(where: { effect in
            if case .resume(source: .adhkar) = effect { return true }
            if case .loadAndPlay(source: .adhkar, _, _, _) = effect { return true }
            return false
        })
        XCTAssertTrue(
            didResumeAfterPausedSkip,
            "Paused Lock-Screen Next skip must dispatch .play on .adhkar instead of deadlocking in .loading"
        )
        XCTAssertNotEqual(
            player.currentPlaybackStatus,
            .paused,
            "Player must no longer remain stuck in .paused after Lock-Screen Next resume"
        )
    }

    @MainActor
    func testR4ShareStudioResolvesAllFourMushafScriptsAcrossReaderStoreAndVerseActionsSheet() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_r4_share_scripts")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let player = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingAudioBackend(),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        let verse = VerseKey(surah: 2, ayah: 2)

        // 1. Canonical renderer -> settingsScript preserves all 4 scripts without collapsing .indoPak.
        XCTAssertEqual(MushafRenderer.dkV1.settingsScript, .madani1405)
        XCTAssertEqual(MushafRenderer.dkV2.settingsScript, .madani1421)
        XCTAssertEqual(MushafRenderer.dkIndopak.settingsScript, .indoPak)
        XCTAssertEqual(MushafRenderer.qcfV2.settingsScript, .qcfV2)

        // 2. Fresh untouched DB defaults to Madani 1405 (`dk_v1` -> `DigitalKhattQuranicV1.otf`)
        //    both in VerseActionsSheetView (mushafScript == nil) and AppSettingsStore.
        let freshSheet = VerseActionsSheetView(
            verseKey: verse,
            engine: engine,
            player: player,
            rewayah: .hafs,
            mushafScript: nil
        )
        XCTAssertEqual(freshSheet.effectiveMushafScript, .madani1405)
        XCTAssertEqual(freshSheet.resolvedShareCardFontFilename, "DigitalKhattQuranicV1.otf")

        let appSettings = AppSettingsStore(engine: engine)
        XCTAssertEqual(appSettings.mushafScript, .madani1405)

        // 3. Round-trip all 4 renderers through MushafReaderStore -> UserDb -> VerseActionsSheetView.
        let readerStore = MushafReaderStore(
            engine: engine,
            player: player,
            initialPage: 2,
            initialScript: appSettings.mushafScript,
            initialRewayah: .hafs
        )

        let hafsCases: [(MushafRenderer, MushafScript, String)] = [
            (.dkV1, .madani1405, "DigitalKhattQuranicV1.otf"),
            (.dkV2, .madani1421, "DigitalKhattFont.otf"),
            (.qcfV2, .qcfV2, "DigitalKhattFont.otf"),
            (.dkIndopak, .indoPak, "DigitalKhattIndoPak.otf"),
        ]

        for (renderer, expectedScript, expectedFont) in hafsCases {
            XCTAssertTrue(readerStore.setRenderer(renderer))
            XCTAssertEqual(readerStore.renderer, renderer)
            XCTAssertEqual(readerStore.activeSettingsScript, expectedScript)
            XCTAssertEqual(try engine.getAppSettings().mushafScript, expectedScript)

            let explicitSheet = VerseActionsSheetView(
                verseKey: verse,
                engine: engine,
                player: player,
                rewayah: .hafs,
                mushafScript: readerStore.renderer.settingsScript
            )
            XCTAssertEqual(explicitSheet.effectiveMushafScript, expectedScript)
            XCTAssertEqual(explicitSheet.resolvedShareCardFontFilename, expectedFont)

            let persistedFallbackSheet = VerseActionsSheetView(
                verseKey: verse,
                engine: engine,
                player: player,
                rewayah: .hafs,
                mushafScript: nil
            )
            XCTAssertEqual(persistedFallbackSheet.effectiveMushafScript, expectedScript)
            XCTAssertEqual(persistedFallbackSheet.resolvedShareCardFontFilename, expectedFont)
        }

        // IndoPak set via `setScriptOption(.indoPak)` must also preserve `.indoPak` in UserDb
        // while keeping 604p layout lookup `readerStore.script == .madani1421`.
        readerStore.setScriptOption(.madani1405)
        readerStore.setScriptOption(.indoPak)
        XCTAssertEqual(readerStore.renderer, .dkIndopak)
        XCTAssertEqual(readerStore.script, .madani1421)
        XCTAssertEqual(readerStore.activeSettingsScript, .indoPak)
        XCTAssertEqual(try engine.getAppSettings().mushafScript, .indoPak)

        // 4. Non-Hafs (Warsh) + IndoPak must resolve to DK V2 (`DigitalKhattFont.otf`)
        //    and switching MushafReaderStore to Warsh auto-gates `dkIndopak -> dkV2`.
        let warshIndoPakSheet = VerseActionsSheetView(
            verseKey: verse,
            engine: engine,
            player: player,
            rewayah: .warsh,
            mushafScript: .indoPak
        )
        XCTAssertEqual(warshIndoPakSheet.effectiveMushafScript, .indoPak)
        XCTAssertEqual(warshIndoPakSheet.resolvedShareCardFontFilename, "DigitalKhattFont.otf")

        readerStore.setRewayah(.warsh)
        XCTAssertEqual(readerStore.renderer, .dkV2)
        XCTAssertEqual(readerStore.activeSettingsScript, .madani1421)
        XCTAssertEqual(try engine.getAppSettings().mushafScript, .madani1421)
        let warshAfterGateSheet = VerseActionsSheetView(
            verseKey: verse,
            engine: engine,
            player: player,
            rewayah: readerStore.rewayah,
            mushafScript: readerStore.renderer.settingsScript
        )
        XCTAssertEqual(warshAfterGateSheet.resolvedShareCardFontFilename, "DigitalKhattFont.otf")
    }
}

@MainActor
private final class RecordingAudioBackend: AudioExecutionBackend {
    var effects: [AudioEffect] = []
    func execute(effect: AudioEffect) { effects.append(effect) }
    func configureRemoteCommands(handler: @escaping @MainActor (PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}
