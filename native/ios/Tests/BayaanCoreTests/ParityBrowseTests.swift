// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class BrowseRecordingBackend: AudioExecutionBackend {
    var loads: [(surah: UInt16?, startPositionMs: UInt64)] = []

    func execute(effect: AudioEffect) {
        if case let .loadAndPlay(_, track, startPositionMs, _) = effect {
            loads.append((track.surah, startPositionMs))
        }
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 { 0 }
}

final class ParityBrowseTests: XCTestCase {
    private static let hafs = "Hafs A'n Assem"
    private static let warsh = "Warsh A'n Nafi'"
    private static let qalon = "Qalon A'n Nafi'"

    private func makeEngine() throws -> UniFfiBayaanEngine {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_parity_browse_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return try UniFfiBayaanEngine(userDbPath: dir.appendingPathComponent("user.db").path)
    }

    private func stream(_ id: String, rawName: String = ParityBrowseTests.hafs, surahs: [UInt16] = []) -> CatalogRewayatStream {
        CatalogRewayatStream(
            id: id,
            reciterId: "rec",
            rawName: rawName,
            slug: id,
            displayName: rawName,
            serverUrl: "https://example.com/\(id)",
            surahList: surahs
        )
    }

    private func reciter(_ id: String, _ rewayat: [CatalogRewayatStream]) -> CatalogReciter {
        CatalogReciter(id: id, name: id, slug: id, rewayat: rewayat)
    }

    private func row(
        _ id: String,
        reciter: String = "rec",
        rewayat: String? = "hafs",
        surah: UInt16? = 67,
        positionMs: UInt64 = 0,
        isUpload: Bool = false
    ) -> ListeningHistoryRecord {
        ListeningHistoryRecord(
            id: id,
            reciterId: reciter,
            rewayatId: rewayat,
            surahNumber: surah,
            positionMs: positionMs,
            isUserUpload: isUpload,
            userRecitationId: isUpload ? id : nil,
            updatedAtMs: 1
        )
    }

    private func track(
        reciter: String = "rec",
        rewayah: String? = "hafs",
        surah: UInt16 = 67,
        source: AudioSourceKind = .main
    ) -> AudioTrack {
        AudioTrack(
            id: "track",
            source: source,
            title: "",
            subtitle: "",
            artist: "",
            url: "https://example.com/067.mp3",
            surah: surah,
            reciterId: reciter,
            rewayahId: rewayah
        )
    }

    // MARK: - Rewayah of a picked reciter

    func testBrowseFilterPicksTheMatchingRewayah() throws {
        let engine = try makeEngine()
        let streams = [
            stream("hafs"),
            stream("qalon", rawName: Self.qalon),
            stream("warsh", rawName: Self.warsh),
        ]
        let wanted = try XCTUnwrap(engine.resolveRewayatTeacherStudent(rawName: Self.warsh))

        func match(teacher: String?, student: String?) -> String? {
            ReciterRewayahPick.matchingRewayatId(in: streams, teacher: teacher, student: student, engine: engine)
        }
        XCTAssertEqual(match(teacher: wanted.teacher, student: wanted.student), "warsh")
        XCTAssertEqual(match(teacher: wanted.teacher, student: nil), "qalon")
        XCTAssertEqual(match(teacher: wanted.teacher, student: "Nobody"), "qalon")
        XCTAssertNil(match(teacher: "Nobody", student: nil))
        XCTAssertNil(match(teacher: nil, student: nil))
    }

    func testBrowseForSurahPicksOnlyStreamsThatHaveTheSurah() {
        let streams = [stream("a", surahs: [1]), stream("b", surahs: [1, 67]), stream("c")]
        func pick(_ filtered: String?, _ preferred: String?) -> String? {
            ReciterRewayahPick.stream(forSurah: 67, in: streams, filteredId: filtered, preferredId: preferred)?.id
        }
        XCTAssertEqual(pick(nil, nil), "b")
        XCTAssertEqual(pick(nil, "c"), "c")
        XCTAssertEqual(pick("b", "c"), "b")
        XCTAssertEqual(pick("a", "uploads"), "b")
        XCTAssertNil(ReciterRewayahPick.stream(
            forSurah: 67,
            in: [stream("a", surahs: [1])],
            filteredId: nil,
            preferredId: "a"
        ))
    }

    // MARK: - iPad Continue Listening hero

    func testListeningHeroSkipsRowsItCannotPlay() {
        let catalogue = ["rec": reciter("rec", [stream("hafs")])]
        func newest(_ rows: [ListeningHistoryRecord]) -> String? {
            SurahsListeningHero.newestResumable(in: rows, reciter: { catalogue[$0] })?.record.id
        }
        XCTAssertEqual(
            newest([
                row("upload", isUpload: true),
                row("no-surah", surah: nil),
                row("bad-surah", surah: 115),
                row("no-reciter", reciter: ""),
                row("reciter-gone", reciter: "gone"),
                row("rewayah-gone", rewayat: "gone"),
                row("good"),
                row("older"),
            ]),
            "good"
        )
        XCTAssertEqual(newest([row("no-rewayah", rewayat: nil)]), "no-rewayah")
        XCTAssertNil(newest([row("upload", isUpload: true)]))
    }

    func testListeningHeroKnowsWhichTrackIsItsOwn() {
        let record = row("r")
        XCTAssertTrue(SurahsListeningHero.isCurrent(record, track: track()))
        XCTAssertTrue(SurahsListeningHero.isCurrent(row("r", rewayat: nil), track: track()))
        XCTAssertFalse(SurahsListeningHero.isCurrent(record, track: nil))
        XCTAssertFalse(SurahsListeningHero.isCurrent(record, track: track(surah: 68)))
        XCTAssertFalse(SurahsListeningHero.isCurrent(record, track: track(reciter: "other")))
        XCTAssertFalse(SurahsListeningHero.isCurrent(record, track: track(rewayah: "warsh")))
        XCTAssertFalse(SurahsListeningHero.isCurrent(record, track: track(source: .mushaf)))
    }

    func testListeningHeroProgressStaysInRange() {
        XCTAssertEqual(SurahsListeningHero.progressFraction(positionMs: 5, durationMs: 0), 0)
        XCTAssertEqual(SurahsListeningHero.progressFraction(positionMs: 25, durationMs: 100), 0.25)
        XCTAssertEqual(SurahsListeningHero.progressFraction(positionMs: 200, durationMs: 100), 1)
    }

    @MainActor
    func testListeningHeroSaysSoWhenTheReciterIsGone() throws {
        let engine = try makeEngine()
        let backend = BrowseRecordingBackend()
        let suiteName = "com.bayaan.tests.parity_browse.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)),
            sessionPersistenceKey: "test.parity_browse.session"
        )
        SurahsListeningHero.resume(
            row("r", reciter: "not-in-catalogue", positionMs: 90_000),
            engine: engine,
            player: player,
            language: .en
        )
        XCTAssertEqual(player.activeNotice?.preset, .error)
        XCTAssertTrue(backend.loads.isEmpty)
        XCTAssertNil(player.currentTrackSummary)
    }

    @MainActor
    func testListeningHeroRestartsAFinishedRecitation() throws {
        let engine = try makeEngine()
        _ = try engine.loadRecitersJson("""
        [{"id": "rec-1", "name": "Reciter", "slug": "reciter", "rewayat": [
          {"id": "rw-1", "name": "Hafs", "style": "Murattal", "server": "https://example.invalid/1", "surah_list": [18, 67]}
        ]}]
        """)
        let backend = BrowseRecordingBackend()
        let suiteName = "com.bayaan.tests.parity_browse.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            sessionPersistenceDefaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)),
            sessionPersistenceKey: "test.parity_browse.session"
        )
        let catalogue = try engine.listRecitersSortedByName(arabic: false)
        let subject = try XCTUnwrap(catalogue.first { $0.rewayat.first?.surahList.contains(67) == true })

        // A card imported from the old app at 100% holds its duration as the position.
        let finished = ListeningHistoryRecord(
            id: "finished",
            reciterId: subject.id,
            rewayatId: subject.rewayat.first?.id,
            surahNumber: 67,
            positionMs: 100_000,
            durationMs: 100_000,
            updatedAtMs: 1
        )
        SurahsListeningHero.resume(finished, engine: engine, player: player, language: .en)
        XCTAssertEqual(backend.loads.last?.surah, 67)
        XCTAssertEqual(backend.loads.last?.startPositionMs, 0)
    }

    func testPortraitOfAnotherReciterIsNotShown() {
        let image = BayaanPlatformImage()
        let portrait = LoadedReciterPortrait(key: "Al-Husary", image: image)
        XCTAssertTrue(portrait.image(for: "Al-Husary") === image)
        XCTAssertNil(portrait.image(for: "Al-Minshawi"))
        XCTAssertNil(LoadedReciterPortrait(key: "Al-Husary", image: nil).image(for: "Al-Husary"))
    }

    func testFilterStyleChipsFollowTheAppLanguage() throws {
        let engine = try makeEngine()
        let styles: [RecitationStyleKind] = [.mojawwad, .muallim, .murattal]
        engine.setLanguage(.en)
        XCTAssertEqual(
            styles.map { M5Formatting.localizedRecitationStyle($0, engine: engine, language: .en) },
            ["Mojawwad", "Molim", "Murattal"]
        )
        engine.setLanguage(.ar)
        XCTAssertEqual(
            styles.map { M5Formatting.localizedRecitationStyle($0, engine: engine, language: .ar) },
            ["مجوّد", "معلّم", "مرتل"]
        )
    }

    func testBrowseTitleNamesTheRewayahItWasOpenedFor() throws {
        let engine = try makeEngine()
        func title(_ initialTitle: String = "Browse All", rewayatName: String?, _ language: LanguageCode) -> String {
            BrowseRecitersText.title(
                initialTitle: initialTitle,
                rewayatName: rewayatName,
                engine: engine,
                language: language
            )
        }
        engine.setLanguage(.en)
        XCTAssertEqual(title(rewayatName: nil, .en), "Browse All")
        XCTAssertEqual(title(rewayatName: Self.qalon, .en), "Qalun")
        XCTAssertEqual(title("Teachers", rewayatName: Self.qalon, .en), "Teachers")
        engine.setLanguage(.ar)
        XCTAssertEqual(title(rewayatName: nil, .ar), "تصفّح الكل")
        XCTAssertEqual(title(rewayatName: Self.qalon, .ar), "قالون")
    }

    func testFilteredCountUsesTheAppTexts() throws {
        let engine = try makeEngine()
        engine.setLanguage(.en)
        XCTAssertEqual(
            BrowseRecitersText.recitersFound(12, engine: engine, language: .en),
            "12 reciters found with current filters"
        )
        engine.setLanguage(.ar)
        XCTAssertEqual(
            BrowseRecitersText.recitersFound(12, engine: engine, language: .ar),
            "\(engine.formatNumber(12)) قارئًا مطابقًا للفلاتر الحالية"
        )
        XCTAssertEqual(
            BrowseRecitersText.recitersFound(2, engine: engine, language: .ar),
            "قارئان مطابقان للفلاتر الحالية"
        )
    }

    func testBrowseChipsWrapOnlyInWideTabletWindows() {
        let portrait = BrowseRecitersLayout(isTablet: true, windowWidth: 899)
        XCTAssertFalse(portrait.wrapsChips)
        XCTAssertEqual(portrait.tabletMargin, 24)
        let landscape = BrowseRecitersLayout(isTablet: true, windowWidth: 900)
        XCTAssertTrue(landscape.wrapsChips)
        XCTAssertEqual(landscape.tabletMargin, 32)
        XCTAssertFalse(BrowseRecitersLayout(isTablet: false, windowWidth: 932).wrapsChips)
    }

    func testSurahRowIsSpokenAsOneButton() throws {
        let engine = try makeEngine()
        let surah = SurahMeta(
            id: 1,
            name: "Al-Fatihah",
            nameArabic: "الفاتحة",
            translatedNameEnglish: "The Opener",
            revelationPlace: .makkah,
            versesCount: 7,
            startPage: 1,
            endPage: 1,
            juzStart: 1
        )
        engine.setLanguage(.en)
        XCTAssertEqual(
            SurahRowAccessibility.label(for: surah, isPlaying: false, engine: engine, language: .en),
            "Surah Al-Fatihah, The Opener, 7 verses"
        )
        XCTAssertEqual(
            SurahRowAccessibility.label(for: surah, isPlaying: true, engine: engine, language: .en),
            "Surah Al-Fatihah, The Opener, 7 verses, currently playing"
        )
        XCTAssertEqual(
            SurahRowAccessibility.hint(for: .read, engine: engine, language: .en),
            "Opens the surah in the reader"
        )
        XCTAssertEqual(SurahRowAccessibility.longPressName(for: .read, engine: engine, language: .en), "Play")
        XCTAssertEqual(SurahRowAccessibility.hint(for: .play, engine: engine, language: .en), "Plays the surah")
        XCTAssertEqual(
            SurahRowAccessibility.longPressName(for: .play, engine: engine, language: .en),
            "Open in mushaf"
        )

        engine.setLanguage(.ar)
        let arabic = SurahRowAccessibility.label(for: surah, isPlaying: true, engine: engine, language: .ar)
        XCTAssertTrue(arabic.hasPrefix("سورة الفاتحة، "), arabic)
        XCTAssertTrue(arabic.hasSuffix("آيات، قيد التشغيل"), arabic)
    }

    @MainActor
    func testSurahCardGridKeepsTwoColumnsInNarrowIPadWindows() {
        XCTAssertEqual(SurahsListView.cardColumnCount(paneWidth: 0, isTablet: true), 2)
        XCTAssertEqual(SurahsListView.cardColumnCount(paneWidth: 287, isTablet: true), 2)
        XCTAssertEqual(SurahsListView.cardColumnCount(paneWidth: 500, isTablet: true), 2)
        XCTAssertGreaterThanOrEqual(SurahsListView.cardColumnCount(paneWidth: 1000, isTablet: true), 4)
        XCTAssertEqual(SurahsListView.cardColumnCount(paneWidth: 1000, isTablet: false), 2)
    }

    func testReadingHeroUsesTheAppWords() throws {
        let engine = try makeEngine()
        func texts(_ language: LanguageCode) -> [String] {
            engine.setLanguage(language)
            return [
                SurahsHeroText.continueReading(engine: engine, language: language),
                SurahsHeroText.surahOfTheDay(engine: engine, language: language),
                SurahsHeroText.verses(engine: engine, language: language),
                SurahsHeroText.number(engine: engine, language: language),
            ]
        }
        XCTAssertEqual(texts(.en), ["CONTINUE READING", "SURAH OF THE DAY", "VERSES", "NUMBER"])
        XCTAssertEqual(texts(.ar), ["متابعة القراءة", "سورة اليوم", "آيات", "الرقم"])
    }

    func testSurahBrowseChoiceIsSharedAndAnnounced() throws {
        let engine = try makeEngine()
        XCTAssertNil(SurahBrowsePreferences.viewMode(engine: engine))
        XCTAssertNil(SurahBrowsePreferences.sortOption(engine: engine))

        let viewModeAnnounced = expectation(forNotification: SurahBrowsePreferences.didChange, object: nil)
        SurahBrowsePreferences.save(SurahBrowseViewMode.list, engine: engine)
        wait(for: [viewModeAnnounced], timeout: 1)

        let sortAnnounced = expectation(forNotification: SurahBrowsePreferences.didChange, object: nil)
        SurahBrowsePreferences.save(SurahBrowseSortOption.desc, engine: engine)
        wait(for: [sortAnnounced], timeout: 1)

        XCTAssertEqual(SurahBrowsePreferences.viewMode(engine: engine), .list)
        XCTAssertEqual(SurahBrowsePreferences.sortOption(engine: engine), .desc)
    }

    func testSurahRowOptionsButtonIsNamedAsInRn() throws {
        let engine = try makeEngine()
        engine.setLanguage(.en)
        XCTAssertEqual(SurahRowAccessibility.optionsLabel(engine: engine, language: .en), "More options")
        XCTAssertEqual(
            SurahRowAccessibility.optionsHint(engine: engine, language: .en),
            "Opens menu with additional actions for this Surah"
        )
        engine.setLanguage(.ar)
        XCTAssertEqual(SurahRowAccessibility.optionsLabel(engine: engine, language: .ar), "خيارات إضافية")
    }

    @MainActor
    func testExploreGridNeverHasFewerThanThreeColumns() {
        for width: CGFloat in [0, 375, 500, 656] {
            XCTAssertEqual(ExploreBentoView.tabletColumnCount(paneWidth: width), 3, "\(width)")
        }
        XCTAssertEqual(ExploreBentoView.tabletColumnCount(paneWidth: 944), 4)
    }

    func testSystemPlaylistTextsMatchRn() throws {
        let engine = try makeEngine()
        engine.setLanguage(.en)
        XCTAssertEqual(SystemPlaylistText.curatedBadge(engine: engine, language: .en), "Bayaan Curated")
        XCTAssertEqual(
            SystemPlaylistText.withReciter("Mishary Alafasi", engine: engine, language: .en),
            "with Mishary Alafasi"
        )
        // The engine still speaks English, so these come from the fallbacks.
        XCTAssertEqual(SystemPlaylistText.curatedBadge(engine: engine, language: .ar), "مختارات Bayaan")
        XCTAssertEqual(SystemPlaylistText.withReciter("مشاري", engine: engine, language: .ar), "بصوت مشاري")

        engine.setLanguage(.ar)
        XCTAssertEqual(SystemPlaylistText.curatedBadge(engine: engine, language: .ar), "مختارات Bayaan")
        XCTAssertEqual(SystemPlaylistText.withReciter("مشاري", engine: engine, language: .ar), "بصوت مشاري")
    }

    // MARK: - Links

    func testALinkNeverSwapsTheRewayahItNames() throws {
        let engine = try makeEngine()
        let rewayat = [stream("full"), stream("few", rawName: Self.warsh, surahs: [12, 14])]
        func tab(_ rewayah: String?, surah: UInt16, selected: Int = 1) -> Int? {
            ReciterDetailView.linkedTabIndex(
                selectedTab: selected,
                sortedRewayat: rewayat,
                initialRewayatId: rewayah,
                surahId: surah,
                engine: engine
            )
        }
        XCTAssertEqual(tab("few", surah: 12), 2)
        XCTAssertNil(tab("few", surah: 18), "It has no surah 18, and another recitation is not what the link names")
        XCTAssertEqual(tab(nil, surah: 18, selected: 2), 1)
        XCTAssertEqual(tab(nil, surah: 12, selected: 2), 2)
        XCTAssertEqual(tab("unknown", surah: 18), 1)
        XCTAssertEqual(tab(nil, surah: 12, selected: 0), 1, "Never My Uploads")
    }

    // MARK: - Mini player

    func testAMissedTapGoesToTheButtonUnderIt() {
        XCTAssertFalse(MiniPlayerView.isOnPlayButton(fromLeading: 20, width: 332))
        XCTAssertFalse(MiniPlayerView.isOnPlayButton(fromLeading: 270, width: 332))
        XCTAssertTrue(MiniPlayerView.isOnPlayButton(fromLeading: 300, width: 332))
        XCTAssertTrue(MiniPlayerView.isOnPlayButton(fromLeading: 330, width: 332))
    }
}
