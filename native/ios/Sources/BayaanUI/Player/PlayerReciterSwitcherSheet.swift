import BayaanCoreModels
import SwiftUI

// MARK: - Reciter & Rewayah Switcher Sheet

public struct PlayerReciterSwitcherSheet: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(\.playerSheetDismissAction) private var sheetDismissAction

    public let player: BayaanAudioPlayer
    public let engine: any BayaanEngineProtocol
    public let surahNumber: UInt16

    private struct StreamRowItem: Identifiable {
        let id: String
        let reciter: CatalogReciter
        let stream: CatalogRewayatStream
        let displayName: String
        let subtitle: String
    }

    @State private var query: String = ""
    @State private var cachedSurahMeta: SurahMeta?
    @State private var cachedItems: [StreamRowItem] = []

    public init(player: BayaanAudioPlayer, engine: any BayaanEngineProtocol, surahNumber: UInt16) {
        self.player = player
        self.engine = engine
        self.surahNumber = surahNumber
    }

    @MainActor
    private func closeSheet() {
        if let sheetDismissAction {
            sheetDismissAction()
        } else {
            dismiss()
        }
    }

    @MainActor
    private func refreshCachedSurahMeta() {
        cachedSurahMeta = try? engine.surah(number: surahNumber)
    }

    private func localizedStreamSubtitle(_ stream: CatalogRewayatStream) -> String {
        let fallbackName = stream.displayName.isEmpty ? stream.rawName : stream.displayName
        let rewayahLabel = M5Formatting.localizedRewayahName(
            slug: stream.slug,
            fallback: fallbackName,
            engine: engine,
            language: language
        )
        let styleLabel = stream.rawStyle.isEmpty
            ? M5Formatting.localizedRecitationStyle(stream.style, engine: engine, language: language)
            : M5Formatting.localizedRecitationStyleRaw(stream.rawStyle, engine: engine, language: language)
        if rewayahLabel.isEmpty { return styleLabel }
        if styleLabel.isEmpty { return rewayahLabel }
        return "\(rewayahLabel) · \(styleLabel)"
    }

    /// Searched as the other reciter pickers are: `searchReciters` does not fold Arabic letters.
    @MainActor
    static func reciters(matching query: String, engine: any BayaanEngineProtocol) -> [CatalogReciter] {
        let all = (try? engine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        )) ?? []
        return BayaanCustomReciterPickerSheetView.reciters(in: all, matching: query, engine: engine)
    }

    /// The streams a search names. Words of the reciter's own name pick the reciter, the others name
    /// a rewayah or style (RN lists one row per rewayah, `MushafReciterPickerSheet.tsx`). All of
    /// them when none holds those words, as after a misspelt name.
    static func streams(
        of reciter: CatalogReciter,
        matching query: String,
        label: (CatalogRewayatStream) -> String
    ) -> [CatalogRewayatStream] {
        let names = searchFolded("\(reciter.name) \(reciter.nameArabic ?? "")")
        let words = searchFolded(query)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { !names.contains($0) }
        guard !words.isEmpty else { return reciter.rewayat }
        let named = reciter.rewayat.filter { stream in
            let text = searchFolded(
                [stream.rawName, stream.displayName, stream.slug, stream.rawStyle, label(stream)]
                    .joined(separator: " ")
            )
            return words.allSatisfy { text.contains($0) }
        }
        return named.isEmpty ? reciter.rewayat : named
    }

    private static func searchFolded(_ text: String) -> String {
        var folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        folded.removeAll { "'’‘`ʿʾ".contains($0) }
        return folded
    }

    @MainActor
    private func refreshCachedReciters() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let reciters = Self.reciters(matching: trimmed, engine: engine)

        let activeRecId = player.playbackState.currentTrack?.reciterId
        let activeRewId = player.playbackState.currentTrack?.rewayahId

        var rows: [StreamRowItem] = []
        rows.reserveCapacity(reciters.count)
        for reciter in reciters {
            let displayName = M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
            let named = Self.streams(of: reciter, matching: trimmed) { stream in
                let arabic = M5Formatting.localizedRewayahName(
                    slug: stream.slug,
                    fallback: "",
                    engine: engine,
                    language: .ar
                )
                return "\(localizedStreamSubtitle(stream)) \(arabic)"
            }
            let eligibleStreams = named.filter { stream in
                stream.surahList.isEmpty
                    || stream.surahTotal >= 114
                    || stream.surahList.contains(surahNumber)
            }
            for stream in eligibleStreams {
                rows.append(
                    StreamRowItem(
                        id: "\(reciter.id)|\(stream.id)",
                        reciter: reciter,
                        stream: stream,
                        displayName: displayName,
                        subtitle: localizedStreamSubtitle(stream)
                    )
                )
            }
        }

        // Pin active reciter+rewayah at top when not searching so the user immediately sees their current selection.
        if trimmed.isEmpty, let activeRecId {
            rows.sort { lhs, rhs in
                let lhsActive = lhs.reciter.id == activeRecId && (activeRewId == nil || lhs.stream.id == activeRewId)
                let rhsActive = rhs.reciter.id == activeRecId && (activeRewId == nil || rhs.stream.id == activeRewId)
                if lhsActive != rhsActive { return lhsActive }
                return false
            }
        }
        cachedItems = rows
    }

    @MainActor
    private func selectStream(_ reciter: CatalogReciter, _ stream: CatalogRewayatStream) {
        #if os(iOS)
        BayaanHaptics.impact(.light)
        #endif
        let allSurahs = engine.surahs()
        let availableIds = Set(stream.surahList)
        let queuedSurahs = availableIds.isEmpty
            ? allSurahs
            : allSurahs.filter { availableIds.contains($0.id) }
        let tracks: [AudioTrack] = queuedSurahs.compactMap { s in
            let padded = String(format: "%03d", s.id)
            let cleanBase = stream.serverUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let urlStr = (try? engine.buildSurahAudioUrlFromServer(
                serverUrl: stream.serverUrl,
                rewayatId: stream.id,
                surah: s.id
            )) ?? "\(cleanBase)/\(padded).mp3"
            let localizedArtist = M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
            let localizedTitle = M5Formatting.surahDisplayName(s, language: language)
            return AudioTrack(
                id: "\(reciter.id)-\(stream.id)-\(s.id)",
                source: .main,
                title: localizedTitle,
                subtitle: stream.displayName,
                artist: localizedArtist,
                artworkUrl: reciter.imageUrl,
                url: urlStr,
                durationMs: UInt64(s.versesCount) * 8_000,
                surah: s.id,
                ayah: 1,
                reciterId: reciter.id,
                rewayahId: stream.id
            )
        }
        let rewayahName = stream.displayName.isEmpty ? stream.rawName : stream.displayName
        if !tracks.isEmpty {
            let startIdx = tracks.firstIndex(where: { $0.surah == surahNumber }) ?? 0
            player.playPlaylist(tracks: tracks, startIndex: UInt32(startIdx), autoPlay: true)
            player.loadLiveTimestamps(
                rewayahId: stream.id,
                surah: tracks[startIdx].surah ?? surahNumber,
                reciterRewayahName: rewayahName
            )
        } else if let surahMeta = cachedSurahMeta {
            player.playSurah(
                surahMeta,
                reciterId: reciter.id,
                reciterName: M5Formatting.reciterDisplayName(reciter, engine: engine, language: language),
                rewayahId: stream.id,
                audioBaseUrl: stream.serverUrl,
                rewayahSubtitle: rewayahName
            )
        }
        closeSheet()
    }

    public var body: some View {
        let surahMeta = cachedSurahMeta
        let activeReciterId = player.playbackState.currentTrack?.reciterId
        let activeRewayahId = player.playbackState.currentTrack?.rewayahId
        let sheetTitle = BayaanPlayerStudyL10n.t(
            "reader:playerBar.changeReciterButton",
            engine: engine,
            language: language,
            en: "Change Reciter",
            ar: "تغيير القارئ"
        )
        let sheetSubtitle: String? = surahMeta.map {
            language == .ar ? $0.nameArabic : "\($0.name) · \($0.nameArabic)"
        }
        let searchPlaceholder = BayaanPlayerStudyL10n.t(
            "sheets:reciterPicker.searchPlaceholder",
            engine: engine,
            language: language,
            en: "Search reciters...",
            ar: "ابحث عن قارئ…"
        )
        let clearLabel = BayaanPlayerStudyL10n.t(
            "common:actions.clear",
            engine: engine,
            language: language,
            en: "Clear",
            ar: "مسح"
        )
        let emptyLabel = BayaanPlayerStudyL10n.t(
            "sheets:reciterPicker.empty",
            engine: engine,
            language: language,
            en: "No reciters found",
            ar: "لم يُعثر على قرّاء"
        )

        PlayerFlushActionSheet(
            title: sheetTitle,
            subtitle: sheetSubtitle,
            fixedHeightFraction: 0.85,
            usesScrollFallback: false
        ) {
            VStack(spacing: BayaanScale.ms(8)) {
                // Search bar matching `ReciterPickerSheet.tsx:160-174`
                HStack(spacing: BayaanScale.ms(8)) {
                    BayaanIconView(.search, size: BayaanScale.ms(16), color: theme.textSecondary)
                    TextField(searchPlaceholder, text: $query)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .regular, language: language))
                        .foregroundStyle(theme.text)
                        .autocorrectionDisabled(true)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .accessibilityIdentifier("reciter_switcher_search")
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: BayaanScale.ms(15)))
                                .foregroundStyle(theme.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(clearLabel)
                    }
                }
                .padding(.horizontal, BayaanScale.ms(12))
                .padding(.vertical, BayaanScale.ms(10))
                .background(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        .fill(theme.text.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
                )
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.top, BayaanScale.ms(10))

                ScrollView(showsIndicators: false) {
                    if cachedItems.isEmpty {
                        Text(emptyLabel)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, BayaanScale.ms(40))
                    } else {
                        LazyVStack(spacing: BayaanScale.ms(6)) {
                            ForEach(cachedItems) { item in
                                let isSelected = activeReciterId == item.reciter.id
                                    && (activeRewayahId == nil || activeRewayahId == item.stream.id)
                                Button {
                                    selectStream(item.reciter, item.stream)
                                } label: {
                                    HStack(spacing: BayaanScale.ms(12)) {
                                        ReciterAvatarView(
                                            name: item.reciter.name,
                                            imageUrl: item.reciter.imageUrl,
                                            size: BayaanScale.ms(46)
                                        )

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.displayName)
                                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                                .foregroundStyle(theme.text)
                                                .lineLimit(1)
                                            if !item.subtitle.isEmpty {
                                                Text(item.subtitle)
                                                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                                                    .foregroundStyle(theme.textSecondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                        ZStack {
                                            Circle()
                                                .fill(isSelected ? theme.text.opacity(0.06) : Color.clear)
                                                .frame(width: BayaanScale.ms(26), height: BayaanScale.ms(26))
                                                .overlay(
                                                    Circle()
                                                        .strokeBorder(theme.text.opacity(0.12), lineWidth: 1.5)
                                                )
                                            if isSelected {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: BayaanScale.ms(12), weight: .bold))
                                                    .foregroundStyle(theme.text)
                                            }
                                        }
                                    }
                                    .padding(.vertical, BayaanScale.ms(6))
                                    .padding(.horizontal, BayaanScale.ms(14))
                                    .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("reciter_switcher_stream_\(item.reciter.id)_\(item.stream.id)")
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(10))
                        .padding(.top, BayaanScale.ms(4))
                        .padding(.bottom, BayaanScale.ms(24))
                    }
                }
            }
        }
        .onAppear {
            refreshCachedSurahMeta()
            refreshCachedReciters()
        }
        .onChange(of: surahNumber) { _, _ in
            refreshCachedSurahMeta()
            refreshCachedReciters()
        }
        .onChange(of: query) { _, _ in
            refreshCachedReciters()
        }
        .onChange(of: language) { _, _ in
            refreshCachedSurahMeta()
            refreshCachedReciters()
        }
    }
}
