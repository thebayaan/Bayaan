import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import CoreGraphics
import Foundation
import ImageIO
import XCTest

final class DeepLinkRouterTests: XCTestCase {
    // 7. Universal Links & Custom Scheme Deep Link Router Parity (Rust Single Source of Truth)
    func testBayaanDeepLinkRouterParsingAndRoundTrips() throws {
        let engine: any BayaanCoreModels.BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()

        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://home", engine: engine), .home)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("https://app.thebayaan.com/", engine: engine), .home)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://surahs", engine: engine), .surahs)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://search", engine: engine), .search)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://collection", engine: engine), .collection)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://collection/downloads", engine: engine), .collectionDownloads)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://collection/playlists", engine: engine), .collectionPlaylists)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://settings", engine: engine), .settings)
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://player", engine: engine), .player)

        // Forbidden routes (Hifz tab & Khatmah) MUST be rejected cleanly by Rust.
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("bayaan://hifz/goals", engine: engine),
            .unknown(raw: "bayaan://hifz/goals")
        )
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("bayaan://khatmah", engine: engine),
            .unknown(raw: "bayaan://khatmah")
        )

        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("https://app.thebayaan.com/reciter/mishary-alafasy/2?rewayah=hafs", engine: engine),
            .reciter(slug: "mishary-alafasy", surah: 2, rewayah: "hafs", timestampSec: nil)
        )
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("https://app.thebayaan.com/reciter/yaser-salamah/18?rewayah=hafs&t=45", engine: engine),
            .reciter(slug: "yaser-salamah", surah: 18, rewayah: "hafs", timestampSec: 45)
        )
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://adhkar-playing", engine: engine), .adhkarPlaying)
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("bayaan://adhkar/morning-adhkar?dhikr=75", engine: engine),
            .adhkar(category: "morning-adhkar", dhikrId: "75")
        )
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("bayaan://dataUrl=bayaanShareKey?nonce=abc123#media", engine: engine),
            .shareExtensionHandoff(rawUrl: "bayaan://dataUrl=bayaanShareKey?nonce=abc123#media")
        )
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://quran/2/255", engine: engine), .quran(surah: 2, ayah: 255))
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://quran/2?ayah=255", engine: engine), .quran(surah: 2, ayah: 255))
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("bayaan://quran/999", engine: engine),
            .unknown(raw: "bayaan://quran/999")
        )
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://mushaf/42", engine: engine), .mushaf(page: 42, edition: nil))
        XCTAssertEqual(BayaanDeepLinkRouter.parse("bayaan://mushaf?surah=18&ayah=10", engine: engine), .quran(surah: 18, ayah: 10))
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("bayaan://mushaf/999", engine: engine),
            .unknown(raw: "bayaan://mushaf/999")
        )
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("https://app.thebayaan.com/adhkar/morning-adhkar/d1", engine: engine),
            .adhkar(category: "morning-adhkar", dhikrId: "d1")
        )
        XCTAssertEqual(
            BayaanDeepLinkRouter.parse("https://evil.example.com/quran/1/1", engine: engine),
            .unknown(raw: "https://evil.example.com/quran/1/1")
        )

        // A shared Quran link keeps its theme, but opens in the reader's own rewayah and names no word.
        let detailed = BayaanDeepLinkRouter.parseDetailed(
            "https://app.thebayaan.com/quran/2/255?rewayah=warsh&word=3&theme=dark",
            engine: engine
        )
        XCTAssertEqual(detailed.destination, .quran(surah: 2, ayah: 255))
        XCTAssertNil(detailed.rewayahHint)
        XCTAssertNil(detailed.focusWord)
        XCTAssertEqual(detailed.themeHint, .dark)
        // @ai-start
        let surahLink = BayaanDeepLinkRouter.parseDetailed("bayaan://quran/2?ayah=255&rewayah=warsh", engine: engine)
        XCTAssertEqual(surahLink.destination, .quran(surah: 2, ayah: 255))
        XCTAssertNil(surahLink.rewayahHint)

        // The reader's own link brings the rewayah a verse was saved in.
        let savedVerse = BayaanDeepLinkRouter.parseDetailed(
            "bayaan://mushaf?surah=2&ayah=255&rewayah=warsh",
            engine: engine
        )
        XCTAssertEqual(savedVerse.destination, .quran(surah: 2, ayah: 255))
        XCTAssertEqual(savedVerse.rewayahHint, .warsh)
        // @ai-end

        // Canonical Rust URL builder round-trips.
        let roundTrips: [(DeepLinkRouteModel, BayaanDeepLinkDestination)] = [
            (.player, .player),
            (.adhkarPlaying, .adhkarPlaying),
            (.collectionDownloads, .collectionDownloads),
            (.collectionPlaylists, .collectionPlaylists),
            (.reciterRecitation(slug: "alafasy", surah: 18, rewayahId: "hafs", startSeconds: 45),
             .reciter(slug: "alafasy", surah: 18, rewayah: "hafs", timestampSec: 45)),
            (.quranVerse(surah: 2, ayah: 255, rewayah: nil, word: nil, theme: nil),
             .quran(surah: 2, ayah: 255)),
            (.mushafPage(page: 604, theme: nil),
             .mushaf(page: 604, edition: nil)),
            (.adhkarReader(superId: "evening-adhkar", dhikrId: "d2"),
             .adhkar(category: "evening-adhkar", dhikrId: "d2")),
        ]
        for (route, expectedDest) in roundTrips {
            let url = try XCTUnwrap(BayaanDeepLinkRouter.toURL(route, engine: engine))
            XCTAssertEqual(BayaanDeepLinkRouter.parse(url, engine: engine), expectedDest)
            if let univ = BayaanDeepLinkRouter.toUniversalURL(route, engine: engine) {
                XCTAssertEqual(BayaanDeepLinkRouter.parse(univ, engine: engine), expectedDest)
            }
        }
    }
}
