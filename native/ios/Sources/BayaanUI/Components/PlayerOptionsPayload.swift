import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Player Options Payload & Menu (`playerOptions.tsx` 1:1)

/// Domain payload for the full player `•••` menu and phone `PlayerOptionsSheet`,
/// preserving exact `origin/develop` entry ordering (`audio_contract_reference.json:899-950`).
@MainActor
public struct PlayerOptionsPayload {
    public let surah: SurahMeta?
    public let track: AudioTrack?
    public let reciterId: String?
    public let rewayatId: String?
    public let isUserUpload: Bool
    public let isLoved: Bool
    public let isDownloaded: Bool
    public let isDownloading: Bool
    public let downloadProgress: Double
    public let activeVerseKey: VerseKey?
    public let onEditDetails: (() -> Void)?
    public let onDownload: (() -> Void)?
    public let onAddToCollection: (() -> Void)?
    public let onToggleLove: (() -> Void)?
    public let onShare: (() -> Void)?
    public let onGoToReciter: (() -> Void)?
    public let onLearnAboutSurah: (() -> Void)?
    public let onOpenRepeatStudio: (() -> Void)?
    public let onOpenQueueSheet: (() -> Void)?
    public let onJumpToVerse: ((VerseKey) -> Void)?
    public let engine: (any BayaanEngineProtocol)?
    public let language: LanguageCode?

    public init(
        surah: SurahMeta? = nil,
        track: AudioTrack? = nil,
        reciterId: String? = nil,
        rewayatId: String? = nil,
        isUserUpload: Bool = false,
        isLoved: Bool = false,
        isDownloaded: Bool = false,
        isDownloading: Bool = false,
        downloadProgress: Double = 0,
        activeVerseKey: VerseKey? = nil,
        onEditDetails: (() -> Void)? = nil,
        onDownload: (() -> Void)? = nil,
        onAddToCollection: (() -> Void)? = nil,
        onToggleLove: (() -> Void)? = nil,
        onShare: (() -> Void)? = nil,
        onGoToReciter: (() -> Void)? = nil,
        onLearnAboutSurah: (() -> Void)? = nil,
        onOpenRepeatStudio: (() -> Void)? = nil,
        onOpenQueueSheet: (() -> Void)? = nil,
        onJumpToVerse: ((VerseKey) -> Void)? = nil,
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode? = nil
    ) {
        self.surah = surah
        self.track = track
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.isUserUpload = isUserUpload
        self.isLoved = isLoved
        self.isDownloaded = isDownloaded
        self.isDownloading = isDownloading
        self.downloadProgress = downloadProgress
        self.activeVerseKey = activeVerseKey
        self.onEditDetails = onEditDetails
        self.onDownload = onDownload
        self.onAddToCollection = onAddToCollection
        self.onToggleLove = onToggleLove
        self.onShare = onShare
        self.onGoToReciter = onGoToReciter
        self.onLearnAboutSurah = onLearnAboutSurah
        self.onOpenRepeatStudio = onOpenRepeatStudio
        self.onOpenQueueSheet = onOpenQueueSheet
        self.onJumpToVerse = onJumpToVerse
        self.engine = engine
        self.language = language
    }

    /// Builds exact `audio_contract_reference.json` entry list in canonical order:
    /// `edit` (uploads) / `download` (catalog) -> `collection` -> `love` -> `share` -> `reciter` -> `info`,
    /// followed by a secondary listening tools group (`repeatStudio`, `queue`, `openInMushaf`) when wired.
    public func buildMenuModel(
        language overrideLanguage: LanguageCode? = nil,
        engine overrideEngine: (any BayaanEngineProtocol)? = nil
    ) -> OptionsMenuModel {
        let resolvedEngine = overrideEngine ?? engine
        let resolvedLanguage = overrideLanguage ?? language ?? resolvedEngine?.currentLanguage() ?? .en
        func tr(_ key: String, en: String, ar: String) -> String {
            BayaanPlayerStudyL10n.t(key, engine: resolvedEngine, language: resolvedLanguage, en: en, ar: ar)
        }

        var primaryEntries: [OptionsMenuEntry] = []

        // 1. Edit Details (uploads) OR Download (catalog)
        if isUserUpload {
            primaryEntries.append(
                OptionsMenuEntry(
                    id: "edit",
                    title: tr("sheets:options.editDetails", en: "Edit Details", ar: "تعديل التفاصيل"),
                    systemImage: "pencil"
                )
            )
        } else if (surah != nil || track != nil), track?.source != .adhkar {
            let pct = Int((min(1.0, max(0.0, downloadProgress)) * 100.0).rounded())
            let pctText = ListeningFormatting.localizeDigits("\(pct)", language: resolvedLanguage)
            let title: String
            if isDownloading {
                title = BayaanPlayerStudyL10n.tWith(
                    "sheets:options.downloading",
                    params: [TranslationParam(key: "percent", value: pctText)],
                    engine: resolvedEngine,
                    language: resolvedLanguage,
                    en: "Downloading {{percent}}%",
                    ar: "جارٍ التنزيل {{percent}}٪"
                )
            } else if isDownloaded {
                title = tr("sheets:options.downloaded", en: "Downloaded", ar: "تم التنزيل")
            } else {
                title = tr("common:actions.download", en: "Download", ar: "تنزيل")
            }
            primaryEntries.append(
                OptionsMenuEntry(
                    id: "download",
                    title: title,
                    systemImage: isDownloaded ? "checkmark.circle" : "arrow.down.circle",
                    isDisabled: isDownloaded || isDownloading
                )
            )
        }

        // 2. Add to Collection
        if surah != nil && !(reciterId ?? "").isEmpty, onAddToCollection != nil {
            primaryEntries.append(
                OptionsMenuEntry(
                    id: "collection",
                    title: tr("sheets:options.addToCollection", en: "Add to Collection", ar: "إضافة إلى مكتبتي"),
                    systemImage: "plus.circle"
                )
            )
        }

        // 3. Add to Loved / Remove from Loved. Loving needs a reciter and a surah.
        if surah != nil, !(reciterId ?? "").isEmpty {
            primaryEntries.append(
                OptionsMenuEntry(
                    id: "love",
                    title: isLoved
                        ? tr("sheets:options.removeFromLoved", en: "Remove from Loved", ar: "إزالة من المحبّبة")
                        : tr("sheets:options.addToLoved", en: "Add to Loved", ar: "إضافة إلى المحبّبة"),
                    systemImage: isLoved ? "heart.fill" : "heart"
                )
            )
        }

        // 4. Share. The link names a reciter and a rewayah, which an upload may not have.
        if onShare != nil, surah != nil, !(reciterId ?? "").isEmpty, !(rewayatId ?? "").isEmpty {
            primaryEntries.append(
                OptionsMenuEntry(
                    id: "share",
                    title: tr("common:actions.share", en: "Share", ar: "مشاركة"),
                    systemImage: "square.and.arrow.up"
                )
            )
        }

        // 5. Go to Reciter
        if onGoToReciter != nil {
            primaryEntries.append(
                OptionsMenuEntry(
                    id: "reciter",
                    title: tr("sheets:options.goToReciter", en: "Go to Reciter", ar: "الانتقال إلى القارئ"),
                    systemImage: "person"
                )
            )
        }

        // 6. Learn About Surah
        if surah != nil, onLearnAboutSurah != nil {
            primaryEntries.append(
                OptionsMenuEntry(
                    id: "info",
                    title: tr("sheets:options.learnAboutSurah", en: "Learn About Surah", ar: "تعرّف على السورة"),
                    systemImage: "info.circle"
                )
            )
        }

        // Secondary listening tools group (Repeat Studio, Queue, Open in Mushaf)
        var toolEntries: [OptionsMenuEntry] = []
        if onOpenRepeatStudio != nil {
            toolEntries.append(
                OptionsMenuEntry(
                    id: "repeatStudio",
                    title: tr("sheets:repeat.title", en: "Repeat Settings", ar: "إعدادات التكرار"),
                    systemImage: "repeat"
                )
            )
        }
        if onOpenQueueSheet != nil {
            toolEntries.append(
                OptionsMenuEntry(
                    id: "queue",
                    title: tr("common:terms.queue", en: "Queue", ar: "قائمة الانتظار"),
                    systemImage: "list.bullet"
                )
            )
        }
        if (activeVerseKey != nil || surah != nil), onJumpToVerse != nil {
            toolEntries.append(
                OptionsMenuEntry(
                    id: "mushaf",
                    title: tr("sheets:whichAyah.openMushaf", en: "Open in mushaf", ar: "افتح في المصحف"),
                    systemImage: "book.pages"
                )
            )
        }

        var allEntries = primaryEntries
        if !toolEntries.isEmpty {
            allEntries.append(.group(id: "tools", items: toolEntries))
        }

        let title = surah.map { M5Formatting.surahDisplayName($0, language: resolvedLanguage) }
            ?? track.map { BayaanPlayerStudyL10n.localizedTrackTitle($0, engine: resolvedEngine, language: resolvedLanguage) }
            ?? tr("reader:playerBar.playbackOptions", en: "Playback options", ar: "خيارات التشغيل")
        let subtitle = track.map {
            BayaanPlayerStudyL10n.localizedTrackArtist($0, engine: resolvedEngine, language: resolvedLanguage)
        }
        return OptionsMenuModel(title: title, subtitle: subtitle, entries: allEntries) { id in
            switch id {
            case "edit":
                onEditDetails?()
            case "download":
                onDownload?()
            case "collection":
                onAddToCollection?()
            case "love":
                onToggleLove?()
            case "share":
                onShare?()
            case "reciter":
                onGoToReciter?()
            case "info":
                onLearnAboutSurah?()
            case "repeatStudio":
                onOpenRepeatStudio?()
            case "queue":
                onOpenQueueSheet?()
            case "mushaf":
                if let target = activeVerseKey ?? surah.map({ VerseKey(surah: $0.id, ayah: 1) }) {
                    onJumpToVerse?(target)
                }
            default:
                break
            }
        }
    }
}

/// Player `•••` menu wrapper: native `UIMenu` on iPad, bottom sheet callback on iPhone.
public struct PlayerOptionsMenu<TriggerLabel: View>: View {
    @Environment(\.bayaanLanguage) private var language

    public let payload: PlayerOptionsPayload
    public let accessibilityIdentifierText: String?
    public let onPhoneOpenSheet: (() -> Void)?
    public let label: () -> TriggerLabel

    public init(
        payload: PlayerOptionsPayload,
        accessibilityIdentifier: String? = "player_options_button",
        onPhoneOpenSheet: (() -> Void)? = nil,
        @ViewBuilder label: @escaping () -> TriggerLabel
    ) {
        self.payload = payload
        self.accessibilityIdentifierText = accessibilityIdentifier
        self.onPhoneOpenSheet = onPhoneOpenSheet
        self.label = label
    }

    public var body: some View {
        OptionsMenuView(
            model: payload.buildMenuModel(language: language),
            trigger: .tap,
            accessibilityLabel: BayaanPlayerStudyL10n.t(
                "player:a11y.moreOptions",
                engine: payload.engine,
                language: language,
                en: "More options",
                ar: "خيارات إضافية"
            ),
            accessibilityIdentifier: accessibilityIdentifierText,
            // The title follows the playing track, and a change would disturb an open menu.
            showsNativeTitle: false,
            onPhoneFallback: onPhoneOpenSheet,
            label: label
        )
    }
}

// MARK: - Collection / Queue Row Options (`collectionOptions.tsx` 1:1)

/// One option inside a generic collection or queue-row menu (`collectionOptions.tsx`).
@MainActor
public struct CollectionOptionItem: Identifiable {
    public let id: String
    public let label: String
    public let systemImage: String
    public let isDestructive: Bool
    public let isDisabled: Bool
    public let action: () -> Void

    public init(
        id: String,
        label: String,
        systemImage: String,
        isDestructive: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.id = id
        self.label = label
        self.systemImage = systemImage
        self.isDestructive = isDestructive
        self.isDisabled = isDisabled
        self.action = action
    }
}

/// Builds a grouped [`OptionsMenuModel`] placing destructive options in a trailing section (`collectionOptions.tsx:43-60`).
@MainActor
public struct CollectionOptionsPayload {
    public let title: String
    public let subtitle: String?
    public let options: [CollectionOptionItem]

    public init(title: String, subtitle: String? = nil, options: [CollectionOptionItem]) {
        self.title = title
        self.subtitle = subtitle
        self.options = options
    }

    public func buildMenuModel() -> OptionsMenuModel {
        let normal = options.filter { !$0.isDestructive }.map { opt in
            OptionsMenuEntry(
                id: opt.id,
                title: opt.label,
                systemImage: opt.systemImage,
                isDestructive: false,
                isDisabled: opt.isDisabled
            )
        }
        let destructive = options.filter(\.isDestructive).map { opt in
            OptionsMenuEntry(
                id: opt.id,
                title: opt.label,
                systemImage: opt.systemImage,
                isDestructive: true,
                isDisabled: opt.isDisabled
            )
        }
        var entries = normal
        if !destructive.isEmpty {
            entries.append(.group(id: "destructive", items: destructive))
        }
        let lookup = Dictionary(uniqueKeysWithValues: options.map { ($0.id, $0.action) })
        return OptionsMenuModel(title: title, subtitle: subtitle, entries: entries) { id in
            lookup[id]?()
        }
    }
}

/// Queue row / collection `•••` options menu: native `Menu` on iPad, bottom sheet on iPhone.
public struct CollectionOptionsMenu<TriggerLabel: View>: View {
    @Environment(\.bayaanLanguage) private var language

    public let payload: CollectionOptionsPayload
    public let trigger: OptionsMenuTrigger
    public let accessibilityLabelText: String
    public let accessibilityIdentifierText: String?
    public let label: () -> TriggerLabel

    public init(
        payload: CollectionOptionsPayload,
        trigger: OptionsMenuTrigger = .tap,
        accessibilityLabel: String = "More Options",
        accessibilityIdentifier: String? = nil,
        @ViewBuilder label: @escaping () -> TriggerLabel
    ) {
        self.payload = payload
        self.trigger = trigger
        self.accessibilityLabelText = accessibilityLabel
        self.accessibilityIdentifierText = accessibilityIdentifier
        self.label = label
    }

    public var body: some View {
        let resolvedLabel = (accessibilityLabelText == "More Options" || accessibilityLabelText == "More options")
            ? BayaanPlayerStudyL10n.t("player:a11y.moreOptions", engine: nil, language: language, en: "More options", ar: "خيارات إضافية")
            : accessibilityLabelText
        OptionsMenuView(
            model: payload.buildMenuModel(),
            trigger: trigger,
            accessibilityLabel: resolvedLabel,
            accessibilityIdentifier: accessibilityIdentifierText,
            label: label
        )
    }
}

// MARK: - Adhkar Session Options (`adhkarSessionOptions.tsx` 1:1)

/// Context menu for active Adhkar cards on iPad (long-press bottom sheet fallback on iPhone).
public struct AdhkarSessionOptionsMenu<Content: View>: View {
    @Environment(\.bayaanLanguage) private var language

    public let title: String
    public let onStopSession: () -> Void
    public let content: () -> Content

    public init(
        title: String,
        onStopSession: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.onStopSession = onStopSession
        self.content = content
    }

    public var body: some View {
        OptionsMenuView(
            model: OptionsMenuModel(
                title: title,
                entries: [
                    OptionsMenuEntry(
                        id: "stop",
                        title: BayaanPlayerStudyL10n.t(
                            "home:adhkar.stopSession",
                            engine: nil,
                            language: language,
                            en: "Stop adhkar",
                            ar: "إنهاء الأذكار"
                        ),
                        systemImage: "xmark.circle",
                        isDestructive: true
                    ),
                ],
                onSelect: { id in
                    if id == "stop" {
                        onStopSession()
                    }
                }
            ),
            trigger: .longPress,
            accessibilityLabel: title,
            label: content
        )
    }
}
