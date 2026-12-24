import BayaanCoreModels
import SwiftUI

// MARK: - Feed Refresh State

/// Which feed refresh is current, and whether Home still owes one.
struct HomeFeedRefreshState: Equatable {
    private(set) var generation: UInt64 = 0
    private(set) var isRunning = false
    /// Home must refresh when it appears again.
    private(set) var isPending = false
    private(set) var hasFailed = false

    /// Starts a refresh that replaces the running one, and returns its generation.
    mutating func start() -> UInt64 {
        generation &+= 1
        isRunning = true
        isPending = false
        hasFailed = false
        return generation
    }

    /// Records a refresh that was asked for while Home is off screen.
    mutating func postpone() {
        isPending = true
    }

    /// Drops the running refresh because Home went off screen. It is owed on return.
    mutating func suspend() {
        guard isRunning else { return }
        generation &+= 1
        isRunning = false
        isPending = true
    }

    /// Ends the refresh. `true` when its result is the one to show; otherwise the shown feed stays.
    mutating func finish(generation finished: UInt64, loaded: Bool) -> Bool {
        guard isRunning, finished == generation else { return false }
        isRunning = false
        hasFailed = !loaded
        isPending = !loaded
        return loaded
    }
}

// MARK: - Library Changes

/// The parts of the library that the shelves are built from. Home refreshes when it changes.
struct HomeCollectionReactivityToken: Equatable {
    let historyCount: Int
    let latestHistoryId: String?
    let favoriteReciterIds: Set<String>
    let playlistsFingerprint: [String]
    let lovedTrackIds: [String]
    let uploadsFingerprint: [String]
    let downloadedReciterIds: Set<String>

    @MainActor
    init(store: UserCollectionStore?) {
        historyCount = store?.listeningHistory.count ?? 0
        latestHistoryId = store?.listeningHistory.first?.id
        favoriteReciterIds = store?.favoriteReciterIds ?? []
        playlistsFingerprint = (store?.playlists ?? []).map {
            "\($0.id):\($0.name):\($0.items.count):\($0.updatedAtMs)"
        }
        lovedTrackIds = (store?.lovedTracks ?? []).map(\.id)
        uploadsFingerprint = (store?.uploads ?? []).map {
            "\($0.id):\($0.title):\($0.reciterId ?? ""):\($0.customReciterId ?? ""):\($0.surahId ?? 0)"
        }
        downloadedReciterIds = Set((store?.downloadedSurahs ?? []).map(\.reciterId))
    }
}

// MARK: - Loading and Failure Placeholder

/// Stands in for the shelves until the first feed has loaded.
struct HomeFeedPlaceholderView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let hasFailed: Bool
    let engine: any BayaanEngineProtocol
    let onRetry: () -> Void

    var body: some View {
        Group {
            if hasFailed {
                failure
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    private var failure: some View {
        VStack(spacing: 14) {
            Text(BayaanLocalizedText.t(
                engine,
                "common:status.error",
                language: language,
                en: "Something went wrong",
                ar: "حدث خطأ ما"
            ))
            .font(BayaanFont.ui(size: 16, weight: .semibold, language: language))
            .foregroundStyle(theme.text)
            .multilineTextAlignment(.center)

            Button(action: onRetry) {
                Text(BayaanLocalizedText.t(
                    engine,
                    "common:actions.retry",
                    language: language,
                    en: "Retry",
                    ar: "إعادة المحاولة"
                ))
                .font(BayaanFont.ui(size: 14, weight: .semibold, language: language))
                .foregroundStyle(theme.background)
                .padding(.horizontal, 22)
                .frame(minHeight: 44)
                .background(theme.text, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home_feed_retry_button")
        }
    }
}
