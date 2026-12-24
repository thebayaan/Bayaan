import BayaanCoreModels
import SwiftUI

/// The card/list and sort choice shared by the Surahs tab and Browse All Surahs
/// (`browseViewMode` and `browseSortOption` in `useSettings`).
enum SurahBrowsePreferences {
    /// Posted after a save. A tab that stays mounted while hidden does not appear again.
    static let didChange = Notification.Name("BayaanSurahBrowsePreferencesDidChange")

    private static let viewModeKey = "browseViewMode"
    private static let sortOptionKey = "browseSortOption"

    static func viewMode(engine: any BayaanEngineProtocol) -> SurahBrowseViewMode? {
        guard let raw = try? engine.getPreference(key: viewModeKey) else { return nil }
        return SurahBrowseViewMode(rawValue: raw)
    }

    static func sortOption(engine: any BayaanEngineProtocol) -> SurahBrowseSortOption? {
        guard let raw = try? engine.getPreference(key: sortOptionKey) else { return nil }
        return SurahBrowseSortOption(rawValue: raw)
    }

    static func save(_ mode: SurahBrowseViewMode, engine: any BayaanEngineProtocol) {
        save(mode.rawValue, key: viewModeKey, engine: engine)
    }

    static func save(_ option: SurahBrowseSortOption, engine: any BayaanEngineProtocol) {
        save(option.rawValue, key: sortOptionKey, engine: engine)
    }

    private static func save(_ value: String, key: String, engine: any BayaanEngineProtocol) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        do {
            try engine.setPreference(key: key, value: value, updatedAtMs: nowMs)
        } catch {
            // Not saved: a reload would undo the choice on screen.
            return
        }
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}

/// Runs `load` when the view appears and after either screen saves a new choice.
struct SurahBrowsePreferencesLoader: ViewModifier {
    let load: () -> Void

    func body(content: Content) -> some View {
        content
            .onAppear { load() }
            .onReceive(NotificationCenter.default.publisher(for: SurahBrowsePreferences.didChange)) { _ in
                load()
            }
    }
}
