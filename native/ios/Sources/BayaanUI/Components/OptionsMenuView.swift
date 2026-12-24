import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Options Menu Core Model (`components/sheets/options/OptionsMenu.tsx`)

/// Trigger style for an options menu (`OptionsMenu.tsx` `MenuTrigger`):
/// - `.tap`: wraps a `•••` button (native `Menu` on iPad/macOS, bottom sheet on iPhone).
/// - `.longPress`: wraps a card or row (native `.contextMenu` on iPad/macOS, long-press bottom sheet on iPhone).
public enum OptionsMenuTrigger: String, Hashable, Sendable {
    case tap
    case longPress
}

/// One actionable item or grouped section inside an [`OptionsMenuModel`].
public struct OptionsMenuEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let systemImage: String?
    public let isDestructive: Bool
    public let isDisabled: Bool
    public let isChecked: Bool
    public let children: [OptionsMenuEntry]

    public var isGroup: Bool { !children.isEmpty }

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        systemImage: String? = nil,
        isDestructive: Bool = false,
        isDisabled: Bool = false,
        isChecked: Bool = false,
        children: [OptionsMenuEntry] = []
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.isDestructive = isDestructive
        self.isDisabled = isDisabled
        self.isChecked = isChecked
        self.children = children
    }

    public static func group(id: String, title: String = "", items: [OptionsMenuEntry]) -> OptionsMenuEntry {
        OptionsMenuEntry(id: id, title: title, children: items)
    }

    /// Sections of a native menu: ungrouped entries first, then each group. The menu's title heads
    /// the first section, because UIKit drops a section that has a title but no items.
    static func sections(of entries: [OptionsMenuEntry], menuTitle: String?) -> [OptionsMenuEntry] {
        let ungrouped = entries.filter { !$0.isGroup }
        var sections = entries.filter(\.isGroup)
        if !ungrouped.isEmpty {
            sections.insert(.group(id: "ungrouped", items: ungrouped), at: 0)
        }
        if let menuTitle, let first = sections.first, first.title.isEmpty {
            sections[0] = .group(id: first.id, title: menuTitle, items: first.children)
        }
        return sections
    }
}

/// Menu model shared across iPad native `UIMenu` / context menus and iPhone bottom-sheet fallbacks.
@MainActor
public struct OptionsMenuModel {
    public let title: String?
    public let subtitle: String?
    public let entries: [OptionsMenuEntry]
    public let onSelect: (String) -> Void

    public init(
        title: String? = nil,
        subtitle: String? = nil,
        entries: [OptionsMenuEntry],
        onSelect: @escaping (String) -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.entries = entries
        self.onSelect = onSelect
    }
}

/// Platform check matching `useNativeOptionsMenu` in `OptionsMenu.tsx`:
/// Native menus on iPad/regular width/macOS; phones keep bottom sheets.
public enum BayaanOptionsMenuPlatform {
    @MainActor
    public static func prefersNativeMenu(
        horizontalSizeClass: UserInterfaceSizeClass?,
        trigger: OptionsMenuTrigger = .tap
    ) -> Bool {
        _ = trigger
        #if os(macOS)
        return true
        #elseif os(iOS)
        // Strict tablet idiom check matching `PlayerBody.tsx:161` (`isTablet && nativeMenusAvailable`)
        // so iPhone Pro Max in Landscape (`.regular` width class) keeps phone bottom sheets.
        return UIDevice.current.userInterfaceIdiom == .pad
        #else
        return horizontalSizeClass == .regular
        #endif
    }
}

// MARK: - Adaptive `OptionsMenuView` (`OptionsMenu.tsx` 1:1)

/// Adaptive options menu wrapper:
/// - On **iPad / macOS**: renders a native SwiftUI `Menu` (for `.tap`) or `.contextMenu` (for `.longPress`)
///   anchored directly to the trigger.
/// - On **iPhone (compact)**: falls back to a bottom `OptionsActionSheetView` (or caller `onPhoneFallback`).
public struct OptionsMenuView<TriggerLabel: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let model: OptionsMenuModel
    public let trigger: OptionsMenuTrigger
    public let accessibilityLabelText: String
    public let accessibilityIdentifierText: String?
    /// Identifies what `label` draws. An iPad tap menu redraws its trigger only when this, the theme
    /// or the menu itself changes, so pass a new value when the label depends on other state.
    public let labelToken: String?
    /// Whether an iPad tap menu starts with the model's title.
    public let showsNativeTitle: Bool
    public let forceNativeMenu: Bool?
    public let onPhoneFallback: (() -> Void)?
    public let label: () -> TriggerLabel

    @State private var showPhoneSheet: Bool = false
    @State private var actionBox = OptionsMenuActionBox()

    public init(
        model: OptionsMenuModel,
        trigger: OptionsMenuTrigger = .tap,
        accessibilityLabel: String = "More Options",
        accessibilityIdentifier: String? = nil,
        labelToken: String? = nil,
        showsNativeTitle: Bool = true,
        forceNativeMenu: Bool? = nil,
        onPhoneFallback: (() -> Void)? = nil,
        @ViewBuilder label: @escaping () -> TriggerLabel
    ) {
        self.model = model
        self.trigger = trigger
        self.accessibilityLabelText = accessibilityLabel
        self.accessibilityIdentifierText = accessibilityIdentifier
        self.labelToken = labelToken
        self.showsNativeTitle = showsNativeTitle
        self.forceNativeMenu = forceNativeMenu
        self.onPhoneFallback = onPhoneFallback
        self.label = label
    }

    private var useNativeMenu: Bool {
        forceNativeMenu
            ?? BayaanOptionsMenuPlatform.prefersNativeMenu(
                horizontalSizeClass: horizontalSizeClass,
                trigger: trigger
            )
    }

    private var resolvedAccessibilityLabel: String {
        if accessibilityLabelText.isEmpty || accessibilityLabelText == "More Options" || accessibilityLabelText == "More options" {
            return BayaanPlayerStudyL10n.t(
                "player:a11y.moreOptions",
                engine: nil,
                language: language,
                en: "More options",
                ar: "خيارات إضافية"
            )
        }
        return accessibilityLabelText
    }

    public var body: some View {
        let _ = (actionBox.onSelect = model.onSelect)
        Group {
            if useNativeMenu {
                switch trigger {
                case .tap:
                    NativeOptionsTapMenu(
                        title: showsNativeTitle ? model.title : nil,
                        entries: model.entries,
                        accessibilityLabelText: resolvedAccessibilityLabel,
                        accessibilityIdentifierText: accessibilityIdentifierText,
                        labelToken: labelToken,
                        theme: theme,
                        actionBox: actionBox,
                        label: label
                    )
                    .equatable()

                case .longPress:
                    label()
                        .contextMenu {
                            if let title = model.title, !title.isEmpty {
                                Text(title)
                            }
                            menuEntriesContent(model.entries)
                        }
                        .modifier(OptionalAccessibilityIdentifier(identifier: accessibilityIdentifierText))
                }
            } else {
                switch trigger {
                case .tap:
                    Button {
                        if let onPhoneFallback {
                            onPhoneFallback()
                        } else if let sheetCoordinator {
                            sheetCoordinator.present(.surahOptions(model: model))
                        } else {
                            showPhoneSheet = true
                        }
                    } label: {
                        label()
                    }
                    .buttonStyle(BayaanPressScaleStyle())
                    .accessibilityLabel(resolvedAccessibilityLabel)
                    .modifier(OptionalAccessibilityIdentifier(identifier: accessibilityIdentifierText))

                case .longPress:
                    label()
                        .simultaneousGesture(
                            LongPressGesture(minimumDuration: 0.40).onEnded { _ in
                                #if os(iOS)
                                BayaanHaptics.impact(.medium)
                                #endif
                                if let onPhoneFallback {
                                    onPhoneFallback()
                                } else if let sheetCoordinator {
                                    sheetCoordinator.present(.surahOptions(model: model))
                                } else {
                                    showPhoneSheet = true
                                }
                            }
                        )
                        .modifier(OptionalAccessibilityIdentifier(identifier: accessibilityIdentifierText))
                }
            }
        }
        .sheet(isPresented: sheetCoordinator == nil ? $showPhoneSheet : Binding<Bool>.constant(false)) {
            OptionsActionSheetView(model: model)
                .presentationDragIndicator(.hidden)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
    }

    @ViewBuilder
    private func menuEntriesContent(_ entries: [OptionsMenuEntry]) -> some View {
        ForEach(entries) { entry in
            menuEntryView(entry)
        }
    }

    @ViewBuilder
    private func menuEntryView(_ entry: OptionsMenuEntry) -> some View {
        if entry.isGroup {
            Section(entry.title) {
                ForEach(entry.children) { child in
                    leafMenuButton(child)
                }
            }
        } else {
            leafMenuButton(entry)
        }
    }

    @ViewBuilder
    private func leafMenuButton(_ entry: OptionsMenuEntry) -> some View {
        Button(role: entry.isDestructive ? .destructive : nil) {
            DispatchQueue.main.async {
                model.onSelect(entry.id)
            }
        } label: {
            if entry.isChecked {
                Label(entry.title, systemImage: "checkmark")
            } else if let symbol = entry.systemImage {
                Label(entry.title, systemImage: symbol)
            } else {
                Text(entry.title)
            }
        }
        .disabled(entry.isDisabled)
    }
}

@MainActor
final class OptionsMenuActionBox {
    var onSelect: (String) -> Void = { _ in }
}

/// Equatable native `Menu` wrapper isolating an open iPad/macOS `UIMenu` from unrelated
/// parent `@Observable` updates (e.g. 5.5 Hz playback ticks or short-surah auto-advance
/// title churn), preventing iOS 26 `UIContextMenuInteraction` animation wedges and dropped taps.
struct NativeOptionsTapMenu<TriggerLabel: View>: View, Equatable {
    let title: String?
    let entries: [OptionsMenuEntry]
    let accessibilityLabelText: String
    let accessibilityIdentifierText: String?
    let labelToken: String?
    let theme: BayaanTheme
    let actionBox: OptionsMenuActionBox
    let label: () -> TriggerLabel

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title
            && lhs.entries == rhs.entries
            && lhs.accessibilityLabelText == rhs.accessibilityLabelText
            && lhs.accessibilityIdentifierText == rhs.accessibilityIdentifierText
            && lhs.labelToken == rhs.labelToken
            && lhs.theme == rhs.theme
    }

    var body: some View {
        Menu {
            ForEach(OptionsMenuEntry.sections(of: entries, menuTitle: title)) { section in
                Section(section.title) {
                    ForEach(section.children) { child in
                        leafButton(child)
                    }
                }
            }
        } label: {
            label()
        }
        .accessibilityLabel(accessibilityLabelText)
        .modifier(OptionalAccessibilityIdentifier(identifier: accessibilityIdentifierText))
    }

    @ViewBuilder
    private func leafButton(_ entry: OptionsMenuEntry) -> some View {
        Button(role: entry.isDestructive ? .destructive : nil) {
            let box = actionBox
            DispatchQueue.main.async {
                box.onSelect(entry.id)
            }
        } label: {
            if entry.isChecked {
                Label(entry.title, systemImage: "checkmark")
            } else if let symbol = entry.systemImage {
                Label(entry.title, systemImage: symbol)
            } else {
                Text(entry.title)
            }
        }
        .disabled(entry.isDisabled)
    }
}

// MARK: - Phone Bottom Sheet Fallback (`OptionsActionSheetView`)

/// The option chosen in a phone sheet, kept until the sheet is gone. Closing without choosing leaves it empty.
@MainActor
final class OptionsSheetSelection {
    private var chosenID: String?
    private var hasChosen = false

    /// Keeps the first choice. Returns false for taps that land while the sheet closes.
    func choose(_ id: String) -> Bool {
        guard !hasChosen else { return false }
        hasChosen = true
        chosenID = id
        return true
    }

    func take() -> String? {
        defer { chosenID = nil }
        return chosenID
    }
}

/// Phone bottom-sheet fallback rendering any [`OptionsMenuModel`] inside a `BayaanModalSheet`.
public struct OptionsActionSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let model: OptionsMenuModel

    @State private var selection = OptionsSheetSelection()

    public init(model: OptionsMenuModel) {
        self.model = model
    }

    private var flattenedSections: [[OptionsMenuEntry]] {
        var sections: [[OptionsMenuEntry]] = []
        var loose: [OptionsMenuEntry] = []
        for entry in model.entries {
            if entry.isGroup {
                if !loose.isEmpty {
                    sections.append(loose)
                    loose.removeAll()
                }
                if !entry.children.isEmpty {
                    sections.append(entry.children)
                }
            } else {
                loose.append(entry)
            }
        }
        if !loose.isEmpty {
            sections.append(loose)
        }
        return sections
    }

    public var body: some View {
        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true
        ) {
            VStack(spacing: 0) {
                VStack(spacing: BayaanScale.ms(4)) {
                    Text(
                        model.title ?? BayaanPlayerStudyL10n.t(
                            "reader:toolbar.options",
                            engine: nil,
                            language: language,
                            en: "Options",
                            ar: "خيارات"
                        )
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                        .multilineTextAlignment(.center)

                    if let subtitle = model.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(14))
                .padding(.horizontal, BayaanScale.ms(20))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(theme.text.opacity(0.06))
                        .frame(height: 1)
                }

                ViewThatFits(in: .vertical) {
                    sectionsStack
                    ScrollView(showsIndicators: false) {
                        sectionsStack
                    }
                }
            }
        }
        .onDisappear { runSelection() }
    }

    private func choose(_ entry: OptionsMenuEntry) {
        guard selection.choose(entry.id) else { return }
        // A presenter with its own `onDismiss` acts on the choice there, so it must hear it before then.
        let presenterWaitsForDismissal = sheetCoordinator?.activeSheet?.onDismiss != nil
        dismiss()
        if presenterWaitsForDismissal, let id = selection.take() {
            model.onSelect(id)
        }
    }

    /// Runs the chosen option once the sheet is off screen. Many options open a dialog or another
    /// sheet, which UIKit refuses to present while this one is still closing.
    private func runSelection() {
        guard let id = selection.take() else { return }
        let model = model
        DispatchQueue.main.async {
            model.onSelect(id)
        }
    }

    private var sectionsStack: some View {
        VStack(spacing: BayaanScale.ms(10)) {
            ForEach(Array(flattenedSections.enumerated()), id: \.offset) { _, section in
                BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(12)) {
                    ForEach(Array(section.enumerated()), id: \.element.id) { idx, entry in
                        optionRow(entry, showDivider: idx < section.count - 1)
                    }
                }
            }
        }
        .padding(.horizontal, BayaanScale.ms(20))
        .padding(.top, BayaanScale.ms(16))
        .padding(.bottom, BayaanScale.ms(30))
    }

    private func optionRow(_ entry: OptionsMenuEntry, showDivider: Bool) -> some View {
        let fg: Color = {
            if entry.isDisabled { return theme.textSecondary.opacity(0.45) }
            if entry.isDestructive { return theme.error }
            return theme.text
        }()

        return VStack(spacing: 0) {
            Button {
                guard !entry.isDisabled else { return }
                choose(entry)
            } label: {
                HStack(spacing: BayaanScale.ms(12)) {
                    if let symbol = entry.systemImage {
                        Image(systemName: symbol)
                            .font(.system(size: BayaanScale.ms(17), weight: .medium))
                            .foregroundStyle(fg)
                            .frame(width: 22, height: 22)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title)
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                            .foregroundStyle(fg)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)

                        if let subtitle = entry.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                                .foregroundStyle(theme.textSecondary)
                                .lineLimit(2)
                        }
                    }

                    Spacer(minLength: 8)

                    if entry.isChecked {
                        BayaanIconView(.check, size: BayaanScale.ms(18), color: theme.text.opacity(0.70))
                    }
                }
                .padding(.horizontal, BayaanScale.ms(14))
                .padding(.vertical, BayaanScale.ms(12))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(entry.isDisabled)
            .accessibilityIdentifier("options_sheet_entry_\(entry.id)")

            if showDivider {
                BayaanSheetCardDivider(textColor: theme.text, horizontalInset: BayaanScale.ms(14))
            }
        }
    }
}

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

        // 3. Add to Loved / Remove from Loved
        if !(reciterId ?? "").isEmpty && surah != nil || track != nil {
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

// MARK: - Helper Modifier

private struct OptionalAccessibilityIdentifier: ViewModifier {
    let identifier: String?

    func body(content: Content) -> some View {
        if let identifier, !identifier.isEmpty {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}
