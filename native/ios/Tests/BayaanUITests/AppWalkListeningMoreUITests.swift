// @ai-generated
import UIKit
import XCTest

/// More walks through listening on an iPhone. Each ends with what a person would see or the player says.
/// `scripts/walk-ios.sh` puts two recordings into the Files app and takes the network away on request.
@MainActor
final class AppWalkListeningMoreUITests: AppWalkCase {
    private static let kisai = "Kisa"

    override func endFlow() {
        super.endFlow()
        if isOffline { _ = askScript("network-on") }
        isOffline = false
    }

    private var isOffline = false

    /// Takes the servers of the recitations away, not the whole network, which GitHub needs on the same Mac.
    private func goOffline() throws {
        isOffline = true
        try XCTSkipUnless(askScript("network-off"), "The servers of the recitations could not be blocked")
    }

    private func pressLockButton() {
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
    }

    private var surahOnShow: String { element("player_surah_name").label }

    private var reciterLine: String { element("player_reciter_switcher_button").label }

    private func closePlayer() {
        tap(element("player_close_button"), "the button that minimises the player")
        waitForStillScreen()
    }

    /// Downloads a surah of the reciter's tab on show and waits until its menu says so.
    private func download(surah number: Int) {
        let options = element("reciter_surah_row_options_\(number)")
        scrollTo(options, "the options of surah \(number)")
        options.tap()
        let start = menuOption("Download")
        if start.waitForExistence(timeout: 4) {
            start.tap()
        } else {
            // Downloaded by an earlier flow.
            closeMenu()
        }
        // It asks again while the menu still offers Download, as after a menu that came too late above.
        waitForDownload(ofSurah: number)
    }

    private func buttons(containing text: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text))
    }

    // MARK: - Downloads

    /// The same surah in two rewayat, played from the files alone. Last by name: should GitHub lose sight of
    /// the Mac without its network, the other flows are done.
    func testZ_TwoRewayatOffline() throws {
        flow = "ma"
        // Two downloads and three starts take most of the usual six minutes on a busy Mac.
        executionTimeAllowance = 600
        openMishary(rewayah: Self.kisai)
        scrollTo(surahRow(97), "surah 97 in al-Kisa'i")
        let name = surahName(ofRow: surahRow(97).label)
        download(surah: 97)
        chooseReciterTab("Hafs")
        showShortSurahs()
        download(surah: 97)
        shot("both-downloaded")

        try goOffline()
        var lengths: [Int] = []
        for tab in [Self.kisai, "Hafs"] {
            openMishary(rewayah: tab)
            showShortSurahs()
            play(surah: 97)
            openPlayer()
            require(surahOnShow == name, "\(name) offline, not \(surahOnShow)")
            requirePlaying("offline in \(tab)")
            lengths.append(try XCTUnwrap(lengthSeconds(), "the length of the recording in \(tab)"))
            shot("offline-\(tab)")
            closePlayer()
        }
        require(abs(lengths[0] - lengths[1]) > 1, "two different recordings, not \(lengths) s")

        // One goes, the other must still play. The page shows Hafs.
        chooseReciterTab(Self.kisai)
        choose("Remove Download", forSurah: 97)
        tap(menuOption("Remove"), "Remove in the question")
        chooseReciterTab("Hafs")
        play(surah: 97)
        openPlayer()
        requirePlaying("offline after the other rewayah was removed")
        shot("other-removed")
    }

    func testB_DownloadAll() {
        flow = "mb"
        openMishary(rewayah: Self.kisai)
        let all = element("reciter_download_all_button")
        tap(all, "Download of the whole rewayah")
        var askedAgain = false
        let isDone = waitUntil(200) {
            if all.label.contains("Downloaded") || (all.value as? String ?? "").contains("Downloaded") { return true }
            // A runner can lose its network: the app says that surahs failed, and is asked once more for them.
            let finished = app.alerts["Download Finished"]
            if !askedAgain, finished.exists {
                askedAgain = true
                print("DOWNLOAD FAILED: the whole rewayah, asking again")
                finished.buttons.firstMatch.tap()
                all.tap()
            }
            return false
        }
        shot("after-download-all")
        require(isDone, "all six surahs to be downloaded; the button says '\(all.label)' '\(all.value ?? "")'")

        openCollection("downloads")
        let count = app.staticTexts.matching(NSPredicate(format: "label MATCHES '.*[0-9]+ surahs?.*'")).firstMatch
        see(count, "the number of downloads")
        // Earlier flows may have added some.
        let number = Int(count.label.prefix { $0.isNumber }) ?? 0
        require(number >= 6, "at least 6 surahs in Downloads, not '\(count.label)'")
        shot("six")
    }

    func testC_ClearCacheKeepsDownloads() {
        flow = "mc"
        openMishary()
        showShortSurahs()
        let name = surahName(ofRow: surahRow(112).label)
        download(surah: 112)
        launch(["-BayaanStartTab", "settings", "-BayaanLanguage", "en"])
        let storage = element("settings_row_storage")
        scrollTo(storage, "Storage in Settings")
        storage.tap()
        let clear = element("storage_clear_cache_button")
        scrollTo(clear, "Clear cache")
        clear.tap()
        // Clear of the question, not the one of the card behind it.
        tap(app.alerts.buttons["Clear"].firstMatch, "Clear in the question")
        // The cache is cleared in the background, and the next start would cut that off. The question is an
        // alert as well, so the message is looked for by its title.
        see(app.alerts["Success"], "the message that the cache was cleared", timeout: 60)
        shot("cleared")

        // Without the servers only the file can play: a download that is gone would be streamed again.
        isOffline = true
        if !askScript("network-off") { print("by hand: the servers of the recitations could not be blocked") }
        openDownloads()
        let row = buttons(containing: name).firstMatch
        scrollTo(row, "\(name), still downloaded")
        row.tap()
        require(waitUntil(30) { smallPlayer.exists && smallPlayer.label.hasPrefix(name) }, "\(name) to play after the cache was cleared")
        openPlayer()
        requirePlaying("after the cache was cleared")
        shot("still-plays")
    }

    // MARK: - Reader

    private var recitedButton: XCUIElement { element("mushaf_toolbar_play_pause") }

    private func recited() -> Int? {
        // One look: the button can go away between two questions.
        guard recitedButton.exists, let value = (try? recitedButton.snapshot())?.value as? String,
              let range = value.range(of: "2:[0-9]+", options: .regularExpression)
        else { return nil }
        return Int(value[range].dropFirst(2))
    }

    /// Waits until a verse is recited and returns it as the look that saw it found it: a second look can come
    /// back empty while the button redraws.
    private func seeRecited(_ what: String, file: StaticString = #filePath, line: UInt = #line) -> Int {
        var verse = 0
        require(waitUntil(60) {
            guard let now = recited(), recitedButton.label == "Pause" else { return false }
            verse = now
            return true
        }, what, file: file, line: line)
        return verse
    }

    private func openPlaybackSettings() {
        openReader(page: 3)
        if !readerTitle.label.hasSuffix("Hafs") { chooseRewayah("hafs") }
        tap(element("mushaf_toolbar_play"), "Play in the reader's toolbar")
        let reciter = element("mushaf_audio_options_reciter")
        see(reciter, "the Playback Settings")
        if !reciter.label.contains("Mishary") {
            tap(reciter, "the reciter row")
            enter("Mishary", into: app.textFields.firstMatch, "the reciter search")
            tap(element("mushaf_reciter_picker_row"), "a reciter named Mishary", timeout: 30)
            require(waitUntil(20) { reciter.exists && reciter.label.contains("Mishary") }, "Mishary as the reciter")
        }
    }

    func testD_ReaderRange() {
        flow = "md"
        openPlaybackSettings()
        tap(buttons(containing: "Ending Verse").firstMatch, "Ending Verse")
        let seven = button("7")
        scrollTo(seven, "verse 7 in the grid", bottomMargin: 150, from: 0.6, to: 0.45)
        seven.tap()
        require(buttons(containing: "Ending Verse").firstMatch.label.contains("2:7"), "the range to end with 2:7")
        let twice = element("mushaf_audio_ab_verse_repeat_2")
        scrollTo(twice, "each verse twice", bottomMargin: 150, from: 0.6, to: 0.4)
        twice.tap()
        // The row below has the same labels.
        let rangeTwice = app.buttons.matching(NSPredicate(format: "label == %@", twice.label)).element(boundBy: 1)
        scrollTo(rangeTwice, "the range twice", bottomMargin: 110, from: 0.6, to: 0.45)
        rangeTwice.tap()
        shot("settings")
        tap(element("mushaf_audio_options_play_page"), "Play of the Playback Settings")

        // The time is not on show, so a verse said twice counts once here.
        var heard: [Int] = []
        let idle = element("mushaf_toolbar_play")
        see(recitedButton, "the reader's player bar", timeout: 60)
        let stopped = waitUntil(260) {
            if let verse = recited(), heard.last != verse { heard.append(verse) }
            return idle.exists
        }
        shot("range-ended")
        require(heard == [6, 7, 6, 7], "2:6 and 2:7, twice each pass, not \(heard)")
        require(stopped, "the recitation to stop at the end of the range")
    }

    func testE_ReaderNextAndPrevious() {
        flow = "me"
        openPlaybackSettings()
        tap(element("mushaf_audio_options_play_page"), "Play of the Playback Settings")
        _ = seeRecited("the first verse to be recited")
        // Paused, or a verse that ends by itself between two taps puts the count out.
        tap(recitedButton, "Pause of the recitation")
        require(waitUntil(15) { recitedButton.label == "Play" && recited() != nil }, "the recitation to be paused")
        let first = recited() ?? 0
        tap(element("mushaf_toolbar_next"), "Next ayah")
        require(waitUntil(15) { recited() == first + 1 }, "2:\(first + 1) after Next ayah, not 2:\(recited() ?? 0)")
        tap(element("mushaf_toolbar_next"), "Next ayah")
        require(waitUntil(15) { recited() == first + 2 }, "2:\(first + 2) after Next ayah again, not 2:\(recited() ?? 0)")
        tap(element("mushaf_toolbar_prev"), "Previous ayah")
        require(waitUntil(15) { recited() == first + 1 }, "2:\(first + 1) after Previous ayah, not 2:\(recited() ?? 0)")
        shot("previous")
        tap(element("mushaf_toolbar_stop"), "Stop in the reader's toolbar")
        see(element("mushaf_toolbar_play"), "the idle toolbar")
    }

    /// Verses in Warsh, recited in Warsh: from the page and from one verse on.
    func testQ_ReaderInWarsh() {
        flow = "mq"
        openReader(page: 3)
        if !readerTitleText.hasSuffix("Warsh") { chooseRewayah("warsh") }
        require(waitUntil(30) { readerTitleText.hasSuffix("Warsh") }, "the header to say Warsh, not '\(readerTitleText)'")
        tap(element("mushaf_toolbar_play"), "Play in the reader's toolbar")
        let reciter = element("mushaf_audio_options_reciter")
        see(reciter, "the Playback Settings")
        if !reciter.label.contains("Hussary") {
            tap(reciter, "the reciter row")
            enter("Hussary", into: app.textFields.firstMatch, "the reciter search")
            tap(element("mushaf_reciter_picker_row"), "Al-Hussary", timeout: 30)
        }
        require(waitUntil(20) { reciter.exists && reciter.label.contains("Hussary") }, "Al-Hussary as the reciter")
        shot("settings")
        tap(element("mushaf_audio_options_play_page"), "Play of the Playback Settings")
        let first = seeRecited("a verse in Warsh to be recited")
        require(waitUntil(90) { recited() == first + 1 }, "2:\(first + 1) after 2:\(first), not 2:\(recited() ?? 0)")
        require(readerTitleText.hasSuffix("Warsh"), "the page to stay in Warsh, not '\(readerTitleText)'")
        shot("recited")
        tap(element("mushaf_toolbar_stop"), "Stop in the reader's toolbar")
        see(element("mushaf_toolbar_play"), "the idle toolbar")

        let verse = longPressVerse(atHeight: 0.6)
        tap(element("verse_action_play"), "Play in the verse sheet")
        // The sheet comes only without a reciter. Waiting out its absence would let a short verse end unread.
        let playPage = element("mushaf_audio_options_play_page")
        _ = waitUntil(8) { playPage.exists || recitedButton.exists }
        if playPage.exists { tap(playPage, "Play of the Playback Settings") }
        let fromVerse = seeRecited("the verse to be recited")
        require("2:\(fromVerse)" == verse, "\(verse) to be recited, not 2:\(fromVerse)")
        shot("from-the-verse")
        tap(element("mushaf_toolbar_stop"), "Stop in the reader's toolbar")
        // As the other flows expect it.
        chooseRewayah("hafs")
        report()
    }

    // MARK: - Repeat in the player

    func testF_RepeatCounts() {
        flow = "mf"
        // The repeat itself takes a minute and a half.
        executionTimeAllowance = 600
        openMishary()
        // Long verses: a verse of Al-Ikhlas can be shorter than one look of a busy Mac, and the whole surah
        // shorter than the way to the Repeat Settings.
        play(surah: 2)
        openPlayer()
        requirePlaying("before the repeat")
        // Paused at the start, so that Start jumps forward to the range and that jump is not counted.
        tap(playPause, "Pause")
        require(waitUntil(15) { playPause.label == "Play" }, "the player to be paused")
        scrub(to: 0)
        _ = waitUntil(10) { (elapsedSeconds() ?? 99) < 3 }
        element("player_repeat_button").press(forDuration: 1.2)
        see(element("repeat_studio_start_button"), "the Repeat Settings after a long press")
        func step(_ identifier: String, until done: () -> Bool) {
            let stepper = element(identifier)
            for _ in 0..<6 where !done() && stepper.isEnabled { stepper.tap() }
        }
        let title = { (text: String) in self.app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists }
        step("repeat_from_minus") { false }
        step("repeat_to_minus") { false }
        step("repeat_to_plus") { title("2:1–3") }
        step("repeat_from_plus") { title("2:2–3") }
        require(title("2:2–3"), "the range 2:2–3 in the title")
        for identifier in ["repeat_verse_2", "repeat_range_2"] {
            let chip = element(identifier)
            scrollTo(chip, identifier, bottomMargin: 110, from: 0.7, to: 0.5)
            chip.tap()
            require(chip.isSelected, "\(identifier) to be selected")
        }
        shot("settings")
        element("repeat_studio_start_button").tap()
        // 2 2 3 3 2 2 3 3: four verses said again and one return to the start of the range.
        var jumps = 0
        while jumps < 7, jumpsBack(within: 60) { jumps += 1 }
        note(jumps == 5, "the time jumped back \(jumps) times, not 5")
        shot("after-the-repeat")
        report()
    }

    // MARK: - Going on by itself

    /// The queue goes on while the phone is locked.
    func testG_AdvancesWhenLocked() {
        flow = "mg"
        openMishary()
        showShortSurahs()
        let first = play(surah: 114)
        openPlayer()
        requirePlaying("before the lock")
        tap(element("player_queue_button"), "Queue in the player")
        let names = upNext()
        require(names.count > 2, "surahs up next, not \(names)")
        pressLockButton()
        waitUntil(75) { false }
        pressLockButton()
        shot("lock-screen")
        noteLockScreen()
        XCUIDevice.shared.press(.home)
        app.activate()
        require(app.wait(for: .runningForeground, timeout: 30), "the app after the lock screen")
        let current = element("queue_now_playing_row")
        see(current, "the row that plays now")
        // As a whole word, because An-Nasr is not An-Nas. These surahs are short and a busy Mac spends minutes
        // around the lock, so any of those that were up next will do.
        require(current.label.range(of: "\(first)\\b", options: .regularExpression) == nil, "another surah than \(first) after 75 s behind the lock screen")
        require(names.contains { current.label.contains($0) }, "one of \(names) in turn, not \(current.label)")
        requirePlaying("after the lock screen")
        shot("went-on")
        report()
    }

    /// The simulator does not always show the card; then only a real phone can tell.
    private func noteLockScreen() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let pause = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Pause", "Play"])).firstMatch
        guard pause.waitForExistence(timeout: 5) else {
            print("by hand: no playback card on the simulator's lock screen, so check it on a real phone")
            return
        }
        let reciter = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Mishary'")).firstMatch
        note(reciter.exists, "the card on the lock screen does not name the reciter")
        if pause.label == "Pause" {
            pause.tap()
            note(waitUntil(10) { pause.label == "Play" }, "Pause on the lock screen does nothing")
            pause.tap()
            note(waitUntil(10) { pause.label == "Pause" }, "Play on the lock screen does nothing")
        }
    }

    func testH_SleepTimerEnds() {
        flow = "mh"
        executionTimeAllowance = 600
        openMishary()
        play(surah: 2)
        openPlayer()
        requirePlaying("before the timer")
        tap(element("player_sleep_timer_menu"), "the sleep timer")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '5 '")).firstMatch, "5 minutes")
        let set = Date()
        require(waitUntil(345) { playPause.label == "Play" }, "the recitation to stop when the timer ends")
        let minutes = Date().timeIntervalSince(set) / 60
        require(minutes > 4.7 && minutes < 5.5, "to stop after 5 minutes, not after \(minutes)")
        let stoppedAt = elapsedSeconds()
        waitUntil(15) { false }
        require(playPause.label == "Play" && elapsedSeconds() == stoppedAt, "the recitation to stay stopped")
        shot("stopped")
    }

    // MARK: - Transport and queue

    func testI_Transport() {
        flow = "mi"
        openMishary()
        showShortSurahs()
        play(surah: 114)
        openPlayer()
        requirePlaying("before the buttons")
        tap(playPause, "Pause")
        require(waitUntil(15) { playPause.label == "Play" }, "the player to be paused")
        // An-Nas is under a minute and a busy Mac pauses it late: back to its start, so that 15 s more is in it.
        scrub(to: 0.02)
        _ = waitUntil(10) { (elapsedSeconds() ?? 99) < 5 }
        let start = elapsedSeconds() ?? 0
        tap(element("player_seek_forward_15"), "Forward 15 seconds")
        require(waitUntil(10) { abs((elapsedSeconds() ?? 0) - start - 15) <= 1 }, "\(start + 15) s, not \(elapsedSeconds() ?? -1) s")
        tap(element("player_seek_back_15"), "Back 15 seconds")
        require(waitUntil(10) { abs((elapsedSeconds() ?? 0) - start) <= 1 }, "\(start) s again, not \(elapsedSeconds() ?? -1) s")

        let first = surahOnShow
        tap(element("player_next_button"), "Next")
        require(waitUntil(30) { surahOnShow != first }, "another surah than \(first) after Next")
        let second = surahOnShow
        if playPause.label == "Play" { playPause.tap() }
        requirePlaying("after Next")
        require(waitUntil(20) { (elapsedSeconds() ?? 0) >= 5 }, "5 s of \(second)")
        // Paused, or a busy Mac finds the restarted surah past 4 s again before its first look.
        tap(playPause, "Pause")
        require(waitUntil(15) { playPause.label == "Play" }, "the player to be paused")
        tap(element("player_prev_button"), "Previous")
        require(waitUntil(10) { (elapsedSeconds() ?? 99) < 4 && surahOnShow == second }, "\(second) from its start after Previous")
        // After 3 s it would start the same surah again, and a busy Mac takes longer between two taps.
        if playPause.label == "Pause" { playPause.tap() }
        require(waitUntil(10) { playPause.label == "Play" }, "the player to be paused at the start")
        if (elapsedSeconds() ?? 0) >= 3 {
            tap(element("player_prev_button"), "Previous, to the start")
            waitUntil(10) { (elapsedSeconds() ?? 99) == 0 }
        }
        tap(element("player_prev_button"), "Previous at the start")
        require(waitUntil(20) { surahOnShow == first }, "\(first) after Previous at the start, not \(surahOnShow)")
        shot("back-at-the-first")
    }

    func testJ_QueueAfterRestart() {
        flow = "mj"
        openMishary()
        showShortSurahs()
        play(surah: 112)
        openPlayer()
        requirePlaying("before the pause")
        tap(playPause, "Pause")
        require(waitUntil(15) { playPause.label == "Play" }, "the player to be paused")
        tap(element("player_queue_button"), "Queue in the player")
        chooseInQueue("Play Next", row: 1)
        waitUntil(2) { false }
        let before = queueRows()
        let names = before.map(\.title)
        require(names.count > 2, "more surahs up next than \(names)")
        let playing = surahOnShow
        let left = elapsedSeconds() ?? 0
        shot("before")
        waitUntil(3) { false }

        launch(["-BayaanStartTab", "player", "-BayaanLanguage", "en"])
        see(playPause, "the player after a restart", timeout: 45)
        require(waitUntil(15) { surahOnShow == playing }, "\(playing) after a restart, not \(surahOnShow)")
        let now = elapsedSeconds() ?? -99
        require(abs(now - left) <= 6, "\(left) s after a restart, not \(now) s")
        tap(element("player_queue_button"), "Queue after a restart")
        require(waitUntil(15) { !upNext().isEmpty }, "surahs up next after a restart")
        // The list need not make as many rows now as before the restart, so every one of those is looked up.
        let after = queueTitles(at: before.map(\.place))
        require(after == names, "\(names) up next after a restart, not \(after)")
        tap(element("player_next_button"), "Next")
        require(waitUntil(30) { element("queue_now_playing_row").label.contains(names[0]) }, "\(names[0]) after Next")
        shot("after")
    }

    func testK_PlayAllAndShuffle() {
        flow = "mk"
        openMishary(rewayah: Self.kisai)
        let order = [12, 14, 25, 87, 97, 99]
        let names = order.map { surahName(ofRow: surahRow($0).label) }
        tap(element("reciter_play_all_button"), "Play All")
        require(waitUntil(45) { smallPlayer.exists && smallPlayer.label.hasPrefix(names[0]) }, "\(names[0]) first with Play All")
        openPlayer()
        tap(element("player_queue_button"), "Queue in the player")
        require(waitUntil(10) { upNext() == Array(names.dropFirst()) }, "\(names.dropFirst()) up next, not \(upNext())")
        shot("play-all")
        closePlayer()

        // Six can also come out in order once in 720 times, so it may try twice.
        var shuffled: [String] = []
        for _ in 0..<2 {
            tap(element("reciter_shuffle_button"), "Shuffle")
            waitUntil(5) { false }
            openPlayer()
            if !element("queue_now_playing_row").exists { tap(element("player_queue_button"), "Queue in the player") }
            shuffled = [names.first { element("queue_now_playing_row").label.contains($0) } ?? "?"] + upNext()
            closePlayer()
            if shuffled != names { break }
        }
        require(Set(shuffled) == Set(names) && shuffled != names, "all six in another order, not \(shuffled)")
        shot("shuffled")
    }

    // MARK: - One source at a time

    func testL_OneSourceAtATime() {
        flow = "ml"
        openMishary()
        let name = play(surah: 2)
        launch(["-BayaanStartMushafPage", "3", "-BayaanLanguage", "en"])
        seeReader(page: 3)
        leaveReader()
        waitForStillScreen()
        smallPlayerButton.tap()
        require(waitUntil(20) { smallPlayerButton.label == "Pause" }, "\(name) to play after Play in the mini player")

        openTab("Home")
        let adhkarCard = element("home_shelf_adhkar_see_more")
        scrollTo(adhkarCard, "Adhkar on Home")
        adhkarCard.tap()
        tap(element("adhkar_bento_card_morning-adhkar"), "Morning adhkar", timeout: 30)
        tap(element("adhkar_play_all_button"), "Play All of the adhkar")
        // Play All opens the first dhikr and turns the pages as it goes.
        let toggle = element("dhikr_reader_play_button")
        require(waitUntil(45) { toggle.exists && toggle.label.hasPrefix("Pause") }, "the adhkar to play")
        require(waitUntil(10) { !smallPlayerButton.exists || smallPlayerButton.label == "Play" }, "\(name) to stop for the adhkar")
        shot("adhkar-took-over")

        openTab("Surahs")
        require(waitUntil(10) { smallPlayerButton.exists }, "the mini player with \(name)")
        require(smallPlayer.label.hasPrefix(name), "the mini player to keep \(name), not \(smallPlayer.label)")
        smallPlayerButton.tap()
        require(waitUntil(45) { smallPlayerButton.label == "Pause" }, "\(name) to play again")
        openTab("Home")
        note(waitUntil(10) { !toggle.exists || toggle.label.hasPrefix("Play") }, "the adhkar still say they play")
        shot("surah-took-over")
        report()
    }

    /// The mini player's own button, after a start and again after the reader was open. Its tap was once lost.
    func testR_PlayInTheMiniPlayer() {
        flow = "mr"
        openMishary()
        play(surah: 2)
        for (screen, arguments) in [
            ("Home", ["-BayaanStartTab", "home", "-BayaanLanguage", "en"]),
            ("the reader", ["-BayaanStartMushafPage", "3", "-BayaanLanguage", "en"]),
            // The lost tap came soon after the reader had closed.
            ("the reader, at once", ["-BayaanStartMushafPage", "3", "-BayaanLanguage", "en"]),
        ] {
            launch(arguments)
            if screen != "Home" {
                seeReader(page: 3)
                leaveReader()
            }
            require(waitUntil(30) { smallPlayerButton.exists }, "the mini player after \(screen)")
            if !screen.hasSuffix("at once") { waitForStillScreen() }
            var taps = 0
            while taps < 4 {
                smallPlayerButton.tap()
                taps += 1
                if waitUntil(8, { smallPlayerButton.label == "Pause" }) { break }
                shot("tap-\(taps)-without-effect")
            }
            note(taps == 1 && smallPlayerButton.label == "Pause", "after \(screen) Play needed \(taps) taps and says \(smallPlayerButton.label)")
            smallPlayerButton.tap()
            note(waitUntil(10) { smallPlayerButton.label == "Play" }, "after \(screen) Pause does nothing")
        }
        shot("end-state")
        report()
    }

    /// On the Search tab the system's search button turns into the field. From right to left, iOS 26 then once
    /// framed the accessory that holds the mini player wrongly, and its artwork and title were cut off.
    func testT_MiniPlayerOnSearchFromRightToLeft() {
        flow = "mt"
        openMishary()
        play(surah: 2)
        for (language, home, search) in [("en", "Home", "Search"), ("ar", "الرئيسية", "بحث")] {
            launch(["-BayaanStartTab", "home", "-BayaanLanguage", language])
            see(element("home_scroll_view"), "Home in \(language)", timeout: 30)
            let usual = checkMiniPlayer("\(language)-home", rightToLeft: language == "ar")

            openTab(search)
            see(element("search_screen"), "the Search tab in \(language)")
            let onSearch = checkMiniPlayer("\(language)-search", rightToLeft: language == "ar")
            note(
                abs(onSearch.width - usual.width) < 60 || onSearch.width > 200,
                "\(language): the mini player is \(Int(onSearch.width)) wide on Search, \(Int(usual.width)) on Home"
            )

            tap(searchField, "the search field in \(language)")
            if app.keyboards.firstMatch.waitForExistence(timeout: 8) { searchField.typeText("1") }
            waitForStillScreen()
            shot("\(language)-typed")
            // Search opens with the keyboard, which covers the mini player. Its Search key puts it away.
            searchField.typeText("\n")
            require(waitUntil(10) { !app.keyboards.firstMatch.exists }, "the keyboard to go in \(language)")
            checkMiniPlayer("\(language)-search-without-keyboard", rightToLeft: language == "ar")
            openTab(home)
            see(element("home_scroll_view"), "Home again in \(language)")
            checkMiniPlayer("\(language)-home-again", rightToLeft: language == "ar")
        }
        report()
    }

    /// Returns the frame of the mini player, after a picture of the whole screen.
    @discardableResult
    private func checkMiniPlayer(_ when: String, rightToLeft: Bool) -> CGRect {
        require(miniPlayer.waitForExistence(timeout: 30), "the mini player, \(when)")
        waitForStillScreen()
        shot(when)
        let screen = app.windows.firstMatch.frame
        let pill = element("bayaan_mini_player_container").frame
        let title = miniPlayer.frame
        let button = miniPlayerButton.frame
        note(screen.contains(pill), "\(when): the mini player \(pill) leaves the screen")
        // The title's button holds the artwork as well.
        for (name, part) in [("artwork and title", title), ("play button", button)] {
            note(pill.insetBy(dx: -1, dy: -1).contains(part), "\(when): the \(name) \(part) leaves the mini player \(pill)")
        }
        note(title.width > 100, "\(when): only \(Int(title.width)) points for the artwork and title")
        note((title.midX > button.midX) == rightToLeft, "\(when): the artwork is on the wrong side of the play button")
        return pill
    }

    // MARK: - Reciter settings, options of the player

    func testM_DefaultReciterIsUsed() {
        flow = "mm"
        launch(["-BayaanStartTab", "settings", "-BayaanLanguage", "en"])
        let setting = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'settings_row_' AND label CONTAINS 'Default Reciter'")
        ).firstMatch
        scrollTo(setting, "Default Reciter in Settings")
        setting.tap()
        enter("Sudaes", into: app.textFields["default_reciter_search_input"], "the reciter search")
        tap(element(identifierStartsWith: "default_reciter_item_"), "Abdulrahman Alsudaes")
        waitForStillScreen()
        shot("chosen")

        // Bayaan's own playlists pick a reciter at random; a surah of the Surahs tab asks this setting.
        func pressSurah() {
            launch(["-BayaanStartTab", "surahs", "-BayaanLanguage", "en"])
            // The page is a list or a grid.
            let row = app.descendants(matching: .any).matching(
                NSPredicate(format: "identifier IN %@", ["surah_row_2", "surah_card_2"])
            ).firstMatch
            see(row, "Al-Baqarah on Surahs", timeout: 30)
            waitForStillScreen()
            row.press(forDuration: 1)
        }
        let sheet = element(identifierStartsWith: "bayaan_sheet_select-reciter")
        pressSurah()
        see(sheet, "the question for a reciter while Ask Every Time is on")
        shot("asks")

        launch(["-BayaanStartTab", "settings", "-BayaanLanguage", "en"])
        let choice = element("settings_row_reciterChoice")
        scrollTo(choice, "Reciter Choice in Settings")
        choice.tap()
        let ask = app.switches["reciter_choice_ask_every_time_toggle"].firstMatch
        see(ask, "Ask Every Time")
        for offset in [0.5, 0.85, 0.5] where ask.value as? String == "1" {
            ask.coordinate(withNormalizedOffset: CGVector(dx: offset, dy: 0.5)).pressSwitch()
            _ = waitUntil(4) { ask.value as? String != "1" }
        }
        tap(element("reciter_choice_option_useDefault"), "Use Default Reciter")
        shot("use-default")
        pressSurah()
        require(waitUntil(45) { smallPlayer.exists && smallPlayerButton.label == "Pause" }, "the surah to play without a question")
        require(smallPlayer.label.contains("udaes"), "the default reciter to play, not \(smallPlayer.label)")
        shot("plays")
    }

    func testN_OptionsOfThePlayer() {
        flow = "mn"
        openMishary(rewayah: Self.kisai)
        let name = play(surah: 87)
        // Away from the reciter's page, so that only Go to Reciter can bring it back.
        openTab("Settings")
        openPlayer()
        requirePlaying("before the options")
        let length = lengthSeconds() ?? 0
        let love = element("player_love_button")
        if love.label != "Add to Loved" { love.tap() }
        tap(element("player_options_button"), "the options of the player")
        tap(element("player_option_love"), "Add to Loved")
        require(waitUntil(10) { love.label != "Add to Loved" }, "the heart to be on")
        if element("player_option_go_to_reciter").exists == false { tap(element("player_options_button"), "the options again") }
        tap(element("player_option_go_to_reciter"), "Go to Reciter")
        see(element("reciter_detail_screen"), "the reciter's page")
        shot("reciter")

        openCollection("loved")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Surah \(name)")).firstMatch, "\(name) in Loved")
        openPlayer()
        requirePlaying("from Loved")
        require(abs((lengthSeconds() ?? 0) - length) <= 1, "the same recording from Loved: \(length) s, not \(lengthSeconds() ?? 0) s")
        shot("from-loved")
    }

    // MARK: - Text of another rewayah

    /// 1:4 of Hafs is "maliki" with a long a, in Warsh with a short one.
    func testO_TextOfWarsh() {
        flow = "mo"
        func lineOfTheKing() -> String {
            // Paused, or a busy Mac finds Al-Fatihah over and the next surah's text on show.
            if playPause.label == "Pause" { tap(playPause, "Pause") }
            // By its letters, because the rewayat write different marks.
            let line = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "م.*ل.*ك.* ي.*و.*م.* .*ل.*د.*ي.*ن.*")).firstMatch
            return line.waitForExistence(timeout: 30) ? line.label : ""
        }
        openMishary()
        play(surah: 1)
        openPlayer()
        let hafs = lineOfTheKing()
        require(hafs.contains("مَٰلِكِ"), "the text of Hafs, not '\(hafs)'")
        shot("hafs")

        launch(["-BayaanOpenURL", "bayaan://reciter/mahmoud-khalil-al-hussary", "-BayaanLanguage", "en"])
        see(element("reciter_detail_screen"), "the page of Al-Hussary", timeout: 45)
        chooseReciterTab("Warsh")
        play(surah: 1)
        openPlayer()
        let named = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Warsh •'")).firstMatch
        require(named.waitForExistence(timeout: 15), "Al-Hussary's Warsh to play")
        let warsh = lineOfTheKing()
        require(!warsh.isEmpty && !warsh.contains("مَٰلِكِ"), "the text of Warsh, not '\(warsh)'")
        shot("warsh")
    }

    // MARK: - Uploads

    func testP_Uploads() {
        // Files can take minutes to index On My iPhone after the simulator has started, see waitForFiles().
        executionTimeAllowance = 660
        flow = "mp"
        waitForFiles()
        importRecording("walk-short")
        let details = button("Edit Details")
        tap(details, "Edit Details after the import")
        tap(button("Surah"), "the type Surah")
        enter("Ikhlas", into: app.textFields["organize_surah_search_field"], "the surah search")
        tap(buttons(containing: "Al-Ikhlas").firstMatch, "Al-Ikhlas")
        let reciters = app.textFields["organize_reciter_search_field"]
        scrollTo(reciters, "the reciter search")
        enter("Mishary", into: reciters, "the reciter search")
        tap(buttons(containing: "Mishary Alafasi").firstMatch, "Mishary Alafasi")
        shot("details")
        tap(element("organize_upload_save_button"), "Save")
        gone(element("organize_upload_save_button"), "the details to close")
        importRecording("walk-long")
        tap(button("Done"), "Done after the import")
        shot("two")

        openCollection("uploads")
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'collection_upload_row_'"))
        require(waitUntil(20) { rows.count == 2 }, "two uploads after a restart, not \(rows.count)")
        let tagged = buttons(containing: "Ikhlas").firstMatch
        tap(tagged, "the recording saved as Al-Ikhlas")
        require(waitUntil(30) { smallPlayer.exists && smallPlayer.label.contains("Ikhlas") }, "Al-Ikhlas from the uploads")
        openPlayer()
        requirePlaying("from the uploaded file")
        note(reciterLine.contains("Mishary"), "the player does not name the reciter of the upload: \(reciterLine)")
        shot("plays")
        closePlayer()

        let more = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'upload_row_options_'"))
        tap(more.element(boundBy: 0), "the options of an upload")
        tap(menuOption("Delete"), "Delete")
        tap(app.alerts.buttons["Delete"].firstMatch, "Delete in the question")
        require(waitUntil(15) { rows.count == 1 }, "one upload left, not \(rows.count)")
        rows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        openPlayer()
        requirePlaying("from the upload that is left")
        shot("one-left")
        report()
    }

    /// The first look into On My iPhone after the simulator has started also starts Apple's storage provider, which
    /// then indexes the folder; on GitHub's runners that took from 40 seconds to more than three minutes. In five
    /// runs, the picker failed to find a file that it listed (FP -1005) only while that was not yet done.
    private func waitForFiles() {
        showInFiles("walk-short")
        if scriptAnswer("files-indexed", timeout: 240) == nil {
            print("PICKER: Files did not say that it has indexed On My iPhone")
        }
    }

    /// Opens Add Recitation and goes to a file of the Files app. The app starts anew first, which also takes away
    /// a picker that stayed.
    @discardableResult
    private func showInFiles(_ name: String) -> XCUIElement {
        openCollection("uploads")
        tap(buttons(containing: "Add Recitation").firstMatch, "Add Recitation")
        // The cell is "walk-short, m4a, 9:53 AM, 63 KB" around the text "walk-short". Neither form matches walk-short-2.
        let file = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, "\(name),")).firstMatch
        if !file.waitForExistence(timeout: 10) {
            let browse = app.buttons["Browse"].firstMatch
            if browse.exists { browse.tap() }
            let phone = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'On My iPhone'")).firstMatch
            if phone.waitForExistence(timeout: 5) { phone.tap() }
        }
        return see(file, "\(name) in Files")
    }

    /// Imports a recording of the Files app through the system's picker. Where the picker hands over nothing, it
    /// stays open after Open and the app hears nothing; a copy under a new name is a new item to the Files app.
    private func importRecording(_ name: String) {
        for attempt in 1...4 {
            let file = attempt == 1 ? name : "\(name)-\(attempt)"
            if attempt > 1 {
                require(askScript("recording-\(file)"), "walk-ios.sh to put \(file) into the Files app")
            }
            if pickInFiles(file) { return }
            print("PICKER: Files handed over nothing for \(file)")
            shot("picker-stayed-\(file)")
        }
        require(false, "the Files app to hand over \(name) or one of its copies")
    }

    /// Chooses a file and opens it; false when the picker is still there after that.
    private func pickInFiles(_ name: String) -> Bool {
        let file = showInFiles(name)
        shot("picker-\(name)")
        tap(file, "\(name) in Files")
        let open = app.buttons["Open"].firstMatch
        // Whether the picker is done shows in the app's question and in the picker's cell of the file, not in Open:
        // a spinner takes its place while the picker works, and it can come back just before the picker leaves.
        // A cell, because the app lists an imported recording under the same name, in a button.
        let imported = app.alerts["File Imported"]
        let cell = app.cells.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, "\(name),")).firstMatch
        func isDone() -> Bool { imported.exists || !cell.exists }
        guard open.waitForExistence(timeout: 5) else { return isDone() }
        // It slides in, and a tap before it stands still is lost.
        waitForStillScreen()
        // Tapped by its place, noted while nothing can take it away yet: asking a button that has left in the
        // meantime for more than whether it exists, or tapping it, is a failure.
        let place = open.frame
        for _ in 0..<4 {
            if open.exists {
                app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.midX, dy: place.midY)).tap()
            }
            _ = imported.waitForExistence(timeout: 8)
            if isDone() { break }
        }
        return isDone()
    }
}
