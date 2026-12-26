import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

// MARK: - Rows

enum ReciterSurahTasks {
    /// The surahs of one rewayah that are being fetched now, found in one pass over all tasks.
    static func active(
        in tasks: [String: DownloadStatusModel],
        reciterId: String,
        rewayatId: String?
    ) -> [UInt16: DownloadStatusModel] {
        var result: [UInt16: DownloadStatusModel] = [:]
        for task in tasks.values
        where (task.state == .downloading || task.state == .pending || task.state == .verifying)
            && BayaanDownloadExecutor.matchesSurahTask(task, reciterId: reciterId, rewayatId: rewayatId)
        {
            if let surah = BayaanDownloadExecutor.surahNumber(fromSurahTask: task) {
                result[surah] = task
            }
        }
        return result
    }

    /// Same rule as the engine's `isLovedRecitation`: a surah loved without a rewayah counts for each.
    static func lovedSurahIds(
        in tracks: [LovedTrack],
        reciterId: String,
        rewayatId: String?
    ) -> Set<UInt16> {
        Set(
            tracks.lazy
                .filter { track in
                    (track.userRecitationId ?? "").isEmpty
                        && track.reciterId == reciterId
                        && (track.rewayahId.isEmpty || track.rewayahId == rewayatId)
                }
                .map(\.surahId)
        )
    }
}

// MARK: - Download All

/// What the reciter page tells the user about Download all.
enum ReciterDownloadResult: Equatable {
    case alreadyDownloaded
    case stopped(downloaded: Int)
    case finished(downloaded: Int, failed: Int)
    case complete
}

/// The surahs one tap on Download all started.
struct ReciterDownloadBatch {
    var taskIds: Set<String> = []
    var failedToStart = 0
    var isStopped = false

    /// Share of this batch that is done. Surahs that were on disk before it do not count, as in RN.
    func progress(in tasks: [String: DownloadStatusModel]) -> Double {
        let total = taskIds.count + failedToStart
        guard total > 0 else { return 1 }
        let done = taskIds.reduce(Double(failedToStart)) { sum, taskId in
            guard let task = tasks[taskId], !task.state.isTerminal else { return sum + 1 }
            return sum + task.progress
        }
        return min(1, done / Double(total))
    }

    func isFinished(in tasks: [String: DownloadStatusModel]) -> Bool {
        isStopped || taskIds.allSatisfy { tasks[$0]?.state.isTerminal ?? true }
    }

    func result(in tasks: [String: DownloadStatusModel]) -> ReciterDownloadResult? {
        let states = taskIds.compactMap { tasks[$0]?.state }
        let downloaded = states.filter { $0 == .completed }.count
        if isStopped {
            return .stopped(downloaded: downloaded)
        }
        let failed = failedToStart + states.filter { $0 == .failed || $0 == .cancelled }.count
        if failed > 0 {
            return .finished(downloaded: downloaded, failed: failed)
        }
        return downloaded > 0 ? .complete : nil
    }
}

/// Follows the downloads started on reciter pages. Shared, because they go on after the page closes.
@MainActor
@Observable
final class ReciterDownloadTracker {
    struct Key: Hashable {
        let reciterId: String
        let rewayatId: String
    }

    struct Summary: Equatable {
        let id = UUID()
        let reciterId: String
        let result: ReciterDownloadResult
    }

    static let shared = ReciterDownloadTracker(network: NetworkStatusMonitor())

    private(set) var batches: [Key: ReciterDownloadBatch] = [:]
    /// Result of the Download all that ended last.
    private(set) var lastSummary: Summary?

    @ObservationIgnored private var singles: [String: @MainActor (_ isOffline: Bool) -> Void] = [:]
    @ObservationIgnored private weak var executor: BayaanDownloadExecutor?
    @ObservationIgnored private var isObserving = false
    @ObservationIgnored private let network: NetworkStatusMonitor

    init(network: NetworkStatusMonitor) {
        self.network = network
    }

    /// Starts one surah and calls `onFailure` once if it cannot be fetched. An offline transfer would
    /// wait at 0% without an error, so it is not started.
    func startSurah(
        executor: BayaanDownloadExecutor,
        onFailure: @escaping @MainActor (_ isOffline: Bool) -> Void,
        download: () throws -> DownloadPlanModel
    ) {
        guard network.isConnected else {
            onFailure(true)
            return
        }
        self.executor = executor
        do {
            for spec in try download().specs {
                singles[spec.taskId] = onFailure
            }
        } catch {
            onFailure((error as? BayaanDownloadExecutor.ExecutorError) == .offline)
        }
        update()
    }

    func startBatch(
        _ key: Key,
        surahs: [UInt16],
        executor: BayaanDownloadExecutor,
        download: (UInt16) throws -> DownloadPlanModel
    ) {
        guard !surahs.isEmpty, batches[key] == nil else { return }
        guard network.isConnected else {
            lastSummary = Summary(
                reciterId: key.reciterId,
                result: .finished(downloaded: 0, failed: surahs.count)
            )
            return
        }
        self.executor = executor
        var batch = ReciterDownloadBatch()
        for surah in surahs {
            do {
                batch.taskIds.formUnion(try download(surah).specs.map(\.taskId))
            } catch {
                batch.failedToStart += 1
            }
        }
        batches[key] = batch
        update()
    }

    /// Stops the batch of `key` and nothing else. Returns `false` when there is none.
    func stopBatch(_ key: Key) -> Bool {
        guard let batch = batches[key] else { return false }
        batches[key]?.isStopped = true
        if let executor {
            let unfinished = batch.taskIds.compactMap { executor.tasks[$0] }.filter { !$0.state.isTerminal }
            // Waiting surahs first, or each free slot would start one more of them.
            for task in unfinished.filter({ $0.state == .pending }) + unfinished.filter({ $0.state != .pending }) {
                executor.cancel(taskId: task.taskId)
            }
        }
        update()
        return true
    }

    private func update() {
        let tasks = executor?.tasks ?? [:]
        for (taskId, onFailure) in singles {
            let state = tasks[taskId]?.state
            guard state?.isTerminal ?? true else { continue }
            singles.removeValue(forKey: taskId)
            if state == .failed {
                onFailure(!network.isConnected)
            }
        }
        for (key, batch) in batches where batch.isFinished(in: tasks) {
            batches.removeValue(forKey: key)
            if let result = batch.result(in: tasks) {
                lastSummary = Summary(reciterId: key.reciterId, result: result)
            }
        }
        observeTasks()
    }

    private func observeTasks() {
        guard !isObserving, let executor, !(singles.isEmpty && batches.isEmpty) else { return }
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

// MARK: - Result Alert

struct ReciterDownloadResultModifier: ViewModifier {
    @Environment(\.bayaanLanguage) private var language

    let engine: any BayaanEngineProtocol
    let reciterId: String
    let reciterName: String
    @Binding var isPageVisible: Bool
    @Binding var result: ReciterDownloadResult?

    func body(content: Content) -> some View {
        content
            .onAppear { isPageVisible = true }
            .onDisappear { isPageVisible = false }
            .onChange(of: ReciterDownloadTracker.shared.lastSummary) { _, summary in
                guard isPageVisible, let summary, summary.reciterId == reciterId else { return }
                result = summary.result
            }
            .alert(
                result.map { ReciterDownloadText.title($0, engine: engine, language: language) } ?? "",
                isPresented: isPresented,
                presenting: result
            ) { _ in
                Button(okLabel, role: .cancel) {}
            } message: { result in
                Text(
                    ReciterDownloadText.message(
                        result,
                        reciterName: reciterName,
                        engine: engine,
                        language: language
                    )
                )
            }
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { result != nil },
            set: { if !$0 { result = nil } }
        )
    }

    private var okLabel: String {
        BayaanLocalizedText.t(engine, "common:actions.ok", language: language, en: "OK", ar: "حسنًا")
    }
}

// MARK: - Text

enum ReciterDownloadText {
    private static let prefix = "player:reciterProfile.downloadAll."

    static func title(
        _ result: ReciterDownloadResult,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        let (key, en, ar): (String, String, String) = switch result {
        case .alreadyDownloaded: ("alreadyTitle", "Already Downloaded", "تم التنزيل مسبقًا")
        case .stopped: ("stoppedTitle", "Download Stopped", "توقّف التنزيل")
        case .finished: ("finishedTitle", "Download Finished", "انتهى التنزيل")
        case .complete: ("completeTitle", "Download Complete", "اكتمل التنزيل")
        }
        return BayaanLocalizedText.t(engine, prefix + key, language: language, en: en, ar: ar)
    }

    static func message(
        _ result: ReciterDownloadResult,
        reciterName: String,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        switch result {
        case .alreadyDownloaded:
            return BayaanLocalizedText.t(
                engine,
                prefix + "alreadyMessage",
                language: language,
                en: "Every surah shown is already downloaded for this rewayah.",
                ar: "جميع السور المعروضة منزَّلة بالفعل لهذه الرواية."
            )
        case let .stopped(downloaded):
            return BayaanPlayerStudyL10n.tPlural(
                prefix + "stoppedMessage",
                count: downloaded,
                engine: engine,
                language: language,
                enOne: "Downloaded {{count}} surah before stopping.",
                enOther: "Downloaded {{count}} surahs before stopping.",
                arZero: "لم تُنزَّل أي سورة قبل التوقف.",
                arOne: "نُزِّلت سورة واحدة قبل التوقف.",
                arTwo: "نُزِّلت سورتان قبل التوقف.",
                arFew: "نُزِّلت {{count}} سور قبل التوقف.",
                arOther: "نُزِّلت {{count}} سورة قبل التوقف."
            )
        case let .finished(downloaded, failed):
            return BayaanPlayerStudyL10n.tWith(
                prefix + "finishedMessage",
                params: [
                    TranslationParam(key: "downloaded", value: "\(downloaded)"),
                    TranslationParam(key: "failed", value: "\(failed)"),
                ],
                engine: engine,
                language: language,
                en: "{{downloaded}} downloaded, {{failed}} failed. Tap again to retry the rest.",
                ar: "نجح تنزيل {{downloaded}} وتعذّر تنزيل {{failed}}. اضغط مجددًا لإعادة محاولة الباقي."
            )
        case .complete:
            return BayaanPlayerStudyL10n.tWith(
                prefix + "completeMessage",
                params: [TranslationParam(key: "reciter", value: reciterName)],
                engine: engine,
                language: language,
                en: "All surahs for {{reciter}} are now available offline.",
                ar: "جميع سور {{reciter}} متاحة الآن دون اتصال."
            )
        }
    }

    /// The notice for a surah picked on its own (RN `downloadFailedToast.ts`).
    static func failureNotice(
        surah: SurahMeta,
        isOffline: Bool,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> AudioNoticeModel {
        let title = BayaanPlayerStudyL10n.tWith(
            "sheets:options.downloadFailedTitle",
            params: [
                TranslationParam(key: "surah", value: M5Formatting.surahDisplayName(surah, language: language))
            ],
            engine: engine,
            language: language,
            en: "Couldn't download {{surah}}",
            ar: "تعذّر تنزيل سورة {{surah}}"
        )
        let message = isOffline
            ? BayaanLocalizedText.t(
                engine,
                "sheets:options.downloadOfflineHint",
                language: language,
                en: "You're offline. Connect to the internet and try again.",
                ar: "لا يوجد اتصال بالإنترنت. اتصل بالإنترنت ثم حاول مرة أخرى."
            )
            : BayaanLocalizedText.t(
                engine,
                "sheets:options.downloadFailedHint",
                language: language,
                en: "Check your internet connection and try again.",
                ar: "يُرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى."
            )
        let stamp = Int64(Date().timeIntervalSince1970 * 1000)
        return AudioNoticeModel(
            kind: .mushafUntrackedSurah,
            preset: .error,
            title: title,
            message: message,
            surah: surah.id,
            dedupeKey: "download-failed|\(surah.id)|\(stamp)"
        )
    }
}
