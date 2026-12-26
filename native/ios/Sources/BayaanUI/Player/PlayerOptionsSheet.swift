import BayaanCoreModels
import SwiftUI

// MARK: - Player Options Menu Sheet (`•••` & "Learn About Surah" Info Panel)

public struct PlayerOptionsSheet: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(\.playerSheetDismissAction) private var sheetDismissAction

    public let player: BayaanAudioPlayer
    public let surah: SurahMeta?
    public let payload: PlayerOptionsPayload?
    public let onShare: (() -> Void)?
    public let onSwitchReciter: (() -> Void)?
    public let onJumpToVerse: (VerseKey) -> Void

    /// The surah that "About this surah" was opened for. The queue may go on while it is read.
    @State private var shownInfo: SurahMeta?

    private var localizationEngine: (any BayaanEngineProtocol)? {
        payload?.engine ?? player.ambientMixer.localizationEngine
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: localizationEngine, language: language, en: en, ar: ar)
    }

    @MainActor
    private func closeSheet() {
        if let sheetDismissAction {
            sheetDismissAction()
        } else {
            dismiss()
        }
    }

    public init(
        player: BayaanAudioPlayer,
        surah: SurahMeta? = nil,
        payload: PlayerOptionsPayload? = nil,
        initialShowInfo: Bool = false,
        onShare: (() -> Void)? = nil,
        onSwitchReciter: (() -> Void)? = nil,
        onJumpToVerse: @escaping (VerseKey) -> Void
    ) {
        self.player = player
        self.surah = surah
        self.payload = payload
        self._shownInfo = State(initialValue: initialShowInfo ? surah : nil)
        self.onShare = onShare
        self.onSwitchReciter = onSwitchReciter
        self.onJumpToVerse = onJumpToVerse
    }

    public var body: some View {
        let showSurahInfo = shownInfo != nil
        let surah = shownInfo ?? surah
        let track = payload?.track ?? player.playbackState.currentTrack
        let isLoved = track.map { player.isTrackLoved($0) } ?? false
        let isUpload = payload?.isUserUpload ?? false
        let isAdhkar = track?.source == .adhkar
        let isDownloaded = payload?.isDownloaded ?? false
        let isDownloading = payload?.isDownloading ?? false
        let downloadProgress = payload?.downloadProgress ?? 0
        let sheetTitle: String = {
            if showSurahInfo {
                if let surah {
                    let surahLabel = M5Formatting.surahDisplayName(surah, language: language)
                    return BayaanPlayerStudyL10n.tWith(
                        "sheets:options.aboutSurah",
                        params: [TranslationParam(key: "surah", value: surahLabel)],
                        engine: localizationEngine,
                        language: language,
                        en: "About {{surah}}",
                        ar: "عن سورة {{surah}}"
                    )
                }
                return tr("sheets:options.learnAboutSurah", en: "Learn About Surah", ar: "تعرّف على السورة")
            }
            if let track {
                return BayaanPlayerStudyL10n.localizedTrackTitle(track, engine: localizationEngine, language: language)
            }
            return tr("player:a11y.moreOptions", en: "More options", ar: "خيارات إضافية")
        }()
        let sheetSubtitle: String? = {
            if showSurahInfo {
                guard let surah else { return nil }
                if language == .ar {
                    let rev = surah.revelationPlace == .makkah
                        ? tr("common:revelation.Makkah", en: "Meccan", ar: "مكية")
                        : tr("common:revelation.Madinah", en: "Medinan", ar: "مدنية")
                    let versesText = BayaanPlayerStudyL10n.tPlural(
                        "home:surahItem.verses",
                        count: Int(surah.versesCount),
                        engine: localizationEngine,
                        language: .ar,
                        enOne: "{{count}} verse",
                        enOther: "{{count}} verses",
                        arOne: "آية واحدة",
                        arTwo: "آيتان",
                        arFew: "{{count}} آيات",
                        arMany: "{{count}} آية",
                        arOther: "{{count}} آية"
                    )
                    return "\(rev) · \(versesText)"
                }
                return surah.translatedNameEnglish
            }
            return track.map {
                BayaanPlayerStudyL10n.localizedTrackArtist($0, engine: localizationEngine, language: language)
            }
        }()
        // A payload without the action has no reciter page, so the switcher does not stand in for it.
        let effectiveGoToReciter: (() -> Void)? = if isAdhkar {
            nil
        } else if let payload {
            payload.onGoToReciter
        } else if surah != nil {
            onSwitchReciter
        } else {
            nil
        }

        // Loving needs a reciter and a surah (`canLove`), so a dhikr has no row at all.
        let showsLovedRow = surah != nil && track?.reciterId?.isEmpty == false
        let hasRowsBelowFirst = showsLovedRow || onShare != nil || effectiveGoToReciter != nil || surah != nil

        PlayerFlushActionSheet(
            title: sheetTitle,
            subtitle: sheetSubtitle,
            fixedHeightFraction: showSurahInfo ? 0.85 : nil,
            usesScrollFallback: true
        ) {
            if showSurahInfo, let surah {
                surahInfoBody(surah)
            } else {
                VStack(spacing: 0) {
                    // Grouped option card matching `PlayerOptionsSheet.tsx` & `VISUAL_SPEC_M2_M3_M4.json:1617-1623`
                    VStack(spacing: 0) {
                        if isUpload, let onEdit = payload?.onEditDetails {
                            optionRow(
                                title: tr("sheets:options.editDetails", en: "Edit Details", ar: "تعديل التفاصيل"),
                                identifier: "player_option_edit_details",
                                showDivider: hasRowsBelowFirst
                            ) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: BayaanScale.ms(16), weight: .medium))
                                    .foregroundStyle(theme.text)
                            } action: {
                                closeSheet()
                                onEdit()
                            }
                        } else if !isUpload && !isAdhkar {
                            let pct = ListeningFormatting.localizeDigits("\(Int((downloadProgress * 100).rounded()))", language: language)
                            let dlLabel: String = isDownloading
                                ? BayaanPlayerStudyL10n.tWith(
                                    "sheets:options.downloading",
                                    params: [TranslationParam(key: "percent", value: pct)],
                                    engine: localizationEngine,
                                    language: language,
                                    en: "Downloading {{percent}}%",
                                    ar: "جارٍ التنزيل {{percent}}٪"
                                )
                                : (isDownloaded
                                    ? tr("sheets:options.downloaded", en: "Downloaded", ar: "تم التنزيل")
                                    : tr("common:actions.download", en: "Download", ar: "تنزيل"))
                            optionRow(
                                title: dlLabel,
                                identifier: "player_option_download",
                                showDivider: hasRowsBelowFirst
                            ) {
                                if isDownloading {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(theme.text)
                                } else if isDownloaded {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: BayaanScale.ms(17), weight: .semibold))
                                        .foregroundStyle(theme.text)
                                } else {
                                    Image(systemName: "arrow.down")
                                        .font(.system(size: BayaanScale.ms(17), weight: .medium))
                                        .foregroundStyle(theme.text)
                                }
                            } action: {
                                // The sheet stays open: the row shows the progress, then the check.
                                guard !isDownloaded && !isDownloading else { return }
                                payload?.onDownload?()
                            }
                        }

                        if surah != nil, track?.reciterId?.isEmpty == false {
                            optionRow(
                                title: tr("sheets:options.addToCollection", en: "Add to Collection", ar: "إضافة إلى مكتبتي"),
                                identifier: "player_option_add_to_collection",
                                showDivider: true
                            ) {
                                Image(systemName: "plus.circle")
                                    .font(.system(size: BayaanScale.ms(18), weight: .regular))
                                    .foregroundStyle(theme.text)
                            } action: {
                                payload?.onAddToCollection?()
                                closeSheet()
                            }
                        }

                        if showsLovedRow {
                            optionRow(
                                title: isLoved
                                    ? tr("sheets:options.removeFromLoved", en: "Remove from Loved", ar: "إزالة من المحبّبة")
                                    : tr("sheets:options.addToLoved", en: "Add to Loved", ar: "إضافة إلى المحبّبة"),
                                identifier: "player_option_love",
                                showDivider: (onShare != nil || effectiveGoToReciter != nil || surah != nil)
                            ) {
                                BayaanIconView(
                                    .heart,
                                    size: BayaanScale.ms(18),
                                    color: isLoved ? theme.error : theme.text,
                                    filled: isLoved
                                )
                            } action: {
                                if let track { player.toggleLove(track) }
                            }
                        }

                        if let onShare {
                            optionRow(
                                title: tr("common:actions.share", en: "Share", ar: "مشاركة"),
                                identifier: "player_option_share",
                                showDivider: (effectiveGoToReciter != nil || surah != nil)
                            ) {
                                BayaanIconView(.share, size: BayaanScale.ms(18), color: theme.text)
                            } action: {
                                onShare()
                            }
                        }

                        if let onGoToReciter = effectiveGoToReciter {
                            optionRow(
                                title: tr("sheets:options.goToReciter", en: "Go to Reciter", ar: "الانتقال إلى القارئ"),
                                identifier: "player_option_go_to_reciter",
                                showDivider: surah != nil
                            ) {
                                Image(systemName: "person")
                                    .font(.system(size: BayaanScale.ms(18), weight: .regular))
                                    .foregroundStyle(theme.text)
                            } action: {
                                closeSheet()
                                onGoToReciter()
                            }
                        }

                        if surah != nil {
                            optionRow(
                                title: tr("sheets:options.learnAboutSurah", en: "Learn About Surah", ar: "تعرّف على السورة"),
                                identifier: "player_option_surah_info",
                                showDivider: false
                            ) {
                                FeatherInfoIcon(size: BayaanScale.ms(18), color: theme.text)
                            } action: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    shownInfo = surah
                                }
                            }
                        }
                    }
                    .background(
                        theme.text.opacity(0.04),
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            .stroke(theme.text.opacity(0.06), lineWidth: 1)
                            .allowsHitTesting(false)
                    )
                    .padding(.horizontal, BayaanScale.ms(16))
                }
                .padding(.top, BayaanScale.ms(16))
                .padding(.bottom, BayaanScale.ms(28))
            }
        }
    }

    private func optionRow<Icon: View>(
        title: String,
        identifier: String,
        showDivider: Bool,
        @ViewBuilder icon: () -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: BayaanScale.ms(10)) {
                    icon()
                        .frame(width: BayaanScale.ms(22), height: BayaanScale.ms(22))
                    Text(title)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                    Spacer()
                }
                .padding(.vertical, BayaanScale.ms(11))
                .padding(.horizontal, BayaanScale.ms(14))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(identifier)

            if showDivider {
                Rectangle()
                    .fill(theme.text.opacity(0.06))
                    .frame(height: 1)
                    .padding(.horizontal, BayaanScale.ms(14))
            }
        }
    }

    private func surahInfoBody(_ surah: SurahMeta) -> some View {
        let versesValue = ListeningFormatting.localizeDigits("\(surah.versesCount)", language: language)
        let revelationValue = surah.revelationPlace == .makkah
            ? tr("common:revelation.Makkah", en: "Meccan", ar: "مكية")
            : tr("common:revelation.Madinah", en: "Medinan", ar: "مدنية")
        let numberValue = ListeningFormatting.localizeDigits("\(surah.id)", language: language)

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(16)) {
                HStack(spacing: BayaanScale.ms(12)) {
                    statPill(
                        title: tr("home:hero.verses", en: "Verses", ar: "آيات"),
                        value: versesValue
                    )
                    statPill(
                        title: tr("home:surahItem.columnRevelation", en: "Revelation", ar: "النزول"),
                        value: revelationValue
                    )
                    statPill(
                        title: tr("home:hero.number", en: "Number", ar: "الرقم"),
                        value: numberValue
                    )
                }

                SurahInfoArticleView(surah: surah)
                    .padding(BayaanScale.ms(16))
                    .background(theme.groupedCardColor, in: RoundedRectangle(cornerRadius: BayaanScale.ms(18), style: .continuous))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("player_surah_info_article")

                Button {
                    closeSheet()
                    onJumpToVerse(VerseKey(surah: surah.id, ayah: 1))
                } label: {
                    Text(tr("sheets:whichAyah.openMushaf", en: "Open in mushaf", ar: "افتح في المصحف"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .bold, language: language))
                        .foregroundStyle(theme.background)
                        .frame(maxWidth: .infinity)
                        .frame(height: BayaanScale.ms(50))
                        .background(theme.text, in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
                }
                .buttonStyle(BayaanPressScaleStyle())
                .accessibilityIdentifier("player_surah_info_read_button")
            }
            .padding(BayaanScale.ms(20))
        }
    }

    private func statPill(title: String, value: String) -> some View {
        VStack(spacing: BayaanScale.ms(4)) {
            Text(value)
                .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .bold, language: language))
                .foregroundStyle(theme.text)
            Text(title)
                .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .medium, language: language))
                .foregroundStyle(theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, BayaanScale.ms(12))
        .background(theme.text.opacity(0.05), in: RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous))
    }
}
