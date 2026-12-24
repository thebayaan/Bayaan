// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import XCTest

final class ListeningShareTests: XCTestCase {
    private func makeInput(rewayah: RewayahId, anchorKey: String? = nil) -> StudioShareCardInput {
        StudioShareCardInput(
            verses: [StudioVerseEntryModel(surahNumber: 1, verseKey: "1:7", text: "x", basmallahText: nil)],
            rewayah: rewayah,
            translation: "translation",
            verseRefText: "Al-Fatihah 1:7-8",
            linkRefText: "Al-Fatihah 1:7",
            anchorKey: anchorKey,
            linkSurah: 1,
            linkAyah: 7,
            digitalKhattFontFilename: "DigitalKhattFont.otf"
        )
    }

    // i18n/locales/{en,ar}/content.json rewayah.short
    func testRewayahLabelFollowsTheAppLanguage() {
        let expected: [(RewayahId, String, String)] = [
            (.warsh, "Warsh", "ورش"),
            (.qalun, "Qalun", "قالون"),
            (.shubah, "Shu'bah", "شعبة"),
            (.duri, "Al-Duri (Abu Amr)", "الدوري (أبو عمرو)"),
            (.susi, "Al-Susi", "السوسي"),
            (.bazzi, "Al-Bazzi", "البزي"),
            (.qunbul, "Qunbul", "قنبل"),
        ]
        for (rewayah, english, arabic) in expected {
            let input = makeInput(rewayah: rewayah)
            XCTAssertEqual(input.rewayahShortLabel, english)
            XCTAssertEqual(input.localizedRewayahLabel(engine: nil, language: .en).rewayahShortLabel, english)
            XCTAssertEqual(input.localizedRewayahLabel(engine: nil, language: .ar).rewayahShortLabel, arabic)
        }
        XCTAssertNil(makeInput(rewayah: .hafs).localizedRewayahLabel(engine: nil, language: .ar).rewayahShortLabel)
    }

    func testLocalizingTheLabelKeepsEveryOtherField() {
        let input = makeInput(rewayah: .warsh, anchorKey: "1:7:5")
        XCTAssertEqual(input.localizedRewayahLabel(engine: nil, language: .en), input)
    }

    func testSharedTextEndsWithTheArabicRewayahName() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let input = makeInput(rewayah: .warsh).localizedRewayahLabel(engine: nil, language: .ar)
        let message = engine.shareFormatAsTextMessage(
            verseTexts: input.verses.map(\.text),
            translation: nil,
            verseRef: input.verseRefText,
            rewayahSlug: input.rewayah.rawValue,
            rewayahShortLabel: input.rewayahShortLabel
        )
        XCTAssertTrue(message.hasSuffix("· ورش"), message)
    }

    // services/rewayah/RewayahIdentity.ts RewayahId
    func testShareLinksUseTheCanonicalRewayahIds() {
        let expected: [RewayahId: String] = [
            .hafs: "hafs",
            .warsh: "warsh",
            .qalun: "qalun",
            .shubah: "shubah",
            .duri: "al-duri-abi-amr",
            .susi: "al-susi",
            .bazzi: "al-bazzi",
            .qunbul: "qunbul",
        ]
        for rewayah in RewayahId.allCases {
            XCTAssertEqual(StudioShareCardInput.linkRewayahSlug(for: rewayah), expected[rewayah])
        }
    }

    func testShareLinkCarriesTheRewayahAndTheAnchorWord() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        XCTAssertEqual(
            makeInput(rewayah: .bazzi).shareLink(engine: engine, isLightTheme: false),
            "https://app.thebayaan.com/quran/1/7?rewayah=al-bazzi"
        )
        XCTAssertEqual(
            makeInput(rewayah: .warsh, anchorKey: "1:7:5").shareLink(engine: engine, isLightTheme: true),
            "https://app.thebayaan.com/quran/1/7?theme=light&rewayah=warsh&word=5"
        )
        XCTAssertEqual(
            makeInput(rewayah: .hafs).shareLink(engine: engine, isLightTheme: false),
            "https://app.thebayaan.com/quran/1/7"
        )
    }
}
