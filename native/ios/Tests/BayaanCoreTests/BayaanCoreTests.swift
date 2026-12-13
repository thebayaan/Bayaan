import BayaanCoreModels
import BayaanUI
import XCTest

@MainActor
private final class RecordingAudioBackend: AudioExecutionBackend {
    var recordedEffects: [AudioEffect] = []
    var remoteHandler: (@MainActor (PlayerCommand) -> Void)?
    var simulatedPositionMs: UInt64 = 0

    func execute(effect: AudioEffect) {
        recordedEffects.append(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (PlayerCommand) -> Void) {
        remoteHandler = handler
    }

    func currentPositionMs() -> UInt64 {
        simulatedPositionMs
    }
}

final class BayaanCoreTests: XCTestCase {
    func testCanonicalQuranDimensionsAndVerseKeyParsing() throws {
        XCTAssertEqual(QuranCatalog.surahVerseCounts.count, 114)
        XCTAssertEqual(QuranCatalog.surahVerseCounts.reduce(0, +), 6236)

        let kursi = try VerseKey.parse("2:255")
        XCTAssertEqual(kursi, VerseKey(surah: 2, ayah: 255))
        XCTAssertEqual(kursi.keyString, "2:255")

        XCTAssertThrowsError(try VerseKey.parse("1:8"))
        XCTAssertThrowsError(try VerseKey.parse("115:1"))
        XCTAssertThrowsError(try VerseKey.parse("invalid"))
    }

    func testNavigationCommandParserAndCatalog() throws {
        let engine = PreviewBayaanEngine()
        XCTAssertEqual(engine.surahs().count, 114)
        XCTAssertEqual(engine.supportedRewayat().count, 8)
        XCTAssertEqual(try engine.surah(number: 1).name, "Al-Fatihah")
        XCTAssertEqual(try engine.pageForVerse(script: .madani1421, verseKey: VerseKey(surah: 2, ayah: 255)), 42)
        XCTAssertEqual(try engine.pageForJuz(juz: 30, script: .madani1421), 582)

        XCTAssertEqual(
            engine.parseNavigationCommand(input: "2:255", script: .madani1421),
            .verse(VerseKey(surah: 2, ayah: 255))
        )
        XCTAssertEqual(
            engine.parseNavigationCommand(input: "صفحة ٤٢", script: .madani1421),
            .page(42)
        )
        XCTAssertEqual(
            engine.parseNavigationCommand(input: "juz 30", script: .madani1421),
            .juz(30)
        )
        XCTAssertEqual(
            engine.parseNavigationCommand(input: "Al-Kahf", script: .madani1421),
            .surah(18)
        )
    }

    func testMushafBoundedCacheHitTestingAndMemoryPressure() throws {
        let engine = PreviewBayaanEngine(maxCachedPages: 6)

        // Turn 50 pages and prove cache ceiling never exceeds 6 live pages (RN #482 prevention)
        for page in UInt16(1)...UInt16(50) {
            let layout = try engine.loadPage(script: .madani1421, rewayah: .hafs, pageNumber: page)
            XCTAssertEqual(layout.pageNumber, page)
            XCTAssertLessThanOrEqual(engine.cacheStats().livePages, 6)
        }
        XCTAssertGreaterThan(engine.cacheStats().evictions, 0)

        // Prefetch bounded 3-page window and verify memory pressure retains active page only
        let window = try engine.prefetchPages(script: .madani1421, rewayah: .hafs, currentPage: 10)
        XCTAssertEqual(window, [9, 10, 11])
        let evicted = engine.onMemoryPressure()
        XCTAssertGreaterThanOrEqual(evicted, 1)
        XCTAssertEqual(engine.cacheStats().livePages, 1)

        // Verify RTL hit-testing on Al-Fatihah (page 1, line 2, rightmost word = 1:1 pos 1)
        let hit = try engine.hitTestNormalized(
            script: .madani1421,
            rewayah: .hafs,
            pageNumber: 1,
            normalizedX: 0.92,
            normalizedY: 0.18
        )
        XCTAssertNotNil(hit)
        XCTAssertEqual(hit?.verseKey, VerseKey(surah: 1, ayah: 1))
        XCTAssertEqual(hit?.position, 1)

        // Verify SwiftUI bounded pager window helper stays strictly bounded (all 4 renderers are 604p)
        XCTAssertEqual(MushafReaderView.boundedPageWindow(currentPage: 1, totalPages: 604), [1, 2, 3])
        XCTAssertEqual(MushafReaderView.boundedPageWindow(currentPage: 300, totalPages: 604), [298, 299, 300, 301, 302])
        XCTAssertEqual(MushafReaderView.boundedPageWindow(currentPage: 604, totalPages: 604), [602, 603, 604])
    }

    @MainActor
    func testAudioPlayerArbitrationAndEffectExecution() {
        let engine = PreviewBayaanEngine()
        let backend = RecordingAudioBackend()
        let player = BayaanAudioPlayer(engine: engine, backend: backend)

        XCTAssertFalse(player.isMiniPlayerVisible)

        // 1. Play Main surah -> emits loadAndPlay + updateLockScreen
        let fatiha = try! engine.surah(number: 1)
        player.playSurah(fatiha)
        XCTAssertTrue(player.isMiniPlayerVisible)
        XCTAssertEqual(player.playbackState.activeSource, .main)
        XCTAssertEqual(player.playbackState.status, .playing)
        XCTAssertTrue(backend.recordedEffects.contains { effect in
            if case .updateLockScreen(let meta, _) = effect {
                return meta.source == .main
            }
            return false
        })

        // 2. Paused Mushaf cue MUST NOT steal lock-screen ownership from Main (RN #503 guard)
        let mushafTrack = AudioTrack(
            id: "mushaf-2-1",
            source: .mushaf,
            title: "Al-Baqarah 2:1",
            subtitle: "Mushaf",
            artist: "Alafasy",
            url: "https://cdn.thebayaan.com/audio/002.mp3",
            durationMs: 15_000,
            surah: 2,
            ayah: 1
        )
        player.loadQueue(source: .mushaf, tracks: [mushafTrack], startIndex: 0, autoPlay: false)
        XCTAssertEqual(player.playbackState.activeSource, .main)
        XCTAssertEqual(player.lockScreen?.source, .main)

        // 3. Ambient overlay MUST NOT steal lock-screen ownership
        let rainTrack = AudioTrack(
            id: "ambient-rain",
            source: .ambient,
            title: "Gentle Rain",
            subtitle: "Ambient",
            artist: "Bayaan",
            url: "https://cdn.thebayaan.com/ambient/rain.mp3"
        )
        player.loadQueue(source: .ambient, tracks: [rainTrack], startIndex: 0, autoPlay: true)
        XCTAssertEqual(player.playbackState.activeSource, .main)

        // 4. Adhkar multi-item session enables Next/Previous remote controls (RN #468)
        let adhkarTracks = [
            AudioTrack(id: "d1", source: .adhkar, title: "Dhikr 1", subtitle: "Morning", artist: "Hisnul Muslim", url: "https://cdn.thebayaan.com/d1.mp3"),
            AudioTrack(id: "d2", source: .adhkar, title: "Dhikr 2", subtitle: "Morning", artist: "Hisnul Muslim", url: "https://cdn.thebayaan.com/d2.mp3"),
        ]
        player.loadQueue(source: .adhkar, tracks: adhkarTracks, startIndex: 0, autoPlay: true)
        XCTAssertEqual(player.playbackState.activeSource, .adhkar)
        XCTAssertTrue(player.capabilities.canNext)
        XCTAssertFalse(player.capabilities.canPrevious)

        // Simulate OS lock-screen Next button callback
        backend.remoteHandler?(.skipNext)
        XCTAssertEqual(player.playbackState.queueIndex, 1)
        XCTAssertTrue(player.capabilities.canPrevious)
        XCTAssertFalse(player.capabilities.canNext)
    }

    func testUserBookmarksNotesHighlightsAndLocalization() {
        let engine = PreviewBayaanEngine()
        let key = VerseKey(surah: 2, ayah: 255)

        engine.addBookmark(Bookmark(id: "b1", verseKey: key, pageNumber: 42, label: "Kursi", createdAtMs: 100))
        XCTAssertEqual(engine.listBookmarks().count, 1)

        engine.upsertNote(VerseNote(id: "n1", verseKey: key, body: "Reflection", tags: ["study"], updatedAtMs: 200))
        XCTAssertEqual(engine.getNote(for: key)?.body, "Reflection")

        engine.upsertHighlight(VerseHighlight(id: "h1", verseKey: key, colorHex: "#FFE082", updatedAtMs: 300))
        XCTAssertEqual(engine.highlights(forSurah: 2).count, 1)

        XCTAssertTrue(engine.removeBookmark(verseKey: key))
        XCTAssertTrue(engine.listBookmarks().isEmpty)

        // Localization across all 20 languages
        XCTAssertEqual(engine.supportedLanguages().count, 20)
        XCTAssertTrue(LanguageCode.ar.isRTL)
        XCTAssertTrue(LanguageCode.ur.isRTL)
        XCTAssertTrue(LanguageCode.fa.isRTL)
        XCTAssertFalse(LanguageCode.en.isRTL)

        engine.setLanguage(.ar)
        XCTAssertEqual(engine.currentLanguage(), .ar)
        XCTAssertEqual(engine.translate("nav.surahs"), "السور")
        XCTAssertEqual(engine.formatNumber(255), "٢٥٥")

        // Aligns with Rust bayaan-i18n registry: ur uses Latin digits; fa/bn/hi use localized scripts
        engine.setLanguage(.ur)
        XCTAssertEqual(engine.formatNumber(255), "255")

        engine.setLanguage(.fa)
        XCTAssertEqual(engine.formatNumber(255), "۲۵۵")

        engine.setLanguage(.bn)
        XCTAssertEqual(engine.formatNumber(255), "২৫৫")

        engine.setLanguage(.hi)
        XCTAssertEqual(engine.formatNumber(255), "२५५")
    }

    func testAllFourBayaanThemesResolveCleanly() {
        XCTAssertEqual(BayaanThemeMode.allCases.count, 4)
        for mode in BayaanThemeMode.allCases {
            let palette = BayaanPalette.palette(for: mode)
            XCTAssertNotNil(palette.primaryAccent)
        }
        XCTAssertEqual(BayaanThemeMode.dark.preferredColorScheme, .dark)
        XCTAssertEqual(BayaanThemeMode.sepia.preferredColorScheme, .light)
    }
}
