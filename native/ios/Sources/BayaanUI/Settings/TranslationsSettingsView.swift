import BayaanCoreModels
import SwiftUI

/// Exact 1:1 SwiftUI port of `origin/develop/components/screens/TranslationsContent.tsx`:
/// - Native segmented `TabSelector` (`Translations` | `Tafaseer`, width `ms(220)`, minHeight `ms(40)`)
///   in the navigation header (or top card header with close button when `onClose != nil`)
/// - Default tab resolved via Rust `engine.defaultTranslationsTabIsTafseer(language:)`
/// - Full 119-entry Translations catalog (2 bundled + 117 remote across 48 languages sorted with `en` first)
///   and 20-entry Tafaseer catalog across 6 languages (including bundled Ibn Kathir `"169"`) from Rust
/// - Independent per-tab download queues (Translations & Tafaseer write separate Rust SQLite DBs)
///   with live progress percentages, Rust SQLite import (`importTranslationJson` / `importTafseerChapterJson`),
///   bundled deletion guards (`isTranslationDeletable`), and Rust fallback selection on delete.
public struct TranslationsSettingsView: View {
    public enum ActiveTab: String, CaseIterable, Identifiable, Sendable {
        case translations = "Translations"
        case tafaseer = "Tafaseer"

        public var id: String { rawValue }
    }

    @Environment(\.bayaanTheme) private var theme

    @Bindable public var settingsStore: AppSettingsStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    public let hideBackButtonInSplit: Bool
    public let onClose: (() -> Void)?

    @State private var activeTab: ActiveTab
    @State private var isOnScreen = false

    /// Catalogues and per-tab downloads (`TranslationsContent.tsx:252-267`); outlives this view.
    private let downloads: EditionDownloadStore

    // Confirmation & alert state
    @State private var pendingDeleteTranslation: TranslationCatalogEntryModel?
    @State private var pendingDeleteTafseer: TafseerCatalogEntryModel?
    @State private var alertTitle: String = ""
    @State private var alertMessage: String = ""
    @State private var showAlert: Bool = false

    private static let tafseerEnglishNameToCode: [String: String] = [
        "English": "en", "Arabic": "ar", "French": "fr", "German": "de",
        "Spanish": "es", "Portuguese": "pt", "Russian": "ru", "Turkish": "tr",
        "Urdu": "ur", "Indonesian": "id", "Malay": "ms", "Bengali": "bn",
        "Hindi": "hi", "Persian": "fa", "Chinese": "zh", "Japanese": "ja",
        "Korean": "ko", "Italian": "it", "Dutch": "nl", "Polish": "pl",
        "Swedish": "sv", "Thai": "th", "Vietnamese": "vi", "Hausa": "ha",
        "Somali": "so", "Swahili": "sw", "Amharic": "am", "Azerbaijani": "az",
        "Bosnian": "bs", "Czech": "cs", "Dhivehi": "dv", "Kurdish": "ku",
        "Malayalam": "ml", "Norwegian": "no", "Romanian": "ro", "Albanian": "sq",
        "Tamil": "ta", "Tatar": "tt", "Uyghur": "ug", "Uzbek": "uz",
    ]

    public init(
        settingsStore: AppSettingsStore,
        downloadExecutor: BayaanDownloadExecutor,
        hideBackButtonInSplit: Bool = false,
        onClose: (() -> Void)? = nil
    ) {
        self.settingsStore = settingsStore
        self.downloadExecutor = downloadExecutor
        self.hideBackButtonInSplit = hideBackButtonInSplit
        self.onClose = onClose
        self.downloads = EditionDownloadStore.shared(engine: settingsStore.engine, executor: downloadExecutor)
        let startsOnTafseer = settingsStore.engine.defaultTranslationsTabIsTafseer(
            language: settingsStore.language
        )
        self._activeTab = State(initialValue: startsOnTafseer ? .tafaseer : .translations)
    }

    private var page: some View {
        ZStack {
            theme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                if let onClose {
                    HStack {
                        tabSelectorControl
                        Spacer(minLength: 8)
                        Button {
                            onClose()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: BayaanScale.ms(14), weight: .semibold))
                                .foregroundStyle(theme.text)
                                .frame(width: BayaanScale.ms(32), height: BayaanScale.ms(32))
                                .background(theme.text.opacity(0.06), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(settingsStore.translateLocalized(
                            "common:actions.close",
                            fallback: settingsStore.language == .ar ? "إغلاق" : "Close"
                        ))
                    }
                    .padding(.horizontal, BayaanScale.ms(16))
                    .padding(.vertical, BayaanScale.ms(12))
                }

                // Both lists remain mounted for instant switching while the inactive layer is
                // removed from touch hit-testing and VoiceOver (`layerVisibilityProps`).
                ZStack {
                    translationsListBody
                        .opacity(activeTab == .translations ? 1 : 0)
                        .allowsHitTesting(activeTab == .translations)
                        .accessibilityHidden(activeTab != .translations)

                    tafaseerListBody
                        .opacity(activeTab == .tafaseer ? 1 : 0)
                        .allowsHitTesting(activeTab == .tafaseer)
                        .accessibilityHidden(activeTab != .tafaseer)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .settingsPageColumnCap()
        }
        .navigationTitle(settingsStore.translateLocalized(
            "settings:layout.translations",
            fallback: settingsStore.language == .ar ? "الترجمات والتفاسير" : "Translations & Tafaseer"
        ))
        .navigationBarBackButtonHidden(hideBackButtonInSplit)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if onClose == nil {
                ToolbarItem(placement: .principal) {
                    tabSelectorControl
                }
            }
        }
        .settingsExpandTabBarOnAppear(enabled: onClose == nil)
        #endif
        .onAppear {
            isOnScreen = true
            presentUnseenFailure()
        }
        .onDisappear { isOnScreen = false }
        .task { await downloads.reloadCatalogs(language: settingsStore.language) }
        .onChange(of: downloads.unseenFailure) { _, failure in
            if failure != nil, isOnScreen { presentUnseenFailure() }
        }
    }

    public var body: some View {
        page
        .settingsConfirmDestructive(
            isPresented: Binding(
                get: { pendingDeleteTranslation != nil },
                set: { if !$0 { pendingDeleteTranslation = nil } }
            ),
            title: settingsStore.translateLocalized(
                "home:translations.deleteTranslationTitle",
                fallback: settingsStore.language == .ar ? "حذف الترجمة" : "Delete Translation"
            ),
            message: {
                let targetName = pendingDeleteTranslation.map {
                    translationDisplayName(for: $0.identifier, englishName: $0.englishName)
                } ?? ""
                return settingsStore.translateWithLocalized(
                    "home:translations.deleteMessage",
                    params: [TranslationParam(key: "name", value: targetName)],
                    fallback: settingsStore.language == .ar
                        ? "هل تريد إزالة «\(targetName)»؟ يمكنك تنزيله مرة أخرى لاحقًا."
                        : "Remove \"\(targetName)\"? You can download it again later."
                )
            }(),
            confirmLabel: settingsStore.translateLocalized(
                "common:actions.delete",
                fallback: settingsStore.language == .ar ? "حذف" : "Delete"
            ),
            cancelLabel: settingsStore.translateLocalized(
                "common:actions.cancel",
                fallback: settingsStore.language == .ar ? "إلغاء" : "Cancel"
            ),
            onConfirm: {
                if let entry = pendingDeleteTranslation {
                    pendingDeleteTranslation = nil
                    performDeleteTranslation(entry)
                }
            }
        )
        .settingsConfirmDestructive(
            isPresented: Binding(
                get: { pendingDeleteTafseer != nil },
                set: { if !$0 { pendingDeleteTafseer = nil } }
            ),
            title: settingsStore.translateLocalized(
                "home:translations.deleteTafseerTitle",
                fallback: settingsStore.language == .ar ? "حذف التفسير" : "Delete Tafseer"
            ),
            message: {
                let targetName = pendingDeleteTafseer.map(tafseerDisplayName) ?? ""
                return settingsStore.translateWithLocalized(
                    "home:translations.deleteMessage",
                    params: [TranslationParam(key: "name", value: targetName)],
                    fallback: settingsStore.language == .ar
                        ? "هل تريد إزالة «\(targetName)»؟ يمكنك تنزيله مرة أخرى لاحقًا."
                        : "Remove \"\(targetName)\"? You can download it again later."
                )
            }(),
            confirmLabel: settingsStore.translateLocalized(
                "common:actions.delete",
                fallback: settingsStore.language == .ar ? "حذف" : "Delete"
            ),
            cancelLabel: settingsStore.translateLocalized(
                "common:actions.cancel",
                fallback: settingsStore.language == .ar ? "إلغاء" : "Cancel"
            ),
            onConfirm: {
                if let entry = pendingDeleteTafseer {
                    pendingDeleteTafseer = nil
                    performDeleteTafseer(entry)
                }
            }
        )
        .alert(alertTitle, isPresented: $showAlert) {
            Button(
                settingsStore.translateLocalized(
                    "common:actions.ok",
                    fallback: settingsStore.language == .ar ? "حسنًا" : "OK"
                ),
                role: .cancel
            ) {}
        } message: {
            Text(alertMessage)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_subpage_translations")
    }

    // MARK: - Header TabSelector (`TabSelector.tsx` -> genuine `UISegmentedControl`, width `ms(220)`, height `ms(40)`)

    private var tabSelectorControl: some View {
        let isArabic = settingsStore.language == .ar
        let translationsLabel = settingsStore.translateLocalized(
            "common:terms.translations",
            fallback: isArabic ? "الترجمات" : "Translations"
        )
        let tafaseerLabel = settingsStore.translateLocalized(
            "common:terms.tafaseer",
            fallback: isArabic ? "التفاسير" : "Tafaseer"
        )
        let selectedIndex = Binding<Int>(
            get: { activeTab == .translations ? 0 : 1 },
            set: { nextIndex in
                let nextTab: ActiveTab = nextIndex == 1 ? .tafaseer : .translations
                guard activeTab != nextTab else { return }
                SettingsHaptics.light(enabled: settingsStore.hapticsEnabled)
                activeTab = nextTab
            }
        )

        return BayaanNativeSegmentedControl(
            titles: [translationsLabel, tafaseerLabel],
            segmentIdentifiers: ["translations_tab_translations", "translations_tab_tafaseer"],
            containerIdentifier: "translations_tab_selector",
            selectedIndex: selectedIndex,
            isDarkMode: theme.isDarkMode,
            isRTL: settingsStore.language.isRTL,
            preferredWidth: BayaanScale.ms(220),
            preferredHeight: BayaanScale.ms(40)
        )
    }

    // MARK: - Translations Tab List

    private var translationsListBody: some View {
        let translationCatalog = downloads.translationCatalog
        let activeId = settingsStore.activeTranslationId
        let activeEntry = translationCatalog.first { $0.identifier == activeId }
        let availableDownloaded = translationCatalog
            .filter { ($0.installState == .bundled || $0.installState == .installed) && $0.identifier != activeId }
            .sorted { $0.englishName.localizedCaseInsensitiveCompare($1.englishName) == .orderedAscending }
        let browseRemote = translationCatalog.filter { $0.installState == .available }
        let groupedByLang = Dictionary(grouping: browseRemote, by: \.language)
        let sortedLangCodes = settingsStore.engine
            .translationLanguageCodesForPicker(
                codes: Array(groupedByLang.keys),
                language: settingsStore.language
            )
            .filter { groupedByLang[$0] != nil }

        return ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 0) {
                // Active Translation Header + Card
                if downloads.hasLoadedCatalogs {
                    metaHeaderView(
                        settingsStore.translateLocalized(
                            "home:translations.activeTranslation",
                            fallback: settingsStore.language == .ar ? "الترجمة الحالية" : "ACTIVE TRANSLATION"
                        )
                    )
                    activeCardView(
                        name: translationDisplayName(for: activeId, englishName: activeEntry?.englishName),
                        language: languageDisplayName(forCode: activeEntry?.language ?? "en")
                    )
                }

                // Available (downloaded / bundled other than active)
                if !availableDownloaded.isEmpty {
                    metaHeaderView(
                        settingsStore.translateLocalized(
                            "home:translations.available",
                            fallback: settingsStore.language == .ar ? "المتاحة" : "AVAILABLE"
                        )
                    )
                    groupedRowsCard(items: availableDownloaded) { entry in
                        translationRow(entry, isActive: entry.identifier == activeId)
                    }
                }

                // Remote Catalog Grouped by 48 Languages (`en` pinned first)
                ForEach(sortedLangCodes, id: \.self) { langCode in
                    if let entries = groupedByLang[langCode]?.sorted(by: {
                        $0.englishName.localizedCaseInsensitiveCompare($1.englishName) == .orderedAscending
                    }) {
                        langHeaderView(title: languageDisplayName(forCode: langCode), count: entries.count)
                        groupedRowsCard(items: entries) { entry in
                            translationRow(entry, isActive: entry.identifier == activeId)
                        }
                    }
                }

                if downloads.hasLoadedCatalogs, translationCatalog.isEmpty {
                    Text(settingsStore.translateLocalized(
                        "home:translations.noTranslations",
                        fallback: settingsStore.language == .ar ? "لم يتم العثور على ترجمات" : "No translations found"
                    ))
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: settingsStore.language))
                        .foregroundStyle(theme.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, BayaanScale.ms(20))
                }
            }
            .padding(.bottom, BayaanScale.ms(120))
        }
    }

    private func translationRow(_ entry: TranslationCatalogEntryModel, isActive: Bool) -> some View {
        let isDownloading = downloads.downloadingTranslationId == entry.identifier
        let isReady = entry.installState == .bundled || entry.installState == .installed
        let isDeletable = entry.installState == .installed && settingsStore.engine.isTranslationDeletable(editionId: entry.identifier)
        let displayTitle = translationDisplayName(for: entry.identifier, englishName: entry.englishName)
        let secondarySubtitle: String? = entry.name != entry.englishName && !entry.name.isEmpty ? entry.name : nil

        return HStack(spacing: BayaanScale.ms(10)) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(1)) {
                Text(displayTitle)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(13.5),
                        weight: isActive ? .semibold : .medium,
                        language: settingsStore.language
                    ))
                    .foregroundStyle(isActive ? theme.text : theme.text.opacity(0.85))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let subtitle = secondarySubtitle {
                    Text(subtitle)
                        .font(BayaanFont.ui(
                            size: BayaanScale.ms(11.5),
                            weight: .regular,
                            language: entry.direction == .rtl ? .ar : settingsStore.language
                        ))
                        .foregroundStyle(theme.textTertiary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            if isDownloading {
                HStack(spacing: BayaanScale.ms(6)) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(theme.text)
                    Text(formattedPercent(downloads.translationProgress))
                        .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: settingsStore.language))
                        .foregroundStyle(theme.textTertiary)
                }
                .allowsHitTesting(false)
            } else if isReady {
                HStack(spacing: BayaanScale.ms(4)) {
                    if isActive {
                        Circle()
                            .fill(theme.text)
                            .frame(width: BayaanScale.ms(8), height: BayaanScale.ms(8))
                            .allowsHitTesting(false)
                    }
                    if isDeletable {
                        Button {
                            pendingDeleteTranslation = entry
                        } label: {
                            SettingsVectorIconView(
                                .featherMinusCircle,
                                size: BayaanScale.ms(14),
                                color: theme.text.opacity(0.25)
                            )
                            .padding(BayaanScale.ms(6))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(settingsStore.translateLocalized(
                            "common:actions.delete",
                            fallback: settingsStore.language == .ar ? "حذف" : "Delete"
                        ))
                        .accessibilityIdentifier("translation_delete_\(entry.identifier)")
                    }
                }
            } else {
                Button {
                    startTranslationDownload(entry)
                } label: {
                    SettingsVectorIconView(
                        .featherArrowDown,
                        size: BayaanScale.ms(16),
                        color: theme.text.opacity(0.35)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(settingsStore.translateLocalized(
                    "common:actions.download",
                    fallback: settingsStore.language == .ar ? "تنزيل" : "Download"
                ))
                .accessibilityIdentifier("translation_download_\(entry.identifier)")
            }
        }
        .padding(.vertical, BayaanScale.ms(12))
        .padding(.horizontal, BayaanScale.ms(14))
        .background(
            rowTapTarget(title: displayTitle, subtitle: secondarySubtitle) {
                if isReady {
                    SettingsHaptics.light(enabled: settingsStore.hapticsEnabled)
                    settingsStore.setActiveTranslation(id: entry.identifier)
                } else if !isDownloading {
                    startTranslationDownload(entry)
                }
            }
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("translation_row_\(entry.identifier)")
    }

    // MARK: - Tafaseer Tab List

    private var tafaseerListBody: some View {
        let tafseerCatalog = downloads.tafseerCatalog
        let activeId = settingsStore.activeTafseerId
        let activeEntry = activeId.flatMap { id in
            tafseerCatalog.first { $0.identifier == id && ($0.installState == .bundled || $0.installState == .installed) }
        }
        let isArabicUI = settingsStore.language == .ar

        let preferredRows: [TafseerCatalogEntryModel] = isArabicUI
            ? sortedForDisplay(tafseerCatalog.filter { $0.identifier != activeId && Self.isUILanguage($0.language, .ar) })
            : []
        let preferredIds = Set(preferredRows.map(\.identifier))

        let availableDownloaded = sortedForDisplay(tafseerCatalog.filter {
            ($0.installState == .bundled || $0.installState == .installed)
                && $0.identifier != activeId
                && !preferredIds.contains($0.identifier)
        })

        let browseRows = tafseerCatalog.filter {
            $0.installState == .available && !preferredIds.contains($0.identifier)
        }
        let groupedByLang = Dictionary(grouping: browseRows, by: \.language)
        let uiLanguage = settingsStore.language
        let sortedLangs = groupedByLang.keys.sorted { a, b in
            Self.tafseerPrecedes(
                (language: a, name: tafseerLanguageDisplayName(a)),
                (language: b, name: tafseerLanguageDisplayName(b)),
                uiLanguage: uiLanguage
            )
        }

        return ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let activeEntry {
                    metaHeaderView(
                        settingsStore.translateLocalized(
                            "home:translations.activeTafseer",
                            fallback: isArabicUI ? "التفسير الحالي" : "ACTIVE TAFSEER"
                        )
                    )
                    activeCardView(
                        name: tafseerDisplayName(activeEntry),
                        language: tafseerLanguageDisplayName(activeEntry.language)
                    )
                }

                if !preferredRows.isEmpty {
                    langHeaderView(
                        title: languageDisplayName(forCode: settingsStore.language.rawValue),
                        count: preferredRows.count
                    )
                    groupedRowsCard(items: preferredRows) { entry in
                        tafseerRow(entry, isActive: entry.identifier == activeId)
                    }
                }

                if !availableDownloaded.isEmpty {
                    metaHeaderView(
                        settingsStore.translateLocalized(
                            "home:translations.available",
                            fallback: isArabicUI ? "المتاحة" : "AVAILABLE"
                        )
                    )
                    groupedRowsCard(items: availableDownloaded) { entry in
                        tafseerRow(entry, isActive: entry.identifier == activeId)
                    }
                }

                ForEach(sortedLangs, id: \.self) { lang in
                    if let entries = groupedByLang[lang].map(sortedForDisplay) {
                        langHeaderView(title: tafseerLanguageDisplayName(lang), count: entries.count)
                        groupedRowsCard(items: entries) { entry in
                            tafseerRow(entry, isActive: entry.identifier == activeId)
                        }
                    }
                }

                if downloads.hasLoadedCatalogs, tafseerCatalog.isEmpty {
                    Text(settingsStore.translateLocalized(
                        "home:translations.noTafaseer",
                        fallback: isArabicUI ? "لم يتم العثور على تفاسير" : "No tafaseer found"
                    ))
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: settingsStore.language))
                        .foregroundStyle(theme.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, BayaanScale.ms(20))
                }
            }
            .padding(.bottom, BayaanScale.ms(120))
        }
    }

    private func tafseerRow(_ entry: TafseerCatalogEntryModel, isActive: Bool) -> some View {
        let isDownloading = downloads.downloadingTafseerId == entry.identifier
        let isReady = entry.installState == .bundled || entry.installState == .installed
        let isDeletable = isReady
        let displayTitle = tafseerDisplayName(entry)
        let secondarySubtitle: String? = {
            if settingsStore.language != .en {
                return tafseerLanguageDisplayName(entry.language)
            }
            if entry.name != entry.englishName && !entry.name.isEmpty {
                return entry.name
            }
            return nil
        }()

        return HStack(spacing: BayaanScale.ms(10)) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(1)) {
                Text(displayTitle)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(13.5),
                        weight: isActive ? .semibold : .medium,
                        language: settingsStore.language
                    ))
                    .foregroundStyle(isActive ? theme.text : theme.text.opacity(0.85))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let subtitle = secondarySubtitle {
                    Text(subtitle)
                        .font(BayaanFont.ui(
                            size: BayaanScale.ms(11.5),
                            weight: .regular,
                            language: entry.direction == .rtl ? .ar : settingsStore.language
                        ))
                        .foregroundStyle(theme.textTertiary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            if isDownloading {
                HStack(spacing: BayaanScale.ms(6)) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(theme.text)
                    Text(formattedPercent(downloads.tafseerProgress))
                        .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: settingsStore.language))
                        .foregroundStyle(theme.textTertiary)
                }
                .allowsHitTesting(false)
            } else if isReady {
                HStack(spacing: BayaanScale.ms(4)) {
                    if isActive {
                        Circle()
                            .fill(theme.text)
                            .frame(width: BayaanScale.ms(8), height: BayaanScale.ms(8))
                            .allowsHitTesting(false)
                    }
                    if isDeletable {
                        Button {
                            pendingDeleteTafseer = entry
                        } label: {
                            SettingsVectorIconView(
                                .featherMinusCircle,
                                size: BayaanScale.ms(14),
                                color: theme.text.opacity(0.25)
                            )
                            .padding(BayaanScale.ms(6))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(settingsStore.translateLocalized(
                            "common:actions.delete",
                            fallback: settingsStore.language == .ar ? "حذف" : "Delete"
                        ))
                        .accessibilityIdentifier("tafseer_delete_\(entry.identifier)")
                    }
                }
            } else {
                Button {
                    startTafseerDownload(entry)
                } label: {
                    SettingsVectorIconView(
                        .featherArrowDown,
                        size: BayaanScale.ms(16),
                        color: theme.text.opacity(0.35)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(settingsStore.translateLocalized(
                    "common:actions.download",
                    fallback: settingsStore.language == .ar ? "تنزيل" : "Download"
                ))
                .accessibilityIdentifier("tafseer_download_\(entry.identifier)")
            }
        }
        .padding(.vertical, BayaanScale.ms(12))
        .padding(.horizontal, BayaanScale.ms(14))
        .background(
            rowTapTarget(title: displayTitle, subtitle: secondarySubtitle) {
                if isReady {
                    SettingsHaptics.light(enabled: settingsStore.hapticsEnabled)
                    settingsStore.setActiveTafseer(id: entry.identifier)
                } else if !isDownloading {
                    startTafseerDownload(entry)
                }
            }
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tafseer_row_\(entry.identifier)")
    }

    /// The whole row, padding included, is one button (`styles.row` is the `Pressable`). It sits behind
    /// the row's content so the delete and download buttons keep their own taps.
    private func rowTapTarget(title: String, subtitle: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Color.clear.contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowPressStyle(pressedColor: theme.text.opacity(0.06)))
        .accessibilityLabel([title, subtitle].compactMap { $0 }.joined(separator: ", "))
    }

    // MARK: - Shared Card & Section Components (`TranslationsContent.tsx:1059-1164`)

    private func metaHeaderView(_ title: String) -> some View {
        Text(settingsStore.language.isRTL ? title : title.uppercased())
            .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: settingsStore.language))
            .tracking(settingsStore.latinTracking(1.2))
            .foregroundStyle(theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, BayaanScale.ms(18))
            .padding(.top, BayaanScale.ms(12))
            .padding(.bottom, BayaanScale.ms(6))
            .accessibilityAddTraits(.isHeader)
    }

    private func langHeaderView(title: String, count: Int) -> some View {
        HStack(spacing: BayaanScale.ms(6)) {
            Text(settingsStore.language.isRTL ? title : title.uppercased())
                .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: settingsStore.language))
                .tracking(settingsStore.latinTracking(1.2))
                .foregroundStyle(theme.textTertiary)
            Text(settingsStore.localizeDigits("\(count)"))
                .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .regular, language: settingsStore.language))
                .foregroundStyle(theme.textTertiary)
            Spacer()
        }
        .padding(.horizontal, BayaanScale.ms(18))
        .padding(.top, BayaanScale.ms(20))
        .padding(.bottom, BayaanScale.ms(8))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func activeCardView(name: String, language: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
        let activeBadgeLabel = settingsStore.translateLocalized(
            "home:translations.active",
            fallback: settingsStore.language == .ar ? "مفعّل" : "Active"
        )
        return HStack(spacing: BayaanScale.ms(12)) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                Text(name)
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: settingsStore.language))
                    .foregroundStyle(theme.text.opacity(0.85))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(language)
                    .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .regular, language: settingsStore.language))
                    .foregroundStyle(theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Text(activeBadgeLabel)
                .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: settingsStore.language))
                .tracking(settingsStore.latinTracking(0.3))
                .foregroundStyle(theme.textSecondary)
                .padding(.horizontal, BayaanScale.ms(10))
                .padding(.vertical, BayaanScale.ms(4))
                .background(
                    theme.text.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
                )
        }
        .padding(BayaanScale.ms(14))
        .padding(1)
        .background(theme.text.opacity(0.04), in: shape)
        .overlay(shape.strokeBorder(theme.text.opacity(0.06), lineWidth: 1))
        .padding(.horizontal, BayaanScale.ms(16))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("translations_active_card")
    }

    private func groupedRowsCard<Item: Identifiable, RowView: View>(
        items: [Item],
        @ViewBuilder row: @escaping (Item) -> RowView
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
        return VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Rectangle()
                        .fill(theme.text.opacity(0.06))
                        .frame(height: 1)
                        .padding(.horizontal, BayaanScale.ms(14))
                }
                row(item)
            }
        }
        .padding(1)
        .background(theme.text.opacity(0.04), in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(theme.text.opacity(0.06), lineWidth: 1))
        .padding(.horizontal, BayaanScale.ms(16))
    }

    // MARK: - Downloads & Deletes

    private func startTranslationDownload(_ entry: TranslationCatalogEntryModel) {
        SettingsHaptics.light(enabled: settingsStore.hapticsEnabled)
        if downloads.startTranslationDownload(id: entry.identifier, settingsStore: settingsStore) == nil {
            presentDownloadInProgress()
        }
    }

    private func startTafseerDownload(_ entry: TafseerCatalogEntryModel) {
        SettingsHaptics.light(enabled: settingsStore.hapticsEnabled)
        if downloads.startTafseerDownload(id: entry.identifier, settingsStore: settingsStore) == nil {
            presentDownloadInProgress()
        }
    }

    private func performDeleteTranslation(_ entry: TranslationCatalogEntryModel) {
        Task { await downloads.deleteTranslation(id: entry.identifier, settingsStore: settingsStore) }
    }

    private func performDeleteTafseer(_ entry: TafseerCatalogEntryModel) {
        Task { await downloads.deleteTafseer(id: entry.identifier, settingsStore: settingsStore) }
    }

    private func presentDownloadInProgress() {
        let isArabic = settingsStore.language == .ar
        presentAlert(
            title: settingsStore.translateLocalized(
                "home:translations.downloadInProgress",
                fallback: isArabic ? "جارٍ التنزيل" : "Download In Progress"
            ),
            message: settingsStore.translateLocalized(
                "home:translations.waitForDownload",
                fallback: isArabic
                    ? "يرجى الانتظار حتى يكتمل التنزيل الحالي قبل بدء تنزيل آخر."
                    : "Please wait until the current download completes before starting another."
            )
        )
    }

    private func presentUnseenFailure() {
        guard let failure = downloads.takeFailure() else { return }
        let isArabic = settingsStore.language == .ar
        let message: String
        switch failure {
        case .translation:
            message = settingsStore.translateLocalized(
                "home:translations.translationDownloadFailed",
                fallback: isArabic
                    ? "تعذّر تنزيل هذه الترجمة. يُرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى."
                    : "Unable to download this translation. Please check your internet connection and try again."
            )
        case .tafseer:
            message = settingsStore.translateLocalized(
                "home:translations.tafseerDownloadFailed",
                fallback: isArabic
                    ? "تعذّر تنزيل هذا التفسير. يُرجى التحقق من اتصالك بالإنترنت والمحاولة مرة أخرى."
                    : "Unable to download this tafseer. Please check your internet connection and try again."
            )
        }
        presentAlert(
            title: settingsStore.translateLocalized(
                "home:translations.downloadFailedTitle",
                fallback: isArabic ? "فشل التنزيل" : "Download Failed"
            ),
            message: message
        )
    }

    private func presentAlert(title: String, message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }

    // MARK: - Tafseer Order (`compareTafaseer`, `i18n/tafseer.ts:71-95`)

    static func isUILanguage(_ editionLanguage: String, _ uiLanguage: LanguageCode) -> Bool {
        let name = editionLanguage.trimmingCharacters(in: .whitespaces)
        return name.lowercased() == uiLanguage.rawValue
            || tafseerEnglishNameToCode[name.capitalized] == uiLanguage.rawValue
    }

    /// Editions and groups in the UI language first, then by the name shown.
    static func tafseerPrecedes(
        _ a: (language: String, name: String),
        _ b: (language: String, name: String),
        uiLanguage: LanguageCode
    ) -> Bool {
        let aPreferred = isUILanguage(a.language, uiLanguage)
        let bPreferred = isUILanguage(b.language, uiLanguage)
        if aPreferred != bPreferred { return aPreferred }
        let locale = Locale(identifier: uiLanguage.rawValue)
        return a.name.compare(b.name, options: .caseInsensitive, locale: locale) == .orderedAscending
    }

    private func sortedForDisplay(_ entries: [TafseerCatalogEntryModel]) -> [TafseerCatalogEntryModel] {
        let uiLanguage = settingsStore.language
        let named = entries.map { (entry: $0, key: (language: $0.language, name: tafseerDisplayName($0))) }
        return named
            .sorted { Self.tafseerPrecedes($0.key, $1.key, uiLanguage: uiLanguage) }
            .map { $0.entry }
    }

    // MARK: - Localized Display Helpers

    private func languageDisplayName(forCode code: String) -> String {
        settingsStore.engine.translationLanguageDisplayName(
            code: code,
            language: settingsStore.language
        )
    }

    private func tafseerLanguageDisplayName(_ name: String) -> String {
        if let code = Self.tafseerEnglishNameToCode[name] {
            return languageDisplayName(forCode: code)
        }
        return name
    }

    private func translationDisplayName(for id: String, englishName: String?) -> String {
        switch id {
        case "saheeh":
            return settingsStore.translateLocalized(
                "sheets:translationContent.names.saheeh",
                fallback: settingsStore.language == .ar
                    ? "صحيح إنترناشونال (بالإنجليزية)"
                    : "Saheeh International"
            )
        case "clear-quran":
            return settingsStore.translateLocalized(
                "sheets:translationContent.names.clearQuran",
                fallback: settingsStore.language == .ar
                    ? "القرآن الواضح (بالإنجليزية)"
                    : "The Clear Quran"
            )
        default:
            if let englishName, !englishName.isEmpty {
                return englishName
            }
            return id
        }
    }

    private func formattedPercent(_ fraction: Double) -> String {
        let pct = Int((fraction * 100).rounded())
        return settingsStore.translateWithLocalized(
            "sheets:percent",
            params: [TranslationParam(key: "value", value: "\(pct)")],
            fallback: settingsStore.language == .ar
                ? settingsStore.localizeDigits("\(pct)٪")
                : "\(pct)%"
        )
    }

    private func tafseerDisplayName(_ entry: TafseerCatalogEntryModel) -> String {
        let key = "home:tafseerNames.\(entry.identifier)"
        return settingsStore.translateLocalized(key, fallback: entry.englishName)
    }
}
