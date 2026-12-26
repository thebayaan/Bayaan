import BayaanCoreModels
import SwiftUI

// MARK: - Upload Display Text (`UploadsTabContent.tsx:54-110`)

/// Texts for one upload on a reciter's My Uploads tab. Its name is `UserCollectionStore.displayTitle(for:)`.
enum ReciterUploadText {
    /// `displayTitle` with the surah number in front, as the surah rows show it.
    static func numberedTitle(
        _ upload: UserAudioUpload,
        displayTitle: String,
        engine: any BayaanEngineProtocol
    ) -> String {
        guard upload.uploadType == .surah, let surahId = upload.surahId else { return displayTitle }
        return "\(M5Formatting.formatInt(Int(surahId), engine: engine)). \(displayTitle)"
    }

    static func subtitle(
        _ upload: UserAudioUpload,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        var parts: [String] = []
        switch upload.uploadType {
        case .surah:
            if !upload.rewayahId.isEmpty {
                parts.append(
                    M5Formatting.localizedRewayahName(
                        slug: upload.rewayahId,
                        fallback: upload.rewayahId,
                        engine: engine,
                        language: language
                    )
                )
            }
            if let style = upload.style, !style.isEmpty {
                parts.append(M5Formatting.localizedRecitationStyleRaw(style, engine: engine, language: language))
            }
        case .other:
            break
        case nil:
            parts.append(
                BayaanLocalizedText.t(
                    engine,
                    "player:uploads.untagged",
                    language: language,
                    en: "Untagged",
                    ar: "غير مصنّفة"
                )
            )
        }
        if let duration = collectionFormatDurationMs(upload.durationMs, language: language, engine: engine) {
            parts.append(duration)
        }
        return parts.joined(separator: " · ")
    }

    static func verseLabel(
        _ upload: UserAudioUpload,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String? {
        guard let start = upload.startAyah else { return nil }
        if let end = upload.endAyah {
            return engine.localizeDigits(language: language, text: "\(start)-\(end)")
        }
        let verse = engine.localizeDigits(language: language, text: "\(start)")
        return BayaanLocalizedText.tWith(
            engine,
            "player:queue.verseShort",
            params: [TranslationParam(key: "verse", value: verse)],
            language: language,
            en: "v\(verse)",
            ar: "آية \(verse)"
        )
    }

    /// Verse range, recording type and (for non-surah audio only) category.
    static func tags(
        _ upload: UserAudioUpload,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> [String] {
        var tags: [String] = []
        if let verses = verseLabel(upload, engine: engine, language: language) {
            tags.append(verses)
        }
        if let recordingType = upload.recordingType {
            tags.append(recordingTypeLabel(recordingType, engine: engine, language: language))
        }
        if upload.uploadType == .other, let category = upload.category {
            tags.append(categoryLabel(category, engine: engine, language: language))
        }
        return tags
    }

    static func matches(
        _ upload: UserAudioUpload,
        query: String,
        displayTitle: String,
        engine: any BayaanEngineProtocol
    ) -> Bool {
        numberedTitle(upload, displayTitle: displayTitle, engine: engine).localizedCaseInsensitiveContains(query)
            || upload.title.localizedCaseInsensitiveContains(query)
            || upload.originalFilename.localizedCaseInsensitiveContains(query)
    }

    private static func recordingTypeLabel(
        _ type: UploadRecordingTypeKind,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        switch type {
        case .salah:
            return BayaanLocalizedText.t(
                engine,
                "player:uploads.recordingType.salah",
                language: language,
                en: "Salah",
                ar: "صلاة"
            )
        case .studio:
            return BayaanLocalizedText.t(
                engine,
                "player:uploads.recordingType.studio",
                language: language,
                en: "Studio",
                ar: "استوديو"
            )
        }
    }

    private static func categoryLabel(
        _ category: UserUploadCategoryKind,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        let arabic: String
        switch category {
        case .dua: arabic = "دعاء"
        case .lecture: arabic = "محاضرة"
        case .tafsir: arabic = "تفسير"
        case .other: arabic = "أخرى"
        }
        return BayaanLocalizedText.t(
            engine,
            "sheets:uploads.categories.\(category.rawValue)",
            language: language,
            en: category.rawValue.capitalized,
            ar: arabic
        )
    }
}

// MARK: - Upload Options (`uploadOptions.tsx:59-155`)

enum ReciterUploadAction: String, Sendable {
    case play
    case organize
    case queue
    case love
    case collection
    case surahInfo = "surah_info"
    case delete
}

/// The one option list behind an upload's `•••` button, its now-playing bars and its long press.
@MainActor
enum ReciterUploadOptions {
    static func items(
        hasSurah: Bool,
        isLoved: Bool,
        engine: any BayaanEngineProtocol,
        language: LanguageCode,
        perform: @escaping (ReciterUploadAction) -> Void
    ) -> [CollectionOptionItem] {
        func item(
            _ action: ReciterUploadAction,
            _ key: String,
            en: String,
            ar: String,
            systemImage: String,
            isDestructive: Bool = false
        ) -> CollectionOptionItem {
            CollectionOptionItem(
                id: action.rawValue,
                label: BayaanLocalizedText.t(engine, key, language: language, en: en, ar: ar),
                systemImage: systemImage,
                isDestructive: isDestructive
            ) {
                perform(action)
            }
        }

        var items: [CollectionOptionItem] = [
            item(.play, "sheets:options.playNow", en: "Play Now", ar: "تشغيل الآن", systemImage: "play"),
            item(
                .organize,
                "sheets:options.editDetails",
                en: "Edit Details",
                ar: "تعديل التفاصيل",
                systemImage: "slider.horizontal.3"
            ),
            item(
                .queue,
                "sheets:options.addToQueue",
                en: "Add to Queue",
                ar: "إضافة إلى قائمة الانتظار",
                systemImage: "text.badge.plus"
            ),
        ]
        // Loved and Collection hold surahs, so a recording without one cannot go there.
        if hasSurah {
            items.append(
                isLoved
                    ? item(
                        .love,
                        "sheets:options.removeFromLoved",
                        en: "Remove from Loved",
                        ar: "إزالة من المحبّبة",
                        systemImage: "heart.fill"
                    )
                    : item(
                        .love,
                        "sheets:options.addToLoved",
                        en: "Add to Loved",
                        ar: "إضافة إلى المحبّبة",
                        systemImage: "heart"
                    )
            )
            items.append(
                item(
                    .collection,
                    "sheets:options.addToCollection",
                    en: "Add to Collection",
                    ar: "إضافة إلى مكتبتي",
                    systemImage: "plus.circle"
                )
            )
            items.append(
                item(
                    .surahInfo,
                    "sheets:options.learnAboutSurah",
                    en: "Learn About Surah",
                    ar: "تعرّف على السورة",
                    systemImage: "info.circle"
                )
            )
        }
        items.append(
            item(
                .delete,
                "common:actions.delete",
                en: "Delete",
                ar: "حذف",
                systemImage: "trash",
                isDestructive: true
            )
        )
        return items
    }
}

// MARK: - Upload Row & Card

struct ReciterUploadRowView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let upload: UserAudioUpload
    let displayTitle: String
    let isLoved: Bool
    let engine: any BayaanEngineProtocol
    let player: BayaanAudioPlayer
    let menu: OptionsMenuModel
    let onPlay: () -> Void
    let onPhoneOptions: (() -> Void)?

    var body: some View {
        HStack(spacing: 0) {
            // `forceNativeMenu`: the phone fallback listens beside the button, so lifting the finger
            // after the long press would also start playback.
            OptionsMenuView(model: menu, trigger: .longPress, forceNativeMenu: true, label: { playZone })

            OptionsMenuView(
                model: menu,
                trigger: .tap,
                accessibilityLabel: BayaanLocalizedText.t(
                    engine,
                    "player:a11y.moreOptions",
                    language: language,
                    en: "More options",
                    ar: "خيارات إضافية"
                ),
                accessibilityIdentifier: "reciter_upload_options_\(upload.id)",
                onPhoneFallback: onPhoneOptions
            ) {
                ReciterUploadOptionsIcon(uploadId: upload.id, surahId: upload.surahId, player: player)
            }
            .padding(.trailing, BayaanScale.ms(6))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reciter_upload_row_\(upload.id)")
    }

    private var playZone: some View {
        Button(action: onPlay) {
            HStack(spacing: BayaanScale.ms(12)) {
                ZStack {
                    RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                        .fill(theme.text.opacity(0.08))
                    M5FeatherIconView(.music, size: BayaanScale.ms(18), color: theme.text)
                }
                .frame(width: BayaanScale.ms(40), height: BayaanScale.ms(40))

                textColumn
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, BayaanScale.ms(16))
            .padding(.vertical, BayaanScale.ms(10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var textColumn: some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(3)) {
            HStack(spacing: BayaanScale.ms(6)) {
                ReciterUploadTitleText(
                    text: ReciterUploadText.numberedTitle(upload, displayTitle: displayTitle, engine: engine),
                    size: BayaanScale.ms(13.5),
                    lineLimit: 1,
                    isCurrent: player.currentTrackSummary?.id == "upload-\(upload.id)",
                    surahId: upload.surahId
                )
                .truncationMode(.middle)

                if isLoved {
                    M5FeatherIconView(.heart, size: BayaanScale.ms(12), color: theme.text, filled: true)
                }

                ReciterUploadTagPills(tags: ReciterUploadText.tags(upload, engine: engine, language: language))
                    .fixedSize()
            }

            Text(ReciterUploadText.subtitle(upload, engine: engine, language: language))
                .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .medium, language: language))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
        }
    }
}

struct ReciterUploadCardView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let upload: UserAudioUpload
    let displayTitle: String
    let engine: any BayaanEngineProtocol
    let player: BayaanAudioPlayer
    let menu: OptionsMenuModel
    let onPlay: () -> Void

    private var isCurrent: Bool {
        player.currentTrackSummary?.id == "upload-\(upload.id)"
    }

    var body: some View {
        OptionsMenuView(
            model: menu,
            trigger: .longPress,
            accessibilityIdentifier: "reciter_upload_card_\(upload.id)",
            forceNativeMenu: true,
            label: { cardButton }
        )
    }

    private var cardButton: some View {
        Button(action: onPlay) {
            cardBody
        }
        .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.96))
    }

    private var cardBody: some View {
        cardContent
            .padding(BayaanScale.ms(10))
            .frame(maxWidth: .infinity, minHeight: BayaanScale.ms(130))
            .background {
                SurahGradientMesh(
                    palette: SurahMeshPalettes.palette(forKey: upload.id),
                    isDark: theme.isDarkMode
                )
            }
            .overlay(alignment: .bottomTrailing) {
                if isCurrent {
                    PlayerNowPlayingIndicator(
                        isPlaying: player.isActivelyPlaying,
                        surahId: Int(upload.surahId ?? 0)
                    )
                    .padding(BayaanScale.ms(8))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: BayaanScale.ms(18), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(18), style: .continuous)
                    .stroke(theme.text.opacity(0.08), lineWidth: 1)
            )
    }

    private var cardContent: some View {
        let glyph = upload.surahId.map { BayaanSurahCalligraphy.glyph(for: $0) } ?? ""
        let tags = ReciterUploadText.tags(upload, engine: engine, language: language)

        return VStack(spacing: BayaanScale.ms(4)) {
            M5FeatherIconView(.music, size: BayaanScale.ms(22), color: theme.text)

            ReciterUploadTitleText(
                text: displayTitle,
                size: BayaanScale.ms(12),
                lineLimit: 2,
                isCurrent: isCurrent,
                surahId: upload.surahId
            )
            .multilineTextAlignment(.center)

            if glyph.isEmpty {
                Text(ReciterUploadText.subtitle(upload, engine: engine, language: language))
                    .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .medium, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
            } else {
                Text(glyph)
                    .font(BayaanSurahCalligraphy.font(size: BayaanScale.ms(14)))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .accessibilityHidden(true)
            }

            if !tags.isEmpty {
                ReciterUploadTagPills(tags: tags)
            }
        }
    }
}

/// Options glyph, or the now-playing bars for the current upload. It reads the player itself:
/// the native menu compares only its entries, so a label built from the row's values would go stale.
private struct ReciterUploadOptionsIcon: View {
    @Environment(\.bayaanTheme) private var theme

    let uploadId: String
    let surahId: UInt16?
    let player: BayaanAudioPlayer

    var body: some View {
        Group {
            if player.currentTrackSummary?.id == "upload-\(uploadId)" {
                PlayerNowPlayingIndicator(isPlaying: player.isActivelyPlaying, surahId: Int(surahId ?? 0))
            } else {
                M5FeatherIconView(.moreHorizontal, size: BayaanScale.ms(18), color: theme.text)
            }
        }
        .frame(width: BayaanScale.ms(44), height: BayaanScale.ms(44))
        .contentShape(Rectangle())
    }
}

/// Title that takes the playing gradient of the surah rows while its upload is current.
private struct ReciterUploadTitleText: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let text: String
    let size: CGFloat
    let lineLimit: Int
    let isCurrent: Bool
    let surahId: UInt16?

    private var titleStyle: AnyShapeStyle {
        guard isCurrent else { return AnyShapeStyle(theme.text) }
        let seed = Int(surahId ?? 0)
        let colors = theme.isDarkMode
            ? M5GradientPalette.pair(for: seed)
            : SurahActiveTitlePalette.lightPair(for: seed)
        return AnyShapeStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
    }

    var body: some View {
        Text(text)
            .font(BayaanFont.ui(size: size, weight: .bold, language: language))
            .foregroundStyle(titleStyle)
            .lineLimit(lineLimit)
    }
}

private struct ReciterUploadTagPills: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let tags: [String]

    var body: some View {
        HStack(spacing: BayaanScale.ms(5)) {
            ForEach(tags, id: \.self) { tag in
                Text(tag)
                    .font(BayaanFont.ui(size: BayaanScale.ms(9.5), weight: .semibold, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, BayaanScale.ms(6))
                    .padding(.vertical, BayaanScale.ms(2))
                    .background(
                        theme.text.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(5), style: .continuous)
                    )
            }
        }
    }
}

// MARK: - Delete Confirmation & Fallback Sheets

/// Presentations opened by the upload options. The two sheets are used only without a sheet coordinator.
struct ReciterUploadPresentationsModifier: ViewModifier {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let engine: any BayaanEngineProtocol
    let collectionStore: UserCollectionStore
    let onOpenSurahInMushaf: ((UInt16) -> Void)?
    let displayTitle: (UserAudioUpload) -> String
    let onDelete: (UserAudioUpload) -> Void
    @Binding var deletingUpload: UserAudioUpload?
    @Binding var selectPlaylistTrack: PlaylistTrackItem?
    @Binding var surahInfoTarget: SurahMeta?

    func body(content: Content) -> some View {
        content
            .sheet(item: $selectPlaylistTrack) { track in
                SelectPlaylistSheetView(engine: engine, collectionStore: collectionStore, track: track)
                    .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                    .environment(\.bayaanLanguage, language)
            }
            .sheet(item: $surahInfoTarget) { surah in
                CollectionSurahInfoSheetView(surah: surah, onOpenInMushaf: openVerse)
                    .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                    .environment(\.bayaanLanguage, language)
            }
            .confirmationDialog(
                deleteTitle,
                isPresented: isConfirmingDelete,
                titleVisibility: .visible,
                presenting: deletingUpload
            ) { upload in
                Button(deleteLabel, role: .destructive) {
                    onDelete(upload)
                }
                Button(cancelLabel, role: .cancel) {}
            } message: { upload in
                Text(deleteMessage(for: upload))
            }
    }

    private var openVerse: ((VerseKey) -> Void)? {
        guard let onOpenSurahInMushaf else { return nil }
        return { key in onOpenSurahInMushaf(key.surah) }
    }

    private var isConfirmingDelete: Binding<Bool> {
        Binding(
            get: { deletingUpload != nil },
            set: { if !$0 { deletingUpload = nil } }
        )
    }

    private var deleteTitle: String {
        BayaanLocalizedText.t(
            engine,
            "sheets:uploads.deleteTitle",
            language: language,
            en: "Delete Recitation",
            ar: "حذف التلاوة"
        )
    }

    private var deleteLabel: String {
        BayaanLocalizedText.t(engine, "common:actions.delete", language: language, en: "Delete", ar: "حذف")
    }

    private var cancelLabel: String {
        BayaanLocalizedText.t(engine, "common:actions.cancel", language: language, en: "Cancel", ar: "إلغاء")
    }

    private func deleteMessage(for upload: UserAudioUpload) -> String {
        let title = displayTitle(upload)
        return BayaanLocalizedText.tWith(
            engine,
            "sheets:uploads.deleteMessage",
            params: [TranslationParam(key: "title", value: title)],
            language: language,
            en: "Are you sure you want to delete \"\(title)\"?",
            ar: "هل أنت متأكد من حذف «\(title)»؟"
        )
    }
}
