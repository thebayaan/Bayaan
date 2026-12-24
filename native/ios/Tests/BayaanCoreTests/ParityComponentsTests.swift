// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import Foundation
import SwiftUI
import XCTest

final class ParityComponentsTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_components_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func makeResolver(folder: String, files: [String]) throws -> BayaanAssetResolver {
        let directory = root.appendingPathComponent(folder, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for file in files {
            try Data().write(to: directory.appendingPathComponent(file))
        }
        let resolver = BayaanAssetResolver()
        resolver.registerAllAssets(additionalRoot: root)
        return resolver
    }

    func testPortraitIsFoundByArabicNameAndIdOfARegisteredReciter() throws {
        let resolver = try makeResolver(folder: "reciter-images", files: ["Abdulaziz-Alasiri.jpeg"])
        let arabicName = "عبدالعزيز العسيري"
        XCTAssertNil(resolver.reciterPortraitURL(name: arabicName))

        resolver.registerReciters([
            CatalogReciter(
                id: "15995963-ddf7-491e-8529-4fd40443a96b",
                name: "Abdulaziz Alasiri",
                nameArabic: arabicName,
                slug: "abdulaziz-alasiri",
                rewayat: []
            ),
        ])

        XCTAssertEqual(resolver.reciterPortraitURL(name: arabicName)?.lastPathComponent, "Abdulaziz-Alasiri.jpeg")
        XCTAssertEqual(
            resolver.reciterPortraitURL(id: "15995963-ddf7-491e-8529-4fd40443a96b")?.lastPathComponent,
            "Abdulaziz-Alasiri.jpeg"
        )
    }

    func testCustomReciterNameDoesNotMatchPartOfAPortraitName() throws {
        let resolver = try makeResolver(
            folder: "reciter-images",
            files: ["Ahmad-Al-Nufais.jpeg", "Abdullah-Basfar.jpeg"]
        )
        XCTAssertNil(resolver.reciterPortraitURL(name: "Ahmad"))
        XCTAssertNil(resolver.reciterPortraitURL(name: "Sheikh Abdullah Basfar"))
        XCTAssertNotNil(resolver.reciterPortraitURL(name: "Abdullah Basfar"))
    }

    func testRenamedReciterKeepsPortrait() throws {
        let resolver = try makeResolver(folder: "reciter-images", files: ["Mahmoud-El-Sheimy.jpeg"])
        resolver.registerReciters([
            CatalogReciter(id: "sheimy", name: "Mahmood AlSheimy", nameArabic: "محمود الشيمي", slug: "", rewayat: []),
        ])
        for name in ["Mahmood AlSheimy", "محمود الشيمي"] {
            XCTAssertEqual(resolver.reciterPortraitURL(name: name)?.lastPathComponent, "Mahmoud-El-Sheimy.jpeg")
        }
    }

    func testAdhkarArtworkFileIsTheDarkIllustration() throws {
        let resolver = try makeResolver(folder: "adhkar-images", files: ["morning-dark.png", "morning-light.png"])
        XCTAssertEqual(resolver.adhkarImageFileURL(superId: "morning")?.lastPathComponent, "morning-dark.png")
        XCTAssertNil(resolver.adhkarImageFileURL(superId: "no-such-list"))
    }

    func testSheetHeightCapFollowsASmallerContainer() {
        XCTAssertEqual(BayaanMaxHeightCapLayout.cap(maxHeight: 760, proposedHeight: 580), 580)
        XCTAssertEqual(BayaanMaxHeightCapLayout.cap(maxHeight: 760, proposedHeight: 1000), 760)
        XCTAssertEqual(BayaanMaxHeightCapLayout.cap(maxHeight: 760, proposedHeight: nil), 760)
        XCTAssertEqual(BayaanMaxHeightCapLayout.cap(maxHeight: 760, proposedHeight: -4), 0)
    }

    // MARK: - Options menus

    @MainActor
    private func playerMenuEntryIds(surah: SurahMeta?, reciterId: String?, rewayatId: String?) -> [String] {
        let track = AudioTrack(
            id: "track",
            source: .main,
            title: "Recording",
            subtitle: "",
            artist: "",
            url: "file:///recording.mp3"
        )
        let payload = PlayerOptionsPayload(
            surah: surah,
            track: track,
            reciterId: reciterId,
            rewayatId: rewayatId,
            onShare: {}
        )
        return payload.buildMenuModel(language: .en).entries.map(\.id)
    }

    @MainActor
    func testPlayerMenuSharesAndLovesOnlyASurahWithAReciter() {
        let surah = SurahMeta(
            id: 1,
            name: "Al-Fatihah",
            nameArabic: "",
            translatedNameEnglish: "",
            revelationPlace: .makkah,
            versesCount: 7,
            startPage: 1,
            endPage: 1,
            juzStart: 1
        )
        let catalogue = playerMenuEntryIds(surah: surah, reciterId: "r", rewayatId: "w")
        XCTAssertTrue(catalogue.contains("share"))

        let untagged = playerMenuEntryIds(surah: nil, reciterId: nil, rewayatId: nil)
        XCTAssertFalse(untagged.contains("share"))
        let customReciter = playerMenuEntryIds(surah: surah, reciterId: "", rewayatId: nil)
        XCTAssertFalse(customReciter.contains("share"))
        let withoutRewayah = playerMenuEntryIds(surah: surah, reciterId: "r", rewayatId: "")
        XCTAssertFalse(withoutRewayah.contains("share"))

        XCTAssertTrue(catalogue.contains("love"))
        XCTAssertTrue(withoutRewayah.contains("love"))
        XCTAssertFalse(untagged.contains("love"), "loving needs a surah")
        XCTAssertFalse(customReciter.contains("love"), "loving needs a reciter")
    }

    func testMenuTitleHeadsTheFirstSection() {
        let play = OptionsMenuEntry(id: "play", title: "Play")
        let remove = OptionsMenuEntry(id: "remove", title: "Remove", isDestructive: true)
        let destructive = OptionsMenuEntry.group(id: "destructive", items: [remove])

        let mixed = OptionsMenuEntry.sections(of: [destructive, play], menuTitle: "Al-Fatihah")
        XCTAssertEqual(mixed.map(\.title), ["Al-Fatihah", ""])
        XCTAssertEqual(mixed.map { $0.children.map(\.id) }, [["play"], ["remove"]])

        XCTAssertEqual(
            OptionsMenuEntry.sections(of: [destructive], menuTitle: "Al-Fatihah").map(\.title),
            ["Al-Fatihah"]
        )
        XCTAssertEqual(OptionsMenuEntry.sections(of: [play], menuTitle: nil).map(\.title), [""])
        XCTAssertEqual(OptionsMenuEntry.sections(of: [], menuTitle: "Al-Fatihah"), [])
    }

    @MainActor
    func testTapMenuRedrawsWhenItsLabelTitleOrThemeChanges() {
        func menu(
            title: String? = "Al-Fatihah",
            labelToken: String? = nil,
            theme: BayaanTheme = BayaanTheme()
        ) -> NativeOptionsTapMenu<EmptyView> {
            NativeOptionsTapMenu(
                title: title,
                entries: [OptionsMenuEntry(id: "play", title: "Play")],
                accessibilityLabelText: "More options",
                accessibilityIdentifierText: nil,
                labelToken: labelToken,
                theme: theme,
                actionBox: OptionsMenuActionBox(),
                label: { EmptyView() }
            )
        }
        XCTAssertTrue(menu() == menu())
        XCTAssertFalse(menu() == menu(labelToken: "playing"))
        XCTAssertFalse(menu() == menu(title: "Al-Baqarah"))
        XCTAssertFalse(menu() == menu(theme: BayaanTheme(readingThemeID: .darkDefault)))
    }

    @MainActor
    func testOptionsSheetHandsOverTheFirstChoiceOnce() {
        let selection = OptionsSheetSelection()
        XCTAssertNil(selection.take())
        XCTAssertTrue(selection.choose("delete"))
        XCTAssertFalse(selection.choose("share"))
        XCTAssertEqual(selection.take(), "delete")
        XCTAssertFalse(selection.choose("share"), "A tap during the closing animation must not run")
        XCTAssertNil(selection.take())
    }
}
