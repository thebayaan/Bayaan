// @ai-generated
import UIKit
import XCTest

/// What the walks through listening share, on iPhone and iPad.
extension AppWalkCase {
    /// Mishary Alafasi: the CI marks verse timings on his Hafs recitation, and he has a second rewayah.
    func openMishary(rewayah: String = "Hafs") {
        launch(["-BayaanOpenURL", "bayaan://reciter/mishary-alafasi", "-BayaanLanguage", "en"])
        see(element("reciter_detail_screen"), "the page of Mishary Alafasi", timeout: 45)
        chooseReciterTab(rewayah)
    }

    func chooseReciterTab(_ rewayah: String) {
        let tab = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'reciter_tab_' AND label CONTAINS %@", rewayah)
        ).firstMatch
        tap(tab, "the tab \(rewayah) of the reciter")
    }

    func surahRow(_ number: Int) -> XCUIElement { element("reciter_surah_row_\(number)") }

    /// The short surahs come first in descending order.
    func showShortSurahs() {
        tap(element("reciter_sort_desc"), "Desc on the reciter's page")
    }

    /// Plays a surah of the reciter on show and returns its name.
    @discardableResult
    func play(surah number: Int) -> String {
        let row = surahRow(number)
        scrollTo(row, "surah \(number) of the reciter")
        let name = surahName(ofRow: row.label)
        for _ in 0..<2 {
            // The list swallows a tap that comes while it still moves.
            if row.exists, row.isHittable { row.tap() }
            if waitUntil(30, { smallPlayer.exists && smallPlayer.label.hasPrefix(name) && smallPlayerButton.label == "Pause" }) {
                return name
            }
        }
        require(false, "\(name) to play after a tap on its row")
        return name
    }

    /// Chooses from the menu of a surah's row.
    func choose(_ option: String, forSurah number: Int) {
        let options = element("reciter_surah_row_options_\(number)")
        scrollTo(options, "the options of surah \(number)")
        options.tap()
        tap(menuOption(option), "\(option) in the menu of surah \(number)")
    }

    /// A row of an open menu or options sheet. The reciter's page has buttons of the same names.
    func menuOption(_ label: String) -> XCUIElement {
        app.buttons.matching(
            NSPredicate(format: "label == %@ AND NOT (identifier BEGINSWITH 'reciter_')", label)
        ).firstMatch
    }

    func closeMenu() {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04)).tap()
    }

    /// Starts the app three times from a link that plays a surah at once, and times how long it takes to
    /// answer. Once, an iPad gave no answer for 30 s here; `walk-ios.sh` samples the app when it happens.
    func walkColdLinks() {
        for (round, surah) in [18, 36, 67].enumerated() {
            launch(["-BayaanOpenURL", "bayaan://reciter/mishary-alafasi/\(surah)", "-BayaanLanguage", "en"])
            see(element("reciter_detail_screen"), "the reciter's page after the link", timeout: 60)
            var slowest = 0.0
            for _ in 0..<12 {
                let asked = Date()
                _ = smallPlayerButton.exists
                slowest = max(slowest, Date().timeIntervalSince(asked))
                waitUntil(1) { false }
            }
            note(slowest < 8, "start \(round + 1): the app took \(Int(slowest)) s to answer")
            require(waitUntil(45) { smallPlayerButton.exists && smallPlayerButton.label == "Pause" }, "surah \(surah) to play from the link")
            shot("surah-\(surah)")
        }
        report()
    }

    // MARK: - Player

    /// The mini player, or the one in the iPad's sidebar.
    var smallPlayer: XCUIElement {
        app.buttons.matching(NSPredicate(
            format: "identifier IN %@", ["mini_player_expand_button", "tablet_docked_expand_button"]
        )).firstMatch
    }

    var smallPlayerButton: XCUIElement {
        app.buttons.matching(NSPredicate(
            format: "identifier IN %@", ["mini_player_play_pause_button", "tablet_docked_play_pause_button"]
        )).firstMatch
    }

    var playPause: XCUIElement { element("player_play_pause_button") }

    func openPlayer() {
        tap(smallPlayer, "the small player")
        see(playPause, "the full player", timeout: 30)
        require(waitUntil(60) { elapsedSeconds() != nil }, "an elapsed time")
    }

    func requirePlaying(_ when: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let start = elapsedSeconds() else { return require(false, "an elapsed time \(when)", file: file, line: line) }
        let moves = waitUntil(40) { playPause.label == "Pause" && (elapsedSeconds() ?? start) != start }
        require(moves, "the recitation to play \(when); it stays at \(start) s", file: file, line: line)
    }

    /// Seconds from the scrubber's "1:02" or "1:02:03".
    func elapsedSeconds() -> Int? {
        guard let text = element("player_scrubber").value as? String, !text.isEmpty else { return nil }
        let parts = text.split(separator: ":").map { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count >= 2, !parts.contains(nil) else { return nil }
        return parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }

    func scrub(to part: CGFloat) {
        element("player_scrubber").coordinate(withNormalizedOffset: CGVector(dx: part, dy: 0.5)).tap()
    }

    /// Whether the time jumps back within `timeout`, as at the start of a repeat.
    func jumpsBack(within timeout: TimeInterval) -> Bool {
        var last = elapsedSeconds() ?? 0
        return waitUntil(timeout) {
            guard let now = elapsedSeconds() else { return false }
            defer { last = now }
            return now < last
        }
    }

    // MARK: - Queue

    /// The titles of Up Next, from the top.
    func upNext() -> [String] {
        let rows = app.buttons.matching(
            NSPredicate(format: "identifier MATCHES 'queue_row_[0-9]+'")
        ).allElementsBoundByIndex
        return rows.filter(\.exists).map { $0.label.components(separatedBy: ", ").first ?? $0.label }
    }

    func chooseInQueue(_ option: String, row: Int) {
        let more = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'queue_row_more_'")).element(boundBy: row)
        tap(more, "the options of row \(row + 1) in the queue")
        tap(menuOption(option), "\(option) in the queue")
    }
}
