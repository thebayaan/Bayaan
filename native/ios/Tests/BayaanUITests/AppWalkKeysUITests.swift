// @ai-generated
import UIKit
import XCTest

/// Walks through the app as the store build is: with the live catalogue, crash reports and analytics
/// switched on. `scripts/walk-ios.sh` starts `scripts/keys_server.py`, which answers in place of the real
/// services and says what arrived.
///
/// Not here: a crash report. The system hands those only to apps on a real device.
@MainActor
final class AppWalkKeysUITests: AppWalkCase {
    private var server = ""
    private let home = ["-BayaanStartTab", "home", "-BayaanLanguage", "en"]

    override func setUp() async throws {
        try await super.setUp()
        server = try XCTUnwrap(
            ProcessInfo.processInfo.environment["BAYAAN_WALK_SERVER"], "scripts/walk-ios.sh starts the server"
        )
        environment = [
            "BAYAAN_API_URL": server,
            "BAYAAN_API_KEY": "walk",
            "BAYAAN_KILLSWITCH_URL": "\(server)/killswitch.json",
            "BAYAAN_CATALOG_VERSION_ENDPOINT": "\(server)/version.json",
            "BAYAAN_POSTHOG_API_KEY": "walk",
            "BAYAAN_POSTHOG_HOST": server,
            "BAYAAN_SENTRY_DSN": server.replacingOccurrences(of: "://", with: "://walk@") + "/1",
        ]
        control(["mode": "ok", "telemetry": "ok", "catalogue": "bundled", "backend": true])
        forget()
    }

    // MARK: - Starts

    /// First by name: the first of these starts is the first after the installation.
    func testA_StartsWhateverTheServerDoes() {
        flow = "starts"
        var starts: [(mode: String, seconds: TimeInterval)] = []
        for (index, mode) in ["error", "slow", "garbage", "down", "ok", "slow", "ok"].enumerated() {
            control(["mode": mode, "telemetry": mode])
            forget()
            let start = Date()
            launch(home)
            see(element("home_hero_section"), "Home while the server is '\(mode)'", timeout: 60)
            // The first start on a new simulator takes long, whatever the server does.
            if index > 0 { starts.append((mode, Date().timeIntervalSince(start))) }
            note(waitUntil(20) { self.count("catalogue") > 0 }, "no request for the catalogue with '\(mode)'")
            shot(mode)
            // The page of a reciter works from what the app has.
            openFirstReciter()
            see(element("reciter_surah_row_1"), "the surahs of a reciter while the server is '\(mode)'", timeout: 30)
        }
        // A busy Mac alone can take 30 s to start the app, so the starts with a sound server give the measure.
        // A start that waits for the slow server takes its 20 s more.
        let usual = starts.filter { $0.mode == "ok" }.map { $0.seconds }.max() ?? 0
        for start in starts {
            note(start.seconds < max(30, usual + 15), "Home took \(Int(start.seconds)) s with '\(start.mode)', \(Int(usual)) s with 'ok'")
        }
        report()
    }

    // MARK: - Catalogue

    func testB_CatalogueChanges() {
        flow = "catalogue"
        // Some twenty starts of the app, and two downloads.
        executionTimeAllowance = 900
        let reciters = control([:])["reciters"] as? [String: [String: String]] ?? [:]
        func name(_ which: String) -> String { reciters[which]?["name"] ?? "?" }
        let oldName = reciters["renamed"]?["before"] ?? "?"
        let playlist = unique("Changed")
        createPlaylist(playlist)

        // Two reciters in everything a user keeps.
        var surah = ""
        for link in [oldName, name("removed")].map(slug) {
            launch(["-BayaanOpenURL", "bayaan://reciter/\(link)"] + english)
            see(element("reciter_detail_screen"), "the page of \(link)", timeout: 45)
            let favorite = element("reciter_favorite_button")
            see(favorite, "Favorite on the page of \(link)")
            let before = favorite.value as? String ?? ""
            favorite.tap()
            require(waitUntil(10) { (favorite.value as? String ?? "") != before }, "\(link) to become a favourite")
            surah = addToPlaylist(playlist, surah: 1)
            choose("Download", forSurah: 1)
            // The next start ends a download that is still running, here as in the React Native app.
            waitForDownload(ofSurah: 1)
        }
        // The one that goes away is in the player.
        surahRow(2).tap()
        seeMiniPlayer("Al-Baqarah")
        openCollection("downloads")
        require(waitUntil(120) { self.anything(containing: "2 surahs downloaded").exists }, "both downloads")
        shot("before")

        control(["catalogue": "changed", "version": "2"])
        // Only the requests of the next start count: every start before it has asked already.
        app.terminate()
        forget()
        launch(home)
        require(waitUntil(30) { self.count("catalogue") >= 2 }, "both pages of the catalogue to be asked for")
        waitForStillScreen()
        checkSearch(["new": true, "renamed": true, "removed": false, "timed": true], reciters, "with the new catalogue")

        // Without the server, the last catalogue counts.
        control(["mode": "down", "telemetry": "down"])
        checkSearch(["new": true, "renamed": true, "removed": false], reciters, "after a restart without the server")

        for (section, what) in [("reciters", "favourites"), ("downloads", "downloads")] {
            openCollection(section)
            waitForStillScreen()
            // A still screen can be one whose rows are not drawn yet.
            note(anything(containing: name("renamed")).waitForExistence(timeout: 20), "\(name("renamed")) is missing in the \(what)")
            note(!anything(containing: oldName).exists, "\(oldName) keeps the old name in the \(what)")
            // The app knows the names of all reciters it was shipped with.
            let row = app.descendants(matching: .any).matching(NSPredicate(
                format: "label CONTAINS %@ AND NOT (label BEGINSWITH 'Al-Baqarah')", name("removed")
            )).firstMatch
            note(row.exists, "\(name("removed")) is missing in the \(what)")
            if section == "downloads" { note(anything(containing: "2 surahs downloaded").exists, "a download is gone") }
            shot(what)
        }
        seeMiniPlayer("Al-Baqarah, \(name("removed"))")

        openPlaylist(playlist)
        // As in React Native, the row waits for the reciter to come back.
        note(anything(containing: name("renamed")).exists, "\(name("renamed")) is missing in the playlist")
        shot("playlist")
        // The download is on the phone, so it plays without the server.
        tap(element("collection_header_play_button"), "Play All of the playlist")
        note(waitUntil(40) { self.miniPlayer.exists && self.miniPlayer.label.hasPrefix(surah) && self.miniPlayerButton.label == "Pause" },
             "the playlist does not play")
        shot("playlist-plays")

        // Someone who is only in the new catalogue can be opened and played.
        openSearch()
        enter(name("new"), into: searchField, "the search field")
        tap(searchRow(name("new")), "\(name("new")) in the results")
        see(element("reciter_detail_screen"), "the page of \(name("new"))", timeout: 30)
        play(surah: 2)
        note(smallPlayer.label.contains(name("new")), "the player shows '\(smallPlayer.label)', not \(name("new"))")
        shot("newcomer-plays")

        // The kill switch brings the bundled catalogue back.
        control(["mode": "ok", "telemetry": "ok", "backend": false])
        forget()
        launch(home)
        require(waitUntil(20) { self.count("killswitch") > 0 }, "the kill switch to be asked")
        waitForStillScreen()
        checkSearch(["new": false, "removed": true], reciters, "with the kill switch on")
        openPlaylist(playlist)
        note(waitUntil(15) { self.anything(containing: name("removed")).exists }, "\(name("removed")) is not back in the playlist")
        shot("playlist-with-the-kill-switch-on")
        note(count("catalogue") == 0, "the catalogue was asked for although the kill switch is on")

        control(["backend": true, "catalogue": "bundled", "version": "3"])
        report()
    }

    /// Whether the search finds each reciter.
    private func checkSearch(_ expected: [String: Bool], _ reciters: [String: [String: String]], _ when: String) {
        for (which, isThere) in expected.sorted(by: { $0.key < $1.key }) {
            let name = reciters[which]?["name"] ?? "?"
            openSearch()
            enter(name, into: searchField, "the search field")
            let row = searchRow(name)
            let found = isThere ? row.waitForExistence(timeout: 15) : row.waitForExistence(timeout: 5)
            note(found == isThere, "\(name) is \(found ? "" : "not ")found \(when)")
            shot("\(which)-\(when.replacingOccurrences(of: " ", with: "-"))")
        }
    }

    private func searchRow(_ name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'search_reciter_row_' AND label CONTAINS %@", name)
        ).firstMatch
    }

    private func slug(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: " ", with: "-")
    }

    // MARK: - Analytics

    func testC_ConsentDecides() {
        flow = "consent"
        // Its five starts alone can take most of the usual six minutes on a loaded runner.
        executionTimeAllowance = 660
        setSharing(true)
        forget()
        openMishary()
        play(surah: 2)
        waitUntil(6) { false }
        leaveApp()
        require(waitUntil(45) { self.eventNames().contains("app_backgrounded") }, "the events after leaving the app; there are \(eventNames())")
        for name in ["app_opened", "playback_started", "app_backgrounded"] {
            note(eventNames().contains(name), "no \(name) among \(eventNames())")
        }
        let started = events().first { $0["event"] as? String == "playback_started" }
        let properties = started?["properties"] as? [String: Any] ?? [:]
        for key in ["surah_id", "reciter_id", "reciter_name", "rewayah_id", "source", "position_ms", "platform"] {
            note(properties[key] != nil, "playback_started has no \(key)")
        }
        note(properties["surah_id"] as? Int == 2, "playback_started names surah \(properties["surah_id"] ?? "nothing")")
        note(properties["platform"] as? String == "mobile", "the platform is \(properties["platform"] ?? "nothing")")
        note(sessionCount() > 0, "no session for Sentry, which counts how many are free of crashes")
        note(Set(events().compactMap { $0["distinct_id"] as? String }).count == 1, "more than one person, or none")
        note(Set(events().compactMap { $0["uuid"] as? String }).count == events().count, "an event was sent twice")

        // Taken back: nothing more, also after a restart, and nothing that waited.
        setSharing(false)
        forget()
        for _ in 0..<2 {
            openMishary()
            play(surah: 3)
            waitUntil(6) { false }
            leaveApp()
            waitUntil(35) { false }
        }
        note(events().isEmpty, "without consent \(eventNames()) arrived")
        note(reports().isEmpty, "without consent something for Sentry arrived")
        shot("refused")
        setSharing(true)
        report()
    }

    /// Events of a time without the server arrive later, once.
    func testD_EventsWaitForTheServer() {
        flow = "offline-events"
        setSharing(true)
        control(["telemetry": "down"])
        forget()
        openMishary()
        play(surah: 4)
        leaveApp()
        require(waitUntil(30) { !self.events().isEmpty }, "an attempt to send")
        // First the app, which could otherwise still send them now and leave the next start nothing to send.
        app.terminate()
        control(["telemetry": "ok"])
        forget()
        launch(home)
        note(waitUntil(60) { self.eventNames().contains("playback_started") }, "the events of the offline session did not arrive")
        note(Set(events().compactMap { $0["uuid"] as? String }).count == events().count, "an event was sent twice after the offline session")
        report()
    }

    private func setSharing(_ isOn: Bool) {
        openSettingsTab()
        let toggle = element("settings_analytics_toggle")
        scrollTo(toggle, "Share anonymous usage data")
        func value() -> Bool { ["1", "ON"].contains(toggle.value as? String ?? "") }
        if value() != isOn { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).pressSwitch() }
        require(waitUntil(10) { value() == isOn }, "Share anonymous usage data to be \(isOn ? "on" : "off")")
        shot(isOn ? "sharing" : "not-sharing")
        waitUntil(2) { false }
    }

    private func leaveApp() {
        XCUIDevice.shared.press(.home)
        require(waitUntil(60) { self.app.state != .runningForeground }, "the app to leave the screen")
    }

    // MARK: - Server

    private func events() -> [[String: Any]] { ask("GET", "/_log")["events"] as? [[String: Any]] ?? [] }
    private func eventNames() -> [String] { events().compactMap { $0["event"] as? String } }
    private func reports() -> [[String: Any]] { ask("GET", "/_log")["errors"] as? [[String: Any]] ?? [] }
    private func sessionCount() -> Int { reports().filter { $0["type"] as? String == "session" }.count }
    private func count(_ kind: String) -> Int { ask("GET", "/_log")[kind] as? Int ?? 0 }
    private func forget() { ask("DELETE", "/_log") }

    @discardableResult
    private func control(_ change: [String: Any]) -> [String: Any] { ask("POST", "/_control", change) }

    private final class Answer: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Data?
        var data: Data? {
            get { lock.withLock { stored } }
            set { lock.withLock { stored = newValue } }
        }
    }

    @discardableResult
    private func ask(_ method: String, _ path: String, _ body: [String: Any]? = nil) -> [String: Any] {
        guard let url = URL(string: server + path) else { return [:] }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = method
        request.httpBody = body.flatMap { try? JSONSerialization.data(withJSONObject: $0) }
        var object: [String: Any]?
        // A loaded runner can take longer than this to answer even itself, and asking again changes nothing.
        for _ in 0..<3 where object == nil {
            let answer = Answer()
            URLSession.shared.dataTask(with: request) { data, _, _ in answer.data = data ?? Data() }.resume()
            waitUntil(12) { answer.data != nil }
            object = answer.data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        }
        require(object != nil, "the server of the walk to answer \(method) \(path)")
        return object ?? [:]
    }
}
