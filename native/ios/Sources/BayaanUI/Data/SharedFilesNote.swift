import Foundation

/// The note in which the share extension names the files it has put into the shared folder.
///
/// The extension leaves it twice: in the settings of the App Group, as the React Native app's did, and as a
/// small file beside the shared files. Either is enough, and both go once the note is taken.
struct SharedFilesNote {
    /// `ShareViewController` writes the same names.
    static let folderName = "ShareInbox"
    static let fileName = "pending-share.json"

    let defaults: UserDefaults?
    let defaultsKey: String
    /// The App Group's folder.
    let container: URL?

    private var file: URL? {
        container?.appendingPathComponent(Self.folderName, isDirectory: true).appendingPathComponent(Self.fileName)
    }

    var exists: Bool {
        if defaults?.object(forKey: defaultsKey) != nil { return true }
        return file.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    /// Reads the note and removes both copies. Nil when there is none.
    func take() -> String? {
        let inDefaults = defaults?.data(forKey: defaultsKey).flatMap { String(data: $0, encoding: .utf8) }
            ?? defaults?.string(forKey: defaultsKey)
        let inFile = file.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        defaults?.removeObject(forKey: defaultsKey)
        if let file { try? FileManager.default.removeItem(at: file) }
        return [inDefaults, inFile].compactMap { $0 }.first {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}
