// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import SwiftUI
import XCTest

final class ChromeRegressionTests: XCTestCase {
    private typealias VerseKey = BayaanCoreModels.VerseKey

    private static let nativeRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private func openEngine() throws -> UniFfiBayaanEngine {
        let dataDir = Self.nativeRoot.appendingPathComponent("ios/BayaanApp/Resources/bayaan_data", isDirectory: true)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_chrome_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempDir) }
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)
        return engine
    }

    // MARK: - Share

    @MainActor
    func testSharePageSendsThePageLink() throws {
        let engine = try openEngine()
        func link(_ page: UInt16, dark: Bool) -> String? {
            MushafFloatingHeaderView.pageShareURL(engine: engine, page: page, isDark: dark)?.absoluteString
        }
        XCTAssertEqual(link(42, dark: true), "https://app.thebayaan.com/mushaf/42")
        XCTAssertEqual(link(50, dark: false), "https://app.thebayaan.com/mushaf/50?theme=light")
        XCTAssertNil(MushafFloatingHeaderView.pageShareURL(engine: nil, page: 1, isDark: true))
    }

    // MARK: - Reading themes

    func testThemeModeKeepsTheLightnessOfTheReadingTheme() {
        XCTAssertEqual(ReadingThemeId.sand.mappedThemeMode, .parchment)
        XCTAssertEqual(ReadingThemeId.darkSepia.mappedThemeMode, .dark)
        for theme in ReadingThemeId.allCases {
            let isDarkMode = theme.mappedThemeMode.preferredColorScheme == .dark
            XCTAssertEqual(isDarkMode, theme.isDark, theme.rawValue)
        }
        for mode in BayaanThemeMode.allCases {
            XCTAssertEqual(ReadingThemeId.defaultFor(mode).rawValue, mode.readingThemeID.rawValue)
        }
    }

    // MARK: - Fonts

    func testQuranFontsUseRegisteredNames() throws {
        BayaanAssetResolver.shared.registerAllAssets(
            additionalRoot: Self.nativeRoot.appendingPathComponent("ios/BayaanApp/Resources/bayaan_data")
        )
        let loader = MushafFontLoader.shared
        let quran = try XCTUnwrap(loader.registerBundledFontIfNeeded(filename: "DigitalKhattFont.otf"))
        XCTAssertEqual(BayaanFont.quranArabic(size: 20), .custom(quran, fixedSize: 20))
        let surah = try XCTUnwrap(loader.registerBundledFontIfNeeded(filename: "surah-name-qcf.ttf"))
        XCTAssertEqual(surah, "QCF_FullSurah_HD_COLORv1")
        XCTAssertEqual(BayaanFont.surahCalligraphy(size: 20), .custom(surah, fixedSize: 20))
    }

    // MARK: - Verse label of the player bar

    func testPlayerBarNamesTheVerseOfTheMushafOnScreen() throws {
        let fixtures = Self.nativeRoot.appendingPathComponent("crates/bayaan-audio/tests/fixtures/timings/warsh-14")
        let engine = try openEngine()
        for surah: UInt16 in [1, 2, 96, 99, 101, 106, 107, 112] {
            let file = fixtures.appendingPathComponent(String(format: "%03d.json", surah))
            let json = try String(contentsOf: file, encoding: .utf8)
            _ = try engine.timestampsCacheSurahJson(rewayatId: "14", surah: surah, json: json, source: "r2")
        }
        _ = try engine.timingRememberRewayah(rewayatId: "14", rewayahName: "Warsh A'n Nafi'")
        _ = try engine.timingCompleteSetVote(
            rewayatId: "14",
            reciterRewayahName: "Warsh A'n Nafi'",
            timedOut: false
        )

        let hafsEntries = (1...7).map { ayah in
            #"{"surahNumber":1,"ayahNumber":\#(ayah),"timestampFrom":\#((ayah - 1) * 4_000),"timestampTo":\#(ayah * 4_000)}"#
        }
        let hafsJson = "[\(hafsEntries.joined(separator: ","))]"
        _ = try engine.timestampsCacheSurahJson(rewayatId: "hafs-set", surah: 1, json: hafsJson, source: "r2")
        _ = try engine.timingRememberRewayah(rewayatId: "hafs-set", rewayahName: "Hafs A'n Assem")

        func info(entry: UInt16, mushaf: RewayahId, rewayatId: String = "14", surah: UInt16 = 2) -> String {
            let session = MushafPlaybackSnapshotModel(
                active: true, paused: false, rewayatId: rewayatId, reciterName: "Reciter",
                currentSurah: surah, currentAyah: entry, rate: 1, inBasmalaIntro: false, hasTimestamps: true
            )
            return MushafPlaybackNoticeEvaluator.formatPlaybackInfo(
                surahName: surah == 1 ? "Al-Fatihah" : "Al-Baqarah",
                verseKey: nil,
                currentVerseLabel: MushafPlaybackNoticeEvaluator.verseLabel(
                    session: session,
                    displayed: mushaf,
                    engine: engine
                )
            )
        }
        XCTAssertEqual(info(entry: 4, mushaf: .warsh), "Al-Baqarah 2:4")
        XCTAssertEqual(info(entry: 4, mushaf: .hafs), "Al-Baqarah 2:5")
        XCTAssertEqual(info(entry: 1, mushaf: .hafs), "Al-Baqarah 2:1-2")
        // The basmala has no number in a Warsh mushaf: the surah name stands alone.
        XCTAssertEqual(info(entry: 1, mushaf: .hafs, rewayatId: "hafs-set", surah: 1), "Al-Fatihah 1:1")
        XCTAssertEqual(info(entry: 1, mushaf: .warsh, rewayatId: "hafs-set", surah: 1), "Al-Fatihah")
        XCTAssertEqual(info(entry: 2, mushaf: .warsh, rewayatId: "hafs-set", surah: 1), "Al-Fatihah 1:1")
    }

    // MARK: - Theme for System

    @MainActor
    func testSystemShowsTheSavedThemeAndPairsOnlyForLightAndDark() throws {
        let engine = try openEngine()
        _ = try engine.updateAppSettings(
            AppSettingsPatchModel(readingThemeId: "parchment", darkReadingThemeId: "oled")
        )
        func next(_ mode: BayaanAppearanceSegment, systemIsDark: Bool) -> BayaanReadingThemeID {
            ReadingThemeContentView.theme(for: mode, from: .parchment, systemIsDark: systemIsDark, engine: engine)
        }
        XCTAssertEqual(next(.system, systemIsDark: true), .oled)
        XCTAssertEqual(next(.system, systemIsDark: false), .parchment)
        XCTAssertEqual(next(.dark, systemIsDark: false), .darkSepia)
        XCTAssertEqual(next(.light, systemIsDark: true), .parchment)
    }

    // MARK: - Icons and tablet line

    @MainActor
    func testIconsDoNotMirrorInRightToLeft() {
        XCTAssertEqual(BayaanIconLayerShape(normalizedPath: Path()).layoutDirectionBehavior, .fixed)
        XCTAssertEqual(BayaanStarburstLogoShape().layoutDirectionBehavior, .fixed)
    }

    @MainActor
    func testTabletLineIsTheOneOfTheSidebar() {
        XCTAssertEqual(BayaanLayoutMetrics.tabletMinWidth, BayaanTabletSidebarMetrics.tabletBreakpointPt)
        XCTAssertLessThan(BayaanLayoutMetrics.tabletMinWidth, 744) // iPad mini in portrait
    }

    // MARK: - Speed in the player bar

    @MainActor
    func testPlayerBarShowsTheChosenSpeed() throws {
        let engine = try openEngine()
        func info(_ rate: Float, engine: UniFfiBayaanEngine?) -> String {
            MushafPlaybackNoticeEvaluator.formatPlaybackInfo(
                surahName: "Al-Baqarah",
                verseKey: VerseKey(surah: 2, ayah: 5),
                playbackRate: rate,
                engine: engine,
                language: .en
            )
        }
        let speeds: [(Float, String)] = [(0.5, "0.5x"), (0.75, "0.75x"), (1.25, "1.25x"), (1.75, "1.75x"), (2, "2x")]
        for (rate, text) in speeds {
            XCTAssertEqual(info(rate, engine: nil), "Al-Baqarah 2:5 · \(text)")
            XCTAssertEqual(info(rate, engine: engine), "Al-Baqarah 2:5 · \(text)")
        }
        XCTAssertEqual(info(1, engine: engine), "Al-Baqarah 2:5")
    }

    // MARK: - VoiceOver recitation marks

    private static func mark(
        _ word: UInt16,
        kind: RecitationMarkKind = .wrong,
        status: RecitationWordMarkStatusKind = .mistake,
        takeId: String? = nil
    ) -> RecitationMistakeSelection {
        RecitationMistakeSelection(
            surah: 18, ayah: 3, wordPosition: word, arabicText: "", kind: kind, status: status, takeId: takeId
        )
    }

    @MainActor
    func testMarkAnnouncementSaysWhatAndWhere() throws {
        let engine = try openEngine()
        let surah = try engine.surah(number: 18).name
        XCTAssertEqual(
            RecitationMarkAnnouncer.announcementText(for: Self.mark(2), engine: engine),
            "You may have said a different word here. \(surah) · ayah 3 · word 2"
        )
        XCTAssertEqual(
            RecitationMarkAnnouncer.announcementText(for: Self.mark(2, kind: .added), engine: engine),
            "An extra word may have been heard here. \(surah) · ayah 3 · before word 2"
        )
        let arabic = RecitationMarkAnnouncer.announcementText(for: Self.mark(2), language: .ar)
        XCTAssertTrue(arabic.hasSuffix("الآية ٣ · الكلمة ٢"), arabic)
    }

    @MainActor
    func testEachNewMarkIsAnnouncedOnceAndOnlyDuringATake() {
        let announcer = RecitationMarkAnnouncer()
        func said(_ marks: [RecitationMistakeSelection], active: Bool = true) -> [UInt16] {
            announcer.takeNewMistakes(in: marks, isTakeActive: active).map(\.wordPosition)
        }
        XCTAssertEqual(said([Self.mark(1), Self.mark(2)]), [1, 2])
        XCTAssertEqual(said([Self.mark(1, takeId: "saved"), Self.mark(2, takeId: "saved")]), [])
        // The place is lost and found again.
        XCTAssertEqual(said([]), [])
        XCTAssertEqual(said([Self.mark(1), Self.mark(2), Self.mark(3)]), [3])
        // Corrected, then wrong again.
        XCTAssertEqual(said([Self.mark(1), Self.mark(2, status: .corrected), Self.mark(3)]), [])
        XCTAssertEqual(said([Self.mark(1), Self.mark(2), Self.mark(3)]), [2])
        // After the take.
        XCTAssertEqual(said([Self.mark(1), Self.mark(3)], active: false), [])
        XCTAssertEqual(said([Self.mark(3)], active: false), [])
    }

    // MARK: - Playback range pickers

    @MainActor
    func testRangePickerUsesTheVersesOfTheMushaf() throws {
        let engine = try openEngine()
        let warsh = PlaybackRangeNumbering(rewayah: .warsh, engine: engine)
        XCTAssertFalse(warsh.isHafsFallback)
        XCTAssertEqual(warsh.verseCount(of: 1), 7)
        XCTAssertEqual(warsh.verseCount(of: 2), 285)
        XCTAssertEqual(warsh.verseCount(of: 106), 5)
        let range = try XCTUnwrap(warsh.hafsRange(
            from: VerseKey(surah: 2, ayah: 100),
            to: VerseKey(surah: 2, ayah: 110)
        ))
        XCTAssertEqual(range.start, VerseKey(surah: 2, ayah: 101))
        XCTAssertEqual(range.end, VerseKey(surah: 2, ayah: 111))
        let loop = try XCTUnwrap(MushafPlaybackNoticeEvaluator.repeatRange(
            fromHafs: range.start,
            to: range.end,
            numbering: warsh
        ))
        XCTAssertEqual(loop.start, VerseKey(surah: 2, ayah: 100))
        XCTAssertEqual(loop.end, VerseKey(surah: 2, ayah: 110))

        let hafs = PlaybackRangeNumbering(rewayah: .hafs, engine: engine)
        XCTAssertEqual(hafs.verseCount(of: 2), 286)
        XCTAssertEqual(hafs.verseCount(of: 106), 4)
    }

    private static func unit(_ surah: UInt16, _ ayah: UInt16, hafs: [String]) -> VerseUnitModel {
        VerseUnitModel(
            rewayah: .warsh, surah: surah, ayah: ayah, key: "\(surah):\(ayah)", index: 0,
            firstWordId: 0, lastWordId: 0, hafsKeys: hafs, anchorKey: hafs[0]
        )
    }

    private static let warshFatiha: [VerseUnitModel] =
        (1...5).map { unit(1, $0, hafs: ["1:\($0 + 1)"]) } + [unit(1, 6, hafs: ["1:7"]), unit(1, 7, hafs: ["1:7"])]
    private static let warshBaqarah = [
        unit(2, 1, hafs: ["2:1", "2:2"]), unit(2, 2, hafs: ["2:3"]), unit(2, 3, hafs: ["2:4"]),
    ]

    @MainActor
    func testRangePickerMapsDividedAndJoinedVerses() throws {
        let warsh = PlaybackRangeNumbering(rewayah: .warsh) { $0 == 1 ? Self.warshFatiha : Self.warshBaqarah }
        let basmala = VerseKey(surah: 1, ayah: 1)
        let divided = VerseKey(surah: 1, ayah: 7)
        XCTAssertEqual(warsh.firstVerse(holding: basmala), VerseKey(surah: 1, ayah: 1))
        XCTAssertEqual(warsh.firstVerse(holding: divided), VerseKey(surah: 1, ayah: 6))
        XCTAssertEqual(warsh.lastVerse(holding: divided), VerseKey(surah: 1, ayah: 7))
        XCTAssertEqual(warsh.lastVerse(holding: VerseKey(surah: 2, ayah: 1)), VerseKey(surah: 2, ayah: 1))

        let first = VerseKey(surah: 1, ayah: 1)
        let joined = try XCTUnwrap(warsh.hafsRange(from: first, to: VerseKey(surah: 2, ayah: 1)))
        XCTAssertEqual(joined.start, VerseKey(surah: 1, ayah: 2))
        XCTAssertEqual(joined.end, VerseKey(surah: 2, ayah: 2))
        XCTAssertNil(warsh.hafsRange(from: first, to: VerseKey(surah: 2, ayah: 286)))
    }

    @MainActor
    func testRangePickerSaysWhenItsNumbersAreHafs() throws {
        let unread = PlaybackRangeNumbering(rewayah: .warsh) { _ in [] }
        let verse = VerseKey(surah: 2, ayah: 100)
        XCTAssertTrue(unread.isHafsFallback)
        XCTAssertEqual(unread.verseCount(of: 2), 286)
        XCTAssertEqual(unread.firstVerse(holding: verse), verse)
        XCTAssertEqual(try XCTUnwrap(unread.hafsRange(from: verse, to: verse)).start, verse)

        let hafs = PlaybackRangeNumbering(rewayah: .hafs) { _ in [] }
        XCTAssertFalse(hafs.isHafsFallback)
    }
}
