// @ai-generated
import UIKit
import XCTest

/// Longer walks through listening on an iPhone: downloads, the queue, repeats, speed, the player's text,
/// sleep timer, ambient sound, adhkar, going on after a restart, and other reciters and rewayat.
/// What is heard cannot be checked here; the flows read the time, the labels and the lists.
@MainActor
final class AppWalkListeningUITests: AppWalkCase {
    // MARK: - Downloads

    func testA_DownloadAndPlay() {
        flow = "la"
        openMishary()
        showShortSurahs()
        choose("Download", forSurah: 112)
        let name = surahName(ofRow: surahRow(112).label)
        var isDownloaded = false
        for _ in 0..<8 where !isDownloaded {
            element("reciter_surah_row_options_112").tap()
            isDownloaded = menuOption("Downloaded").waitForExistence(timeout: 4)
            closeMenu()
            if !isDownloaded { waitUntil(5) { false } }
        }
        require(isDownloaded, "\(name) to be downloaded")
        shot("downloaded")

        openTab("Collection")
        tap(element("collection_category_downloads"), "Downloads in Collection")
        openFirstDownloadedReciter()
        let playAll = app.buttons.matching(
            NSPredicate(format: "identifier IN %@", ["reciter_downloads_play_all", "collection_header_play_button"])
        ).firstMatch
        tap(playAll, "Play All of the downloads")
        require(waitUntil(30) { smallPlayer.exists && smallPlayer.label.hasPrefix(name) }, "\(name) from Downloads")
        openPlayer()
        requirePlaying("from the downloaded file")
        shot("playing")
    }

    func testB_CancelDownload() {
        flow = "lb"
        openMishary()
        let transfer = element(identifierStartsWith: "collection_download_transfer_")
        for round in ["first", "second"] {
            choose("Download", forSurah: 2)
            openTab("Collection")
            let downloads = element("collection_category_downloads")
            if round == "first" { tap(downloads, "Downloads in Collection") }
            guard transfer.waitForExistence(timeout: 15) else {
                // A fast connection can be done before the walk gets here. That is no fault of the app.
                shot("\(round)-already-done")
                require(element("collection_downloads_screen").exists, "the Downloads page")
                return
            }
            if round == "first" {
                // It can also end between the look above and this one. A transfer that is still there must offer Pause.
                if !button(startingWith: "Pause, ").waitForExistence(timeout: 5), !transfer.exists {
                    shot("first-already-done")
                    require(element("collection_downloads_screen").exists, "the Downloads page")
                    return
                }
                tap(button(startingWith: "Pause, "), "Pause of the download")
                note(button(startingWith: "Resume, ").waitForExistence(timeout: 15), "a paused download offers no Resume")
                shot("paused")
            }
            tap(button(startingWith: "Cancel, "), "Cancel of the download")
            gone(transfer, "the cancelled download to leave the list")
            shot("\(round)-cancelled")
            openTab("Home")
            see(element("reciter_detail_screen"), "the reciter's page, still open in Home")
        }
        report()
    }

    private func button(startingWith text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    // MARK: - Queue

    /// On GitHub's runners the first drags that a booted simulator is asked for have mostly lifted the row without
    /// following the finger in time, on this phone as on the iPad (`AppWalkListeningMorePadUITests`). That points to
    /// the simulator without proving it. So drags that should move their row come ahead of the flow, until one has or
    /// three have not, and the flow then starts the app again: the drag that the flow checks is still the first that
    /// its app is given. The lines say what those drags did.
    private func spendTheSimulatorsFirstDrag() {
        openMishary()
        showShortSurahs()
        play(surah: 112)
        openPlayer()
        // The short surah would end meanwhile and move the rows.
        tap(playPause, "Pause")
        tap(element("player_queue_button"), "Queue in the player")
        require(waitUntil(15) { upNext().count > 1 }, "surahs up next, not \(upNext())")
        for attempt in 1...3 {
            let second = upNext()[1]
            dragToTopOfQueue(row: 1)
            let moved = waitUntil(10) { upNext().first == second }
            print("by hand: drag \(attempt) ahead of the flow \(moved ? "moved the row" : "did NOT move the row")")
            waitForStillScreen()
            if moved { break }
        }
    }

    func testC_Queue() {
        flow = "lc"
        // The app is started twice. walk-ios.sh grants no flow more than this.
        executionTimeAllowance = 660
        spendTheSimulatorsFirstDrag()
        openMishary()
        showShortSurahs()
        play(surah: 114)
        openPlayer()
        tap(element("player_queue_button"), "Queue in the player")
        tap(element("queue_clear_up_next"), "Clear Up Next")
        see(element("queue_nothing_next"), "an empty Up Next")
        shot("cleared")
        // Once the list drew the system's white or black behind the head of the queue.
        for appearance in [XCUIDevice.Appearance.light, .dark] {
            XCUIDevice.shared.appearance = appearance
            // A busy Mac takes its time.
            waitUntil(15) { (color(x: 0.01, y: 0.4).reduce(0, +) < 300) == (appearance == .dark) }
            waitForStillScreen()
            shot(appearance == .dark ? "head-dark" : "head-light")
            let paper = color(x: 0.01, y: 0.4).reduce(0, +)
            // The words, and with them the visit to Settings, are only made when the look is wrong.
            note(
                (paper < 300) == (appearance == .dark),
                "the queue is not \(appearance == .dark ? "dark" : "light"): \(paper) of 765; \(looksOnAVisitToSettings())"
            )
            let window = app.windows.firstMatch.frame.height
            let head = color(x: 0.01, y: element("queue_repeat_chip").frame.midY / window)
            let list = color(x: 0.01, y: element("queue_nothing_next").frame.midY / window)
            note(zip(head, list).allSatisfy { abs($0 - $1) <= 4 }, "the head of the queue is \(head), the list \(list)")
        }
        XCUIDevice.shared.appearance = .light
        waitForStillScreen()
        tap(element("player_close_button"), "the button that minimises the player")
        waitForStillScreen()

        var names: [String] = []
        for number in [112, 111, 110] {
            choose("Add to Queue", forSurah: number)
            names.append(surahName(ofRow: surahRow(number).label))
        }
        openPlayer()
        if !element("queue_clear_up_next").exists { tap(element("player_queue_button"), "Queue in the player") }
        require(waitUntil(15) { upNext() == names }, "\(names) up next, not \(upNext())")
        shot("three-added")

        // The controls cover the third row.
        chooseInQueue("Play Next", row: 1)
        let moved = [names[1], names[0], names[2]]
        require(waitUntil(15) { upNext() == moved }, "\(moved) after Play Next, not \(upNext())")

        // By the finger: the second row up to the first.
        let rows = app.buttons.matching(NSPredicate(format: "identifier MATCHES 'queue_row_[0-9]+'"))
        dragToTopOfQueue(row: 1)
        note(waitUntil(10) { upNext() == names }, "dragging the second row to the top gave \(upNext()), not \(names)")
        shot("moved")

        let before = upNext()
        chooseInQueue("Remove", row: 1)
        let rest = [before[0], before[2]]
        require(waitUntil(15) { upNext() == rest }, "\(rest) after Remove, not \(upNext())")

        rows.element(boundBy: 1).tap()
        let current = element("queue_now_playing_row")
        require(waitUntil(30) { current.label.contains(rest[1]) }, "\(rest[1]) to play after a tap on it, not \(current.label)")
        requirePlaying("after the jump")
        shot("jumped")
        report()
    }

    /// Whether iOS itself changed, which `AppWalkUITests.testE2_AutoFollowsTheSystem` asks too: a simulator whose
    /// Settings app kept its look says nothing about Bayaan. The queue is read again after the way back. Each
    /// number is a colour's parts added up, of 765.
    private func looksOnAVisitToSettings() -> String {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.activate()
        let isOpen = settings.wait(for: .runningForeground, timeout: 20)
        waitForStillScreen()
        shot("ios-settings")
        let ofSettings = color(x: 0.01, y: 0.4).reduce(0, +)
        app.activate()
        require(app.wait(for: .runningForeground, timeout: 20), "Bayaan in front again")
        waitForStillScreen()
        let ofQueue = color(x: 0.01, y: 0.4).reduce(0, +)
        return "the Settings app of iOS \(isOpen ? "is \(ofSettings)" : "did not open"), the queue back in front \(ofQueue)"
    }

    // MARK: - Repeat and shuffle

    func testD_RepeatAndShuffle() {
        flow = "ld"
        executionTimeAllowance = 900
        openMishary()
        showShortSurahs()
        play(surah: 112)
        openPlayer()
        let mode = element("player_repeat_button")
        func setMode(_ value: String) {
            for _ in 0..<4 where mode.value as? String != value {
                mode.tap()
                waitUntil(3) { mode.value as? String == value }
            }
            require(mode.value as? String == value, "Repeat to say \(value), not \(mode.value ?? "nothing")")
        }

        // Set at once, while the short surah of the start still plays. Had it ended first, the one that Repeat One
        // then holds would be any of the shuffled ones, and the longest outlast the time a flow may take.
        setMode("One")

        tap(element("player_queue_button"), "Queue in the player")
        let ordered = upNext()
        require(ordered.count > 3, "more surahs up next than \(ordered)")
        tap(element("queue_shuffle_chip"), "Shuffle")
        require(waitUntil(10) { !upNext().isEmpty && upNext() != ordered }, "another order than \(ordered)")
        shot("shuffled")
        tap(element("player_queue_button"), "Queue again, for the text")

        // Shuffle leaves the repeat as it is.
        setMode("One")
        // The short surah of the start may have ended before Repeat One held it.
        let name = element("player_surah_name").label
        scrub(to: 0.9)
        // Shuffle may have brought a long surah.
        let rest = TimeInterval((lengthSeconds() ?? 0) - (elapsedSeconds() ?? 0)) + 30
        require(jumpsBack(within: min(max(rest, 60), 600)), "\(name) to start again with Repeat One")
        note(element("player_surah_name").label == name, "Repeat One went on to \(element("player_surah_name").label)")
        shot("repeat-one")

        setMode("Off")
        setMode("All")
        shot("repeat-all")
        scrub(to: 0.9)
        require(
            waitUntil(min(max(rest, 60), 600)) { element("player_surah_name").label != name },
            "Repeat All to go on to the next surah"
        )
        requirePlaying("after the change of surah")
        setMode("Off")
        report()
    }

    func testE_RepeatVerses() {
        flow = "le"
        openMishary()
        play(surah: 2)
        openPlayer()
        requirePlaying("before the repeat")
        let start = element("repeat_studio_start_button")
        element("player_repeat_button").press(forDuration: 1.2)
        see(start, "the Repeat Settings after a long press")
        tap(element("repeat_mode_range"), "Verse range")
        let loop = element("repeat_range_0")
        scrollTo(loop, "Loop of the range", bottomMargin: 110, from: 0.7, to: 0.5)
        loop.tap()
        shot("settings")
        require(start.isEnabled, "Start to be enabled; the recitation should have verse timings")
        start.tap()
        gone(start, "the Repeat Settings to close")
        require(jumpsBack(within: 75), "the verses to start again")
        requirePlaying("in the repeat")
        require(jumpsBack(within: 75), "the verses to start a second time")
        shot("repeating")

        element("player_repeat_button").press(forDuration: 1.2)
        tap(element("repeat_studio_stop_button"), "Stop of the repeat")
        gone(start, "the Repeat Settings to close after Stop")
        requirePlaying("after the repeat has ended")
    }

    // MARK: - Speed

    func testF_SpeedIsKept() {
        flow = "lf"
        openMishary()
        play(surah: 2)
        openPlayer()
        let speed = element("player_speed_menu")
        tap(speed, "the speed menu")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '1.5'")).firstMatch, "1.5x")
        require(waitUntil(10) { speed.label.contains("1.5x") }, "the speed to be 1.5x, not \(speed.label)")
        requirePlaying("at 1.5x")
        let from = elapsedSeconds() ?? 0
        let began = Date()
        waitUntil(20) { false }
        let ran = Double((elapsedSeconds() ?? 0) - from) / Date().timeIntervalSince(began)
        note(ran > 1.25 && ran < 1.75, "at 1.5x the time ran \(ran) times as fast")
        shot("faster")

        launch(["-BayaanStartTab", "player", "-BayaanLanguage", "en"])
        see(speed, "the player after a restart", timeout: 45)
        require(waitUntil(10) { speed.label.contains("1.5x") }, "1.5x after a restart, not \(speed.label)")
        shot("kept")
        // As the other flows expect it.
        tap(speed, "the speed menu")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '1x' OR label BEGINSWITH '1.0'")).firstMatch, "1x")
        report()
    }

    // MARK: - Text of the player

    func testG_TextFollows() {
        flow = "lg"
        openMishary()
        play(surah: 2)
        openPlayer()
        requirePlaying("with its text")
        let verse = element("player_verse_seek_2_5")
        scrollTo(verse, "verse 2:5 in the player", bottomMargin: 380, from: 0.45, to: 0.25)
        let before = elapsedSeconds() ?? 0
        verse.tap()
        require(waitUntil(20) { (elapsedSeconds() ?? 0) > before + 5 }, "a tap on 2:5 to jump on from \(before) s")
        requirePlaying("after the jump")
        shot("jumped-to-2-5")

        // Following keeps the verse being recited in the upper half, so later verses move up to it.
        let follow = element("player_follow_along_button")
        if !follow.isSelected { follow.tap() }
        let height = app.windows.firstMatch.frame.height
        let later = element("player_verse_row_2_7")
        let follows = waitUntil(120) {
            later.exists && later.frame.midY > height * 0.12 && later.frame.midY < height * 0.55
        }
        require(follows, "the text to follow the recitation to 2:7, at \(elapsedSeconds() ?? -1) s")
        shot("followed-to-2-7")
    }

    // MARK: - Sleep timer and ambient sound

    func testH_SleepTimer() {
        flow = "lh"
        openMishary()
        play(surah: 2)
        openPlayer()
        let menu = element("player_sleep_timer_menu")
        tap(menu, "the sleep timer")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '5 '")).firstMatch, "5 minutes")
        waitUntil(70) { false }
        tap(menu, "the sleep timer again")
        let off = menuOption("Turn Off Timer")
        see(off, "Turn Off Timer while the timer runs")
        let remaining = app.descendants(matching: .any).matching(
            NSPredicate(format: "label IN[c] %@", ["4 minutes remaining", "3 minutes remaining"])
        ).firstMatch
        note(remaining.exists, "after 70 s the menu does not say that 3 or 4 minutes are left")
        shot("running")
        off.tap()
        tap(menu, "the sleep timer a third time")
        note(!off.waitForExistence(timeout: 3), "the timer still runs after Turn Off Timer")
        shot("off")
        closeMenu()
        requirePlaying("after the timer was turned off")
        report()
    }

    func testI_AmbientSound() {
        flow = "li"
        openMishary()
        play(surah: 2)
        openPlayer()
        let ambient = element("player_ambient_button")
        let rain = element("ambient_tile_rain")
        tap(ambient, "Ambient sounds")
        tap(rain, "Rain")
        require(waitUntil(10) { rain.isSelected }, "Rain to be selected")
        see(app.sliders["ambient_master_volume_slider"], "the volume of the sound")
        shot("rain")
        closeInlineSheet(rain)
        require(waitUntil(5) { ambient.isSelected }, "the button to show that a sound is on")
        requirePlaying("with rain")

        // Alone: the recitation pauses, the choice stays, and it plays on with the sound afterwards.
        tap(playPause, "Pause")
        require(waitUntil(15) { playPause.label == "Play" }, "the player to be paused")
        tap(ambient, "Ambient sounds without a recitation")
        let wind = element("ambient_tile_wind")
        tap(wind, "Wind")
        require(waitUntil(10) { wind.isSelected && !rain.isSelected }, "Wind alone to be selected")
        shot("alone")
        closeInlineSheet(rain)
        require(playPause.label == "Play", "the recitation to stay paused")
        tap(playPause, "Play")
        requirePlaying("again")

        tap(ambient, "Ambient sounds to turn them off")
        tap(element("ambient_tile_none"), "None")
        closeInlineSheet(rain)
        require(waitUntil(5) { !ambient.isSelected }, "the button to show that no sound is on")
        shot("none")
    }

    /// The player's sheets close by a tap above them.
    private func closeInlineSheet(_ part: XCUIElement) {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        gone(part, "the sheet of the player to close")
    }

    // MARK: - Adhkar

    func testJ_Adhkar() {
        flow = "lj"
        launch(["-BayaanStartTab", "adhkar", "-BayaanLanguage", "en"])
        tap(element("adhkar_bento_card_morning-adhkar"), "Morning adhkar", timeout: 45)
        tap(element(identifierStartsWith: "dhikr_list_item_"), "the first dhikr")
        see(element("dhikr_reader_pager"), "the dhikr's page")
        shot("reader")

        let badge = element("dhikr_reader_repeat_badge")
        for _ in 0..<12 where !(badge.exists && badge.isHittable) {
            app.swipeLeft()
            waitForStillScreen()
        }
        tap(badge, "a dhikr that is to be said several times")
        let counter = element("tasbeeh_counter_tap_area")
        see(counter, "the counter")
        for _ in 0..<2 { counter.tap() }
        require(waitUntil(10) { counter.label.contains("2 of") }, "a count of 2, not '\(counter.label)'")
        shot("counted")
        tap(element("tasbeeh_counter_reset_button"), "Reset")
        require(waitUntil(10) { counter.label.contains("0 of") }, "a count of 0, not '\(counter.label)'")

        let save = element("dhikr_reader_bookmark_button")
        see(save, "the dhikr's bookmark button")
        let label = save.label
        save.tap()
        note(waitUntil(10) { save.label != label || save.isSelected }, "the bookmark button does not change: \(save.label)")

        let audio = element("dhikr_reader_play_button")
        if audio.waitForExistence(timeout: 5) {
            audio.tap()
            require(waitUntil(45) { audio.label == "Pause audio" }, "the dhikr to be played, not '\(audio.label)'")
            shot("playing")
        } else {
            findings.append("this dhikr has no audio")
        }

        launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"])
        let card = element("home_adhkar_session_card")
        let toggle = element("home_adhkar_session_toggle")
        scrollTo(toggle, "the session's card on Home")
        see(card, "the session's card")
        shot("session-card")
        toggle.tap()
        require(waitUntil(45) { toggle.label.hasPrefix("Pause") }, "the session to go on, not '\(toggle.label)'")
        shot("session-playing")
        toggle.tap()
        report()
    }

    // MARK: - Going on

    func testK_ContinueListening() {
        flow = "lk"
        openMishary()
        let name = play(surah: 18)
        openPlayer()
        scrub(to: 0.3)
        require(waitUntil(30) { (elapsedSeconds() ?? 0) > 60 }, "the player to jump forward, not \(elapsedSeconds() ?? -1) s")
        requirePlaying("after the jump")
        waitUntil(12) { false }
        let left = elapsedSeconds() ?? 0
        shot("left-at")
        XCUIDevice.shared.press(.home)
        waitUntil(3) { false }

        launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"])
        let card = element(identifierStartsWith: "home_recent_card_")
        scrollTo(card, "Continue Listening on Home")
        require(card.label.contains(name), "\(name) in Continue Listening, not \(card.label)")
        shot("card")
        // The picture opens the reciter; the lower part plays.
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88)).tap()
        require(waitUntil(45) { smallPlayerButton.exists && smallPlayerButton.label == "Pause" }, "\(name) to go on")
        openPlayer()
        requirePlaying("after the restart")
        let now = elapsedSeconds() ?? 0
        require(now >= left - 15 && now <= left + 60, "to go on near \(left) s, not at \(now) s")
        shot("went-on")
    }

    func testL_Background() {
        flow = "ll"
        openMishary()
        play(surah: 2)
        openPlayer()
        requirePlaying("before the app leaves the screen")
        let before = elapsedSeconds() ?? 0
        XCUIDevice.shared.press(.home)
        require(waitUntil(20) { app.state != .runningForeground }, "the app to leave the screen")
        waitUntil(20) { false }
        app.activate()
        require(app.wait(for: .runningForeground, timeout: 30), "the app to come back")
        see(playPause, "the player, still open")
        let after = elapsedSeconds() ?? 0
        require(after >= before + 15, "20 s more than \(before) s, not \(after) s")
        requirePlaying("after coming back")
        shot("back")
    }

    // MARK: - Reciters and rewayat

    /// The player names the rewayah of its text, as in the old app: "Hafs" also for al-Kisa'i, whose text
    /// it does not have. So the two recordings are told apart by their length.
    func testM_TwoRewayat() {
        flow = "lm"
        openMishary(rewayah: "Kisa")
        let name = play(surah: 87)
        openPlayer()
        requirePlaying("in al-Kisa'i")
        let kisai = lengthSeconds()
        shot("kisai")
        tap(element("player_close_button"), "the button that minimises the player")
        waitForStillScreen()

        chooseReciterTab("Hafs")
        showShortSurahs()
        let row = surahRow(87)
        scrollTo(row, "\(name) in Hafs")
        row.tap()
        waitUntil(8) { false }
        openPlayer()
        requirePlaying("in Hafs")
        require(element("player_surah_name").label == name, "still \(name), not \(element("player_surah_name").label)")
        let hafs = lengthSeconds()
        shot("hafs")
        require(kisai != nil && hafs != nil && abs(kisai! - hafs!) > 1, "another recording: \(kisai ?? 0) s and \(hafs ?? 0) s")
    }

    // MARK: - Links

    func testN_LinksThatPlay() {
        flow = "ln"
        walkColdLinks()
    }
}
