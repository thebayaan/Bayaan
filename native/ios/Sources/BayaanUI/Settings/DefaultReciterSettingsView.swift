import BayaanCoreModels
import SwiftUI

/// Exact 1:1 SwiftUI port of `origin/develop/app/(tabs)/(d.settings)/default-reciter.tsx`:
/// - Current Default Reciter card (`72x72@ms` `CollectionReciterImageView`, display name, primary rewayah)
/// - `CHANGE DEFAULT RECITER` header + SearchInput (`text@4%` fill, `text@6%` border)
/// - Complete-Quran reciters (`surahTotal >= 114 || surahList.count >= 114`) ranked via Rust `engine.rankReciters`
/// - Empty query hint (`settings:defaultReciter.completeOnly`) vs no-results hint (`settings:defaultReciter.noResults`)
/// - Tapping a result persists `settingsStore.defaultReciterId` in Rust `UserDb` and pops back when pushed.
public struct DefaultReciterSettingsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @Bindable public var settingsStore: AppSettingsStore
    public let hideBackButtonInSplit: Bool

    @State private var searchQuery: String = ""
    @State private var allCompleteReciters: [CatalogReciter] = []
    @State private var completeById: [String: CatalogReciter] = [:]
    @State private var searchResults: [CatalogReciter] = []
    @State private var currentReciter: CatalogReciter?
    @FocusState private var isSearchFocused: Bool

    public init(
        settingsStore: AppSettingsStore,
        hideBackButtonInSplit: Bool = false
    ) {
        self.settingsStore = settingsStore
        self.hideBackButtonInSplit = hideBackButtonInSplit
    }

    public var body: some View {
        let isArabic = settingsStore.language == .ar
        let title = settingsStore.translateLocalized(
            "settings:layout.defaultReciter",
            fallback: isArabic ? "القارئ الافتراضي" : "Default Reciter"
        )

        ZStack {
            theme.background.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                if let reciter = currentReciter {
                    currentReciterCard(reciter)
                        .padding(.horizontal, BayaanScale.ms(15))
                        .padding(.top, BayaanScale.ms(15))
                        .padding(.bottom, BayaanScale.vs(16))
                }

                VStack(alignment: .leading, spacing: 0) {
                    SettingsPhoneSectionHeader(
                        settingsStore.translateLocalized(
                            "settings:defaultReciter.changeHeader",
                            fallback: isArabic ? "تغيير القارئ الافتراضي" : "Change Default Reciter"
                        ),
                        language: settingsStore.language,
                        tracking: settingsStore.latinTracking(1.2),
                        useTertiaryColor: true,
                        bottomPadding: BayaanScale.vs(8)
                    )

                    searchBar
                }
                .padding(.horizontal, BayaanScale.ms(15))
                .padding(.bottom, BayaanScale.ms(8))

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        if searchResults.isEmpty {
                            let emptyMessage = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? settingsStore.translateLocalized(
                                    "settings:defaultReciter.completeOnly",
                                    fallback: isArabic
                                        ? "يُعرض فقط القرّاء الذين لديهم تلاوة كاملة للقرآن"
                                        : "Only reciters with complete Quran are shown"
                                )
                                : settingsStore.translateLocalized(
                                    "settings:defaultReciter.noResults",
                                    fallback: isArabic ? "لم يُعثر على قرّاء" : "No reciters found"
                                )
                            Text(emptyMessage)
                                .font(BayaanFont.ui(
                                    size: BayaanScale.ms(13),
                                    weight: .regular,
                                    language: settingsStore.language
                                ))
                                .foregroundStyle(theme.textTertiary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, BayaanScale.ms(15))
                                .accessibilityIdentifier("default_reciter_empty_hint")
                        } else {
                            ForEach(searchResults) { reciter in
                                reciterResultRow(reciter)
                            }
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(15))
                    .padding(.bottom, BayaanScale.ms(124))
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .settingsPageColumnCap()
        }
        .settingsSubpageChrome(
            title: title,
            language: settingsStore.language,
            hideBackButton: hideBackButtonInSplit
        )
        .onAppear {
            loadCatalog()
        }
        .onChange(of: searchQuery) { _, next in
            runSearch(query: next)
        }
        .onChange(of: settingsStore.defaultReciterId) { _, _ in
            resolveCurrentReciter()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_subpage_default_reciter")
    }

    private func currentReciterCard(_ reciter: CatalogReciter) -> some View {
        let shape = RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
        let imgSize = BayaanScale.ms(72)
        return HStack(spacing: BayaanScale.ms(15)) {
            CollectionReciterImageView(
                reciterId: reciter.id,
                slug: reciter.slug,
                name: reciter.name,
                imageUrl: reciter.imageUrl,
                size: imgSize,
                cornerRadius: BayaanScale.ms(10),
                placeholderIconSize: BayaanScale.ms(28)
            )

            VStack(alignment: .leading, spacing: BayaanScale.vs(4)) {
                Text(displayName(for: reciter))
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(16),
                        weight: .semibold,
                        language: settingsStore.language
                    ))
                    .foregroundStyle(theme.text.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let primaryRewayah = primaryRewayahLabel(for: reciter) {
                    Text(primaryRewayah)
                        .font(BayaanFont.ui(
                            size: BayaanScale.ms(12),
                            weight: .regular,
                            language: settingsStore.language
                        ))
                        .foregroundStyle(theme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(BayaanScale.ms(16))
        .padding(1)
        .background(theme.text.opacity(0.04), in: shape)
        .overlay(shape.strokeBorder(theme.text.opacity(0.06), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("default_reciter_current_card")
    }

    private var searchBar: some View {
        let shape = RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
        let placeholder = settingsStore.translateLocalized(
            "settings:defaultReciter.searchPlaceholder",
            fallback: settingsStore.language == .ar ? "ابحث عن القرّاء…" : "Search reciters..."
        )
        return HStack(spacing: BayaanScale.ms(10)) {
            SettingsVectorIconView(
                .featherSearch,
                size: BayaanScale.ms(16),
                color: theme.text.opacity(0.25)
            )
            TextField(
                "",
                text: $searchQuery,
                prompt: Text(placeholder).foregroundStyle(theme.text.opacity(0.35))
            )
            .font(BayaanFont.ui(
                size: BayaanScale.ms(14),
                weight: .regular,
                language: settingsStore.language
            ))
            .foregroundStyle(theme.text)
            .autocorrectionDisabled()
            .focused($isSearchFocused)
            #if os(iOS)
            .textInputAutocapitalization(.never)
            .submitLabel(.search)
            #endif
            .accessibilityIdentifier("default_reciter_search_input")

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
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
        .onTapGesture { isSearchFocused = true }
    }

    private func reciterResultRow(_ reciter: CatalogReciter) -> some View {
        let isSelected = currentReciter?.id == reciter.id
        let secondary: String = {
            if reciter.rewayat.count > 1 {
                let count = reciter.rewayat.count
                let formattedCount = settingsStore.formatNumber(Int64(count))
                let raw = settingsStore.engine.translatePlural(
                    key: "home:reciterCard.rewayatAvailable",
                    count: Int64(count),
                    params: [TranslationParam(key: "count", value: formattedCount)]
                )
                if raw.isEmpty || raw == "home:reciterCard.rewayatAvailable" {
                    if settingsStore.language == .ar {
                        switch count {
                        case 2: return "روايتان متاحتان"
                        case 3 ... 10: return "\(formattedCount) روايات متاحة"
                        default: return "\(formattedCount) رواية متاحة"
                        }
                    }
                    return "\(count) rewayat available"
                }
                return raw
            }
            return primaryRewayahLabel(for: reciter) ?? ""
        }()

        return Button {
            SettingsHaptics.light(enabled: settingsStore.hapticsEnabled)
            settingsStore.defaultReciterId = reciter.id
            currentReciter = reciter
            if !hideBackButtonInSplit {
                dismiss()
            }
        } label: {
            HStack(spacing: BayaanScale.ms(12)) {
                CollectionReciterImageView(
                    reciterId: reciter.id,
                    slug: reciter.slug,
                    name: reciter.name,
                    imageUrl: reciter.imageUrl,
                    size: BayaanScale.ms(50),
                    cornerRadius: BayaanScale.ms(25),
                    placeholderIconSize: BayaanScale.ms(20)
                )
                .clipShape(Circle())
                .overlay {
                    if isSelected {
                        Circle().strokeBorder(theme.readableAccent(), lineWidth: BayaanScale.ms(1))
                    }
                }

                VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                    Text(displayName(for: reciter))
                        .font(BayaanFont.ui(
                            size: BayaanScale.ms(14),
                            weight: .semibold,
                            language: settingsStore.language
                        ))
                        .foregroundStyle(theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if !secondary.isEmpty {
                        Text(secondary)
                            .font(BayaanFont.ui(
                                size: BayaanScale.ms(12),
                                weight: .regular,
                                language: settingsStore.language
                            ))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if isSelected {
                    SettingsVectorIconView(
                        .featherCheck,
                        size: BayaanScale.ms(20),
                        color: theme.readableAccent()
                    )
                }
            }
            .padding(.vertical, BayaanScale.ms(8))
            .padding(.horizontal, BayaanScale.ms(6))
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowPressStyle(pressedColor: theme.text.opacity(0.06)))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("default_reciter_item_\(reciter.id)")
    }

    // MARK: - Rust Reciter Catalog Loading & Ranking

    private func loadCatalog() {
        let engine = settingsStore.engine
        let isArabic = settingsStore.language == .ar
        let catalog = (try? engine.listRecitersSortedByName(arabic: isArabic)) ?? []
        let complete = catalog.filter { reciter in
            reciter.rewayat.contains { stream in
                stream.surahTotal >= 114 || stream.surahList.count >= 114
            }
        }
        allCompleteReciters = complete
        completeById = Dictionary(uniqueKeysWithValues: complete.map { ($0.id, $0) })
        resolveCurrentReciter(fallbackCatalog: catalog)
        runSearch(query: searchQuery)
    }

    private func resolveCurrentReciter(fallbackCatalog: [CatalogReciter]? = nil) {
        let engine = settingsStore.engine
        let savedId = settingsStore.defaultReciterId
        if !savedId.isEmpty, let matched = completeById[savedId] ?? (try? engine.reciter(id: savedId)) {
            currentReciter = matched
            return
        }
        let builtInId = BayaanAudioPlayer.defaultReciterId
        if let builtIn = completeById[builtInId] ?? (try? engine.reciter(id: builtInId)) {
            currentReciter = builtIn
            return
        }
        if let firstHafs = allCompleteReciters.first(where: { r in
            r.rewayat.contains { $0.mushafRewayah == .hafs || $0.displayName.localizedCaseInsensitiveContains("hafs") }
        }) {
            currentReciter = firstHafs
            return
        }
        currentReciter = allCompleteReciters.first ?? fallbackCatalog?.first
    }

    private func runSearch(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            return
        }
        searchResults = Self.rankedReciters(engine: settingsStore.engine, query: trimmed, within: completeById)
    }

    /// The matches among `reciters`, best first. The ranking is not cut off: it covers the whole catalogue
    /// before the narrowing, so a limit would hide matching reciters.
    static func rankedReciters(
        engine: any BayaanEngineProtocol,
        query: String,
        within reciters: [String: CatalogReciter]
    ) -> [CatalogReciter] {
        let ranked = (try? engine.rankReciters(query: query, limit: nil, cancel: nil)) ?? []
        var ordered: [CatalogReciter] = []
        var seen: Set<String> = []
        for hit in ranked {
            if let reciter = reciters[hit.reciterId], seen.insert(reciter.id).inserted {
                ordered.append(reciter)
            }
        }
        return ordered
    }

    private func displayName(for reciter: CatalogReciter) -> String {
        let isArabic = settingsStore.language == .ar
        if let resolved = try? settingsStore.engine.reciterDisplayName(reciterId: reciter.id, arabic: isArabic),
           !resolved.isEmpty
        {
            return resolved
        }
        if isArabic, let ar = reciter.nameArabic, !ar.isEmpty {
            return ar
        }
        return reciter.name
    }

    private func primaryRewayahLabel(for reciter: CatalogReciter) -> String? {
        let hafsFirst = reciter.rewayat.first { $0.mushafRewayah == .hafs } ?? reciter.rewayat.first
        guard let stream = hafsFirst else { return nil }
        let raw = !stream.displayName.isEmpty ? stream.displayName : stream.rawName
        let localized = collectionRewayahEntryDisplayName(
            slug: stream.slug,
            rawFallback: raw,
            engine: settingsStore.engine,
            language: settingsStore.language
        )
        return localized.isEmpty ? nil : localized
    }
}
