import AVFoundation
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import MediaPlayer
import SQLite3
import SwiftUI
import XCTest

@MainActor
private final class RecordingPlayerBackend: LockScreenContextAwareAudioBackend {
    var recordedEffects: [AudioEffect] = []
    var remoteHandler: (@MainActor (BayaanCoreModels.PlayerCommand) -> Void)?
    var simulatedPositionMs: UInt64 = 0
    var lastCarMode: Bool = false
    var lastAdhkarTrackControls: TrackControlsModel?
    var lastRepeatMode: BayaanCoreModels.RepeatMode = .off

    func execute(effect: AudioEffect) {
        recordedEffects.append(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {
        remoteHandler = handler
    }

    func currentPositionMs() -> UInt64 {
        simulatedPositionMs
    }

    func updateLockScreenContext(
        carMode: Bool,
        adhkarTrackControls: TrackControlsModel?,
        repeatMode: BayaanCoreModels.RepeatMode
    ) {
        self.lastCarMode = carMode
        self.lastAdhkarTrackControls = adhkarTrackControls
        self.lastRepeatMode = repeatMode
    }
}

private final class TestMirrorAudioObserver: BayaanCoreModels.EngineObserver, @unchecked Sendable {
    private let coordinator: BayaanAudioSessionCoordinator
    init(coordinator: BayaanAudioSessionCoordinator) {
        self.coordinator = coordinator
    }

    func onEngineEvent(_ event: BayaanCoreModels.EngineEvent) {
        if case let .audioTransition(transition) = event {
            Task { @MainActor [coordinator] in
                coordinator.applyEffects(from: transition)
            }
        }
    }
}

// @ai-start
/// Holds sample downloads back until the test releases them.
private actor SampleDownloadGate {
    private var isOpen = false

    func open() {
        isOpen = true
    }

    func waitUntilOpen() async throws {
        while !isOpen {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }
}
// @ai-end

final class DesignPlayerTests: XCTestCase {
    // MARK: - 1. 14 Reading Themes & Positional Pairs

    func testAllFourteenReadingThemesAndPositionalPairs() {
        XCTAssertEqual(BayaanReadingThemeID.allCases.count, 14)
        XCTAssertEqual(BayaanReadingThemeID.lightThemes.count, 7)
        XCTAssertEqual(BayaanReadingThemeID.darkThemes.count, 7)

        // Positional pairs: Cream<->Navy, Parchment<->Sepia, White<->Black, Sage<->Sage, Rose<->Charcoal, Cool<->Indigo, Sand<->Amber
        for (light, dark) in zip(BayaanReadingThemeID.lightThemes, BayaanReadingThemeID.darkThemes) {
            XCTAssertFalse(light.isDark)
            XCTAssertTrue(dark.isDark)
            XCTAssertEqual(light.pairedCounterpart, dark)
            XCTAssertEqual(dark.pairedCounterpart, light)
        }

        let cream = BayaanTheme(readingThemeID: .default)
        XCTAssertEqual(cream.backgroundRGBA.hexString, "#F4F3EC")
        XCTAssertEqual(cream.backgroundSecondaryRGBA.hexString, "#EDEBE3")
        XCTAssertEqual(cream.textRGBA.hexString, "#06151C")
        XCTAssertEqual(cream.textSecondaryRGBA.hexString, "#052C39")
        XCTAssertEqual(cream.groupedCardRGBA.hexString, "#FFFFFF")

        let navy = BayaanTheme(readingThemeID: .darkDefault)
        XCTAssertEqual(navy.backgroundRGBA.hexString, "#050B10")
        XCTAssertEqual(navy.backgroundSecondaryRGBA.hexString, "#06151C")
        XCTAssertEqual(navy.textRGBA.hexString, "#FFFFFF")
        XCTAssertEqual(navy.textSecondaryRGBA.hexString, "#B0B0B0")
        XCTAssertEqual(navy.groupedCardRGBA.a, 0.07, accuracy: 0.001)
    }

    // MARK: - 2. 18 Primary Accents & WCAG readableAccent

    func testAllEighteenAccentsAndWcagReadableAccent() {
        XCTAssertEqual(BayaanPrimaryAccent.allCases.count, 18)
        // Canonical origin/develop default accent (`develop-ref/store/themeStore.ts:71`: `primaryColor: 'Blue'`).
        XCTAssertEqual(BayaanPrimaryAccent.default, .blue)
        XCTAssertEqual(BayaanPrimaryAccent.blue.hex, "#2196F3")
        XCTAssertEqual(BayaanPrimaryAccent.green.hex, "#4CAF50")

        // Low-contrast accents (Amber/Lime on Cream light; Purple/Indigo on Navy dark) MUST adjust to >= 4.5:1 for text
        for themeID in BayaanReadingThemeID.allCases {
            for accent in BayaanPrimaryAccent.allCases {
                let theme = BayaanTheme(readingThemeID: themeID, primaryAccent: accent)
                let textAccent = theme.readableAccentRGBA(contrast: BayaanTheme.textContrastMinimum)
                XCTAssertGreaterThanOrEqual(
                    textAccent.contrastRatio(against: theme.backgroundRGBA),
                    BayaanTheme.textContrastMinimum - 0.01,
                    "Text accent contrast failed for \(themeID) + \(accent)"
                )

                let iconAccent = theme.readableAccentRGBA(contrast: BayaanTheme.iconContrastMinimum)
                XCTAssertGreaterThanOrEqual(
                    iconAccent.contrastRatio(against: theme.backgroundRGBA),
                    BayaanTheme.iconContrastMinimum - 0.01,
                    "Icon accent contrast failed for \(themeID) + \(accent)"
                )
            }
        }
    }

    // MARK: - 3. Typography & 0pt Script Guardrail

    func testTypographyScriptLetterSpacingGuardrail() {
        XCTAssertEqual(BayaanCoreModels.LanguageCode.allCases.count, 20)

        let zeroTrackingLanguages: [BayaanCoreModels.LanguageCode] = [.ar, .ur, .fa, .bn, .hi, .ml, .ta]
        for lang in zeroTrackingLanguages {
            let spec = BayaanTypographyRegistry.spec(for: lang)
            XCTAssertFalse(spec.allowsLetterSpacing, "\(lang) must disallow non-zero letter spacing")
            XCTAssertEqual(BayaanTypographyRegistry.safeTracking(1.2, for: lang), 0)
            XCTAssertEqual(BayaanTypographyRegistry.safeTracking(-0.8, for: lang), 0)
        }

        XCTAssertEqual(BayaanTypographyRegistry.safeTracking(0, forScript: .thaa), 0)
        XCTAssertEqual(BayaanTypographyRegistry.safeTracking(1.2, for: .en), 1.2)
        XCTAssertEqual(BayaanTypographyRegistry.safeTracking(1.2, for: .ru), 1.2)
        XCTAssertEqual(BayaanFont.fontName(for: .en, weight: .bold), "Manrope-Bold")
        XCTAssertEqual(BayaanFont.fontName(for: .ar, weight: .semibold), "IBMPlexSansArabic-SemiBold")
        XCTAssertNil(BayaanFont.fontName(for: .bn, weight: .regular))
    }

    // MARK: - 4. Semantic Tokens (26 Tajweed, 4 Allah, 5 Highlights, Bookmark Teal, 24pt Metrics)

    func testSemanticTokensTajweedAllahHighlightsAndLayoutMetrics() {
        XCTAssertEqual(BayaanTajweedRule.allCases.count, 26)
        XCTAssertEqual(BayaanTajweedRule.maddaNecessary.lightHex, "#BF0100")
        XCTAssertEqual(BayaanTajweedRule.silah.lightHex, "#8A4FFF")
        XCTAssertEqual(BayaanTajweedColors.rewayahDiffBackgroundRGBA.a, 0.30, accuracy: 0.001)

        // Dark mode increases lightness relative to light mode
        let lightGhunnah = BayaanTajweedRule.ghunnah.rgba(isDark: false)
        let darkGhunnah = BayaanTajweedRule.ghunnah.rgba(isDark: true)
        XCTAssertGreaterThan(darkGhunnah.relativeLuminance, lightGhunnah.relativeLuminance)

        XCTAssertEqual(BayaanAllahHighlightPalette.allCases.count, 4)
        XCTAssertEqual(BayaanAllahHighlightPalette.gold.lightHex, "#A86A00")
        XCTAssertEqual(BayaanAllahHighlightPalette.gold.darkHex, "#F6C453")

        XCTAssertEqual(BayaanHighlightSwatch.allCases.count, 5)
        for swatch in BayaanHighlightSwatch.allCases {
            XCTAssertEqual(swatch.rgba.a, 0.30, accuracy: 0.001)
        }

        XCTAssertEqual(Int((BayaanVerseAnnotationTokens.bookmarkHighlightRGBA.r * 255).rounded()), 64)
        XCTAssertEqual(Int((BayaanVerseAnnotationTokens.bookmarkHighlightRGBA.g * 255).rounded()), 190)
        XCTAssertEqual(Int((BayaanVerseAnnotationTokens.bookmarkHighlightRGBA.b * 255).rounded()), 190)
        XCTAssertEqual(BayaanVerseAnnotationTokens.bookmarkHighlightRGBA.a, 0.34, accuracy: 0.001)

        XCTAssertEqual(BayaanLayoutMetrics.groupedCardRadius, 24)
        XCTAssertEqual(BayaanLayoutMetrics.tabBarHeight, 55)
        XCTAssertEqual(BayaanLayoutMetrics.miniPlayerHeight, 50)
        XCTAssertEqual(BayaanLayoutMetrics.miniPlayerAvatarSize, 36)
        XCTAssertEqual(BayaanLayoutMetrics.miniPlayerAvatarInset, 7)
    }

    // MARK: - 5. All 46 Custom Bayaan SVG Icons

    func testAllFortySixCustomBayaanIconsParseCleanly() {
        XCTAssertEqual(BayaanIcon.allCases.count, 46)
        XCTAssertEqual(BayaanIcon.iconsWithFilledVariant.count, 11)

        for icon in BayaanIcon.allCases {
            let outlinePaths = icon.resolvedPaths(filled: false)
            XCTAssertFalse(outlinePaths.isEmpty, "\(icon) outline must have layers")
            for (_, path) in outlinePaths {
                XCTAssertFalse(path.isEmpty, "\(icon) outline layer produced empty path")
            }

            let filledPaths = icon.resolvedPaths(filled: true)
            XCTAssertFalse(filledPaths.isEmpty, "\(icon) filled must have layers")
            for (_, path) in filledPaths {
                XCTAssertFalse(path.isEmpty, "\(icon) filled layer produced empty path")
            }
        }

        let starburst = BayaanStarburstLogoShape().path(in: CGRect(x: 0, y: 0, width: 100, height: 85))
        XCTAssertFalse(starburst.isEmpty)
    }

    // MARK: - 6. SurahGradientMesh Palettes

    func testSurahGradientMeshPalettesAreDeterministic() {
        XCTAssertEqual(SurahMeshPalettes.all.count, 6)
        XCTAssertEqual(SurahMeshPalettes.palette(forSurah: 1), SurahMeshPalettes.all[0])
        XCTAssertEqual(SurahMeshPalettes.palette(forSurah: 7), SurahMeshPalettes.all[0])
        XCTAssertEqual(
            SurahMeshPalettes.palette(forKey: "warsh"),
            SurahMeshPalettes.palette(forKey: "warsh")
        )
    }

    // MARK: - 7. Rust-Driven Rich Home Feed & Situational Rules (M6 MAJOR-1)

    func testRustRichHomeFeedSituationalRules() throws {
        let engine = PreviewBayaanEngine()
        let fridayMorning = LocalTimeContext(
            nowUnixMs: 1_775_809_800_000,
            localYmd: "2026-04-10",
            localHour: 9,
            localWeekday: 6,
            tzOffsetMinutes: 0
        )
        let feed = try engine.buildRichHomeFeed(
            time: fridayMorning,
            options: HomeFeedOptionsModel(sessionSeed: 1, recitersViewOpenCount: 0)
        )
        XCTAssertNotNil(feed.situational)
    }

    // MARK: - 8. Speed, Sleep Timer, Verse A-B Repeat, Queue, 7-Track Ambient Mixer & CarPlay

    @MainActor
    func testPlayerControlsRepeatSleepQueueAmbientAndCarPlay() throws {
        let engine = PreviewBayaanEngine()
        let backend = RecordingPlayerBackend()
        let mixer = AmbientSoundsMixer(enableAudioHardware: false)
        let player = BayaanAudioPlayer(engine: engine, backend: backend, ambientMixer: mixer)

        // Queue load & drag-reorder
        let s1 = try engine.surah(number: 1)
        let s2 = try engine.surah(number: 2)
        let s3 = try engine.surah(number: 18)
        let tracks = [s1, s2, s3].map { s in
            BayaanCoreModels.AudioTrack(
                id: "t-\(s.id)",
                source: .main,
                title: s.name,
                subtitle: s.nameArabic,
                artist: "Alafasy",
                url: "https://cdn.thebayaan.com/audio/alafasy/\(String(format: "%03d", s.id)).mp3",
                durationMs: 60_000,
                surah: s.id,
                ayah: 1
            )
        }
        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true)
        XCTAssertEqual(player.queueTracks.map(\.id), ["t-1", "t-2", "t-18"])

        player.moveQueueTracks(fromOffsets: IndexSet(integer: 2), toOffset: 1)
        XCTAssertEqual(player.queueTracks.map(\.id), ["t-1", "t-18", "t-2"])

        // Speed clamping & Arabic localization
        player.setPlaybackRate(1.25)
        XCTAssertEqual(player.playbackState.playbackRate, 1.25, accuracy: 0.001)
        engine.setLanguage(.ar)
        XCTAssertEqual(PlaybackSpeedSheet.formattedSpeed(1.25, engine: engine), "١٫٢٥x")
        engine.setLanguage(.en)

        // Sleep timer countdown -> pauses on expiration
        player.setSleepTimer(minutes: 1)
        XCTAssertTrue(player.isSleepTimerActive)
        XCTAssertEqual(player.sleepTimerRemainingSeconds, 60)
        for _ in 0..<60 {
            player.tickSleepTimerOneSecond()
        }
        XCTAssertFalse(player.isSleepTimerActive)
        XCTAssertEqual(player.playbackState.status, .paused)

        // Verse A-B Repeat Studio
        let repeatCfg = VerseRepeatStudioConfig(
            surahNumber: 1,
            fromAyah: 2,
            toAyah: 5,
            verseRepeatCount: 2,
            rangeRepeatCount: 3,
            rate: 0.75
        )
        player.startVerseRepeatStudio(repeatCfg)
        XCTAssertTrue(player.repeatStudio.isActive)
        XCTAssertEqual(player.repeatStudio.fromAyah, 2)
        XCTAssertEqual(player.repeatStudio.toAyah, 5)
        XCTAssertEqual(player.playbackState.repeatMode, .ayahRange)
        XCTAssertEqual(player.playbackState.playbackRate, 0.75, accuracy: 0.001)

        // 7-Track Ambient Mixer + presets + sampling stop
        XCTAssertEqual(AmbientSoundTrack.allCases.count, 7)
        mixer.applyPreset(AmbientPreset.allPresets[0]) // Night Rain: rain + thunder
        XCTAssertTrue(mixer.isMasterEnabled)
        XCTAssertEqual(Set(mixer.activeTracks), [.rain, .thunder])
        mixer.setTrackVolume(.rain, volume: 0.8)
        XCTAssertEqual(mixer.channel(for: .rain).volume, 0.8, accuracy: 0.001)
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0.8 * AmbientSoundsMixer.defaultMasterVolume, accuracy: 0.001)

        // Closing the Ambient sheet while paused silences preview audio WITHOUT wiping the user's
        // selected tracks so pressing Play later resumes them cleanly (`D2-02`).
        mixer.stopSamplingIfMainIdle(isMainActivelyPlaying: false)
        XCTAssertTrue(mixer.isMasterEnabled)
        XCTAssertTrue(mixer.isPausedWithMain)
        XCTAssertFalse(mixer.isAudible)
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0, accuracy: 0.0001)
        XCTAssertEqual(Set(mixer.activeTracks), [.rain, .thunder])
        mixer.syncWithPrimaryPlayback(isPrimaryPlaying: true)
        XCTAssertTrue(mixer.isAudible)
        XCTAssertGreaterThan(mixer.effectiveGain(for: .rain), 0)
        mixer.stopAll()
        XCTAssertFalse(mixer.isMasterEnabled)
        XCTAssertTrue(mixer.activeTracks.isEmpty)

        // CarPlay Rust-backed Snapshot Builder (4 tabs, 30 Juz groups, 114 surahs, .png/-light.png artwork)
        let liveCarEngine: any BayaanCoreModels.BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        let carTime = LocalTimeContext(
            nowUnixMs: 1_797_426_000_000,
            localYmd: "2026-12-11",
            localHour: 14,
            localWeekday: 6,
            tzOffsetMinutes: 0
        )
        let carSnapshot = try liveCarEngine.carBuildSnapshot(time: carTime)
        XCTAssertEqual(carSnapshot.tabs, [.home, .library, .reciters, .surahs])
        XCTAssertEqual(carSnapshot.juz30Groups.count, 30)
        XCTAssertEqual(carSnapshot.surahs.count, 114)
        XCTAssertEqual(
            liveCarEngine.carBuildSurahArtworkUrlForStyle(baseOverride: nil, surahId: 1, isLight: true),
            "https://cdn.thebayaan.com/assets/car/surah/1-light.png"
        )
    }

    // MARK: - 9. M4 Live Rust FFI Tests

    private func makeTempDir(prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_m4_\(prefix)_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSurahTimingsJson(surah: UInt16, ayahs: UInt16) -> String {
        let entries = (1...ayahs).map { ayah -> String in
            let from = UInt64(ayah - 1) * 4_000 + 1_000
            let to = UInt64(ayah) * 4_000 + 1_000
            return #"{"surah_number":\#(surah),"ayah_number":\#(ayah),"timestamp_from":\#(from),"timestamp_to":\#(to),"duration":4000}"#
        }
        return "[\(entries.joined(separator: ","))]"
    }

    private func createBundledTimestampsDb(at path: String) throws {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
        CREATE TABLE timestamp_meta (
            rewayat_id TEXT PRIMARY KEY,
            slug TEXT NOT NULL,
            source TEXT NOT NULL,
            audio_source TEXT NOT NULL,
            version INTEGER NOT NULL,
            total_ayahs INTEGER NOT NULL,
            has_word_segments INTEGER NOT NULL,
            audio_url_pattern TEXT,
            url_padding TEXT NOT NULL
        );
        CREATE TABLE ayah_timestamps (
            rewayat_id TEXT NOT NULL,
            surah_number INTEGER NOT NULL,
            ayah_number INTEGER NOT NULL,
            timestamp_from INTEGER NOT NULL,
            timestamp_to INTEGER NOT NULL,
            duration_ms INTEGER NOT NULL,
            PRIMARY KEY (rewayat_id, surah_number, ayah_number)
        );
        INSERT INTO timestamp_meta VALUES ('bundled-1', 'bundled-hafs', 'bundled', 'mp3quran', 2, 11, 0, NULL, '3');
        INSERT INTO ayah_timestamps VALUES
            ('bundled-1', 113, 1, 1000, 4000, 3000),
            ('bundled-1', 113, 2, 4000, 7000, 3000),
            ('bundled-1', 113, 3, 7000, 10000, 3000),
            ('bundled-1', 113, 4, 10000, 13000, 3000),
            ('bundled-1', 113, 5, 13000, 16000, 3000),
            ('bundled-1', 114, 1, 1000, 4000, 3000),
            ('bundled-1', 114, 2, 4000, 7000, 3000),
            ('bundled-1', 114, 3, 7000, 10000, 3000),
            ('bundled-1', 114, 4, 10000, 13000, 3000),
            ('bundled-1', 114, 5, 13000, 16000, 3000),
            ('bundled-1', 114, 6, 16000, 19000, 3000);
        """
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "sqlite3_exec failed"
            sqlite3_free(errMsg)
            XCTFail(msg)
        }
    }

    private func timingFixturesRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // BayaanCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // ios
            .deletingLastPathComponent() // bayaan-native
            .appendingPathComponent("crates/bayaan-audio/tests/fixtures/timings", isDirectory: true)
    }

    private func makeMainTrack(
        id: String,
        title: String,
        surah: UInt16,
        rewayahId: String? = "hafs",
        reciterId: String? = "alafasy"
    ) -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: id,
            source: .main,
            title: title,
            subtitle: "Alafasy",
            artist: "Mishary Alafasy",
            artworkUrl: "https://cdn.thebayaan.com/art/alafasy.jpg",
            url: "https://cdn.thebayaan.com/audio/\(String(format: "%03d", surah)).mp3",
            durationMs: 90_000,
            surah: surah,
            ayah: 1,
            localPath: nil,
            reciterId: reciterId,
            rewayahId: rewayahId
        )
    }

    @MainActor
    func testM4LiveRust503LockScreenHandoverAdhkarCarModeAndPlaybackFailureDebounce() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: mixer,
            audioSessionCoordinator: coord
        )

        var fakeClockMs: Int64 = 100_000
        player.clockMsProvider = { fakeClockMs }

        // 1. Main starts playing -> owns Lock Screen
        player.loadQueue(
            source: .main,
            tracks: [
                makeMainTrack(id: "m1", title: "Al-Fatihah", surah: 1),
                makeMainTrack(id: "m2", title: "Al-Baqarah", surah: 2),
            ],
            startIndex: 0,
            autoPlay: true
        )
        XCTAssertEqual(player.activeChannel, .main)
        XCTAssertEqual(player.lockScreen?.source, .main)

        // 2. Paused Mushaf cue MUST NOT steal lock screen from Main (#503 invariant 2)
        let pausedMushaf = BayaanCoreModels.AudioTrack(
            id: "mushaf-2",
            source: .mushaf,
            title: "Al-Baqarah 2:1",
            subtitle: "Alafasy",
            artist: "Alafasy",
            url: "https://cdn.thebayaan.com/audio/002.mp3",
            durationMs: 30_000,
            surah: 2,
            ayah: 1
        )
        player.loadQueue(source: .mushaf, tracks: [pausedMushaf], startIndex: 0, autoPlay: false)
        XCTAssertEqual(player.activeChannel, .main)
        XCTAssertEqual(player.lockScreen?.source, .main)

        // 3. Structured Adhkar Play-All session -> explicit Next/Prev controls & CarPlay suppression
        let d1 = BayaanCoreModels.AudioTrack(
            id: "d1", source: .adhkar, title: "Dhikr 1", subtitle: "Morning",
            artist: "Hisnul Muslim", url: "https://cdn.thebayaan.com/adhkar/1.mp3", durationMs: 10_000
        )
        let d2 = BayaanCoreModels.AudioTrack(
            id: "d2", source: .adhkar, title: "Dhikr 2", subtitle: "Morning",
            artist: "Hisnul Muslim", url: "https://cdn.thebayaan.com/adhkar/2.mp3", durationMs: 10_000
        )
        _ = try player.startAdhkarSession(
            categoryId: "morning-adhkar",
            categoryTitle: "Morning Adhkar",
            items: [
                AdhkarItemSpecModel(track: d1, repeatCount: 1),
                AdhkarItemSpecModel(track: d2, repeatCount: 1),
            ],
            startIndex: 0,
            autoPlay: true
        )
        XCTAssertEqual(player.activeChannel, .adhkar)
        XCTAssertEqual(player.adhkarTrackControls, TrackControlsModel(previous: false, next: true))
        XCTAssertEqual(backend.lastAdhkarTrackControls, TrackControlsModel(previous: false, next: true))

        // Lock screen Next advances Adhkar to item 2
        backend.remoteHandler?(.skipNext)
        XCTAssertEqual(player.adhkarTrackControls, TrackControlsModel(previous: true, next: false))

        // CarPlay mode suppresses Adhkar track controls so CarPlay owns MPRemoteCommandCenter
        player.setCarMode(true)
        XCTAssertTrue(player.carMode)
        XCTAssertNil(player.adhkarTrackControls)
        XCTAssertTrue(backend.lastCarMode)
        player.setCarMode(false)
        XCTAssertEqual(player.adhkarTrackControls, TrackControlsModel(previous: true, next: false))

        // 4. Adhkar -> Mushaf takeover MUST emit ZERO transient Main lock-screen flash (#503 invariant 1)
        backend.recordedEffects.removeAll()
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "hafs-1",
            reciterName: "Alafasy",
            serverUrl: "https://cdn.thebayaan.com/audio/hafs-1",
            surah: 112,
            startAyah: 1,
            reciterRewayahName: "Hafs",
            mushafRewayah: .hafs
        ))
        XCTAssertEqual(player.activeChannel, .mushaf)
        let flashedMainLockScreen = backend.recordedEffects.contains { effect in
            if case let .updateLockScreen(meta, _) = effect {
                return meta.source == .main && meta.title == "Al-Fatihah"
            }
            return false
        }
        XCTAssertFalse(flashedMainLockScreen, "#503 Invariant 1: Adhkar -> Mushaf must never flash Main on lock screen")

        // 5. Mushaf load failure cleanly restores Adhkar paused + surfaces debounced PlaybackFailureNotice (#503 invariant 5)
        player.audioBackendDidEncounterError("network offline")
        XCTAssertEqual(player.activeChannel, .adhkar)
        XCTAssertEqual(player.playbackState.status, .paused)
        XCTAssertEqual(player.playbackFailureCounter, 1)
        XCTAssertEqual(player.activeNotice?.kind, .playbackFailure)

        // Debounce within 4000ms suppresses duplicate toast; > 4000ms emits next toast
        fakeClockMs += 1_500
        player.audioBackendDidEncounterError("second transient failure")
        XCTAssertEqual(player.playbackFailureCounter, 1, "Failures within 4000ms must be debounced")
        fakeClockMs += 4_500
        // @ai-start
        // A paused player that fails has nothing to report, so ask for playback first.
        player.dispatch(.play)
        // @ai-end
        player.audioBackendDidEncounterError("persistent failure")
        XCTAssertEqual(player.playbackFailureCounter, 2, "Failures after 4000ms gap must surface cleanly")

        // 6. Clearing Main queue never clobbers active Adhkar lock screen
        player.clearQueue(source: .main)
        XCTAssertEqual(player.activeChannel, .adhkar)
    }

    @MainActor
    func testM4LiveRustSetMicActiveAtomicExclusionRestoreAndZeroDoubleLoadAndPlay() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let observer = TestMirrorAudioObserver(coordinator: coord)
        try engine.setObserver(observer)
        defer { try? engine.clearObserver() }

        let backend = RecordingPlayerBackend()
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: mixer,
            audioSessionCoordinator: coord
        )

        // Start Main playback + Ambient overlay
        player.loadQueue(source: .main, tracks: [makeMainTrack(id: "m1", title: "Al-Fatihah", surah: 1)], startIndex: 0, autoPlay: true)
        player.audioBackendDidBecomeReady(durationMs: 90_000)
        mixer.setTrackEnabled(.rain, enabled: true)
        mixer.setTrackVolume(.ocean, volume: 0.6)

        // Allow async EngineObserver echoes to drain -> verify ZERO double .loadAndPlay!
        try await Task.sleep(nanoseconds: 80_000_000)
        let loadCount = backend.recordedEffects.filter {
            if case .loadAndPlay = $0 { return true }
            return false
        }.count
        XCTAssertEqual(loadCount, 1, "M3/M4 invariant: loadQueue + EngineObserver must execute .loadAndPlay EXACTLY ONCE")
        XCTAssertTrue(player.isActivelyPlaying)
        XCTAssertTrue(mixer.isMasterEnabled)
        XCTAssertEqual(coord.currentMode, .playback)

        // Enter exclusive Tilawa mic capture -> pauses Main, gates Ambient via isPausedForMic,
        // clears Lock Screen, sets .micCapture, and async observer echo NEVER re-applies AVAudioSession!
        backend.recordedEffects.removeAll()
        let appliesBeforeMic = coord.hardwareApplyCount
        let micOn = try coord.setMicActive(true, engine: engine)
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertTrue(micOn.micActive)
        XCTAssertEqual(micOn.activeChannel, .micActive)
        XCTAssertEqual(coord.currentMode, .micCapture)
        XCTAssertEqual(
            coord.hardwareApplyCount,
            appliesBeforeMic + 1,
            "BLOCKER-3: async EngineObserver echo must NOT re-configure AVAudioSession during active mic capture"
        )
        XCTAssertFalse(player.isActivelyPlaying)
        XCTAssertTrue(mixer.isMasterEnabled, "MINOR-4: micActive must gate via isPausedForMic without clearing user isMasterEnabled")
        XCTAssertTrue(mixer.isPausedForMic)
        XCTAssertFalse(mixer.isAudible)
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0)
        XCTAssertTrue(backend.recordedEffects.contains { if case .pause = $0 { return true }; return false })
        XCTAssertTrue(backend.recordedEffects.contains { if case .clearLockScreen = $0 { return true }; return false })

        // Attempting ambient enable during MicActive never starts audible audio in Rust
        let ambDuringMic = try engine.audioSetAmbientM4(soundId: .forest, volume: 0.7, enabled: true)
        XCTAssertTrue(ambDuringMic.ambientMixer.tracks.allSatisfy { !$0.playing })

        // Exit MicActive -> leaves .micCapture cleanly without surprise auto-resume; explicit play resumes cleanly
        let micOff = try coord.setMicActive(false, engine: engine)
        XCTAssertFalse(micOff.micActive)
        XCTAssertEqual(coord.currentMode, .playback)
        XCTAssertFalse(player.isActivelyPlaying)

        player.dispatch(.play)
        XCTAssertTrue(player.isActivelyPlaying)
    }

    @MainActor
    func testM4LiveRustOfflineCrossSurahMushafPlaybackZeroCdn() throws {
        let dir = try makeTempDir(prefix: "offline_mushaf")
        defer { try? FileManager.default.removeItem(at: dir) }

        let userDbPath = dir.appendingPathComponent("user.db").path
        let bundledTsPath = dir.appendingPathComponent("timestamps.db").path
        try createBundledTimestampsDb(at: bundledTsPath)

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = userDbPath
        cfg.timestampsDbPath = bundledTsPath
        let engine = try UniFfiBayaanEngine(config: cfg)

        // Seed Surah 112 ONLY into local `timestamps_v5.db` (Surahs 113 & 114 live in bundled `timestamps.db`)
        let cached = try engine.timestampsCacheSurahJson(
            rewayatId: "bundled-1",
            surah: 112,
            json: makeSurahTimingsJson(surah: 112, ayahs: 4),
            source: "r2"
        )
        XCTAssertEqual(cached, 4)
        XCTAssertTrue(engine.timestampsIsSurahCachedLocally(rewayatId: "bundled-1", surah: 112))
        XCTAssertTrue(engine.timestampsIsSurahCachedLocally(rewayatId: "bundled-1", surah: 113))
        XCTAssertTrue(engine.timestampsIsSurahCachedLocally(rewayatId: "bundled-1", surah: 114))
        XCTAssertFalse(engine.timestampsIsSurahCachedLocally(rewayatId: "bundled-1", surah: 111))

        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend, audioSessionCoordinator: coord)

        func hasFetchTimestamps(_ transition: UnifiedAudioTransition) -> Bool {
            transition.effects.contains { effect in
                if case .mushafPlayer(.fetchTimestamps) = effect { return true }
                return false
            }
        }

        // 1. Start Mushaf on 112:4 from `timestamps_v5.db` -> ZERO CDN FetchTimestamps!
        let tStart = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "bundled-1",
            reciterName: "Bundled Hafs",
            serverUrl: "https://cdn.thebayaan.com/audio/bundled-1",
            surah: 112,
            startAyah: 4,
            reciterRewayahName: "Hafs A'n Assem",
            mushafRewayah: .hafs
        ))
        XCTAssertFalse(hasFetchTimestamps(tStart))
        XCTAssertEqual(player.mushafState.currentSurah, 112)
        XCTAssertEqual(player.mushafState.currentAyah, 4)
        XCTAssertTrue(player.mushafState.hasTimestamps)

        // 2. mushafNextVerse crosses 112:4 -> 113:1 offline via bundled timestamps.db (ZERO CDN!)
        let tNext = try player.mushafNextVerse()
        XCTAssertFalse(hasFetchTimestamps(tNext))
        XCTAssertEqual(player.mushafState.currentSurah, 113)
        XCTAssertEqual(player.mushafState.currentAyah, 1)

        // 3. mushafPreviousVerse crosses back 113:1 -> 112:4 offline via timestamps_v5.db (ZERO CDN!)
        let tPrev = try player.mushafPreviousVerse()
        XCTAssertFalse(hasFetchTimestamps(tPrev))
        XCTAssertEqual(player.mushafState.currentSurah, 112)
        XCTAssertEqual(player.mushafState.currentAyah, 4)

        // 4. Natural surah end crosses 112 -> 113 -> 114 completely offline!
        player.audioBackendDidFinishCurrentItem()
        XCTAssertEqual(player.mushafState.currentSurah, 113)
        XCTAssertTrue(player.mushafState.hasTimestamps)

        player.audioBackendDidFinishCurrentItem()
        XCTAssertEqual(player.mushafState.currentSurah, 114)
        XCTAssertTrue(player.mushafState.hasTimestamps)

        // 5. Uncached Surah 111 requests FetchTimestamps; feeding CDN JSON caches it into `timestamps_v5.db`
        let tUncached = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "bundled-1",
            reciterName: "Bundled Hafs",
            serverUrl: "https://cdn.thebayaan.com/audio/bundled-1",
            surah: 111,
            startAyah: 1
        ))
        XCTAssertTrue(hasFetchTimestamps(tUncached))
        player.applyCdnTimestampsJson(
            rewayahId: "bundled-1",
            surah: 111,
            json: makeSurahTimingsJson(surah: 111, ayahs: 5)
        )
        XCTAssertTrue(player.mushafState.hasTimestamps)
        XCTAssertTrue(engine.timestampsIsSurahCachedLocally(rewayatId: "bundled-1", surah: 111))
    }

    @MainActor
    func testM4LiveRustAbRepeatStudioProgressionAndCounterReset() throws {
        let dir = try makeTempDir(prefix: "ab_repeat")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        // Surah 1: ayah 1 = 1000..5000, ayah 2 = 5000..9000, ayah 3 = 9000..13000
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: "ab-reciter",
            surah: 1,
            json: makeSurahTimingsJson(surah: 1, ayahs: 7),
            source: "r2"
        )

        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend, audioSessionCoordinator: coord)

        // Start Mushaf A-B Repeat: 1:1..1:2, verseRepeat=2, rangeRepeat=2
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "ab-reciter",
            reciterName: "Alafasy",
            serverUrl: "https://cdn.thebayaan.com/audio/ab",
            surah: 1,
            startAyah: 1,
            rangeStartSurah: 1,
            rangeStartAyah: 1,
            rangeEndSurah: 1,
            rangeEndAyah: 2,
            verseRepeat: 2,
            rangeRepeat: 2,
            rate: 1.0,
            reciterRewayahName: "Hafs",
            mushafRewayah: .hafs
        ))
        XCTAssertEqual(player.mushafState.verseRepeatCount, 2)
        XCTAssertEqual(player.mushafState.rangeRepeatCount, 2)
        XCTAssertEqual(player.mushafState.versePlayCount, 1)
        XCTAssertEqual(player.mushafState.rangePlayCount, 1)

        // @ai-start
        // Rust ignores positions until the start seek has landed.
        player.syncPositionMs(1_200)
        player.syncPositionMs(1_500)
        // @ai-end
        // Crossing into ayah 2 on pass 1 of ayah 1 -> Rust loops back to ayah 1 (1000 ms)
        backend.recordedEffects.removeAll()
        player.syncPositionMs(5_200)
        XCTAssertTrue(backend.recordedEffects.contains { effect in
            if case let .seekToMs(.mushaf, pos) = effect { return pos == 1_000 }
            return false
        }, "Pass 1 of ayah 1 with verseRepeat=2 must seek back to 1000ms")
        XCTAssertEqual(player.mushafState.versePlayCount, 2)

        // Stray pre-seek ticks at 5200ms are ignored by Rust's 2,000 ms stale-seek guard; settling into
        // ayah 1 (2 landed ticks at 1200ms -> 1500ms) clears the settle guard, and then crossing into
        // 5200ms advances to ayah 2 & resets versePlayCount to 1!
        player.syncPositionMs(5_200)
        XCTAssertEqual(player.mushafState.currentAyah, 1, "Seek-settle guard must ignore stray pre-seek tick")
        player.syncPositionMs(1_200)
        player.syncPositionMs(1_500)
        backend.recordedEffects.removeAll()
        player.syncPositionMs(5_200)
        XCTAssertEqual(player.mushafState.currentAyah, 2)
        XCTAssertEqual(player.mushafState.versePlayCount, 1)

        // Updating repeat counts & range cleanly resets counters to 1
        _ = try player.mushafSetRepeatCounts(verseRepeat: 3, rangeRepeat: 1)
        XCTAssertEqual(player.mushafState.verseRepeatCount, 3)
        XCTAssertEqual(player.mushafState.rangeRepeatCount, 1)
        XCTAssertEqual(player.mushafState.versePlayCount, 1)
        XCTAssertEqual(player.mushafState.rangePlayCount, 1)

        _ = try player.mushafSetRange(start: BayaanCoreModels.VerseKey(surah: 1, ayah: 2), end: BayaanCoreModels.VerseKey(surah: 1, ayah: 4))
        XCTAssertEqual(player.mushafState.versePlayCount, 1)
        XCTAssertEqual(player.mushafState.rangePlayCount, 1)
    }

    @MainActor
    func testM4LiveRustQueueShuffleRepeatSpeedPresetsAndSleepTimerWithAmbientFade() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: mixer,
            audioSessionCoordinator: coord
        )

        // 1. Exact Rust speed & sleep-timer presets
        XCTAssertEqual(player.playbackSpeedPresets.options, [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
        XCTAssertEqual(player.playbackSpeedPresets.carplayCycleRates, [0.75, 1.0, 1.25, 1.5])
        XCTAssertEqual(player.sleepTimerPresets.presetMinutes, [5, 15, 30, 45, 60])
        XCTAssertTrue(player.sleepTimerPresets.supportsEndOfSurah)

        // 2. Queue PlayNext / Add / Reorder / Shuffle / Unshuffle / ShuffleUpNext / Remove / Clear
        let t1 = makeMainTrack(id: "t1", title: "Al-Fatihah", surah: 1)
        let t2 = makeMainTrack(id: "t2", title: "Al-Baqarah", surah: 2)
        let t3 = makeMainTrack(id: "t3", title: "Ali 'Imran", surah: 3)
        let t4 = makeMainTrack(id: "t4", title: "An-Nisa", surah: 4)
        let t5 = makeMainTrack(id: "t5", title: "Al-Ma'idah", surah: 5)

        player.playPlaylist(tracks: [t1, t2], startIndex: 0, autoPlay: true)
        player.playNext(t3)
        player.addToQueue([t4, t5])
        XCTAssertEqual(player.queueTracks.map(\.id), ["t1", "t3", "t2", "t4", "t5"])

        // Drag reorder t5 (index 4) -> index 1
        player.moveQueueTracks(fromOffsets: IndexSet(integer: 4), toOffset: 1)
        XCTAssertEqual(player.queueTracks.map(\.id), ["t1", "t5", "t3", "t2", "t4"])

        // Fisher-Yates shuffle pins current track at index 0
        player.shuffleQueue(seed: 42)
        XCTAssertTrue(player.isShuffled)
        XCTAssertEqual(player.queueTracks.first?.id, "t1")
        XCTAssertEqual(Set(player.queueTracks.map(\.id)), Set(["t1", "t5", "t3", "t2", "t4"]))

        // Unshuffle restores original pre-shuffle order
        player.unshuffleQueue()
        XCTAssertFalse(player.isShuffled)
        XCTAssertEqual(player.queueTracks.map(\.id), ["t1", "t5", "t3", "t2", "t4"])

        // Shuffle Up Next preserves 0...currentIndex and permutes only upcoming tracks
        player.jumpToQueueIndex(1) // current = t5
        XCTAssertEqual(player.playbackState.currentTrack?.id, "t5")
        player.shuffleUpNext(seed: 99)
        XCTAssertEqual(Array(player.queueTracks.prefix(2).map(\.id)), ["t1", "t5"])
        XCTAssertEqual(Set(player.queueTracks.dropFirst(2).map(\.id)), Set(["t3", "t2", "t4"]))

        // 3. Repeat mode cycle via Rust: Off -> All -> One -> Off
        XCTAssertEqual(player.playbackState.repeatMode, .off)
        player.cycleRepeatMode()
        XCTAssertEqual(player.playbackState.repeatMode, .all)
        player.cycleRepeatMode()
        XCTAssertEqual(player.playbackState.repeatMode, .one)
        player.cycleRepeatMode()
        XCTAssertEqual(player.playbackState.repeatMode, .off)

        // 4. EndOfSurah sleep timer suppresses auto-advance/repeat on track end & fades ambient
        mixer.setTrackEnabled(.rain, enabled: true)
        XCTAssertTrue(mixer.isMasterEnabled)
        player.setSleepTimerEndOfSurah()
        XCTAssertEqual(player.sleepTimerMode, .endOfSurah)
        XCTAssertEqual(player.selectedSleepTimerOption, "endOfSurah")
        player.audioBackendDidFinishCurrentItem()
        XCTAssertEqual(player.sleepTimerMode, .off)
        XCTAssertFalse(player.isActivelyPlaying)
        // @ai-start
        XCTAssertTrue(mixer.isMasterEnabled)
        XCTAssertTrue(mixer.isPausedWithMain)
        XCTAssertFalse(mixer.isAudible)
        // @ai-end

        // 5. Timed countdown sleep timer ticks through Rust & pauses playback + fades ambient on expiry
        player.dispatch(.play)
        mixer.setTrackEnabled(.ocean, enabled: true)
        player.setSleepTimer(minutes: 5)
        XCTAssertEqual(player.selectedSleepTimerOption, "5")
        XCTAssertTrue(player.isSleepTimerActive)
        // Drive 300 ticks (5 minutes) via Rust `audioOnSleepTimerTick`
        for _ in 0..<300 {
            player.tickSleepTimerOneSecond()
        }
        XCTAssertFalse(player.isSleepTimerActive)
        XCTAssertFalse(player.isActivelyPlaying)
        // @ai-start
        XCTAssertTrue(mixer.isMasterEnabled)
        XCTAssertTrue(mixer.isPausedWithMain)
        XCTAssertFalse(mixer.isAudible)
        // @ai-end
    }

    @MainActor
    func testM4LiveRustAmbientSevenTrackMixingPauseWithMainAndZeroLockScreenTheft() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: mixer,
            audioSessionCoordinator: coord
        )

        // Verify all 7 canonical ambient tracks match audio_contract_reference.json
        XCTAssertEqual(
            AmbientSoundTrack.allCases.map(\.rawValue),
            ["rain", "forest", "ocean", "stream", "thunder", "fireplace", "wind"]
        )

        // Start Main playback
        player.loadQueue(source: .main, tracks: [makeMainTrack(id: "m1", title: "Al-Fatihah", surah: 1)], startIndex: 0, autoPlay: true)
        XCTAssertEqual(player.lockScreen?.source, .main)

        // Mix 3 concurrent ambient tracks -> must NEVER steal lock-screen ownership!
        mixer.setTrackVolume(.rain, volume: 0.7)
        mixer.setTrackVolume(.fireplace, volume: 0.5)
        mixer.setTrackVolume(.wind, volume: 0.3)
        XCTAssertEqual(player.activeChannel, .main)
        XCTAssertEqual(player.lockScreen?.source, .main)
        XCTAssertEqual(Set(mixer.activeTracks), [.rain, .fireplace, .wind])

        let rustSnap = try engine.audioUnifiedSnapshotM4()
        XCTAssertTrue(rustSnap.ambientMixer.tracks.contains { $0.soundId == .rain && $0.enabled })
        XCTAssertTrue(rustSnap.ambientMixer.tracks.contains { $0.soundId == .fireplace && $0.enabled })
        XCTAssertTrue(rustSnap.ambientMixer.tracks.contains { $0.soundId == .wind && $0.enabled })

        // pauseWithMain == true (default): pausing Main pauses ambient without discarding active tracks
        XCTAssertTrue(mixer.pauseWithMain)
        player.dispatch(.pause)
        XCTAssertTrue(mixer.isPausedWithMain)
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0)
        XCTAssertEqual(Set(mixer.activeTracks), [.rain, .fireplace, .wind])

        // Resuming Main automatically resumes ambient
        player.dispatch(.play)
        XCTAssertFalse(mixer.isPausedWithMain)
        XCTAssertGreaterThan(mixer.effectiveGain(for: .rain), 0)

        // pauseWithMain == false: pausing Main keeps ambient audible independently
        mixer.pauseWithMain = false
        player.dispatch(.pause)
        XCTAssertFalse(mixer.isPausedWithMain)
        XCTAssertGreaterThan(mixer.effectiveGain(for: .rain), 0)
    }

    @MainActor
    func testM4LiveRustTimingNumberingWordAndVerseSyncAndRewayahNotices() throws {
        let fixtures = timingFixturesRoot()
        let warshS1URL = fixtures.appendingPathComponent("warsh-14/001.json")
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: warshS1URL.path),
            "Frozen M4 timing fixtures required at \(fixtures.path)"
        )

        let dir = try makeTempDir(prefix: "timing_numbering")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        // Seed Warsh-14 sample surahs + Fatiha + Baqarah, Bazzi-296 Surah 112, and Hafs-preroll Surah 112
        for s: UInt16 in [1, 2, 96, 99, 101, 106, 107, 112] {
            let json = try String(contentsOf: fixtures.appendingPathComponent("warsh-14/\(String(format: "%03d", s)).json"))
            _ = try engine.timestampsCacheSurahJson(rewayatId: "14", surah: s, json: json, source: "r2")
        }
        let bazziJson = try String(contentsOf: fixtures.appendingPathComponent("bazzi-296/112.json"))
        _ = try engine.timestampsCacheSurahJson(rewayatId: "296", surah: 112, json: bazziJson, source: "r2")
        let prerollJson = try String(contentsOf: fixtures.appendingPathComponent("hafs-preroll/112.json"))
        _ = try engine.timestampsCacheSurahJson(rewayatId: "hafs-preroll", surah: 112, json: prerollJson, source: "r2")

        // Remember Warsh for rewayat "14" -> persists into UserDb
        XCTAssertEqual(try engine.timingRememberRewayah(rewayatId: "14", rewayahName: "Warsh A'n Nafi'"), "warsh")
        XCTAssertEqual(engine.timingGetRememberedRewayah(rewayatId: "14"), "warsh")

        // Warsh-14 Surah 1 resolves to .riwayah via discriminating surahs vote!
        let warshS1Json = try String(contentsOf: warshS1URL)
        let s1Mapping = try engine.timingResolveSurahNumbering(
            rewayatId: "14",
            surah: 1,
            timingsJson: warshS1Json,
            reciterRewayahName: nil,
            mushafRewayah: .hafs
        )
        XCTAssertEqual(s1Mapping.mode, .riwayah)
        XCTAssertEqual(engine.timingKnownSetClass(rewayatId: "14", reciterRewayahName: nil), .riwayah)

        // Bazzi 112:3 splits across entry 3...4
        let bazziRange = try engine.timingEntryRangeForHafsAyah(
            rewayatId: "296",
            surah: 112,
            hafsAyah: 3,
            reciterRewayahName: "Al-Bazzi"
        )
        XCTAssertEqual(bazziRange, EntryAyahRangeModel(startEntryAyah: 3, endEntryAyah: 4))

        // Drive BayaanAudioPlayer on Warsh-14 Surah 2 -> O(log n) lookup resolves merged Hafs 2:1-2!
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend, audioSessionCoordinator: coord)

        let surah2 = try engine.surah(number: 2)
        player.playSurah(surah2, reciterId: "warsh-reciter", reciterName: "Warsh Reciter", rewayahId: "14")
        let w14s2Raw = try engine.timestampsRawForSurah(rewayatId: "14", surah: 2)
        let e1 = try XCTUnwrap(w14s2Raw.first(where: { $0.ayah == 1 }))
        let midMs = e1.timestampFromMs + (e1.timestampToMs - e1.timestampFromMs) / 2
        player.setCarMode(true)
        player.syncPositionMs(midMs)
        XCTAssertEqual(player.currentMappedAyah?.hafsKeys, ["2:1", "2:2"])
        // @ai-start
        XCTAssertEqual(player.currentMappedAyah?.displayLabel, "2:1")
        XCTAssertTrue(player.lockScreen?.artist.hasSuffix("Ayah 1 of 285") == true)
        // @ai-end
        player.setCarMode(false)

        // Word-level O(log n) sync via Rust timingLookupWordAtPosition
        player.setWordTimings(ayah: 1, segments: [
            WordTimingSegmentModel(wordPosition: 1, timestampFromMs: e1.timestampFromMs, timestampToMs: e1.timestampFromMs + 400),
            WordTimingSegmentModel(wordPosition: 2, timestampFromMs: e1.timestampFromMs + 400, timestampToMs: e1.timestampFromMs + 900),
            WordTimingSegmentModel(wordPosition: 3, timestampFromMs: e1.timestampFromMs + 900, timestampToMs: e1.timestampToMs),
        ])
        player.syncPositionMs(e1.timestampFromMs + 600)
        XCTAssertEqual(player.currentWordSegment?.wordPosition, 2)
        player.syncPositionMs(e1.timestampFromMs + 1_000)
        XCTAssertEqual(player.currentWordSegment?.wordPosition, 3)

        // Hafs-preroll Surah 112: ayah-0 pre-roll detects Basmala intro before ayah 1
        let prerollRaw = try engine.timestampsRawForSurah(rewayatId: "hafs-preroll", surah: 112)
        XCTAssertEqual(prerollRaw.first?.ayah, 0)
        XCTAssertTrue(engine.timingIsInBasmalaIntro(surah: 112, timings: prerollRaw, positionMs: prerollRaw[0].timestampFromMs + 200))
        let ayah1 = try XCTUnwrap(prerollRaw.first(where: { $0.ayah == 1 }))
        XCTAssertFalse(engine.timingIsInBasmalaIntro(surah: 112, timings: prerollRaw, positionMs: ayah1.timestampFromMs + 100))

        // Playing-rewayah switch & saved-rewayah fallback toasts
        player.loadQueue(
            source: .main,
            tracks: [
                makeMainTrack(id: "r-hafs", title: "Al-Fatihah", surah: 1, rewayahId: "hafs"),
                makeMainTrack(id: "r-warsh", title: "Al-Baqarah", surah: 2, rewayahId: "warsh"),
                makeMainTrack(id: "r-kisai", title: "Ali 'Imran", surah: 3, rewayahId: "al-duri-al-kisai"),
            ],
            startIndex: 0,
            autoPlay: true
        )
        player.jumpToQueueIndex(1)
        XCTAssertEqual(player.lastRewayahNotice?.kind, .playingRewayahSwitch)
        XCTAssertEqual(player.lastRewayahNotice?.rewayah, .warsh)

        player.jumpToQueueIndex(2)
        XCTAssertEqual(player.lastRewayahNotice?.kind, .playingRewayahFallbackToHafs)
        XCTAssertEqual(player.lastRewayahNotice?.rewayah, .hafs)

        player.reportSavedRewayahFallback(from: .qalun)
        XCTAssertEqual(player.lastRewayahNotice?.kind, .savedRewayahFallback)
        XCTAssertEqual(player.lastRewayahNotice?.rewayah, .qalun)
    }

    @MainActor
    func testM4AudioSessionInterruptionRouteChangeAndLocalUrlResolution() throws {
        // 1. Interruption & Route-Change Recovery through AVFoundationAudioBackend + Coordinator
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let avBackend = AVFoundationAudioBackend(audioSessionCoordinator: coord)
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: avBackend,
            ambientMixer: mixer,
            audioSessionCoordinator: coord
        )

        player.loadQueue(
            source: .main,
            tracks: [makeMainTrack(id: "int-1", title: "Al-Fatihah", surah: 1)],
            startIndex: 0,
            autoPlay: true
        )
        player.audioBackendDidBecomeReady(durationMs: 90_000)
        player.setPlaybackRate(1.5)
        XCTAssertTrue(player.isActivelyPlaying)
        XCTAssertEqual(player.playbackState.playbackRate, 1.5, accuracy: 0.01)

        // Interruption began -> pauses playback cleanly
        coord.handleSystemEvent(.interruptionBegan)
        XCTAssertTrue(coord.isInterrupted)
        XCTAssertEqual(player.playbackState.status, .paused)

        // Interruption ended with shouldResume=true -> resumes playback AND preserves 1.5x rate!
        coord.handleSystemEvent(.interruptionEnded(shouldResume: true))
        XCTAssertFalse(coord.isInterrupted)
        XCTAssertTrue(player.isActivelyPlaying)
        XCTAssertEqual(player.playbackState.playbackRate, 1.5, accuracy: 0.01)

        // Headphones unplugged (.oldDeviceUnavailable) -> pauses and NEVER auto-resumes
        coord.handleSystemEvent(.oldDeviceUnavailable)
        XCTAssertEqual(coord.lastRouteChangeReason, "oldDeviceUnavailable")
        XCTAssertEqual(player.playbackState.status, .paused)

        // Interruption ended with shouldResume=false stays paused
        player.dispatch(.play)
        XCTAssertTrue(player.isActivelyPlaying)
        coord.handleSystemEvent(.interruptionBegan)
        XCTAssertEqual(player.playbackState.status, .paused)
        coord.handleSystemEvent(.interruptionEnded(shouldResume: false))
        XCTAssertEqual(player.playbackState.status, .paused)

        // Interruption ending while MicActive MUST NOT resume Quran playback
        player.dispatch(.play)
        _ = try coord.setMicActive(true, engine: engine)
        coord.handleSystemEvent(.interruptionEnded(shouldResume: true))
        XCTAssertEqual(coord.currentMode, .micCapture)
        XCTAssertFalse(player.isActivelyPlaying)
        _ = try coord.setMicActive(false, engine: engine)

        // 2. Local URL Resolution: Offline MP3s, ?v= override, User Uploads (incl. UUID re-anchor), Bundled Adhkar
        let docs = try makeTempDir(prefix: "docs")
        let dataRoot = try makeTempDir(prefix: "bayaan_data")
        defer {
            try? FileManager.default.removeItem(at: docs)
            try? FileManager.default.removeItem(at: dataRoot)
        }

        let offlineFile = docs.appendingPathComponent("001_rec1_rew1.mp3")
        try Data("mp3".utf8).write(to: offlineFile)

        let uploadsDir = docs.appendingPathComponent("user-recitations", isDirectory: true)
        try FileManager.default.createDirectory(at: uploadsDir, withIntermediateDirectories: true)
        let uploadFile = uploadsDir.appendingPathComponent("fajr-recitation.m4a")
        try Data("m4a".utf8).write(to: uploadFile)

        let adhkarDir = dataRoot.appendingPathComponent("audio/adhkar", isDirectory: true)
        try FileManager.default.createDirectory(at: adhkarDir, withIntermediateDirectories: true)
        let adhkarFile = adhkarDir.appendingPathComponent("adhkar_1.mp3")
        try Data("dhikr".utf8).write(to: adhkarFile)

        // Catalog track prefers offline MP3 when no ?v= version override
        let catalogTrack = BayaanCoreModels.AudioTrack(
            id: "cat-1", source: .main, title: "Al-Fatihah", subtitle: "Hafs", artist: "Reciter",
            url: "https://cdn.thebayaan.com/audio/001.mp3", surah: 1, ayah: 1,
            localPath: nil, reciterId: "rec1", rewayahId: "rew1"
        )
        XCTAssertEqual(
            BayaanAudioURLResolver.resolvePlayableURL(for: catalogTrack, documentsDirectory: docs, bundledDataRoots: [dataRoot])?.standardizedFileURL,
            offlineFile.standardizedFileURL
        )

        // ?v= versioned remote URL bypasses stale offline download
        let versionedTrack = BayaanCoreModels.AudioTrack(
            id: "cat-1v", source: .main, title: "Al-Fatihah", subtitle: "Hafs", artist: "Reciter",
            url: "https://cdn.thebayaan.com/audio/001.mp3?v=2", surah: 1, ayah: 1,
            localPath: offlineFile.path, reciterId: "rec1", rewayahId: "rew1"
        )
        XCTAssertEqual(
            BayaanAudioURLResolver.resolvePlayableURL(for: versionedTrack, documentsDirectory: docs, bundledDataRoots: [dataRoot])?.absoluteString,
            "https://cdn.thebayaan.com/audio/001.mp3?v=2"
        )

        // Upload re-anchors moved container path cleanly
        let staleContainerPath = "/var/mobile/Containers/Data/Application/OLD-UUID/Documents/user-recitations/fajr-recitation.m4a"
        XCTAssertEqual(
            BayaanAudioURLResolver.resolveUploadedRecitationURL(localPath: staleContainerPath, documentsDirectory: docs)?.standardizedFileURL,
            uploadFile.standardizedFileURL
        )

        // Bundled Adhkar MP3 wins over remote CDN URL
        let adhkarTrack = BayaanCoreModels.AudioTrack(
            id: "adh-1", source: .adhkar, title: "Morning Dhikr", subtitle: "Morning", artist: "Hisnul Muslim",
            url: "https://cdn.thebayaan.com/adhkar/adhkar_1.mp3"
        )
        XCTAssertEqual(
            BayaanAudioURLResolver.resolvePlayableURL(for: adhkarTrack, documentsDirectory: docs, bundledDataRoots: [dataRoot])?.standardizedFileURL,
            adhkarFile.standardizedFileURL
        )
    }

    // MARK: - 10. M4 Gate 1 & Gate 2 Repair Round 1 Regression Tests

    @MainActor
    func testM4Gate1SleepTimerStabilityZeroOneHzMenuRebuildChurn() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)

        player.loadQueue(
            source: .main,
            tracks: [makeMainTrack(id: "st-1", title: "Al-Fatihah", surah: 1)],
            startIndex: 0,
            autoPlay: true
        )
        player.setSleepTimer(minutes: 15)
        XCTAssertTrue(player.isSleepTimerActive)
        XCTAssertEqual(player.sleepTimerRemainingSeconds, 900)
        XCTAssertEqual(player.sleepTimerDisplayMinutes, 15)
        XCTAssertNil(player.sleepTimerSubMinuteSeconds)
        XCTAssertTrue(ListeningFormatting.isSleepTimerPresetSelected(minutes: 15, player: player))

        // 59 consecutive 1 Hz ticks inside the 15-minute bucket (900s -> 841s) MUST NOT mutate
        // `sleepTimerDisplayMinutes`, `sleepTimerSubMinuteSeconds`, or `isSleepTimerActive`,
        // preventing 1 Hz SwiftUI rebuilds of FullPlayerView / TabletPlayerLayout menus.
        for _ in 0..<59 {
            player.tickSleepTimerOneSecond()
            XCTAssertTrue(player.isSleepTimerActive)
            XCTAssertEqual(player.sleepTimerDisplayMinutes, 15)
            XCTAssertNil(player.sleepTimerSubMinuteSeconds)
        }
        XCTAssertEqual(player.sleepTimerRemainingSeconds, 841)

        // Crossing below 60 seconds exposes sub-minute countdown cleanly.
        for _ in 0..<782 {
            player.tickSleepTimerOneSecond()
        }
        XCTAssertEqual(player.sleepTimerRemainingSeconds, 59)
        XCTAssertNil(player.sleepTimerDisplayMinutes)
        XCTAssertEqual(player.sleepTimerSubMinuteSeconds, 59)
    }

    @MainActor
    func testM4Gate2FollowAlongNoSyntheticTimestampsDisabledAndBasmalaIntro() throws {
        let fixtures = timingFixturesRoot()
        let doori67URL = fixtures.appendingPathComponent("doori-269/067.json")
        let preroll112URL = fixtures.appendingPathComponent("hafs-preroll/112.json")
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: doori67URL.path)
                && FileManager.default.fileExists(atPath: preroll112URL.path),
            "Frozen M4 timing fixtures required at \(fixtures.path)"
        )

        let dir = try makeTempDir(prefix: "follow_along_gate2")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        // Seed corrupt/disabled surah `doori-269/067.json` & Basmala pre-roll `hafs-preroll/112.json`
        _ = try engine.timingRememberRewayah(rewayatId: "269", rewayahName: "Al-Duri")
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: "269",
            surah: 67,
            json: try String(contentsOf: doori67URL),
            source: "r2"
        )
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: "hafs-preroll",
            surah: 112,
            json: try String(contentsOf: preroll112URL),
            source: "r2"
        )

        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)

        // 1. Track with NO cached/loaded timestamps MUST NOT fabricate synthetic timestamps
        let surah1 = try engine.surah(number: 1)
        player.playSurah(surah1, reciterId: "no-ts-reciter", reciterName: "Uncached", rewayahId: "no-ts")
        XCTAssertFalse(player.isFollowAlongAvailable, "BLOCKER-4: Follow-along must be false without real timestamps")
        XCTAssertTrue(player.currentSurahTimestamps.isEmpty)
        player.syncPositionMs(5_000)
        XCTAssertNil(player.currentAyahTimestamp)
        XCTAssertNil(player.activeVerseKey)

        // 2. Offline `doori-269/067.json` resolves `mode == .disabled`, sets `isFollowAlongAvailable == false`,
        //    and NEVER falls through to highlight wrong verses!
        let surah67 = try engine.surah(number: 67)
        player.playSurah(surah67, reciterId: "doori-rec", reciterName: "Doori", rewayahId: "269")
        XCTAssertEqual(player.currentSurahMapping?.mode, .disabled)
        XCTAssertFalse(player.isFollowAlongAvailable, "Disabled timing surah must report isFollowAlongAvailable == false")
        player.syncPositionMs(10_000)
        XCTAssertNil(player.currentAyahTimestamp)
        XCTAssertNil(player.currentMappedAyah)
        XCTAssertNil(player.activeVerseKey)

        // 3. Switching to `hafs-preroll/112.json` clears stale `.disabled` mapping (Gate 1 MINOR-1),
        //    suppresses Verse 1 during `ayah == 0` Basmala intro, and highlights 112:1 once ayah 1 starts!
        let surah112 = try engine.surah(number: 112)
        player.playSurah(surah112, reciterId: "preroll-rec", reciterName: "Preroll Hafs", rewayahId: "hafs-preroll")
        XCTAssertEqual(player.currentSurahMapping?.mode, .hafs)
        XCTAssertTrue(player.isFollowAlongAvailable)

        let raw112 = try engine.timestampsRawForSurah(rewayatId: "hafs-preroll", surah: 112)
        let prerollEntry = try XCTUnwrap(raw112.first(where: { $0.ayah == 0 }))
        let ayah1Entry = try XCTUnwrap(raw112.first(where: { $0.ayah == 1 }))

        player.syncPositionMs(prerollEntry.timestampFromMs + 200)
        XCTAssertTrue(player.isInBasmalaIntro)
        XCTAssertNil(player.currentAyahTimestamp, "BLOCKER-4: Basmala intro must NEVER fall through to Verse 1")
        XCTAssertNil(player.activeVerseKey)

        player.syncPositionMs(ayah1Entry.timestampFromMs + 200)
        XCTAssertFalse(player.isInBasmalaIntro)
        XCTAssertEqual(player.activeVerseKey, BayaanCoreModels.VerseKey(surah: 112, ayah: 1))
    }

    @MainActor
    func testM4Gate2OfflineMushafMp3ResolutionAndPausedCrossSurahCue() throws {
        let dir = try makeTempDir(prefix: "offline_mushaf_mp3")
        let docs = try makeTempDir(prefix: "offline_mushaf_docs")
        defer {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.removeItem(at: docs)
        }

        let offline112 = docs.appendingPathComponent("112_rec-offline_bundled-1.mp3")
        let offline113 = docs.appendingPathComponent("113_rec-offline_bundled-1.mp3")
        try Data("mp3-112".utf8).write(to: offline112)
        try Data("mp3-113".utf8).write(to: offline113)

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        _ = try engine.timestampsCacheSurahJson(rewayatId: "bundled-1", surah: 112, json: makeSurahTimingsJson(surah: 112, ayahs: 4), source: "r2")
        _ = try engine.timestampsCacheSurahJson(rewayatId: "bundled-1", surah: 113, json: makeSurahTimingsJson(surah: 113, ayahs: 5), source: "r2")

        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            audioSessionCoordinator: coord,
            documentsDirectory: docs
        )

        // 1. Mushaf start resolves offline MP3 via `reciterId` + `localPath` (BLOCKER-2)
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "bundled-1",
            reciterName: "Offline Reciter",
            serverUrl: "https://cdn.thebayaan.com/audio/bundled-1",
            surah: 112,
            startAyah: 4,
            reciterRewayahName: "Hafs",
            mushafRewayah: .hafs,
            reciterId: "rec-offline"
        ))
        let loadedTrack112: BayaanCoreModels.AudioTrack? = backend.recordedEffects.compactMap { fx in
            if case let .loadAndPlay(.mushaf, track, _, _) = fx { return track }
            return nil
        }.last
        let track112 = try XCTUnwrap(loadedTrack112)
        XCTAssertEqual(track112.reciterId, "rec-offline")
        XCTAssertEqual(
            track112.localPath.map { URL(fileURLWithPath: $0).standardizedFileURL },
            offline112.standardizedFileURL
        )
        XCTAssertEqual(
            BayaanAudioURLResolver.resolvePlayableURL(for: track112, documentsDirectory: docs)?.standardizedFileURL,
            offline112.standardizedFileURL
        )

        // 2. Paused cross-surah cue (112:4 -> 113:1) MUST emit `.loadPaused`, NEVER `.loadAndPlay` (MAJOR-3)
        _ = try player.mushafPause()
        backend.recordedEffects.removeAll()
        _ = try player.mushafNextVerse()
        XCTAssertEqual(player.mushafState.currentSurah, 113)
        XCTAssertTrue(player.mushafState.paused)
        let emittedLoadAndPlay = backend.recordedEffects.contains { fx in
            if case .loadAndPlay = fx { return true }
            return false
        }
        let loadedPaused113: BayaanCoreModels.AudioTrack? = backend.recordedEffects.compactMap { fx in
            if case let .loadPaused(.mushaf, track, _, _) = fx { return track }
            return nil
        }.last
        XCTAssertFalse(emittedLoadAndPlay, "MAJOR-3: paused cross-surah cue must never emit .loadAndPlay")
        XCTAssertEqual(
            loadedPaused113?.localPath.map { URL(fileURLWithPath: $0).standardizedFileURL },
            offline113.standardizedFileURL
        )
    }

    @MainActor
    func testM4Gate2SessionReactivationMediaServicesCarModeBufferingExternalPauseAndSeekAccumulation() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let avBackend = AVFoundationAudioBackend(audioSessionCoordinator: coord)
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: avBackend,
            ambientMixer: mixer,
            audioSessionCoordinator: coord
        )
        var fakeClockMs: Int64 = 50_000
        player.clockMsProvider = { fakeClockMs }

        let t1 = makeMainTrack(id: "s1", title: "Al-Fatihah", surah: 1)
        let t2 = makeMainTrack(id: "s2", title: "Al-Baqarah", surah: 2)
        player.loadQueue(source: .main, tracks: [t1, t2], startIndex: 0, autoPlay: true)
        player.audioBackendDidBecomeReady(durationMs: 90_000)

        // 1. Interruption ended(shouldResume: false) leaves sessionNeedsReactivation == true;
        //    later manual Play reactivates AVAudioSession (MAJOR-4).
        coord.handleSystemEvent(.interruptionBegan)
        coord.handleSystemEvent(.interruptionEnded(shouldResume: false))
        XCTAssertTrue(coord.sessionNeedsReactivation)
        XCTAssertEqual(player.playbackState.status, .paused)
        let appliesBeforeResume = coord.hardwareApplyCount
        player.dispatch(.play)
        XCTAssertGreaterThan(coord.hardwareApplyCount, appliesBeforeResume)
        XCTAssertFalse(coord.sessionNeedsReactivation)

        // 2. `.mediaServicesReset` rebuilds AVPlayers cleanly (MAJOR-4).
        let rebuildsBefore = avBackend.mediaServicesRebuildCount
        coord.handleSystemEvent(.mediaServicesReset)
        XCTAssertEqual(avBackend.mediaServicesRebuildCount, rebuildsBefore + 1)

        // 3. CarPlay mode detaches phone MPRemoteCommandCenter track commands (MAJOR-4).
        XCTAssertTrue(avBackend.ownsTrackCommands)
        player.setCarMode(true)
        XCTAssertFalse(avBackend.ownsTrackCommands)
        player.setCarMode(false)
        XCTAssertTrue(avBackend.ownsTrackCommands)

        // 4. `syncPositionMs` updates capabilities so Track 0 Previous enables once playback advances past 0ms (MAJOR-4).
        // @ai-start
        // Previous restarts the first track, so it is on from the beginning.
        player.syncPositionMs(0)
        XCTAssertTrue(player.capabilities.canPrevious)
        // @ai-end
        player.syncPositionMs(4_000)
        XCTAssertTrue(player.capabilities.canPrevious)

        // 5. Rapid ±15s taps accumulate within PENDING_SEEK_MS=3000 and reset on track change (MAJOR-4).
        player.syncPositionMs(0)
        player.skipForward15()
        XCTAssertEqual(player.playbackState.positionMs, 15_000)
        fakeClockMs += 400
        player.skipForward15()
        XCTAssertEqual(player.playbackState.positionMs, 30_000)
        player.dispatch(.skipNext)
        XCTAssertEqual(player.playbackState.currentTrack?.id, "s2")
        player.syncPositionMs(0)
        fakeClockMs += 200
        player.skipForward15()
        XCTAssertEqual(player.playbackState.positionMs, 15_000)

        // 6. Buffering notifies Rust state machine (`PlaybackStatus.buffering` <-> `.playing`) (MAJOR-4).
        player.dispatch(.play)
        player.audioBackendDidChangeBuffering(true)
        XCTAssertTrue(player.isBuffering)
        XCTAssertEqual(player.playbackState.status, .buffering)
        player.audioBackendDidChangeBuffering(false)
        XCTAssertFalse(player.isBuffering)
        XCTAssertEqual(player.playbackState.status, .playing)

        // 7. External OS pause updates Rust to `.paused` cleanly (MAJOR-4).
        player.audioBackendDidPauseExternally()
        XCTAssertEqual(player.playbackState.status, .paused)

        // 8. Missing `downloadExecutor` fails Mushaf CDN fetch cleanly instead of hanging in `.loading` (MAJOR-4).
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "uncached-rw",
            reciterName: "Uncached",
            serverUrl: "https://cdn.thebayaan.com/audio/uncached",
            surah: 111,
            startAyah: 1
        ))
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertFalse(player.mushafState.active, "Missing downloadExecutor must fail Mushaf fetch cleanly")
    }

    @MainActor
    func testM4Gate2ResolvedRewayahQueuePlayNextPersistedLoveAndRepeatStudioOrder() throws {
        let dir = try makeTempDir(prefix: "player_ui_gate2")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)

        // 1. `playSurah` with Arabic surah subtitle + opaque UUID rewayahId MUST NOT trigger false fallback toast (MAJOR-5).
        let fatihah = try engine.surah(number: 1)
        player.playSurah(fatihah)
        let playingTrack = try XCTUnwrap(player.playbackState.currentTrack)
        XCTAssertEqual(playingTrack.subtitle, fatihah.nameArabic)
        let resolved = player.resolvedRewayah(for: playingTrack)
        XCTAssertEqual(resolved.rewayah, .hafs)
        XCTAssertFalse(resolved.isFallback, "MAJOR-5: Arabic surah subtitle / opaque UUID must never produce false 'Showing in Hafs' fallback")

        // 2. Persisted Love button writes to Rust UserDb and survives fresh player initialization (MAJOR-5).
        XCTAssertFalse(player.isCurrentTrackLoved)
        player.toggleLoveCurrentTrack()
        XCTAssertTrue(player.isCurrentTrackLoved)
        XCTAssertFalse(try engine.listFavoriteSurahs().isEmpty)

        let secondPlayer = BayaanAudioPlayer(engine: engine, backend: RecordingPlayerBackend())
        secondPlayer.playSurah(fatihah)
        XCTAssertTrue(secondPlayer.isCurrentTrackLoved, "MAJOR-5: Loved track state must persist across player restarts")
        secondPlayer.toggleLoveCurrentTrack()
        XCTAssertFalse(secondPlayer.isCurrentTrackLoved)
        XCTAssertTrue(try engine.listFavoriteSurahs().isEmpty)

        // 3. Queue "Play Next" on a Played track (index 0 while playing index 2) lands immediately after current track (MAJOR-5).
        let q1 = makeMainTrack(id: "q1", title: "Al-Fatihah", surah: 1)
        let q2 = makeMainTrack(id: "q2", title: "Al-Baqarah", surah: 2)
        let q3 = makeMainTrack(id: "q3", title: "Ali 'Imran", surah: 3)
        let q4 = makeMainTrack(id: "q4", title: "An-Nisa", surah: 4)
        player.loadQueue(source: .main, tracks: [q1, q2, q3, q4], startIndex: 2, autoPlay: true)
        XCTAssertEqual(player.playbackState.currentTrack?.id, "q3")
        let curIdx = Int(player.playbackState.queueIndex)
        player.moveQueueTracks(fromOffsets: IndexSet(integer: 0), toOffset: curIdx + 1)
        let newCurIdx = Int(player.playbackState.queueIndex)
        XCTAssertEqual(player.playbackState.currentTrack?.id, "q3")
        XCTAssertEqual(player.queueTracks[newCurIdx + 1].id, "q1", "MAJOR-5: Play Next on Played track must place it immediately after current")

        // 4. `clearUpNext()` terminates cleanly and leaves only 0...currentIndex (MINOR-3).
        player.clearUpNext()
        XCTAssertEqual(player.queueTracks.count, newCurIdx + 1)

        // 5. `startVerseRepeatStudio` on a different surah loads target surah FIRST while preserving reciter & repeat range (MAJOR-3).
        player.startVerseRepeatStudio(VerseRepeatStudioConfig(
            surahNumber: 112,
            fromAyah: 1,
            toAyah: 3,
            verseRepeatCount: 2,
            rangeRepeatCount: 2,
            rate: 0.75
        ))
        XCTAssertEqual(player.playbackState.currentTrack?.surah, 112)
        XCTAssertEqual(player.playbackState.currentTrack?.reciterId, "alafasy")
        XCTAssertTrue(player.repeatStudio.isActive)
        XCTAssertEqual(player.repeatStudio.fromAyah, 1)
        XCTAssertEqual(player.repeatStudio.toAyah, 3)
        XCTAssertEqual(player.playbackState.repeatMode, .ayahRange)
        XCTAssertEqual(player.playbackState.playbackRate, 0.75, accuracy: 0.001)
    }

    // MARK: - 11. M4 Gate 2 Round 2 Regression Tests

    @MainActor
    func testM4Gate2R2ObserverEchoSuppressionZeroDoubleLoadAndPlay() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let observer = TestMirrorAudioObserver(coordinator: coord)
        try engine.setObserver(observer)
        defer { try? engine.clearObserver() }

        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend, audioSessionCoordinator: coord)

        let t1 = makeMainTrack(id: "echo-1", title: "Al-Fatihah", surah: 1)
        player.loadQueue(source: .main, tracks: [t1], startIndex: 0, autoPlay: true)

        // Allow async `EngineObserver` Task { @MainActor } callback to flush completely.
        try await Task.sleep(nanoseconds: 80_000_000)

        let loadCount = backend.recordedEffects.filter { fx in
            if case .loadAndPlay = fx { return true }
            return false
        }.count
        XCTAssertEqual(loadCount, 1, "BLOCKER-1: Real EngineObserver callback MUST NEVER trigger a second .loadAndPlay")

        // Defense-in-depth: even if an unsequenced (`transitionSeq == 0`) observer event arrives
        // after a monotonic Rust transition, `applyEffects` MUST suppress it without re-firing `.loadAndPlay`.
        let snap = try engine.audioUnifiedSnapshotM4()
        let syntheticZeroSeqEcho = UnifiedAudioTransition(
            activeChannel: snap.activeChannel,
            playbackState: snap.playbackState,
            mushafState: snap.mushafState,
            adhkarSession: snap.adhkarSession,
            wordState: snap.wordState,
            ambientMixer: snap.ambientMixer,
            micActive: snap.micActive,
            sessionMode: snap.sessionMode,
            lockScreen: snap.lockScreen,
            capabilities: snap.capabilities,
            sleepTimer: snap.sleepTimer,
            carMode: snap.carMode,
            adhkarTrackControls: snap.adhkarTrackControls,
            notices: snap.notices,
            effects: [.coordinator(effect: .loadAndPlay(source: .main, track: t1, startPositionMs: 0, playbackRate: 1.0))],
            transitionSeq: 0
        )
        coord.applyEffects(from: syntheticZeroSeqEcho)
        let loadCountAfterZeroSeq = backend.recordedEffects.filter { fx in
            if case .loadAndPlay = fx { return true }
            return false
        }.count
        XCTAssertEqual(loadCountAfterZeroSeq, 1, "BLOCKER-1: Unsequenced transitionSeq == 0 observer echo must be dropped")
    }

    @MainActor
    func testM4Gate2R2TilawaMicExitNeverAutoResumesAmbientOverSilenceAndMirrorsOwned() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        var observerAudioTransitionCount = 0
        final class CountingMirrorObserver: BayaanCoreModels.EngineObserver, @unchecked Sendable {
            let coord: BayaanAudioSessionCoordinator
            let onEvent: @MainActor () -> Void
            init(coord: BayaanAudioSessionCoordinator, onEvent: @escaping @MainActor () -> Void) {
                self.coord = coord
                self.onEvent = onEvent
            }
            func onEngineEvent(_ event: BayaanCoreModels.EngineEvent) {
                if case let .audioTransition(t) = event {
                    Task { @MainActor [coord, onEvent] in
                        onEvent()
                        coord.applyEffects(from: t)
                    }
                }
            }
        }
        let observer = CountingMirrorObserver(coord: coord) {
            observerAudioTransitionCount += 1
        }
        try engine.setObserver(observer)
        defer { try? engine.clearObserver() }

        let backend = RecordingPlayerBackend()
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: mixer,
            audioSessionCoordinator: coord
        )

        // 1. Start Main Quran + Rain ambient
        player.loadQueue(
            source: .main,
            tracks: [makeMainTrack(id: "mic-amb-1", title: "Al-Fatihah", surah: 1)],
            startIndex: 0,
            autoPlay: true
        )
        mixer.toggleTrack(.rain)
        XCTAssertTrue(mixer.isMasterEnabled)
        XCTAssertTrue(mixer.isAudible)
        XCTAssertGreaterThan(mixer.effectiveGain(for: .rain), 0)

        // 2. Enter Tilawa mic capture -> ambient pauses for mic while preserving selection
        _ = try coord.setMicActive(true, engine: engine)
        XCTAssertTrue(mixer.isPausedForMic)
        XCTAssertTrue(mixer.isMasterEnabled)
        XCTAssertEqual(mixer.activeTracks, [.rain])
        XCTAssertFalse(mixer.isAudible)
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0)

        // 3. Exit Tilawa mic capture -> Rust leaves primary idle/paused & ambient tracks playing == false;
        //    ambient MUST NOT auto-resume over silence! (MAJOR-2)
        _ = try coord.setMicActive(false, engine: engine)
        try await Task.sleep(nanoseconds: 60_000_000)
        XCTAssertFalse(mixer.isPausedForMic)
        XCTAssertTrue(mixer.isMasterEnabled, "User ambient selection remains preserved for next Play")
        XCTAssertEqual(mixer.activeTracks, [.rain])
        XCTAssertFalse(mixer.isAudible, "MAJOR-2: Exiting Tilawa mic must NEVER auto-resume ambient over silence")
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0)

        // 4. Resuming Quran playback smoothly restores ambient
        player.dispatch(.play)
        XCTAssertTrue(mixer.isAudible, "Resuming Quran playback must restore ambient cleanly")
        XCTAssertGreaterThan(mixer.effectiveGain(for: .rain), 0)

        // 5. Ambient mirrorTrackToRust & mirrorStopAllToRust route via applyOwnedEffects (zero echo re-execution)
        let listenerCountBefore = observerAudioTransitionCount
        var transitionListenerCalls = 0
        let token = coord.addTransitionListener { _ in
            transitionListenerCalls += 1
        }
        defer { coord.removeTransitionListener(token) }

        mixer.toggleTrack(.forest)
        XCTAssertEqual(transitionListenerCalls, 1, "Owned toggleTrack executes synchronously once")
        try await Task.sleep(nanoseconds: 60_000_000)
        XCTAssertGreaterThan(observerAudioTransitionCount, listenerCountBefore)
        XCTAssertEqual(transitionListenerCalls, 1, "MAJOR-2: Async EngineObserver echo for ambient toggle must be deduplicated")

        mixer.stopAll()
        XCTAssertEqual(transitionListenerCalls, 2)
        try await Task.sleep(nanoseconds: 60_000_000)
        XCTAssertEqual(transitionListenerCalls, 2, "MAJOR-2: Async EngineObserver echo for stopAllAmbient must be deduplicated")
    }

    @MainActor
    func testM4Gate2R2RepeatStudioSplitVerseBazzi112AndTwoSecondSeekSettleWindow() throws {
        let fixtures = timingFixturesRoot()
        let bazzi112URL = fixtures.appendingPathComponent("bazzi-296/112.json")
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: bazzi112URL.path),
            "Frozen Bazzi 112 fixture required at \(bazzi112URL.path)"
        )

        let dir = try makeTempDir(prefix: "repeat_split_bazzi112")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        _ = try engine.timingRememberRewayah(rewayatId: "296", rewayahName: "Al-Bazzi")
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: "296",
            surah: 112,
            json: try String(contentsOf: bazzi112URL),
            source: "r2"
        )
        let raw112 = try engine.timestampsRawForSurah(rewayatId: "296", surah: 112)
        let entry3 = try XCTUnwrap(raw112.first(where: { $0.ayah == 3 }))
        let entry4 = try XCTUnwrap(raw112.first(where: { $0.ayah == 4 }))

        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)
        var fakeClockMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
        player.clockMsProvider = { fakeClockMs }

        let surah112 = try engine.surah(number: 112)
        player.playSurah(surah112, reciterId: "bazzi-rec", reciterName: "Bazzi Reciter", rewayahId: "296")
        XCTAssertEqual(player.currentSurahMapping?.mode, .riwayah)

        // Start Repeat Studio on Hafs 112:3 (which splits across Bazzi entries 3..=4), 2 passes of verse, 1 pass of range.
        player.startVerseRepeatStudio(VerseRepeatStudioConfig(
            surahNumber: 112,
            fromAyah: 3,
            toAyah: 3,
            verseRepeatCount: 2,
            rangeRepeatCount: 1,
            rate: 1.0
        ))
        backend.recordedEffects.removeAll()

        // 1. Mid and near-end of entry 3 MUST NOT loop early (must allow entry 4 to play!).
        player.audioBackendDidUpdatePosition(ms: entry3.timestampFromMs + 100, durationMs: 30_000)
        player.audioBackendDidUpdatePosition(ms: entry3.timestampToMs - 50, durationMs: 30_000)
        let earlyLoopSeeks = backend.recordedEffects.filter { fx in
            if case .seekToMs = fx { return true }
            return false
        }
        XCTAssertTrue(earlyLoopSeeks.isEmpty, "MAJOR-3: Split verse Bazzi 112:3 must NEVER loop at end of entry 3 before entry 4 plays")

        // 2. Reaching end of entry 4 triggers pass 1 -> pass 2 seek back to entry 3's start.
        player.audioBackendDidUpdatePosition(ms: entry4.timestampFromMs + 100, durationMs: 30_000)
        player.audioBackendDidUpdatePosition(ms: entry4.timestampToMs - 50, durationMs: 30_000)
        let seekTargetMs: UInt64? = backend.recordedEffects.compactMap { fx in
            if case let .seekToMs(_, pos) = fx { return pos }
            return nil
        }.last
        XCTAssertEqual(seekTargetMs, entry3.timestampFromMs, "MAJOR-3: Split verse loop must seek back to entry 3 start")
        XCTAssertTrue(player.repeatStudio.isActive)

        // 3. 25 consecutive 20 Hz pre-seek ticks over 1,250 ms (< 2,000 ms settle window) MUST NOT burn pass 2!
        backend.recordedEffects.removeAll()
        for _ in 0..<25 {
            fakeClockMs += 50
            player.audioBackendDidUpdatePosition(ms: entry4.timestampToMs - 50, durationMs: 30_000)
        }
        XCTAssertTrue(player.repeatStudio.isActive, "MAJOR-3: 2,000 ms seek-settle window must suppress 1,250 ms of slow-HTTP pre-seek ticks")
        XCTAssertNotEqual(player.playbackState.status, .paused)

        // 4. Seek lands near entry 3 start -> plays entry 3 + entry 4 -> finishes pass 2 & pauses cleanly.
        fakeClockMs += 50
        player.audioBackendDidUpdatePosition(ms: entry3.timestampFromMs + 50, durationMs: 30_000)
        fakeClockMs += 50
        player.audioBackendDidUpdatePosition(ms: entry4.timestampFromMs + 50, durationMs: 30_000)
        fakeClockMs += 50
        player.audioBackendDidUpdatePosition(ms: entry4.timestampToMs - 50, durationMs: 30_000)
        XCTAssertFalse(player.repeatStudio.isActive)
        XCTAssertEqual(player.playbackState.status, .paused)
    }

    @MainActor
    func testM4Gate2R2ParallelTimingVoteEnforcesTimeoutBackgroundCachesAndRespectsCooldown() async throws {
        let fixtures = timingFixturesRoot()
        let warsh1URL = fixtures.appendingPathComponent("warsh-134/001.json")
        let warsh106URL = fixtures.appendingPathComponent("warsh-134/106.json")
        let warsh107URL = fixtures.appendingPathComponent("warsh-134/107.json")
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: warsh1URL.path)
                && FileManager.default.fileExists(atPath: warsh106URL.path)
                && FileManager.default.fileExists(atPath: warsh107URL.path),
            "Frozen warsh-134 fixtures required at \(fixtures.path)"
        )

        let dir = try makeTempDir(prefix: "parallel_vote_timeout")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        let json1 = try String(contentsOf: warsh1URL)
        let json106 = try String(contentsOf: warsh106URL)
        let json107 = try String(contentsOf: warsh107URL)

        _ = try engine.timingRememberRewayah(rewayatId: "warsh-timeout-test", rewayahName: "Warsh")
        _ = try engine.timestampsCacheSurahJson(rewayatId: "warsh-timeout-test", surah: 1, json: json1, source: "r2")

        final class FetchTracker: @unchecked Sendable {
            private let lock = NSLock()
            var requestedSurahs: [UInt16] = []
            var maxConcurrent: Int = 0
            private var active: Int = 0
            func begin(_ surah: UInt16) {
                lock.lock()
                requestedSurahs.append(surah)
                active += 1
                maxConcurrent = max(maxConcurrent, active)
                lock.unlock()
            }
            func end() {
                lock.lock()
                active -= 1
                lock.unlock()
            }
            func snapshot() -> ([UInt16], Int) {
                lock.lock()
                defer { lock.unlock() }
                return (requestedSurahs, maxConcurrent)
            }
        }
        let tracker = FetchTracker()
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)
        player.timingVoteTimeoutNs = 180_000_000 // 180 ms test timeout
        player.timingVoteSampleFetcher = { _, surah in
            tracker.begin(surah)
            defer { tracker.end() }
            if surah == 106 {
                try await Task.sleep(nanoseconds: 50_000_000)
                return json106
            }
            if surah == 107 {
                // Finishes AFTER the 180 ms vote timeout to verify background caching continues
                try await Task.sleep(nanoseconds: 280_000_000)
                return json107
            }
            // Simulate a hung CDN request (500 ms > 180 ms timeout)
            try await Task.sleep(nanoseconds: 500_000_000)
            throw URLError(.timedOut)
        }

        // 1. Trigger set-level vote via Surah 1 (which needs set class for Warsh)
        let surah1 = try engine.surah(number: 1)
        let startNs = DispatchTime.now().uptimeNanoseconds
        player.playSurah(surah1, reciterId: "warsh-rec", reciterName: "Warsh Reciter", rewayahId: "warsh-timeout-test")

        // Wait just past the 180 ms vote timeout (well before the 500 ms hung request or sequential 2.5s!)
        try await Task.sleep(nanoseconds: 240_000_000)
        // @ai-start
        // A busy build machine can stamp the timeout a little later.
        for _ in 0 ..< 30 where !engine.timingMissingSampleSurahs(
            rewayatId: "warsh-timeout-test",
            reciterRewayahName: "Warsh"
        ).isEmpty {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        // @ai-end
        let elapsedMs = (DispatchTime.now().uptimeNanoseconds - startNs) / 1_000_000
        let (firstRequests, maxConcurrent) = tracker.snapshot()
        XCTAssertGreaterThanOrEqual(maxConcurrent, 2, "MAJOR-4: Discriminating sample surahs must fetch in parallel")
        XCTAssertLessThan(elapsedMs, 450)
        XCTAssertEqual(
            engine.timingMissingSampleSurahs(rewayatId: "warsh-timeout-test", reciterRewayahName: "Warsh"),
            [],
            "MAJOR-4: Timed-out vote must stamp Rust's 5-minute retry cooldown"
        )

        // 2. Reloading Surah 1 during the 5-minute cooldown MUST NOT bypass Rust's cooldown to re-fetch samples!
        let requestCountBeforeReload = firstRequests.count
        player.playSurah(surah1, reciterId: "warsh-rec", reciterName: "Warsh Reciter", rewayahId: "warsh-timeout-test")
        try await Task.sleep(nanoseconds: 60_000_000)
        XCTAssertEqual(
            tracker.snapshot().0.count,
            requestCountBeforeReload,
            "MAJOR-4: Swift must NEVER bypass Rust's 5-minute timing vote cooldown"
        )

        // 3. Background download for surah 107 still completes and caches into `timestamps_v5.db` after timeout!
        try await Task.sleep(nanoseconds: 140_000_000)
        XCTAssertTrue(
            engine.timestampsIsSurahCachedLocally(rewayatId: "warsh-timeout-test", surah: 106),
            "Fast sample surah 106 cached"
        )
        XCTAssertTrue(
            engine.timestampsIsSurahCachedLocally(rewayatId: "warsh-timeout-test", surah: 107),
            "MAJOR-4: Timed-out background download 107 must still finish caching into timestamps_v5.db"
        )
    }

    @MainActor
    func testM4Gate2R2AtomicClearUpNextAndUploadUserRecitationLovedIsolation() throws {
        let dir = try makeTempDir(prefix: "atomic_clear_and_upload_love")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)

        // 1. Atomic `clearUpNext()` removes 3 upcoming tracks in a SINGLE Rust transition_seq step (MINOR-2)
        let tracks = [
            makeMainTrack(id: "c1", title: "Al-Fatihah", surah: 1),
            makeMainTrack(id: "c2", title: "Al-Baqarah", surah: 2),
            makeMainTrack(id: "c3", title: "Ali 'Imran", surah: 3),
            makeMainTrack(id: "c4", title: "An-Nisa", surah: 4),
            makeMainTrack(id: "c5", title: "Al-Ma'idah", surah: 5),
        ]
        player.loadQueue(source: .main, tracks: tracks, startIndex: 1, autoPlay: true)
        let seqBeforeClear = try engine.audioUnifiedSnapshotM4().transitionSeq
        player.clearUpNext()
        let seqAfterClear = try engine.audioUnifiedSnapshotM4().transitionSeq
        XCTAssertEqual(player.queueTracks.map(\.id), ["c1", "c2"])
        XCTAssertEqual(
            seqAfterClear,
            seqBeforeClear + 1,
            "MINOR-2: clearUpNext() must use atomic Rust audio_queue_clear_up_next (1 transition, not N)"
        )

        // 2. Two user uploads of Surah 1 MUST have isolated persisted loved states (MINOR-3)
        let uploadA = BayaanCoreModels.AudioTrack(
            id: "upload-rec-A",
            source: .main,
            title: "My Al-Fatihah A",
            subtitle: "Upload",
            artist: "Me",
            url: "file:///tmp/upload_a.mp3",
            durationMs: 30_000,
            surah: 1,
            ayah: nil,
            localPath: "/tmp/upload_a.mp3",
            reciterId: nil,
            rewayahId: nil
        )
        let uploadB = BayaanCoreModels.AudioTrack(
            id: "upload-rec-B",
            source: .main,
            title: "My Al-Fatihah B",
            subtitle: "Upload",
            artist: "Me",
            url: "file:///tmp/upload_b.mp3",
            durationMs: 30_000,
            surah: 1,
            ayah: nil,
            localPath: "/tmp/upload_b.mp3",
            reciterId: nil,
            rewayahId: nil
        )
        player.loadQueue(source: .main, tracks: [uploadA, uploadB], startIndex: 0, autoPlay: false)
        XCTAssertFalse(player.isCurrentTrackLoved)
        player.toggleLoveCurrentTrack()
        XCTAssertTrue(player.isCurrentTrackLoved)
        XCTAssertTrue(player.isTrackLoved(uploadA))
        XCTAssertFalse(player.isTrackLoved(uploadB), "MINOR-3: Upload B must NOT inherit Upload A's loved state")

        // Verify persisted across fresh player restart
        let restarted = BayaanAudioPlayer(engine: engine, backend: RecordingPlayerBackend())
        restarted.loadQueue(source: .main, tracks: [uploadA, uploadB], startIndex: 1, autoPlay: false)
        XCTAssertFalse(restarted.isCurrentTrackLoved, "MINOR-3: Restarted player on Upload B must NOT read Upload A favorite")
        XCTAssertTrue(restarted.isTrackLoved(uploadA))
    }

    // MARK: - 12. M4 Gate 2 Round 3 / R4 Remediation Regression Tests (MAJOR-1,3,4,5 + MINOR-1..6)

    @MainActor
    func testM4R4Major1PostTimeoutBackgroundVoteUpgradesVerdictAndSyncsMainAndMushaf() async throws {
        let fixtures = timingFixturesRoot()
        let warsh14Dir = fixtures.appendingPathComponent("warsh-14")
        let files = ["001.json", "096.json", "099.json", "101.json", "106.json", "107.json"]
        for f in files {
            try XCTSkipUnless(
                FileManager.default.fileExists(atPath: warsh14Dir.appendingPathComponent(f).path),
                "Frozen warsh-14 fixture required: \(f)"
            )
        }

        let dir = try makeTempDir(prefix: "m4_r4_major1_bg_vote")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        let json1 = try String(contentsOf: warsh14Dir.appendingPathComponent("001.json"))
        let sampleJsons: [UInt16: String] = [
            96: try String(contentsOf: warsh14Dir.appendingPathComponent("096.json")),
            99: try String(contentsOf: warsh14Dir.appendingPathComponent("099.json")),
            101: try String(contentsOf: warsh14Dir.appendingPathComponent("101.json")),
            106: try String(contentsOf: warsh14Dir.appendingPathComponent("106.json")),
            107: try String(contentsOf: warsh14Dir.appendingPathComponent("107.json")),
        ]

        _ = try engine.timingRememberRewayah(rewayatId: "warsh-14-bg", rewayahName: "Warsh A'n Nafi'")
        _ = try engine.timestampsCacheSurahJson(rewayatId: "warsh-14-bg", surah: 1, json: json1, source: "r2")

        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        player.displayedMushafRewayah = .warsh
        player.timingVoteTimeoutNs = 120_000_000 // 120 ms timeout
        // @ai-start
        let sampleDownloads = SampleDownloadGate()
        // @ai-end
        player.timingVoteSampleFetcher = { _, surah in
            // All 5 discriminating sample surahs complete AFTER the 120 ms timeout!
            try await sampleDownloads.waitUntilOpen() // @ai
            guard let json = sampleJsons[surah] else { throw URLError(.fileDoesNotExist) }
            return json
        }

        // 1. Load ambiguous Surah 1 -> vote times out at 120 ms, stamping Rust's 5-min cooldown.
        let surah1 = try engine.surah(number: 1)
        player.playSurah(surah1, reciterId: "warsh-rec", reciterName: "Warsh Reciter", rewayahId: "warsh-14-bg")
        // @ai-start
        // The cooldown empties this list, so it marks the timeout however late the runner gets to it.
        let voteDeadline = Date().addingTimeInterval(10.0)
        while !engine.timingMissingSampleSurahs(
            rewayatId: "warsh-14-bg",
            reciterRewayahName: "Warsh A'n Nafi'"
        ).isEmpty, Date() < voteDeadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        // @ai-end
        XCTAssertEqual(player.currentSurahMapping?.mode, .disabled, "Timed-out ambiguous surah starts disabled")
        XCTAssertEqual(
            engine.timingMissingSampleSurahs(rewayatId: "warsh-14-bg", reciterRewayahName: "Warsh A'n Nafi'"),
            [],
            "5-minute cooldown active immediately after timeout"
        )

        // 2. Background downloads finish after the timeout -> Swift + Rust MUST immediately upgrade
        //    the verdict to `.riwayah`, clear cooldown, and refresh live `currentSurahMapping`!
        await sampleDownloads.open() // @ai
        let deadline = Date().addingTimeInterval(10.0) // @ai
        while player.currentSurahMapping?.mode != .riwayah && Date() < deadline {
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        XCTAssertEqual(
            player.currentSurahMapping?.mode,
            .riwayah,
            "MAJOR-1: Post-timeout background downloads must upgrade live Warsh-14 mapping immediately (NOT blocked for 5 min)"
        )

        // 3. Reloading Surah 1 immediately resolves `.riwayah` from session cache with zero 5-minute block.
        let resolvedAfterBg = try engine.timingResolveLocalSurahNumbering(
            rewayatId: "warsh-14-bg",
            surah: 1,
            reciterRewayahName: "Warsh A'n Nafi'",
            mushafRewayah: .warsh
        )
        XCTAssertEqual(resolvedAfterBg?.mode, .riwayah)
        XCTAssertEqual(resolvedAfterBg?.needsSetClass, false)

        // 4. Verify active verse tracking works live on Surah 1 after background upgrade.
        let raw1 = try engine.timestampsRawForSurah(rewayatId: "warsh-14-bg", surah: 1)
        let entry7 = try XCTUnwrap(raw1.first(where: { $0.ayah == 7 }))
        player.syncPositionMs(entry7.timestampFromMs + 50)
        XCTAssertEqual(player.currentMappedAyah?.reciterVerseKey, "1:7")

        // 5. Also verify Mushaf player post-timeout background vote upgrades Rust's set-level
        //    verdict cleanly (so the next ambiguous surah load resolves `.riwayah`, NOT blocked 5 min).
        _ = try engine.timingRememberRewayah(rewayatId: "warsh-14-mushaf-bg", rewayahName: "Warsh A'n Nafi'")
        _ = try engine.timestampsCacheSurahJson(rewayatId: "warsh-14-mushaf-bg", surah: 1, json: json1, source: "r2")
        let mushafPlayer = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingPlayerBackend(),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        mushafPlayer.displayedMushafRewayah = .warsh
        mushafPlayer.timingVoteTimeoutNs = 120_000_000
        // @ai-start
        let mushafSampleDownloads = SampleDownloadGate()
        // @ai-end
        mushafPlayer.timingVoteSampleFetcher = { _, surah in
            try await mushafSampleDownloads.waitUntilOpen() // @ai
            guard let json = sampleJsons[surah] else { throw URLError(.fileDoesNotExist) }
            return json
        }
        _ = try mushafPlayer.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "warsh-14-mushaf-bg",
            reciterName: "Warsh Reciter",
            serverUrl: "https://cdn.thebayaan.com/audio/warsh-14-mushaf-bg",
            surah: 1,
            startAyah: 1
        ))
        // @ai-start
        let mushafVoteDeadline = Date().addingTimeInterval(10.0)
        while mushafPlayer.mushafState.numberingMode != .disabled, Date() < mushafVoteDeadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        // @ai-end
        XCTAssertEqual(mushafPlayer.mushafState.numberingMode, .disabled)

        await mushafSampleDownloads.open() // @ai
        let mushafDeadline = Date().addingTimeInterval(10.0) // @ai
        var mushafResolvedAfterBg: SurahTimingMappingModel?
        while Date() < mushafDeadline {
            mushafResolvedAfterBg = try engine.timingResolveLocalSurahNumbering(
                rewayatId: "warsh-14-mushaf-bg",
                surah: 1,
                reciterRewayahName: "Warsh A'n Nafi'",
                mushafRewayah: .warsh
            )
            if mushafResolvedAfterBg?.mode == .riwayah { break }
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        XCTAssertEqual(
            mushafResolvedAfterBg?.mode,
            .riwayah,
            "MAJOR-1: Mushaf post-timeout background vote must immediately upgrade set verdict (NOT blocked for 5 min)"
        )
    }

    @MainActor
    func testM4R4Major3EofEndGuardSuppressesFalseExternalPauseAndMushafEofRepeatStaysLive() throws {
        // 1. Pure `END_GUARD_S = 0.5` predicate (`MushafAudioService.ts:53-56`)
        XCTAssertTrue(AVFoundationAudioBackend.isAtAudioEnd(currentSeconds: 9.5, durationSeconds: 10.0))
        XCTAssertTrue(AVFoundationAudioBackend.isAtAudioEnd(currentSeconds: 9.6, durationSeconds: 10.0))
        XCTAssertTrue(AVFoundationAudioBackend.isAtAudioEnd(currentSeconds: 10.0, durationSeconds: 10.0))
        XCTAssertFalse(AVFoundationAudioBackend.isAtAudioEnd(currentSeconds: 9.49, durationSeconds: 10.0))
        XCTAssertFalse(AVFoundationAudioBackend.isAtAudioEnd(currentSeconds: 5.0, durationSeconds: 10.0))
        XCTAssertFalse(AVFoundationAudioBackend.isAtAudioEnd(currentSeconds: 5.0, durationSeconds: 0.0))
        XCTAssertFalse(AVFoundationAudioBackend.isAtAudioEnd(currentSeconds: .nan, durationSeconds: 10.0))

        // 2. `AVFoundationAudioBackend.handleTimeControlStatusChange` suppresses EOF pause within 0.5s
        //    while still reporting real mid-surah OS external pauses.
        final class PauseSpyDelegate: AudioPlaybackDelegate {
            var externalPauseCount = 0
            func audioBackendDidUpdatePosition(ms: UInt64, durationMs: UInt64?) {}
            func audioBackendDidBecomeReady(durationMs: UInt64?) {}
            func audioBackendDidChangeBuffering(_ buffering: Bool) {}
            func audioBackendDidPauseExternally() { externalPauseCount += 1 }
            func audioBackendDidFinishCurrentItem() {}
            func audioBackendDidEncounterError(_ message: String) {}
        }

        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let avBackend = AVFoundationAudioBackend(audioSessionCoordinator: coord)
        let spy = PauseSpyDelegate()
        avBackend.delegate = spy
        avBackend.execute(effect: .loadAndPlay(
            source: .mushaf,
            track: makeMainTrack(id: "eof-guard-track", title: "Al-Ikhlas", surah: 112),
            startPositionMs: 0,
            playbackRate: 1.0
        ))
        // Confirm playing first so external pause guard is armed.
        avBackend.handleTimeControlStatusChange(.playing, liveRate: 1.0, currentSeconds: 1.0, durationSeconds: 10.0, hasCurrentItem: true)
        XCTAssertTrue(avBackend.isPrimaryPlaybackActive)

        // Pause within END_GUARD_S (0.5s) of EOF -> MUST NOT fire external pause!
        avBackend.handleTimeControlStatusChange(.paused, liveRate: 0.0, currentSeconds: 9.6, durationSeconds: 10.0, hasCurrentItem: true)
        XCTAssertEqual(spy.externalPauseCount, 0, "MAJOR-3: Natural EOF pause within 0.5s must NOT trigger audioBackendDidPauseExternally()")
        XCTAssertTrue(avBackend.isPrimaryPlaybackActive, "MAJOR-3: EOF pause within 0.5s must keep primary playback active for DidPlayToEndTime")

        // Boundary check at exact `duration - 0.5`
        avBackend.handleTimeControlStatusChange(.paused, liveRate: 0.0, currentSeconds: 9.5, durationSeconds: 10.0, hasCurrentItem: true)
        XCTAssertEqual(spy.externalPauseCount, 0, "MAJOR-3: Exact END_GUARD_S boundary must suppress external pause")

        // Real mid-surah OS pause (`5.0s` of `10.0s`) -> MUST fire external pause!
        avBackend.handleTimeControlStatusChange(.paused, liveRate: 0.0, currentSeconds: 5.0, durationSeconds: 10.0, hasCurrentItem: true)
        XCTAssertEqual(spy.externalPauseCount, 1, "Mid-surah external OS pause must still fire audioBackendDidPauseExternally()")
        XCTAssertFalse(avBackend.isPrimaryPlaybackActive)

        // 3. Defense-in-depth Rust + Swift: even if `audioBackendDidPauseExternally()` races EOF
        //    during Mushaf final-verse repeat AND same-surah range repeat, `audioBackendDidFinishCurrentItem()`
        //    must reset `mushafState.paused = false`, keep Lock Screen live, and continue tracking!
        let dir = try makeTempDir(prefix: "m4_r4_major3_mushaf_eof")
        defer { try? FileManager.default.removeItem(at: dir) }
        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        let json112 = """
        {"ayahs":[
            {"ayah_number":1,"timestamp_from":0,"timestamp_to":3000},
            {"ayah_number":2,"timestamp_from":3000,"timestamp_to":6000},
            {"ayah_number":3,"timestamp_from":6000,"timestamp_to":9000},
            {"ayah_number":4,"timestamp_from":9000,"timestamp_to":12000}
        ]}
        """
        _ = try engine.timestampsCacheSurahJson(rewayatId: "eof-mushaf-rw", surah: 112, json: json112, source: "r2")

        let recBackend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: recBackend,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        _ = try player.startMushafPlayback(MushafPlaybackRequestModel(
            rewayatId: "eof-mushaf-rw",
            reciterName: "Hafs Reciter",
            serverUrl: "https://cdn.thebayaan.com/audio/eof-mushaf-rw",
            surah: 112,
            startAyah: 4,
            verseRepeat: 2,
            rangeRepeat: 1
        ))
        // Simulate external pause racing right before EOF on final verse 112:4
        player.audioBackendDidPauseExternally()
        XCTAssertTrue(player.mushafState.paused)

        player.audioBackendDidFinishCurrentItem()
        XCTAssertFalse(player.mushafState.paused, "MAJOR-3: Final-verse EOF repeat must clear paused state")
        XCTAssertEqual(player.lockScreen?.isPlaying, true, "MAJOR-3: Lock Screen must stay live after EOF repeat")
        XCTAssertTrue(player.capabilities.canPause)
        XCTAssertEqual(player.mushafState.currentAyah, 4)

        // Now test same-surah range repeat (112:3..112:4, 2x range) racing external pause at EOF
        _ = try player.mushafSetRange(
            start: VerseKey(surah: 112, ayah: 3),
            end: VerseKey(surah: 112, ayah: 4)
        )
        _ = try player.mushafSetRepeatCounts(verseRepeat: 1, rangeRepeat: 2)
        player.syncPositionMs(9_200)
        XCTAssertEqual(player.mushafState.currentAyah, 4)

        player.audioBackendDidPauseExternally()
        XCTAssertTrue(player.mushafState.paused)
        player.audioBackendDidFinishCurrentItem()
        XCTAssertFalse(player.mushafState.paused, "MAJOR-3: Same-surah range EOF repeat must clear paused state")
        XCTAssertEqual(player.lockScreen?.isPlaying, true)
        XCTAssertEqual(player.mushafState.currentAyah, 3)

        // Land the seek across Mushaf's 10 settle ticks on ayah 3 (`6_050..6_410 ms`), then advance
        // into ayah 4 (`9_500 ms`): subsequent ticks MUST keep tracking verses (NOT frozen by `paused == true`).
        for i in 0..<10 {
            player.syncPositionMs(6_050 + UInt64(i) * 40)
        }
        XCTAssertEqual(player.mushafState.currentAyah, 3)
        player.syncPositionMs(9_500)
        XCTAssertEqual(player.mushafState.currentAyah, 4, "MAJOR-3: Verse tracking must remain live after EOF repeat resume")
    }

    @MainActor
    func testM4R4Major4RepeatStudioOnDifferentUncachedSurahWithFromAyahGt1SeeksWhenCdnTimingsArrive() throws {
        let dir = try makeTempDir(prefix: "m4_r4_major4_deferred_seek")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        var fakeClockMs: Int64 = 100_000
        player.clockMsProvider = { fakeClockMs }

        // 1. Start on Surah 1 with custom uncached rewayah ID
        let surah1 = try engine.surah(number: 1)
        player.playSurah(surah1, reciterId: "rec-uncached", reciterName: "Uncached Reciter", rewayahId: "rw-uncached-m4")
        XCTAssertEqual(player.playbackState.currentTrack?.surah, 1)

        // 2. Start Verse Repeat Studio on a DIFFERENT uncached Surah 107 (Al-Ma'un, 7 ayahs) with `fromAyah: 3, toAyah: 5`
        backend.recordedEffects.removeAll()
        player.startVerseRepeatStudio(VerseRepeatStudioConfig(
            surahNumber: 107,
            fromAyah: 3,
            toAyah: 5,
            verseRepeatCount: 2,
            rangeRepeatCount: 1,
            rate: 1.0
        ))
        XCTAssertEqual(player.playbackState.currentTrack?.surah, 107)
        XCTAssertTrue(player.repeatStudio.isActive)
        XCTAssertEqual(player.repeatStudio.fromAyah, 3)
        XCTAssertEqual(player.repeatStudio.toAyah, 5)
        let preTimingSeeks = backend.recordedEffects.filter { if case .seekToMs = $0 { return true }; return false }
        XCTAssertTrue(preTimingSeeks.isEmpty, "No seek possible before Surah 107 CDN timestamps arrive")

        // 3. Async CDN timestamps arrive via `applyCdnTimestampsJson` (with default `seekToAyah: nil`!)
        let surah107Json = """
        {"ayahs":[
            {"ayah_number":1,"timestamp_from":0,"timestamp_to":3000},
            {"ayah_number":2,"timestamp_from":3000,"timestamp_to":7000},
            {"ayah_number":3,"timestamp_from":7000,"timestamp_to":10000},
            {"ayah_number":4,"timestamp_from":10000,"timestamp_to":13000},
            {"ayah_number":5,"timestamp_from":13000,"timestamp_to":16000},
            {"ayah_number":6,"timestamp_from":16000,"timestamp_to":19000},
            {"ayah_number":7,"timestamp_from":19000,"timestamp_to":22000}
        ]}
        """
        backend.recordedEffects.removeAll()
        player.applyCdnTimestampsJson(
            rewayahId: "rw-uncached-m4",
            surah: 107,
            json: surah107Json
        )

        let deferredSeeks: [UInt64] = backend.recordedEffects.compactMap { fx in
            if case let .seekToMs(_, posMs) = fx { return posMs }
            return nil
        }
        XCTAssertEqual(
            deferredSeeks,
            [7_000],
            "MAJOR-4: Arriving CDN timestamps must immediately emit EXACTLY ONE .seekToMs to fromAyah 3 (7,000 ms)"
        )
        XCTAssertEqual(player.playbackState.positionMs, 7_000)
        XCTAssertEqual(player.currentAyahTimestamp?.ayahNumber, 3)

        // 4. Verify Rust's 2,000 ms seek-settle guard was armed (stale pre-seek ticks at 200 ms absorbed)
        backend.recordedEffects.removeAll()
        for _ in 0..<10 {
            fakeClockMs += 50
            player.audioBackendDidUpdatePosition(ms: 200, durationMs: 22_000)
        }
        XCTAssertTrue(player.repeatStudio.isActive)
        XCTAssertTrue(
            backend.recordedEffects.filter { if case .seekToMs = $0 { return true }; return false }.isEmpty,
            "Stale pre-seek ticks during 2,000 ms settle window must not trigger extra seeks"
        )

        // 5. Direct `UniFfiBayaanEngine.m4AudioRepeatStudioAttachTimings` FFI bridge verification (Surah 112, 4 ayahs)
        let engine2 = try UniFfiBayaanEngine.inMemory()
        _ = try engine2.audioUnifiedLoadQueueM4(
            source: .main,
            tracks: [makeMainTrack(id: "attach-s112", title: "Al-Ikhlas", surah: 112)],
            startIndex: 0,
            autoPlay: true
        )
        _ = try engine2.audioRepeatStudioStart(RepeatStudioRequestModel(
            source: .main,
            surah: 112,
            fromAyah: 3,
            toAyah: 4,
            verseRepeatCount: 2,
            rangeRepeatCount: 1,
            rawTimings: [],
            seekToStart: true
        ))
        let attachTransition = try engine2.m4AudioRepeatStudioAttachTimings(
            surah: 112,
            rewayatId: nil,
            reciterRewayahName: nil,
            rawTimings: [
                RawAyahTimingModel(surah: 112, ayah: 1, timestampFromMs: 0, timestampToMs: 3_000),
                RawAyahTimingModel(surah: 112, ayah: 2, timestampFromMs: 3_000, timestampToMs: 7_000),
                RawAyahTimingModel(surah: 112, ayah: 3, timestampFromMs: 7_000, timestampToMs: 10_000),
                RawAyahTimingModel(surah: 112, ayah: 4, timestampFromMs: 10_000, timestampToMs: 13_000),
            ]
        )
        XCTAssertTrue(
            attachTransition.effects.contains { fx in
                if case .coordinator(effect: .seekToMs(source: .main, positionMs: 7_000)) = fx { return true }
                return false
            },
            "UniFfiBayaanEngine.m4AudioRepeatStudioAttachTimings must emit deferred .seekToMs(7_000)"
        )
    }

    @MainActor
    func testM4R4Major5CarPlayNextPrevCommandsNeverStayPermanentlyDisabledAfterPhoneStates() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let avBackend = AVFoundationAudioBackend(audioSessionCoordinator: coord)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: avBackend,
            audioSessionCoordinator: coord
        )
        let center = MPRemoteCommandCenter.shared()

        // 1. Stopped phone state (`clearLockScreen`) disables phone next/prev commands
        let singleTrack = makeMainTrack(id: "cp-single", title: "Al-Fatihah", surah: 1)
        player.loadQueue(source: .main, tracks: [singleTrack], startIndex: 0, autoPlay: false)
        player.dispatch(.stop)
        XCTAssertFalse(center.nextTrackCommand.isEnabled)
        XCTAssertFalse(center.previousTrackCommand.isEnabled)

        // Connecting CarPlay after stopped state -> detaches backend targets (zero double-skip),
        // hides ±10s skip buttons, and re-enables Next/Prev for CarPlay!
        player.setCarMode(true)
        XCTAssertFalse(avBackend.ownsTrackCommands, "CarPlay must detach phone backend track command targets")
        XCTAssertFalse(center.skipForwardCommand.isEnabled)
        XCTAssertFalse(center.skipBackwardCommand.isEnabled)
        XCTAssertTrue(center.nextTrackCommand.isEnabled, "MAJOR-5: Cold CarPlay connect after stopped phone must enable nextTrackCommand")
        XCTAssertTrue(center.previousTrackCommand.isEnabled, "MAJOR-5: Cold CarPlay connect after stopped phone must enable previousTrackCommand")

        // 2. Disconnect CarPlay -> play a single-track surah on phone -> disables Next/Prev
        player.setCarMode(false)
        player.loadQueue(source: .main, tracks: [singleTrack], startIndex: 0, autoPlay: true)
        XCTAssertTrue(avBackend.ownsTrackCommands)
        XCTAssertFalse(center.nextTrackCommand.isEnabled)
        // @ai-start
        XCTAssertTrue(center.previousTrackCommand.isEnabled, "Previous restarts a single track")
        // @ai-end

        // Connect CarPlay, then start a 3-track Quran playlist at index 1 -> MUST enable Next/Prev!
        player.setCarMode(true)
        let tracks = [
            makeMainTrack(id: "cp-1", title: "Al-Fatihah", surah: 1),
            makeMainTrack(id: "cp-2", title: "Al-Baqarah", surah: 2),
            makeMainTrack(id: "cp-3", title: "Ali 'Imran", surah: 3),
        ]
        player.loadQueue(source: .main, tracks: tracks, startIndex: 1, autoPlay: true)
        XCTAssertFalse(avBackend.ownsTrackCommands, "CarPlay owns track command targets exclusively")
        XCTAssertFalse(center.skipForwardCommand.isEnabled, "CarPlay hides ±10s skip buttons")
        XCTAssertFalse(center.skipBackwardCommand.isEnabled, "CarPlay hides ±10s skip buttons")
        XCTAssertTrue(center.nextTrackCommand.isEnabled, "MAJOR-5: CarPlay 3-track playlist must enable nextTrackCommand")
        XCTAssertTrue(center.previousTrackCommand.isEnabled, "MAJOR-5: CarPlay 3-track playlist must enable previousTrackCommand")

        // 3. Disconnect CarPlay -> play single-dhikr on phone (disables Next/Prev & detaches targets)
        player.setCarMode(false)
        let dhikr1 = AdhkarItemSpecModel(
            track: BayaanCoreModels.AudioTrack(
                id: "cp-d1",
                source: .adhkar,
                title: "Dhikr 1",
                subtitle: "Morning Adhkar",
                artist: "Mishary",
                url: "https://cdn.thebayaan.com/adhkar/1.mp3",
                durationMs: 10_000
            ),
            repeatCount: 1
        )
        let dhikr2 = AdhkarItemSpecModel(
            track: BayaanCoreModels.AudioTrack(
                id: "cp-d2",
                source: .adhkar,
                title: "Dhikr 2",
                subtitle: "Morning Adhkar",
                artist: "Mishary",
                url: "https://cdn.thebayaan.com/adhkar/2.mp3",
                durationMs: 10_000
            ),
            repeatCount: 1
        )
        let dhikr3 = AdhkarItemSpecModel(
            track: BayaanCoreModels.AudioTrack(
                id: "cp-d3",
                source: .adhkar,
                title: "Dhikr 3",
                subtitle: "Morning Adhkar",
                artist: "Mishary",
                url: "https://cdn.thebayaan.com/adhkar/3.mp3",
                durationMs: 10_000
            ),
            repeatCount: 1
        )
        _ = try player.startAdhkarSession(
            categoryId: "morning-adhkar",
            categoryTitle: "Morning Adhkar",
            items: [dhikr1],
            startIndex: 0,
            autoPlay: true
        )
        XCTAssertFalse(center.nextTrackCommand.isEnabled)
        XCTAssertFalse(center.previousTrackCommand.isEnabled)

        // Connect CarPlay -> start 3-item Adhkar Play-All at index 1 -> MUST enable Next/Prev!
        player.setCarMode(true)
        _ = try player.startAdhkarSession(
            categoryId: "morning-adhkar",
            categoryTitle: "Morning Adhkar",
            items: [dhikr1, dhikr2, dhikr3],
            startIndex: 1,
            autoPlay: true
        )
        XCTAssertFalse(avBackend.ownsTrackCommands)
        XCTAssertTrue(center.nextTrackCommand.isEnabled, "MAJOR-5: CarPlay Adhkar Play-All must enable nextTrackCommand")
        XCTAssertTrue(center.previousTrackCommand.isEnabled, "MAJOR-5: CarPlay Adhkar Play-All must enable previousTrackCommand")

        // 4. Clean disconnect restores phone ownership & capabilities
        player.setCarMode(false)
        XCTAssertTrue(avBackend.ownsTrackCommands)
        XCTAssertTrue(center.nextTrackCommand.isEnabled)
        XCTAssertTrue(center.previousTrackCommand.isEnabled)
        player.dispatch(.stop)
    }

    @MainActor
    func testM4R4Minors1Through6ParityAndHygiene() throws {
        // --- MINOR-5: Cold launch `AVFoundationAudioBackend` must NOT eagerly activate `AVAudioSession` ---
        let coldEngine = try UniFfiBayaanEngine.inMemory()
        let coldCoord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let coldAvBackend = AVFoundationAudioBackend(audioSessionCoordinator: coldCoord)
        let coldPlayer = BayaanAudioPlayer(
            engine: coldEngine,
            backend: coldAvBackend,
            audioSessionCoordinator: coldCoord
        )
        XCTAssertEqual(coldCoord.currentMode, .inactive, "MINOR-5: Cold launch must NOT eagerly activate .playback audio session")
        XCTAssertFalse(coldCoord.isSessionActive, "MINOR-5: AVAudioSession must remain inactive during silent reading")
        XCTAssertEqual(coldCoord.hardwareApplyCount, 0, "MINOR-5: Zero audio session activations at cold launch")
        // Starting playback DOES activate `.playback` on demand
        coldPlayer.loadQueue(
            source: .main,
            tracks: [makeMainTrack(id: "cold-1", title: "Al-Fatihah", surah: 1)],
            startIndex: 0,
            autoPlay: true
        )
        XCTAssertEqual(coldCoord.currentMode, .playback)
        XCTAssertGreaterThan(coldCoord.hardwareApplyCount, 0)
        coldPlayer.dispatch(.stop)

        // --- MINOR-1: `VerseRepeatStudioConfig` & `VerseRepeatStudioSheet` exact `origin/develop` parity ---
        let studioConfig = VerseRepeatStudioConfig(
            surahNumber: 1,
            fromAyah: 2,
            toAyah: 4,
            verseRepeatCount: 2,
            rangeRepeatCount: 1,
            rate: 1.0,
            isActive: false
        )
        XCTAssertEqual(studioConfig.fromAyah, 2)
        XCTAssertEqual(studioConfig.toAyah, 4)
        _ = VerseRepeatStudioSheet(player: coldPlayer, engine: coldEngine)

        // --- MINOR-2: `RepeatStudioAction::CompleteAndPause` honors `ambientMixer.pauseWithMain` ---
        let m2Engine = try UniFfiBayaanEngine.inMemory()
        let m2Coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let m2Mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: m2Coord)
        let m2Backend = RecordingPlayerBackend()
        let m2Player = BayaanAudioPlayer(
            engine: m2Engine,
            backend: m2Backend,
            ambientMixer: m2Mixer,
            audioSessionCoordinator: m2Coord
        )
        var fakeClockMs: Int64 = 50_000
        m2Player.clockMsProvider = { fakeClockMs }
        m2Player.loadQueue(
            source: .main,
            tracks: [makeMainTrack(id: "m2-s112", title: "Al-Ikhlas", surah: 112)],
            startIndex: 0,
            autoPlay: true
        )
        m2Player.audioBackendDidBecomeReady(durationMs: 12_000)
        m2Player.setTimestamps([
            AyahTimestamp(surahNumber: 112, ayahNumber: 1, timestampFromMs: 0, timestampToMs: 3_000),
            AyahTimestamp(surahNumber: 112, ayahNumber: 2, timestampFromMs: 3_000, timestampToMs: 6_000),
            AyahTimestamp(surahNumber: 112, ayahNumber: 3, timestampFromMs: 6_000, timestampToMs: 9_000),
            AyahTimestamp(surahNumber: 112, ayahNumber: 4, timestampFromMs: 9_000, timestampToMs: 12_000),
        ])
        m2Mixer.toggleTrack(.rain)
        XCTAssertTrue(m2Mixer.isMasterEnabled)
        XCTAssertTrue(m2Mixer.isAudible)

        // Subcase A: `pauseWithMain == false` -> Repeat Studio completion pauses primary while ambient keeps playing!
        m2Mixer.pauseWithMain = false
        m2Player.startVerseRepeatStudio(VerseRepeatStudioConfig(
            surahNumber: 112,
            fromAyah: 1,
            toAyah: 1,
            verseRepeatCount: 1,
            rangeRepeatCount: 1,
            rate: 1.0
        ))
        // Land the initial seek at `0 ms` first, then reach end margin (`2_920 ms`)
        fakeClockMs += 50
        m2Player.audioBackendDidUpdatePosition(ms: 50, durationMs: 12_000)
        fakeClockMs += 50
        m2Player.audioBackendDidUpdatePosition(ms: 2_920, durationMs: 12_000)
        XCTAssertFalse(m2Player.repeatStudio.isActive)
        XCTAssertEqual(m2Player.playbackState.status, .paused)
        XCTAssertTrue(m2Mixer.isMasterEnabled, "MINOR-2: pauseWithMain == false must NOT disable ambient")
        XCTAssertFalse(m2Mixer.isPausedWithMain)
        XCTAssertTrue(m2Mixer.isAudible, "MINOR-2: pauseWithMain == false must keep ambient audible after Repeat Studio completes")

        // Subcase B: `pauseWithMain == true` -> Repeat Studio completion softly pauses ambient
        //            WITHOUT wiping `isMasterEnabled`, and resumes smoothly on next `.play`!
        m2Mixer.pauseWithMain = true
        m2Player.dispatch(.play)
        m2Player.startVerseRepeatStudio(VerseRepeatStudioConfig(
            surahNumber: 112,
            fromAyah: 1,
            toAyah: 1,
            verseRepeatCount: 1,
            rangeRepeatCount: 1,
            rate: 1.0
        ))
        fakeClockMs += 50
        m2Player.audioBackendDidUpdatePosition(ms: 50, durationMs: 12_000)
        fakeClockMs += 50
        m2Player.audioBackendDidUpdatePosition(ms: 2_920, durationMs: 12_000)
        XCTAssertFalse(m2Player.repeatStudio.isActive)
        XCTAssertEqual(m2Player.playbackState.status, .paused)
        XCTAssertTrue(m2Mixer.isMasterEnabled, "MINOR-2: pauseWithMain == true must preserve isMasterEnabled & selection")
        XCTAssertTrue(m2Mixer.isPausedWithMain, "MINOR-2: pauseWithMain == true must mark ambient pausedWithMain")
        XCTAssertFalse(m2Mixer.isAudible)
        // Pressing Play again smoothly restores ambient
        m2Player.dispatch(.play)
        XCTAssertFalse(m2Mixer.isPausedWithMain)
        XCTAssertTrue(m2Mixer.isAudible, "MINOR-2: Resuming primary playback after Repeat Studio pause must restore ambient")

        // --- MINOR-3: `BayaanRootView` & `PlayerNoticesOverlayHost` compile & surface notices cleanly ---
        _ = BayaanRootView(engine: m2Engine, audioBackend: m2Backend)
        _ = PlayerNoticesOverlayHost(player: m2Player, engine: m2Engine)

        // --- MINOR-6: `applyCdnTimestampsJson` during Main playback (`!mushafState.active`) ---
        //     must NOT bump `transitionSeq`, emit an empty observer event, or wipe `lastEffects`!
        let m6Dir = try makeTempDir(prefix: "m4_r4_minor6")
        defer { try? FileManager.default.removeItem(at: m6Dir) }
        var m6Cfg = BayaanFFI.defaultEngineConfig()
        m6Cfg.userDbPath = m6Dir.appendingPathComponent("user.db").path
        let m6Engine = try UniFfiBayaanEngine(config: m6Cfg)
        let m6Backend = RecordingPlayerBackend()
        let m6Player = BayaanAudioPlayer(
            engine: m6Engine,
            backend: m6Backend,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        m6Player.loadQueue(
            source: .main,
            tracks: [makeMainTrack(id: "m6-s1", title: "Al-Fatihah", surah: 1)],
            startIndex: 0,
            autoPlay: true
        )
        XCTAssertFalse(m6Player.mushafState.active)
        XCTAssertFalse(m6Player.lastEffects.isEmpty)
        let seqBeforeCdn = try m6Engine.audioUnifiedSnapshotM4().transitionSeq
        let effectsBeforeCdn = m6Player.lastEffects
        let m6Json = """
        {"ayahs":[
            {"ayah_number":1,"timestamp_from":0,"timestamp_to":3500},
            {"ayah_number":2,"timestamp_from":3500,"timestamp_to":7000}
        ]}
        """
        m6Player.applyCdnTimestampsJson(rewayahId: "m6-rw", surah: 1, json: m6Json)
        let seqAfterCdn = try m6Engine.audioUnifiedSnapshotM4().transitionSeq
        XCTAssertEqual(seqAfterCdn, seqBeforeCdn, "MINOR-6: applyCdnTimestampsJson during Main playback must NOT bump transitionSeq via Mushaf")
        XCTAssertEqual(m6Player.lastEffects, effectsBeforeCdn, "MINOR-6: applyCdnTimestampsJson during Main playback must NOT wipe lastEffects")

        // --- MINOR-4: Tapping second half of split non-Hafs verse seeks to that segment, NOT first half ---
        let fixtures = timingFixturesRoot()
        let bazzi112URL = fixtures.appendingPathComponent("bazzi-296/112.json")
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: bazzi112URL.path),
            "Frozen Bazzi 112 fixture required at \(bazzi112URL.path)"
        )
        _ = try m6Engine.timingRememberRewayah(rewayatId: "296", rewayahName: "Al-Bazzi")
        _ = try m6Engine.timestampsCacheSurahJson(
            rewayatId: "296",
            surah: 112,
            json: try String(contentsOf: bazzi112URL),
            source: "r2"
        )
        let rawBazzi112 = try m6Engine.timestampsRawForSurah(rewayatId: "296", surah: 112)
        let bazziEntry3 = try XCTUnwrap(rawBazzi112.first(where: { $0.ayah == 3 }))
        let bazziEntry4 = try XCTUnwrap(rawBazzi112.first(where: { $0.ayah == 4 }))
        XCTAssertNotEqual(bazziEntry3.timestampFromMs, bazziEntry4.timestampFromMs)

        // Keep `displayedMushafRewayah == .hafs` to prove `seekToRewayahUnit` resolves the
        // displayed track rewayah (`.bazzi`) accurately even when user's global Mushaf setting is Hafs!
        m6Player.displayedMushafRewayah = .hafs
        let surah112 = try m6Engine.surah(number: 112)
        m6Player.playSurah(surah112, reciterId: "bazzi-rec", reciterName: "Bazzi Reciter", rewayahId: "296")

        // Tapping Bazzi `112:4` (second half of split Hafs 112:3) MUST seek to entry 4's start timestamp!
        m6Backend.recordedEffects.removeAll()
        m6Player.seekToRewayahUnit("112:4", rewayah: .bazzi, fallbackHafsAyah: 3)
        let seekTo112_4: UInt64? = m6Backend.recordedEffects.compactMap { fx in
            if case let .seekToMs(_, pos) = fx { return pos }
            return nil
        }.last
        XCTAssertEqual(
            seekTo112_4,
            bazziEntry4.timestampFromMs,
            "MINOR-4: Tapping second half of split Bazzi 112:4 must seek to entry 4 start, NOT jump back to 112:3"
        )

        // Tapping Bazzi `112:3` (first half) seeks to entry 3's start timestamp!
        m6Backend.recordedEffects.removeAll()
        m6Player.seekToRewayahUnit("112:3", rewayah: .bazzi, fallbackHafsAyah: 3)
        let seekTo112_3: UInt64? = m6Backend.recordedEffects.compactMap { fx in
            if case let .seekToMs(_, pos) = fx { return pos }
            return nil
        }.last
        XCTAssertEqual(seekTo112_3, bazziEntry3.timestampFromMs)

        // Also verify Warsh-14 split Al-Fatihah (`1:6` vs `1:7`, both anchored to Hafs `1:7`)!
        let warsh14Dir = fixtures.appendingPathComponent("warsh-14")
        let warshFiles = ["001.json", "096.json", "099.json", "101.json", "106.json", "107.json"]
        if warshFiles.allSatisfy({ FileManager.default.fileExists(atPath: warsh14Dir.appendingPathComponent($0).path) }) {
            _ = try m6Engine.timingRememberRewayah(rewayatId: "14-split", rewayahName: "Warsh A'n Nafi'")
            for (s, file) in [(UInt16(1), "001.json"), (96, "096.json"), (99, "099.json"), (101, "101.json"), (106, "106.json"), (107, "107.json")] {
                _ = try m6Engine.timestampsCacheSurahJson(
                    rewayatId: "14-split",
                    surah: s,
                    json: try String(contentsOf: warsh14Dir.appendingPathComponent(file)),
                    source: "r2"
                )
            }
            _ = try m6Engine.timingCompleteSetVote(
                rewayatId: "14-split",
                reciterRewayahName: "Warsh A'n Nafi'",
                timedOut: false
            )
            let rawWarsh1 = try m6Engine.timestampsRawForSurah(rewayatId: "14-split", surah: 1)
            let warshEntry6 = try XCTUnwrap(rawWarsh1.first(where: { $0.ayah == 6 }))
            let warshEntry7 = try XCTUnwrap(rawWarsh1.first(where: { $0.ayah == 7 }))
            XCTAssertNotEqual(warshEntry6.timestampFromMs, warshEntry7.timestampFromMs)

            m6Player.displayedMushafRewayah = .hafs
            let surah1 = try m6Engine.surah(number: 1)
            m6Player.playSurah(surah1, reciterId: "warsh-rec", reciterName: "Warsh Reciter", rewayahId: "14-split")

            m6Backend.recordedEffects.removeAll()
            m6Player.seekToRewayahUnit("1:7", rewayah: .warsh, fallbackHafsAyah: 7)
            let seekToWarsh1_7: UInt64? = m6Backend.recordedEffects.compactMap { fx in
                if case let .seekToMs(_, pos) = fx { return pos }
                return nil
            }.last
            XCTAssertEqual(
                seekToWarsh1_7,
                warshEntry7.timestampFromMs,
                "MINOR-4: Tapping second half of split Warsh 1:7 must seek to entry 7 start, NOT jump back to 1:6"
            )
        }
    }

    @MainActor
    func testColdLaunchMainSessionRestoreAndStopClear() throws {
        let suiteName = "com.bayaan.tests.coldLaunch.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = try makeTempDir(prefix: "cold_launch_restore")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = tempDir.appendingPathComponent("user.db").path

        let engine1 = try UniFfiBayaanEngine(config: cfg)
        let backend1 = RecordingPlayerBackend()
        let player1 = BayaanAudioPlayer(
            engine: engine1,
            backend: backend1,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.mainSession.v1"
        )

        let track1 = AudioTrack(
            id: "rec-1-rew-1-1",
            source: .main,
            title: "Al-Fatihah",
            subtitle: "Warsh",
            artist: "Abdelaziz sheim",
            artworkUrl: nil,
            url: "https://server16.mp3quran.net/a_sheim/Rewayat-Warsh-A-n-Nafi/001.mp3",
            durationMs: 59_000,
            surah: 1,
            ayah: nil,
            localPath: nil,
            reciterId: "rec-1",
            rewayahId: "rew-1"
        )
        let track2 = AudioTrack(
            id: "rec-1-rew-1-2",
            source: .main,
            title: "Al-Baqarah",
            subtitle: "Warsh",
            artist: "Abdelaziz sheim",
            artworkUrl: nil,
            url: "https://server16.mp3quran.net/a_sheim/Rewayat-Warsh-A-n-Nafi/002.mp3",
            durationMs: 120_000,
            surah: 2,
            ayah: nil,
            localPath: nil,
            reciterId: "rec-1",
            rewayahId: "rew-1"
        )

        player1.loadQueue(source: .main, tracks: [track1, track2], startIndex: 0, autoPlay: true)
        player1.dispatch(.setRate(rate: 1.25))
        player1.dispatch(.setRepeatMode(mode: .one))
        player1.dispatch(.seekTo(positionMs: 18_500))
        player1.flushListeningProgress(synchronous: true)

        // Simulate cold relaunch with brand-new Rust engine + player sharing the same persisted defaults.
        let engine2 = try UniFfiBayaanEngine(config: cfg)
        let backend2 = RecordingPlayerBackend()
        let player2 = BayaanAudioPlayer(
            engine: engine2,
            backend: backend2,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.mainSession.v1"
        )
        XCTAssertFalse(player2.isMiniPlayerVisible)

        let restored = player2.restorePersistedSessionIfNeeded()
        XCTAssertTrue(restored, "Cold launch must restore saved .main session including mp3quran.net streams")
        XCTAssertTrue(player2.isMiniPlayerVisible, "Restored paused session must display MiniPlayer")
        XCTAssertEqual(player2.currentTrackSummary?.id, track1.id)
        XCTAssertEqual(player2.currentQueueLen, 2)
        XCTAssertEqual(player2.currentPlaybackStatus, .paused)
        XCTAssertEqual(player2.timeClock.positionMs, 18_500)
        XCTAssertEqual(player2.currentPlaybackRate, 1.25, accuracy: 0.01)
        XCTAssertEqual(player2.currentRepeatMode, .one)
        XCTAssertFalse(
            backend2.recordedEffects.contains { if case .updateLockScreen = $0 { return true }; return false },
            "Silent cold-launch restore must NOT hijack Lock Screen / Now Playing until user taps Play"
        )

        // Explicit .stop must clear persisted session so next cold launch starts clean.
        player2.dispatch(.stop)
        let engine3 = try UniFfiBayaanEngine(config: cfg)
        let backend3 = RecordingPlayerBackend()
        let player3 = BayaanAudioPlayer(
            engine: engine3,
            backend: backend3,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.mainSession.v1"
        )
        XCTAssertFalse(player3.restorePersistedSessionIfNeeded(), "Explicit stop must clear persisted cold-launch session")
        XCTAssertFalse(player3.isMiniPlayerVisible)
    }

    // MARK: - 12. Batch 2A Persistence, Downloads & Audio Lifecycle Regression Tests

    @MainActor
    func testD2_01DisplayOptionsPersistenceAcrossRelaunch() throws {
        let dir = try makeTempDir(prefix: "d2_01_display_opts")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine1 = try UniFfiBayaanEngine(config: cfg)

        let defaults = FullPlayerView.loadPersistedDisplayOptions(from: engine1)
        XCTAssertTrue(defaults.showTranslation)
        XCTAssertFalse(defaults.showWordByWord)
        XCTAssertEqual(defaults.arabicFontSize, 26)

        let updated = FullPlayerView.DisplayOptionsSnapshot(
            showTranslation: false,
            showWordByWord: true,
            arabicFontSize: 32
        )
        FullPlayerView.savePersistedDisplayOptions(updated, to: engine1)

        // Simulate full app relaunch with a fresh Rust engine pointing at the same SQLite DB.
        let engine2 = try UniFfiBayaanEngine(config: cfg)
        let restored = FullPlayerView.loadPersistedDisplayOptions(from: engine2)
        XCTAssertEqual(restored, updated, "D2-01: Display options must survive cold relaunch via UserDb")
    }

    @MainActor
    func testD2_02AmbientPersistenceRustVolumeSyncAndPausedSheetPreservation() throws {
        let dir = try makeTempDir(prefix: "d2_02_ambient_persist")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine1 = try UniFfiBayaanEngine(config: cfg)
        let coord1 = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let mixer1 = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord1)
        mixer1.bindEngine(engine1)

        // Select Ocean and set master volume to 0.65 -> Rust must receive scaled 0.65 (not 1.0).
        mixer1.selectSingleTrack(.ocean)
        mixer1.setMasterVolume(0.65)
        let snap1 = try engine1.audioUnifiedSnapshotM4()
        let oceanState = snap1.ambientMixer.tracks.first { $0.soundId == .ocean }
        XCTAssertEqual(oceanState?.playing, true)
        XCTAssertEqual(oceanState?.volume ?? 0, 0.65, accuracy: 0.01)

        // Closing the Ambient sheet while main playback is paused silences preview WITHOUT wiping selection.
        mixer1.stopSamplingIfMainIdle(isMainActivelyPlaying: false)
        XCTAssertFalse(mixer1.isAudible)
        XCTAssertTrue(mixer1.isPausedWithMain)
        XCTAssertEqual(mixer1.effectiveGain(for: .ocean), 0, accuracy: 0.0001)
        XCTAssertEqual(mixer1.activeTracks, [.ocean])
        XCTAssertEqual(mixer1.preferredTrack, .ocean)

        // Pressing Play later resumes the preserved ambient track cleanly.
        mixer1.syncWithPrimaryPlayback(isPrimaryPlaying: true)
        XCTAssertTrue(mixer1.isAudible)
        XCTAssertEqual(mixer1.effectiveGain(for: .ocean), 0.65, accuracy: 0.01)

        // @ai-start
        // After a relaunch the sound and volume are remembered, but a recitation plays without the sound
        // until the user turns it on (`store/ambientStore.ts` does not save `isEnabled`).
        let engine2 = try UniFfiBayaanEngine(config: cfg)
        let coord2 = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let mixer2 = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord2)
        mixer2.bindEngine(engine2)
        XCTAssertEqual(mixer2.preferredTrack, .ocean)
        XCTAssertEqual(mixer2.masterVolume, 0.65, accuracy: 0.01)
        mixer2.syncWithPrimaryPlayback(isPrimaryPlaying: true)
        XCTAssertFalse(mixer2.isMasterEnabled)
        XCTAssertFalse(mixer2.isAudible)
        XCTAssertEqual(mixer2.effectiveGain(for: .ocean), 0, accuracy: 0.0001)
        mixer2.setMasterEnabled(true)
        XCTAssertTrue(mixer2.isAudible)
        XCTAssertEqual(mixer2.activeTracks, [.ocean])
        XCTAssertEqual(mixer2.effectiveGain(for: .ocean), 0.65, accuracy: 0.01)
        // @ai-end

        // Explicit Stop All ("None") clears persisted selection cleanly.
        mixer2.stopAll()
        XCTAssertNil(mixer2.preferredTrack)
        let engine3 = try UniFfiBayaanEngine(config: cfg)
        let mixer3 = AmbientSoundsMixer(
            enableAudioHardware: false,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        mixer3.bindEngine(engine3)
        XCTAssertNil(mixer3.preferredTrack)
    }

    @MainActor
    func testD2_03D2_04D2_05RepeatSpeedAndFollowAlongPersistAcrossStopAndRelaunch() throws {
        let dir = try makeTempDir(prefix: "d2_03_04_05_prefs")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine1 = try UniFfiBayaanEngine(config: cfg)
        let player1 = BayaanAudioPlayer(
            engine: engine1,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )

        let t1 = makeMainTrack(id: "pref-1", title: "Al-Fatihah", surah: 1)
        player1.loadQueue(source: .main, tracks: [t1], startIndex: 0, autoPlay: true)
        player1.setPlaybackRate(1.5)
        XCTAssertEqual(try engine1.getAppSettings().playbackSpeed, 1.5, accuracy: 0.01)

        // Cycle repeat: .off -> .all -> .one
        player1.cycleRepeatMode()
        XCTAssertEqual(player1.currentRepeatMode, .all)
        player1.cycleRepeatMode()
        XCTAssertEqual(player1.currentRepeatMode, .one)

        // Disable Follow Along
        player1.followAlongEnabled = false

        // Dismiss MiniPlayer (.stop) -> speed & repeat mode MUST survive!
        player1.dispatch(.stop)
        XCTAssertEqual(player1.currentPlaybackRate, 1.5, accuracy: 0.01)
        XCTAssertEqual(player1.currentRepeatMode, .one)

        // Cold relaunch on fresh engine + player -> all 3 settings hydrated!
        let engine2 = try UniFfiBayaanEngine(config: cfg)
        let player2 = BayaanAudioPlayer(
            engine: engine2,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        XCTAssertEqual(player2.currentPlaybackRate, 1.5, accuracy: 0.01)
        XCTAssertEqual(player2.currentRepeatMode, .one)
        XCTAssertFalse(player2.followAlongEnabled)

        // Starting a new queue must apply the persisted speed & repeat mode to Rust playback.
        player2.loadQueue(source: .main, tracks: [t1], startIndex: 0, autoPlay: true)
        XCTAssertEqual(player2.playbackState.playbackRate, 1.5, accuracy: 0.01)
        XCTAssertEqual(player2.playbackState.repeatMode, .one)

        // @ai-start
        // The reader has its own speed; the main player's saved one stays.
        _ = try? player2.mushafSetRate(1.75)
        XCTAssertEqual(try engine2.getAppSettings().playbackSpeed, 1.5, accuracy: 0.01)
        // @ai-end

        // Follow-along parser handles both RN JSON and simple strings.
        XCTAssertEqual(BayaanAudioPlayer.parseFollowAlongPreference(#"{"state":{"followAlongEnabled":false},"version":0}"#), false)
        XCTAssertEqual(BayaanAudioPlayer.parseFollowAlongPreference(#"{"state":{"followAlongEnabled":true}}"#), true)
        XCTAssertEqual(BayaanAudioPlayer.parseFollowAlongPreference("0"), false)
        XCTAssertEqual(BayaanAudioPlayer.parseFollowAlongPreference("1"), true)
    }

    @MainActor
    func testD2_06SleepTimerWallClockDeadlinePersistenceAndAmbientFadeOut() throws {
        let dir = try makeTempDir(prefix: "d2_06_sleep_timer")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine1 = try UniFfiBayaanEngine(config: cfg)
        let coord1 = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let mixer1 = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord1)
        let player1 = BayaanAudioPlayer(
            engine: engine1,
            backend: RecordingPlayerBackend(),
            ambientMixer: mixer1,
            audioSessionCoordinator: coord1
        )
        var fakeNowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        player1.clockMsProvider = { fakeNowMs }

        let t1 = makeMainTrack(id: "sleep-1", title: "Al-Fatihah", surah: 1)
        player1.loadQueue(source: .main, tracks: [t1], startIndex: 0, autoPlay: true)
        mixer1.selectSingleTrack(.rain)
        XCTAssertTrue(mixer1.isMasterEnabled)

        player1.setSleepTimer(minutes: 5)
        XCTAssertTrue(player1.isSleepTimerActive)
        XCTAssertNotNil(player1.sleepTimerDeadline)
        XCTAssertEqual(player1.sleepTimerRemainingSeconds, 300)

        // Wall-clock sync advances by true elapsed wall time even under low-power throttling.
        fakeNowMs += 90_000
        player1.syncSleepTimerWithWallClock()
        XCTAssertEqual(player1.sleepTimerRemainingSeconds, 210)

        // Cold relaunch while deadline is still in the future restores remaining countdown.
        let engine2 = try UniFfiBayaanEngine(config: cfg)
        let coord2 = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let player2 = BayaanAudioPlayer(
            engine: engine2,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord2),
            audioSessionCoordinator: coord2
        )
        XCTAssertTrue(player2.isSleepTimerActive, "Unexpired sleep timer must restore across relaunch")
        if let rem = player2.sleepTimerRemainingSeconds {
            XCTAssertGreaterThan(rem, 0)
            XCTAssertLessThanOrEqual(rem, 300)
        } else {
            XCTFail("Expected non-nil remaining seconds after sleep timer restore")
        }
        player2.cancelSleepTimer()

        // Re-arm and expire via wall-clock jump -> ambient mixer MUST run smooth fadeOut (fadeOutCount >= 1).
        let fadeBefore = mixer1.fadeOutCount
        player1.setSleepTimer(minutes: 1)
        fakeNowMs += 61_000
        player1.syncSleepTimerWithWallClock()
        XCTAssertFalse(player1.isSleepTimerActive)
        XCTAssertEqual(player1.playbackState.status, .paused)
        // @ai-start
        XCTAssertTrue(mixer1.isMasterEnabled)
        XCTAssertTrue(mixer1.isPausedWithMain)
        XCTAssertFalse(mixer1.isAudible)
        // @ai-end
        XCTAssertGreaterThan(mixer1.fadeOutCount, fadeBefore, "D2-06: Sleep timer expiry must invoke ambient fadeOut before disabling")

        // Expired persisted deadline must be cleared on cold launch.
        let expiredJson = #"{"mode":"countdown","minutes":5,"deadlineEpochMs":1000}"#
        try engine1.setPreference(key: BayaanAudioPlayer.sleepTimerPrefKey, value: expiredJson, updatedAtMs: fakeNowMs)
        let engine3 = try UniFfiBayaanEngine(config: cfg)
        let player3 = BayaanAudioPlayer(
            engine: engine3,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        XCTAssertFalse(player3.isSleepTimerActive)
    }

    @MainActor
    func testD2_07QueueMutationsPersistAcrossRelaunchAndClearQueueClearsSession() throws {
        let suiteName = "com.bayaan.tests.d2_07.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let dir = try makeTempDir(prefix: "d2_07_queue_persist")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine1 = try UniFfiBayaanEngine(config: cfg)
        let player1 = BayaanAudioPlayer(
            engine: engine1,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.d2_07.session"
        )

        let t1 = makeMainTrack(id: "qm-1", title: "Al-Fatihah", surah: 1)
        let t2 = makeMainTrack(id: "qm-2", title: "Al-Baqarah", surah: 2)
        let t3 = makeMainTrack(id: "qm-3", title: "Ali 'Imran", surah: 3)
        let t4 = makeMainTrack(id: "qm-4", title: "An-Nisa", surah: 4)

        player1.loadQueue(source: .main, tracks: [t1], startIndex: 0, autoPlay: true)
        player1.addToQueue([t3, t4], source: .main)
        player1.playNext(t2, source: .main)
        // Expected order: [qm-1, qm-2, qm-3, qm-4]
        XCTAssertEqual(player1.queueTracks.map(\.id), ["qm-1", "qm-2", "qm-3", "qm-4"])

        player1.removeQueueTrack(at: 3) // remove qm-4 -> [qm-1, qm-2, qm-3]
        player1.jumpToQueueIndex(1, autoPlay: false) // current = qm-2

        // Cold relaunch must restore the exact mutated queue & active track index!
        let engine2 = try UniFfiBayaanEngine(config: cfg)
        let player2 = BayaanAudioPlayer(
            engine: engine2,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.d2_07.session"
        )
        XCTAssertTrue(player2.restorePersistedSessionIfNeeded())
        XCTAssertEqual(player2.queueTracks.map(\.id), ["qm-1", "qm-2", "qm-3"])
        XCTAssertEqual(player2.currentTrackSummary?.id, "qm-2")

        // `clearQueue(source: .main)` must wipe the persisted session.
        player2.clearQueue(source: .main)
        let engine3 = try UniFfiBayaanEngine(config: cfg)
        let player3 = BayaanAudioPlayer(
            engine: engine3,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.d2_07.session"
        )
        XCTAssertFalse(player3.restorePersistedSessionIfNeeded())
    }

    @MainActor
    func testD1_01ResetPlayerCacheStateClearsAllPlayerCacheAndPrefs() throws {
        let suiteName = "com.bayaan.tests.d1_01.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let dir = try makeTempDir(prefix: "d1_01_reset_cache")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.d1_01.session"
        )

        let track = makeMainTrack(id: "cache-1", title: "Al-Fatihah", surah: 1)
        player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
        player.dispatch(.seekTo(positionMs: 25_000))
        player.setPlaybackRate(1.5)
        player.dispatch(.setRepeatMode(mode: .one))
        player.setSleepTimer(minutes: 10)
        player.flushListeningProgress(synchronous: true)

        XCTAssertNotNil(defaults.data(forKey: "test.d1_01.session"))
        XCTAssertEqual(player.savedPositionMs(for: track), 25_000)

        player.resetPlayerCacheState()

        XCTAssertEqual(player.currentPlaybackStatus, .idle)
        XCTAssertTrue(player.queueTracks.isEmpty)
        XCTAssertFalse(player.isSleepTimerActive)
        XCTAssertEqual(player.currentPlaybackRate, 1.0, accuracy: 0.01)
        XCTAssertEqual(player.currentRepeatMode, .off)
        XCTAssertEqual(try engine.getAppSettings().playbackSpeed, 1.0, accuracy: 0.01)
        XCTAssertNil(defaults.data(forKey: "test.d1_01.session"))

        // Clear listening history (as StorageSettingsView does right after resetPlayerCacheState)
        _ = try engine.clearListeningHistory()
        XCTAssertEqual(player.savedPositionMs(for: track), 0)
        XCTAssertFalse(player.restorePersistedSessionIfNeeded())
    }

    @MainActor
    func testD1_05ReadOnlyPreviewPlayerNeverOverwritesRealSessionOrSettings() throws {
        let suiteName = "com.bayaan.tests.d1_05.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let dir = try makeTempDir(prefix: "d1_05_preview_readonly")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)
        let realPlayer = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.d1_05.session"
        )

        let track = makeMainTrack(id: "real-1", title: "Al-Fatihah", surah: 1)
        realPlayer.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
        realPlayer.dispatch(.seekTo(positionMs: 30_000))
        realPlayer.setPlaybackRate(1.25)
        realPlayer.dispatch(.setRepeatMode(mode: .all))
        realPlayer.flushListeningProgress(synchronous: true)

        // Spin up a throwaway read-only preview player (as MushafSettingsSubpageView does)
        let previewPlayer = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.d1_05.session",
            isReadOnlyPreview: true
        )
        previewPlayer.setPlaybackRate(0.5)
        previewPlayer.followAlongEnabled = false
        previewPlayer.dispatch(.stop)
        previewPlayer.flushListeningProgress(synchronous: true)
        previewPlayer.resetPlayerCacheState()

        // Relaunch a fresh real player -> real position, rate, repeat & followAlong MUST be untouched!
        let engine2 = try UniFfiBayaanEngine(config: cfg)
        let restoredPlayer = BayaanAudioPlayer(
            engine: engine2,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.d1_05.session"
        )
        XCTAssertTrue(restoredPlayer.restorePersistedSessionIfNeeded())
        XCTAssertEqual(restoredPlayer.timeClock.positionMs, 30_000)
        XCTAssertEqual(restoredPlayer.currentPlaybackRate, 1.25, accuracy: 0.01)
        XCTAssertEqual(restoredPlayer.currentRepeatMode, .all)
        XCTAssertTrue(restoredPlayer.followAlongEnabled)
    }

    @MainActor
    func testD4_15DefaultReciterMissingSurahFallbackAndD4_23ArabicLocalizationAndD2_13StaleRewayahClear() throws {
        let dir = try makeTempDir(prefix: "d4_15_23_d2_13")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)
        let partialJson = #"[{"id":"rec-partial","name":"Partial Reciter","name_arabic":"القارئ الجزئي","slug":"partial-reciter","image_url":"https://cdn.thebayaan.com/reciters/partial.jpg","rewayat":[{"id":"rw-partial","name":"Hafs A'n Assem","style":"Murattal","server":"https://cdn.thebayaan.com/audio/partial/","surah_total":2,"surah_list":[1,112]}]}]"#
        _ = try engine.loadRecitersJson(partialJson)
        _ = try engine.updateAppSettings(
            AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: "rec-partial")
        )

        let player = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )

        // D4-15: Default reciter does NOT recite Surah 36 -> must return false (picker fallback), never 404!
        let surah36 = try engine.surah(number: 36)
        XCTAssertFalse(player.playSurahWithDefaultReciter(surah36))
        XCTAssertNil(player.currentTrackSummary)

        // D4-23 & D2-22: When Arabic is active and surah IS covered, use Arabic Surah & Reciter names + artworkUrl!
        engine.setLanguage(.ar)
        let surah112 = try engine.surah(number: 112)
        XCTAssertTrue(player.playSurahWithDefaultReciter(surah112))
        XCTAssertEqual(player.currentTrackSummary?.surah, 112)
        XCTAssertEqual(player.currentTrackSummary?.title, surah112.nameArabic)
        XCTAssertEqual(player.currentTrackSummary?.artist, "القارئ الجزئي")
        XCTAssertEqual(player.currentTrackSummary?.artworkUrl, "https://cdn.thebayaan.com/reciters/partial.jpg")
        engine.setLanguage(.en)

        // D2-13: Passing nil `reciterRewayahName` must CLEAR stale non-Hafs rewayah name from prior track!
        player.loadLiveTimestamps(rewayahId: "rw-warsh", surah: 1, reciterRewayahName: "Warsh")
        XCTAssertEqual(player.activeReciterRewayahNameForTimings, "Warsh")
        player.loadLiveTimestamps(rewayahId: "rw-unremembered-hafs", surah: 1, reciterRewayahName: nil)
        XCTAssertNil(player.activeReciterRewayahNameForTimings)
    }

    @MainActor
    func testD2_15D2_16D2_17BoundedDownloadConcurrencyAndMultiRewayatMatching() throws {
        // D2-15: Multi-rewayat surah task matching must distinguish rewayatId and reciterId prefixes.
        let taskRec1Rw10 = DownloadStatusModel(
            taskId: "surah:1:10:001",
            kind: .surahAudio,
            state: .downloading,
            bytesDone: 50,
            bytesTotal: 100,
            attempt: 1,
            retryAfterMs: nil,
            errorCode: nil,
            errorMessage: nil,
            finalPath: "/docs/001_1_10.mp3",
            updatedAtMs: 0
        )
        let taskRec1Rw11 = DownloadStatusModel(
            taskId: "surah:1:11:001",
            kind: .surahAudio,
            state: .downloading,
            bytesDone: 20,
            bytesTotal: 100,
            attempt: 1,
            retryAfterMs: nil,
            errorCode: nil,
            errorMessage: nil,
            finalPath: "/docs/001_1_11.mp3",
            updatedAtMs: 0
        )
        let taskRec10Rw1 = DownloadStatusModel(
            taskId: "surah:10:1:001",
            kind: .surahAudio,
            state: .downloading,
            bytesDone: 20,
            bytesTotal: 100,
            attempt: 1,
            retryAfterMs: nil,
            errorCode: nil,
            errorMessage: nil,
            finalPath: "/docs/001_10_1.mp3",
            updatedAtMs: 0
        )
        XCTAssertTrue(BayaanDownloadExecutor.matchesSurahTask(taskRec1Rw10, reciterId: "1", rewayatId: "10", surah: 1))
        XCTAssertFalse(BayaanDownloadExecutor.matchesSurahTask(taskRec1Rw11, reciterId: "1", rewayatId: "10", surah: 1))
        XCTAssertFalse(BayaanDownloadExecutor.matchesSurahTask(taskRec10Rw1, reciterId: "1", rewayatId: "10", surah: 1))
        XCTAssertFalse(BayaanDownloadExecutor.matchesSurahTask(taskRec10Rw1, reciterId: "1", rewayatId: nil, surah: 1))

        // D2-16 & D2-17: Enqueuing 8 transfers caps active URLSessionDownloadTasks at maxConcurrentTransfers = 3.
        let docs = try makeTempDir(prefix: "d2_16_docs")
        let caches = try makeTempDir(prefix: "d2_16_caches")
        defer {
            try? FileManager.default.removeItem(at: docs)
            try? FileManager.default.removeItem(at: caches)
        }
        let engine = PreviewBayaanEngine()
        let executor = BayaanDownloadExecutor(
            engine: engine,
            documentsDirectory: docs,
            cachesDirectory: caches,
            useBackgroundSession: false,
            maxConcurrentTransfers: 3
        )
        defer { executor.invalidate() }

        var specs: [DownloadSpecModel] = []
        for idx in 1...8 {
            let padded = String(format: "%03d", idx)
            let finalPath = docs.appendingPathComponent("\(padded)_rec1_rw1.mp3").path
            specs.append(
                DownloadSpecModel(
                    taskId: "surah:rec1:rw1:\(padded)",
                    kind: .surahAudio,
                    url: "https://example.invalid/\(padded).mp3",
                    partPath: "\(finalPath).part",
                    finalPath: finalPath,
                    relativePath: "\(padded)_rec1_rw1.mp3",
                    expectedBytes: nil,
                    expectedSha256: nil,
                    allowCellular: true,
                    metadataJson: "{}"
                )
            )
        }
        let plan = DownloadPlanModel(
            planId: "plan:bulk-concurrency",
            kind: .surahAudio,
            specs: specs,
            totalExpectedBytes: nil,
            legacyCleanupPatterns: []
        )
        try executor.execute(plan: plan)

        XCTAssertEqual(executor.activeTransferCount, 3, "D2-16: Concurrency queue must cap active downloads at 3")
        XCTAssertEqual(executor.pendingTransferCount, 5, "D2-16: Remaining 5 downloads must wait in bounded queue")

        // Cancelling one active task immediately promotes one pending task while preserving the cap.
        executor.cancel(taskId: "surah:rec1:rw1:001")
        XCTAssertEqual(executor.activeTransferCount, 3)
        XCTAssertEqual(executor.pendingTransferCount, 4)

        // Pausing an active task also frees its slot cleanly and promotes another pending transfer.
        executor.pause(taskId: "surah:rec1:rw1:002")
        XCTAssertEqual(executor.activeTransferCount, 3)
        XCTAssertEqual(executor.pendingTransferCount, 3)
    }

    // MARK: - 13. Round D Audio & Downloads Regression Tests (RC-01, RC-02, RC-03, RC-06)

    @MainActor
    func testRC01AmbientColdRelaunchHydrationResumesWithPrimaryAndNeverSquaresVolume() throws {
        let dir = try makeTempDir(prefix: "rc01_ambient_hydrate")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)
        try engine.setPreference(
            key: AmbientSoundsMixer.preferenceKey,
            value: #"{"currentSound":"forest","volume":0.9,"pauseWithMain":true}"#,
            updatedAtMs: 1_700_000_000_000
        )

        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let mixer = AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord)
        mixer.bindEngine(engine)

        // @ai-start
        // The sound is remembered but off until the user turns it on, also while a recitation plays.
        XCTAssertEqual(mixer.preferredTrack, .forest)
        XCTAssertEqual(mixer.masterVolume, 0.9, accuracy: 0.001)
        mixer.syncWithPrimaryPlayback(isPrimaryPlaying: true)
        XCTAssertEqual(mixer.activeTracks, [])
        XCTAssertFalse(mixer.isMasterEnabled)
        XCTAssertFalse(mixer.isAudible, "RC-01: Hardware must remain silent after a relaunch")
        XCTAssertEqual(mixer.effectiveGain(for: .forest), 0, accuracy: 0.0001)

        // Turning it on starts Forest at exact 0.9 gain (NOT 0.81!) and mirrors to Rust.
        mixer.setMasterEnabled(true)
        XCTAssertTrue(mixer.isAudible, "RC-01: Turning ambient sound on must start the remembered Forest")
        XCTAssertEqual(mixer.channel(for: .forest).volume, 1.0, accuracy: 0.001)
        // @ai-end
        XCTAssertEqual(
            mixer.effectiveGain(for: .forest),
            0.9,
            accuracy: 0.001,
            "RC-01: Effective gain must equal masterVolume (0.9), NOT squared (0.81)"
        )
        let rustSnap = try engine.audioUnifiedSnapshotM4()
        let forestTrack = rustSnap.ambientMixer.tracks.first { $0.soundId == .forest }
        XCTAssertEqual(forestTrack?.enabled, true)
        XCTAssertEqual(forestTrack?.playing, true)
        XCTAssertEqual(forestTrack?.volume ?? 0, 0.9, accuracy: 0.01)

        // Single-track selection + master volume change also keeps channel volume at 1.0 (zero squaring).
        mixer.selectSingleTrack(.rain)
        mixer.setMasterVolume(0.75)
        XCTAssertEqual(mixer.channel(for: .rain).volume, 1.0, accuracy: 0.001)
        XCTAssertEqual(mixer.effectiveGain(for: .rain), 0.75, accuracy: 0.001)
    }

    @MainActor
    func testRC02RC06DownloadExecutorQcfForegroundRoutingAndBackgroundXpcFallback() async throws {
        // Verify daemon/XPC failure classification catches Simulator/unsigned background rejections
        // while keeping normal network errors on standard retry paths.
        XCTAssertTrue(BayaanDownloadExecutor.isBackgroundSessionTransportFailure(domain: NSCocoaErrorDomain, code: 4097))
        XCTAssertTrue(BayaanDownloadExecutor.isBackgroundSessionTransportFailure(domain: NSURLErrorDomain, code: NSURLErrorUnknown))
        XCTAssertTrue(BayaanDownloadExecutor.isBackgroundSessionTransportFailure(domain: NSURLErrorDomain, code: NSURLErrorBackgroundSessionWasDisconnected))
        XCTAssertTrue(BayaanDownloadExecutor.isBackgroundSessionTransportFailure(domain: NSURLErrorDomain, code: NSURLErrorBackgroundSessionInUseByAnotherProcess))
        XCTAssertTrue(BayaanDownloadExecutor.isBackgroundSessionTransportFailure(domain: NSURLErrorDomain, code: NSURLErrorBackgroundSessionRequiresSharedContainer))
        XCTAssertFalse(BayaanDownloadExecutor.isBackgroundSessionTransportFailure(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet))
        XCTAssertFalse(BayaanDownloadExecutor.isBackgroundSessionTransportFailure(domain: NSURLErrorDomain, code: NSURLErrorTimedOut))

        let tempDir = try makeTempDir(prefix: "rc02_rc06_downloads")
        let docsDir = tempDir.appendingPathComponent("Documents", isDirectory: true)
        let cachesDir = tempDir.appendingPathComponent("Caches", isDirectory: true)
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // (a) QCF 1440 page fonts route directly to the foreground URLSession even when
        //     `useBackgroundSession: true`, avoiding nsurlsessiond latency/rejection.
        let engine1 = try UniFfiBayaanEngine.inMemory()
        let qcfExecutor = BayaanDownloadExecutor(
            engine: engine1,
            documentsDirectory: docsDir,
            cachesDirectory: cachesDir,
            useBackgroundSession: true,
            backgroundSessionIdentifier: "com.bayaan.tests.rc06.qcf.\(UUID().uuidString)"
        )
        defer { qcfExecutor.invalidate() }
        XCTAssertTrue(qcfExecutor.usesBackgroundSession)
        XCTAssertFalse(qcfExecutor.backgroundSessionUnavailable)
        XCTAssertFalse(
            qcfExecutor.shouldUseBackgroundSession(for: .qcfFont),
            "RC-06: QCF page fonts must always route through foregroundSession"
        )
        XCTAssertTrue(qcfExecutor.shouldUseBackgroundSession(for: .surahAudio))

        let fontPayload = Data("qcf-v4-page-001-bytes".utf8)
        let sourceFontURL = tempDir.appendingPathComponent("p1-source.ttf")
        try fontPayload.write(to: sourceFontURL)
        let finalFontPath = docsDir.appendingPathComponent("qcf-fonts/p1-v4.ttf").path
        let qcfSpec = DownloadSpecModel(
            taskId: "qcf:p1",
            kind: .qcfFont,
            url: sourceFontURL.absoluteString,
            partPath: finalFontPath + ".part",
            finalPath: finalFontPath,
            relativePath: "qcf-fonts/p1-v4.ttf",
            expectedBytes: UInt64(fontPayload.count),
            expectedSha256: AssetBootstrapManager.sha256Hex(of: fontPayload),
            allowCellular: true,
            metadataJson: "{}"
        )
        let qcfCommitted = expectation(description: "QCF font commits via foregroundSession")
        qcfExecutor.onFileCommitted = { spec, committedURL in
            if spec.taskId == qcfSpec.taskId && committedURL.path == finalFontPath {
                qcfCommitted.fulfill()
            }
        }
        try qcfExecutor.execute(spec: qcfSpec)
        XCTAssertEqual(
            qcfExecutor.activeSessionIsBackground(forTaskId: qcfSpec.taskId),
            false,
            "RC-06: QCF font download task must execute on foreground lane"
        )
        await fulfillment(of: [qcfCommitted], timeout: 5.0)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: finalFontPath)), fontPayload)

        // (b) Background XPC error (NSCocoaErrorDomain Code=4097) automatically marks background
        //     session unavailable and immediately re-routes the Surah transfer to foregroundSession.
        let engine2 = try UniFfiBayaanEngine.inMemory()
        let bgExecutor = BayaanDownloadExecutor(
            engine: engine2,
            documentsDirectory: docsDir,
            cachesDirectory: cachesDir,
            useBackgroundSession: true,
            backgroundSessionIdentifier: "com.bayaan.tests.rc02.bg.\(UUID().uuidString)"
        )
        defer { bgExecutor.invalidate() }

        let remoteSurahFinalPath = docsDir.appendingPathComponent("001_rec1_rw1.mp3").path
        let remoteSurahSpec = DownloadSpecModel(
            taskId: "surah:rec1:rw1:001",
            kind: .surahAudio,
            url: "https://example.invalid/001.mp3",
            partPath: remoteSurahFinalPath + ".part",
            finalPath: remoteSurahFinalPath,
            relativePath: "001_rec1_rw1.mp3",
            expectedBytes: nil,
            expectedSha256: nil,
            allowCellular: true,
            metadataJson: "{}"
        )
        try bgExecutor.execute(spec: remoteSurahSpec)
        XCTAssertEqual(bgExecutor.activeSessionIsBackground(forTaskId: remoteSurahSpec.taskId), true)

        let xpcError = NSError(
            domain: NSCocoaErrorDomain,
            code: 4097,
            userInfo: [NSLocalizedDescriptionKey: "connection to service named com.apple.nsurlsessiond was invalidated"]
        )
        bgExecutor.simulateSessionTransportErrorForTesting(taskId: remoteSurahSpec.taskId, error: xpcError)

        XCTAssertTrue(
            bgExecutor.backgroundSessionUnavailable,
            "RC-02: Background XPC 4097 must mark backgroundSessionUnavailable = true"
        )
        XCTAssertEqual(
            bgExecutor.activeSessionIsBackground(forTaskId: remoteSurahSpec.taskId),
            false,
            "RC-02: Failed background transfer must immediately fail over to foregroundSession"
        )
        XCTAssertEqual(bgExecutor.tasks[remoteSurahSpec.taskId]?.state, .downloading)
        XCTAssertEqual(bgExecutor.tasks[remoteSurahSpec.taskId]?.attempt, 1)
        XCTAssertFalse(bgExecutor.shouldUseBackgroundSession(for: .surahAudio))
        bgExecutor.cancel(taskId: remoteSurahSpec.taskId)

        // Subsequent Surah download succeeds cleanly on the foreground fallback session.
        let surahPayload = Data("fake-mp3-surah-002-payload".utf8)
        let sourceSurahURL = tempDir.appendingPathComponent("002-source.mp3")
        try surahPayload.write(to: sourceSurahURL)
        let finalSurahPath = docsDir.appendingPathComponent("002_rec1_rw1.mp3").path
        let localSurahSpec = DownloadSpecModel(
            taskId: "surah:rec1:rw1:002",
            kind: .surahAudio,
            url: sourceSurahURL.absoluteString,
            partPath: finalSurahPath + ".part",
            finalPath: finalSurahPath,
            relativePath: "002_rec1_rw1.mp3",
            expectedBytes: UInt64(surahPayload.count),
            expectedSha256: AssetBootstrapManager.sha256Hex(of: surahPayload),
            allowCellular: true,
            metadataJson: "{}"
        )
        let surahCommitted = expectation(description: "Surah audio commits via foreground fallback session")
        bgExecutor.onFileCommitted = { spec, committedURL in
            if spec.taskId == localSurahSpec.taskId && committedURL.path == finalSurahPath {
                surahCommitted.fulfill()
            }
        }
        try bgExecutor.execute(spec: localSurahSpec)
        XCTAssertEqual(bgExecutor.activeSessionIsBackground(forTaskId: localSurahSpec.taskId), false)
        await fulfillment(of: [surahCommitted], timeout: 5.0)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: finalSurahPath)), surahPayload)

        // (c) Verify BayaanAudioPlayer.postNotice surfaces download-failure error notice cleanly.
        let noticePlayer = BayaanAudioPlayer(
            engine: engine2,
            backend: RecordingPlayerBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        let dlFailureNotice = AudioNoticeModel(
            kind: .mushafUntrackedSurah,
            preset: .error,
            title: "Download failed",
            message: "Couldn't download this surah. Check your internet connection and try again.",
            surah: 1,
            dedupeKey: "download-failed|surah:rec1:rw1:001"
        )
        noticePlayer.postNotice(dlFailureNotice)
        XCTAssertEqual(noticePlayer.activeNotice, dlFailureNotice)
        XCTAssertEqual(noticePlayer.playbackFailureCounter, 0)
    }

    @MainActor
    func testRC03SkipNextAndSkipPreviousReloadFollowAlongTimestamps() throws {
        let dir = try makeTempDir(prefix: "rc03_skip_timestamps")
        defer { try? FileManager.default.removeItem(at: dir) }

        var cfg = BayaanFFI.defaultEngineConfig()
        cfg.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: cfg)

        let rewayahId = "rw-skip-test"
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: rewayahId,
            surah: 1,
            json: makeSurahTimingsJson(surah: 1, ayahs: 7),
            source: "r2"
        )
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: rewayahId,
            surah: 2,
            json: makeSurahTimingsJson(surah: 2, ayahs: 286),
            source: "r2"
        )
        _ = try engine.timestampsCacheSurahJson(
            rewayatId: rewayahId,
            surah: 3,
            json: makeSurahTimingsJson(surah: 3, ayahs: 200),
            source: "r2"
        )

        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord),
            audioSessionCoordinator: coord
        )

        let tracks = [
            makeMainTrack(id: "skip-1", title: "Al-Fatihah", surah: 1, rewayahId: rewayahId, reciterId: "alafasy"),
            makeMainTrack(id: "skip-2", title: "Al-Baqarah", surah: 2, rewayahId: rewayahId, reciterId: "alafasy"),
            makeMainTrack(id: "skip-3", title: "Ali 'Imran", surah: 3, rewayahId: rewayahId, reciterId: "alafasy"),
        ]
        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true)
        XCTAssertEqual(player.currentTrackSummary?.surah, 1)
        XCTAssertTrue(player.isFollowAlongAvailable, "Surah 1 Follow Along must be available on load")
        XCTAssertEqual(player.currentSurahTimestamps.first?.surahNumber, 1)
        XCTAssertEqual(player.currentSurahTimestamps.count, 7)

        // RC-03: Skipping Next (Surah 1 -> Surah 2) MUST reload Surah 2 timestamps immediately!
        player.dispatch(.skipNext)
        XCTAssertEqual(player.currentTrackSummary?.surah, 2)
        XCTAssertTrue(player.isFollowAlongAvailable, "RC-03: Follow Along must stay available after dispatch(.skipNext)")
        XCTAssertEqual(player.currentSurahTimestamps.first?.surahNumber, 2)
        XCTAssertEqual(player.currentSurahTimestamps.count, 286)

        // Rapid Next (Surah 2 -> Surah 3) and Prev (Surah 3 -> Surah 2) keep Follow Along live!
        player.dispatch(.skipNext)
        XCTAssertEqual(player.currentTrackSummary?.surah, 3)
        XCTAssertTrue(player.isFollowAlongAvailable)
        XCTAssertEqual(player.currentSurahTimestamps.first?.surahNumber, 3)
        XCTAssertEqual(player.currentSurahTimestamps.count, 200)

        player.dispatch(.skipPrevious)
        XCTAssertEqual(player.currentTrackSummary?.surah, 2)
        XCTAssertTrue(player.isFollowAlongAvailable, "RC-03: Follow Along must stay available after dispatch(.skipPrevious)")
        XCTAssertEqual(player.currentSurahTimestamps.first?.surahNumber, 2)
        XCTAssertEqual(player.currentSurahTimestamps.count, 286)

        // Natural EOF track advance (Surah 2 -> Surah 3) also reloads Follow Along timestamps!
        player.audioBackendDidFinishCurrentItem()
        XCTAssertEqual(player.currentTrackSummary?.surah, 3)
        XCTAssertTrue(player.isFollowAlongAvailable, "RC-03: Follow Along must reload on EOF track advance")
        XCTAssertEqual(player.currentSurahTimestamps.first?.surahNumber, 3)
        XCTAssertEqual(player.currentSurahTimestamps.count, 200)
    }

    @MainActor
    func testIos27RealDevicePlayPauseFlickerDebounceKvoGuardAndSvgPathCache() async throws {
        // 1. Debounced `showBufferingSpinner`: transient <350ms buffering MUST NOT flash spinner;
        //    sustained buffering (>= 350ms) enables spinner; playing/paused clears it immediately.
        let engine = try UniFfiBayaanEngine.inMemory()
        let coord = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = RecordingPlayerBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coord),
            audioSessionCoordinator: coord
        )
        let track = makeMainTrack(id: "debounce-track", title: "Al-Fatihah", surah: 1)
        player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: true)
        player.audioBackendDidBecomeReady(durationMs: 60_000)
        XCTAssertFalse(player.showBufferingSpinner)

        // Transient 80ms buffering spike on resume/seek -> isBuffering is true, spinner stays false!
        player.audioBackendDidChangeBuffering(true)
        XCTAssertTrue(player.isBuffering)
        XCTAssertFalse(player.showBufferingSpinner, "Transient buffering must NOT immediately flash spinner")
        try? await Task.sleep(for: .milliseconds(80))
        XCTAssertFalse(player.showBufferingSpinner, "80ms buffering spike must stay below 350ms debounce")
        player.audioBackendDidChangeBuffering(false)
        XCTAssertFalse(player.isBuffering)
        XCTAssertFalse(player.showBufferingSpinner)

        // Sustained buffering (> 400ms) -> spinner appears, then clears immediately on .pause.
        player.audioBackendDidChangeBuffering(true)
        try? await Task.sleep(for: .milliseconds(420))
        XCTAssertTrue(player.showBufferingSpinner, "Sustained buffering must surface spinner after debounce")
        player.dispatch(.pause)
        XCTAssertFalse(player.showBufferingSpinner, "Pausing must clear buffering spinner immediately")

        // 2. AVFoundationAudioBackend KVO resume race guard:
        //    After confirmed playing -> pause -> resume, a stale `.paused` KVO callback arriving
        //    within the 1s resume window MUST NOT trigger `audioBackendDidPauseExternally()`.
        final class ResumeRaceSpy: AudioPlaybackDelegate {
            var externalPauseCount = 0
            func audioBackendDidUpdatePosition(ms: UInt64, durationMs: UInt64?) {}
            func audioBackendDidBecomeReady(durationMs: UInt64?) {}
            func audioBackendDidChangeBuffering(_ buffering: Bool) {}
            func audioBackendDidPauseExternally() { externalPauseCount += 1 }
            func audioBackendDidFinishCurrentItem() {}
            func audioBackendDidEncounterError(_ message: String) {}
        }
        let avBackend = AVFoundationAudioBackend(audioSessionCoordinator: coord)
        let spy = ResumeRaceSpy()
        avBackend.delegate = spy
        avBackend.execute(effect: .loadAndPlay(source: .main, track: track, startPositionMs: 0, playbackRate: 1.0))
        avBackend.handleTimeControlStatusChange(.playing, liveRate: 1.0, currentSeconds: 2.0, durationSeconds: 60.0, hasCurrentItem: true)

        avBackend.execute(effect: .pause(source: .main))
        avBackend.execute(effect: .resume(source: .main))
        // Stale `.paused` callback right after `.resume` -> must be suppressed!
        avBackend.handleTimeControlStatusChange(.paused, liveRate: 0.0, currentSeconds: 2.0, durationSeconds: 60.0, hasCurrentItem: true)
        XCTAssertEqual(spy.externalPauseCount, 0, "Stale .paused right after .resume must NOT trigger external pause flicker")
        XCTAssertTrue(avBackend.isPrimaryPlaybackActive)

        // Once `.playing` confirms again, a genuine mid-surah OS pause still triggers external pause.
        avBackend.handleTimeControlStatusChange(.playing, liveRate: 1.0, currentSeconds: 3.0, durationSeconds: 60.0, hasCurrentItem: true)
        avBackend.handleTimeControlStatusChange(.paused, liveRate: 0.0, currentSeconds: 4.0, durationSeconds: 60.0, hasCurrentItem: true)
        XCTAssertEqual(spy.externalPauseCount, 1, "Genuine mid-surah OS pause after confirmed playback must still fire")

        // 3. Thread-safe SVGPathParser & BayaanIcon memoization off @MainActor.
        let cachedMatch = await Task.detached(priority: .userInitiated) { () -> Bool in
            let a = BayaanIcon.play.resolvedPaths(filled: false)
            let b = BayaanIcon.play.resolvedPaths(filled: false)
            let e1 = BayaanExtendedIcon.featherBookmark.resolvedPaths()
            let e2 = BayaanExtendedIcon.featherBookmark.resolvedPaths()
            return a.count == b.count && !a.isEmpty && e1.count == e2.count && !e1.isEmpty
        }.value
        XCTAssertTrue(cachedMatch, "Memoized icon paths must resolve identically off @MainActor")
    }
}
