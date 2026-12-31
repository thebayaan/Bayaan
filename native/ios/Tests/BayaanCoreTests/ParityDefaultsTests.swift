// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

/// What today's app added: a new installation reads The Clear Quran, verse playback goes down to a quarter
/// speed, and the list of translations can be searched.
final class ParityDefaultsTests: XCTestCase {
    @MainActor
    func testANewInstallationReadsTheClearQuran() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        XCTAssertEqual(try engine.getAppSettings().activeTranslationIds, ["clear-quran"])
        XCTAssertEqual(AppSettingsStore(engine: engine).activeTranslationId, "clear-quran")
        XCTAssertEqual(AppSettingsSnapshotModel().activeTranslationIds, ["clear-quran"])
        XCTAssertEqual(try engine.recommendedContent(for: .en).translationId, "clear-quran")
    }

    @MainActor
    func testAChosenTranslationStays() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.updateAppSettings(AppSettingsPatchModel(activeTranslationIds: ["saheeh"]))
        XCTAssertEqual(AppSettingsStore(engine: engine).activeTranslationId, "saheeh")
    }

    func testVersePlaybackOffersAQuarterSpeed() {
        XCTAssertEqual(BayaanPlaybackConstants.versePlaybackSpeeds, [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2])
        // The main player's menu stays as it is in today's app.
        XCTAssertEqual(BayaanPlaybackConstants.playbackSpeeds, [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2])
        XCTAssertEqual(BayaanPlaybackConstants.clampedRate(0.1), 0.25)
        XCTAssertEqual(BayaanPlaybackConstants.clampedRate(0.25), 0.25)
        XCTAssertEqual(BayaanPlaybackConstants.clampedRate(3), 2)
        XCTAssertEqual(MushafReaderPlaybackRules.clampedRate(0.25), 0.25)
        XCTAssertEqual(VerseRepeatStudioConfig(surahNumber: 1, fromAyah: 1, toAyah: 1, rate: 0.25).rate, 0.25)
    }

    func testTheSearchFindsAnEditionByNameAuthorAndLanguage() {
        func entry(_ id: String, _ name: String, _ language: String, installed: Bool) -> TranslationCatalogEntryModel {
            TranslationCatalogEntryModel(
                identifier: id,
                language: language,
                name: name,
                englishName: name,
                direction: .ltr,
                installState: installed ? .bundled : .available,
                isRecommended: false
            )
        }
        let catalog = [
            entry("saheeh", "Saheeh International", "en", installed: true),
            entry("clear-quran", "The Clear Quran", "en", installed: true),
            entry("ur.jalandhry", "Jalandhry", "ur", installed: false),
            entry("en.pickthall", "Pickthall", "en", installed: false),
        ]
        func listing(_ query: String, chosen: String = "clear-quran") -> TranslationListing {
            TranslationListing(
                catalog: catalog,
                chosenId: chosen,
                query: query,
                englishLanguageName: { $0 == "ur" ? "Urdu" : "English" },
                shownTitle: { $0.englishName }
            )
        }
        func found(_ query: String) -> [String] {
            let shown = listing(query)
            return shown.available.map(\.identifier)
                + shown.remoteByLanguage.values.flatMap { $0 }.map(\.identifier).sorted()
        }

        XCTAssertEqual(found(""), ["saheeh", "en.pickthall", "ur.jalandhry"])
        XCTAssertEqual(found("  PICK "), ["en.pickthall"])
        XCTAssertEqual(found("urdu"), ["ur.jalandhry"])
        XCTAssertEqual(found("nothing of the sort"), [])
        // The active edition keeps its card and is in no list; its author still finds it when another is chosen.
        XCTAssertEqual(listing("khattab").available, [])
        XCTAssertEqual(listing("khattab", chosen: "saheeh").available.map(\.identifier), ["clear-quran"])
        XCTAssertEqual(listing("khattab").active?.identifier, "clear-quran")
        // A choice that is not on the device shows The Clear Quran.
        XCTAssertEqual(listing("", chosen: "en.pickthall").active?.identifier, "clear-quran")
    }
}
