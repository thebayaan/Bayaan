import BayaanCoreModels
import SwiftUI

// MARK: - Upload Row Text (`uploads.tsx:86-108`, `UploadOptionsSheet.tsx:69-116`)

/// The lines under an upload's title. Its tags and numbered title are in `ReciterUploadText`.
enum UploadRowText {
    /// Nil without a reciter, or when the stored reciter no longer exists.
    @MainActor
    static func reciterName(
        _ upload: UserAudioUpload,
        catalogReciter: CatalogReciter?,
        store: UserCollectionStore,
        language: LanguageCode
    ) -> String? {
        if let catalogReciter {
            return M5Formatting.reciterDisplayName(catalogReciter, engine: store.engine, language: language)
        }
        guard let customId = upload.customReciterId, !customId.isEmpty else { return nil }
        let name = store.localizedReciterName(for: upload, language: language)
        // The store returns the id when it cannot find a name.
        return name == customId ? nil : name
    }

    static func subtitle(
        _ upload: UserAudioUpload,
        reciterName: String?,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        var parts: [String] = []
        if let reciterName {
            parts.append(reciterName)
        }
        if upload.uploadType == nil {
            parts.append(
                CollectionCategoryKind.t(
                    engine,
                    "collection:uploadsScreen.untagged",
                    fallback: "Untagged",
                    arFallback: "غير مصنّف",
                    language: language
                )
            )
        }
        if parts.isEmpty {
            parts.append(fileName(upload))
        }
        if let duration = collectionFormatDurationMs(upload.durationMs, language: language, engine: engine) {
            parts.append(duration)
        }
        return parts.joined(separator: " · ")
    }

    /// Imports store a rewayah for every file, but only a surah recitation has one.
    static func rewayahLine(
        _ upload: UserAudioUpload,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String? {
        guard upload.uploadType == .surah, !upload.rewayahId.isEmpty else { return nil }
        var parts = [
            BayaanUploadMetadataOptions.localizedRewayah(upload.rewayahId, engine: engine, language: language),
        ]
        if let style = upload.style, !style.isEmpty {
            parts.append(collectionRecitationStyleDisplayName(style, engine: engine, language: language))
        }
        return parts.joined(separator: " · ")
    }

    static func optionsSubtitle(
        _ upload: UserAudioUpload,
        reciterName: String?,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        let parts: [String?] = [
            reciterName,
            typeLabel(upload, engine: engine, language: language),
            versesLabel(upload, engine: engine, language: language),
            recordingLabel(upload, engine: engine, language: language),
            collectionFormatDurationMs(upload.durationMs, language: language, engine: engine),
        ]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    private static func fileName(_ upload: UserAudioUpload) -> String {
        let stem = (upload.originalFilename as NSString).deletingPathExtension
        // Older share imports are stored under a UUID, with the real name in the title.
        return UUID(uuidString: stem) != nil ? upload.title : stem
    }

    private static func typeLabel(
        _ upload: UserAudioUpload,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String? {
        switch upload.uploadType {
        case .surah:
            return nil
        case .other:
            return upload.category.map {
                BayaanUploadMetadataOptions.localizedCategory($0, engine: engine, language: language)
            }
        case nil:
            return CollectionCategoryKind.t(
                engine,
                "sheets:uploads.untagged",
                fallback: "Untagged",
                arFallback: "غير مصنّف",
                language: language
            )
        }
    }

    private static func versesLabel(
        _ upload: UserAudioUpload,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String? {
        guard let start = upload.startAyah else { return nil }
        if let end = upload.endAyah {
            return CollectionCategoryKind.tWith(
                engine,
                "sheets:uploads.versesRange",
                params: [
                    TranslationParam(key: "from", value: "\(start)"),
                    TranslationParam(key: "to", value: "\(end)"),
                ],
                fallback: "Verses {{from}}-{{to}}",
                arFallback: "الآيات {{from}}-{{to}}",
                language: language
            )
        }
        return CollectionCategoryKind.tWith(
            engine,
            "sheets:uploads.verse",
            params: [TranslationParam(key: "verse", value: "\(start)")],
            fallback: "Verse {{verse}}",
            arFallback: "الآية {{verse}}",
            language: language
        )
    }

    private static func recordingLabel(
        _ upload: UserAudioUpload,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String? {
        switch upload.recordingType {
        case .salah:
            return CollectionCategoryKind.t(
                engine,
                "sheets:uploads.salah",
                fallback: "Salah",
                arFallback: "صلاة",
                language: language
            )
        case .studio:
            return CollectionCategoryKind.t(
                engine,
                "sheets:uploads.studio",
                fallback: "Studio",
                arFallback: "استوديو",
                language: language
            )
        case nil:
            return nil
        }
    }
}

// MARK: - Upload Row (`uploads.tsx:154-316`)

struct UploadRowView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let uploadId: String
    let title: String
    /// Picks the colours of the playing mark and title.
    let surahId: UInt16?
    let tags: [String]
    let subtitle: String
    let rewayahLine: String?
    let catalogReciter: CatalogReciter?
    let engine: any BayaanEngineProtocol
    let player: BayaanAudioPlayer
    let menu: OptionsMenuModel
    let onPlay: () -> Void
    /// Opens the options sheet on iPhone; nil without a sheet coordinator.
    let onPhoneOptions: (() -> Void)?

    @State private var didLongPress = false

    private var isCurrent: Bool {
        player.currentTrackSummary?.id == "upload-\(uploadId)"
    }

    private var isPlaying: Bool {
        isCurrent && player.isActivelyPlaying
    }

    var body: some View {
        HStack(spacing: 0) {
            playZone
            optionsButton
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection_upload_row_\(uploadId)")
    }

    @ViewBuilder
    private var playZone: some View {
        if let onPhoneOptions,
           !BayaanOptionsMenuPlatform.prefersNativeMenu(horizontalSizeClass: horizontalSizeClass)
        {
            playButton
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.5)
                        .onChanged { _ in didLongPress = false }
                        .onEnded { _ in
                            didLongPress = true
                            #if os(iOS)
                            BayaanHaptics.impact(.medium)
                            #endif
                            onPhoneOptions()
                        }
                )
        } else {
            OptionsMenuView(model: menu, trigger: .longPress, forceNativeMenu: true) {
                playButton
            }
        }
    }

    private var playButton: some View {
        Button {
            // A button also fires when the finger lifts after a long press.
            guard !didLongPress else {
                didLongPress = false
                return
            }
            onPlay()
        } label: {
            HStack(spacing: BayaanScale.ms(10)) {
                artwork
                textColumn
                Spacer(minLength: 4)
            }
            .padding(.vertical, BayaanScale.ms(8))
            .padding(.leading, BayaanScale.ms(18))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var artwork: some View {
        if let catalogReciter {
            CollectionReciterImageView(
                reciterId: catalogReciter.id,
                slug: catalogReciter.slug,
                name: catalogReciter.name,
                imageUrl: catalogReciter.imageUrl,
                size: BayaanScale.ms(44),
                cornerRadius: BayaanScale.ms(10),
                placeholderIconSize: BayaanScale.ms(18)
            )
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
                    .fill(theme.text.opacity(0.06))
                    .frame(width: BayaanScale.ms(44), height: BayaanScale.ms(44))
                Image(systemName: "music.note")
                    .font(.system(size: BayaanScale.ms(18), weight: .medium))
                    .foregroundStyle(theme.textSecondary)
            }
        }
    }

    private var textColumn: some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
            HStack(spacing: BayaanScale.ms(6)) {
                titleText
                    .truncationMode(.middle)

                ForEach(tags, id: \.self) { tag in
                    tagPill(tag)
                }
            }

            Text(subtitle)
                .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)

            if let rewayahLine {
                Text(rewayahLine)
                    .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary.opacity(0.85))
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var titleText: some View {
        let font = BayaanFont.ui(size: BayaanScale.ms(13), weight: .bold, language: language)
        if isCurrent {
            M5GradientText(title, font: font, seed: Int(surahId ?? 0))
        } else {
            Text(title)
                .font(font)
                .foregroundStyle(theme.text)
                .lineLimit(1)
        }
    }

    private func tagPill(_ tag: String) -> some View {
        Text(tag)
            .font(BayaanFont.ui(size: BayaanScale.ms(9), weight: .semibold, language: language))
            .foregroundStyle(theme.textSecondary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, BayaanScale.ms(6))
            .padding(.vertical, BayaanScale.ms(1.5))
            .background(
                theme.text.opacity(0.06),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(4), style: .continuous)
            )
    }

    private var optionsButton: some View {
        OptionsMenuView(
            model: menu,
            trigger: .tap,
            accessibilityLabel: CollectionCategoryKind.t(
                engine,
                "home:surahItem.moreOptions",
                fallback: "More options",
                arFallback: "خيارات إضافية",
                language: language
            ),
            accessibilityIdentifier: "upload_row_options_\(uploadId)",
            labelToken: "\(isCurrent)|\(isPlaying)",
            onPhoneFallback: onPhoneOptions
        ) {
            optionsIcon
                .frame(width: BayaanScale.ms(52), height: BayaanScale.ms(50))
                .contentShape(Rectangle())
        }
        .padding(.trailing, BayaanScale.ms(8))
    }

    @ViewBuilder
    private var optionsIcon: some View {
        if isCurrent {
            PlayerNowPlayingIndicator(isPlaying: isPlaying, surahId: Int(surahId ?? 0))
        } else {
            Image(systemName: "ellipsis")
                .font(.system(size: BayaanScale.ms(16), weight: .medium))
                .foregroundStyle(theme.text)
        }
    }
}
