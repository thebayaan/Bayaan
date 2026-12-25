// @ai-generated
@testable import BayaanUI
import Foundation
import XCTest

/// The note that the share extension leaves for the app.
final class ListeningSharedFilesTests: XCTestCase {
    private let key = "bayaanShareKey"
    private let payload = #"[{"path":"file:///ShareInbox/a.m4a","mimeType":"audio/mp4"}]"#
    private var suiteName = ""
    private var folder = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        suiteName = "com.bayaan.tests.share.\(UUID().uuidString)"
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(suiteName, isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder.appendingPathComponent(SharedFilesNote.folderName, isDirectory: true),
            withIntermediateDirectories: true
        )
    }

    override func tearDownWithError() throws {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: folder)
    }

    private var noteFile: URL {
        folder.appendingPathComponent(SharedFilesNote.folderName).appendingPathComponent(SharedFilesNote.fileName)
    }

    private func makeNote() -> SharedFilesNote {
        SharedFilesNote(defaults: UserDefaults(suiteName: suiteName), defaultsKey: key, container: folder)
    }

    func testEitherCopyOfTheNoteIsEnoughAndBothGo() throws {
        for (inSettings, inFile) in [(true, false), (false, true), (true, true)] {
            if inSettings { UserDefaults(suiteName: suiteName)?.set(Data(payload.utf8), forKey: key) }
            if inFile { try Data(payload.utf8).write(to: noteFile) }

            XCTAssertTrue(makeNote().exists)
            XCTAssertEqual(makeNote().take(), payload)
            XCTAssertFalse(makeNote().exists, "A share must not come in twice")
            XCTAssertNil(makeNote().take())
        }
    }

    func testAnEmptyNoteInTheSettingsDoesNotHideTheFile() throws {
        UserDefaults(suiteName: suiteName)?.set(" ", forKey: key)
        try Data(payload.utf8).write(to: noteFile)
        XCTAssertEqual(makeNote().take(), payload)
    }

    /// The extension is a program of its own, so nothing but this keeps the two names equal.
    func testTheExtensionWritesWhatTheAppReads() throws {
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ShareExtension/ShareViewController.swift")
        let text = try String(contentsOf: source, encoding: .utf8)
        XCTAssertTrue(text.contains("inboxDirectoryName = \"\(SharedFilesNote.folderName)\""))
        XCTAssertTrue(text.contains("noteFileName = \"\(SharedFilesNote.fileName)\""))
        XCTAssertTrue(text.contains("sharedDefaultsKey = \"\(key)\""))
    }
}
