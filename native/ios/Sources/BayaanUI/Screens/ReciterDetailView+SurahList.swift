import BayaanCoreModels
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

extension ReciterDetailView {
    // MARK: - Surah Content (Rust `buildSurahListItems` + `SurahItemRowView` / `SurahGridCardView`)

    /// What an empty list says. As in RN, the heart does not change it.
    static func surahEmptyTextKey(isSearching: Bool) -> String {
        isSearching ? "player:reciterProfile.noSurahsFound" : "player:reciterProfile.noSurahsAvailable"
    }

    private func surahEmptyText(inSearch: Bool) -> String {
        BayaanLocalizedText.t(
            engine,
            Self.surahEmptyTextKey(isSearching: inSearch),
            language: language,
            en: inSearch ? "No surahs found" : "No surahs available",
            ar: inSearch ? "لم يُعثر على سور" : "لا توجد سور متاحة"
        )
    }

    @ViewBuilder
    func surahContent(isTablet: Bool, tableColumns: Bool, inSearch: Bool) -> some View {
        let list = inSearch ? searchList : pageList
        let ids = list.ids
        let lookup = cachedSurahById
        let built = list.built
        let orderedSurahs = list.orderedSurahs
        let activeTasks = ReciterSurahTasks.active(
            in: downloadExecutor.tasks,
            reciterId: resolvedReciter.id,
            rewayatId: activeRewayat?.id
        )
        let lovedIds = ReciterSurahTasks.lovedSurahIds(
            in: collectionStore.lovedTracks,
            reciterId: resolvedReciter.id,
            rewayatId: activeRewayat?.id
        )

        // The heart is hidden while searching, so it marks an empty list only outside search.
        let showsLovedEmpty = lovedOnlyFilter && !inSearch

        if ids.isEmpty && !hasLoadedProfile {
            // The rewayat are still being read, so there is nothing to say about the list yet.
            Color.clear.frame(height: 1)
        } else if ids.isEmpty {
            VStack(spacing: BayaanScale.ms(8)) {
                M5FeatherIconView(
                    showsLovedEmpty ? .heart : .search,
                    size: BayaanScale.ms(32),
                    color: theme.textSecondary.opacity(0.28)
                )
                Text(surahEmptyText(inSearch: inSearch))
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                    .foregroundStyle(theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, BayaanScale.ms(56))
        } else if viewMode == .card {
            let cols: [GridItem] = isTablet
                ? [GridItem(.adaptive(minimum: BayaanScale.ms(150)), spacing: BayaanScale.ms(12))]
                : [
                    GridItem(.flexible(), spacing: BayaanScale.ms(12)),
                    GridItem(.flexible(), spacing: BayaanScale.ms(12)),
                ]

            LazyVGrid(columns: cols, spacing: BayaanScale.ms(12)) {
                ForEach(orderedSurahs) { surah in
                    let status = rowStatus(
                        for: surah,
                        activeTask: activeTasks[surah.id],
                        isLoved: lovedIds.contains(surah.id)
                    )
                    SurahGridCardView(
                        surah: surah,
                        theme: theme,
                        language: language,
                        engine: engine,
                        isCurrentTrack: status.isCurrentTrack,
                        isPlaying: status.isPlaying,
                        isLoved: status.isLoved,
                        isDownloaded: status.isDownloaded,
                        isDownloading: status.isDownloading,
                        downloadProgress: status.downloadProgress,
                        onTap: { playFromTap { playSurah(surah, orderedSurahs: orderedSurahs) } },
                        onPlayAudio: { playFromTap { playSurah(surah, orderedSurahs: orderedSurahs) } },
                        optionsMenu: surahOptionsMenu(surah, status: status, orderedSurahs: orderedSurahs)
                    )
                }
            }
            .padding(.horizontal, BayaanScale.ms(16))
        } else {
            LazyVStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                ForEach(built.items) { row in
                    switch row {
                    case let .juzHeader(juz, _, labelEn, labelAr, _):
                        let headerLabel = M5Formatting.juzLabel(
                            juz: juz,
                            labelEn: labelEn,
                            labelAr: labelAr,
                            language: language
                        )
                        Text(language == .ar ? headerLabel : headerLabel.uppercased())
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                            .tracking(BayaanTypographyRegistry.safeTracking(0.8, for: language))
                            .foregroundStyle(theme.textSecondary)
                            .padding(.horizontal, BayaanScale.ms(16))
                            .padding(.top, BayaanScale.ms(14))
                            .padding(.bottom, BayaanScale.ms(6))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(theme.background)
                            .accessibilityIdentifier("reciter_juz_header_\(juz)")

                    case let .surahRow(rowIds, _, _, _):
                        ForEach(rowIds, id: \.self) { sid in
                            if let surah = lookup[sid] {
                                surahRowView(
                                    surah,
                                    status: rowStatus(
                                        for: surah,
                                        activeTask: activeTasks[sid],
                                        isLoved: lovedIds.contains(sid)
                                    ),
                                    orderedSurahs: orderedSurahs,
                                    tableColumns: tableColumns
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    private struct SurahRowStatus {
        let isCurrentTrack: Bool
        let isPlaying: Bool
        let isLoved: Bool
        let isDownloaded: Bool
        let isDownloading: Bool
        let downloadProgress: Double
    }

    private func rowStatus(
        for surah: SurahMeta,
        activeTask: DownloadStatusModel?,
        isLoved: Bool
    ) -> SurahRowStatus {
        let rew = activeRewayat
        let rewayahId = rew?.id ?? "hafs"
        let isDownloaded = cachedDownloadedSurahIds.contains(surah.id)
        let activeTrack = player.currentTrackSummary
        let isCurrent: Bool = {
            guard let activeTrack, activeTrack.source == .main else { return false }
            if activeTrack.id == "\(resolvedReciter.id)-\(rewayahId)-\(surah.id)" {
                return true
            }
            guard activeTrack.surah == surah.id,
                  activeTrack.reciterId == resolvedReciter.id
            else { return false }
            if let activeRw = activeTrack.rewayahId, !activeRw.isEmpty, let rew {
                return activeRw == rew.id
            }
            return rew == nil || (activeTrack.rewayahId ?? "").isEmpty
        }()
        return SurahRowStatus(
            isCurrentTrack: isCurrent,
            isPlaying: isCurrent && player.isActivelyPlaying,
            isLoved: isLoved,
            isDownloaded: isDownloaded,
            isDownloading: activeTask != nil,
            downloadProgress: activeTask?.progress ?? 0
        )
    }

    private func surahRowView(
        _ surah: SurahMeta,
        status: SurahRowStatus,
        orderedSurahs: [SurahMeta],
        tableColumns: Bool
    ) -> some View {
        let options = { surahOptions(surah, status: status, orderedSurahs: orderedSurahs) }

        return SurahItemRowView(
            surah: surah,
            engine: engine,
            isCurrentTrack: status.isCurrentTrack,
            isPlaying: status.isPlaying,
            isLoved: status.isLoved,
            isDownloaded: status.isDownloaded,
            isDownloading: status.isDownloading,
            downloadProgress: status.downloadProgress,
            tableColumns: tableColumns,
            horizontalInset: tableColumns ? 18 : BayaanScale.ms(12),
            accessibilityIdPrefix: "reciter_surah_row",
            onPress: { playFromTap { playSurah(surah, orderedSurahs: orderedSurahs) } }
        ) {
            ReciterSurahMenuButtons(items: options())
        }
        .modifier(ReciterSurahRowLongPressModifier(items: options))
    }

    // MARK: - Surah Options

    private func surahOptions(
        _ surah: SurahMeta,
        status: SurahRowStatus,
        orderedSurahs: [SurahMeta],
        inSheet: Bool = false
    ) -> [CollectionOptionItem] {
        ReciterSurahOptions.items(
            hasRewayah: activeRewayat != nil,
            isLoved: status.isLoved,
            isDownloaded: status.isDownloaded,
            isDownloading: status.isDownloading,
            downloadProgress: status.downloadProgress,
            canOpenMushaf: onOpenSurahInMushaf != nil,
            engine: engine,
            language: language,
            perform: { performSurahAction($0, on: surah, orderedSurahs: orderedSurahs, inSheet: inSheet) }
        )
    }

    /// The card's options, which it shows as a native menu on iPad and in a sheet on iPhone.
    private func surahOptionsMenu(
        _ surah: SurahMeta,
        status: SurahRowStatus,
        orderedSurahs: [SurahMeta]
    ) -> OptionsMenuModel {
        CollectionOptionsPayload(
            title: M5Formatting.surahDisplayName(surah, language: language),
            subtitle: reciterDisplayName,
            options: surahOptions(
                surah,
                status: status,
                orderedSurahs: orderedSurahs,
                inSheet: !BayaanOptionsMenuPlatform.prefersNativeMenu(horizontalSizeClass: sizeClass)
            )
        ).buildMenuModel()
    }

    private func performSurahAction(
        _ action: ReciterSurahAction,
        on surah: SurahMeta,
        orderedSurahs: [SurahMeta],
        inSheet: Bool
    ) {
        switch action {
        case .play:
            playSurah(surah, orderedSurahs: orderedSurahs)
            return
        case .mushaf:
            onOpenSurahInMushaf?(surah.id)
            return
        case .surahInfo:
            presentSurahInfo(surah, title: M5Formatting.surahDisplayName(surah, language: language))
            return
        case .love, .download, .queue, .collection, .share, .removeDownload:
            break
        }

        guard let rew = activeRewayat else { return }
        switch action {
        case .love:
            _ = collectionStore.toggleLovedRecitation(
                surahNumber: surah.id,
                reciterId: resolvedReciter.id,
                rewayatId: rew.id
            )
        case .download:
            downloadSurah(surah, rewayat: rew)
        case .queue:
            guard let track = trackForSurah(surah, rewayat: rew) else { return }
            player.addToQueue([track], source: .main)
        case .collection:
            presentSelectPlaylist(
                PlaylistTrackItem(
                    surahId: surah.id,
                    surahName: M5Formatting.surahDisplayName(surah, language: language),
                    reciterId: resolvedReciter.id,
                    reciterName: reciterDisplayName,
                    rewayahId: rew.id,
                    audioUrl: remoteAudioURL(for: surah, rewayat: rew) ?? ""
                )
            )
        case .share:
            let url = engine.shareRecitationUrl(
                reciterSlug: resolvedReciter.slug,
                surahNum: surah.id,
                rewayahId: rew.id,
                timestampSec: nil
            )
            BayaanAnalytics.track(.shareCreated(url: url))
            afterOptionsSheet(inSheet) { M5ShareSheetPresenter.present(items: [url]) }
        case .removeDownload:
            afterOptionsSheet(inSheet) { removingDownloadSurah = surah }
        case .play, .mushaf, .surahInfo:
            break
        }
    }

    private func afterOptionsSheet(_ inSheet: Bool, perform work: @escaping @MainActor () -> Void) {
        guard inSheet else {
            work()
            return
        }
        Task { @MainActor in
            await ReciterOptionsSheetCloser.waitUntilClosed()
            work()
        }
    }

    /// The ids a download of `rewayatId` can be recorded under. One saved without a rewayah plays as the
    /// reciter's first, so removing that rewayah's download has to take it too.
    static func downloadRecordRewayatIds(_ rewayatId: String, firstRewayatId: String?) -> [String] {
        rewayatId == firstRewayatId ? [rewayatId, ""] : [rewayatId]
    }

    private func removeDownload(_ surah: SurahMeta) {
        guard let rew = activeRewayat else { return }
        let firstRewayatId = resolvedReciter.rewayat.first?.id
        for rewayatId in Self.downloadRecordRewayatIds(rew.id, firstRewayatId: firstRewayatId) {
            _ = collectionStore.deleteDownloadedSurah(
                reciterId: resolvedReciter.id,
                rewayatId: rewayatId,
                surahNumber: surah.id
            )
        }
        cachedDownloadedSurahIds.remove(surah.id)
        downloadExecutor.refreshTasksFromEngine()
        refreshDownloadedSurahs()
    }

    private func downloadSurah(_ surah: SurahMeta, rewayat: CatalogRewayatStream) {
        ReciterDownloadTracker.shared.startSurah(
            executor: downloadExecutor,
            onFailure: { [player, engine, language] isOffline in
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
                try downloadExecutor.downloadSurah(
                    serverUrl: rewayat.serverUrl,
                    reciterId: resolvedReciter.id,
                    rewayatId: rewayat.id,
                    surah: surah.id
                )
            }
        )
    }

    var downloadResultPresentation: ReciterDownloadResultModifier {
        ReciterDownloadResultModifier(
            engine: engine,
            reciterId: resolvedReciter.id,
            reciterName: reciterDisplayName,
            isPageVisible: $isPageVisible,
            result: $downloadAllResult
        )
    }

    var removeDownloadPresentation: ReciterSurahRemoveDownloadModifier {
        ReciterSurahRemoveDownloadModifier(
            engine: engine,
            onRemove: { removeDownload($0) },
            surah: $removingDownloadSurah
        )
    }
}
