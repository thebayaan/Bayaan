// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import Foundation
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
}
