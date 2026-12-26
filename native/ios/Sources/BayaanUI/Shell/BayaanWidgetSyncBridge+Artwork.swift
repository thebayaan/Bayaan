import BayaanCoreModels
import Foundation
#if os(iOS) && canImport(UIKit)
import UIKit
#endif

extension BayaanWidgetSyncBridge {
    // MARK: - Widget Artwork Cache (300x300 JPEG 0.85 Aspect-Fill Center Crop)

    private struct ArtworkPrefetchJob: Sendable {
        let filename: String
        let url: URL
    }

    private struct ArtworkPrefetchPlan: Sendable {
        let artworkDir: URL
        let wroteLocalArtwork: Bool
        let remoteJobs: [ArtworkPrefetchJob]
    }

    /// Scans `<AppGroup>/widgets/artwork/` for cached `surah-<id>.jpg` and `reciter-<id>.jpg`
    /// files so Rust `buildWidgetSnapshotWithOptions` emits live `artworkFile` references (`M9-M2`).
    public func scanCachedArtwork(in widgetsDir: URL?) -> (surahIds: [UInt16], reciterIds: [String]) {
        Self.scanCachedArtworkOffMain(in: widgetsDir)
    }

    nonisolated static func scanCachedArtworkOffMain(in widgetsDir: URL?) -> (surahIds: [UInt16], reciterIds: [String]) {
        guard let widgetsDir else { return ([], []) }
        let artworkDir = widgetsDir.appendingPathComponent(BayaanWidgetAppGroup.artworkSubdirectory, isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: artworkDir.path) else {
            return ([], [])
        }
        var surahIds: Set<UInt16> = []
        var reciterIds: Set<String> = []
        for file in files where file.hasSuffix(".jpg") {
            let stem = String(file.dropLast(4))
            if stem.hasPrefix("surah-"), let id = UInt16(stem.dropFirst(6)), (1...114).contains(id) {
                surahIds.insert(id)
            } else if stem.hasPrefix("reciter-") {
                let reciterId = String(stem.dropFirst(8))
                if !reciterId.isEmpty {
                    reciterIds.insert(reciterId)
                }
            }
        }
        return (surahIds.sorted(), reciterIds.sorted())
    }

    /// Widgets that show artwork which the snapshot does not reference (`ARTWORK_KINDS` in
    /// `syncWidgets.ts` and `syncContentWidgets.ts`). The others reload when their `artworkFile` appears.
    private static let artworkKinds: [WidgetKindModel] = [
        .quickSurah, .pinnedReciter, .continueReading, .libraryShelf, .reciterSpotlight, .bayaanNow,
    ]

    /// Cards and photos of everything the widgets list: `artworkJobs` in `syncWidgets.ts` and
    /// `contentArtworkJobs` in `syncContentWidgets.ts`.
    nonisolated static func artworkTargets(
        in bundle: CompleteWidgetBundleModel
    ) -> (surahIds: Set<UInt16>, reciterIds: Set<String>) {
        let snapshot = bundle.snapshot
        let nowPlaying = snapshot.nowPlaying.map { [$0.track] } ?? []
        let tracks = (nowPlaying + snapshot.upNext + snapshot.recent).filter { !$0.isUserUpload }
        let shelfItems = bundle.content.downloads + bundle.content.playlists.flatMap(\.items)

        var surahIds = Set(tracks.map(\.surahId))
        surahIds.formUnion(shelfItems.map(\.surahId))
        var reciterIds = Set(tracks.map(\.reciterId))
        reciterIds.formUnion(bundle.content.spotlight.map(\.id))
        if let defaultReciter = snapshot.defaultReciter {
            reciterIds.insert(defaultReciter.id)
        }
        return (
            surahIds.filter { (1...114).contains($0) },
            reciterIds.filter { !$0.isEmpty }
        )
    }

    /// Reads `widgets.artworkRequests` JSON string via Rust `widgetParseArtworkRequests`, combines
    /// with default surahs (`[1, 18, 36, 56, 67]`) and active snapshot tracks, and caches missing
    /// 300×300 JPEG (0.85) artwork files into `<AppGroup>/widgets/artwork/` strictly off `@MainActor`.
    public func prefetchPendingArtwork() {
        #if os(iOS) && canImport(UIKit)
        let engineRef = self.engine
        let suiteName = self.appGroupSuiteName
        let overrideContainer = self.overrideContainerURL
        let lastListenedSurah = self.lastBuiltSnapshot?.lastListened?.surahNumber
        let currentTrackSurah = self.player?.playbackState.currentTrack?.surah
        let lastListenedReciter = self.lastBuiltSnapshot?.lastListened?.reciterId
        let activeTrackReciter = self.player?.playbackState.currentTrack?.reciterId
        let listed = self.lastBuiltSnapshot?.bundle.map { Self.artworkTargets(in: $0) }

        artworkPrefetchTask?.cancel()
        artworkPrefetchTask = Task { @MainActor [weak self] in
            let plan: ArtworkPrefetchPlan? = await Task.detached(priority: .utility) {
                let rawJson: String = Self.runWithQueueLockOffMainSync(
                    suiteName: suiteName,
                    overrideContainerURL: overrideContainer,
                    maxWaitMs: 200
                ) {
                    guard let defaults = UserDefaults(suiteName: suiteName) else { return "{}" }
                    return defaults.string(forKey: BayaanWidgetAppGroup.artworkRequestsKey) ?? "{}"
                } ?? "{}"

                let parsedRequests = engineRef.widgetParseArtworkRequests(rawJson: rawJson)
                guard let dir = Self.resolveWidgetsDirectory(
                    suiteName: suiteName,
                    overrideContainerURL: overrideContainer
                ) else { return nil }
                let artworkDir = dir.appendingPathComponent(
                    BayaanWidgetAppGroup.artworkSubdirectory,
                    isDirectory: true
                )
                try? FileManager.default.createDirectory(at: artworkDir, withIntermediateDirectories: true)

                var targetSurahs = Set(engineRef.widgetDefaultArtworkSurahIds())
                targetSurahs.formUnion(parsedRequests.surahIds)
                targetSurahs.formUnion(listed?.surahIds ?? [])
                if let lastSurah = lastListenedSurah, (1...114).contains(lastSurah) {
                    targetSurahs.insert(lastSurah)
                }
                if let currentSurah = currentTrackSurah, (1...114).contains(currentSurah) {
                    targetSurahs.insert(currentSurah)
                }

                var targetReciters = Set(parsedRequests.reciterIds)
                targetReciters.formUnion(listed?.reciterIds ?? [])
                if let lastReciter = lastListenedReciter, !lastReciter.isEmpty {
                    targetReciters.insert(lastReciter)
                }
                if let activeReciter = activeTrackReciter, !activeReciter.isEmpty {
                    targetReciters.insert(activeReciter)
                }
                if let defaultReciter = (try? engineRef.getAppSettings())?.defaultReciterId,
                   !defaultReciter.isEmpty
                {
                    targetReciters.insert(defaultReciter)
                }

                var jobs: [ArtworkPrefetchJob] = []
                var wroteLocalArtwork = false
                let fm = FileManager.default

                for surahId in targetSurahs.sorted() {
                    let filename = engineRef.widgetSurahArtworkFilename(surahId: surahId)
                    let targetFile = artworkDir.appendingPathComponent(filename)
                    guard !fm.fileExists(atPath: targetFile.path) else { continue }
                    if let urlStr = engineRef.carBuildSurahArtworkUrl(baseOverride: nil, surahId: surahId),
                       let url = URL(string: urlStr)
                    {
                        jobs.append(ArtworkPrefetchJob(filename: filename, url: url))
                    }
                }

                for reciterId in targetReciters.sorted() {
                    let filename = engineRef.widgetReciterArtworkFilename(reciterId: reciterId)
                    let targetFile = artworkDir.appendingPathComponent(filename)
                    guard !fm.fileExists(atPath: targetFile.path) else { continue }
                    guard let reciter = try? engineRef.reciter(id: reciterId) else { continue }

                    // Fast offline path: decode, crop, JPEG-encode, and atomically write off-main.
                    if let bundled = BayaanAssetResolver.shared.reciterPortraitImage(
                        slug: reciter.slug,
                        id: reciter.id,
                        name: reciter.name,
                        maxPixelSize: 300
                    ),
                       let jpeg = Self.aspectFillJPEG300(bundled)
                    {
                        if (try? jpeg.write(to: targetFile, options: .atomic)) != nil {
                            wroteLocalArtwork = true
                            continue
                        }
                    }

                    if let rawUrl = reciter.imageUrl,
                       !rawUrl.hasPrefix("data:"),
                       let url = URL(string: rawUrl)
                    {
                        jobs.append(ArtworkPrefetchJob(filename: filename, url: url))
                    }
                }

                return ArtworkPrefetchPlan(
                    artworkDir: artworkDir,
                    wroteLocalArtwork: wroteLocalArtwork,
                    remoteJobs: jobs
                )
            }.value

            guard let self, let plan else { return }

            // Even when cancelled: the newer prefetch finds these files and reloads nothing for them.
            if plan.wroteLocalArtwork {
                self.scheduleSync(
                    changedKinds: Self.artworkKinds,
                    delayMilliseconds: 100
                )
            }
            guard !Task.isCancelled else { return }

            let now = Date()
            for job in plan.remoteJobs {
                let urlKey = job.url.absoluteString
                if let failedAt = self.artworkFailures[urlKey],
                   now.timeIntervalSince(failedAt) < Self.artworkRetryBackoffSeconds
                {
                    continue
                }
                guard !self.artworkInFlight.contains(urlKey) else { continue }
                self.artworkInFlight.insert(urlKey)
                let targetFile = plan.artworkDir.appendingPathComponent(job.filename)
                let requestURL = job.url

                Task { @MainActor [weak self] in
                    let succeeded: Bool = await Task.detached(priority: .utility) {
                        guard let (data, response) = try? await URLSession.shared.data(from: requestURL),
                              let http = response as? HTTPURLResponse,
                              (200 ... 299).contains(http.statusCode),
                              let image = UIImage(data: data),
                              let cropped = Self.aspectFillJPEG300(image)
                        else { return false }
                        return (try? cropped.write(to: targetFile, options: .atomic)) != nil
                    }.value

                    guard let self else { return }
                    self.artworkInFlight.remove(urlKey)
                    if succeeded {
                        self.artworkFailures.removeValue(forKey: urlKey)
                        self.hasDownloadedArtwork = true
                    } else {
                        self.artworkFailures[urlKey] = Date()
                    }
                    // One rebuild and reload for the whole batch, not one for each file.
                    if self.artworkInFlight.isEmpty, self.hasDownloadedArtwork {
                        self.hasDownloadedArtwork = false
                        self.scheduleSync(
                            changedKinds: Self.artworkKinds,
                            delayMilliseconds: 150
                        )
                    }
                }
            }
        }
        #endif
    }

    #if os(iOS) && canImport(UIKit)
    private nonisolated static func aspectFillJPEG300(_ image: UIImage) -> Data? {
        let targetSize = CGSize(width: 300, height: 300)
        let scale = max(targetSize.width / max(1, image.size.width), targetSize.height / max(1, image.size.height))
        let scaledSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = CGPoint(
            x: (targetSize.width - scaledSize.width) / 2.0,
            y: (targetSize.height - scaledSize.height) / 2.0
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: origin, size: scaledSize))
        }
        return rendered.jpegData(compressionQuality: 0.85)
    }
    #endif
}
