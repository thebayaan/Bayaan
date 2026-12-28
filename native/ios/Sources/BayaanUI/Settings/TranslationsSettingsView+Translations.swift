import BayaanCoreModels
import OSLog
import SwiftUI

/// The Translations tab (`components/screens/translations/TranslationsTab.tsx`): the active edition, the search
/// box, then the editions on the device and the ones to download by language.
extension TranslationsSettingsView {
    var translationsListBody: some View {
        let listing = translationListing
        let activeEntry = listing.active
        let activeId = activeEntry?.identifier ?? settingsStore.activeTranslationId
        let sortedLangCodes = settingsStore.engine
            .translationLanguageCodesForPicker(
                codes: Array(listing.remoteByLanguage.keys),
                language: settingsStore.language
            )
            .filter { listing.remoteByLanguage[$0] != nil }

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

                TranslationSearchField(
                    query: $translationQuery,
                    isShown: activeTab == .translations,
                    settingsStore: settingsStore
                )

                // Available (downloaded / bundled other than active)
                if !listing.available.isEmpty {
                    metaHeaderView(
                        settingsStore.translateLocalized(
                            "home:translations.available",
                            fallback: settingsStore.language == .ar ? "المتاحة" : "AVAILABLE"
                        )
                    )
                    groupedRowsCard(items: listing.available) { entry in
                        translationRow(entry, isActive: entry.identifier == activeId)
                    }
                }

                // Remote Catalog Grouped by 48 Languages (`en` pinned first)
                ForEach(sortedLangCodes, id: \.self) { langCode in
                    if let entries = listing.remoteByLanguage[langCode] {
                        langHeaderView(title: languageDisplayName(forCode: langCode), count: entries.count)
                        groupedRowsCard(items: entries) { entry in
                            translationRow(entry, isActive: entry.identifier == activeId)
                        }
                    }
                }

                if downloads.hasLoadedCatalogs, listing.available.isEmpty, listing.remoteByLanguage.isEmpty {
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
        .scrollDismissesKeyboard(.interactively)
    }

    private var translationListing: TranslationListing {
        TranslationListing(
            catalog: downloads.translationCatalog,
            chosenId: settingsStore.activeTranslationId,
            query: translationQuery,
            englishLanguageName: {
                settingsStore.engine.translationLanguageDisplayName(code: $0, language: .en)
            },
            shownTitle: { translationDisplayName(for: $0.identifier, englishName: $0.englishName) }
        )
    }

    private func translationRow(_ entry: TranslationCatalogEntryModel, isActive: Bool) -> some View {
        let isDownloading = downloads.downloadingTranslationId == entry.identifier
        let isReady = entry.installState == .bundled || entry.installState == .installed
        let isDeletable = entry.installState == .installed && settingsStore.engine.isTranslationDeletable(editionId: entry.identifier)
        let displayTitle = translationDisplayName(for: entry.identifier, englishName: entry.englishName)
        let secondarySubtitle: String? = entry.name != entry.englishName && !entry.name.isEmpty ? entry.name : nil
        // TEMPORARY: says whether the row is drawn again once its download has started.
        if isDownloading {
            downloadTapDiagnostic.notice("TEMP download row shows progress \(entry.identifier, privacy: .public)")
        }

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
                        EditionDeleteButton(
                            settingsStore: settingsStore,
                            title: settingsStore.translateLocalized(
                                "home:translations.deleteTranslationTitle",
                                fallback: settingsStore.language == .ar ? "حذف الترجمة" : "Delete Translation"
                            ),
                            editionName: displayTitle,
                            onConfirm: { performDeleteTranslation(entry) }
                        )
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
}

/// What the Translations tab lists under its search box (`store/translationPicker.ts`).
struct TranslationListing {
    /// The edition the reader shows: the chosen one when it is on the device, else The Clear Quran.
    let active: TranslationCatalogEntryModel?
    /// Editions on the device other than the active one, by title.
    let available: [TranslationCatalogEntryModel]
    /// Editions to download, by language code.
    let remoteByLanguage: [String: [TranslationCatalogEntryModel]]

    /// The authors of the bundled editions, which the catalogue does not carry (`types/translation.ts`).
    private static let bundledAuthors = ["clear-quran": "Dr. Mustafa Khattab"]

    /// Search over name, author and language; an empty query matches everything (`matchesTranslationQuery`).
    static func matches(_ query: String, _ fields: [String]) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return needle.isEmpty || fields.contains { $0.lowercased().contains(needle) }
    }

    /// `englishLanguageName` names a language code in English, which is what a search for a language matches.
    init(
        catalog: [TranslationCatalogEntryModel],
        chosenId: String,
        query: String,
        englishLanguageName: (String) -> String,
        shownTitle: (TranslationCatalogEntryModel) -> String
    ) {
        func isOnDevice(_ entry: TranslationCatalogEntryModel) -> Bool {
            entry.installState == .bundled || entry.installState == .installed
        }
        let active = catalog.first { $0.identifier == chosenId && isOnDevice($0) }
            ?? catalog.first { $0.identifier == BayaanTranslationDefaults.editionId }
        self.active = active

        var languageNames: [String: String] = [:]
        let found = catalog.filter { entry in
            let language = languageNames[entry.language] ?? englishLanguageName(entry.language)
            languageNames[entry.language] = language
            return Self.matches(query, [
                entry.englishName, entry.name, shownTitle(entry), Self.bundledAuthors[entry.identifier] ?? "", language,
            ])
        }
        func byTitle(_ entries: [TranslationCatalogEntryModel]) -> [TranslationCatalogEntryModel] {
            entries.sorted { $0.englishName.localizedCaseInsensitiveCompare($1.englishName) == .orderedAscending }
        }
        available = byTitle(found.filter { isOnDevice($0) && $0.identifier != active?.identifier })
        remoteByLanguage = Dictionary(grouping: found.filter { $0.installState == .available }, by: \.language)
            .mapValues(byTitle)
    }
}

/// `SearchInput.tsx` as the Translations tab draws it.
private struct TranslationSearchField: View {
    @Environment(\.bayaanTheme) private var theme

    @Binding var query: String
    /// The tab stays mounted while the other one is up, and must not keep the keyboard then.
    let isShown: Bool
    let settingsStore: AppSettingsStore

    @FocusState private var isFocused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
        let placeholder = settingsStore.translateLocalized(
            "home:translations.searchTranslations",
            fallback: settingsStore.language == .ar ? "ابحث في الترجمات..." : "Search translations..."
        )
        HStack(spacing: BayaanScale.ms(10)) {
            SettingsVectorIconView(
                .featherSearch,
                size: BayaanScale.ms(16),
                color: theme.text.opacity(0.25)
            )
            TextField(
                "",
                text: $query,
                prompt: Text(placeholder).foregroundStyle(theme.text.opacity(0.35))
            )
            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: settingsStore.language))
            .foregroundStyle(theme.text)
            .autocorrectionDisabled()
            .focused($isFocused)
            #if os(iOS)
            .textInputAutocapitalization(.never)
            .submitLabel(.search)
            #endif
            .accessibilityLabel(placeholder)
            .accessibilityIdentifier("translations_search_input")

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: BayaanScale.ms(15)))
                        .foregroundStyle(theme.text.opacity(0.35))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(settingsStore.translateLocalized(
                    "common:actions.clear",
                    fallback: settingsStore.language == .ar ? "مسح" : "Clear"
                ))
            }
        }
        .padding(.horizontal, BayaanScale.ms(12))
        .padding(.vertical, BayaanScale.ms(10))
        .padding(1)
        .background(theme.text.opacity(0.04), in: shape)
        .overlay(shape.strokeBorder(theme.text.opacity(0.06), lineWidth: 1))
        // The whole box opens the keyboard, not only the line of text.
        .contentShape(shape)
        .onTapGesture { isFocused = true }
        .padding(.horizontal, BayaanScale.ms(16))
        .padding(.top, BayaanScale.ms(12))
        .onChange(of: isShown) { _, shown in
            if !shown { isFocused = false }
        }
    }
}
