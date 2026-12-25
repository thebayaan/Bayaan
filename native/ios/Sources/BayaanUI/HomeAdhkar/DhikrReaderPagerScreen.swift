import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Dhikr Reader Pager Screen (`components/adhkar/DhikrReader.tsx` 1:1)

/// Where a list opens the reader, with the list itself.
struct DhikrReaderStart: Hashable {
    let index: Int
    let items: [DhikrItem]

    /// The saved list for the reader. It is also empty once the reader has removed the last bookmark, and
    /// then the list of the opening must not bring it back.
    func shownItems(savedNow: [DhikrItem], savedIds: some Collection<String>) -> [DhikrItem] {
        savedNow.isEmpty ? items.filter { savedIds.contains($0.id) } : savedNow
    }
}

public struct DhikrReaderPagerScreen: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator

    public let listId: String
    public let listTitle: String
    public let superCategory: AdhkarSuperCategoryModel?
    public let items: [DhikrItem]
    public let initialIndex: Int
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    @Bindable public var settings: AdhkarLayoutSettingsStore
    @Bindable public var coordinator: AdhkarPlaybackCoordinator
    public let onSavedChanged: (() -> Void)?

    @State private var currentIndex: Int
    @State private var showLayoutSheet = false
    @State private var showCopySheet = false
    @State private var copiedToastVisible = false
    @State private var copiedToastTask: Task<Void, Never>?
    @State private var hasOpened = false

    public init(
        listId: String,
        listTitle: String,
        superCategory: AdhkarSuperCategoryModel? = nil,
        items: [DhikrItem],
        initialIndex: Int = 0,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        settings: AdhkarLayoutSettingsStore = .shared,
        coordinator: AdhkarPlaybackCoordinator = .shared,
        onSavedChanged: (() -> Void)? = nil
    ) {
        self.listId = listId
        self.listTitle = listTitle
        self.superCategory = superCategory
        self.items = items
        let start = Self.startIndex(initialIndex, itemCount: items.count)
        self.initialIndex = start
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.settings = settings
        self.coordinator = coordinator
        self.onSavedChanged = onSavedChanged
        self._currentIndex = State(initialValue: start)
    }

    /// Without items yet, the index is kept for when they arrive.
    static func startIndex(_ index: Int, itemCount: Int) -> Int {
        itemCount == 0 ? max(0, index) : max(0, min(index, itemCount - 1))
    }

    private var shownDhikr: AdhkarPlaybackCoordinator.ShownDhikr? {
        activeDhikr.map { .init(listId: listId, dhikrId: $0.id) }
    }

    private var activeDhikr: DhikrItem? {
        guard !items.isEmpty else { return nil }
        return items[max(0, min(currentIndex, items.count - 1))]
    }

    private var headerCategoryTitle: String {
        if listId == "saved" {
            return AdhkarMetadataLookup.t(engine, "home:adhkar.saved", fallback: language == .ar ? "المحفوظة" : "Saved")
        }
        if let dhikr = activeDhikr, !dhikr.categoryName.isEmpty {
            let localized = AdhkarLocalizedShortTitle.localizedTitle(
                rawTitle: dhikr.categoryName,
                shortTitle: engine.adhkarShortenCategoryTitle(dhikr.categoryName),
                engine: engine
            )
            if !localized.isEmpty {
                return localized
            }
        }
        return listTitle
    }

    private func shareTextMessage(for dhikr: DhikrItem) -> String {
        var parts: [String] = []
        let cleanedArabic = engine.adhkarCopyText(dhikr.arabic)
        if !cleanedArabic.isEmpty {
            parts.append(cleanedArabic)
        } else if !dhikr.arabic.isEmpty {
            parts.append(dhikr.arabic)
        }
        if settings.showTranslation, !dhikr.translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let cleaned = engine.adhkarTranslationCopyText(dhikr.translation)
            parts.append(cleaned.isEmpty ? dhikr.translation : cleaned)
        }
        if settings.showTransliteration, !dhikr.transliteration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let cleaned = engine.adhkarCopyText(dhikr.transliteration)
            parts.append(cleaned.isEmpty ? dhikr.transliteration : cleaned)
        }
        if !dhikr.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append(dhikr.instruction)
        }
        return parts.joined(separator: "\n\n")
    }

    private func showCopiedToast() {
        copiedToastTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            copiedToastVisible = true
        }
        copiedToastTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                copiedToastVisible = false
            }
        }
    }

    private func presentLayoutSheet() {
        if let sheetCoordinator {
            sheetCoordinator.present(.adhkarLayout(settings: settings))
        } else {
            showLayoutSheet = true
        }
    }

    private func presentCopySheet(for dhikr: DhikrItem) {
        if let sheetCoordinator {
            sheetCoordinator.present(.adhkarCopyOptions(dhikr: dhikr, onCopied: {
                showCopiedToast()
            }))
        } else {
            showCopySheet = true
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            if items.isEmpty {
                VStack(spacing: BayaanScale.ms(10)) {
                    Image(systemName: "bookmark.slash")
                        .font(.system(size: BayaanScale.ms(32), weight: .regular))
                        .foregroundStyle(theme.textSecondary)
                    Text(
                        listId == "saved"
                            ? AdhkarMetadataLookup.t(engine, "home:adhkar.noSaved", fallback: language == .ar ? "لا توجد أذكار محفوظة" : "No saved adhkar")
                            : AdhkarMetadataLookup.t(engine, "home:adhkar.noneFound", fallback: language == .ar ? "لم يتم العثور على أذكار" : "No adhkar found")
                    )
                        .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TabView(selection: $currentIndex) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, dhikr in
                        DhikrReaderPageView(
                            dhikr: dhikr,
                            listId: listId,
                            superCategory: superCategory,
                            engine: engine,
                            player: player,
                            collectionStore: collectionStore,
                            settings: settings,
                            coordinator: coordinator,
                            isSaved: collectionStore.savedAdhkarIds.contains(dhikr.id),
                            onToggleSave: {
                                collectionStore.toggleSavedDhikr(dhikr.id)
                                #if os(iOS)
                                BayaanHaptics.impact(.light)
                                #endif
                                onSavedChanged?()
                            },
                            onOpenCopy: { presentCopySheet(for: dhikr) },
                            onCopied: { showCopiedToast() },
                            onShareText: {
                                let message = shareTextMessage(for: dhikr)
                                BayaanSystemSharePresenter.present(items: [message])
                            },
                            onOpenLayout: { presentLayoutSheet() }
                        )
                        .tag(index)
                    }
                }
                #if os(iOS)
                .tabViewStyle(.page(indexDisplayMode: .never))
                #endif
            }
        }
        .background(theme.background.ignoresSafeArea())
        .overlay(alignment: .top) {
            if copiedToastVisible {
                HStack(spacing: BayaanScale.ms(6)) {
                    Image(systemName: "checkmark")
                        .font(.system(size: BayaanScale.ms(12), weight: .bold))
                    Text(AdhkarMetadataLookup.t(engine, "common:actions.done", fallback: language == .ar ? "تم" : "Done"))
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                }
                .foregroundStyle(theme.background)
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.vertical, BayaanScale.ms(8))
                .background(theme.text, in: Capsule())
                .padding(.top, BayaanScale.ms(10))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .legacyNavigationBar(back: .chevron)
        .navigationTitle(headerCategoryTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: BayaanScale.ms(2)) {
                    Text(headerCategoryTitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                    if items.count > 1 {
                        let currentNum = min(currentIndex + 1, items.count)
                        Text(
                            AdhkarMetadataLookup.tWith(
                                engine,
                                "home:adhkar.position",
                                params: [
                                    TranslationParam(key: "current", value: engine.formatNumber(Int64(currentNum))),
                                    TranslationParam(key: "total", value: engine.formatNumber(Int64(items.count))),
                                ],
                                fallback: language == .ar ? "\(currentNum) من \(items.count)" : "\(currentNum) of \(items.count)"
                            )
                        )
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                    }
                }
            }
            if listId != "saved", let dhikr = activeDhikr {
                ToolbarItem(placement: .automatic) {
                    Button {
                        let url = engine.shareDhikrUrl(superId: listId, dhikrId: dhikr.id)
                        BayaanAnalytics.track(.shareCreated(url: url))
                        BayaanSystemSharePresenter.present(items: [URL(string: url) ?? url])
                    } label: {
                        BayaanExtendedIconView(.featherShare, size: BayaanScale.ms(20), color: theme.text)
                    }
                    .accessibilityLabel(
                        AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.shareDhikr", fallback: language == .ar ? "مشاركة الذكر" : "Share dhikr")
                    )
                    .accessibilityIdentifier("dhikr_reader_toolbar_share")
                }
            }
        }
        .onChange(of: items.count) { _, newCount in
            if newCount == 0 {
                currentIndex = 0
            } else if currentIndex >= newCount {
                currentIndex = newCount - 1
            }
        }
        .onChange(of: language) { _, newLang in
            settings.applyLanguage(newLang)
        }
        .sheet(isPresented: sheetCoordinator == nil ? $showLayoutSheet : Binding<Bool>.constant(false)) {
            AdhkarLayoutSheetView(engine: engine, settings: settings)
        }
        .sheet(isPresented: sheetCoordinator == nil ? $showCopySheet : Binding<Bool>.constant(false)) {
            if let dhikr = activeDhikr {
                AdhkarCopyOptionsSheetView(dhikr: dhikr, engine: engine) {
                    showCopiedToast()
                }
            }
        }
        .onAppear {
            coordinator.shownDhikr = shownDhikr
            // Once per reader: onAppear also runs when a pushed screen is popped.
            if !hasOpened {
                hasOpened = true
                coordinator.clearArmedRepeat()
            }
            settings.hydrate(engine: engine, language: language)
            coordinator.hydrateIfNeeded(engine: engine)
        }
        .onDisappear {
            if coordinator.shownDhikr == shownDhikr { coordinator.shownDhikr = nil }
            copiedToastTask?.cancel()
            copiedToastTask = nil
            copiedToastVisible = false
        }
        // The id and not the index: when the shown dhikr is unsaved, the next one takes its index.
        .onChange(of: activeDhikr?.id) { previousId, shownId in
            coordinator.shownDhikr = shownDhikr
            guard previousId != nil, let shownId else { return }
            coordinator.onReaderSwiped(
                listId: listId,
                dhikrId: shownId,
                engine: engine,
                player: player
            )
        }
        .onChange(of: coordinator.currentItem?.dhikrId) { _, playingId in
            guard let playingId,
                  coordinator.session?.listId == listId,
                  coordinator.session?.mode == .all,
                  let targetIdx = items.firstIndex(where: { $0.id == playingId }),
                  targetIdx != currentIndex
            else { return }
            withAnimation(.easeInOut(duration: 0.22)) {
                currentIndex = targetIdx
            }
        }
        .onChange(of: player.currentPlaybackStatus) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
        .onChange(of: player.activeChannel) { _, _ in
            coordinator.syncFromPlayer(player: player, engine: engine)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dhikr_reader_pager")
    }
}

private struct DhikrReaderPageView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let dhikr: DhikrItem
    let listId: String
    let superCategory: AdhkarSuperCategoryModel?
    let engine: any BayaanEngineProtocol
    let player: BayaanAudioPlayer
    @Bindable var collectionStore: UserCollectionStore
    @Bindable var settings: AdhkarLayoutSettingsStore
    @Bindable var coordinator: AdhkarPlaybackCoordinator
    let isSaved: Bool
    let onToggleSave: () -> Void
    let onOpenCopy: () -> Void
    let onCopied: () -> Void
    let onShareText: () -> Void
    let onOpenLayout: () -> Void

    @State private var showTasbeehCounter: Bool = false
    @State private var showInstruction: Bool = false

    /// On iPhone before iOS 26.1 the mini player is drawn over the tab content; later the system's
    /// tab accessory makes room for it.
    private static var miniPlayerCoversContent: Bool {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .phone else { return false }
        #if compiler(>=6.2)
        if #available(iOS 26.1, *) { return false }
        #endif
        return true
        #else
        return false
        #endif
    }

    private var instructionText: String? {
        let trimmed = dhikr.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var reciteTimesText: String {
        AdhkarMetadataLookup.tPlural(
            engine,
            "player:adhkar.reciteTimes",
            count: Int64(dhikr.repeatCount),
            fallback: language == .ar
                ? (dhikr.repeatCount == 1 ? "تُقال مرة واحدة" : (dhikr.repeatCount == 2 ? "تُقال مرتين" : "تُقال \(dhikr.repeatCount) مرات"))
                : (dhikr.repeatCount == 1 ? "Recite 1 time" : "Recite \(dhikr.repeatCount) times")
        )
    }

    /// "Recite N times". The chevron and the hint say that it opens the tasbeeh counter.
    private var repeatBadge: some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                showTasbeehCounter.toggle()
            }
        } label: {
            HStack(spacing: BayaanScale.ms(6)) {
                Text(reciteTimesText)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                Image(systemName: showTasbeehCounter ? "chevron.up" : "chevron.down")
                    .font(.system(size: BayaanScale.ms(10), weight: .semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(theme.textSecondary)
            .padding(.horizontal, BayaanScale.ms(16))
            // `+ 1pt` top & bottom matches Yoga `borderWidth: 1` box model (`119px @3x` exact height)
            .padding(.vertical, BayaanScale.ms(8) + 1)
            .background(
                theme.textSecondary.opacity(0.10),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: BayaanScale.ms(20), style: .continuous)
                    .strokeBorder(theme.border.opacity(0.15), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .padding(.bottom, BayaanScale.ms(16))
        .accessibilityHint(repeatBadgeHint)
        .accessibilityIdentifier("dhikr_reader_repeat_badge")
    }

    private var repeatBadgeHint: String {
        guard !showTasbeehCounter else { return "" }
        return AdhkarMetadataLookup.t(
            engine,
            "player:adhkar.tasbeeh.tapToCount",
            fallback: language == .ar ? "اضغط للعدّ" : "Tap to count"
        )
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                // 1. Neutral top Repeat Count pill badge — strictly shown ONLY when `repeatCount > 1` (`DhikrReader.tsx:116-124`)
                if dhikr.repeatCount > 1 {
                    repeatBadge

                    if showTasbeehCounter {
                        TasbeehCounterView(
                            dhikrId: dhikr.id,
                            targetCount: max(1, Int(dhikr.repeatCount)),
                            superCategory: superCategory,
                            engine: engine,
                            collectionStore: collectionStore
                        )
                        .padding(.bottom, BayaanScale.ms(16))
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                }

                // 2. Arabic Text (`ScheherazadeNew-Regular` + Hafs Digital Khatt Quran passages, physically right-aligned)
                if !dhikr.arabic.isEmpty {
                    AdhkarArabicTextView(
                        dhikrId: dhikr.id,
                        arabic: dhikr.arabic,
                        fontSize: settings.arabicFontSize,
                        engine: engine,
                        alignment: .trailing,
                        quranStyle: settings.quranStyle
                    )
                    .padding(.horizontal, BayaanScale.ms(8))
                    .padding(.bottom, BayaanScale.ms(16))
                }

                // 3. Inline Audio Controls & Action Bar (`DhikrReader.tsx:140-152`, directly below Arabic inside ScrollView!)
                AdhkarAudioControlsView(
                    listId: listId,
                    dhikr: dhikr,
                    engine: engine,
                    player: player,
                    coordinator: coordinator,
                    isSaved: isSaved,
                    onToggleSave: onToggleSave,
                    onOpenCopy: onOpenCopy,
                    onShare: onShareText,
                    onOpenLayout: onOpenLayout,
                    onCopied: onCopied
                )
                .padding(.top, BayaanScale.ms(4))
                .padding(.bottom, BayaanScale.ms(8))

                // 4. Divider + Translation (`DhikrReader.tsx:155-170`, BEFORE Transliteration!)
                if settings.showTranslation,
                   !dhikr.translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    Rectangle()
                        .fill(theme.border.opacity(0.30))
                        .frame(height: 1)
                        .padding(.vertical, BayaanScale.ms(20))

                    AdhkarLatinTextView(
                        text: dhikr.translation,
                        variant: .translation,
                        fontSize: settings.translationFontSize,
                        isItalicBase: false,
                        baseColor: theme.textSecondary,
                        engine: engine
                    )
                    .padding(.bottom, BayaanScale.ms(8))
                }

                // 5. Divider + Transliteration (`DhikrReader.tsx:173-188`)
                if settings.showTransliteration,
                   !dhikr.transliteration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    Rectangle()
                        .fill(theme.border.opacity(0.30))
                        .frame(height: 1)
                        .padding(.vertical, BayaanScale.ms(20))

                    AdhkarLatinTextView(
                        text: dhikr.transliteration,
                        variant: .transliteration,
                        fontSize: settings.transliterationFontSize,
                        isItalicBase: true,
                        baseColor: theme.textSecondary.opacity(0.70),
                        engine: engine
                    )
                    .padding(.bottom, BayaanScale.ms(8))
                }

                // 6. Collapsible Instruction Accordion (`DhikrReader.tsx:191-228` — "Show Info" / "Hide Info" + Feather info)
                if let instructionText {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showInstruction.toggle()
                            }
                        } label: {
                            HStack {
                                HStack(spacing: BayaanScale.ms(8)) {
                                    BayaanExtendedIconView(
                                        .featherInfo,
                                        size: BayaanScale.ms(16),
                                        color: theme.textSecondary
                                    )
                                    Text(
                                        showInstruction
                                            ? AdhkarMetadataLookup.t(engine, "player:adhkar.hideInfo", fallback: language == .ar ? "إخفاء التفاصيل" : "Hide Info")
                                            : AdhkarMetadataLookup.t(engine, "player:adhkar.showInfo", fallback: language == .ar ? "عرض التفاصيل" : "Show Info")
                                    )
                                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                                    .foregroundStyle(theme.textSecondary)
                                }
                                Spacer()
                                Image(systemName: showInstruction ? "chevron.up" : "chevron.down")
                                    .font(.system(size: BayaanScale.ms(14), weight: .medium))
                                    .foregroundStyle(theme.textSecondary)
                            }
                            .padding(.horizontal, BayaanScale.ms(14))
                            .padding(.vertical, BayaanScale.ms(12))
                            .background(
                                theme.textSecondary.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                    .strokeBorder(theme.border.opacity(0.10), lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            showInstruction
                                ? AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.hideInstruction", fallback: language == .ar ? "إخفاء الإرشاد" : "Hide instruction")
                                : AdhkarMetadataLookup.t(engine, "player:adhkar.a11y.showInstruction", fallback: language == .ar ? "إظهار الإرشاد" : "Show instruction")
                        )
                        .accessibilityIdentifier("dhikr_reader_instruction_toggle")

                        if showInstruction {
                            Text(instructionText)
                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: language))
                                .foregroundStyle(theme.text)
                                .lineSpacing(BayaanScale.ms(5))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(BayaanScale.ms(14))
                                .background(
                                    theme.textSecondary.opacity(0.10),
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                        .strokeBorder(theme.border.opacity(0.10), lineWidth: 1)
                                )
                        }
                    }
                    .padding(.top, BayaanScale.ms(20))
                }

                Spacer(
                    minLength: AdhkarReaderMetrics.bottomSpace(
                        isMiniPlayerVisible: player.mainPlayerTrack != nil,
                        miniPlayerCoversContent: Self.miniPlayerCoversContent
                    )
                )
            }
            .padding(BayaanScale.ms(16))
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dhikr_reader_page_\(dhikr.id)")
    }
}
