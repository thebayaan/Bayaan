// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import CoreGraphics
import XCTest

/// List mode draws the Arabic at the size of the Arabic Font Size step, `10 + (level - 1) * 4`
/// (`store/mushafSettingsStore.ts`), whatever multiple the saved scale is.
final class ArabicFontLevelRegressionTests: XCTestCase {
    /// The scale saved for steps 1...10, by the stepper and by the RN import.
    private let savedScales: [Float] = [0.75, 0.8125, 0.875, 0.9375, 1.0, 1.16, 1.32, 1.48, 1.64, 1.8]

    func testEveryStepIsSavedAndDrawnAtTheSizeRNDraws() {
        for (index, saved) in savedScales.enumerated() {
            let level = index + 1
            XCTAssertEqual(MushafReaderStore.arabicFontScale(forDisplayLevel: level), saved, accuracy: 0.0001)
            XCTAssertEqual(MushafReaderStore.displayLevel(forArabicFontScale: saved), level)
            XCTAssertEqual(MushafReaderStore.arabicFontSize(forScale: saved), CGFloat(10 + index * 4))
        }
    }

    func testAScaleBetweenOrBeyondTheStepsReadsAsTheNearestStep() {
        // The player's slider saves multiples of 0.05; Rust accepts 0.5...2.5.
        let read: [(Float, Int)] = [(0.5, 1), (0.8, 2), (0.85, 3), (1.05, 5), (1.1, 6), (1.45, 8), (2.5, 10)]
        for (scale, level) in read {
            XCTAssertEqual(MushafReaderStore.displayLevel(forArabicFontScale: scale), level, "scale \(scale)")
        }
    }

    func testWordByWordAndStudyTextTakeTheSameSize() {
        for (index, saved) in savedScales.enumerated() {
            XCTAssertEqual(
                StudyArabicStyle.size(.grid, scale: saved, base: 26),
                CGFloat(10 + index * 4),
                accuracy: 0.001
            )
        }
    }

    @MainActor
    func testTheReaderDrawsTheSavedStepAfterARelaunch() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let player = BayaanAudioPlayer(engine: engine)
        // A deferred store reads the saved settings as it is made.
        func openStore() -> MushafReaderStore {
            MushafReaderStore(engine: engine, player: player, initialPage: 1, deferInitialLoad: true)
        }

        XCTAssertEqual(openStore().arabicFontSizePt, 26)
        for level in 1...10 {
            openStore().setFontScale(MushafReaderStore.arabicFontScale(forDisplayLevel: level))
            XCTAssertEqual(openStore().arabicFontSizePt, CGFloat(10 + (level - 1) * 4), "level \(level)")
        }
    }
}
