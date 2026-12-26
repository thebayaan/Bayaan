// @ai-generated
import XCTest

/// A `@State` default that asked the window for its safe area ran inside a SwiftUI update, and UIKit
/// answered by calling back into that update. SwiftUI reported a cycle, and no page opened any more
/// in tabs that were not the first on screen. Views read `BayaanWindowInsets` instead.
final class WindowReadsInViewsTests: XCTestCase {
    /// UIKit code, which runs outside a view update, and the reader of the window itself.
    /// `MushafPageFrameView` goes through `MushafWindowGeometry`.
    private let filesThatMayAsk = [
        "BayaanNativeSheetDetentHost.swift",
        "MushafHostWindow.swift",
        "MushafReaderView+PagedReader.swift",
    ]

    func testOnlyUIKitCodeAsksTheWindowForItsSafeArea() throws {
        let asks = try NSRegularExpression(pattern: #"([wW]indow\??|\))\??\.safeAreaInsets"#)
        try assertNoLine(matches: asks, except: filesThatMayAsk)
    }

    func testNoStoredDefaultReadsAWindowOrScreen() throws {
        let reads = try NSRegularExpression(
            pattern: #"^\s*@State(Object)?\b[^=]*=.*(UIApplication|UIScreen|UIWindow|[a-z]Window[A-Z]\w*\(|\.isTabletWindow)"#
        )
        try assertNoLine(matches: reads, except: [])
    }

    func testThePatternsFindTheOldCode() throws {
        let asks = try NSRegularExpression(pattern: #"([wW]indow\??|\))\??\.safeAreaInsets"#)
        XCTAssertTrue(matches(asks, "        return window?.safeAreaInsets.top ?? 0"))
        XCTAssertTrue(matches(asks, "        return (scene?.windows.first)?.safeAreaInsets.top ?? 0"))
        XCTAssertFalse(matches(asks, "            let bottomSafe = proxy.safeAreaInsets.bottom"))
    }

    private func matches(_ pattern: NSRegularExpression, _ line: String) -> Bool {
        pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    private func assertNoLine(matches pattern: NSRegularExpression, except allowed: [String]) throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/BayaanUI", isDirectory: true)
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var read = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            read += 1
            guard !allowed.contains(file.lastPathComponent) else { continue }
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (index, line) in lines.enumerated() {
                let isComment = line.trimmingCharacters(in: .whitespaces).hasPrefix("//")
                if !isComment, matches(pattern, line) {
                    XCTFail("\(file.lastPathComponent):\(index + 1) asks the window inside a view: \(line)")
                }
            }
        }
        XCTAssertGreaterThan(read, 100, "the sources were not found")
    }
}
