import BayaanCoreModels
import SwiftUI

// MARK: - Sheet Host Localization Helper (Verified `crates/bayaan-i18n/locales/{en,ar}/*.json` Keys)

enum BayaanSheetHostL10n {
    static func t(
        _ engine: (any BayaanEngineProtocol)?,
        _ key: String,
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let value = engine.translate(key)
            if !isMissing(value, key: key) {
                return value
            }
        }
        return language == .ar ? ar : en
    }

    static func tWith(
        _ engine: (any BayaanEngineProtocol)?,
        _ key: String,
        params: [TranslationParam],
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let value = engine.translateWith(key: key, params: params)
            if !isMissing(value, key: key) && !value.contains("{{") {
                return value
            }
        }
        var rendered = language == .ar ? ar : en
        for param in params {
            rendered = rendered.replacingOccurrences(of: "{{\(param.key)}}", with: param.value)
        }
        return rendered
    }

    static func formatInt(
        _ value: Int,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        if engine.currentLanguage() == language {
            return engine.formatNumber(Int64(value))
        }
        let raw = "\(value)"
        return language == .ar ? toArabicIndicDigits(raw) : raw
    }

    private static func isMissing(_ value: String, key: String) -> Bool {
        if value.isEmpty || value == key { return true }
        if value.contains(":") && value.contains(".") && !value.contains(" ") { return true }
        if !value.contains(" ") && value.contains(".") && key.hasSuffix(value) { return true }
        return false
    }

    private static func toArabicIndicDigits(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count * 2)
        for scalar in text.unicodeScalars {
            if scalar.value >= 0x30 && scalar.value <= 0x39,
               let arabicDigit = UnicodeScalar(0x0660 + (scalar.value - 0x30))
            {
                out.unicodeScalars.append(arabicDigit)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}

// MARK: - Reciter Choice Rules (`SelectReciterSheet.tsx` & `useReciterSelection.ts`)

/// The two values the choice sheet shares with Settings > Reciter Choice. They are changed through the
/// settings store, because that screen shows the store's copy and is not told of a direct write.
@MainActor
struct BayaanReciterChoicePreferences {
    let settingsStore: AppSettingsStore?
    let engine: any BayaanEngineProtocol

    var askEveryTime: Bool {
        if let settingsStore { return settingsStore.askEveryTime }
        let stored = (try? engine.getPreference(key: "settings.askEveryTime")) ?? nil
        return stored != "0"
    }

    func setAskEveryTime(_ isOn: Bool) {
        if let settingsStore {
            settingsStore.askEveryTime = isOn
        } else {
            write(key: "settings.askEveryTime", value: isOn ? "1" : "0")
        }
    }

    /// The pick becomes the default only when the sheet will not ask again.
    func recordChoice(_ choice: ReciterChoiceAction) {
        guard !askEveryTime else { return }
        if let settingsStore {
            settingsStore.defaultReciterSelection = choice
        } else {
            write(key: "settings.defaultReciterSelection", value: choice.rawValue)
        }
    }

    private func write(key: String, value: String) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: key, value: value, updatedAtMs: nowMs)
    }
}

extension BayaanAudioPlayer {
    /// The user's default reciter, else the built-in one (`resolveDefaultReciter` in `store/reciterStore.ts`).
    var defaultCatalogReciter: CatalogReciter? {
        let savedId = (try? engine.getAppSettings())?.defaultReciterId?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !savedId.isEmpty, let saved = try? engine.reciter(id: savedId) {
            return saved
        }
        return try? engine.reciter(id: Self.defaultReciterId)
    }

    /// Says that the default reciter has not recorded `surah`. Returns `false`, and says nothing, when
    /// that is not why the surah did not play.
    @discardableResult
    func postNoticeIfDefaultReciterLacks(_ surah: SurahMeta) -> Bool {
        guard let reciter = defaultCatalogReciter else { return false }
        let hasSurah = reciter.rewayat.contains { stream in
            stream.surahList.isEmpty || stream.surahTotal >= 114 || stream.surahList.contains(surah.id)
        }
        guard !hasSurah else { return false }

        let language = engine.currentLanguage()
        let title = BayaanSheetHostL10n.tWith(
            engine,
            "sheets:selectReciter.surahUnavailable",
            params: [
                TranslationParam(
                    key: "reciter",
                    value: M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
                ),
                TranslationParam(key: "surah", value: M5Formatting.surahDisplayName(surah, language: language)),
            ],
            language: language,
            en: "{{reciter}} has not recorded {{surah}}",
            ar: "لا توجد تلاوة لسورة {{surah}} بصوت {{reciter}}"
        )
        let message = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.surahUnavailableHint",
            language: language,
            en: "Choose another reciter for it.",
            ar: "اختر لها قارئًا آخر."
        )
        postNotice(
            AudioNoticeModel(
                kind: .mushafUntrackedSurah,
                preset: .error,
                title: title,
                message: message,
                surah: surah.id,
                // A repeated tap is a new notice, with its full time on screen.
                dedupeKey: "surah-unavailable|\(reciter.id)|\(surah.id)|\(UUID().uuidString)"
            )
        )
        return true
    }
}

/// Sheet #4 (`select-reciter` custom callback variant for System Playlists).
/// Sheet #4 (`select-reciter` — `SelectReciterSheet.tsx` 1:1):
/// Compact 3-option reciter choice sheet shown when tapping Play on a Surah with `askEveryTime` enabled:
/// Use Default Reciter, Random Reciter, Browse All Reciters, plus the "Ask every time" switch.
public struct BayaanSelectReciterChoiceSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let surahNumber: UInt16
    public let player: BayaanAudioPlayer
    public let engine: any BayaanEngineProtocol
    public let settingsStore: AppSettingsStore?
    public let onBrowseAllReciters: () -> Void

    @State private var askEveryTime: Bool = true

    public init(
        surahNumber: UInt16,
        player: BayaanAudioPlayer,
        engine: any BayaanEngineProtocol,
        settingsStore: AppSettingsStore? = nil,
        onBrowseAllReciters: @escaping () -> Void
    ) {
        self.surahNumber = surahNumber
        self.player = player
        self.engine = engine
        self.settingsStore = settingsStore
        self.onBrowseAllReciters = onBrowseAllReciters
    }

    private var preferences: BayaanReciterChoicePreferences {
        BayaanReciterChoicePreferences(settingsStore: settingsStore, engine: engine)
    }

    private var askEveryTimeBinding: Binding<Bool> {
        Binding(
            get: { askEveryTime },
            set: { isOn in
                askEveryTime = isOn
                preferences.setAskEveryTime(isOn)
            }
        )
    }

    private func resolveSurahMeta() -> SurahMeta {
        if let meta = try? engine.surah(number: surahNumber) {
            return meta
        }
        let num = BayaanSheetHostL10n.formatInt(Int(surahNumber), engine: engine, language: language)
        let localizedFallback = BayaanSheetHostL10n.tWith(
            engine,
            "common:labels.surahNumber",
            params: [TranslationParam(key: "number", value: num)],
            language: language,
            en: "Surah \(num)",
            ar: "سورة \(num)"
        )
        let arabicNum = BayaanSheetHostL10n.formatInt(Int(surahNumber), engine: engine, language: .ar)
        return SurahMeta(
            id: surahNumber,
            name: localizedFallback,
            nameArabic: "سورة \(arabicNum)",
            translatedNameEnglish: "",
            revelationPlace: .makkah,
            versesCount: QuranCatalog.verseCount(forSurah: surahNumber),
            startPage: 1,
            endPage: 1,
            juzStart: 1
        )
    }

    public var body: some View {
        let titleText = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.title",
            language: language,
            en: "Select Reciter",
            ar: "اختيار القارئ"
        )
        let useDefaultText = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.useDefault",
            language: language,
            en: "Use Default Reciter",
            ar: "استخدام القارئ الافتراضي"
        )
        let randomText = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.random",
            language: language,
            en: "Random Reciter",
            ar: "قارئ عشوائي"
        )
        let browseAllText = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.browseAll",
            language: language,
            en: "Browse All Reciters",
            ar: "تصفح جميع القراء"
        )
        let askEveryTimeText = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.askEveryTime",
            language: language,
            en: "Ask every time",
            ar: "السؤال في كل مرة"
        )

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true
        ) {
            VStack(spacing: 0) {
                Text(titleText)
                    .font(BayaanFont.ui(size: BayaanScale.ms(20), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                    .padding(.top, BayaanScale.ms(8))
                    .padding(.bottom, BayaanScale.ms(20))

                VStack(spacing: BayaanScale.ms(8)) {
                    choiceRow(
                        systemImage: "person",
                        title: useDefaultText
                    ) {
                        #if os(iOS)
                        BayaanHaptics.impact(.light)
                        #endif
                        preferences.recordChoice(.useDefault)
                        let surah = resolveSurahMeta()
                        if player.playSurahWithDefaultReciter(surah) {
                            dismiss()
                        } else {
                            player.postNoticeIfDefaultReciterLacks(surah)
                            onBrowseAllReciters()
                        }
                    }

                    choiceRow(
                        systemImage: "sparkles",
                        title: randomText
                    ) {
                        #if os(iOS)
                        BayaanHaptics.impact(.light)
                        #endif
                        preferences.recordChoice(.randomReciter)
                        let surah = resolveSurahMeta()
                        if player.playSurahWithRandomReciter(surah) {
                            dismiss()
                        } else {
                            onBrowseAllReciters()
                        }
                    }

                    choiceRow(
                        systemImage: "person.2",
                        title: browseAllText
                    ) {
                        #if os(iOS)
                        BayaanHaptics.impact(.light)
                        #endif
                        preferences.recordChoice(.browseAll)
                        onBrowseAllReciters()
                    }
                }

                HStack {
                    Text(askEveryTimeText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                        .accessibilityHidden(true)
                    Spacer()
                    Toggle(askEveryTimeText, isOn: askEveryTimeBinding)
                        .labelsHidden()
                }
                .padding(.vertical, BayaanScale.ms(16))
                .padding(.top, BayaanScale.ms(16))
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(theme.text.opacity(0.06))
                        .frame(height: 1)
                        .padding(.top, BayaanScale.ms(16))
                }
            }
            .padding(.horizontal, BayaanScale.ms(20))
            .padding(.bottom, BayaanScale.ms(16))
        }
        .onAppear {
            askEveryTime = preferences.askEveryTime
        }
    }

    private func choiceRow(
        systemImage: String,
        title: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: BayaanScale.ms(12)) {
                Image(systemName: systemImage)
                    .font(.system(size: BayaanScale.ms(19), weight: .medium))
                    .foregroundStyle(theme.text)
                    .frame(width: BayaanScale.ms(24))

                Text(title)
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, BayaanScale.ms(15))
            .padding(.horizontal, BayaanScale.ms(16))
            .background(
                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    .fill(theme.text.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Sheet #4 (`select-reciter` — custom single-reciter picker matching `ReciterPickerSheet.tsx` 1:1).
public struct BayaanCustomReciterPickerSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let engine: any BayaanEngineProtocol
    public let customReciters: [CatalogReciter]?
    public let selectedReciterId: String?
    public let onSelect: (CatalogReciter) -> Void

    @State private var query: String = ""
    @State private var cachedReciters: [CatalogReciter] = []

    public init(
        engine: any BayaanEngineProtocol,
        customReciters: [CatalogReciter]? = nil,
        selectedReciterId: String? = nil,
        onSelect: @escaping (CatalogReciter) -> Void
    ) {
        self.engine = engine
        self.customReciters = customReciters
        self.selectedReciterId = selectedReciterId
        self.onSelect = onSelect
    }

    @MainActor
    private func refreshReciters() {
        let source = customReciters ?? ((try? engine.listRecitersSortedByName(arabic: language == .ar)) ?? [])
        cachedReciters = Self.reciters(in: source, matching: query, engine: engine)
    }

    static func reciters(
        in source: [CatalogReciter],
        matching query: String,
        engine: any BayaanEngineProtocol
    ) -> [CatalogReciter] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return source }
        // The ranking covers the whole catalogue, so a limit would drop reciters of `source`.
        if let ranked = try? engine.rankReciters(query: q, limit: nil, cancel: nil) {
            let byId = Dictionary(uniqueKeysWithValues: source.map { ($0.id, $0) })
            let matched = ranked.compactMap { byId[$0.reciterId] }
            if !matched.isEmpty { return matched }
        }
        return source.filter {
            $0.name.localizedCaseInsensitiveContains(q)
                || ($0.nameArabic?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    private func rewayatSubtitle(for reciter: CatalogReciter) -> String? {
        let subtitle = M5Formatting.reciterRewayatSubtitle(
            reciter,
            engine: engine,
            language: language
        )
        return subtitle.isEmpty ? nil : subtitle
    }

    public var body: some View {
        let titleText = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.title",
            language: language,
            en: "Select Reciter",
            ar: "اختيار القارئ"
        )
        let searchPrompt = BayaanSheetHostL10n.t(
            engine,
            "sheets:reciterPicker.searchPlaceholder",
            language: language,
            en: "Search reciters...",
            ar: "ابحث عن قارئ…"
        )
        let clearLabel = BayaanSheetHostL10n.t(
            engine,
            "common:actions.clear",
            language: language,
            en: "Clear",
            ar: "مسح"
        )
        let emptyLabel = BayaanSheetHostL10n.t(
            engine,
            "sheets:reciterPicker.empty",
            language: language,
            en: "No reciters found",
            ar: "لم يُعثر على قرّاء"
        )

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            fixedHeightFraction: 0.85
        ) {
            VStack(spacing: BayaanScale.ms(8)) {
                Text(titleText)
                    .font(BayaanFont.ui(size: BayaanScale.ms(20), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                    .padding(.top, BayaanScale.ms(8))
                    .padding(.bottom, BayaanScale.ms(6))

                HStack(spacing: BayaanScale.ms(8)) {
                    BayaanIconView(.search, size: BayaanScale.ms(16), color: theme.textSecondary)
                    TextField(searchPrompt, text: $query)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .regular, language: language))
                        .foregroundStyle(theme.text)
                        .autocorrectionDisabled(true)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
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

                ScrollView(showsIndicators: false) {
                    if cachedReciters.isEmpty {
                        Text(emptyLabel)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, BayaanScale.ms(40))
                    } else {
                        LazyVStack(spacing: BayaanScale.ms(6)) {
                            ForEach(cachedReciters) { rec in
                                let isSelected = rec.id == selectedReciterId
                                Button {
                                    #if os(iOS)
                                    BayaanHaptics.impact(.light)
                                    #endif
                                    onSelect(rec)
                                    dismiss()
                                } label: {
                                    HStack(spacing: BayaanScale.ms(12)) {
                                        ReciterAvatarView(name: rec.name, imageUrl: rec.imageUrl, size: BayaanScale.ms(46))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(M5Formatting.reciterDisplayName(rec, engine: engine, language: language))
                                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                                .foregroundStyle(theme.text)
                                                .lineLimit(1)
                                            if let subtitle = rewayatSubtitle(for: rec) {
                                                Text(subtitle)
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
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(10))
                        .padding(.top, BayaanScale.ms(4))
                        .padding(.bottom, BayaanScale.ms(24))
                    }
                }
            }
        }
        .onAppear { refreshReciters() }
        .onChange(of: query) { _, _ in refreshReciters() }
        .onChange(of: language) { _, _ in refreshReciters() }
    }
}
