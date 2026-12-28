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
        // The page keeps the order that an earlier flow chose.
        tap(element("reciter_sort_asc"), "Asc on the reciter's page")
    }

    func chooseReciterTab(_ rewayah: String) {
        let tab = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'reciter_tab_' AND label CONTAINS %@", rewayah)
        ).firstMatch
        see(tab, "the tab \(rewayah) of the reciter")
        let bar = element("reciter_rewayat_tab_bar")
        for _ in 0..<5 where !tab.isHittable {
            bar.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)))
            waitUntil(1) { tab.isHittable }
        }
        // A link's page answers before it is on the screen, and a tap then goes nowhere.
        waitForStillScreen()
        tab.tap()
        if !waitUntil(8, { tab.isSelected }) { tab.tap() }
        require(waitUntil(8) { tab.isSelected }, "the tab \(rewayah) to be selected")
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

    /// Waits until the menu of a surah's row says that it is downloaded.
    func waitForDownload(ofSurah number: Int) {
        var isDownloaded = false
        var askedAgain = 0
        for _ in 0..<16 where !isDownloaded {
            element("reciter_surah_row_options_\(number)").tap()
            isDownloaded = menuOption("Downloaded").waitForExistence(timeout: 4)
            // A runner can lose its network: the app says that the download failed, and the menu offers it again.
            if !isDownloaded, askedAgain < 2, menuOption("Download").exists {
                askedAgain += 1
                print("DOWNLOAD FAILED: surah \(number), asking again")
                menuOption("Download").tap()
            } else {
                closeMenu()
            }
            if !isDownloaded { waitUntil(5) { false } }
        }
        require(isDownloaded, "surah \(number) to be downloaded")
    }

    /// A row of an open menu or options sheet. The reciter's page has buttons of the same names.
    func menuOption(_ label: String) -> XCUIElement {
        app.buttons.matching(
            NSPredicate(format: "label == %@ AND NOT (identifier BEGINSWITH 'reciter_')", label)
        ).firstMatch
    }

    func closeMenu() {
        // Not in the status bar, whose taps never reach the menu.
        let behind = app.otherElements["PopoverDismissRegion"].firstMatch
        for _ in 0..<3 {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.13)).tap()
            if waitUntil(3, { !behind.exists }) { return }
        }
        require(false, "the menu to close")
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
            // One look alone can take a busy Mac ten seconds; the hang this is for lasted thirty.
            note(slowest < 20, "start \(round + 1): the app took \(Int(slowest)) s to answer")
            require(waitUntil(45) { smallPlayerButton.exists && smallPlayerButton.label == "Pause" }, "surah \(surah) to play from the link")
            shot("surah-\(surah)")
        }
        report()
    }

    /// Opens Downloads and, when they are of several reciters, the first of them.
    func openDownloads() {
        openCollection("downloads")
        see(element("collection_downloads_screen"), "Downloads")
        openFirstDownloadedReciter()
    }

    func openFirstDownloadedReciter() {
        let group = element(identifierStartsWith: "collection_downloads_reciter_row_")
        if group.waitForExistence(timeout: 5) { group.tap() }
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
        // A closed player stays in the window with its controls listed, so they say nothing about this tap.
        if !waitUntil(15, { isFullPlayerOnShow }), smallPlayer.isHittable {
            print("TAP LOST: the small player")
            smallPlayer.tap()
        }
        require(waitUntil(30) { isFullPlayerOnShow }, "the full player on the screen")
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

    /// The length of the recording on show, from the time played and the time left ("- 1:33" or "-1:33").
    func lengthSeconds() -> Int? {
        // From one look: the recording plays on between two, and the sum comes out short by that time.
        guard let root = try? app.snapshot() else { return nil }
        var open: [XCUIElementSnapshot] = [root]
        var played: String?
        var left: String?
        while let next = open.popLast() {
            if next.identifier == "player_scrubber" { played = next.value as? String }
            if next.elementType == .staticText, next.label.range(of: "^- ?[0-9:]+$", options: .regularExpression) != nil {
                left = next.label
            }
            open.append(contentsOf: next.children)
        }
        func seconds(_ text: String) -> Int {
            text.filter { $0.isNumber || $0 == ":" }.split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 }
        }
        guard let played, !played.isEmpty, let left else { return nil }
        return seconds(played) + seconds(left)
    }

    /// Whether the full player is on the screen. A player that was closed, or a swipe that opened nothing,
    /// leaves it in the window unseen with its controls still listed, so that `exists` says nothing.
    var isFullPlayerOnShow: Bool {
        // Not `isHittable`, which fails the test when the button is on its way out.
        guard playPause.exists, let button = try? playPause.snapshot() else { return false }
        return !button.frame.isEmpty && app.windows.firstMatch.frame.intersects(button.frame)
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

    /// The colour of one point of the screen, given in parts of its width and height, each part 0 to 255.
    func color(x: CGFloat, y: CGFloat) -> [Int] {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return [] }
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            let width = CGFloat(image.width), height = CGFloat(image.height)
            // The context's origin is at the bottom.
            context?.draw(image, in: CGRect(x: -width * x, y: -height * (1 - y), width: width, height: height))
        }
        return pixel.prefix(3).map(Int.init)
    }

    // MARK: - Queue

    /// The titles of Up Next, from the top.
    func upNext() -> [String] {
        queueRows().map(\.title)
    }

    /// The rows that the queue's list has made, each with its place in the queue.
    func queueRows() -> [(place: Int, title: String)] {
        let rows = app.buttons.matching(
            NSPredicate(format: "identifier MATCHES 'queue_row_[0-9]+'")
        ).allElementsBoundByIndex
        return rows.filter(\.exists).map { row in
            // "112. Al-Ikhlas, Mishary Alafasi · Hafs"
            let title = row.label.components(separatedBy: ", ").first ?? row.label
            return (
                Int(row.identifier.dropFirst("queue_row_".count)) ?? -1,
                title.replacingOccurrences(of: "^[0-9]+\\. ", with: "", options: .regularExpression)
            )
        }
    }

    /// The titles at these places of the queue, "" for one that cannot be found. The list makes only the rows
    /// near the screen, so it is scrolled down for the rest, and back up afterwards.
    func queueTitles(at places: [Int]) -> [String] {
        var titles: [Int: String] = [:]
        var drags = 0
        while true {
            for row in queueRows() { titles[row.place] = row.title }
            if places.allSatisfy({ titles[$0] != nil }) || drags == 6 { break }
            dragQueue(from: 0.5, to: 0.38)
            drags += 1
        }
        for _ in 0..<drags { dragQueue(from: 0.38, to: 0.5) }
        return places.map { titles[$0] ?? "" }
    }

    /// Drags in the middle of the screen, slowly and held at the end, so that the list does not run on.
    func dragQueue(from start: CGFloat, to end: CGFloat) {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: start)).press(
            forDuration: 0.05,
            thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: end)),
            withVelocity: .slow,
            thenHoldForDuration: 0.3
        )
        waitForStillScreen()
    }

    /// Drags a row of Up Next to the top by its handle, as slowly as a finger: at the usual speed it is gone a
    /// tenth of a second after the row has lifted. By the middle of the row it works too, but not every time.
    /// Ends 16 points above the middle of the first row (the handle is 8 high), where the row goes before it.
    func dragToTopOfQueue(row: Int) {
        let handles = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Reorder'"))
        see(handles.element(boundBy: row), "the handle of row \(row + 1) in the queue")
        scrollQueueClearOfControls(handles.element(boundBy: row))
        func point(_ row: Int, _ height: CGFloat) -> XCUICoordinate {
            handles.element(boundBy: row).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: height))
        }
        point(row, 0.5).press(forDuration: 1.2, thenDragTo: point(0, -1.5), withVelocity: .slow, thenHoldForDuration: 0.8)
    }

    func chooseInQueue(_ option: String, row: Int) {
        let more = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'queue_row_more_'")).element(boundBy: row)
        scrollQueueClearOfControls(more)
        tap(more, "the options of row \(row + 1) in the queue")
        tap(menuOption(option), "\(option) in the queue")
    }

    /// On a phone the player's controls lie over the lower rows and would take a tap or a drag meant for them.
    private func scrollQueueClearOfControls(_ part: XCUIElement) {
        let controls = element("player_love_button")
        guard UIDevice.current.userInterfaceIdiom == .phone, controls.exists, part.exists else { return }
        for _ in 0..<4 where part.frame.maxY > controls.frame.minY - 24 {
            dragQueue(from: 0.5, to: 0.38)
        }
    }
}
