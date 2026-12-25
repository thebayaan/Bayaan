// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import Foundation
import XCTest

final class SettingsFollowReaderTests: XCTestCase {
    /// The settings page stays open in its tab while the reader changes how the Mushaf looks.
    @MainActor
    func testTheMushafSettingsTakeUpWhatTheReaderChanged() {
        let engine = PreviewBayaanEngine()
        let settings = AppSettingsStore(engine: engine, languageDefaults: nil)
        let player = BayaanAudioPlayer(engine: engine, isReadOnlyPreview: true)
        let page = MushafReaderStore(engine: engine, player: player, deferInitialLoad: true)
        SavedReadingAppearance(settings).apply(to: page)
        let before = SavedReadingAppearance(settings)

        settings.tajweedEnabled.toggle()
        settings.pageDesign = settings.pageDesign == .book ? .fullscreen : .book
        settings.arabicTextWeight = .bold
        let after = SavedReadingAppearance(settings)
        XCTAssertNotEqual(before, after)
        after.apply(to: page)
        XCTAssertEqual(page.tajweedEnabled, settings.tajweedEnabled)
        XCTAssertEqual(page.pageDesign, settings.pageDesign)
        XCTAssertEqual(page.arabicTextWeight, .bold)
    }

    @MainActor
    func testALinkPlaysOnlyOnce() {
        let links = BayaanRootView.PlayedLinks()
        XCTAssertTrue(links.claim(1))
        XCTAssertFalse(links.claim(1), "The page built anew when a foldable opens")
        XCTAssertTrue(links.claim(2))
    }
}
