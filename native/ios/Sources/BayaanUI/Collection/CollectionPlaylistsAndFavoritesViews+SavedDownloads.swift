// @ai-generated
import BayaanCoreModels
import SwiftUI

// MARK: - Now Playing

@MainActor
enum SavedRowPlayback {
    /// True when the main player's current track is this catalogue row (`TrackItem.tsx`
    /// `isCurrentTrack`). A side without a rewayah means the one the reciter's row plays.
    static func isCurrent(
        surah: UInt16,
        reciterId: String,
        rewayatId: String?,
        reciter: CatalogReciter?,
        track: AudioTrack?
    ) -> Bool {
        guard let track,
              track.source == .main,
              !track.id.hasPrefix("upload-"),
              track.surah == surah,
              track.reciterId == reciterId
        else { return false }
        func resolved(_ id: String?) -> String {
            reciter.flatMap { UserCollectionStore.playableStream(in: $0, rewayatId: id, surah: surah)?.id }
                ?? id ?? ""
        }
        return resolved(rewayatId) == resolved(track.rewayahId)
    }
}

// MARK: - Single Surah

/// Downloads the surah of one row. A failure gives the same notice as on the reciter page, through
/// the same tracker, so a surah started in both places is reported once.
@MainActor
func startSavedRowDownload(
    _ recitation: SavedRecitation,
    surah: SurahMeta?,
    executor: BayaanDownloadExecutor,
    player: BayaanAudioPlayer,
    engine: any BayaanEngineProtocol,
    language: LanguageCode
) {
    ReciterDownloadTracker.shared.startSurah(
        executor: executor,
        onFailure: { isOffline in
            guard let surah else { return }
            player.postNotice(
                ReciterDownloadText.failureNotice(
                    surah: surah,
                    isOffline: isOffline,
                    engine: engine,
                    language: language
                )
            )
        },
        download: {
            try executor.downloadSurah(
                reciterId: recitation.reciterId,
                rewayatId: recitation.rewayatId,
                surah: recitation.surah
            )
        }
    )
}

// MARK: - Batch Option

extension SavedDownloadState {
    var isDownloadDisabled: Bool { self != .available }

    var systemImage: String {
        self == .downloaded ? "checkmark.circle" : "arrow.down.circle"
    }

    @MainActor
    func playlistLabel(engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
        switch self {
        case .downloading:
            Self.downloadingLabel(engine: engine, language: language)
        case .downloaded:
            CollectionCategoryKind.t(
                engine,
                "sheets:options.downloaded",
                fallback: "Downloaded",
                arFallback: "تم التنزيل",
                language: language
            )
        case .nothingToDownload, .available:
            CollectionCategoryKind.t(
                engine,
                "sheets:playlistContext.download",
                fallback: "Download Playlist",
                arFallback: "تنزيل قائمة التشغيل",
                language: language
            )
        }
    }

    @MainActor
    func lovedLabel(engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
        switch self {
        case .downloading:
            Self.downloadingLabel(engine: engine, language: language)
        case .downloaded:
            CollectionCategoryKind.t(
                engine,
                "collection:lovedScreen.allDownloaded",
                fallback: "All Downloaded",
                arFallback: "تم تنزيل الكل",
                language: language
            )
        case .nothingToDownload, .available:
            CollectionCategoryKind.t(
                engine,
                "collection:lovedScreen.downloadAll",
                fallback: "Download All",
                arFallback: "تنزيل الكل",
                language: language
            )
        }
    }

    @MainActor
    private static func downloadingLabel(engine: any BayaanEngineProtocol, language: LanguageCode) -> String {
        CollectionCategoryKind.t(
            engine,
            "common:status.downloading",
            fallback: "Downloading...",
            arFallback: "جارٍ التنزيل...",
            language: language
        )
    }
}

// MARK: - Playlist Progress

/// The progress of one playlist download with its Cancel button. A view of its own, so that a
/// progress tick does not redraw the screen around it.
struct PlaylistDownloadBanner: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let playlistId: String
    /// Set on the playlists screen, where the banner has to name its playlist.
    var playlistName: String?
    let engine: any BayaanEngineProtocol
    let collectionStore: UserCollectionStore
    let downloadExecutor: BayaanDownloadExecutor

    var body: some View {
        if let batch = collectionStore.savedDownloads.batches[.playlist(id: playlistId)], batch.total > 0 {
            banner(done: batch.finishedCount(in: downloadExecutor.tasks), total: batch.total)
        }
    }

    private func banner(done: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
            HStack(spacing: BayaanScale.ms(10)) {
                if playlistName != nil {
                    ProgressView()
                        .tint(theme.text)
                }
                Text(verbatim: title(done: done, total: total))
                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .lineLimit(playlistName == nil ? nil : 1)
                Spacer()
                cancelButton
            }
            if playlistName == nil {
                ProgressView(value: Double(done), total: Double(total))
                    .tint(theme.text)
            }
        }
        .padding(BayaanScale.ms(12))
        .background(
            theme.text.opacity(0.04),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
        )
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.bottom, BayaanScale.ms(playlistName == nil ? 12 : 8))
    }

    private var cancelButton: some View {
        Button(
            CollectionCategoryKind.t(
                engine,
                "common:actions.cancel",
                fallback: "Cancel",
                arFallback: "إلغاء",
                language: language
            )
        ) {
            collectionStore.savedDownloads.stop(.playlist(id: playlistId))
        }
        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
        .foregroundStyle(theme.error)
    }

    private func title(done: Int, total: Int) -> String {
        let progress = CollectionCategoryKind.tPlural(
            engine,
            "sheets:playlistContext.itemsProgress",
            count: total,
            params: [
                TranslationParam(key: "current", value: engine.formatNumber(Int64(done))),
                TranslationParam(key: "count", value: engine.formatNumber(Int64(total))),
            ],
            fallback: "{{current}} of {{count}} items",
            arFallback: "{{current}} من {{count}} عناصر",
            language: language
        )
        if let playlistName {
            return "\(playlistName): \(progress)"
        }
        let downloading = CollectionCategoryKind.t(
            engine,
            "sheets:playlistContext.downloadingPlaylist",
            fallback: "Downloading playlist...",
            arFallback: "جارٍ تنزيل قائمة التشغيل...",
            language: language
        )
        return "\(downloading) \(progress)"
    }
}

// MARK: - Batch Result Alert

/// Says how a batch ended, while the screen that shows its source is visible (as in RN).
struct SavedDownloadResultModifier: ViewModifier {
    struct Message: Equatable {
        let title: String
        let text: String
    }

    @Environment(\.bayaanLanguage) private var language

    let engine: any BayaanEngineProtocol
    let collectionStore: UserCollectionStore
    let shows: (SavedDownloadSource) -> Bool

    @State private var isScreenVisible = false
    @State private var message: Message?

    init(
        engine: any BayaanEngineProtocol,
        collectionStore: UserCollectionStore,
        shows: @escaping (SavedDownloadSource) -> Bool
    ) {
        self.engine = engine
        self.collectionStore = collectionStore
        self.shows = shows
    }

    func body(content: Content) -> some View {
        content
            .onAppear {
                isScreenVisible = true
                // Its network monitor needs a moment to learn that the device is offline.
                _ = ReciterDownloadTracker.shared
            }
            .onDisappear { isScreenVisible = false }
            .onChange(of: collectionStore.savedDownloads.lastSummary) { _, summary in
                guard isScreenVisible, let summary, shows(summary.source) else { return }
                present(summary)
            }
            .alert(
                message?.title ?? "",
                isPresented: isPresented,
                presenting: message
            ) { _ in
                Button(okLabel, role: .cancel) {}
            } message: { message in
                Text(verbatim: message.text)
            }
    }

    private func present(_ summary: SavedDownloads.Summary) {
        guard let next = SavedDownloadText.message(
            summary,
            playlists: collectionStore.playlists,
            engine: engine,
            language: language
        ) else { return }
        Task { @MainActor in
            await ReciterOptionsSheetCloser.waitUntilClosed()
            guard isScreenVisible else { return }
            message = next
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )
    }

    private var okLabel: String {
        CollectionCategoryKind.t(
            engine,
            "common:actions.ok",
            fallback: "OK",
            arFallback: "حسنًا",
            language: language
        )
    }
}

@MainActor
enum SavedDownloadText {
    /// `nil` when the playlist was deleted meanwhile.
    static func message(
        _ summary: SavedDownloads.Summary,
        playlists: [UserPlaylist],
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> SavedDownloadResultModifier.Message? {
        switch summary.source {
        case .loved:
            return loved(summary.result, engine: engine, language: language)
        case let .playlist(id):
            guard let name = playlists.first(where: { $0.id == id })?.name else { return nil }
            return playlist(summary.result, name: name, engine: engine, language: language)
        }
    }

    private static func loved(
        _ result: SavedDownloadResult,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> SavedDownloadResultModifier.Message {
        func t(_ key: String, _ en: String, _ ar: String) -> String {
            CollectionCategoryKind.t(
                engine,
                "collection:lovedScreen.\(key)",
                fallback: en,
                arFallback: ar,
                language: language
            )
        }
        switch result {
        case .alreadyDownloaded:
            return .init(
                title: t("alreadyDownloadedTitle", "Already Downloaded", "منزّلة مسبقًا"),
                text: t(
                    "alreadyDownloadedMessage",
                    "All loved surahs are already downloaded.",
                    "جميع السور المحبّبة منزّلة مسبقًا."
                )
            )
        case .complete:
            return .init(
                title: t("downloadCompleteTitle", "Download Complete", "اكتمل التنزيل"),
                text: t(
                    "downloadCompleteMessage",
                    "All loved surahs have been downloaded.",
                    "تم تنزيل جميع السور المحبّبة."
                )
            )
        case let .partial(downloaded, failed):
            return .init(
                title: t("downloadPartialTitle", "Download Finished", "انتهى التنزيل"),
                text: CollectionCategoryKind.tWith(
                    engine,
                    "collection:lovedScreen.downloadPartialMessage",
                    params: [
                        TranslationParam(key: "downloaded", value: "\(downloaded)"),
                        TranslationParam(key: "failed", value: "\(failed)"),
                    ],
                    fallback: "Downloaded: {{downloaded}}. Failed: {{failed}}. Choose Download All again to retry the rest.",
                    arFallback: "تم تنزيل: {{downloaded}}. تعذّر تنزيل: {{failed}}. اختر «تنزيل الكل» مرة أخرى لإعادة المحاولة للباقي.",
                    language: language
                )
            )
        case .failed:
            return .init(
                title: t("downloadErrorTitle", "Download Error", "خطأ في التنزيل"),
                text: t(
                    "downloadFailedMessage",
                    "None of the surahs could be downloaded. Check your connection and try again.",
                    "تعذّر تنزيل أي سورة. تحقّق من اتصالك بالإنترنت ثم حاول مرة أخرى."
                )
            )
        }
    }

    private static func playlist(
        _ result: SavedDownloadResult,
        name: String,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> SavedDownloadResultModifier.Message {
        func t(_ key: String, _ en: String, _ ar: String) -> String {
            CollectionCategoryKind.t(engine, "sheets:\(key)", fallback: en, arFallback: ar, language: language)
        }
        switch result {
        case .alreadyDownloaded:
            return .init(
                title: t("playlistContext.alreadyDownloadedTitle", "Already Downloaded", "منزّلة مسبقًا"),
                text: t(
                    "playlistContext.alreadyDownloadedMessage",
                    "All items in this playlist are already downloaded.",
                    "جميع عناصر قائمة التشغيل هذه منزّلة مسبقًا."
                )
            )
        case let .complete(downloaded):
            return .init(
                title: t("playlistContext.completeTitle", "Download Complete", "اكتمل التنزيل"),
                text: CollectionCategoryKind.tPlural(
                    engine,
                    "sheets:playlistContext.completeMessage",
                    count: downloaded,
                    params: [TranslationParam(key: "name", value: name)],
                    fallback: "Successfully downloaded {{count}} items from \"{{name}}\".",
                    arFallback: "تم تنزيل {{count}} عنصر من «{{name}}» بنجاح.",
                    language: language
                )
            )
        case let .partial(downloaded, failed):
            return .init(
                title: t("playlistContext.partialTitle", "Download Incomplete", "لم يكتمل التنزيل"),
                text: CollectionCategoryKind.tWith(
                    engine,
                    "sheets:playlistContext.partialMessage",
                    params: [
                        TranslationParam(key: "downloaded", value: "\(downloaded)"),
                        TranslationParam(key: "total", value: "\(downloaded + failed)"),
                        TranslationParam(key: "name", value: name),
                    ],
                    fallback: "Downloaded {{downloaded}} of {{total}} from \"{{name}}\". Try again to download the rest.",
                    arFallback: "تم تنزيل {{downloaded}} من أصل {{total}} من «{{name}}». حاول مرة أخرى لتنزيل البقية.",
                    language: language
                )
            )
        case let .failed(isOffline):
            return .init(
                title: t("playlistContext.failedTitle", "Download Failed", "فشل التنزيل"),
                text: isOffline
                    ? t(
                        "options.downloadOfflineHint",
                        "You're offline. Connect to the internet and try again.",
                        "لا يوجد اتصال بالإنترنت. اتصل بالإنترنت ثم حاول مرة أخرى."
                    )
                    : t(
                        "playlistContext.failedMessage",
                        "An error occurred while downloading the playlist. Please try again.",
                        "حدث خطأ أثناء تنزيل قائمة التشغيل. يرجى المحاولة مرة أخرى."
                    )
            )
        }
    }
}
