import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import CoreGraphics
import Foundation
import ImageIO
import XCTest

final class WidgetStoreLogicTests: XCTestCase {
    // 9. Widget Logic, Tasbeeh Pending Queue & Adhkar Session Verification against real BayaanWidgets sources
    func testWidgetDayMathAndAppGroupStoreLogic() throws {
        let snapshotFile = iosRootURL.appendingPathComponent("BayaanWidgets/_shared/WidgetSnapshot.swift")
        let modelsFile = iosRootURL.appendingPathComponent("BayaanWidgets/Support/WidgetModels.swift")
        let logicFile = iosRootURL.appendingPathComponent("BayaanWidgets/Support/WidgetLogic.swift")
        let adhkarLogicFile = iosRootURL.appendingPathComponent("BayaanWidgets/Support/AdhkarSessionLogic.swift")
        XCTAssertTrue(FileManager.default.fileExists(atPath: snapshotFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: modelsFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: logicFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: adhkarLogicFile.path))

        let driver = """
        let utc = TimeZone(secondsFromGMT: 0)!
        let jan1 = Date(timeIntervalSince1970: 0)
        let jan2 = Date(timeIntervalSince1970: 86_400)
        assert(WidgetLogic.dayNumber(jan1, timeZone: utc) == 0)
        assert(WidgetLogic.dayNumber(jan2, timeZone: utc) == 1)
        assert(WidgetLogic.localDayKey(jan1, timeZone: utc) == "1970-01-01")
        assert(WidgetLogic.ayahIndex(jan1, count: 0, timeZone: utc) == -1)
        assert(WidgetLogic.ayahIndex(jan2, count: 7, timeZone: utc) == 1)
        let pending1 = WidgetLogic.appendPending([], dhikrId: "91", day: "2026-12-11", reset: false)
        let pending2 = WidgetLogic.appendPending(pending1, dhikrId: "91", day: "2026-12-11", reset: false)
        assert(pending2.count == 1 && pending2[0].count == 2)
        assert(WidgetLogic.tasbeehDisplayCount(entry: nil, pending: pending2, dhikrId: "91", today: "2026-12-11") == 2)
        let session0 = AdhkarSessionLogic.fresh(period: "morning", day: "2026-12-11", repeatCounts: [1, 3])
        let session1 = AdhkarSessionLogic.apply(.count, to: session0, repeatCounts: [1, 3], nowMs: 1000)
        assert(session1.index == 1 && session1.remaining == 3 && !session1.completed)
        print("WIDGET_LOGIC_OK")
        """

        let tempScript = FileManager.default.temporaryDirectory
            .appendingPathComponent("widget_test_driver_\(UUID().uuidString).swift")
        defer { try? FileManager.default.removeItem(at: tempScript) }

        let combined = "import Foundation\n"
            + [snapshotFile, modelsFile, logicFile, adhkarLogicFile].map { url in
                ((try? String(contentsOf: url, encoding: .utf8)) ?? "")
                    .replacingOccurrences(of: "import Foundation", with: "")
            }.joined(separator: "\n")
            + "\n"
            + driver
        try combined.write(to: tempScript, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
        process.arguments = [tempScript.path]
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = outPipe
        try process.run()
        process.waitUntilExit()

        let output = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        XCTAssertEqual(process.terminationStatus, 0, "Widget logic test failed:\n\(output)")
        XCTAssertTrue(output.contains("WIDGET_LOGIC_OK"), output)
    }
}
