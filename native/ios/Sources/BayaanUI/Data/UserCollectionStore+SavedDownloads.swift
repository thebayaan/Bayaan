// @ai-generated
import BayaanCoreModels
import Foundation
import Observation

// MARK: - Rows That Can Be Downloaded

/// The catalogue recording a playlist or Loved row plays.
struct SavedRecitation: Hashable {
    let reciterId: String
    let rewayatId: String?
    let surah: UInt16
}

extension UserCollectionStore {
    /// The catalogue rows a playlist shows. Uploads are already on the device.
    func downloadableRecitations(of playlist: UserPlaylist) -> [SavedRecitation] {
        listedItems(of: playlist).compactMap { item in
            guard item.userRecitationId == nil else { return nil }
            return savedRecitation(reciterId: item.reciterId, rewayatId: item.rewayahId, surah: item.surahId)
        }
    }

    /// The catalogue rows Loved shows.
    var downloadableLovedRecitations: [SavedRecitation] {
        listedLovedTracks.compactMap { track in
            guard track.userRecitationId == nil else { return nil }
            return savedRecitation(reciterId: track.reciterId, rewayatId: track.rewayahId, surah: track.surahId)
        }
    }

    private func savedRecitation(reciterId: String, rewayatId: String, surah: UInt16) -> SavedRecitation? {
        guard !reciterId.isEmpty else { return nil }
        return SavedRecitation(
            reciterId: reciterId,
            rewayatId: playableRewayahId(reciterId: reciterId, rewayatId: rewayatId, surah: surah),
            surah: surah
        )
    }
}

extension BayaanDownloadExecutor {
    /// The unfinished surah downloads. Find them once per list, not once per row.
    var activeSurahTasks: [DownloadStatusModel] {
        tasks.values.filter { task in
            task.kind == .surahAudio
                && (task.state == .downloading || task.state == .pending || task.state == .verifying)
        }
    }

    func isDownloaded(_ recitation: SavedRecitation) -> Bool {
        localSurahAudioURLIfDownloaded(
            reciterId: recitation.reciterId,
            rewayatId: recitation.rewayatId,
            surah: recitation.surah
        ) != nil
    }
}

extension Collection<DownloadStatusModel> {
    /// Task ids always hold the stream id, so pass the resolved one.
    func surahTask(reciterId: String, rewayatId: String?, surah: UInt16) -> DownloadStatusModel? {
        first {
            BayaanDownloadExecutor.matchesSurahTask($0, reciterId: reciterId, rewayatId: rewayatId, surah: surah)
        }
    }
}

// MARK: - Batches

enum SavedDownloadSource: Hashable {
    case loved
    case playlist(id: String)
}

enum SavedDownloadResult: Equatable {
    case alreadyDownloaded
    case complete(downloaded: Int)
    case partial(downloaded: Int, failed: Int)
    case failed(isOffline: Bool)
}

/// What the Download option of a playlist or of Loved shows.
enum SavedDownloadState: Equatable {
    /// Empty, or holds only uploads.
    case nothingToDownload
    case downloading
    case downloaded
    case available
}

/// The surahs one tap on Download Playlist or Download All waits for.
struct SavedDownloadBatch {
    var taskIds: Set<String> = []
    /// Tasks that were already running, so stopping the batch leaves them alone.
    var joinedTaskIds: Set<String> = []
    var failedToStart = 0

    var total: Int { taskIds.count + failedToStart }

    func finishedCount(in tasks: [String: DownloadStatusModel]) -> Int {
        failedToStart + taskIds.filter { tasks[$0]?.state.isTerminal ?? true }.count
    }

    /// `nil` when surahs were cancelled and none failed: the user already knows.
    func result(in tasks: [String: DownloadStatusModel], isOffline: Bool) -> SavedDownloadResult? {
        let states = taskIds.compactMap { tasks[$0]?.state }
        let downloaded = states.filter { $0 == .completed }.count
        let failed = failedToStart + states.filter { $0 == .failed }.count
        if failed > 0 {
            return downloaded > 0
                ? .partial(downloaded: downloaded, failed: failed)
                : .failed(isOffline: isOffline)
        }
        return downloaded > 0 && downloaded == taskIds.count ? .complete(downloaded: downloaded) : nil
    }
}

/// The playlist and Loved downloads that are running. The store owns it, because they go on after
/// their screen closes and every screen shows the same ones.
@MainActor
@Observable
final class SavedDownloads {
    struct Summary: Equatable {
        let id = UUID()
        let source: SavedDownloadSource
        let result: SavedDownloadResult
    }

    private static let sharedNetwork = NetworkStatusMonitor()

    private(set) var batches: [SavedDownloadSource: SavedDownloadBatch] = [:]
    /// The result of the batch that ended last.
    private(set) var lastSummary: Summary?

    @ObservationIgnored private weak var executor: BayaanDownloadExecutor?
    @ObservationIgnored private var isObserving = false
    @ObservationIgnored private let network: NetworkStatusMonitor

    init(network: NetworkStatusMonitor? = nil) {
        self.network = network ?? Self.sharedNetwork
    }

    func state(
        of source: SavedDownloadSource,
        recitations: [SavedRecitation],
        executor: BayaanDownloadExecutor
    ) -> SavedDownloadState {
        if batches[source] != nil { return .downloading }
        if recitations.isEmpty { return .nothingToDownload }
        return recitations.allSatisfy { executor.isDownloaded($0) } ? .downloaded : .available
    }

    /// Downloads the recitations that are not on the device yet.
    func start(
        _ source: SavedDownloadSource,
        recitations: [SavedRecitation],
        executor: BayaanDownloadExecutor
    ) {
        guard batches[source] == nil, !recitations.isEmpty else { return }
        var seen: Set<SavedRecitation> = []
        let missing = recitations.filter { seen.insert($0).inserted && !executor.isDownloaded($0) }
        guard !missing.isEmpty else {
            lastSummary = Summary(source: source, result: .alreadyDownloaded)
            return
        }
        // An offline transfer would wait at 0% without an error.
        guard network.isConnected else {
            lastSummary = Summary(source: source, result: .failed(isOffline: true))
            return
        }

        self.executor = executor
        let activeTasks = executor.activeSurahTasks
        var batch = SavedDownloadBatch()
        for recitation in missing {
            if let running = activeTasks.surahTask(
                reciterId: recitation.reciterId,
                rewayatId: recitation.rewayatId,
                surah: recitation.surah
            ) {
                batch.taskIds.insert(running.taskId)
                batch.joinedTaskIds.insert(running.taskId)
                continue
            }
            do {
                let plan = try executor.downloadSurah(
                    reciterId: recitation.reciterId,
                    rewayatId: recitation.rewayatId,
                    surah: recitation.surah,
                    isBatch: true
                )
                batch.taskIds.formUnion(plan.specs.map(\.taskId))
            } catch {
                batch.failedToStart += 1
            }
        }
        batches[source] = batch
        update()
    }

    /// Cancels what the batch started. A surah another batch waits for too is left to that batch.
    func stop(_ source: SavedDownloadSource) {
        guard let batch = batches.removeValue(forKey: source), let executor else { return }
        let started = batch.taskIds.subtracting(batch.joinedTaskIds)
        var toCancel = started
        for (other, otherBatch) in batches {
            toCancel.subtract(otherBatch.taskIds)
            batches[other]?.joinedTaskIds.subtract(started)
        }
        let unfinished = toCancel.compactMap { executor.tasks[$0] }.filter { !$0.state.isTerminal }
        // Waiting surahs first, or each free slot would start one more of them.
        for task in unfinished.filter({ $0.state == .pending }) + unfinished.filter({ $0.state != .pending }) {
            executor.cancel(taskId: task.taskId)
        }
    }

    private func update() {
        let tasks = executor?.tasks ?? [:]
        for (source, batch) in batches where batch.finishedCount(in: tasks) == batch.total {
            batches.removeValue(forKey: source)
            if let result = batch.result(in: tasks, isOffline: !network.isConnected) {
                lastSummary = Summary(source: source, result: result)
            }
        }
        observeTasks()
    }

    private func observeTasks() {
        guard !isObserving, let executor, !batches.isEmpty else { return }
        isObserving = true
        withObservationTracking {
            _ = executor.tasks
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.isObserving = false
                self?.update()
            }
        }
    }
}
