import BayaanCoreModels
import SwiftUI

// MARK: - Now Playing

enum DownloadRowPlayback {
    /// True when the main player's current track is this download (`TrackItem.tsx` `isCurrentTrack`).
    /// A side without a rewayah means the reciter's first one. An upload is never the download.
    static func isCurrent(
        _ download: DownloadedSurahModel,
        track: AudioTrack?,
        firstRewayatId: String?
    ) -> Bool {
        guard let track,
              track.source == .main,
              !track.id.hasPrefix("upload-"),
              track.surah == download.surahNumber,
              track.reciterId == download.reciterId
        else { return false }
        func resolved(_ rewayatId: String?) -> String {
            guard let rewayatId, !rewayatId.isEmpty else { return firstRewayatId ?? "" }
            return rewayatId
        }
        return resolved(download.rewayatId) == resolved(track.rewayahId)
    }

    /// The rewayah a download plays. Saved without one, it holds the reciter's first; passed on as
    /// none, the player would name it Hafs.
    static func rewayahId(of download: DownloadedSurahModel, reciter: CatalogReciter?) -> String? {
        download.rewayatId.isEmpty ? reciter?.rewayat.first?.id : download.rewayatId
    }
}

// MARK: - Reciter Group Press Zone

/// Opens the reciter on tap and the same options as the ••• button on long press.
struct DownloadsGroupOpenButton<Label: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private let menu: OptionsMenuModel
    private let onPhoneOptions: (() -> Void)?
    private let onOpen: () -> Void
    private let label: () -> Label

    @State private var didLongPress = false

    init(
        menu: OptionsMenuModel,
        onPhoneOptions: (() -> Void)?,
        onOpen: @escaping () -> Void,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.menu = menu
        self.onPhoneOptions = onPhoneOptions
        self.onOpen = onOpen
        self.label = label
    }

    var body: some View {
        let usesNativeMenu = BayaanOptionsMenuPlatform.prefersNativeMenu(
            horizontalSizeClass: horizontalSizeClass,
            trigger: .longPress
        )
        OptionsMenuView(
            model: menu,
            trigger: .longPress,
            onPhoneFallback: onPhoneOptions
        ) {
            Button {
                guard !didLongPress else { return }
                onOpen()
            } label: {
                label()
            }
            .buttonStyle(DownloadsGroupOpenButtonStyle(didLongPress: $didLongPress))
        }
        // A button still fires when a long press ends; a native context menu cancels it by itself.
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.40).onEnded { _ in didLongPress = true },
            including: usesNativeMenu ? .subviews : .all
        )
    }
}

/// Clears the long-press flag at each press and after each release, whether or not the button's action ran.
private struct DownloadsGroupOpenButtonStyle: ButtonStyle {
    @Binding var didLongPress: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onChange(of: configuration.isPressed) { _, isPressed in
                guard !isPressed else {
                    didLongPress = false
                    return
                }
                Task { @MainActor in didLongPress = false }
            }
    }
}

// MARK: - Running Downloads

/// What one running-download row shows. Byte counts are left out, so a row is redrawn only when its
/// text or bar changes.
struct DownloadTransferItem: Identifiable, Hashable, Sendable {
    let taskId: String
    let state: DownloadTaskState
    let percent: Int
    let surahNumber: UInt16?
    let reciterId: String?

    var id: String { taskId }

    init(task: DownloadStatusModel) {
        taskId = task.taskId
        state = task.state
        percent = Int((task.progress * 100).rounded())
        surahNumber = BayaanDownloadExecutor.surahNumber(fromSurahTask: task)
        reciterId = Self.reciterId(fromTaskId: task.taskId)
    }

    /// Surah audio still on its way, in a stable order.
    static func items(from tasks: some Sequence<DownloadStatusModel>) -> [DownloadTransferItem] {
        tasks
            .filter(isActiveSurahTransfer)
            .sorted { $0.taskId < $1.taskId }
            .map { DownloadTransferItem(task: $0) }
    }

    static func isActiveSurahTransfer(_ task: DownloadStatusModel) -> Bool {
        task.kind == .surahAudio && task.state != .completed && task.state != .cancelled
    }

    /// Task ids are `surah:<reciter>:<rewayah>:<nnn>`, without the rewayah when it is not known.
    static func reciterId(fromTaskId taskId: String) -> String? {
        let parts = taskId.split(separator: ":")
        guard parts.count >= 3, parts[0] == "surah" else { return nil }
        return String(parts[1])
    }
}

/// The running downloads as rows of the screen's lazy stack. Only this view reads the executor's tasks,
/// which change with every progress event.
struct DownloadTransfersSection: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let engine: any BayaanEngineProtocol
    let player: BayaanAudioPlayer
    let downloadExecutor: BayaanDownloadExecutor

    var body: some View {
        let items = DownloadTransferItem.items(from: downloadExecutor.tasks.values)
        if !items.isEmpty {
            sectionTitle
            ForEach(items) { item in
                DownloadTransferRow(
                    item: item,
                    language: language,
                    theme: theme,
                    engine: engine,
                    player: player,
                    downloadExecutor: downloadExecutor
                )
                .equatable()
            }
        }
    }

    private var sectionTitle: some View {
        Text(
            CollectionCategoryKind.t(
                engine,
                "common:status.downloading",
                fallback: "Downloading…",
                arFallback: "جارٍ التنزيل…",
                language: language
            )
        )
        .bayaanTextStyle(size: BayaanScale.ms(11), weight: .semibold, language: language, tracking: 0.8)
        .foregroundStyle(theme.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, BayaanScale.ms(18))
        .padding(.vertical, BayaanScale.ms(8))
        .accessibilityAddTraits(.isHeader)
    }
}

struct DownloadTransferRow: View, Equatable {
    let item: DownloadTransferItem
    let language: LanguageCode
    let theme: BayaanTheme
    let engine: any BayaanEngineProtocol
    let player: BayaanAudioPlayer
    let downloadExecutor: BayaanDownloadExecutor

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.item == rhs.item && lhs.language == rhs.language && lhs.theme == rhs.theme
    }

    var body: some View {
        let names = Self.names(for: item, engine: engine, language: language)
        HStack(spacing: BayaanScale.ms(8)) {
            details(title: names.title, reciter: names.reciter)
            controls(title: names.title)
        }
        .padding(.leading, BayaanScale.ms(14))
        .padding(.trailing, BayaanScale.ms(4))
        .padding(.vertical, BayaanScale.ms(10))
        .background(
            theme.text.opacity(0.04),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
        )
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.bottom, BayaanScale.ms(8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_download_transfer_\(item.taskId)")
    }

    private func details(title: String, reciter: String?) -> some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
            Text(title)
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                .foregroundStyle(theme.text)
                .lineLimit(1)

            if let reciter {
                Text(reciter)
                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
            }

            ProgressView(value: Double(item.percent) / 100)
                .tint(theme.text)
                .accessibilityHidden(true)

            Text("\(Self.stateLabel(item.state, engine: engine, language: language)) · \(percentText)")
                .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
                .foregroundStyle(theme.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func controls(title: String) -> some View {
        HStack(spacing: 0) {
            if item.state == .downloading {
                controlButton(
                    "pause.circle",
                    label: CollectionCategoryKind.t(
                        engine,
                        "common:actions.pause",
                        fallback: "Pause",
                        arFallback: "إيقاف مؤقت",
                        language: language
                    ),
                    title: title,
                    color: theme.text
                ) {
                    downloadExecutor.pause(taskId: item.taskId)
                }
            } else if item.state == .paused || item.state == .failed {
                controlButton(
                    "arrow.clockwise.circle",
                    label: resumeLabel,
                    title: title,
                    color: theme.text
                ) {
                    resumeOrExplain()
                }
            }

            controlButton(
                "xmark.circle",
                label: CollectionCategoryKind.t(
                    engine,
                    "common:actions.cancel",
                    fallback: "Cancel",
                    arFallback: "إلغاء",
                    language: language
                ),
                title: title,
                color: theme.textSecondary
            ) {
                downloadExecutor.cancel(taskId: item.taskId)
            }
        }
    }

    private func controlButton(
        _ systemImage: String,
        label: String,
        title: String,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: BayaanScale.ms(20)))
                .foregroundStyle(color)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(language == .ar ? "\(label)، \(title)" : "\(label), \(title)")
    }

    /// The executor does not start a failed download again offline, so say why.
    private func resumeOrExplain() {
        if item.state == .failed, !downloadExecutor.isConnected(),
           let surah = item.surahNumber.flatMap({ try? engine.surah(number: $0) })
        {
            player.postNotice(
                ReciterDownloadText.failureNotice(surah: surah, isOffline: true, engine: engine, language: language)
            )
        }
        downloadExecutor.resume(taskId: item.taskId)
    }

    private var resumeLabel: String {
        if item.state == .paused {
            return CollectionCategoryKind.t(
                engine,
                "player:adhkar.resume",
                fallback: "Resume",
                arFallback: "استئناف",
                language: language
            )
        }
        return CollectionCategoryKind.t(
            engine,
            "common:actions.tryAgain",
            fallback: "Try again",
            arFallback: "حاول مجددًا",
            language: language
        )
    }

    private var percentText: String {
        CollectionCategoryKind.tWith(
            engine,
            "sheets:percent",
            params: [TranslationParam(key: "value", value: "\(item.percent)")],
            fallback: "{{value}}%",
            arFallback: "{{value}}٪",
            language: language
        )
    }

    /// Never the file name, which is made of ids.
    static func names(
        for item: DownloadTransferItem,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> (title: String, reciter: String?) {
        let surahName = item.surahNumber
            .flatMap { try? engine.surah(number: $0) }
            .map { M5Formatting.surahDisplayName($0, language: language) }
        let reciterName = item.reciterId.flatMap { id in
            (try? engine.reciterDisplayName(reciterId: id, arabic: language == .ar))
                ?? (try? engine.reciter(id: id))?.name
        }
        let title = surahName ?? CollectionCategoryKind.t(
            engine,
            "common:terms.downloads",
            fallback: "Downloads",
            arFallback: "التنزيلات",
            language: language
        )
        return (title, reciterName)
    }

    static func stateLabel(
        _ state: DownloadTaskState,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        switch state {
        case .pending, .verifying:
            return CollectionCategoryKind.t(engine, "common:status.loading", fallback: "Loading…", arFallback: "جارٍ التحميل…", language: language)
        case .downloading:
            return CollectionCategoryKind.t(engine, "common:status.downloading", fallback: "Downloading…", arFallback: "جارٍ التنزيل…", language: language)
        case .paused:
            return CollectionCategoryKind.t(engine, "common:status.paused", fallback: "Paused", arFallback: "متوقف مؤقتًا", language: language)
        case .completed:
            return CollectionCategoryKind.t(engine, "common:status.downloaded", fallback: "Downloaded", arFallback: "تم التنزيل", language: language)
        case .failed:
            return CollectionCategoryKind.t(engine, "sheets:playlistContext.failedTitle", fallback: "Download Failed", arFallback: "فشل التنزيل", language: language)
        case .cancelled:
            return CollectionCategoryKind.t(engine, "common:actions.cancel", fallback: "Cancel", arFallback: "إلغاء", language: language)
        }
    }
}
