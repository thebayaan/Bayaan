import BayaanCoreModels
import SwiftUI

/// Drag-reorderable playback queue sheet matching `QueuePane.tsx` & `QueueList.tsx`:
/// Up Next header with Repeat, Shuffle Up Next, and Clear chips; Now Playing row;
/// drag-reorderable Up Next rows with swipe delete & `•••` menu; collapsible Played section.
public struct QueueSheet: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let player: BayaanAudioPlayer
    public let onGoToReciter: ((String) -> Void)?

    public init(
        player: BayaanAudioPlayer,
        onGoToReciter: ((String) -> Void)? = nil
    ) {
        self.player = player
        self.onGoToReciter = onGoToReciter
    }

    public var body: some View {
        let engineRef = player.ambientMixer.localizationEngine
        let upNextCount = max(0, player.queueTracks.count - Int(player.playbackState.queueIndex) - 1)
        let totalLabel = BayaanPlayerStudyL10n.tPlural(
            "common:counts.tracks",
            count: player.queueTracks.count,
            engine: engineRef,
            language: language,
            enOne: "{{count}} track",
            enOther: "{{count}} tracks",
            arZero: "لا توجد مقاطع",
            arOne: "مقطع واحد",
            arTwo: "مقطعان",
            arFew: "{{count}} مقاطع",
            arMany: "{{count}} مقطعًا",
            arOther: "{{count}} مقطع"
        )
        let upNextTitle = BayaanPlayerStudyL10n.t(
            "player:queue.upNext",
            engine: engineRef,
            language: language,
            en: "Up Next",
            ar: "التالي"
        )
        let subtitle = player.queueTracks.isEmpty
            ? BayaanPlayerStudyL10n.t("player:queue.empty", engine: engineRef, language: language, en: "Queue is empty", ar: "قائمة الانتظار فارغة")
            : "\(totalLabel) · \(ListeningFormatting.localizeDigits("\(upNextCount)", language: language)) \(upNextTitle)"

        PlayerFlushActionSheet(
            title: BayaanPlayerStudyL10n.t("common:terms.queue", engine: engineRef, language: language, en: "Queue", ar: "قائمة الانتظار"),
            subtitle: subtitle,
            fixedHeightFraction: 0.85,
            usesScrollFallback: false
        ) {
            PlayerQueueListView(
                player: player,
                topInset: 4,
                bottomInset: 24,
                onGoToReciter: onGoToReciter
            )
        }
    }
}

/// Shared reorderable queue view used inside `FullPlayerView` (inline Queue toggle),
/// `QueueSheet`, and iPad `TabletPlayerLayout`'s Queue Pane (with external `showPlayed` binding
/// so rotating across the 900pt breakpoint preserves Played disclosure state!).
public struct PlayerQueueListView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    @Environment(\.playerUploads) private var uploadStore

    public let player: BayaanAudioPlayer
    public let topInset: CGFloat
    public let bottomInset: CGFloat
    public let onGoToReciter: ((String) -> Void)?

    @State private var localShowPlayed: Bool = true
    /// Records of the queue's uploads, by track id.
    @State private var uploads: [String: UserUploadRecord] = [:]
    private let externalShowPlayed: Binding<Bool>?

    public init(
        player: BayaanAudioPlayer,
        topInset: CGFloat = 0,
        bottomInset: CGFloat = 0,
        showPlayed: Binding<Bool>? = nil,
        onGoToReciter: ((String) -> Void)? = nil
    ) {
        self.player = player
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.externalShowPlayed = showPlayed
        self.onGoToReciter = onGoToReciter
    }

    private var showPlayedBinding: Binding<Bool> {
        externalShowPlayed ?? $localShowPlayed
    }

    /// The iPad pane is titled and counted by what comes next (`QueuePane.tsx`), the phone list by the
    /// whole queue (`QueueList.tsx`).
    private var isPane: Bool {
        externalShowPlayed != nil
    }

    private static let playedRowId = "queue_played_disclosure"
    private static let listSpace = "queue_list"

    @State private var isAtTop = true

    /// Opened, Played adds its rows under the fold: scroll them into view, with the Played row at the top at most.
    private func revealPlayed(_ proxy: ScrollViewProxy) {
        Task { @MainActor in
            // The list has to lay out the new rows before it can scroll to them.
            try? await Task.sleep(for: .milliseconds(50))
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(Self.playedRowId, anchor: .top)
            }
        }
    }

    private struct IndexedTrack: Identifiable {
        let queueIndex: Int
        let occurrenceKey: String
        let track: AudioTrack

        var id: String { occurrenceKey }
    }

    private func keyedSlice(_ tracks: [AudioTrack], startIndex: Int, endExclusive: Int) -> [IndexedTrack] {
        guard startIndex < endExclusive, startIndex >= 0, endExclusive <= tracks.count else { return [] }
        var seen: [String: Int] = [:]
        var out: [IndexedTrack] = []
        for idx in startIndex..<endExclusive {
            let track = tracks[idx]
            let count = seen[track.id, default: 0]
            seen[track.id] = count + 1
            out.append(
                IndexedTrack(
                    queueIndex: idx,
                    occurrenceKey: "\(track.id)#\(count)",
                    track: track
                )
            )
        }
        return out
    }

    private var localizationEngine: (any BayaanEngineProtocol)? {
        player.ambientMixer.localizationEngine
    }

    private func shown(_ track: AudioTrack) -> AudioTrack {
        uploadStore?.shownTrack(track) ?? track
    }

    private func loadUploads(trackIds: [String]) {
        guard !trackIds.isEmpty else {
            uploads = [:]
            return
        }
        let records = (try? player.engine.listUserUploads()) ?? []
        uploads = Dictionary(records.map { ("upload-\($0.id)", $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// A size of the phone's list, which RN scales (`QueueList.tsx`). The iPad's pane uses plain points
    /// (`QueuePane.tsx`): `pad` where they differ, else the same number.
    private func pt(_ phone: CGFloat, pad: CGFloat? = nil) -> CGFloat {
        BayaanScale.isTablet ? (pad ?? phone) : BayaanScale.ms(phone)
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: localizationEngine, language: language, en: en, ar: ar)
    }

    private var repeatChipLabel: String {
        switch player.playbackState.repeatMode {
        case .off:
            return tr("player:a11y.repeat", en: "Repeat", ar: "التكرار")
        case .all:
            return tr("player:queue.repeatAll", en: "Repeat All", ar: "تكرار الكل")
        case .one:
            return tr("player:queue.repeatOne", en: "Repeat One", ar: "تكرار واحد")
        case .ayahRange:
            return tr("sheets:repeat.range", en: "Play the range", ar: "تكرار النطاق")
        }
    }

    public var body: some View {
        let tracks = player.queueTracks
        let currentIndex = tracks.isEmpty ? -1 : min(max(0, Int(player.playbackState.queueIndex)), tracks.count - 1)
        let currentTrack = currentIndex >= 0 ? tracks[currentIndex] : nil
        let upNext = currentIndex >= 0
            ? keyedSlice(tracks, startIndex: currentIndex + 1, endExclusive: tracks.count)
            : []
        let played = currentIndex > 0
            ? keyedSlice(tracks, startIndex: 0, endExclusive: currentIndex)
            : []

        if tracks.isEmpty {
            VStack(spacing: pt(14, pad: 12)) {
                BayaanIconView(.queue, size: pt(32), color: theme.textSecondary)
                Text(tr("player:queue.empty", en: "Queue is empty", ar: "قائمة الانتظار فارغة"))
                    .font(BayaanFont.ui(size: pt(16), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                Text(
                    language == .ar
                        ? "اختر سورة أو قارئًا لبدء الاستماع."
                        : "Select a surah or reciter to start listening."
                )
                    .font(BayaanFont.ui(size: pt(13), weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, topInset)
            .padding(.bottom, bottomInset)
            .accessibilityIdentifier("queue_empty_state")
        } else {
            ScrollViewReader { proxy in
                List {
                    // Header: Up Next count + Repeat / Shuffle / Clear chips (`QueuePane.tsx:494-536`)
                    queueHeaderSection(trackCount: tracks.count, upNextCount: upNext.count)
                        .modifier(QueueTopReader(space: Self.listSpace, topMargin: topInset, isAtTop: $isAtTop))
                        // Outermost: the list does not see what a row sets inside a modifier of its own.
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: pt(20, pad: 6), leading: pt(28, pad: 16), bottom: pt(4), trailing: pt(28, pad: 16)))

                    // Now Playing section (inert tap while playing/paused; playable when ended)
                    if let currentTrack {
                        queueSection(tr("player:queue.nowPlaying", en: "Now Playing", ar: "قيد التشغيل")) {
                            nowPlayingRow(track: shown(currentTrack), index: currentIndex)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(rowInsets(paneTop: 2, paneBottom: 6))
                        }
                    }

                    // Up Next reorderable section
                    queueSection(tr("player:queue.upNext", en: "Up Next", ar: "التالي"), count: upNext.count) {
                        if upNext.isEmpty {
                            Text(tr("player:queue.nothingNext", en: "Nothing up next", ar: "لا يوجد شيء تالٍ"))
                                .font(BayaanFont.ui(size: pt(14, pad: 15), weight: .medium, language: language))
                                .foregroundStyle(theme.textSecondary)
                                .padding(.vertical, pt(8))
                                .padding(.leading, isPane ? 0 : pt(28) - 16)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .accessibilityIdentifier("queue_nothing_next")
                        } else {
                            ForEach(upNext) { item in
                                queueRow(
                                    item: item,
                                    currentIndex: currentIndex,
                                    isPlayed: false,
                                    canMoveUp: item.queueIndex > currentIndex + 1,
                                    canMoveDown: item.queueIndex < tracks.count - 1
                                )
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(rowInsets(paneTop: 2, paneBottom: 2))
                            }
                            .onMove { sourceOffsets, destinationOffset in
                                let base = currentIndex + 1
                                var shifted = IndexSet()
                                for offset in sourceOffsets {
                                    shifted.insert(base + offset)
                                }
                                player.moveQueueTracks(fromOffsets: shifted, toOffset: base + destinationOffset)
                            }
                        }
                    }

                    // Collapsible Played disclosure section (`QueuePane.tsx:558-591`)
                    if !played.isEmpty, isPane {
                        Section {
                            Button {
                                let opens = !showPlayedBinding.wrappedValue
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    showPlayedBinding.wrappedValue = opens
                                }
                                if opens { revealPlayed(proxy) }
                            } label: {
                                HStack(spacing: pt(6)) {
                                    Image(systemName: showPlayedBinding.wrappedValue ? "chevron.down" : "chevron.forward")
                                        .font(.system(size: pt(13), weight: .semibold))
                                        .foregroundStyle(theme.textSecondary)
                                    Text("\(tr("player:queue.played", en: "Played", ar: "تم تشغيلها")) (\(ListeningFormatting.localizeDigits("\(played.count)", language: language)))")
                                        .font(BayaanFont.ui(size: pt(14), weight: .semibold, language: language))
                                        .foregroundStyle(theme.textSecondary)
                                    Spacer()
                                }
                                .frame(minHeight: pt(40))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: pt(6), leading: pt(20, pad: 16), bottom: pt(4), trailing: pt(20, pad: 16)))
                            .accessibilityValue(
                                showPlayedBinding.wrappedValue
                                    ? tr("native:queue.sectionExpanded", en: "Expanded", ar: "موسّع")
                                    : tr("native:queue.sectionCollapsed", en: "Collapsed", ar: "مطوي")
                            )
                            .accessibilityIdentifier("queue_played_disclosure")
                            .id(Self.playedRowId)

                            if showPlayedBinding.wrappedValue {
                                ForEach(played) { item in
                                    queueRow(item: item, currentIndex: currentIndex, isPlayed: true)
                                        .opacity(0.55)
                                        .listRowBackground(Color.clear)
                                        .listRowSeparator(.hidden)
                                        .listRowInsets(rowInsets(paneTop: 2, paneBottom: 2))
                                }
                            }
                        }
                    } else if !played.isEmpty {
                        // The phone shows them all (`QueueList.tsx`).
                        queueSection(tr("player:queue.played", en: "Played", ar: "تم تشغيلها"), count: played.count) {
                            ForEach(played) { item in
                                queueRow(item: item, currentIndex: currentIndex, isPlayed: true)
                                    .opacity(0.55)
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                                    .listRowInsets(rowInsets(paneTop: 2, paneBottom: 2))
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .contentMargins(.top, topInset, for: .scrollContent)
                .contentMargins(.bottom, bottomInset, for: .scrollContent)
                .coordinateSpace(.named(Self.listSpace))
                .modifier(PlayerPullDownToClose(isAtTop: isAtTop))
                .onChange(of: tracks.map(\.id).filter { $0.hasPrefix("upload-") }, initial: true) { _, ids in
                    loadUploads(trackIds: ids)
                }
                .onChange(of: uploadStore?.uploads) { _, _ in
                    loadUploads(trackIds: tracks.map(\.id).filter { $0.hasPrefix("upload-") })
                }
            }
        }
    }

    private func queueHeaderSection(trackCount: Int, upNextCount: Int) -> some View {
        let repeatActive = player.playbackState.repeatMode != .off
        let canShuffle = upNextCount >= 2
        let canClear = upNextCount > 0
        // The iPad pane marks what can be done and what is on with the accent (`QueuePane.tsx`). The phone's
        // controls stay in the text colour, as its player's do; "on" is that much above a chip's resting fill.
        let markColor = isPane ? theme.readableAccent() : theme.text
        let onFill = isPane ? theme.readableAccent().opacity(0.12) : theme.text.opacity(0.14)
        let countLabel = BayaanPlayerStudyL10n.tPlural(
            "common:counts.tracks",
            count: isPane ? upNextCount : trackCount,
            engine: localizationEngine,
            language: language,
            enOne: "{{count}} track",
            enOther: "{{count}} tracks",
            arZero: "لا توجد مقاطع",
            arOne: "مقطع واحد",
            arTwo: "مقطعان",
            arFew: "{{count}} مقاطع",
            arMany: "{{count}} مقطعًا",
            arOther: "{{count}} مقطع"
        )

        let title = isPane
            ? tr("player:queue.upNext", en: "Up Next", ar: "التالي")
            : tr("player:panes.queue", en: "Queue", ar: "قائمة الانتظار")

        return VStack(alignment: .leading, spacing: pt(10)) {
            HStack(alignment: .firstTextBaseline, spacing: pt(8)) {
                // The phone counts under the title, the pane beside it.
                let names = isPane
                    ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: pt(2)))
                names {
                    Text(title)
                        .font(BayaanFont.ui(size: pt(28, pad: 22), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                    Text(countLabel)
                        .font(BayaanFont.ui(size: pt(13), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                }
                Spacer()
                Button {
                    player.clearUpNext()
                } label: {
                    Text(tr("common:actions.clear", en: "Clear", ar: "مسح"))
                        .font(BayaanFont.ui(size: pt(14, pad: 15), weight: .semibold, language: language))
                        .foregroundStyle(canClear ? markColor : theme.textSecondary.opacity(0.4))
                }
                .buttonStyle(.plain)
                .disabled(!canClear)
                .accessibilityLabel(tr("player:queue.clearUpNext", en: "Clear Up Next", ar: "مسح التالي"))
                .accessibilityIdentifier("queue_clear_up_next")
            }

            HStack(spacing: pt(8)) {
                Button {
                    player.cycleRepeatMode()
                } label: {
                    HStack(spacing: pt(6)) {
                        BayaanIconView(
                            player.playbackState.repeatMode == .one ? .repeatOne : .repeat,
                            size: pt(15),
                            color: repeatActive ? markColor : theme.text
                        )
                        Text(repeatChipLabel)
                            .font(BayaanFont.ui(size: pt(13), weight: .semibold, language: language))
                            .foregroundStyle(repeatActive ? markColor : theme.text)
                    }
                    .frame(height: pt(32))
                    .padding(.horizontal, pt(12))
                    .background(repeatActive ? onFill : theme.text.opacity(0.06), in: Capsule())
                }
                .buttonStyle(BayaanPressScaleStyle())
                .accessibilityIdentifier("queue_repeat_chip")

                Button {
                    player.shuffleUpNext(source: player.shownQueueSource)
                } label: {
                    HStack(spacing: pt(6)) {
                        BayaanIconView(
                            .shuffle,
                            size: pt(15),
                            color: canShuffle ? theme.text : theme.textSecondary.opacity(0.4)
                        )
                        Text(tr("common:actions.shuffle", en: "Shuffle", ar: "تشغيل عشوائي"))
                            .font(BayaanFont.ui(size: pt(13), weight: .semibold, language: language))
                            .foregroundStyle(canShuffle ? theme.text : theme.textSecondary.opacity(0.4))
                    }
                    .frame(height: pt(32))
                    .padding(.horizontal, pt(12))
                    .background(theme.text.opacity(0.06), in: Capsule())
                }
                .buttonStyle(BayaanPressScaleStyle())
                .disabled(!canShuffle)
                .opacity(canShuffle ? 1.0 : 0.45)
                .accessibilityIdentifier("queue_shuffle_chip")

                Spacer()
            }
        }
    }

    private func sectionOverline(_ title: String) -> some View {
        Text(title)
            .font(BayaanFont.ui(size: pt(12), weight: .bold, language: language))
            .tracking(BayaanTypographyRegistry.safeTracking(BayaanScale.isTablet ? 0.6 : 0.8, for: language))
            .foregroundStyle(theme.textSecondary)
            .padding(.horizontal, isPane ? 4 : 0)
    }

    /// A titled part of the list. On the phone the title is a row that scrolls along, with RN's distances;
    /// the pane keeps the list's own section header.
    @ViewBuilder
    private func queueSection<Content: View>(
        _ name: String,
        count: Int? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let title = BayaanPlayerStudyL10n.sectionTitle(name, language: language)
        if isPane {
            Section {
                content()
            } header: {
                sectionOverline(title)
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: pt(6)) {
                sectionOverline(title)
                if let count, count > 0 {
                    Text(ListeningFormatting.localizeDigits("\(count)", language: language))
                        .font(BayaanFont.ui(size: pt(12), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(
                EdgeInsets(top: pt(20), leading: pt(28, pad: 16), bottom: pt(8), trailing: pt(28, pad: 16))
            )
            content()
        }
    }

    /// The phone's rows touch each other and stand `8 + 8` points in, as RN's list in its container.
    private func rowInsets(paneTop: CGFloat, paneBottom: CGFloat) -> EdgeInsets {
        isPane
            ? EdgeInsets(top: paneTop, leading: 12, bottom: paneBottom, trailing: 12)
            : EdgeInsets(top: 0, leading: pt(16), bottom: 0, trailing: pt(16))
    }

    /// RN's small label for the rewayah and the like.
    private func tagPill(_ text: String) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: pt(10), weight: .semibold, language: language))
            .foregroundStyle(theme.textSecondary)
            .lineLimit(1)
            .padding(.horizontal, pt(6))
            .padding(.vertical, pt(1))
            .background(theme.text.opacity(0.06), in: RoundedRectangle(cornerRadius: pt(6), style: .continuous))
    }

    /// The line under a row's title. On the phone the current row has its tags on a line of their own, as RN has.
    /// Other rows do so only where the line is too short: a long tag must not cut the reciter's name to a stub
    /// or push the buttons out of the row.
    @ViewBuilder
    private func namesLine(for track: AudioTrack, isCurrent: Bool) -> some View {
        if isPane {
            Text(rowSubtitle(for: track))
                .font(BayaanFont.ui(size: 13, weight: .medium, language: language))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
        } else {
            let names = BayaanPlayerStudyL10n.queueRowNames(
                track, upload: uploads[track.id], engine: localizationEngine, language: language
            )
            let artist = Text(names.artist)
                .font(BayaanFont.ui(size: pt(13), weight: .regular, language: language))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
            let tags = HStack(spacing: pt(6)) {
                ForEach(names.tags, id: \.self) { tagPill($0) }
            }
            if names.tags.isEmpty {
                artist
            } else if isCurrent {
                artist
                tags
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: pt(6)) {
                        artist
                        tags
                    }
                    VStack(alignment: .leading, spacing: pt(3)) {
                        artist
                        tags
                    }
                }
            }
        }
    }

    private func nowPlayingRow(track: AudioTrack, index: Int) -> some View {
        let queueEnded = player.playbackState.status == .ended

        return HStack(spacing: pt(12)) {
            // Not a disabled button while it plays: that would fade the row and be read as dimmed.
            Group {
                if queueEnded {
                    Button {
                        player.jumpToQueueIndex(index, autoPlay: true)
                    } label: {
                        nowPlayingRowBody(track: track)
                    }
                    .buttonStyle(.plain)
                } else {
                    nowPlayingRowBody(track: track)
                        .accessibilityElement(children: .combine)
                }
            }
            .accessibilityIdentifier("queue_now_playing_row")

            PlayerNowPlayingIndicator(
                isPlaying: player.isActivelyPlaying,
                surahId: track.surah.map(Int.init)
            )
            .frame(width: pt(48, pad: 32), height: pt(32))
        }
        .padding(.leading, pt(12, pad: 10))
        .padding(.trailing, pt(0, pad: 10))
        .padding(.vertical, pt(12, pad: 8))
        .background(theme.text.opacity(0.06), in: RoundedRectangle(cornerRadius: pt(16, pad: 12), style: .continuous))
    }

    /// The phone list draws the title in the gradient of its bars (`GradientText`, `QueueList.tsx`).
    private func nowPlayingTitleStyle(for track: AudioTrack) -> AnyShapeStyle {
        guard !isPane else { return AnyShapeStyle(theme.readableAccent()) }
        let colors = PlayerNowPlayingIndicator.colors(forSurah: track.surah.map(Int.init))
        return AnyShapeStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
    }

    private func nowPlayingRowBody(track: AudioTrack) -> some View {
        HStack(spacing: pt(12)) {
            queueArtwork(for: track, size: pt(56, pad: 44), cornerRadius: pt(12, pad: 8))

            VStack(alignment: .leading, spacing: pt(3, pad: 2)) {
                Text(rowTitle(for: track))
                    .font(BayaanFont.ui(size: pt(15, pad: 16), weight: .bold, language: language))
                    .foregroundStyle(nowPlayingTitleStyle(for: track))
                    .lineLimit(1)
                namesLine(for: track, isCurrent: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
    }

    private func queueRow(
        item: IndexedTrack,
        currentIndex: Int,
        isPlayed: Bool,
        canMoveUp: Bool = false,
        canMoveDown: Bool = false
    ) -> some View {
        let track = shown(item.track)
        let idx = item.queueIndex
        let displayTitle = rowTitle(for: track)
        let displayArtist = BayaanPlayerStudyL10n.localizedTrackArtist(track, engine: localizationEngine, language: language)
        let removeLabel = tr("common:actions.remove", en: "Remove", ar: "إزالة")
        // Insertion slot immediately after `currentIndex` for BOTH Played (`idx < currentIndex`)
        // and Up Next (`idx > currentIndex`): `moveQueueTracks` converts `toOffset > from` into
        // `destIndex = currentIndex`, which shifts `currentIndex` down by 1 in Rust `reorder`
        // so the moved track lands at `newCurrentIndex + 1` (exact Play Next position).
        let nextSlot = currentIndex + 1

        var rowOptions: [CollectionOptionItem] = [
            CollectionOptionItem(
                id: "playNow",
                label: tr("sheets:options.playNow", en: "Play Now", ar: "تشغيل الآن"),
                systemImage: "play"
            ) {
                player.jumpToQueueIndex(idx, autoPlay: true)
            },
        ]
        if idx != nextSlot {
            rowOptions.append(
                CollectionOptionItem(
                    id: "playNext",
                    label: tr("player:queue.playNext", en: "Play Next", ar: "تشغيل تاليًا"),
                    systemImage: "text.line.first.and.arrowtriangle.forward"
                ) {
                    player.moveQueueTracks(fromOffsets: IndexSet(integer: idx), toOffset: nextSlot)
                }
            )
        }
        if let reciterId = track.reciterId, !reciterId.isEmpty, let onGoToReciter {
            rowOptions.append(
                CollectionOptionItem(
                    id: "reciter",
                    label: tr("sheets:options.goToReciter", en: "Go to Reciter", ar: "الانتقال إلى القارئ"),
                    systemImage: "person"
                ) {
                    onGoToReciter(reciterId)
                }
            )
        }
        rowOptions.append(
            CollectionOptionItem(
                id: "remove",
                label: removeLabel,
                systemImage: "trash",
                isDestructive: true
            ) {
                player.removeQueueTrack(at: idx)
            }
        )

        let menuPayload = CollectionOptionsPayload(
            title: displayTitle,
            subtitle: displayArtist,
            options: rowOptions
        )
        let moreForLabel = BayaanPlayerStudyL10n.tWith(
            "player:queue.moreFor",
            params: [TranslationParam(key: "title", value: displayTitle)],
            engine: localizationEngine,
            language: language,
            en: "More options for {{title}}",
            ar: "خيارات إضافية لـ {{title}}"
        )
        let reorderLabel = BayaanPlayerStudyL10n.tWith(
            "player:queue.reorder",
            params: [TranslationParam(key: "title", value: displayTitle)],
            engine: localizationEngine,
            language: language,
            en: "Reorder {{title}}",
            ar: "إعادة ترتيب {{title}}"
        )

        return HStack(spacing: pt(2, pad: 12)) {
            Button {
                player.jumpToQueueIndex(idx, autoPlay: true)
            } label: {
                HStack(spacing: pt(12)) {
                    queueArtwork(for: track, size: pt(48, pad: 44), cornerRadius: pt(10, pad: 8))

                    VStack(alignment: .leading, spacing: pt(3, pad: 2)) {
                        Text(displayTitle)
                            .font(BayaanFont.ui(size: pt(15, pad: 16), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                        namesLine(for: track, isCurrent: false)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("queue_row_\(idx)")
            .accessibilityActions {
                if canMoveUp {
                    Button(tr("player:queue.moveUp", en: "Move up", ar: "نقل لأعلى")) {
                        player.moveQueueTracks(fromOffsets: IndexSet(integer: idx), toOffset: idx - 1)
                    }
                }
                if canMoveDown {
                    Button(tr("player:queue.moveDown", en: "Move down", ar: "نقل لأسفل")) {
                        player.moveQueueTracks(fromOffsets: IndexSet(integer: idx), toOffset: idx + 2)
                    }
                }
            }

            if !isPane {
                removeButton(title: displayTitle, index: idx)
            }

            CollectionOptionsMenu(
                payload: menuPayload,
                trigger: .tap,
                accessibilityLabel: moreForLabel,
                accessibilityIdentifier: "queue_row_more_\(idx)"
            ) {
                BayaanIconView(.moreHorizontal, size: pt(17), color: theme.textSecondary)
                    .frame(width: pt(36), height: pt(36))
                    .contentShape(Rectangle())
            }

            if !isPlayed {
                BayaanIconView(.menu, size: pt(16), color: theme.text.opacity(0.35))
                    .frame(width: pt(24), height: pt(36))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(reorderLabel)
                    .accessibilityHint(tr("player:queue.reorderHint", en: "Drag to move it in the queue", ar: "اسحب لنقله في قائمة الانتظار"))
            }
        }
        .padding(.leading, pt(12, pad: 10))
        .padding(.trailing, pt(4, pad: 10))
        .padding(.vertical, pt(8))
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                player.removeQueueTrack(at: idx)
            } label: {
                Label(removeLabel, systemImage: "trash")
            }
        }
    }

    /// RN's x on every row of the phone's list.
    private func removeButton(title: String, index: Int) -> some View {
        Button {
            player.removeQueueTrack(at: index)
        } label: {
            BayaanIconView(.close, size: pt(14), color: theme.textSecondary)
                .frame(width: pt(28), height: pt(28))
                .background(theme.text.opacity(0.06), in: Circle())
                .frame(width: pt(36), height: pt(48))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(BayaanPlayerStudyL10n.tWith(
            "player:queue.remove",
            params: [TranslationParam(key: "title", value: title)],
            engine: localizationEngine,
            language: language,
            en: "Remove {{title}} from queue",
            ar: "إزالة {{title}} من قائمة الانتظار"
        ))
        .accessibilityIdentifier("queue_row_remove_\(index)")
    }

    @ViewBuilder
    private func queueArtwork(for track: AudioTrack, size: CGFloat, cornerRadius: CGFloat) -> some View {
        let palette = SurahMeshPalettes.palette(forSurah: Int(track.surah ?? 1))
        let px = max(96, Int((size * 3).rounded()))
        BayaanAsyncReciterPortraitView(
            artistName: track.artist,
            artworkUrl: track.artworkUrl,
            maxPixelSize: px
        ) {
            SurahGradientMesh(palette: palette, isDark: theme.isDarkMode, intensity: 1.5)
                .overlay {
                    BayaanIconView(.quran, size: pt(16), color: theme.text.opacity(0.75))
                }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(theme.text.opacity(0.12), lineWidth: 0.5)
                .allowsHitTesting(false)
        )
    }

    private func rowTitle(for track: AudioTrack) -> String {
        BayaanPlayerStudyL10n.queueRowTitle(track, engine: localizationEngine, language: language)
    }

    private func rowSubtitle(for track: AudioTrack) -> String {
        BayaanPlayerStudyL10n.queueRowSubtitle(
            track,
            upload: uploads[track.id],
            engine: localizationEngine,
            language: language
        )
    }
}

/// The list is at its top while its first row has not moved up past the top content margin.
private struct QueueTopReader: ViewModifier {
    let space: String
    let topMargin: CGFloat
    @Binding var isAtTop: Bool

    func body(content: Content) -> some View {
        let space = space
        let topMargin = topMargin
        return content
            .onGeometryChange(for: Bool.self) { geo in
                geo.frame(in: .named(space)).minY >= topMargin
            } action: { atTop in
                isAtTop = atTop
            }
            .onDisappear { isAtTop = false }
    }
}
