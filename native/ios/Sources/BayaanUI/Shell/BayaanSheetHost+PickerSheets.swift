import BayaanCoreModels
import SwiftUI

/// Sheet #2 (`rewayat-info`): Rewayat style selector & info card.
public struct BayaanRewayatInfoSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.dismiss) private var dismiss

    public let rewayat: [CatalogRewayatStream]
    public let selectedId: String?
    public let engine: (any BayaanEngineProtocol)?
    public let onSelect: ((String) -> Void)?
    @State private var measuredScrollContentHeight: CGFloat = 0
    @State private var isExplanationExpanded: Bool = false

    public init(
        rewayat: [CatalogRewayatStream],
        selectedId: String?,
        engine: (any BayaanEngineProtocol)? = nil,
        onSelect: ((String) -> Void)? = nil
    ) {
        self.rewayat = rewayat
        self.selectedId = selectedId
        self.engine = engine
        self.onSelect = onSelect
    }

    private func localizedEntryName(_ entry: CatalogRewayatStream, activeEngine: (any BayaanEngineProtocol)?) -> String {
        let fallback = entry.displayName.isEmpty ? entry.rawName : entry.displayName
        if let activeEngine {
            return M5Formatting.localizedRewayahName(
                slug: entry.slug,
                fallback: fallback,
                engine: activeEngine,
                language: language
            )
        }
        return fallback
    }

    private func localizedEntryStyle(_ entry: CatalogRewayatStream, activeEngine: (any BayaanEngineProtocol)?) -> String {
        guard !entry.rawStyle.isEmpty else { return "" }
        if let activeEngine {
            return M5Formatting.localizedRecitationStyleRaw(
                entry.rawStyle,
                engine: activeEngine,
                language: language
            )
        }
        return entry.rawStyle
    }

    public var body: some View {
        let activeEngine = engine ?? sheetCoordinator?.engine
        let sheetTitle = BayaanSheetHostL10n.t(
            activeEngine,
            "sheets:rewayatInfo.title",
            language: language,
            en: "About Rewayat",
            ar: "عن الروايات"
        )
        let availableSectionTitle = BayaanSheetHostL10n.t(
            activeEngine,
            "sheets:rewayatInfo.available",
            language: language,
            en: "Available Rewayat",
            ar: "الروايات المتاحة"
        )

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            maxHeightFraction: 0.72
        ) {
            VStack(spacing: BayaanScale.ms(12)) {
                Text(sheetTitle)
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .padding(.top, BayaanScale.ms(4))

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
                        explanationSection(activeEngine: activeEngine)
                            .padding(.horizontal, BayaanScale.ms(20))

                        Text(language.isRTL ? availableSectionTitle : availableSectionTitle.uppercased())
                            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .semibold, language: language))
                            .tracking(language.isRTL ? 0 : 0.8)
                            .foregroundStyle(theme.textSecondary)
                            .padding(.horizontal, BayaanScale.ms(20))

                        BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                            VStack(spacing: 0) {
                                ForEach(Array(rewayat.enumerated()), id: \.element.id) { idx, entry in
                                    let displayName = localizedEntryName(entry, activeEngine: activeEngine)
                                    let styleLabel = localizedEntryStyle(entry, activeEngine: activeEngine)
                                    Button {
                                        onSelect?(entry.id)
                                        dismiss()
                                    } label: {
                                        HStack(spacing: BayaanScale.ms(12)) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(displayName)
                                                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                                                    .foregroundStyle(theme.text)
                                                if !styleLabel.isEmpty {
                                                    Text(styleLabel)
                                                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                                                        .foregroundStyle(theme.textSecondary)
                                                }
                                            }
                                            Spacer()
                                            if entry.id == selectedId {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: BayaanScale.ms(14), weight: .semibold))
                                                    .foregroundStyle(theme.primary)
                                            }
                                        }
                                        .padding(.horizontal, BayaanScale.ms(14))
                                        .padding(.vertical, BayaanScale.ms(12))
                                        .bayaanPointerHover(isSelected: entry.id == selectedId, cornerRadius: BayaanScale.ms(10))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    if idx < rewayat.count - 1 {
                                        BayaanSheetCardDivider(textColor: theme.text)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(16))
                    }
                    .padding(.bottom, BayaanScale.ms(16))
                    .onGeometryChange(for: CGFloat.self) { geo in
                        geo.size.height
                    } action: { newHeight in
                        guard newHeight > 0 else { return }
                        if abs(measuredScrollContentHeight - newHeight) > 0.5 {
                            measuredScrollContentHeight = newHeight
                        }
                    }
                }
                .frame(height: min(measuredScrollContentHeight > 0 ? measuredScrollContentHeight : 220, 440))
                .scrollDisabled(measuredScrollContentHeight > 0 && measuredScrollContentHeight <= 440)
            }
        }
    }

    @ViewBuilder
    private func explanationSection(activeEngine: (any BayaanEngineProtocol)?) -> some View {
        // It quotes a hadith, so there is no second copy of it here: without the engine's text, nothing shows.
        let explanation = BayaanSheetHostL10n.t(
            activeEngine,
            "sheets:rewayatInfo.explanation",
            language: language,
            en: "",
            ar: ""
        )
        let toggleTitle = isExplanationExpanded
            ? BayaanSheetHostL10n.t(
                activeEngine,
                "sheets:rewayatInfo.showLess",
                language: language,
                en: "show less",
                ar: "عرض أقل"
            )
            : BayaanSheetHostL10n.t(
                activeEngine,
                "sheets:rewayatInfo.readMore",
                language: language,
                en: "read more",
                ar: "اقرأ المزيد"
            )

        VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
            BayaanRewayatIconView(size: BayaanScale.ms(60), color: theme.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(12))

            if !explanation.isEmpty {
                Text(explanation)
                    .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .regular, language: language))
                    .lineSpacing(BayaanLineHeight.spacing(
                        targetLineHeight: BayaanScale.ms(24),
                        fontSize: BayaanScale.ms(16),
                        weight: .regular,
                        language: language
                    ))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.leading)
                    .lineLimit(isExplanationExpanded ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("rewayat_info_explanation")

                Button {
                    isExplanationExpanded.toggle()
                } label: {
                    Text(toggleTitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("rewayat_info_read_more")
            }

            Rectangle()
                .fill(theme.text.opacity(0.06))
                .frame(height: 1)
                .padding(.vertical, BayaanScale.ms(10))
        }
    }
}

/// `RewayatIcon` (`components/Icons.tsx`): nested eight-pointed stars around a circle, in a 100-unit box.
private struct BayaanRewayatIconView: View {
    let size: CGFloat
    let color: Color

    var body: some View {
        ZStack {
            star(side: 70, cornerRadius: 8)
            star(side: 50, cornerRadius: 6)
            star(side: 30, cornerRadius: 4)
            Circle()
                .stroke(color, lineWidth: 2 * unit)
                .frame(width: 16 * unit, height: 16 * unit)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var unit: CGFloat { size / 100 }

    private func star(side: CGFloat, cornerRadius: CGFloat) -> some View {
        let square = RoundedRectangle(cornerRadius: cornerRadius * unit)
            .stroke(color, lineWidth: 2 * unit)
            .frame(width: side * unit, height: side * unit)
        return ZStack {
            square
            square.rotationEffect(.degrees(45))
        }
    }
}

/// Sheet #23 (`mushaf-reciter-picker`): Picker filtered to reciters supporting the active rewayah.
public struct BayaanMushafReciterPickerSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let engine: any BayaanEngineProtocol
    public let selectedRewayatId: String?
    public let onSelect: (CatalogReciter, CatalogRewayatStream) -> Void

    private struct PickerRow: Identifiable {
        let id: String
        let reciter: CatalogReciter
        let stream: CatalogRewayatStream
        let displayName: String
        let subtitle: String
    }

    @State private var query: String = ""
    @State private var cachedRows: [PickerRow] = []

    public init(
        engine: any BayaanEngineProtocol,
        selectedRewayatId: String?,
        onSelect: @escaping (CatalogReciter, CatalogRewayatStream) -> Void
    ) {
        self.engine = engine
        self.selectedRewayatId = selectedRewayatId
        self.onSelect = onSelect
    }

    private func streamSubtitle(_ rew: CatalogRewayatStream) -> String {
        let fallbackName = rew.displayName.isEmpty ? rew.rawName : rew.displayName
        let rewayahLabel = M5Formatting.localizedRewayahName(
            slug: rew.slug,
            fallback: fallbackName,
            engine: engine,
            language: language
        )
        let styleLabel = rew.rawStyle.isEmpty
            ? M5Formatting.localizedRecitationStyle(rew.style, engine: engine, language: language)
            : M5Formatting.localizedRecitationStyleRaw(rew.rawStyle, engine: engine, language: language)
        if styleLabel.isEmpty {
            return rewayahLabel
        }
        return rewayahLabel.isEmpty ? styleLabel : "\(rewayahLabel) · \(styleLabel)"
    }

    /// One row per rewayah with verse timings (`MushafReciterPickerSheet.tsx`); every rewayah when none has them.
    static func offeredStreams(
        in source: [CatalogReciter],
        matching query: String,
        engine: any BayaanEngineProtocol
    ) -> [(reciter: CatalogReciter, stream: CatalogRewayatStream)] {
        let timestamped = source.filter(\.hasFollowAlongTimestamps)
        let pool = timestamped.isEmpty ? source : timestamped
        var offered: [(reciter: CatalogReciter, stream: CatalogRewayatStream)] = []
        for reciter in BayaanCustomReciterPickerSheetView.reciters(in: pool, matching: query, engine: engine) {
            let streams = timestamped.isEmpty ? reciter.rewayat : reciter.rewayat.filter(\.hasTimestamps)
            offered += streams.map { (reciter: reciter, stream: $0) }
        }
        return offered
    }

    @MainActor
    private func refreshRows() {
        // NEVER pass `selectedRewayatId` (a stream UUID!) as `rewayahFilter` — that filtered out every other reciter!
        let reciters = (try? engine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        )) ?? []

        cachedRows = Self.offeredStreams(in: reciters, matching: query, engine: engine).map { offer in
            PickerRow(
                id: "\(offer.reciter.id)|\(offer.stream.id)",
                reciter: offer.reciter,
                stream: offer.stream,
                displayName: M5Formatting.reciterDisplayName(offer.reciter, engine: engine, language: language),
                subtitle: streamSubtitle(offer.stream)
            )
        }
    }

    public var body: some View {
        let headerTitle = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.title",
            language: language,
            en: "Select Reciter",
            ar: "اختيار القارئ"
        )
        let headerSubtitle = BayaanSheetHostL10n.t(
            engine,
            "sheets:mushafPlayer.reciterPickerSubtitle",
            language: language,
            en: "Reciters with verse-by-verse audio",
            ar: "قرّاء يدعمون التشغيل آيةً بآية"
        )
        let searchPlaceholder = BayaanSheetHostL10n.t(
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
                VStack(spacing: BayaanScale.ms(4)) {
                    Text(headerTitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(20), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                    Text(headerSubtitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.top, BayaanScale.ms(8))
                .padding(.bottom, BayaanScale.ms(4))

                HStack(spacing: BayaanScale.ms(8)) {
                    BayaanIconView(.search, size: BayaanScale.ms(16), color: theme.textSecondary)
                    TextField(searchPlaceholder, text: $query)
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
                    if cachedRows.isEmpty {
                        Text(emptyLabel)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, BayaanScale.ms(40))
                    } else {
                        LazyVStack(spacing: BayaanScale.ms(6)) {
                            ForEach(cachedRows) { row in
                                let isSelected = row.stream.id == selectedRewayatId
                                Button {
                                    #if os(iOS)
                                    BayaanHaptics.impact(.light)
                                    #endif
                                    onSelect(row.reciter, row.stream)
                                    dismiss()
                                } label: {
                                    HStack(spacing: BayaanScale.ms(12)) {
                                        ReciterAvatarView(
                                            name: row.reciter.name,
                                            imageUrl: row.reciter.imageUrl,
                                            size: BayaanScale.ms(46)
                                        )
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(row.displayName)
                                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                                .foregroundStyle(theme.text)
                                                .lineLimit(1)
                                            if !row.subtitle.isEmpty {
                                                Text(row.subtitle)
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
                                    .bayaanPointerHover(cornerRadius: BayaanScale.ms(12))
                                    .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("mushaf_reciter_picker_row")
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(10))
                        .padding(.top, BayaanScale.ms(4))
                        .padding(.bottom, BayaanScale.ms(24))
                    }
                }
            }
        }
        .onAppear { refreshRows() }
        .onChange(of: query) { _, _ in refreshRows() }
        .onChange(of: language) { _, _ in refreshRows() }
    }
}

/// Sheet #25 (`follow-along`, `FollowAlongSheet.tsx`): the current reciter has no verse timings; these do.
public struct BayaanFollowAlongSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let engine: any BayaanEngineProtocol
    public let onNavigateToReciter: (String) -> Void

    @State private var reciters: [CatalogReciter] = []

    public init(engine: any BayaanEngineProtocol, onNavigateToReciter: @escaping (String) -> Void) {
        self.engine = engine
        self.onNavigateToReciter = onNavigateToReciter
    }

    static func supportedReciters(
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> [CatalogReciter] {
        let all = (try? engine.listRecitersSortedByName(arabic: language == .ar)) ?? []
        return all.filter(\.hasFollowAlongTimestamps)
    }

    private var listHeight: CGFloat {
        // `ReciterItemRowView` is an `ms(50)` portrait with `ms(8)` above and below it.
        min(CGFloat(reciters.count) * BayaanScale.ms(66), BayaanScale.ms(400))
    }

    public var body: some View {
        let title = BayaanSheetHostL10n.t(
            engine,
            "sheets:followAlong.title",
            language: language,
            en: "Follow Along",
            ar: "المتابعة مع التلاوة"
        )
        let description = BayaanSheetHostL10n.t(
            engine,
            "sheets:followAlong.description",
            language: language,
            en: "Verse-by-verse playback is not supported by the current reciter. Try one of these reciters instead:",
            ar: "القارئ الحالي لا يدعم التشغيل آيةً بآية. جرّب أحد هؤلاء القرّاء بدلًا منه:"
        )

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            maxHeightFraction: 0.80
        ) {
            VStack(spacing: 0) {
                Text(title)
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.ms(16))
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(theme.text.opacity(0.06))
                            .frame(height: 1)
                    }

                Text(description)
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, BayaanScale.ms(20))
                    .padding(.vertical, BayaanScale.ms(16))
                    .accessibilityIdentifier("follow_along_description")

                reciterList
                    .frame(height: listHeight)
                    .padding(.bottom, BayaanScale.ms(20))
            }
        }
        .onAppear { refreshReciters() }
        .onChange(of: language) { _, _ in refreshReciters() }
    }

    private var reciterList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(reciters) { reciter in
                    Button {
                        dismiss()
                        onNavigateToReciter(reciter.id)
                    } label: {
                        ReciterItemRowView(
                            reciter: reciter,
                            engine: engine,
                            accessibilityIdPrefix: "follow_along_reciter"
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func refreshReciters() {
        reciters = Self.supportedReciters(engine: engine, language: language)
    }
}
