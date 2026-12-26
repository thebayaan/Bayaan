// @ai-generated
import XCTest

/// How much of one processor core the app uses while nobody touches it: a surah plays for hours, and an endless
/// animation or a timer behind another page empties the battery without anything to see.
///
/// `walk-ios.sh` reads the processor time from the Mac. Between its two readings no element is asked for, because
/// every question costs the app time. A simulator draws without a graphics chip and runs the Debug build, so the
/// limits are generous: compare one run with another, not with a phone.
@MainActor
final class AppWalkProcessorUITests: AppWalkReadingCase {
    private func measure(_ name: String, seconds: Int = 15, limit: Double) {
        let isInFront = app.state == .runningForeground
        // What the page does once, such as loading its pictures, is over by then.
        waitUntil(5) { false }
        let slug = name.lowercased().replacingOccurrences(of: "[^a-z]+", with: "-", options: .regularExpression)
        let answer = scriptAnswer("processor-\(seconds)-\(flow)-\(slug)", timeout: 480) ?? ""
        var numbers: [String: Double] = [:]
        for line in answer.split(separator: "\n") {
            let parts = line.split(separator: " ").map(String.init)
            if parts.count == 2 { numbers[parts[0]] = Double(parts[1]) }
        }
        guard let percent = numbers["percent"] else { return note(false, "\(name): not measured, '\(answer.prefix(120))'") }
        let links = Int(numbers["links"] ?? 0)
        print("memory: processor: \(flow), \(name): \(percent) % of a core, \(links) display links")
        if isInFront { shot(slug) }
        note(percent <= limit, "\(name): \(percent) % of a core, more than \(limit)")
        note(links == 0, "\(name): \(links) display links wait for a glass surface that does not come into view")
    }

    /// Opens each page of the app by its link and measures it.
    private func measurePages(limit: Double) {
        // Home moves by itself, as in RN.
        for (name, link, screen, most) in [
            ("Home", "bayaan://home", "home_scroll_view", limit + 20),
            ("Surahs", "bayaan://surahs", "surahs_screen", limit),
            ("Collection", "bayaan://collection", "collection_root_screen", limit),
            ("Settings", "bayaan://settings", "settings_root_view", limit),
            ("Adhkar", "bayaan://adhkar", "adhkar_hub_scroll", limit),
        ] {
            openWhileRunning(link)
            see(element(screen), "the page \(name)", timeout: 30)
            measure(name, limit: most)
        }
    }

    // MARK: - Silent

    func testA_SilentPages() {
        executionTimeAllowance = 660
        flow = "silent"
        launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"])
        see(element("home_scroll_view"), "Home", timeout: 45)
        measurePages(limit: 25)
        openWhileRunning("bayaan://reciter/mishary-alafasi")
        see(element("reciter_detail_screen"), "the page of Mishary Alafasi", timeout: 45)
        measure("Reciter", limit: 25)
        report()
    }

    func testB_SilentReader() {
        executionTimeAllowance = 660
        flow = "silent-reader"
        start(page: 50)
        resetReader()
        measure("Page", limit: 25)
        openSettings()
        choose("settings_view_list")
        closeSettings()
        measure("List", limit: 25)
        resetReader()
        report()
    }

    // MARK: - Playing

    func testC_PlayingPages() {
        executionTimeAllowance = 660
        flow = "playing"
        openMishary()
        play(surah: 2)
        measure("Reciter", limit: 40)
        measurePages(limit: 40)
        note(smallPlayerButton.label == "Pause", "the surah no longer plays: '\(smallPlayerButton.label)'")
        report()
    }

    func testD_PlayingPlayer() {
        executionTimeAllowance = 660
        flow = "playing-player"
        openMishary()
        play(surah: 2)
        openPlayer()
        requirePlaying("in the full player")
        measure("Player", limit: 40)
        tap(element("player_queue_button"), "Queue in the full player")
        see(element("queue_now_playing_row"), "the queue")
        measure("Queue", limit: 40)
        // The closed player stays in the window with its queue open.
        tap(element("player_close_button"), "the button that closes the player")
        // The small player on its glass can say that it cannot be tapped where a finger would reach it.
        require(waitUntil(20) { !playPause.isHittable }, "the full player to close")
        openWhileRunning("bayaan://settings")
        see(element("settings_root_view"), "Settings", timeout: 30)
        measure("Settings after the player", limit: 40)
        openWhileRunning("bayaan://mushaf?page=50")
        see(readerTitle, "the reader", timeout: 45)
        measure("Reader", limit: 40)
        report()
    }

    /// In the background the app may only play. iOS ends an app that computes too much there.
    func testE_PlayingInTheBackground() {
        executionTimeAllowance = 660
        flow = "background"
        openMishary()
        play(surah: 2)
        openPlayer()
        requirePlaying("before the background")
        let start = elapsedSeconds() ?? 0
        let left = Date()
        XCUIDevice.shared.press(.home)
        require(waitUntil(20) { app.state != .runningForeground }, "the app to leave the screen")
        measure("Home screen of the phone", seconds: 30, limit: 15)
        pressLockButton()
        measure("Locked", seconds: 30, limit: 15)
        pressLockButton()
        XCUIDevice.shared.press(.home)
        app.activate()
        require(app.wait(for: .runningForeground, timeout: 30), "the app after the lock screen")
        see(playPause, "the full player again", timeout: 30)
        let away = Int(Date().timeIntervalSince(left))
        let heard = (elapsedSeconds() ?? 0) - start
        note(heard > away * 3 / 4, "only \(heard) s were played in \(away) s away, so the numbers are not those of a playing app")
        report()
    }

    private func pressLockButton() {
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
    }
}
