import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - 6. System Playlist Detail Screen (`components/system-playlist/SystemPlaylistDetail.tsx`)

public struct CollectionSystemPlaylistDetailView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.collectionListBottomPadding) private var listBottomPadding

    public let meta: SystemPlaylistLocalizedMetaModel
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let onOpenVerse: ((VerseKey) -> Void)?

    @State private var selectedReciter: CatalogReciter?
    @State private var selectedRewayah: CatalogRewayatStream?
    @State private var showReciterSwitcher: Bool = false
    /// Offers another featured reciter each time the playlist is opened (`data/featuredReciters.ts`).
    @State private var reciterSeed = Int64(Date().timeIntervalSince1970 * 1000)

    public init(
        meta: SystemPlaylistLocalizedMetaModel,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor,
        onOpenVerse: ((VerseKey) -> Void)? = nil
    ) {
        self.meta = meta
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.onOpenVerse = onOpenVerse
    }

    private var displayTitle: String {
        language == .ar ? meta.titleAr : meta.titleEn
    }

    private var displayDescription: String {
        language == .ar ? meta.descriptionAr : meta.descriptionEn
    }

    public var body: some View {
        let accent = Color(bayaanHex: meta.backgroundColor)
        let surahsById = Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0) })

        ScrollView(.vertical, showsIndicators: false) {
            CollectionMaxWidthContainer {
                VStack(spacing: 0) {
                    // Header with Bayaan Curated badge + description + reciter pill + Play/Shuffle
                    VStack(spacing: BayaanScale.ms(10)) {
                        Text(SystemPlaylistText.curatedBadge(engine: engine, language: language))
                            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .bold, language: language))
                            .foregroundStyle(accent)
                            .padding(.horizontal, BayaanScale.ms(10))
                            .padding(.vertical, BayaanScale.ms(4))
                            .background(accent.opacity(0.14), in: Capsule())

                        Text(displayTitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(22), weight: .bold, language: language))
                            .foregroundStyle(theme.text)
                            .multilineTextAlignment(.center)

                        Text(displayDescription)
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .multilineTextAlignment(.center)

                        Text("\(collectionSurahCountLabel(count: meta.surahIds.count, engine: engine)) · \(collectionFormatDuration(seconds: meta.estimatedDurationSecs, language: language, engine: engine))")
                            .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)

                        if let rec = selectedReciter {
                            Button {
                                if let sheetCoordinator {
                                    sheetCoordinator.present(
                                        .selectReciter(
                                            surahNumber: meta.surahIds.first ?? 1,
                                            customReciters: nil,
                                            selectedReciterId: selectedReciter?.id,
                                            onSelectReciter: { picked in
                                                selectedReciter = picked
                                                selectedRewayah = (try? engine.sortReciterRewayatForProfile(reciterId: picked.id))?.first ?? picked.rewayat.first
                                            }
                                        )
                                    )
                                } else {
                                    showReciterSwitcher = true
                                }
                            } label: {
                                HStack(spacing: BayaanScale.ms(8)) {
                                    CollectionReciterImageView(
                                        reciterId: rec.id,
                                        slug: rec.slug,
                                        name: rec.name,
                                        imageUrl: rec.imageUrl,
                                        size: 24,
                                        cornerRadius: 12,
                                        placeholderIconSize: 12
                                    )
                                    Text(language == .ar ? (rec.nameArabic ?? rec.name) : rec.name)
                                        .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .semibold, language: language))
                                        .foregroundStyle(theme.text)
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(theme.textSecondary)
                                }
                                .padding(.horizontal, BayaanScale.ms(12))
                                .padding(.vertical, BayaanScale.ms(6))
                                .background(theme.text.opacity(0.06), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        // Play All & Shuffle
                        HStack(spacing: BayaanScale.ms(16)) {
                            Button {
                                playSystemPlaylist(shuffled: false, startIndex: 0)
                            } label: {
                                BayaanIconView(.play, size: BayaanScale.ms(16), color: theme.background)
                                    .padding(.leading, BayaanScale.ms(3))
                                    .frame(width: BayaanScale.ms(42), height: BayaanScale.ms(42))
                                    .background(theme.text, in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                            }
                            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.94))

                            Button {
                                playSystemPlaylist(shuffled: true, startIndex: 0)
                            } label: {
                                BayaanIconView(.shuffle, size: BayaanScale.ms(20), color: theme.text)
                                    .frame(width: BayaanScale.ms(42), height: BayaanScale.ms(42))
                                    .background(theme.textSecondary.opacity(0.08), in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                            }
                            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.94))
                        }
                        .environment(\.layoutDirection, .leftToRight)
                        .padding(.top, BayaanScale.ms(4))
                    }
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.vertical, BayaanScale.ms(16))

                    LazyVStack(spacing: 0) {
                        ForEach(Array(meta.surahIds.enumerated()), id: \.offset) { idx, surahId in
                            let surah = surahsById[surahId]
                            let surahName = language == .ar
                                ? (surah?.nameArabic ?? "سورة \(surahId)")
                                : (surah?.name ?? "Surah \(surahId)")
                            let rec = selectedReciter
                            CollectionTrackRow(
                                surahId: surahId,
                                surahName: surahName,
                                reciterId: rec?.id ?? "",
                                reciterSlug: rec?.slug,
                                reciterName: rec.map { language == .ar ? ($0.nameArabic ?? $0.name) : $0.name } ?? "",
                                reciterImageUrl: rec?.imageUrl,
                                rewayatLabel: selectedRewayah.map {
                                    collectionRewayahEntryDisplayName(
                                        slug: $0.slug,
                                        rawFallback: $0.displayName,
                                        engine: engine,
                                        language: language
                                    )
                                },
                                isDownloaded: false,
                                isCurrentTrack: player.currentTrackSummary?.surah == surahId && player.currentTrackSummary?.reciterId == rec?.id,
                                isPlaying: player.isActivelyPlaying,
                                optionsMenuModel: nil,
                                accessibilityId: "system_playlist_surah_\(surahId)"
                            ) {
                                playSystemPlaylist(shuffled: false, startIndex: idx)
                            }
                        }
                    }
                }
                .padding(.bottom, listBottomPadding)
            }
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(displayTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            if selectedReciter == nil {
                if let resolved = try? engine.resolveReciterForSystemPlaylist(playlistId: meta.id, seed: reciterSeed) {
                    selectedReciter = resolved.reciter
                    selectedRewayah = resolved.rewayah
                }
            }
        }
        .sheet(isPresented: sheetCoordinator == nil ? $showReciterSwitcher : Binding<Bool>.constant(false)) {
            ReciterSinglePickerSheet(
                engine: engine,
                selectedReciterId: selectedReciter?.id
            ) { rec in
                selectedReciter = rec
                selectedRewayah = (try? engine.sortReciterRewayatForProfile(reciterId: rec.id))?.first ?? rec.rewayat.first
            }
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("system_playlist_detail_\(meta.id)")
    }

    private func playSystemPlaylist(shuffled: Bool, startIndex: Int) {
        guard let rec = selectedReciter else { return }
        let rew = selectedRewayah ?? rec.rewayat.first
        let surahsById = Dictionary(uniqueKeysWithValues: engine.surahs().map { ($0.id, $0) })
        let ids = shuffled ? meta.surahIds.shuffled() : meta.surahIds
        let tracks: [AudioTrack] = ids.compactMap { sid in
            guard let url = try? engine.buildSurahAudioUrl(reciterId: rec.id, rewayahId: rew?.id, surah: sid) else {
                return nil
            }
            let surah = surahsById[sid]
            let sName = language == .ar ? (surah?.nameArabic ?? "سورة \(sid)") : (surah?.name ?? "Surah \(sid)")
            let rName = language == .ar ? (rec.nameArabic ?? rec.name) : rec.name
            return AudioTrack(
                id: "sys-\(meta.id)-\(rec.id)-\(sid)",
                source: .main,
                title: sName,
                subtitle: rName,
                artist: rName,
                artworkUrl: rec.imageUrl,
                url: url,
                surah: sid,
                reciterId: rec.id,
                rewayahId: rew?.id
            )
        }
        guard !tracks.isEmpty else { return }
        let idx = max(0, min(startIndex, tracks.count - 1))
        player.loadQueue(source: .main, tracks: tracks, startIndex: UInt32(idx), autoPlay: true)
    }
}

private struct ReciterSinglePickerSheet: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    let engine: any BayaanEngineProtocol
    let selectedReciterId: String?
    let onSelect: (CatalogReciter) -> Void

    @State private var query: String = ""

    private var reciters: [CatalogReciter] {
        let all = (try? engine.listRecitersSortedByName(arabic: language == .ar)) ?? []
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return all }
        if let ranked = try? engine.rankReciters(query: q, limit: nil, cancel: nil) {
            let byId = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
            return ranked.compactMap { byId[$0.reciterId] }
        }
        return all.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            List(reciters) { rec in
                Button {
                    onSelect(rec)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        ReciterAvatarView(name: rec.name, imageUrl: rec.imageUrl, size: 42)
                        Text(language == .ar ? (rec.nameArabic ?? rec.name) : rec.name)
                            .font(BayaanFont.ui(size: 14, weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                        Spacer()
                        if rec.id == selectedReciterId {
                            Image(systemName: "checkmark")
                                .foregroundStyle(theme.readableAccent())
                        }
                    }
                }
                .listRowBackground(theme.background)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(theme.background.ignoresSafeArea())
            .searchable(
                text: $query,
                prompt: CollectionCategoryKind.t(
                    engine,
                    "sheets:reciterPicker.searchPlaceholder",
                    fallback: "Search reciters...",
                    arFallback: "ابحث عن قارئ…",
                    language: language
                )
            )
            .navigationTitle(
                CollectionCategoryKind.t(
                    engine,
                    "sheets:selectReciter.title",
                    fallback: "Select Reciter",
                    arFallback: "اختيار القارئ",
                    language: language
                )
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(
                        CollectionCategoryKind.t(
                            engine,
                            "common:actions.close",
                            fallback: "Close",
                            arFallback: "إغلاق",
                            language: language
                        )
                    ) { dismiss() }
                }
            }
        }
    }
}
