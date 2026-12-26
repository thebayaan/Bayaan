import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

extension XCTestCase {
    private func bundledBayaanDataDir(filePath: StaticString = #filePath) throws -> URL {
        let testFile = URL(fileURLWithPath: "\(filePath)")
        let iosDir = testFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let dataDir = iosDir
            .appendingPathComponent("BayaanApp", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("bayaan_data", isDirectory: true)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: dataDir.appendingPathComponent("data/adhkar.json").path),
            "Expected bundled bayaan_data at \(dataDir.path)"
        )
        return dataDir
    }

    func openHydratedTestEngine(prefix: String) throws -> (UniFfiBayaanEngine, URL) {
        let dataDir = try bundledBayaanDataDir()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)
        return (engine, tempDir)
    }
}
